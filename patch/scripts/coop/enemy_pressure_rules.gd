extends RefCounted
## Normal difficulty v1. Entries are author-map anchors, not random spawn points.
const VERSION := 1
const ORDINARY := ["ghoul", "ghoul_female", "infested", "folded", "bound", "creation", "rotten", "addiction", "schizo", "paranoia", "writhe", "alcoholic", "cultist", "duality", "dysmorphia", "hanged", "hollow", "slug", "torcher", "anemone"]
const HEAVY := ["brute", "driller", "grinder", "cure", "butcher", "hatred", "cradle"]
const SMALL := ["leech", "mishap"]
const BOSSES := {"abomination":[1.6,2.1,2.6], "vicar":[1.5,1.95,2.4], "surgeon":[1.6,2.1,2.6], "dark_beast":[1.5,1.95,2.4], "masked_wrath":[1.6,2.1,2.6], "butcher_rabbit":[1.25,1.5,1.75], "butcher_bear":[1.25,1.5,1.75], "butcher_frog":[1.25,1.5,1.75]}
const ADD_RESOURCES := ["res://entities/npc/ghoul.tscn", "res://entities/npc/infested.tscn", "res://entities/npc/folded.tscn", "res://entities/npc/mishap.tscn"]
# Only these exact original instances may seed additions. Runtime floor, edge,
# clearance, navigation, nearby-door/player/enemy checks must also all pass.
const ENCOUNTERS := {
	"res://scenes/parking_lot/parking_lot1.scn": [["parking_squad1","NPCs/squad1/ghoul","ghoul"],["parking_squad4","NPCs/squad4/ghoul7","ghoul"]],
	"res://scenes/parking_lot/parking_lot2.scn": [["parking_lower","NPCs/ghoul2","ghoul"]],
	"res://scenes/community_center/community_center1.tscn": [["community_folded","NPCs/folded4","folded"]],
	"res://scenes/slaughterhouse/slaughterhouse1.scn": [["slaughter_folded","NPCs/folded5","folded"]],
	"res://scenes/sewer/sewer1.tscn": [["sewer_a_pair","NPCs/infested2","infested"]],
	"res://scenes/sewer/sewer2.tscn": [["sewer_b_workshop","NPC/infested3","infested"]],
	"res://scenes/sewer/sewer2a.tscn": [["sewer_b_lower","NPCs/infested5","infested"]],
	"res://scenes/cave/cave3.scn": [["cave_mishap","NPCs/mishap4","mishap"]],
	"res://scenes/abyss/abyss1.tscn": [["abyss_ghoul","NPCs/ghoul","ghoul"]]
}

static func kind(n: Node) -> String:
	var resource: String = n.scene_file_path.get_file().get_basename()
	if BOSSES.has(resource): return resource
	var script: Script = n.get_script()
	while script != null:
		var path: String = script.resource_path
		if path.begins_with("res://scripts/npc/"):
			return path.get_file().get_basename()
		script = script.get_base_script()
	return resource

static func multiplier(kind_name: String, members: int, open: bool = false) -> float:
	if members < 2: return 1.0
	var i := clampi(members,2,4)-2
	if BOSSES.has(kind_name): return BOSSES[kind_name][i]
	if HEAVY.has(kind_name): return [1.5,1.85,2.2][i]
	if ORDINARY.has(kind_name): return [1.35,1.45,1.5][i] if open else [1.3,1.55,1.8][i]
	# Personal, scripted, explosive, summoning, tiny and unknown enemies retain
	# author rules. In particular no hard-only Negative/Negative2 additions.
	return 1.0
