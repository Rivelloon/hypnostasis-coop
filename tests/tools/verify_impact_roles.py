"""Compare the paired headless logs, damage events, collision bodies and despawns."""
import hashlib
import json
import sys
from pathlib import Path


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def verify(folder, frog):
    def read(name):
        return json.loads((folder / name).read_bytes())

    assert read("result.json")["pass"]
    spec = read("case_spec.json")
    result = {"case": spec["label"], "save": spec["members"][0]["checkpoint_checks"][0],
              "pck_sha256": read("run.json")["pck_sha256"], "result_sha256": sha(folder / "result.json"),
              "log_sha256": {}, "trials": {}}
    for role in ("host", "guest"):
        path = folder / role / "logs/process.log"
        result["log_sha256"][role] = sha(path)
        events = {}
        for line in path.read_text(encoding="utf8", errors="replace").splitlines():
            tag, _, value = line.partition(" ")
            if tag.startswith(("DETAIL_", "IMPACT_HP", "CONTACT_INTERCEPT")) and value.startswith("["):
                row = json.loads(value)
                if isinstance(row[0], str):
                    events.setdefault((row[0], tag), []).append(row)
        jobs, = (a.split("=", 1)[1] for a in spec["args"] if a.startswith("--contact-jobs="))
        for key in jobs.split(";"):
            def rows(tag):
                return events.get((key, tag), [])

            end, = rows("DETAIL_END")
            trial = result["trials"].setdefault(key, {})
            hits = [r for r in rows("IMPACT_HP") if r[3:5] == [4 if frog else 11, 1]]
            summary = {"direct_hp": [[r[5], r[6]] for r in hits]}
            trial[role] = summary
            if frog:
                shooter = "host" if key.endswith("-host") else "guest"
                inside = "both" in key or role == shooter
                assert not end[7] and end[3:6] == [True, False, False], (key, role, end)
                assert len(hits) == int(inside) and all(r[5] > r[6] for r in hits), (key, role, hits)
                assert inside or end[2] == 100, (key, role, end)
                states = [r for r in rows("DETAIL_STATE") if abs(r[3]-end[6]) < .08
                          and r[2][-1].get("in_sphere") == inside and (not inside or r[2][-1]["blast_clear"])]
                assert states, (key, role, "no matching geometry")
                summary.update(distance_m=round(end[6], 2), inside=inside, frog_removed=True)
                if role == shooter:
                    shot, = rows("DETAIL_WEAPON")
                    armed, = rows("DETAIL_ARMED")
                    assert shot[3].endswith("/StaticBody3D") and armed[2] == end[9] + 1, (key, shot)
                    trial.update(shooter=shooter, weapon=armed[1], ammo=[armed[2], end[9]])
            else:
                front = "guest" if "reverse" in key else "host"
                if role == "host":
                    intercept, = rows("CONTACT_INTERCEPT")
                    pid = intercept[3]
                    touch, = [r for r in rows("DETAIL_CONTACT") if r[3] == pid and r[4].endswith(("/Player","/NpcBlocker"))]
                    assert touch[4].endswith("/Player" if front == "host" else "/NpcBlocker"), (key, touch)
                    trial.update(projectile=pid, front=front, contact_time=touch[1])
                pid = trial["projectile"]
                gone, = [r for r in rows("DETAIL_EXIT") if r[3] == pid]
                born, = [r for r in rows("DETAIL_BORN") if r[3] == pid]
                assert born[1] <= gone[1] and len(hits) == int(role == front), (key, role, hits)
                assert all(abs(r[1]-trial["contact_time"]) < .15 and abs(r[5]-r[6]-23) < .02 for r in hits)
                summary["impact_to_removal_ms"] = round((gone[1]-trial["contact_time"])*1000)
                children = [r[4] for r in rows("DETAIL_BORN") if r[2].endswith("/mishap.tscn")]
                assert children and len(children) == len(set(children)) and all("/Mishap_" in s for s in children)
                if role == "host":
                    trial["children"] = children
                else:
                    assert children == trial.pop("children")
                    trial["paired_ground_spawns"] = len(children)
                    del trial["contact_time"]
    return result


if __name__ == "__main__":
    frog_run, spit_run = map(Path, sys.argv[1:])
    print(json.dumps({"build": 26923420, "network": "Two local headless ENet processes, Dummy audio",
                      "frog": verify(frog_run, True), "spit": verify(spit_run, False)}, indent=2))
