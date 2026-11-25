extends "res://scripts/npc/afflicted.gd"
## Only sewer1's living afflicted and its exact hidden2 wall.
const Transactions = preload("res://scripts/coop/afflicted_elixir_transactions.gd")
const Readiness = preload("res://scripts/coop/world_readiness.gd")
var _coop_world: Node
var _coop_session: Node
var _coop_service: Node
var _began_online := false
var _coop_phase := ""
var _coop_token := ""
var _coop_actor := 0
var _coop_members: Array = []
var _coop_waiting: Array = []
var _coop_receipts := {}
var _coop_failed := false
var _coop_started := false
var _coop_reader: WeakRef
var _coop_deadline := 0
var _coop_clock := 0

func _ready() -> void:
	super()
	_coop_session = get_node_or_null("/root/MPSession")
	_began_online = is_instance_valid(_coop_session) and _coop_session.is_online()
	if not _began_online: return
	_coop_world = get_parent()
	while _coop_world != null and not _coop_world is Scene: _coop_world = _coop_world.get_parent()
	add_to_group("CoopNarrativeSequences")
	_coop_service = Transactions.install_afflicted(_coop_session)
	_coop_service.bind_generator(self)
	multiplayer.server_disconnected.connect(func():
		if _coop_phase != "": _coop_fail()
	)
	multiplayer.peer_disconnected.connect(func(_peer):
		if _coop_phase != "": _coop_fail()
	)

func _coop_online() -> bool: return is_instance_valid(_coop_session) and _coop_session.is_online() and not bool(_coop_session.get("_host_lost"))
func _coop_valid() -> bool: return _coop_online() and is_instance_valid(_coop_world) and _coop_world == Util.World() and not _coop_failed
func mp_syncs_itself() -> bool: return true
func is_busy() -> bool: return _coop_failed or _coop_phase != ""
func requires_checkpoint() -> bool: return _coop_failed
func has_active_transactions() -> bool: return _coop_phase != "" and not _coop_failed
func can_restore_checkpoint() -> bool: return _coop_failed or _coop_phase == ""

func coop_near(peer: int) -> bool:
	if not _coop_valid() or pose == "dead" or disable_interact: return false
	var actor = Util.Player() if peer == multiplayer.get_unique_id() else _coop_session.get_remote_players().get(peer)
	if not is_instance_valid(actor): return false
	if (peer == multiplayer.get_unique_id() and not actor.alive()) or (peer != multiplayer.get_unique_id() and actor.is_dead()): return false
	return actor.global_position.distance_to(global_position) < 4.5

func emit(command: String) -> void:
	if not _began_online: super(command); return
	if not _coop_valid(): return
	if command == "open_wall":
		_coop_read_finished(); return
	if not Readiness.ready(_coop_session, _coop_world) or _coop_service == null or is_busy(): return
	if command == "unlock":
		if not _is_unlocked and pose != "dead" and not disable_interact:
			# The original Yes callback must finish before checking live inventory.
			_coop_service.request_install.call_deferred(self)
		return
	if _coop_service.is_busy(): return
	# Original Give/No choice, talk, attack feedback and translations stay local.
	super(command)

func coop_commit(token: String, donor: String, requester: int) -> void:
	if _coop_receipts.has(token): return
	_is_unlocked = true
	_coop_receipts[token] = donor
	_coop_token = token
	_coop_actor = requester
	_coop_phase = "commit"
	_coop_members = _coop_service._peers()
	_coop_deadline = Time.get_ticks_msec() + 60000

func coop_released(token: String) -> void:
	if token != _coop_token or _coop_phase != "commit" or not _coop_valid(): return
	_coop_phase = "reading"
	if _coop_actor == multiplayer.get_unique_id():
		var reader = Util.Player()
		if not is_instance_valid(reader) or not reader.alive(): _coop_fail(); return
		_coop_reader = weakref(reader)
		Util.multiple_messages(messages_elixir, false, [], [], event_open_wall)

func _coop_read_finished() -> void:
	if _coop_phase != "reading" or _coop_actor != multiplayer.get_unique_id(): return
	var reader = _coop_reader.get_ref() if _coop_reader != null else null
	if not is_instance_valid(reader) or reader != Util.Player() or not reader.alive(): _coop_fail(); return
	_coop_phase = "await_wall"
	_coop_deadline = Time.get_ticks_msec() + 60000
	if multiplayer.is_server(): _coop_open_request(1, _coop_token)
	else: _read_done.rpc_id(1, _coop_token)

@rpc("any_peer", "call_remote", "reliable")
func _read_done(token: String) -> void:
	if multiplayer.is_server(): _coop_open_request(multiplayer.get_remote_sender_id(), token)

func _coop_open_request(peer: int, token: String) -> void:
	if not _coop_valid() or token != _coop_token or peer != _coop_actor or _coop_phase not in ["reading", "await_wall"]: return
	if _coop_members != _coop_service._peers(): _coop_fail(); return
	_coop_waiting = _coop_members.duplicate()
	_wall_begin.rpc(token)
	_wall_begin(token)

@rpc("authority", "call_remote", "reliable")
func _wall_begin(token: String) -> void:
	if not _coop_valid() or token != _coop_token or _coop_phase not in ["reading", "await_wall"]: return
	if not Readiness.ready(_coop_session, _coop_world) or not is_instance_valid(hidden_wall): _coop_fail(); return
	# Both must be initially enabled, so an already hidden endpoint cannot ACK
	# a new operation without the author's actual fade/two-second callback.
	if not visible or not hidden_wall.visible or process_mode == Node.PROCESS_MODE_DISABLED or hidden_wall.process_mode == Node.PROCESS_MODE_DISABLED: _coop_fail(); return
	_coop_phase = "wall"
	_coop_deadline = Time.get_ticks_msec() + 60000
	super.emit("open_wall")
	_coop_started = anim_player_fade.is_playing() and anim_player_fade.current_animation == "fade"
	if not _coop_started: _coop_fail()

func coop_poll() -> void:
	if _coop_phase == "" or _coop_failed: return
	if not _coop_valid(): _coop_fail(); return
	var now := Time.get_ticks_msec()
	if get_tree().paused and _coop_clock > 0: _coop_deadline += now - _coop_clock
	_coop_clock = now
	if _coop_phase == "reading":
		if _coop_actor == multiplayer.get_unique_id():
			var reader = _coop_reader.get_ref() if _coop_reader != null else null
			# No arbitrary reading deadline. Death, replacement or an abandoned
			# message callback cannot strand already committed medicine forever.
			if not is_instance_valid(reader) or reader != Util.Player() or not reader.alive() or not reader.is_reading_messages(): _coop_fail()
		elif multiplayer.is_server():
			var reader = _coop_session.get_remote_players().get(_coop_actor)
			if not is_instance_valid(reader) or reader.is_dead(): _coop_fail()
		return
	if now > _coop_deadline: _coop_fail(); return
	if _coop_phase == "wall" and _coop_started and not visible and not hidden_wall.visible and process_mode == Node.PROCESS_MODE_DISABLED and hidden_wall.process_mode == Node.PROCESS_MODE_DISABLED:
		_coop_phase = "done"
		if multiplayer.is_server(): _coop_wall_done(1, _coop_token)
		else: _wall_done.rpc_id(1, _coop_token)

@rpc("any_peer", "call_remote", "reliable")
func _wall_done(token: String) -> void:
	if multiplayer.is_server(): _coop_wall_done(multiplayer.get_remote_sender_id(), token)

func _coop_wall_done(peer: int, token: String) -> void:
	if token != _coop_token or _coop_failed or peer not in _coop_waiting: return
	_coop_waiting.erase(peer)
	if _coop_waiting.is_empty():
		_wall_settled.rpc(token)
		_wall_settled(token)

@rpc("authority", "call_remote", "reliable")
func _wall_settled(token: String) -> void:
	if token == _coop_token and _coop_phase == "done" and not _coop_failed: _coop_phase = ""

func _coop_fail() -> void:
	if _coop_failed: return
	if _coop_online() and is_instance_valid(_coop_world) and _coop_world == Util.World() and _coop_token != "":
		if multiplayer.is_server(): _failed_state.rpc(_coop_token)
		else: _failure_report.rpc_id(1, _coop_token)
	_coop_failed = true
	if is_instance_valid(_coop_service): _coop_service._need_checkpoint()

@rpc("any_peer", "call_remote", "reliable")
func _failure_report(token: String) -> void:
	if multiplayer.is_server() and token == _coop_token and multiplayer.get_remote_sender_id() in _coop_members: _coop_fail()

@rpc("authority", "call_remote", "reliable")
func _failed_state(token: String) -> void:
	if token != _coop_token or _coop_failed: return
	_coop_failed = true
	_coop_service._need_checkpoint()

func coop_state() -> Dictionary:
	return {"_is_unlocked": _is_unlocked, "_coop_green_receipts": _coop_receipts.duplicate(true)}

func coop_apply_state(data: Dictionary) -> void:
	if _coop_phase != "": _coop_fail(); return
	load_vars(data)

func save_vars(data) -> void:
	super(data)
	data["_coop_green_receipts"] = _coop_receipts.duplicate(true)

func load_vars(data) -> void:
	# The author's old unlocked flag remains sufficient for its stable geometry.
	super(data)
	var receipts = data.get("_coop_green_receipts", {})
	_coop_receipts = receipts.duplicate(true) if receipts is Dictionary else {}
	coop_reset_volatile()

func coop_reset_volatile() -> void:
	_coop_phase = ""
	_coop_token = ""
	_coop_actor = 0
	_coop_members.clear()
	_coop_waiting.clear()
	_coop_reader = null
	_coop_started = false
	_coop_failed = false
