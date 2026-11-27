"""Rebuild bounded observations from the private ENet case directories."""
import argparse
import hashlib
import json
from itertools import groupby
from pathlib import Path


def read(path):
    return json.loads(path.read_bytes())


def changes(values):
    return [key for key, _ in groupby(values)]


def events(path):
    for line in path.read_text(encoding="utf8", errors="replace").splitlines():
        tag, _, raw = line.partition(" ")
        if tag not in {"GAP_EVENT", "GAP_BLOCK", "GAP_SAMPLE", "FIELD_GAP", "CONTACT_BLOCK",
                       "WINDOW_ARM", "WINDOW_EFFECT", "IMPACT_HP", "DETAIL_BORN", "DETAIL_CONTACT",
                       "DETAIL_STATE", "DETAIL_EXIT", "CAST_GEOMETRY"}:
            continue
        try:
            yield tag, json.loads(raw)
        except ValueError:
            continue


def actor_role(peer):
    return {-1: "no selector", 0: "none", 1: "host"}.get(peer, "guest")


def observation(key, pairs):
    samples = [row for tag, row in pairs if tag == "GAP_SAMPLE" and row[0] == key]
    ledger = {"samples": len(samples)}
    if samples:
        ledger["targets"] = changes(actor_role(row[3][1]) for row in samples)
        ledger["animation"] = changes(row[3][0] for row in samples)
        ledger["locks"] = changes(actor_role(row[3][2]) for row in samples)
        ledger["poisoned"] = changes(row[3][6] for row in samples)
        ledger["alive"] = changes(row[3][4] for row in samples)
    times = [row[1] for tag, row in pairs if row[0] == key and tag in ("WINDOW_ARM", "GAP_EVENT", "GAP_SAMPLE")]
    origin = min(times) if times else 0
    ledger["hp_debits"] = [[round(row[1]-origin, 3), *row[2:]] for tag, row in pairs if tag == "IMPACT_HP" and row[0] == key]
    effects = [row for tag, row in pairs if tag == "WINDOW_EFFECT" and row[0] == key]
    if effects and key.startswith("torcher:"):
        ledger["hurt_volume"] = [[round(row[1]-origin, 3), *row[2][:4]] for row in effects]
    if effects and key.startswith("anemone:"):
        ledger["hand_generations"] = changes(row[2][4] for row in effects)
        ledger["distinct_hand_instances"] = len({row[2][6] for row in effects if row[2][6] is not None})
        ledger["hand_travel"] = [row[2][5] for row in effects[::max(1,len(effects)//8)]]
    ledger["interventions"] = [[round(row[1]-origin, 3),row[2],row[3]] for tag, row in pairs
                               if tag == "GAP_EVENT" and row[0] == key and row[2] != "roles"]
    ledger["spawned"] = sorted({row[2] for tag, row in pairs if tag=="DETAIL_BORN" and row[0]==key})
    for entry in ledger["interventions"]:
        if entry[1].startswith("state ") and isinstance(entry[2],list) and len(entry[2])==4:
            entry[2][2]=actor_role(entry[2][2])
        elif entry[1]=="second cast":
            entry[2]=actor_role(entry[2])
    ledger["contacts"]=[[round(row[1]-origin,3),row[2],row[3],row[4].rsplit("/",1)[-1]]
                        for tag,row in pairs if tag=="DETAIL_CONTACT" and row[0]==key]
    ledger["removed"]=[[round(row[1]-origin,3),row[2],row[3]]
                       for tag,row in pairs if tag=="DETAIL_EXIT" and row[0]==key]
    if key.startswith("dolores_haunt:"):
        ledger["gaze_window"]=changes([row[2][-1].get(prop) for prop in ("catchable","looking","_harmless_window","_dead")]
                                      for tag,row in pairs if tag=="DETAIL_STATE" and row[0]==key)
    tracks = [row for tag,row in pairs if tag=="CAST_GEOMETRY" and row[0]==key]
    if tracks:
        ledger["cast_geometry"] = [
            [round(row[1]-origin,3), *row[2:-1], actor_role(row[-1])] for row in tracks
        ]
    ledger["arm_callback"] = [row[2] for tag, row in pairs if tag=="WINDOW_ARM" and row[0]==key]
    return ledger


def endpoint(log):
    pairs = list(events(log))
    keys = sorted({row[0] for tag, row in pairs if tag in ("GAP_SAMPLE","GAP_BLOCK","WINDOW_ARM","GAP_EVENT")})
    result = {"trials": {key: observation(key,pairs) for key in keys}}
    result["obstacles"] = [row for tag, row in pairs if tag in ("GAP_BLOCK","CONTACT_BLOCK")]
    local = [row[1][2] for tag, row in pairs if tag=="FIELD_GAP" and row[0]=="local_event"]
    if local:
        result["local"] = {"scene": changes(row[0] for row in local), "alive": changes(row[1] for row in local),
                           "health": changes(row[2] for row in local), "psychosis_level": changes(row[3] for row in local),
                           "hit_count": changes(row[6] for row in local), "friendly": changes(row[7] for row in local),
                           "target": changes(actor_role(row[8]) if row[8] is not None else None for row in local)}
    fields = []
    for tag, row in pairs:
        if tag != "FIELD_GAP" or row[0] in ("local_event", "asset_uid"):continue
        name, payload = row
        if name=="join_frame":
            payload=[*payload[:3], "none" if payload[3]==0 else ("self" if payload[3]==payload[4] else "other")]
        elif name in ("native_received","option_disconnect"):
            payload=payload[1:]
        elif name=="disconnect_endpoint":
            payload=True
        fields.append([name,payload])
    if fields:result["events"]=fields
    return result


def summarize(directory):
    specfile=directory/"case_spec.json"
    spec=read(specfile)
    result=read(directory/"result.json")
    return {"label":spec["label"],"case_sha256":hashlib.sha256(specfile.read_bytes()).hexdigest(),
            "checkpoint":spec["members"][0]["checkpoint_checks"][0],
            "finished_collection":result["pass"],"timed_out":result["timed_out"],
            "endpoints":{member["role"]:{"log_sha256":member["log_sha256"],
                                         **endpoint(directory/member["role"]/"logs/process.log")}
                         for member in result["members"]}}


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--runs",type=Path,required=True)
    parser.add_argument("--output",type=Path,required=True)
    args=parser.parse_args()
    ledger={}
    for directory in sorted(args.runs.glob("run-monster-*")):
        if directory.name.startswith("run-monster-gap-") or not (directory/"result.json").exists():continue
        ledger[directory.name.removeprefix("run-")]=summarize(directory)
    args.output.write_text(json.dumps(ledger,ensure_ascii=False,indent=1)+"\n",encoding="utf8",newline="\n")
    print(len(ledger),"case runs summarized")


if __name__=="__main__":
    main()

