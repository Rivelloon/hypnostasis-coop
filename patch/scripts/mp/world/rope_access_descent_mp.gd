extends "res://scripts/rope_access_descent.gd"
## Only garden1 WellInteract1/2. Shared installation, original personal descent.
const Session = preload("res://scripts/mp/session/mp_session.gd")
const Consumption = preload("res://scripts/coop/rope_consumption.gd")
var _consumption: Node
var _began_online := false
var _coop_receipts: Dictionary = {}

func _ready() -> void:
	super()
	var session = Session.current()
	_began_online = session != null and session.is_online()
	if _began_online:
		_consumption = Consumption.install_for_well(session, self)
		if _consumption != null: _consumption.bind_generator.call_deferred(self)

func mp_syncs_itself() -> bool: return true

func interact():
	if not _began_online:
		super(); return
	# A lost session never falls back to the author's local item removal.
	var session = Session.current()
	if session == null or not session.is_online() or bool(session.get("_host_lost")): return
	if _consumption == null: return
	if _equipped_rope:
		# Author's translated yes/no and EventTeleport operate on this reader.
		super(); return
	_consumption.request_install(self)

func coop_state() -> Dictionary:
	return {"count": 1 if _equipped_rope else 0, "receipts": _coop_receipts.duplicate(true)}

func coop_apply_state(data: Dictionary) -> void:
	_equipped_rope = int(data.get("count", 0)) > 0
	var receipts = data.get("receipts", {})
	_coop_receipts = receipts.duplicate(true) if receipts is Dictionary else {}
	rope.visible = _equipped_rope

func coop_apply_commit(token: String, count: int, donor: String, initiator: int) -> void:
	if _coop_receipts.has(token): return
	_coop_receipts[token] = {"count": count, "donor": donor}
	_equipped_rope = count > 0
	rope.visible = _equipped_rope
	if initiator == multiplayer.get_unique_id():
		Util.multiple_messages([L10n.tr_prop("prop_rope_access_tied")])

func save_vars(data) -> void:
	super(data)
	data["_coop_rope_receipts"] = _coop_receipts.duplicate(true)

func load_vars(data) -> void:
	# The original loader calls _ready again; avoid re-registering services.
	coop_apply_state({"count": 1 if bool(data.get("_equipped_rope", false)) else 0, "receipts": data.get("_coop_rope_receipts", {})})
