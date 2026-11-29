"""Compare the old B checkpoint with both live endpoints after wallet/tutorial migration."""
import argparse
import json
import re
from pathlib import Path


def verify(run):
    base = run / "host/Roaming/HypnostasisCoop"
    body = json.loads(json.loads((base / "mp_save0.save").read_bytes())["payload"])
    wallet = body["team_wallet"]
    members = body["players"]
    if wallet["version"] != 1 or len(members) != 2:
        raise ValueError("Expected the reviewed two-person v1 wallet fixture")

    expected_wallet = dict(wallet, version=2, opening_balance=wallet["balance"],
                           balances=dict.fromkeys(members, wallet["balance"]), stocks={},
                           scarab_opening=0, scarabs=dict.fromkeys(members, 0))
    log = (run / "host/logs/process.log").read_text(encoding="utf-8")
    results = {}
    for role in ("host", "guest"):
        sample = json.loads((base / f"slot3_live_{role}.json").read_bytes())
        player = members[sample["identity"]]
        match = re.search(rf"^SLOT3_CHECK {role} (.+?) hp=", log, re.MULTILINE)
        if not match:
            raise ValueError(f"Missing original restore checks for {role}")
        checks = json.loads(match.group(1))
        checks["narrative"] = sample["narrative"] == dict(player["narrative"], tutorials={"lessons": {}, "seen": {}})
        checks["campaign_story"] = sample["story"] == dict(body["narrative_campaign"], tutorials={})
        if role == "host":
            checks["host_wallet"] = sample["wallet"] == expected_wallet
        if len(checks) != 12 or not all(value is True for value in checks.values()):
            raise ValueError(f"{role} restored state differs: {checks}")
        results[role] = checks
    raw = json.loads((run / "result.json").read_bytes())
    if raw["timed_out"] or raw["terminated"] or raw["infrastructure_error"] or any(row["errors"] for row in raw["members"]):
        raise ValueError("Incomplete engine run or script errors")
    return results


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("run", type=Path)
    print(json.dumps(verify(parser.parse_args().run), indent=2))
