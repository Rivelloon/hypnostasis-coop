extends RefCounted
## Team discovery witnesses. None of these operations grants inventory.
const SCENES := {
	"effigy_limbs": "community_center1_alt",
	"effigy_toy": "slaughterhouse4",
	"effigy_embryo": "cave3",
}
const ACHIEVEMENTS := {
	"effigy_limbs": SteamWorks.ACH.LIMBS_EFFIGY,
	"effigy_toy": SteamWorks.ACH.TOY_EFFIGY,
	"effigy_embryo": SteamWorks.ACH.EMBRYO_EFFIGY,
}

static func source_matches(scene: String, path: String, item: String) -> bool:
	return SCENES.get(item) == scene and path == "PickUps/" + item

static func checkpoint_discoveries(body: Dictionary) -> Dictionary:
	var found := {}
	var recorded = body.reward_ledger.get("effigy_discoveries", {})
	if recorded is Dictionary:
		for item in SCENES:
			if recorded.get(item) == true: found[item] = true
	# In old saves the one physical item may be in an absent teammate's pack,
	# storage, or the altar. Only positive, typed evidence counts.
	for part in body.players.values():
		var altar = part.player.get("_altar_effigy", "")
		if SCENES.has(altar): found[altar] = true
		for file in part.files:
			if file != "inventory" and not str(file).begins_with("storage"): continue
			for line in str(part.files[file]).split("\n", false):
				var row = JSON.parse_string(line)
				if row is Dictionary and SCENES.has(row.get("filename", "")) and row.get("is_note", false) != true and row.get("quantity", 1) > 0:
					found[row.filename] = true
	# Authored pickup removal survives placing, consuming, or dropping the item.
	var lines: PackedStringArray = str(body.host.data).split("\n")
	if lines.size() < 4: return found
	var world = JSON.parse_string(lines[3])
	if not world is Dictionary: return found
	for item in SCENES:
		for row in world.get(SCENES[item], {}).get("state", []):
			if row.get("deleted") == true and row.get("path") == "/root/World/PickUps/" + str(item):
				found[item] = true
				break
	return found

static func reconcile(steam: Node, discoveries: Dictionary, confirmed: Dictionary) -> void:
	if not steam.achievements_enabled: return
	for item in ACHIEVEMENTS:
		if discoveries.has(item) and not confirmed.has(item) and steam.unlock_achievement(ACHIEVEMENTS[item]):
			confirmed[item] = true
