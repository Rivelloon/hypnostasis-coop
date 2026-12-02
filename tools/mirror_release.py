"""Stage verified public release attachments in a separate Gitee downloads checkout."""
import argparse
import hashlib
import json
import re
from pathlib import Path
from urllib.request import urlopen

REPO = "Rivelloon/hypnostasis-coop"
ZIP = "Hypnostasis-Coop-Steam-Windows.zip"
FILES = {ZIP: 64 * 1024 * 1024, "compatibility.json": 16384}


def stage(release, root):
    tag = release["tag_name"]
    if not re.fullmatch(r"coop-v\d+\.\d+\.\d+", tag) or release["draft"] or release["prerelease"]:
        raise ValueError("Expected a stable co-op release")
    assets = []
    for name, limit in FILES.items():
        asset, = [a for a in release["assets"] if a["name"] == name]
        url = f"https://github.com/{REPO}/releases/download/{tag}/{name}"
        if asset["browser_download_url"] != url or not 0 < asset["size"] <= limit:
            raise ValueError(f"Unexpected release attachment: {name}")
        with urlopen(url, timeout=60) as response:
            data = response.read(asset["size"] + 1)
        if len(data) != asset["size"] or "sha256:" + hashlib.sha256(data).hexdigest() != asset["digest"]:
            raise ValueError(f"Attachment checksum mismatch: {name}")
        if name == "compatibility.json" and json.loads(data)["release_tag"] != tag:
            raise ValueError("Compatibility version mismatch")
        target = root / tag / name
        target.parent.mkdir(parents=True, exist_ok=True)
        if target.exists() and target.read_bytes() != data:
            raise ValueError(f"Refusing to replace published {tag}/{name}")
        target.write_bytes(data)
        assets.append({k: asset[k] for k in ("name", "size", "digest", "browser_download_url")})
    catalog_file = root / "releases.json"
    catalog = json.loads(catalog_file.read_bytes()) if catalog_file.exists() else []
    catalog = [r for r in catalog if r["tag_name"] != tag]
    catalog.append(dict(tag_name=tag, draft=False, prerelease=False, assets=assets))
    catalog.sort(key=lambda r: tuple(map(int, r["tag_name"][6:].split("."))), reverse=True)
    catalog_file.write_text(json.dumps(catalog, indent=2) + "\n", encoding="utf-8")
    latest = catalog[0]["tag_name"]
    (root / "README.md").write_text(
        f"# 梦迴症联机模组 · 国内下载\n\n最新镜像版本 **{latest}**。"
        f"[下载 Windows 安装包](https://gitee.com/yu_tragodia/hypnostasis-coop/raw/downloads/{latest}/{ZIP})\n\n"
        "解压完整 ZIP 后双击「一键安装.cmd」，按提示配置 Steam。所有队员使用同一版本。\n",
        encoding="utf-8",
    )


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("release_json", type=Path)
    parser.add_argument("checkout", type=Path)
    args = parser.parse_args()
    stage(json.loads(args.release_json.read_bytes()), args.checkout)
