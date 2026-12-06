"""Build a private runtime from the installed game and source overrides.

Original assets remain local. The source installation is never modified.
The audited index is required for this development build.
"""
from __future__ import annotations
import argparse
import hashlib
import json
from pathlib import Path
import struct

EXPECTED_SHA256 = "467756d52984fb61914163ff76c39a73a7db631f21119959c3ef96213935bc27"
GAME_BUILD = "27179779"
MANIFEST_RESOURCE = "coop_build_manifest.json"
ROOT = Path(__file__).resolve().parents[1]
INDEX_SHA256 = "f5481a59c303896ae3485eda2faf0ff5295eb51099f5dfca5e790cf377f91bcf"

def align(n: int, unit: int = 16) -> int:
    return (n + unit - 1) // unit * unit


def content_fingerprint(files: dict[str, bytes]) -> str:
    """Canonical fingerprint of the exact bytes that will be packaged/copied."""
    rows = [[name, hashlib.sha256(data).hexdigest()] for name, data in sorted(files.items())]
    canonical = json.dumps(rows, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    return hashlib.sha256(canonical).hexdigest()


def make_build_manifest(original_sha256: str, engine_sha256: str,
                        overrides: dict[str, bytes], natives: dict[str, bytes]) -> dict:
    if MANIFEST_RESOURCE in overrides:
        raise ValueError("Build manifest is generated; remove it from patch sources")
    return {"schema": 1, "game_build": GAME_BUILD, "original_sha256": original_sha256,
            "engine_sha256": engine_sha256, "patch_sha256": content_fingerprint(overrides),
            "native_sha256": content_fingerprint(natives)}


def hash_prefix(source, size: int) -> str:
    h = hashlib.sha256()
    remaining = size
    while remaining:
        chunk = source.read(min(remaining, 4 << 20))
        if not chunk:
            raise EOFError("Truncated source engine")
        h.update(chunk)
        remaining -= len(chunk)
    return h.hexdigest()


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--game", type=Path, required=True, help="Your own installed original hypnostasis.exe")
    ap.add_argument("--index", type=Path, default=ROOT / "metadata/game-index-27179779.json")
    ap.add_argument("--runtime", type=Path, default=ROOT / ".local/runtime")
    ap.add_argument("--patch", type=Path, default=ROOT / "patch")
    args = ap.parse_args()
    game, runtime = args.game.resolve(), args.runtime.resolve()
    if runtime == game.parent or game.parent in runtime.parents:
        raise SystemExit("Runtime must be outside the game installation")
    with game.open("rb") as f:
        digest = hashlib.file_digest(f, "sha256").hexdigest()
        f.seek(-12, 2)
        pack_size, magic = struct.unpack("<QI", f.read())
    if digest != EXPECTED_SHA256 or magic != 0x43504447:
        raise SystemExit("Game build differs from audited build; refusing to apply overrides")
    engine_size = game.stat().st_size - pack_size - 12
    if engine_size <= 0:
        raise SystemExit("Invalid embedded engine size")
    with game.open("rb") as f:
        engine_digest = hash_prefix(f, engine_size)
    if runtime.exists():
        raise SystemExit("Use a NEW runtime directory; do not overwrite a tested build.")
    if hashlib.sha256(args.index.read_bytes()).hexdigest() != INDEX_SHA256:
        raise SystemExit("Audited resource index differs; refusing to assemble.")
    patch_root = args.patch.resolve()
    if not (patch_root / "project.godot").is_file():
        raise SystemExit("--patch must contain project.godot")
    if runtime == patch_root or patch_root in runtime.parents or runtime in patch_root.parents:
        raise SystemExit("Runtime and patch source must be separate.")
    if any(p.is_symlink() for p in patch_root.rglob("*")):
        raise SystemExit("Symlinks in patch source are not supported.")
    runtime.mkdir(parents=True)
    entries = {x["path"].removeprefix("res://"): x for x in json.loads(args.index.read_text(encoding="utf-8"))}
    # Read each source once: the fingerprint must describe exactly the packaged
    # bytes even when another developer edits a source during this build.
    overrides = {p.relative_to(patch_root).as_posix(): p.read_bytes()
                 for p in patch_root.rglob("*") if p.is_file()}
    natives = {p.name: p.read_bytes() for p in game.parent.iterdir()
               if p.is_file() and (p.suffix.lower() == ".dll" or p.name == "steam_appid.txt")}
    coop_manifest = make_build_manifest(digest, engine_digest, overrides, natives)
    overrides[MANIFEST_RESOURCE] = json.dumps(coop_manifest, sort_keys=True, separators=(",", ":")).encode("utf-8")
    # Source GDScript overrides must not be redirected to the original bytecode.
    for path in overrides:
        if path.endswith(".gd"):
            entries.pop(path + ".remap", None)
            entries.pop(path[:-3] + ".gdc", None)
    if "project.godot" in overrides:
        entries.pop("project.binary", None)
    for path, data in overrides.items():
        entries[path] = {"path": path, "size": len(data), "md5": hashlib.md5(data).hexdigest(), "data": data, "flags": 0}
    ordered = sorted(entries.items())
    table_size = sum(4 + align(len(path.encode()), 4) + 8 + 8 + 16 + 4 for path, _ in ordered)
    filebase = align(100 + table_size)
    offset = 0
    for _, item in ordered:
        if item["flags"] != 0:
            raise SystemExit("Unexpected encrypted resource; refusing opaque copy")
        item["new_offset"] = offset
        offset = align(offset + item["size"])
    target = runtime / "hypnostasis_coop.pck"
    temp = target.with_suffix(".pck.tmp")
    with temp.open("wb") as out, game.open("rb") as src:
        out.write(struct.pack("<6IQ16I", 0x43504447, 2, 4, 5, 0, 0, filebase, *([0] * 16)))
        out.write(struct.pack("<I", len(ordered)))
        for path, item in ordered:
            name = path.encode()
            plen = align(len(name), 4)
            out.write(struct.pack("<I", plen) + name + bytes(plen - len(name)))
            out.write(struct.pack("<QQ", item["new_offset"], item["size"]))
            out.write(bytes.fromhex(item["md5"]) + struct.pack("<I", 0))
        out.write(bytes(filebase - out.tell()))
        for _, item in ordered:
            out.seek(filebase + item["new_offset"])
            if "data" in item:
                out.write(item["data"])
            else:
                src.seek(item["offset"])
                remaining = item["size"]
                while remaining:
                    chunk = src.read(min(remaining, 4 << 20))
                    if not chunk:
                        raise EOFError("Truncated source game")
                    out.write(chunk)
                    remaining -= len(chunk)
    temp.replace(target)
    # Keep the original custom engine, without another copy of its embedded assets.
    engine = runtime / "HypnostasisCoop.exe"
    actual_engine_digest = ""
    if engine.exists() and engine.stat().st_size == engine_size:
        with engine.open("rb") as current:
            actual_engine_digest = hashlib.file_digest(current, "sha256").hexdigest()
    if actual_engine_digest != engine_digest:
        engine_temp = engine.with_suffix(".exe.tmp")
        with game.open("rb") as src, engine_temp.open("wb") as out:
            remaining = engine_size
            while remaining:
                b = src.read(min(remaining, 4 << 20))
                if not b:
                    raise EOFError("Truncated source engine")
                out.write(b)
                remaining -= len(b)
        engine_temp.replace(engine)
    for name, data in natives.items():
        target_native = runtime / name
        if not target_native.exists() or target_native.read_bytes() != data:
            target_native.write_bytes(data)
    manifest = {**coop_manifest, "engine_bytes": engine_size, "resources": len(ordered), "overrides": sorted(overrides)}
    (runtime / "build.json").write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    print(json.dumps({"runtime": str(runtime), "resources": len(ordered), "overrides": len(overrides)}))

if __name__ == "__main__":
    main()
