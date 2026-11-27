"""Verify native hit callbacks and receiving player logs against both moving-wall phases."""
import json
import re
from pathlib import Path


def records(log, prefix):
    for line in log.splitlines():
        if line.startswith(prefix):
            yield json.loads(line[len(prefix):])


def receipts(log):
    current = None
    found = {}
    for line in log.splitlines():
        if line.startswith("NATURAL_LOCAL "):
            label, _ = json.loads(line.removeprefix("NATURAL_LOCAL "))
            key, boundary = label.rsplit("/", 1)
            current = key if boundary == "before" else None
            if current:
                found[current] = []
        elif current and line.startswith("MPSession: took "):
            found[current].append(int(re.search(r"took (\d+) damage from NPC", line)[1]))
    return found


def inspect(run):
    logs = [(run / role / "logs/process.log").read_text(encoding="utf8", errors="replace")
            for role in ("host", "guest")]
    driver = (run / "packed_inputs/scripts/coop/melee_wall_case.gd").read_text(encoding="utf8")
    catalog = json.loads("{" + driver.split("const MOVES := {", 1)[1].split("\n}", 1)[0].strip().rstrip(",") + "}")
    spec = json.loads((run / "case_spec.json").read_bytes())
    jobs = next(a.split("=", 1)[1].split(";") for a in spec["args"] if a.startswith("--contact-jobs="))
    states = {}
    for actor, names in records(logs[0], "WALL_STATES "):
        states.setdefault(actor, set()).update(names)
    impacts, sends, vitals = {}, {}, {}
    for prefix, dest in [("WALL_IMPACT ", impacts), ("WALL_DELIVER ", sends), ("WALL_HEALTH ", vitals)]:
        for key, *values in records(logs[0], prefix):
            dest.setdefault(key, []).append(values)
    endpoints = [receipts(log) for log in logs]
    results = {}
    for actor in jobs:
        authored = catalog[actor].copy()
        default = authored.pop("*", None)
        if default:
            for move in sorted(states.get(actor, [])):
                authored.setdefault(move, default)
        results[actor] = {}
        selected = next((a.split("=", 1)[1] for a in spec["args"] if a.startswith("--wall-move=")), None)
        if selected and selected not in authored:
            results[actor][selected] = {"errors": ["requested move missing"]}
        if not authored:
            results[actor]["(missing actor or animation states)"] = {"errors": ["no moves"]}
        for move, times in authored.items():
            if selected and move != selected:
                continue
            rows, errors = [], []
            for role in (1, 2):
                for phase in (0, 1):
                    key = f"{actor}/{move}/{role}/{phase}"
                    ticks = impacts.get(key, [])
                    transmitted = sends.get(key, [])
                    health = sorted(vitals.get(key, []))
                    received = [end.get(key) for end in endpoints]
                    clear = [bool((i + phase) % 2) for i in range(len(times))]
                    expected_delays = [t for t, opened in zip(times, clear) if opened]
                    actual_delays = [round(i[0], 3) for i in ticks]
                    faults = []
                    if actual_delays != times:
                        faults.append("hit schedule")
                    if [i[1] for i in ticks] != clear:
                        faults.append("cover at impact")
                    if not all(all(i[2:5]) for i in ticks):
                        faults.append("range, target or interruption")
                    if [round(i[0], 3) for i in transmitted] != expected_delays:
                        faults.append("authority dispatch")
                    if received[2-role] != [] or received[role-1] != [hit[1] for hit in transmitted]:
                        faults.append("endpoint delivery")
                    if len(health) != 2 or any(h[3] != role or ((h[1] > h[2]) != bool(h[0] == role and expected_delays)) or h[2] > h[1] for h in health):
                        faults.append("endpoint HP or target")
                    if faults:
                        errors.append([role, phase, faults])
                    rows.append({"role": role, "phase": phase, "hits": ticks, "sent": transmitted,
                                 "received": received, "hp": health})
            results[actor][move] = {"times": times, "trials": rows, "errors": errors}
    return results


if __name__ == "__main__":
    import argparse

    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("run", type=Path)
    parser.add_argument("--json", action="store_true")
    args = parser.parse_args()
    result = inspect(args.run)
    if args.json:
        print(json.dumps(result, ensure_ascii=False))
    else:
        for actor, moves in result.items():
            bad = {k: v["errors"] for k, v in moves.items() if v["errors"]}
            print(actor, len(moves), bad or "PASS")
    raise SystemExit(int(any(m["errors"] for moves in result.values() for m in moves.values())))
