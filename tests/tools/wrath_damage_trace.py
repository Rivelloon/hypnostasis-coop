"""Build the logging-only player overlay used by the Wrath damage cases."""
import hashlib
import json
import sys
from pathlib import Path

root = Path(__file__).resolve().parents[2]
destination = Path(sys.argv[1])
rel = "scripts/player/player.gd"
original = (root / "patch" / rel).read_bytes()
newline = b"\r\n" if b"\r\n" in original else b"\n"
anchor = b"\tset_health(get_health() - damage)"
assert original.count(anchor) == 1
before = b"\tvar trace_hp: float = get_health()"
after = '''	if has_meta("wrath_measure"):
		print("WRATH_DAMAGE ", JSON.stringify([get_meta("wrath_measure"), Engine.get_physics_frames(), damage, damage_type, source, trace_hp, get_health(), str(global_position)]))'''.encode().replace(b"\n", newline)
instrumented = original.replace(anchor, newline.join((before, anchor, after)))
out = destination / "patch" / rel
out.parent.mkdir(parents=True, exist_ok=True)
out.write_bytes(instrumented)
entry = {"ancestor_kind": "production", "ancestor_sha256": hashlib.sha256(original).hexdigest(),
         "sha256": hashlib.sha256(instrumented).hexdigest()}
boss_rel = "scripts/mp/world/venue_wrath_mp.gd"
boss_source = (root / "patch" / boss_rel).read_bytes()
boss_nl = b"\r\n" if b"\r\n" in boss_source else b"\n"
key = b"func _begin_wrath_attack(move: String, peer: int) -> void:"
assert boss_source.count(key) == 1
traced = boss_source.replace(key, key + boss_nl + b'\tprint("WRATH_CAST ", JSON.stringify([Util.Player().get_meta("wrath_measure", ""), Engine.get_physics_frames(), move, peer]))')
boss_out = destination / "patch" / boss_rel
boss_out.parent.mkdir(parents=True, exist_ok=True)
boss_out.write_bytes(traced)
boss_entry = {"ancestor_kind": "production", "ancestor_sha256": hashlib.sha256(boss_source).hexdigest(),
              "sha256": hashlib.sha256(traced).hexdigest()}
(destination / "manifest.json").write_text(json.dumps({"files": {rel: entry, boss_rel: boss_entry}}, indent=2)+"\n", encoding="utf8")
