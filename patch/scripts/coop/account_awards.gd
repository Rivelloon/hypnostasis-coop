extends RefCounted

const Store = preload("res://scripts/coop/checkpoint_store.gd")
var _account := ""
var _witnessed := {}
var _persisted := {}
var _confirmed := {}

func reconcile_account(steam: Node, saves: Node, party: Dictionary, kind: String, ids: Array, scan: Callable) -> void:
	if not steam.achievements_enabled or not steam.is_steam_enabled(): return
	var id: int = saves._steam_id()
	if id <= 0: return
	var account := "steam:%d" % id
	var path := "user://coop_%s_awards_%d.json" % [kind, id]
	if _account != account:
		_account = account
		_confirmed.clear()
		var cached := Store.read(path)
		_persisted = {}
		var proofs = cached.get(kind + "s", {})
		if cached.get("account") == account and proofs is Dictionary:
			for award in ids:
				if proofs.get(award) is bool and proofs[award]: _persisted[award] = true
		_witnessed = _persisted.duplicate()
		if _witnessed.size() < ids.size():
			_witnessed.merge(scan.call(account))
	_witnessed.merge(party)
	# Guest PCs often have no campaign slot. Retain their host-confirmed proof
	# across restarts even if Steam cannot acknowledge the original unlock.
	if _witnessed.size() != _persisted.size():
		if Store.write(path, {"account": account, kind + "s": _witnessed}):
			_persisted = _witnessed.duplicate()
	for award in _witnessed:
		if not _confirmed.has(award) and steam.unlock_achievement(award):
			_confirmed[award] = true
