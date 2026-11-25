extends "res://scripts/clock.gd"
## Discrete original clock commands; no inventory transaction or new save data.
const Ready = preload("res://scripts/coop/world_readiness.gd")
var _session: Node
var _world: Node
var _epoch := ""
var _nonce := ""
var _peers := {}
var _offered := {}
var _revision := 0
var _pending := false
var _waiting: Array = []
var _failed := false
var _actor := 0
var _tweens: Array = []
var _hello_at := 0
var _commands: Array = []
var _holder := 0
var _generation := 0
var _lease_granted := false
var _lease_waiting := false
var _local_generation := -1

func _ready() -> void:
	_session = get_node_or_null("/root/MPSession")
	_world = get_parent()
	while _world != null and not _world is Scene: _world = _world.get_parent()
	_nonce = str(Time.get_ticks_usec()) + str(randi())
	_epoch = _nonce if _online() and multiplayer.is_server() else ""
	add_to_group("CoopInventoryTransactions")
	multiplayer.server_disconnected.connect(func(): _failed = true)
	multiplayer.peer_disconnected.connect(func(peer):
		_peers.erase(peer)
		if peer in _waiting: _failed = true
	)

func _online() -> bool: return is_instance_valid(_session) and _session.is_online()
func _focus_target() -> Node: return get_node("Focus")
func _focus_key() -> String: return str(_focus_target().get_path())
func is_busy() -> bool: return _failed or _pending or not _waiting.is_empty() or not _commands.is_empty() or _lease_waiting
func requires_checkpoint() -> bool: return _failed
func can_restore_checkpoint() -> bool: return _failed or not is_busy()
func has_active_transactions() -> bool: return is_busy() and not _failed

func _process(_delta: float) -> void:
	if _failed or not _online() or not Ready.ready(_session, _world): return
	if multiplayer.is_server() and _epoch == "": _epoch = _nonce
	if multiplayer.is_server(): _sync_lease()
	if _session.get_node("FocusLocks")._locks.get(_focus_key(), 0) != multiplayer.get_unique_id(): _lease_granted = false
	if not multiplayer.is_server() and _epoch == "" and Time.get_ticks_msec() >= _hello_at:
		_hello_at = Time.get_ticks_msec() + 500
		_session.host_rpc(self, "_hello", [_nonce])

func interact(button_id: int):
	if not _online():
		if not _failed: super(button_id)
		return
	if _failed or not _lease_granted or _epoch == "" or _solved or button_id not in [0, 1]: return
	if not Ready.ready(_session, _world) or Ready.blocked_by_other(_world, self): return
	if Util.Player()._focus_object != _focus_target(): return
	if _session.get_node("FocusLocks")._locks.get(_focus_key(), 0) != multiplayer.get_unique_id(): return
	_pending = true
	if multiplayer.is_server(): _request_local(1, _nonce, _epoch, button_id)
	else: _session.host_rpc(self, "_request", [_nonce, _epoch, button_id])

@rpc("any_peer", "call_remote", "reliable")
func _request(nonce: String, epoch: String, button_id: int) -> void:
	if multiplayer.is_server(): _request_local(multiplayer.get_remote_sender_id(), nonce, epoch, button_id)

func _request_local(peer: int, nonce: String, epoch: String, button_id: int) -> void:
	var valid = not _failed and Ready.ready(_session, _world) and not Ready.blocked_by_other(_world, self)
	valid = valid and epoch == _epoch and button_id in [0, 1] and not _solved
	valid = valid and (peer == 1 or (peer in _session.peers_in_scene() and _peers.get(peer, "") == nonce))
	valid = valid and _session.get_node("FocusLocks")._locks.get(_focus_key(), 0) == peer
	valid = valid and peer == _holder and not _lease_waiting
	for member in _session.peers_in_scene():
		if not _peers.has(member): valid = false
	if not valid:
		_send(peer, "_declined", [nonce, epoch]); return
	_commands.append([peer, button_id])
	_advance()

func _advance() -> void:
	if _failed or not _waiting.is_empty(): return
	if _solved: _commands.clear()
	if _commands.is_empty(): return
	# Commands were validated at receipt while their actor owned focus.
	# Preserve those accepted clicks after unfocus; later holders wait for drain.
	var command: Array = _commands.pop_front()
	_actor = int(command[0])
	var button_id: int = int(command[1])
	_revision += 1
	_waiting = _session.peers_in_scene().duplicate()
	_waiting.append(1)
	var before = get_tree().get_processed_tweens()
	super.interact(button_id)
	_tweens = get_tree().get_processed_tweens().filter(func(t): return t not in before)
	_session.scene_rpc(self, "_step", [_epoch, _revision, _actor, button_id, _minute_value, _hour_value, _solved])
	_wait_finished(_revision)

func _clock_solved_presentation() -> void:
	if not _online(): super(); return
	if _actor == multiplayer.get_unique_id() and not Util.Player()._dead and Util.Player()._focus_object == _focus_target(): super()

@rpc("authority", "call_remote", "reliable")
func _declined(nonce: String, epoch: String) -> void:
	if nonce == _nonce and epoch == _epoch: _pending = false

@rpc("authority", "call_remote", "reliable")
func _step(epoch: String, revision: int, actor: int, button_id: int, mins: int, hours: int, solved: bool) -> void:
	if epoch != _epoch or revision <= _revision or _failed: return
	_revision = revision
	_pending = true
	_actor = actor
	_minute_value = mins
	_hour_value = hours
	_solved = solved
	var hand = minute if button_id == 0 else hour
	var value = mins if button_id == 0 else hours
	var tween = create_tween()
	tween.tween_property(hand, "rotation_degrees", Vector3(0, 0, -30 * value), 0.5)
	tween.tween_callback(func():
		_minute_value %= 12
		_hour_value %= 12
		hand.rotation_degrees.z = fmod(hand.rotation_degrees.z, 360)
	)
	_tweens = [tween]
	if solved:
		if has_node("Interactable"): Util.disable(get_node("Interactable"))
		_clock_solved_presentation()
	_wait_finished(revision)

func _wait_finished(revision: int) -> void:
	for tween in _tweens:
		if tween.is_valid() and tween.is_running(): await tween.finished
	if _failed or revision != _revision or not is_inside_tree(): return
	if multiplayer.is_server(): _ack_local(1, _epoch, revision)
	else: _session.host_rpc(self, "_ack", [_epoch, revision])

@rpc("any_peer", "call_remote", "reliable")
func _ack(epoch: String, revision: int) -> void:
	if multiplayer.is_server(): _ack_local(multiplayer.get_remote_sender_id(), epoch, revision)
func _ack_local(peer: int, epoch: String, revision: int) -> void:
	if epoch != _epoch or revision != _revision or peer not in _waiting: return
	_waiting.erase(peer)
	if _waiting.is_empty():
		_session.scene_rpc(self, "_settled", [_epoch, _revision])
		_settled(_epoch, _revision)
		_advance()
@rpc("authority", "call_remote", "reliable")
func _settled(epoch: String, revision: int) -> void:
	if epoch == _epoch and revision == _revision: _pending = false

@rpc("any_peer", "call_remote", "reliable")
func _hello(nonce: String) -> void:
	if not multiplayer.is_server() or _failed or is_busy() or not Ready.ready(_session, _world): return
	var peer = multiplayer.get_remote_sender_id()
	if peer not in _session.peers_in_scene(): return
	_offered[peer] = nonce
	_send(peer, "_welcome", [nonce, _epoch, _revision, _minute_value, _hour_value, _solved, minute.rotation, hour.rotation])
@rpc("authority", "call_remote", "reliable")
func _welcome(nonce: String, epoch: String, revision: int, mins: int, hours: int, solved: bool, mrot: Vector3, hrot: Vector3) -> void:
	if nonce != _nonce or _epoch != "" or _failed: return
	_epoch = epoch
	_revision = revision
	_minute_value = mins
	_hour_value = hours
	_solved = solved
	minute.rotation = mrot
	hour.rotation = hrot
	if solved and has_node("Interactable"): Util.disable(get_node("Interactable"))
	_session.host_rpc(self, "_hello_ack", [_nonce, _epoch])

@rpc("any_peer", "call_remote", "reliable")
func _hello_ack(nonce: String, epoch: String) -> void:
	if not multiplayer.is_server() or _failed or epoch != _epoch: return
	var peer = multiplayer.get_remote_sender_id()
	if peer in _session.peers_in_scene() and _offered.get(peer, "") == nonce:
		_peers[peer] = nonce
		_offered.erase(peer)

func _send(peer: int, method: StringName, args: Array) -> void:
	if peer == multiplayer.get_unique_id(): callv(method, args)
	else: _session.scene_rpc_to(peer, self, method, args)

func _sync_lease() -> void:
	if not _commands.is_empty() or not _waiting.is_empty(): return
	var holder: int = _session.get_node("FocusLocks")._locks.get(_focus_key(), 0)
	if holder != 0 and holder != 1 and not _peers.has(holder): return
	if holder == _holder: return
	_holder = holder
	_generation += 1
	_lease_granted = false
	_lease_waiting = holder != 0
	if holder != 0:
		_send(holder, "_lease", [_epoch, _generation, _revision, _minute_value, _hour_value, _solved, minute.rotation, hour.rotation])

@rpc("authority", "call_remote", "reliable")
func _lease(epoch: String, generation: int, revision: int, mins: int, hours: int, solved: bool, mrot: Vector3, hrot: Vector3) -> void:
	if epoch != _epoch or _failed or not Ready.ready(_session, _world): return
	if _session.get_node("FocusLocks")._locks.get(_focus_key(), 0) != multiplayer.get_unique_id(): return
	_local_generation = generation
	_revision = revision
	_minute_value = mins
	_hour_value = hours
	_solved = solved
	minute.rotation = mrot
	hour.rotation = hrot
	if multiplayer.is_server(): _lease_ack_local(1, epoch, generation)
	else: _session.host_rpc(self, "_lease_ack", [epoch, generation])

@rpc("any_peer", "call_remote", "reliable")
func _lease_ack(epoch: String, generation: int) -> void:
	if multiplayer.is_server(): _lease_ack_local(multiplayer.get_remote_sender_id(), epoch, generation)
func _lease_ack_local(peer: int, epoch: String, generation: int) -> void:
	if epoch != _epoch or generation != _generation or peer != _holder or _failed: return
	if _session.get_node("FocusLocks")._locks.get(_focus_key(), 0) != peer: return
	_lease_waiting = false
	_send(peer, "_lease_grant", [epoch, generation])
@rpc("authority", "call_remote", "reliable")
func _lease_grant(epoch: String, generation: int) -> void:
	if epoch != _epoch or generation != _local_generation or _failed: return
	if _session.get_node("FocusLocks")._locks.get(_focus_key(), 0) == multiplayer.get_unique_id():
		_lease_granted = true
