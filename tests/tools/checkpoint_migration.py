"""Run the two-player campaign check, exit both clients, and restore the same slot from disk."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import time

from common import REPO, TESTS, read, tree_hashes, write
from run_case import native_identity
from verify_pack import verify


def run_phase(runtime, output, phase, port):
    children = []
    log_files = []
    phase_dir = output / phase
    phase_dir.mkdir()
    try:
        for role in ("host", "guest"):
            profile = output / "profiles" / role
            roaming, local = profile / "Roaming", profile / "Local"
            roaming.mkdir(parents=True, exist_ok=True)
            local.mkdir(exist_ok=True)
            log = (phase_dir / (role + ".log")).open("wb")
            log_files.append(log)
            command = [str(runtime / "HypnostasisCoop.exe"), "--headless", "--max-fps", "60",
                       "--language", "zh_CN", "--main-pack", str(runtime / "hypnostasis_coop.pck"),
                       "--log-file", str(phase_dir / (role + "-godot.log")), "--",
                       "--mp-port=" + str(port), "--mp-player-id=migration-" + role,
                       "--coop-test-campaign", "--coop-clients=1"]
            if role == "guest":
                command.extend(["--join=127.0.0.1", "--mp-test-join-delay=3"])
            else:
                command.append("--host")
            command.append("--coop-autostart" if phase == "new" else "--coop-test-cold-resume")
            child = subprocess.Popen(command, cwd=runtime, stdout=log, stderr=subprocess.STDOUT,
                                     env=dict(os.environ, APPDATA=str(roaming), LOCALAPPDATA=str(local)),
                                     creationflags=subprocess.CREATE_NO_WINDOW)
            children.append(child)
        deadline = time.monotonic() + 240
        while any(p.poll() is None for p in children) and time.monotonic() < deadline:
            if any(p.poll() not in (None, 0) for p in children):
                break
            time.sleep(0.5)
    finally:
        for p in children:
            if p.poll() is None:
                p.kill()
            p.wait()
        for log in log_files:
            log.close()
    rows = []
    for role, child in zip(("host", "guest"), children):
        lines = (phase_dir / (role + ".log")).read_text(encoding="utf-8", errors="replace").splitlines()
        checks = [s for s in lines if s.startswith("COOP_CAMPAIGN_CHECK:")]
        errors = [s for s in lines if "SCRIPT ERROR" in s or "Parse Error" in s or "Compile Error" in s]
        required = ["COOP_CAMPAIGN_INTEGRATION_PASS"]
        if phase == "new":
            required.append("COOP_CAMPAIGN_BEGIN: res://scenes/transition/transition1.tscn")
        if role == "host":
            required.append("atomic real campaign save" if phase == "new" else "cold start accepted existing two-player slot")
        passed = (child.returncode == 0 and not errors and not any("CHECK: FAIL" in s for s in checks)
                  and all(any(marker in s for s in lines) for marker in required))
        rows.append(dict(role=role, pid=child.pid, exit_code=child.returncode, passed=passed, checks=checks,
                         script_errors=errors, engine_errors=[s for s in lines if s.startswith("ERROR:")]))
    write(phase_dir / "result.json", rows)
    return len(rows) == 2 and all(r["passed"] for r in rows)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--runtime", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--port", type=int, default=27362)
    args = parser.parse_args()
    runtime, output = args.runtime.resolve(), args.output.resolve()
    build = read(runtime / "build.json")
    scope = read(TESTS / "launch_policy.json").get("checkpoint_migration", {})
    if scope.get("build") != build["game_build"] or scope.get("members") != 2:
        raise ValueError("Two-player migration run is not authorized for this build")
    if runtime.is_relative_to(output) or output.is_relative_to(runtime):
        raise ValueError("Profiles and runtime must use separate directories")
    native_identity(runtime, runtime / "HypnostasisCoop.exe", build)
    inputs = tree_hashes(REPO / "patch")
    canonical = json.dumps(sorted(inputs.items()), ensure_ascii=False, separators=(",", ":"))
    if hashlib.sha256(canonical.encode()).hexdigest() != build["patch_sha256"]:
        raise ValueError("Runtime differs from current product sources")
    output.mkdir(parents=True, exist_ok=False)
    verify(runtime / "hypnostasis_coop.pck", inputs, output)
    for phase in ("new", "restore"):
        ok = run_phase(runtime, output, phase, args.port)
        print(phase, "PASS" if ok else "FAIL", flush=True)
        if not ok:
            return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
