"""Create the logging-only NPC melee overlay for build_overlay.py --diagnostic-overlay."""
import argparse
from pathlib import Path

from common import REPO, sha, write


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("--contact-matrix", action="store_true", help="Also observe projectiles, local damage calls, and status changes")
    parser.add_argument("--melee-wall", action="store_true", help="Observe each native impact and its damage dispatch during the solid-cover matrix")
    args = parser.parse_args()
    output = args.output
    rel = "scripts/mp/npc/npc_net.gd"
    source = REPO / "patch" / rel
    dest = output / "patch" / rel
    body = source.read_text(encoding="utf8")
    marker = "\t\t\tsession().damage_player(target_peer, dmg, slow_multiplier"
    if body.count(marker) != 1:
        raise ValueError("Review the NPC melee damage callback before instrumenting it")
    log = '\t\t\tprint("ATTACK_MELEE_HIT ",JSON.stringify([Time.get_unix_time_from_system(),str(npc.get_path()),str(npc.state_machine.get_current_node()),attack_peer,target_peer,dmg]))\n'
    dest.parent.mkdir(parents=True, exist_ok=True)
    if args.melee_wall:
        start = "\t\tif not _attack_target_is_current(attack_peer): return"
        index = body.index(start, body.index("func melee_attack("))
        impact = ('\t\tif npc.has_meta("wall_case"):\n'
                  '\t\t\tprint("WALL_IMPACT ", JSON.stringify([npc.get_meta("wall_case"), delay, has_los(), '
                  'npc._can_melee_attack(range_override), _attack_target_is_current(attack_peer), '
                  'not npc._attack_interrupted(serial), damage]))\n')
        body = body[:index] + impact + body[index:]
        log = ('\t\t\tif npc.has_meta("wall_case"):\n'
               '\t\t\t\tprint("WALL_DELIVER ", JSON.stringify([npc.get_meta("wall_case"), delay, dmg]))\n')
    body = body.replace(marker, log + marker)
    if args.contact_matrix and not args.melee_wall:
        spawn = "\tvar projectile = npc.range_attack_entity.instantiate()"
        observer = '\tprint("CONTACT_PROJECTILE ",JSON.stringify([Time.get_unix_time_from_system(),str(npc.get_path()),proj_id,target_id,npc.range_attack_entity.resource_path]))'
        if body.count(spawn) != 1:
            raise ValueError("Review the projectile launch callback before instrumenting it")
        body = body.replace(spawn, observer + "\n" + spawn)
    newline = "\r\n" if args.melee_wall and b"\r\n" in source.read_bytes() else "\n"
    with dest.open("x", encoding="utf8", newline=newline) as f:
        f.write(body)
    files = {rel: {"ancestor_kind": "production", "ancestor_sha256": sha(source), "sha256": sha(dest)}}
    if args.contact_matrix or args.melee_wall:
        rel = "scripts/player/player.gd"
        source = REPO / "patch" / rel
        dest = output / "patch" / rel
        dest.parent.mkdir(parents=True, exist_ok=True)
        lines = source.read_text(encoding="utf8").splitlines()
        for method, fields in (("take_damage", "[damage,damage_type,source,get_health()]"),
                               ("set_status_effect", "[ailment,enable,duration]")):
            matches = [i for i, line in enumerate(lines) if line.startswith("func " + method + "(")]
            if len(matches) != 1:
                raise ValueError("Review the player callback: " + method)
            lines.insert(matches[0]+1, f'\tprint("CONTACT_PLAYER_{method.upper()} ",JSON.stringify([Time.get_unix_time_from_system(),{fields}]))')
        with dest.open("x", encoding="utf8", newline="\n") as f:
            f.write("\n".join(lines)+"\n")
        files[rel] = {"ancestor_kind":"production", "ancestor_sha256":sha(source), "sha256":sha(dest)}
    write(output / "manifest.json", {"files": files})


if __name__ == "__main__":
    main()
