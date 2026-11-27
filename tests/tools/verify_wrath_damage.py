"""Compare actual debits and individual hit volumes across two native game logs."""
import argparse
import hashlib
import json
import math
from collections import defaultdict
from pathlib import Path


def vec(text):
    return tuple(map(float, text.strip("()").split(",")))


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def read_endpoint(path):
    trials = defaultdict(lambda: defaultdict(list))
    for line in path.read_text("utf8", errors="replace").splitlines():
        if line.startswith("WRATH_MEASURE "):
            tag, kind, frame, data = json.loads(line[14:])
            trials[tag][kind].append((frame, data))
        elif line.startswith("WRATH_DAMAGE "):
            tag, frame, amount, kind, source, before, after, pos = json.loads(line[13:])
            trials[tag]["debit"].append((frame, [amount, kind, source, before, after, pos]))
        elif line.startswith("WRATH_CAST "):
            tag, frame, move, peer = json.loads(line[11:])
            trials[tag]["cast"].append((frame, [move, peer]))
    return trials


def positions(rows, entity):
    return sorted(vec(data[2]) for _, data in rows["spawn"] if data[0] == entity)


def verify_run(folder):
    spec = json.loads((folder / "case_spec.json").read_bytes())
    suite = spec["label"]
    roles = ["host", "guest"]
    paths = [folder / role / "logs/process.log" for role in roles]
    logs = [read_endpoint(path) for path in paths]
    moves = {"wrath-sword": ["attack_summon"], "wrath-intercept": ["intercept"],
             "archangel-blades": ["attack_weapon1", "attack_weapon2", "attack_weapon3", "attack_excalibur"],
             "archangel-magic": ["attack_summon", "attack_ground", "excalibur_fire", "spell_teleport", "hyper_attack"]}[suite]
    results = []
    for move in moves:
        for target, role in enumerate(roles):
            tag = f"{suite}/{move}/{target + 1}"
            rows = [log[tag] for log in logs]
            checks = {}
            summary = {}
            for index, (name, row) in enumerate(zip(roles, rows)):
                checks[f"{name}_active"] = (len(row["begin"]) == len(row["end"]) == 1
                    and row["begin"][0][1][2:5] == [True, False, suite.startswith("archangel-")]
                    and row["end"][0][1][1] is True)
                inside = index != target if move=="intercept" else index == target
                direct = [(frame, data) for frame, data in row["debit"] if data[2] == 1]
                summary[name] = {"direct_hits": [[frame, *data[:5]] for frame, data in direct],
                                 "status_or_other": [[frame,*data[:3]] for frame,data in row["debit"] if data[2]!=1],
                                 "contacts": [[frame, *data[:2]] for frame, data in row["enter"]],
                                 "windups": row["cast"], "spawns": len(row["spawn"])}
                checks[f"{name}_actual_debits"] = all(abs(d[3]-d[4]-d[0]) < .02 for _,d in direct)
                if move in ("attack_ground", "excalibur_fire"):
                    flame = [(f,d) for f,d in direct if d[1] == 9]
                    checks[f"{name}_fire"] = (len(flame)>1 if inside else not flame)
                    areas = [d for _,d in row["area"] if d[0]=="particle_flame_pillar"]
                    entered = [d for _,d in row["enter"] if d[0]=="particle_flame_pillar"]
                    checks[f"{name}_fire_contact"] = (len(entered)==(1 if inside else 0) and bool(areas))
                    checks[f"{name}_fire_timing"] = (all(d[2:5]==[5,0.25,9] for d in areas) and
                        all(b[0]-a[0]>=15 for a,b in zip(flame,flame[1:])))
                    checks[f"{name}_other_direct"] = len(flame)==len(direct)
                elif move == "spell_teleport":
                    checks[f"{name}_no_direct_hit"] = not direct
                else:
                    count = 3 if move in ("attack_summon","intercept") else 1
                    amount = {"attack_weapon2":22, "attack_excalibur":25, "hyper_attack":35}.get(move,15)
                    checks[f"{name}_hits"] = len(direct)==(count if inside else 0) and all(d[:3]==[amount,2,1] for _,d in direct)
                    if move in ("attack_summon","intercept"):
                        entered = [(frame,d[1]) for frame,d in row["enter"] if d[0]=="projectile_holy_sword"]
                        spawned = [d[1] for _,d in row["spawn"] if d[0]=="projectile_holy_sword"]
                        checks[f"{name}_sword_receipts"] = (len(set(spawned))==len(spawned)==3 and
                            len(set(n for _,n in entered)) == len(entered) == len(direct) and
                            all(abs(f-g)<=1 and n in spawned for (f,n),(g,_) in zip(entered,direct)))
                if move not in ("spell_teleport","hyper_attack"):
                    expected={"excalibur_fire":"attack_excalibur","intercept":"attack_summon"}.get(move,move)
                    checks[f"{name}_single_windup"] = [d[0] for _,d in row["cast"]]==[expected]
            if move in ("attack_summon","intercept"):
                ids=[[d[1] for _,d in row["spawn"] if d[0]=="projectile_holy_sword"] for row in rows]
                struck=[d[1] for row in rows for _,d in row["enter"] if d[0]=="projectile_holy_sword"]
                checks["shared_ids_and_one_victim_per_sword"] = sorted(ids[0])==sorted(ids[1])==sorted(struck) and len(set(struck))==3
            if move in ("attack_ground","excalibur_fire"):
                actual = [positions(row,"particle_flame_pillar") for row in rows]
                preview = [positions(row,"particle_flame_pillar_prespawn") for row in rows]
                checks["same_flames"] = bool(actual[0]) and (move!="excalibur_fire" or len(actual[0])==5) and actual[0]==actual[1]==preview[0]==preview[1]
                summary["flames"] = len(actual[0])
            if move=="spell_teleport" and all(row["end"] and row["pose"] for row in rows):
                last = [vec(row["end"][-1][1][2]) for row in rows]
                seen = [[vec(d[1]) for _,d in row["pose"] if d[0]=="spell_teleport"] for row in rows]
                checks["repositioned"] = all(pts and math.dist(pts[0],last[i])>2 for i,pts in enumerate(seen))
                checks["same_destination"] = math.dist(*last)<.35
                summary["landing"] = last
            results.append({"move":move,"aimed_at":role,"inside":roles[1-target] if move=="intercept" else role,"passed":all(checks.values()),"failed_checks":[k for k,v in checks.items() if not v],"measurements":summary})
    game = json.loads((folder/"run.json").read_bytes())
    return {"case":suite,"native_collection_completed":json.loads((folder/"result.json").read_bytes())["pass"],
            "pck_sha256":game["pck_sha256"],"checkpoint":spec["members"][0]["checkpoint_checks"][0],
            "log_sha256":dict(zip(roles,map(digest,paths))),"trials":results}


if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("runs",nargs="+",type=Path)
    parser.add_argument("--output",type=Path,required=True)
    args=parser.parse_args()
    data=[verify_run(run) for run in args.runs]
    args.output.write_text(json.dumps(data,ensure_ascii=False,indent=2)+"\n",encoding="utf8")
    for run in data:
        print(run["case"],[(x["move"],x["inside"],x["failed_checks"]) for x in run["trials"] if not x["passed"]])
    raise SystemExit(int(any(not r["native_collection_completed"] or any(not t["passed"] for t in r["trials"]) for r in data)))
