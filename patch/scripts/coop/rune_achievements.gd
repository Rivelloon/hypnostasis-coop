extends RefCounted

const Store = preload("res://scripts/coop/checkpoint_store.gd")
const IDS := {
	TransformationCircle.Symbol.AETHER: SteamWorks.ACH.AETHER_II,
	TransformationCircle.Symbol.SALT: SteamWorks.ACH.SALT_II,
	TransformationCircle.Symbol.SULFUR: SteamWorks.ACH.SULFUR_II,
	TransformationCircle.Symbol.LUNA: SteamWorks.ACH.LUNA_II,
}

var _account := ""
var _witnessed := {}
var _persisted := {}
var _confirmed := {}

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
	if not steam.achievements_enabled or not steam.is_steam_enabled(): return
	var id: int = saves._steam_id()
	if id <= 0: return
	var account := "steam:%d" % id
	var path := "user://coop_rune_awards_%d.json" % id
	if _account != account:
		_account = account
		_confirmed.clear()
		var cached := Store.read(path)
		_persisted = valid_awards(cached.get("runes", {})) if cached.get("account") == account else {}
		_witnessed = _persisted.duplicate()
		if _witnessed.size() < IDS.size():
			_witnessed.merge(saves.saved_rune_awards(account))
	_witnessed.merge(party)
	# Guest PCs often have no campaign slot. Retain their host-confirmed proof
	# across restarts even if Steam cannot acknowledge the original unlock.
	if _witnessed.size() != _persisted.size():
		if Store.write(path, {"account": account, "runes": _witnessed}):
			_persisted = _witnessed.duplicate()
	for award in _witnessed:
		if not _confirmed.has(award) and steam.unlock_achievement(award):
			_confirmed[award] = true
