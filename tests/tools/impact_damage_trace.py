"""Generate the logging-only player overlay used by verify_impact_roles.py."""
import hashlib
import json
import sys
from pathlib import Path

root = Path(__file__).resolve().parents[2]
destination = Path(sys.argv[1])
relative = "scripts/player/player.gd"
original = (root / "patch" / relative).read_bytes()
newline = b"\r\n" if b"\r\n" in original else b"\n"
anchor = b"\tset_health(get_health() - damage)"
assert original.count(anchor) == 1
trace = newline.join((
    b'\tvar impact_before: float = get_health()',
    anchor,
    b'\tif has_meta("contact_measure"):',
    b'\t\tprint("IMPACT_HP ", JSON.stringify([get_meta("contact_measure"), Time.get_unix_time_from_system(), damage, damage_type, source, impact_before, get_health()]))',
))
instrumented = original.replace(anchor, trace)
output = destination / "patch" / relative
output.parent.mkdir(parents=True, exist_ok=True)
output.write_bytes(instrumented)
entry = {"ancestor_kind": "production", "ancestor_sha256": hashlib.sha256(original).hexdigest(),
         "sha256": hashlib.sha256(instrumented).hexdigest()}
(destination / "manifest.json").write_text(json.dumps({"files": {relative: entry}}, indent=2) + "\n", encoding="utf8")
