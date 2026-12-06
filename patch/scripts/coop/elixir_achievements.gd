extends "res://scripts/coop/account_awards.gd"

const IDS := {"elixir_red": SteamWorks.ACH.RED_ELIXIR, "elixir_green": SteamWorks.ACH.GREEN_ELIXIR}

static func valid_awards(proofs: Variant) -> Dictionary:
	var found := {}
	if proofs is Dictionary:
		for award in IDS.values():
			if proofs.get(award) is bool and proofs[award]: found[award] = true
	return found

static func from_checkpoint(body: Dictionary) -> Dictionary:
	var found := valid_awards(body.reward_ledger.get("elixir_brews", {}))
	for part in body.players.values():
		found.merge(valid_awards(part.receipts.get("elixir_brews", {})))
		for file in part.files:
			if file != "inventory" and not str(file).begins_with("storage"): continue
			for line in str(part.files[file]).split("\n", false):
				var row = JSON.parse_string(line)
				if row is Dictionary and IDS.has(row.get("filename")) and not row.get("is_note", false) and row.get("quantity", 1) > 0:
					found[IDS[row.filename]] = true
	var lines := str(body.host.data).split("\n")
	if lines.size() < 4: return found
	var world = JSON.parse_string(lines[3])
	if not world is Dictionary: return found
	for scene in ["sewer1", "sewer2", "sulfur_pit3"]:
		for row in world.get(scene, {}).get("state", []):
			if not row is Dictionary: continue
			if scene == "sewer1" and row.get("path") == "/root/World/NPCs/afflicted" and row.get("_is_unlocked") == true:
				found[IDS.elixir_green] = true
			if ((scene == "sewer2" and row.get("path") == "/root/World/NPC/cultist") or (scene == "sulfur_pit3" and row.get("path") == "/root/World/NPCs/cultist")) and row.get("_has_consumed_red_elixir") == true:
				found[IDS.elixir_red] = true
	return found

func reconcile(steam: Node, saves: Node, party: Dictionary) -> void:
	reconcile_account(steam, saves, party, "elixir", IDS.values(), saves.saved_elixir_awards)
