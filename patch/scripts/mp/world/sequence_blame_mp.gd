extends "res://scripts/sequence/sequence_blame.gd"
const Coordinator = preload("res://scripts/coop/room_sequence.gd")
var coop: Node
var _coop_room_state: Dictionary = {}

func _ready() -> void:
	super._ready()
	var session = load("res://scripts/mp/session/mp_session.gd").current()
	if session != null and session.is_online() and get_parent().scene_file_path == Coordinator.SCENE:
		coop = Coordinator.install(session)
		coop.bind_room(self)

func mp_syncs_itself() -> void: pass

func emit(action: String) -> void:
	if coop == null:
		super.emit(action)
		return
	if action == "start_blame" and coop._has_item(): coop.request_begin()
	elif action == "end_blame": coop.request_environment_end()
	# The author's mirror-side trigger restores the atmosphere, but only the
	# original weapon pickup ends the coordinated inventory transaction.

func coop_environment(active: bool) -> void:
	led_normal.visible = not active
	led_abnormal.visible = active
	door_entrance.is_locked = active
	if active:
		Util.disable(ladder)
		Util.enable(ladder_ceil)
		if not dolores._has_disabled:
			Util.enable(dolores)
			Util.timer(dolores, 3.0, func():
				dolores.emit("disable")
				dolores._has_disabled = true)
		ambience.play()
	else:
		Util.enable(ladder)
		Util.disable(ladder_ceil)
		Util.disable(dolores)
		ambience.stop()

func save_vars(data: Dictionary) -> void:
	data["_coop_room_state"] = _coop_room_state.duplicate(true)

func load_vars(data: Dictionary) -> void:
	var state = data.get("_coop_room_state", {})
	_coop_room_state = state.duplicate(true) if state is Dictionary else {}
	if coop != null: coop.restore_visuals.call_deferred()
