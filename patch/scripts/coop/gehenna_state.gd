extends Node
## Shared color puzzle, personal authored nightmare enemies. Return data is part
## of the original world's Persist snapshot, never a single-player save slot.
var stateless := false
var _context: Dictionary = {}
var _count := 0
var _epoch := ""
var _nonce := ""
var _nonces: Dictionary = {}
var _acked: Dictionary = {}
var _seen: Dictionary = {}
var _serial := 0
var _revision := 0
var _ready_world := false
var _joined := false
var _loaded := false
var _broken := false
var _returning := false
var _next_poll := 0
var _exit_requested_at := 0
var _committing := false
var _waiting: Array = []
var _heads: Dictionary = {}

func register_head(color: int, trigger: Node3D) -> void:
	_heads[color] = weakref(trigger)

func _session() -> Node: return get_node_or_null("/root/MPSession")
func _saves() -> Node: return _session().get_node("MPSaves")
func _gate() -> Node: return _session().get_node("TravelCoordinator/TransitionGate")
func _world() -> Node: return get_parent()
func _id() -> String: return "%d-%08x" % [Time.get_ticks_usec(), randi()]
func _ready() -> void:
	add_to_group("Persist")
	add_to_group("CoopInventoryTransactions")
	process_mode = Node.PROCESS_MODE_ALWAYS
	_nonce = _id()
	_epoch = _id() if multiplayer.is_server() else ""
	multiplayer.server_disconnected.connect(func(): _broken = true)

func mp_syncs_itself() -> bool: return true
func _all_ready() -> bool:
	if not _joined: return false
	if not multiplayer.is_server(): return true
	for peer in _session().peers_in_scene():
		if not _acked.has(peer): return false
	return true

func is_busy() -> bool: return _broken or not _all_ready() or _returning or _committing
func requires_checkpoint() -> bool: return _broken
func has_active_transactions() -> bool: return not _broken and (not _all_ready() or _returning or _committing)
func can_restore_checkpoint() -> bool: return true
func return_context() -> Dictionary: return _context.duplicate(true)

func save_vars(data: Dictionary) -> void:
	data["coop_gehenna_context"] = _context.duplicate(true)
	data["coop_gehenna_count"] = _count

func load_vars(data: Dictionary) -> void:
	_context = data.get("coop_gehenna_context", {}).duplicate(true)
	_count = int(data.get("coop_gehenna_count", 0))
	_loaded = true

func scene_loaded() -> void:
	_world()._solved_count = _count

func world_ready() -> void:
	_ready_world = true
	# A new authored visit supersedes the cached previous excursion. A full
	# checkpoint reload has no matching accepted-entry packet and keeps its
	# persisted return context instead of borrowing a root singleton's past.
	var fresh_entry: bool = _gate()._gehenna_entry_pending and not _saves().loading()
	if fresh_entry:
		_context = _gate()._gehenna_context.duplicate(true)
		_count = 0
		_loaded = false
	_gate()._gehenna_entry_pending = false
	if multiplayer.is_server():
		if not _loaded and not fresh_entry:
			_fail_context()
			return
		if not _valid_context(_context) or _count < 0 or _count > _world()._color_order.size():
			_fail_context()
			return
		_joined = true
		_world()._solved_count = _count
		if not _loaded and Util.Player().alive(): _world()._teleport_player_to_unlit_lamp()

func _valid_context(context: Dictionary) -> bool:
	if not context.get("scene") is String or not str(context.scene).begins_with("res://scenes/") or not ResourceLoader.exists(context.scene): return false
	if not context.get("players") is Dictionary or not context.get("trigger") is String or not context.players.has(context.trigger): return false
	if context.players.size() < 1 or context.players.size() > 4: return false
	for pid in context.players:
		if not pid is String or pid.is_empty() or not context.players[pid] is Dictionary or not _gate()._valid_gehenna_pose(context.players[pid]): return false
	return true

func _fail_context() -> void:
	_broken = true
	Util.simple_message("这份联机档缺少完整的噩梦返回信息，请载入进入前的队伍存档。")

func _process(_delta: float) -> void:
	if not _ready_world or _broken or _session() == null or not _session().is_online(): return
	if Time.get_ticks_msec() < _next_poll: return
	_next_poll = Time.get_ticks_msec() + 500
	if multiplayer.is_server() and _committing:
		for peer in _waiting:
			if peer != 1 and peer not in multiplayer.get_peers():
				_recovery.rpc(_epoch)
				_recovery(_epoch)
				return
	if _world()._exiting and not _returning and not _gate().is_busy() and Time.get_ticks_msec() - _exit_requested_at > 2000:
		_world()._exiting = false
	if not multiplayer.is_server() and not _joined:
		_hello.rpc_id(1, _nonce)
	if _joined and _count == _world()._color_order.size() and not _returning and multiplayer.is_server():
		request_return()

@rpc("any_peer", "call_remote", "reliable")
func _hello(nonce: String) -> void:
	if not multiplayer.is_server() or not _joined or nonce.is_empty() or nonce.length() > 100: return
	var peer = multiplayer.get_remote_sender_id()
	if peer not in _session().peers_in_scene(): return
	var pid: String = _saves().player_id_for_peer(peer)
	if not _context.players.has(pid):
		_missing_context.rpc_id(peer, nonce)
		_recovery.rpc(_epoch)
		_recovery(_epoch)
		return
	_nonces[peer] = nonce
	_welcome.rpc_id(peer, nonce, _epoch, _context, _count, _revision)

@rpc("authority", "call_remote", "reliable")
func _missing_context(nonce: String) -> void:
	if nonce == _nonce: _fail_context()

@rpc("authority", "call_remote", "reliable")
func _recovery(epoch: String) -> void:
	if epoch == _epoch: _fail_context()

@rpc("authority", "call_remote", "reliable")
func _welcome(nonce: String, epoch: String, context: Dictionary, count: int, revision: int) -> void:
	if nonce != _nonce or _joined or not _ready_world: return
	if not _valid_context(context) or not context.players.has(_saves().player_id) or count < 0 or count > _world()._color_order.size():
		_fail_context()
		return
	_context = context.duplicate(true)
	_epoch = epoch
	_count = count
	_revision = revision
	_joined = true
	_world()._solved_count = count
	if not _loaded and Util.Player().alive(): _world()._teleport_player_to_unlit_lamp()
	_context_ack.rpc_id(1, _nonce, _epoch)

@rpc("any_peer", "call_remote", "reliable")
func _context_ack(nonce: String, epoch: String) -> void:
	var peer = multiplayer.get_remote_sender_id()
	if multiplayer.is_server() and epoch == _epoch and _nonces.get(peer, "") == nonce:
		_acked[peer] = true

func request_head(color: int) -> void:
	if not _joined or _broken or _returning or _committing or not Util.Player().alive(): return
	_serial += 1
	if multiplayer.is_server(): _host_head(1, _nonce, _epoch, _serial, color)
	else: _head.rpc_id(1, _nonce, _epoch, _serial, color)

@rpc("any_peer", "call_remote", "reliable")
func _head(nonce: String, epoch: String, serial: int, color: int) -> void:
	if multiplayer.is_server(): _host_head(multiplayer.get_remote_sender_id(), nonce, epoch, serial, color)

func _host_head(peer: int, nonce: String, epoch: String, serial: int, color: int) -> void:
	if not _all_ready() or _broken or _returning or _committing or epoch != _epoch or serial <= 0 or _count >= _world()._color_order.size(): return
	if peer != 1 and (peer not in _session().peers_in_scene() or _nonces.get(peer, "") != nonce): return
	if _saves().loading() or _saves().saving() or not _heads.has(color): return
	var actor = Util.Player() if peer == 1 else _session().get_remote_players().get(peer)
	var head = _heads[color].get_ref()
	if actor == null or head == null: return
	if (peer == 1 and not actor.alive()) or (peer != 1 and actor.is_dead()): return
	# Color must refer to an original live interaction body near this actor,
	# not an arbitrary integer arriving over RPC. Allow normal pose latency.
	if (actor.global_position + Vector3.UP).distance_to(head.global_position) > 4.5: return
	var key = "%d:%s:%d" % [peer, nonce, serial]
	if _seen.has(key): return
	_seen[key] = true
	if color != _world()._color_order[_count]:
		if peer == 1: _wrong(_epoch)
		else: _wrong.rpc_id(peer, _epoch)
		return
	_count += 1
	_revision += 1
	_waiting = _session().peers_in_scene().duplicate()
	_waiting.append(1)
	_committing = true
	_commit.rpc(_epoch, _revision, _count)
	_commit(_epoch, _revision, _count)

@rpc("authority", "call_remote", "reliable")
func _wrong(epoch: String) -> void:
	if epoch == _epoch: Util.play_sound(_world().SOUND_HEAD_WRONG, Vector3(), 0.0, 10.0, 0.5)

@rpc("authority", "call_remote", "reliable")
func _commit(epoch: String, revision: int, count: int) -> void:
	if not _joined or epoch != _epoch or count < 1 or count > _world()._color_order.size(): return
	if not multiplayer.is_server() and revision <= _revision: return
	_count = count
	_revision = revision
	_committing = true
	_world()._solved_count = count
	Util.play_sound(_world().SOUND_HEAD_CORRECT, Vector3(), 0.0, 10.0, 0.5)
	if count < _world()._color_order.size() and Util.Player().alive(): _world()._teleport_player_to_unlit_lamp()
	# The original teleport synchronously moves the body and updates casts.
	# Wait one physics boundary before certifying this peer's completed pose.
	await get_tree().physics_frame
	if epoch != _epoch or revision != _revision: return
	if multiplayer.is_server(): _host_committed(1, epoch, revision)
	else: _committed.rpc_id(1, epoch, revision)

@rpc("any_peer", "call_remote", "reliable")
func _committed(epoch: String, revision: int) -> void:
	if multiplayer.is_server(): _host_committed(multiplayer.get_remote_sender_id(), epoch, revision)

func _host_committed(peer: int, epoch: String, revision: int) -> void:
	if epoch != _epoch or revision != _revision or peer not in _waiting: return
	_waiting.erase(peer)
	if _waiting.is_empty():
		_settled.rpc(epoch, revision)
		_settled(epoch, revision)

@rpc("authority", "call_remote", "reliable")
func _settled(epoch: String, revision: int) -> void:
	if epoch == _epoch and revision == _revision: _committing = false

func request_return() -> void:
	if not multiplayer.is_server() or not _all_ready() or _broken or _committing or _returning or _world()._exiting or _count != _world()._color_order.size(): return
	if not Util.Player().alive() or _saves().loading() or _saves().saving(): return
	for remote in _session().get_remote_players().values():
		if remote.is_dead(): return
	# The original world exit animation starts only when no participant still
	# needs the existing rescue flow. No extra revival or imported SP slot.
	_leave.rpc(_epoch)
	_leave(_epoch)

@rpc("authority", "call_remote", "reliable")
func _leave(epoch: String) -> void:
	if epoch != _epoch or not _joined or _returning or _broken: return
	_returning = true
	_exit_requested_at = Time.get_ticks_msec()
	_world()._exiting = true
	Util.Player().freeze()
	get_tree().call_group(_world().Mannequin7.GROUP, "hold_movement")
	Util.screen_fade_in(false, _world().EXIT_FADE_DURATION)
	Util.timer_absolute(self, _world().EXIT_FADE_DURATION, func():
		# Let TransitionGate own the travel lock after the author fade.
		_returning = false
		Util.change_to_scene(str(_context.scene))
	)
