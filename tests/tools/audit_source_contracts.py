"""Inventory ALL patch script-identity checks and authored Boss HUD families.

Static evidence only. Does not claim runtime coverage. Original sources stay local.
Unclassified identity consumers or uncovered Boss HUD types fail this audit.
"""
import argparse
import json
import re
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
# Explicit review dispositions, not an invitation to relax all exact checks.
REVIEW = {
    "scripts/coop/enemy_pressure_rules.gd": "scene resource or inheritance classification, unchanged balance table",
    "scripts/notes/map_player_marker.gd": "map resource equality, not actor script identity",
    "scripts/scenes/scene_gehenna.gd": "authored DiscoBall script equality; no injected replacement/descendant",
    "scripts/mp/session/item_gifts.gd": "EXACT original inventory-control injection; prevents repeated swap",
    "scripts/mp/session/shared_progress.gd": "nonempty knowledge resource path, not script identity",
    "scripts/mp/world/net_pickups.gd": "family-aware adoption of final pickup adapter",
    "scripts/mp/world/trigger_button_mp.gd": "talk classification traverses script inheritance",
    "scripts/effects/sulfur_projection.gd": "family-aware treasure classification fixes injected antique chest",
    "scripts/scenes/scene_slaughterhouse2.gd": "family-aware count fixes injected victim NPC",
    "scripts/scenes/scene_venue.gd": "authored Dolores haunt equality; no injected replacement/descendant",
    "scripts/mp/session/mp_scripts.gd": "EXACT original script-to-MP injection; chain conversion is adapter installation",
    "scripts/mp/world/net_throwables.gd": "EXACT original-to-MP throwable injection",
    "scripts/filesystem/fs.gd": "loading-screen scene-resource identity; not NPC adapter classification",
    "scripts/coop/source_identity.gd": "canonical inheritance traversal",
    "scripts/coop/boss_presentation.gd": "pure presentation family classification",
    "scripts/coop/boss_loot.gd": "family plus authored scene/path and generation",
    "scripts/coop/quest_consumption.gd": "family plus bound world and transaction generation",
    "scripts/coop/afflicted_elixir_transactions.gd": "family plus sewer NPC path and authored hidden wall",
    "scripts/coop/acolyte_red_elixir_transactions.gd": "family plus authored NPC/exit identity",
    "scripts/coop/rope_consumption.gd": "family plus garden scene and individual well",
    "scripts/coop/offering_transactions.gd": "family plus offering slot registration",
    "scripts/coop/tutorial_presenter.gd": "symbol family plus current scene/peer and lesson type",
    "scripts/coop/story_transition_policy.gd": "family plus authored route table",
    "scripts/coop/travel_coordinator.gd": "EXACT allowlist intentional; truth door uses separate consent service; wallet_greed explicitly included",
    "scripts/coop/reward_sources.gd": "EXACT original-to-adapter injection, do not inject again into descendants",
    "scripts/coop/purchase_coordinator.gd": "original injection exact; purchase authorization traverses base scripts",
    "scripts/coop/campaign_items.gd": "script reward classification traverses base scripts and checks item/quantity",
    "scripts/coop/narrative_journal.gd": "public NPC name classification traverses base scripts",
    "scripts/mp/session/level_injector.gd": "EXACT injection map intentional; Vicar capability uses inheritance",
    "scripts/mp/session/mp_saves.gd": "EXACT authorized loading scene intentional",
    "scripts/mp/session/mp_session.gd": "EXACT transition/subtitle scene recognition; resource-path map metadata",
    "scripts/mp/npc/npc_net.gd": "script path used for diagnostic tag, entity resource comparison is not script authorization",
    "scripts/mp/world/net_world_state.gd": "authored callback suffix plus Script/source identity",
}


def audit(source_dir, updated_source_dir=None):
    sources = {}
    for root in [source_dir] + ([updated_source_dir] if updated_source_dir else []) + [REPO / "patch"]:
        for path in root.rglob("*.gd"):
            sources[path.relative_to(root).as_posix()] = path.read_text(encoding="utf-8-sig")
    consumers, unknown, boss_types = [], [], []
    for rel, source in sources.items():
        lines = source.splitlines()
        hits = [{"line": i + 1, "text": line.strip()} for i, line in enumerate(lines)
                if "get_script()" in line or "get_base_script()" in line
                or ("resource_path" in line and any(op in line for op in ["==", "!=", ".ends_with", " in "]))]
        if hits:
            disposition = REVIEW.get(rel, "REVIEW REQUIRED")
            if rel.startswith(("addons/", "tools/")): disposition = "original editor/scatter utility: script construction or editor type filter"
            if rel.startswith("scripts/mp/test/"): disposition = "original diagnostic driver: script path logging"
            consumers.append({"path": rel, "disposition": disposition, "checks": hits})
            if disposition == "REVIEW REQUIRED":
                unknown.append(rel)
    for rel, source in sources.items():
        if rel.startswith("scripts/npc/") and any(x in source for x in ["enable_boss_healthbar", "set_boss_health"]):
            boss_types.append(Path(rel).stem)
    helper = sources["scripts/coop/boss_presentation.gd"]
    missing_bosses = [name for name in boss_types if f'"{name}":' not in helper]
    unsafe_callbacks = []
    for rel, source in sources.items():
        if not rel.startswith("scripts/mp/npc/"):
            continue
        match = re.search(r"func mp_on_health_synced\([^\n]*\n(.*?)(?=\nfunc |\n@rpc|\Z)", source, re.S)
        if match and "_custom_on_damage_taken" in match.group(1):
            unsafe_callbacks.append(rel)
    return {"scope": "static merged-original-and-patch identity consumer inventory and original HUD family coverage",
            "merged_script_count": len(sources), "consumers": consumers,
            "boss_types": sorted(boss_types), "unclassified_consumers": unknown,
            "missing_boss_families": missing_bosses, "damage_callbacks_used_for_replica_display": unsafe_callbacks,
            "pass": not (unknown or missing_bosses or unsafe_callbacks)}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source-dir", type=Path, required=True)
    parser.add_argument("--updated-source-dir", type=Path, help="Current-build changed/new original scripts, before patch overlay")
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    result = audit(args.source_dir, args.updated_source_dir)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_bytes((json.dumps(result, ensure_ascii=False, indent=2) + "\n").encode())
    print(json.dumps({k: v for k, v in result.items() if k != "consumers"}, ensure_ascii=False))
    raise SystemExit(0 if result["pass"] else 1)
