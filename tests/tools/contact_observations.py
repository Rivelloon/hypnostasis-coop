"""Summarize two-endpoint native attack logs. Collection alone never passes a row."""
import argparse
import hashlib
import json
from pathlib import Path
import math


def tag(line):
    name, _, raw = line.partition(" ")
    if raw.startswith("["):
        try:
            return name, json.loads(raw)
        except ValueError:
            pass
    return "", []


def endpoint(path):
    windows = []
    active = None
    hard = False
    previous_line = ""
    blocked = []
    for line in path.read_text(encoding="utf8", errors="replace").splitlines():
        key, event = tag(line)
        if key == "CONTACT_SPECIMEN":
            hard = bool(event[3])
        if key == "CONTACT_BLOCK":
            blocked.append(event)
        if key == "CONTACT_OPEN":
            active = {"open": event, "rows": [], "hits": [], "cross": [], "shots": [],
                      "incoming": [], "collisions": [], "effects": [], "intercepts": [], "hard": hard, "closed": False}
            windows.append(active)
        elif key == "CONTACT_CLOSE":
            if active and event[0] == active["open"][0]:
                active["closed"] = True
            active = None
        elif active:
            field = {"CONTACT_SAMPLE": "rows", "ATTACK_MELEE_HIT": "hits", "CONTACT_CROSS": "cross",
                     "CONTACT_PROJECTILE": "shots", "CONTACT_PLAYER_TAKE_DAMAGE": "incoming",
                     "CONTACT_INTERCEPT": "intercepts", "CONTACT_COLLISION": "collisions", "CONTACT_PLAYER_SET_STATUS_EFFECT": "effects"}.get(key)
            if field:
                if field=="incoming":
                    event.append(previous_line.startswith("MPSession: took "))
                active[field].append(event)
        previous_line = line
    return windows, blocked


def paired(host, guest):
    if not host["closed"] or not guest["closed"] or not host["rows"] or not guest["rows"]:
        return None
    if host["open"][0] != guest["open"][0] or host["open"][2] != guest["open"][2] or abs(host["open"][1]-guest["open"][1])>2:
        return None
    key = host["open"][0]
    path = "/root/World/" + host["open"][2]
    peer = guest["open"][3]
    def role(pid):
        return {0: "none", 1: "host", peer: "guest"}.get(pid, "other")
    result = {"case": key, "observed_path": host["open"][2]}
    for label, w in (("host", host), ("guest", guest)):
        rows = w["rows"]
        falls = [(i, r) for i, r in enumerate(rows) if i and r[2][2] < rows[i-1][2][2]]
        result[label] = {
            "poses": sorted(set(r[2][0] for r in rows) - {""}),
            "hp_start_end": [rows[0][2][2], rows[-1][2][2]],
            "losses": [[r[2][0], role(r[2][1]), round(rows[i-1][2][2]-r[2][2],2),
                        round(r[3],2),round(r[4],2)] for i,r in falls],
            "incoming_type_source_amount": [[x[1][1],x[1][2],round(x[1][0],2)] for x in w["incoming"]],
            "status_enabled": sorted(set(x[1][0] for x in w["effects"] if len(x[1])==3 and x[1][1])),
        }
    result["common_poses"] = sorted(set(result["host"]["poses"]) & set(result["guest"]["poses"]))
    matched = []
    cross_checks = []
    for t, owner, pose, captured, victim, damage in host["hits"]:
        if owner!=path or captured!=victim or victim not in (1,peer):
            continue
        dest = host if victim==1 else guest
        other = guest if victim==1 else host
        delivered = [x for x in dest["incoming"] if 0<=x[0]-t<.3 and x[1][2]==1]
        for x in delivered:
            previous = [r for r in dest["rows"] if r[1]<x[0] and x[0]-r[1]<.3]
            after = [r for r in dest["rows"] if x[0]<=r[1]<x[0]+.16]
            if not previous or not after or previous[-1][2][2]<=min(r[2][2] for r in after):continue
            expected = math.floor(damage*1.5+.5) if dest["hard"] else damage
            if abs(expected-x[1][0])>.01 or not x[2]:continue
            if pose not in result["common_poses"]:continue
            matched.append([pose,role(victim),expected])
            cross = [c for c in host["cross"] if 0<t-c[1]<2.5 and c[2]==victim and c[3]>c[5]>c[4]]
            if not cross or victim!=peer:break
            c=cross[-1]
            at_hit=[r for r in host["rows"] if abs(r[1]-t)<.15 and r[2][0]==pose and r[2][1]==peer and r[3]<r[4]]
            agreed=[r for r in guest["rows"] if abs(r[1]-x[0])<.15 and r[2][0]==pose and r[2][1]==peer and r[4]<r[3]]
            if at_hit and agreed and not any(c[1]<=h[0]<=x[0]+.15 for h in other["incoming"]):
                cross_checks.append([pose,expected,round(t-c[1],3),round(at_hit[0][3],2),round(at_hit[0][4],2)])
            break
    result["attributed_melee"] = matched
    result["closer_host_guest_still_hit"] = cross_checks
    shots = lambda w: {(x[2],x[3],x[4]) for x in w["shots"] if x[1]==path}
    result["paired_projectiles"] = [[sid,role(pid),asset.split("/")[-1]] for sid,pid,asset in sorted(shots(host)&shots(guest))]
    result["interceptions_after_launch"] = [[x[2].split("/")[-1],x[3],round(x[4],2),round(x[5],2),round(x[6],2)] for x in host["intercepts"]]
    result["collision_observations"] = [[lab,x[2].split("/")[-1],x[3].split("/")[-1]] for lab,w in (("host",host),("guest",guest)) for x in w["collisions"]]
    return result


def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--root",type=Path,required=True)
    ap.add_argument("--output",type=Path,required=True)
    args=ap.parse_args()
    doc={"build":26923420,"scope":"Bounded two-endpoint observations; see human checklist for acceptance and blockers.","runs":[]}
    for run in sorted(args.root.glob("contact-run-*-?")):
        if not (run/"result.json").exists():continue
        spec=json.loads((run/"case_spec.json").read_bytes())
        logs=[run/role/"logs/process.log" for role in ("host","guest")]
        if not all(p.exists() for p in logs):continue
        (hosts,blocked),(guests,_)=map(endpoint,logs)
        # A repeated animation key has its own record. Never borrow a sample from another run.
        pairs=[]
        boundary={}
        for role,path in zip(("host","guest"),logs):
            boundary[role]=[v for k,v in map(tag,path.read_text(encoding="utf8",errors="replace").splitlines()) if k=="CONTACT_BOUNDARY"]
        for a,b in zip(hosts,guests):
            row=paired(a,b)
            if row is not None:pairs.append(row)
        outcome=json.loads((run/"result.json").read_bytes())
        doc["runs"].append({"run":run.name,"label":spec["label"],"collection_finished":outcome["pass"],
            "headless":not any(m.get("gpu") for m in spec["members"]),"seed_sha256":spec["members"][0]["checkpoint_checks"][0]["sha256"],
            "scope":spec["scope"],"exit_codes":[m["exit_code"] for m in outcome["members"]],
            "log_sha256":[hashlib.sha256(p.read_bytes()).hexdigest() for p in logs],"blocked":blocked,"unpaired":[a["open"][0] for a,b in zip(hosts,guests) if a["closed"] and b["closed"] and bool(a["rows"])!=bool(b["rows"])],"boundary":boundary,"observations":pairs})
    args.output.write_text(json.dumps(doc,ensure_ascii=False,separators=(",",":"))+"\n", encoding="utf8")


if __name__=="__main__":
    main()
