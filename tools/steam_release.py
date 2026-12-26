"""Build a Steam update locally, or publish one from trusted main CI."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile
import time
import urllib.request
import zipfile

ROOT = Path(__file__).resolve().parents[1]
STEAM = ROOT / "installer/windows/steam"
REPO = "Rivelloon/hypnostasis-coop"
ZIP = "Hypnostasis-Coop-Steam-Windows.zip"
INFO = "compatibility.json"
GAME = json.loads((ROOT / "metadata/game-version.json").read_text("utf-8-sig"))
VERSION = r"([0-9]+)\.([0-9]+)\.([0-9]+)"
POWERSHELL = ["powershell.exe", "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass"]


def sha(data):
    return hashlib.sha256(data).hexdigest()


def require(ok, message):
    if not ok:
        raise RuntimeError(message)


def inputs():
    """Only files used to create a player bundle should cause a new release."""
    files = ["patch", "installer/windows/steam", "installer/windows/tools",
             "installer/windows/Build-SourceBundle.ps1", "metadata/game-version.json",
             f"metadata/game-index-{GAME['game_build']}.json", "docs/game/多人模式与单人模式完整差异.md"]
    names = subprocess.check_output(["git", "ls-files", "-z", "--", *files], cwd=ROOT)
    return sha(names + b"".join(hashlib.sha256((ROOT / n.decode()).read_bytes()).digest()
                                for n in names.split(b"\0") if n))


def floor():
    code = (STEAM / "SteamInstaller.cs").read_text("utf-8-sig")
    match = re.search('ReleaseVersion = "' + VERSION + '"', code)
    return tuple(map(int, match.groups()))


def plan(releases, tags, marker, minimum):
    versions = {}
    for release in releases:
        match = re.fullmatch("coop-v" + VERSION, release["tag_name"])
        if match:
            versions[tuple(map(int, match.groups()))] = release
    published = [v for v, r in versions.items() if not r["draft"] and not r["prerelease"]]
    if published and marker in (versions[max(published)]["body"] or ""):
        return None, versions[max(published)]
    used = list(versions)
    for tag in tags:
        match = re.fullmatch("coop-v" + VERSION, tag)
        if match:
            used.append(tuple(map(int, match.groups())))
    if used:
        major, minor, patch = max(used)
        minimum = max(minimum, (major, minor, patch + 1))
    return ".".join(map(str, minimum)), None


def build(version):
    tag = "coop-v" + version
    # An inherited PowerShell 7 module path can break Windows PowerShell 5.1.
    env = dict(os.environ)
    env["PSModulePath"] = str(Path(env["WINDIR"]) / "System32/WindowsPowerShell/v1.0/Modules")
    (ROOT / ".local").mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="coop-release-", dir=ROOT / ".local") as tmp:
        out = Path(tmp) / "bundle"
        archive = Path(tmp) / ZIP
        subprocess.run([*POWERSHELL, "-File", STEAM / "Build-SteamBundle.ps1",
                        "-Destination", out, "-ReleaseVersion", version], cwd=ROOT, env=env, check=True)
        manifest = json.loads((out / "package.json").read_text("utf-8"))
        info = dict(release_tag=tag, game_build=GAME["game_build"],
                    original_sha256=GAME["original_sha256"], bridge_protocol=1)
        for key in ("release_tag", "game_build", "original_sha256"):
            require(manifest[key] == info[key], "Wrong package " + key)
        require(sha((out / "index.json").read_bytes()) == GAME["index_sha256"], "Wrong index")
        allowed = {"index.json", "一键安装.cmd", "一键卸载恢复单人.cmd", "启动游戏（Steam）.cmd",
                   "使用说明.txt", "多人模式与单人模式完整差异.md"}
        allowed.update("tools/" + name for name in (
            "SteamCoopSetup.exe", "SteamLauncher.exe", "SteamBridge.exe", "setup.manifest",
            "Coop-Local.ps1", "LocalBuilder.cs", "SteamInstaller.cs", "SteamSetupProgram.cs",
            "SteamLauncher.cs", "SteamAutoUpdate.cs", "SteamBridge.cs", "SteamBridgeWorker.cs",
            "SteamLaunchOptions.cs"))
        allowed.update(p.relative_to(ROOT).as_posix() for p in (ROOT / "patch").rglob("*") if p.is_file())
        require(set(manifest["files"]) == allowed, "Unexpected/missing bundle files")
        with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED) as output:
            for name in sorted(allowed | {"package.json"}):
                output.write(out / name, name)
        require(archive.stat().st_size <= 64 * 1024**2, "ZIP exceeds updater limit")
        # Run the real updater's extraction and hash checks without installing or starting Steam.
        subprocess.run([*POWERSHELL, "-Command", r"""
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression.FileSystem
[Reflection.Assembly]::Load([IO.File]::ReadAllBytes((Join-Path $pwd 'bundle/tools/SteamLauncher.exe'))) | Out-Null
$target = Join-Path $pwd 'check'
[SteamBridgeWorker]::Extract($env:ARCHIVE, $target)
$m = [SteamBridgeWorker]::ValidateBundle($target)
if ('coop-v' + [SteamLauncher]::VersionText -cne $m['release_tag'] -or [SteamBridge]::Protocol -ne 1) {
    throw 'Launcher version or protocol mismatch'
}
"""], cwd=tmp, env=dict(env, ARCHIVE=str(archive)), check=True)
        assets = {ZIP: archive.read_bytes(), INFO: json.dumps(info, indent=2).encode()}
        require(len(assets[INFO]) <= 16384, "Compatibility metadata too large")
        print("Verified", tag, GAME["game_build"], {n: sha(b) for n, b in assets.items()})
        return assets


class GitHub:
    def __init__(self, token):
        self.token = token

    def request(self, path, method="GET", data=None):
        host = "api"
        mime = "application/json"
        if isinstance(data, bytes):
            host = "uploads"
            if path.endswith(ZIP):
                mime = "application/zip"
        elif data is not None:
            data = json.dumps(data).encode()
        request = urllib.request.Request(f"https://{host}.github.com/repos/{REPO}/{path}",
                                         method=method, data=data, headers={
            "Authorization": "Bearer " + self.token, "Content-Type": mime,
            "Accept": "application/vnd.github+json"})
        with urllib.request.urlopen(request, timeout=60) as response:
            return json.load(response)

    def pages(self, path):
        page = 1
        while True:
            rows = self.request(f"{path}?per_page=100&page={page}")
            yield from rows
            if len(rows) < 100:
                return
            page += 1

    def tags(self):
        return [row["name"] for row in self.pages("tags")]

    def current(self, commit):
        return self.request("git/ref/heads/main")["object"]["sha"] == commit


def check_assets(release, expected=None):
    files = {a["name"]: a for a in release["assets"]}
    require(len(release["assets"]) == 2 and set(files) == {ZIP, INFO}, "Missing/extra attachment")
    for name, asset in files.items():
        limit = 16384 if name == INFO else 64 * 1024**2
        require(asset["state"] == "uploaded" and 0 < asset["size"] <= limit
                and asset.get("digest"), "Incomplete " + name)
        if expected is not None:
            require(asset["size"] == len(expected[name]) and
                    asset["digest"] == "sha256:" + sha(expected[name]), "Upload mismatch " + name)
    return files


def verify_public(release):
    require(not release["draft"] and not release["prerelease"], "Not a stable release")
    for name, asset in check_assets(release).items():
        url = f"https://github.com/{REPO}/releases/download/{release['tag_name']}/{name}"
        require(asset["browser_download_url"] == url, "Unexpected updater URL for " + name)
        for delay in (0, 3, 10, 30):
            time.sleep(delay)
            try:
                with urllib.request.urlopen(url, timeout=60) as response:
                    data = response.read(asset["size"] + 1)
                require(len(data) == asset["size"] and "sha256:" + sha(data) == asset["digest"],
                        "Public download mismatch " + name)
                break
            except OSError:
                if delay == 30:
                    raise
        print("Verified public download", url)


def publish(api, commit, fingerprint):
    if not api.current(commit):
        print("A newer main commit exists. Skipping stale run.")
        return
    marker = f"<!-- coop-inputs:{fingerprint} -->"
    version, existing = plan(api.pages("releases"), api.tags(), marker, floor())
    if existing:
        print("Bundle inputs unchanged. Checking existing release", existing["tag_name"])
        verify_public(existing)
        return
    tag = "coop-v" + version
    assets = build(version)
    if not api.current(commit):
        print("main moved during build. Skipping stale release.")
        return
    body = (f"适配 Steam 游戏版本 **{GAME['game_build']}**。房主和队友使用同一版本。\n\n"
            "已装 1.0.7 或更新版本可退出游戏后从 Steam 启动更新。首次安装请完整解压下方 Windows ZIP，运行「一键安装.cmd」。\n\n"
            f"[本次源码](https://github.com/{REPO}/commit/{commit})\n\n{marker}")
    draft = api.request("releases", "POST", dict(tag_name=tag, target_commitish=commit,
                        name="Hypnostasis Coop " + version, body=body, draft=True, prerelease=False))
    path = f"releases/{draft['id']}"
    print("Created draft", tag, draft["html_url"])
    for name, data in assets.items():
        api.request(f"{path}/assets?name={name}", "POST", data)
    ready = api.request(path)
    require(ready["draft"] and not ready["prerelease"] and ready["tag_name"] == tag
            and ready["target_commitish"] == commit and marker in ready["body"], "Draft changed")
    check_assets(ready, assets)
    require(tag not in api.tags() and api.current(commit), "Tag occupied or main moved. Left as draft.")
    live = api.request(path, "PATCH", dict(draft=False, prerelease=False, make_latest="true"))
    require(live["tag_name"] == tag, "Unexpected release tag")
    check_assets(live, assets)
    print("Published", live["html_url"])
    verify_public(live)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--publish", action="store_true")
    args = parser.parse_args()
    if args.publish:
        env = os.environ
        commit = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
        require(env.get("GITHUB_ACTIONS") == "true" and env.get("GITHUB_REPOSITORY") == REPO
                and env.get("GITHUB_REF") == "refs/heads/main" and env.get("GITHUB_SHA") == commit
                and env.get("GITHUB_EVENT_NAME") in ("push", "workflow_dispatch"), "Trusted main CI only")
        publish(GitHub(env.pop("GITHUB_TOKEN")), commit, inputs())
    else:
        build(".".join(map(str, floor())))
