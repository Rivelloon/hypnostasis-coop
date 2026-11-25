extends "res://scripts/valve_control.gd"
const Transactions = preload("res://scripts/coop/valve_transactions.gd")
var _coop_service: Node
var _coop_revision := 0
var _coop_unfocusing := false

func _ready() -> void:
	super()
	var session = get_node_or_null("/root/MPSession")
	if session != null and session.is_online():
		_coop_service = Transactions.install(session)
		_coop_service.bind_source.call_deferred(self)

func mp_syncs_itself() -> bool: return true

func interact() -> void:
	if _coop_service == null:
		super()
		return
	if not _equipped_valve and not Util.Player().has_item("tool_valve"):
		Util.simple_message(L10n.tr_prop("prop_valve_need_valve"))
		return
	_coop_service.request(self, "focus" if _equipped_valve else "install")

func on_unfocus() -> void:
	_coop_unfocusing = true
	if _coop_service != null: _coop_service.stop(self)
	_coop_unfocusing = false

func coop_clear_focus() -> void:
	# Local host completion can ACK synchronously inside original unfocus.
	if not _coop_unfocusing and coop_focused(): Util.Player().unfocus()

func coop_can_spin() -> bool:
	return _coop_service == null or _coop_service.can_spin(self)

func coop_spin_frame(delta: float) -> void:
	if _coop_service != null: _coop_service.spin_frame(self, delta)

func coop_focus() -> bool:
	var player = Util.Player()
	if player == null or player._dead or player.is_frozen() or player.in_focus() or event_focus == null: return false
	event_focus.activate()
	return player._focus_object == event_focus.target

func coop_focused() -> bool:
	var player = Util.Player()
	return player != null and event_focus != null and player._focus_object == event_focus.target

func coop_stop() -> void:
	if valve != null and valve.has_method("coop_stop"): valve.coop_stop()

func coop_motion() -> Dictionary:
	return {"rad": valve.get_current_rotation_radians(), "rot": [valve.rotation.x, valve.rotation.y, valve.rotation.z]}

func coop_apply_motion(motion: Dictionary) -> void:
	valve._current_rotation_radians = float(motion.rad)
	valve.rotation = Vector3(motion.rot[0], motion.rot[1], motion.rot[2])
	# Keep the author's equations, collision motion and limit-message rules.
	super._process(0.0)

func coop_state() -> Dictionary:
	var data := {}
	super.save_vars(data)
	return {"version": 1, "revision": _coop_revision, "vars": data}

func coop_apply(state: Dictionary) -> void:
	if not Transactions.valid_state(state): return
	_coop_revision = int(state.revision)
	super.load_vars(state.vars)
	super._process(0.0)

func coop_installed_message() -> void:
	var messages: Array[String] = [L10n.tr_prop("prop_valve_installed")]
	for message in extra_messages: messages.append(L10n.tr_msg(message))
	Util.multiple_messages(messages)

func save_vars(data: Dictionary) -> void:
	super(data)
	data["_coop_valve_revision"] = _coop_revision

func load_vars(data: Dictionary) -> void:
	coop_stop()
	super(data)
	_coop_revision = int(data.get("_coop_valve_revision", 0))
	_limit_reached = 0
	super._process(0.0)
