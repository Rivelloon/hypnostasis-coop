extends "res://scripts/coop/account_awards.gd"

const IDS := {
	TransformationCircle.Symbol.AETHER: SteamWorks.ACH.AETHER_II,
	TransformationCircle.Symbol.SALT: SteamWorks.ACH.SALT_II,
	TransformationCircle.Symbol.SULFUR: SteamWorks.ACH.SULFUR_II,
	TransformationCircle.Symbol.LUNA: SteamWorks.ACH.LUNA_II,
}

static func from_levels(levels: Variant) -> Dictionary:
	var found := {}
	if levels is Dictionary:
		# Live Player data is Dictionary[Symbol, int]. Read its native keys;
		# serialized checkpoints instead use the decimal spelling of the enum.
		for key in levels:
			var symbol: int
			if key is int:
				symbol = key
			elif key is String and key.is_valid_int():
				symbol = key.to_int()
				if key != str(symbol): continue
			else:
				continue
			if not IDS.has(symbol): continue
			var level = levels[key]
			if (level is int or level is float) and level == 2:
				found[IDS[symbol]] = true
	return found

static func valid_awards(values: Variant) -> Dictionary:
	var found := {}
	if values is Dictionary:
		for id in IDS.values():
			if values.get(id) is bool and values[id]: found[id] = true
	return found

static func from_checkpoint(body: Dictionary) -> Dictionary:
	var found := valid_awards(body.reward_ledger.get("rune_upgrades", {}))
	for part in body.players.values():
		found.merge(from_levels(part.player.get("_symbol_levels", {})))
	return found

func reconcile(steam: Node, saves: Node, party: Dictionary) -> void:
	reconcile_account(steam, saves, party, "rune", IDS.values(), saves.saved_rune_awards)
