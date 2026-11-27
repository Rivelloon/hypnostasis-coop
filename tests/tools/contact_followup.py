"""Index paired enemy follow-up samples from the private run_case outputs."""
import argparse
import hashlib
import json
from pathlib import Path


def fingerprint(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def rounded_event(event, start):
    return [round(event[1] - start, 3), *event[2:]]


def endpoint(path):
    windows = {}
    blocks = []
    current = None
    for line in path.read_text(encoding="utf8", errors="replace").splitlines():
        tag, _, raw = line.partition(" ")
        if tag in ("DETAIL_BLOCK", "SCRIPT", "SCRIPT_ERROR") and (tag == "DETAIL_BLOCK" or "ERROR" in line):
            blocks.append(line[:230])
        if not raw.startswith("["):
            continue
        try:
            v = json.loads(raw)
        except ValueError:
            continue
        if tag == "CONTACT_OPEN":
            current = {"open": v, "rows": [], "meta": [], "events": [], "damage": [], "status": [],
                       "hits": [], "rules": [], "closed": False}
            if v[0] in windows:
                raise ValueError("Duplicate follow-up sample " + v[0])
            windows[v[0]] = current
        elif current:
            if tag == "CONTACT_CLOSE" and current["open"][0] == v[0]:
                current["closed"] = True
                current = None
            elif tag == "CONTACT_SAMPLE":
                current["rows"].append(v)
            elif tag == "DETAIL_STATE":
                current["meta"].append(v)
            elif tag == "DETAIL_PROJECTILE_RULE":
                current["rules"].append(v[1:])
            elif tag == "CONTACT_PLAYER_TAKE_DAMAGE":
                current["damage"].append(v)
            elif tag == "CONTACT_PLAYER_SET_STATUS_EFFECT" and v[1][1]:
                current["status"].append(v)
            elif tag == "ATTACK_MELEE_HIT" and v[1] == "/root/World/" + current["open"][2]:
                current["hits"].append(v)
            elif tag in ("DETAIL_SWAP","DETAIL_END","DETAIL_WEAPON","DETAIL_BORN","DETAIL_CONTACT","DETAIL_EXIT","CONTACT_INTERCEPT"):
                current["events"].append((tag,v))
    return windows, blocks


def summarize(w):
    start = w["open"][1]
    meta = w["meta"]
    events = w["events"]
    samples = w["rows"]
    outcome = {"closed": w["closed"], "observed": bool(meta), "path": w["open"][2]}
    if not meta:
        return outcome
    outcome["initial"] = [*meta[0][2][:5], meta[0][3]]
    finish = [e for tag, e in events if tag == "DETAIL_END"]
    outcome["last_actor_sample"] = [*meta[-1][2][:5], meta[-1][3]]
    if finish:
        outcome["end_after_actor_removal"] = rounded_event(finish[-1],start)
    outcome["poses"] = sorted({x[2][0] for x in samples if x[2][0]})
    outcome["status_enabled"] = sorted({x[1][0] for x in w["status"]})
    changes = {}
    for _, _, state, _ in meta:
        for k, value in state[-1].items():
            if isinstance(value, float) and k not in ("energy", "_hit_count"):
                continue
            seen = changes.setdefault(k, [])
            if value not in seen:
                seen.append(value)
    outcome["fields_seen"] = changes
    outcome["hp_losses"] = [[round(y[1]-start,3),round(x[2][2]-y[2][2],2),y[2][0],round(y[3],2)]
                            for x,y in zip(samples,samples[1:]) if y[2][2]<x[2][2]]
    outcome["melee_deliveries"] = [[round(x[0]-start,3),x[2],"host" if x[4]==1 else "guest",x[5]] for x in w["hits"]]
    outcome["swap"] = [rounded_event(e,start) for tag,e in events if tag=="DETAIL_SWAP"]
    outcome["weapon"] = [rounded_event(e,start) for tag,e in events if tag=="DETAIL_WEAPON"]
    outcome["projectile_rules"] = [list(x) for x in sorted({tuple(e) for e in w["rules"]},key=str)]
    outcome["spawned"] = sorted({e[2].rsplit("/",1)[-1] for tag,e in events if tag=="DETAIL_BORN"})
    contacts = []
    for tag, e in events:
        if tag != "DETAIL_CONTACT":
            continue
        body = e[4]
        contact = [round(e[1]-start,3),e[2].rsplit("/",1)[-1],e[3],body.rsplit("/",1)[-1]]
        if body.endswith("/Player"):
            nearby = [round(v[1][0],2) for v in w["damage"] if abs(v[0]-e[1])<=.08]
            contact.append(nearby)
        contacts.append(contact)
    outcome["collisions"] = contacts
    return outcome


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root",type=Path,required=True)
    parser.add_argument("--output",type=Path,required=True)
    args=parser.parse_args()
    runs = {}
    for case in sorted(args.root.glob("contact-run-measure-*-?")):
        if not (case/"result.json").exists():
            continue
        spec=json.loads((case/"case_spec.json").read_bytes())
        result=json.loads((case/"result.json").read_bytes())
        assert spec["mute_audio"] and all(not m["gpu"] for m in spec["members"])
        entry={"seed_sha256":spec["members"][0]["checkpoint_checks"][0]["sha256"],
               "headless_muted":True, "scope":spec["args"],"collection_finished":result["pass"],
               "spec_sha256":fingerprint(case/"case_spec.json"),"endpoints":{}}
        for role in ("host","guest"):
            log=case/role/"logs/process.log"
            windows,blocked=endpoint(log)
            entry["endpoints"][role]={"log_sha256":fingerprint(log),"blocks":blocked,
                                      "samples":{k:summarize(w) for k,w in windows.items()}}
        runs[case.name]=entry
    args.output.write_text(json.dumps({"build":26923420,"schema":"followup-1",
        "scope":"Paired local processes. Collisions list native body_entered reports. Near-in-time incoming damage is a candidate correlation. HP losses use own player sampling. No automatic acceptance.", "runs":runs},
        ensure_ascii=False,separators=(",",":"))+"\n",encoding="utf8")


if __name__ == "__main__":
    main()
