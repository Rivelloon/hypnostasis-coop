extends "res://scripts/props/prop_vertical_platform.gd"
## Shared command mechanism, not a hold-to-open occupancy door or inventory job.
## Original frozen kinematic RigidBody and original per-frame speed are retained.
const TIMEOUT := 10000
class PlatformMonitor:
	extends Node
	func _process(delta: float) -> void: get_parent()._network_tick(delta)

var _session: Node
var _world_ref: WeakRef
var _epoch := ""
var _nonce := ""
var _revision := 0
var _serial := 0
var _ready_peers := {}
var _hello_nonces := {}
var _last_requests := {}
var _next_hello := 0
var _pending := 0
var _pending_at := 0
var _phase := "stable"
var _network_waiting: Array = []
var _arrivals: Array = []
var _deadline := 0
var _terminal := {}
var _arrival_sent := false
var _failed := false
var _lost_host := false
var _plate_source: Node
var _suppress_initial_enter := false

func _ready() -> void:
	super()
	_session = get_node_or_null("/root/MPSession")
	if _session == null or not _session.is_online():
		_session = null
		return
	# Child _ready precedes Scene._ready setting Util.World(). Bind the actual
	# owning Scene instance now; enable requests only after the normal barrier.
	var world: Node = get_parent()
	while world != null and not world is Scene: world = world.get_parent()
	_world_ref = weakref(world)
	add_to_group("Persist")
	add_to_group("CoopInventoryTransactions")
	var monitor = PlatformMonitor.new()
	monitor.name = "CoopPlatformMonitor"
	monitor.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(monitor)
	# Only the monitor keeps ticking when menus pause the tree. Original body
	# physics, sounds and node-bound decal tweens keep inherited pause behavior.
	multiplayer.peer_disconnected.connect(_peer_left)
	multiplayer.server_disconnected.connect(_host_lost)
	$StaticBody3D.body_exited.connect(_body_left)
	_rebind()

func _online() -> bool: return is_instance_valid(_session) and _session.is_online()
func _world() -> Node: return _world_ref.get_ref() if _world_ref != null else null
func _id() -> String: return "%d-%08x" % [Time.get_ticks_usec(), randi()]
func mp_syncs_itself() -> bool: return true
func is_busy() -> bool: return _failed or _pending != 0 or _phase != "stable" or target_position.distance_squared_to(global_position) > 0.05
func requires_checkpoint() -> bool: return _failed
# There is no personal debit or escrow. A whole checkpoint safely replaces all
# platform state and pending commands, even during a trip or failed handshake.
func can_restore_checkpoint() -> bool: return true

func _rebind() -> void:
	_nonce = _id()
	_epoch = _id() if _online() and multiplayer.is_server() else ""
	_ready_peers.clear()
	_hello_nonces.clear()
	_last_requests.clear()
	_pending = 0
	_phase = "stable"
	_network_waiting.clear()
	_arrivals.clear()
	_terminal.clear()
	_arrival_sent = false
	_next_hello = 0
	if _online() and multiplayer.is_server(): _ready_peers[1] = true

func on_checkpoint_restored() -> void:
	_failed = false
	_lost_host = false
	_rebind()

func _ready_world() -> bool:
	if not _online() or _lost_host or _world() == null or _world() != Util.World() or not is_node_ready() or not _world().is_node_ready() or not is_instance_valid(Util.Player()): return false
	var saves = _session.get_node_or_null("MPSaves")
	var barrier = _session.get_node_or_null("SceneBarrier")
	return saves != null and not saves.loading() and not saves.saving() and not saves._failed_load and saves._local_load_ready and saves._notified_player == Util.Player() and (barrier == null or not barrier.is_waiting())

func _blocked() -> bool:
	if not _ready_world() or _failed or get_tree().paused: return true
	for name in ["TravelCoordinator", "TransitionGate", "CampaignAdmission", "RescueCoordinator"]:
		var service = _session.get_node_or_null(name)
		if service != null and service.has_method("is_busy") and service.is_busy(): return true
	for group in ["CoopInventoryTransactions", "CoopNarrativeSequences"]:
		for service in get_tree().get_nodes_in_group(group):
			# Another pending operation/recovery can block a new command. This
			# platform's own movement busy flag never disables original redirects.
			if service != self and service.has_method("is_busy") and service.is_busy(): return true
	return false

func _peers() -> Array:
	var peers = _session.peers_in_scene().duplicate()
	peers.append(multiplayer.get_unique_id())
	peers.sort()
	return peers

func _plates() -> Dictionary:
	var found := {}
	if _world() == null: return found
	for node in get_parent().get_children():
		if node.has_method("coop_platform_plate") and node.target == self:
			found[str(_world().get_path_to(node))] = node
	return found

func coop_plate_source(node: Node) -> void: _plate_source = node

func _body_left(body: Node3D) -> void:
	if body is Player: _suppress_initial_enter = false

func emit(action: String) -> void:
	if _session == null:
		super(action)
		return
	if not _online() or _lost_host or action not in ["enter", "move_up", "move_down"]: return
	var from_plate = _plate_source != null
	if not _ready_world() or _epoch.is_empty():
		# Restoring a player already on the platform is not a fresh voluntary
		# step onto it. Suppress that contact until its real body exits.
		if not from_plate and action == "enter": _suppress_initial_enter = true
		return
	if not from_plate and (action != "enter" or _suppress_initial_enter): return
	if _blocked() or _pending != 0: return
	var source = str(_world().get_path_to(_plate_source)) if from_plate else ""
	_serial += 1
	_pending = _serial
	_pending_at = Time.get_ticks_msec()
	if multiplayer.is_server(): _host_request(1, _serial, _nonce, _epoch, source, action, _revision)
	else: _request.rpc_id(1, _serial, _nonce, _epoch, source, action, _revision)

func _valid_source(peer: int, source: String, action: String) -> bool:
	var area: Node3D
	if source.is_empty():
		if action != "enter": return false
		area = $StaticBody3D
	else:
		var plates = _plates()
		if not plates.has(source): return false
		var plate = plates[source]
		if plate.disabled and plate._disabled: return false
		if action != plate.emit_enter and action != plate.emit_exit: return false
		area = plate.get_node("TriggerArea")
	var actor = Util.Player() if peer == multiplayer.get_unique_id() else _session.get_remote_players().get(peer)
	if not is_instance_valid(actor) or (actor == Util.Player() and actor._dead) or (actor != Util.Player() and actor.is_dead()): return false
	# Author TriggerArea already performed the local body's actual overlap.
	# Host accepts only its known source near the reported live participant.
	return actor.global_position.distance_to(area.global_position) <= 3.5

@rpc("any_peer", "call_remote", "reliable")
func _request(ticket: int, nonce: String, epoch: String, source: String, action: String, expected: int) -> void:
	if multiplayer.is_server(): _host_request(multiplayer.get_remote_sender_id(), ticket, nonce, epoch, source, action, expected)

func _host_request(peer: int, ticket: int, nonce: String, epoch: String, source: String, action: String, expected: int) -> void:
	if epoch != _epoch or nonce != (_nonce if peer == 1 else _hello_nonces.get(peer, "")) or ticket <= int(_last_requests.get(peer, 0)): return
	_last_requests[peer] = ticket
	if _blocked() or peer not in _peers() or not _valid_source(peer, source, action): _send(peer, "_result", [ticket, _epoch]); return
	for member in _peers():
		if not _ready_peers.has(member): _send(peer, "_result", [ticket, _epoch]); return
	# Only enter is a toggle with the author's stopped qualification. A second
	# participant's delayed copy of the same old contact cannot toggle it back.
	if action == "enter" and (expected != _revision or target_position.distance_squared_to(global_position) > 0.05):
		_send(peer, "_result", [ticket, _epoch]); return
	# Authored move_up/down may change direction DURING motion. Do not reject
	# those commands merely because this platform owns a travel/save busy flag.
	super.emit(action)
	_revision += 1
	_phase = "moving"
	_terminal.clear()
	_arrival_sent = false
	_arrivals = _peers()
	_network_waiting = _peers()
	_deadline = Time.get_ticks_msec() + TIMEOUT
	_publish("_command", [_epoch, _revision, action, _state()])
	_send(peer, "_result", [ticket, _epoch])

@rpc("authority", "call_remote", "reliable")
func _result(ticket: int, epoch: String) -> void:
	if epoch == _epoch and ticket == _pending: _pending = 0

@rpc("authority", "call_remote", "reliable")
func _command(epoch: String, revision: int, action: String, state: Dictionary) -> void:
	if epoch != _epoch or revision < _revision or not _ready_world() or _failed or not _valid_state(state): return
	_revision = revision
	_phase = "moving"
	_terminal.clear()
	_arrival_sent = false
	_apply_plates(state.plates)
	# Do not apply remote positions to a moving collision body. Each endpoint
	# continuously runs the original 2m/s physics toward the one host target.
	target_position = _vector(state.target)
	target_direction = (target_position - global_position).normalized()
	if action == "enter" and not $AudioStreamPlayer3D.playing: $AudioStreamPlayer3D.play()
	_receipt("command")

func _physics_process(delta: float) -> void:
	if _session == null:
		super(delta)
		return
	if not _ready_world() or _epoch.is_empty() or _failed or _lost_host: return
	# Preserve original movement, collision velocity and visual/audio feedback.
	super(delta)
	if multiplayer.is_server() and _phase == "moving" and target_position.distance_squared_to(global_position) <= 0.05:
		_begin_terminal()
	if _phase != "settling" or _terminal.is_empty() or _arrival_sent: return
	if target_position.distance_squared_to(global_position) > 0.05: return
	var final_position = _vector(_terminal.position)
	# Original stop tolerance can leave different last-frame positions. Align
	# only at the terminal, at the same 2m/s maximum, never a low-rate body jump.
	global_position = global_position.move_toward(final_position, delta * 2.0)
	if global_position.distance_squared_to(final_position) > 0.00000001: return
	global_position = final_position
	_arrival_sent = true
	if multiplayer.is_server(): _host_arrived(1, _revision)
	else: _arrived.rpc_id(1, _epoch, _revision)

func _begin_terminal() -> void:
	_phase = "settling"
	_arrivals = _peers()
	_network_waiting = _peers()
	_deadline = Time.get_ticks_msec() + TIMEOUT
	_publish("_finish", [_epoch, _revision, _state()])

@rpc("authority", "call_remote", "reliable")
func _finish(epoch: String, revision: int, state: Dictionary) -> void:
	if epoch != _epoch or revision != _revision or not _ready_world() or not _valid_state(state) or _failed: return
	_phase = "settling"
	_terminal = state.duplicate(true)
	_arrival_sent = false
	_apply_plates(state.plates)
	_receipt("terminal")

func _receipt(kind: String) -> void:
	if multiplayer.is_server(): _host_receipt(1, _revision, kind)
	else: _received.rpc_id(1, _epoch, _revision, kind)

@rpc("any_peer", "call_remote", "reliable")
func _received(epoch: String, revision: int, kind: String) -> void:
	if multiplayer.is_server() and epoch == _epoch: _host_receipt(multiplayer.get_remote_sender_id(), revision, kind)

func _host_receipt(peer: int, revision: int, kind: String) -> void:
	if revision != _revision or kind != ("terminal" if _phase == "settling" else "command"): return
	_network_waiting.erase(peer)

@rpc("any_peer", "call_remote", "reliable")
func _arrived(epoch: String, revision: int) -> void:
	if multiplayer.is_server() and epoch == _epoch: _host_arrived(multiplayer.get_remote_sender_id(), revision)

func _host_arrived(peer: int, revision: int) -> void:
	if revision != _revision or _phase != "settling": return
	_arrivals.erase(peer)
	if _arrivals.is_empty(): _publish("_release", [_epoch, _revision])

@rpc("authority", "call_remote", "reliable")
func _release(epoch: String, revision: int) -> void:
	if epoch != _epoch or revision != _revision: return
	_phase = "stable"
	_terminal.clear()
	_network_waiting.clear()
	_arrivals.clear()

func _state() -> Dictionary:
	var plates := {}
	for path in _plates(): plates[path] = bool(_plates()[path]._disabled)
	return {"version": 1, "revision": _revision, "position": _array(global_position), "target": _array(target_position), "plates": plates}

func _array(vector: Vector3) -> Array: return [vector.x, vector.y, vector.z]
func _vector(value: Array) -> Vector3: return Vector3(value[0], value[1], value[2])
func _number(value) -> bool: return (value is int or value is float) and is_finite(float(value))

func _valid_state(state: Dictionary) -> bool:
	if state.get("version") not in [1, 1.0] or not _number(state.get("revision")) or float(state.revision)<0 or float(state.revision)!=floor(float(state.revision)): return false
	for key in ["position", "target"]:
		if not state.get(key) is Array or state[key].size() != 3: return false
		for value in state[key]:
			if not _number(value): return false
	if not state.get("plates") is Dictionary or state.plates.size() != _plates().size(): return false
	for path in state.plates:
		if not _plates().has(path) or not state.plates[path] is bool: return false
	return true

func _apply_plates(states: Dictionary) -> void:
	var plates = _plates()
	for path in states: plates[path].set_disabled(bool(states[path]))

func _apply_snapshot(state: Dictionary) -> void:
	_revision = int(state.revision)
	global_position = _vector(state.position)
	target_position = _vector(state.target)
	target_direction = (target_position - global_position).normalized()
	_apply_plates(state.plates)

func save_vars(data: Dictionary) -> void:
	data["_coop_platform"] = _state()

func load_vars(data: Dictionary) -> void:
	var state = data.get("_coop_platform", {})
	if state is Dictionary and _valid_state(state): _apply_snapshot(state)
	# Earlier original checkpoints did not persist this platform at all. Never
	# infer an upper position from a pressure plate's independent unlocked flag.
	else: _revision = 0

@rpc("any_peer", "call_remote", "reliable")
func _hello(nonce: String) -> void:
	if not multiplayer.is_server() or not _ready_world() or is_busy() or nonce.length()>100: return
	var peer = multiplayer.get_remote_sender_id()
	if peer not in _peers(): return
	if _hello_nonces.get(peer) != nonce: _last_requests.erase(peer)
	_hello_nonces[peer] = nonce
	_sync.rpc_id(peer, nonce, _epoch, _state())

@rpc("authority", "call_remote", "reliable")
func _sync(nonce: String, epoch: String, state: Dictionary) -> void:
	if nonce != _nonce or not _ready_world() or is_busy() or epoch.is_empty() or not _valid_state(state): return
	if epoch == _epoch and int(state.revision)<_revision: return
	_epoch = epoch
	_apply_snapshot(state)
	_ready_ack.rpc_id(1, _epoch, _nonce)

@rpc("any_peer", "call_remote", "reliable")
func _ready_ack(epoch: String, nonce: String) -> void:
	var peer = multiplayer.get_remote_sender_id()
	if multiplayer.is_server() and epoch == _epoch and peer in _peers() and _hello_nonces.get(peer) == nonce: _ready_peers[peer] = true

func _peer_left(peer: int) -> void:
	_ready_peers.erase(peer)
	_hello_nonces.erase(peer)
	_last_requests.erase(peer)
	if not _online() or not multiplayer.is_server(): return
	_network_waiting.erase(peer)
	if _phase == "settling": _host_arrived(peer, _revision)
	else: _arrivals.erase(peer)

func _host_lost() -> void:
	_lost_host = true
	_pending = 0
	_epoch = ""
	# Stop author motion during the existing host-loss return-to-menu window.
	$AudioStreamPlayer3D2.stop()

func _network_tick(_delta: float) -> void:
	if not _online() or _lost_host: return
	var now = Time.get_ticks_msec()
	if _pending != 0 and now-_pending_at>TIMEOUT:
		_pending = 0
		_fail()
	if multiplayer.is_server() and not _network_waiting.is_empty() and now>_deadline: _fail()
	# ACK receipt is separate from physical arrival. A correctly connected
	# paused peer does not time out simply because its original body is paused.
	if not multiplayer.is_server() and _ready_world() and not is_busy() and now>_next_hello:
		_next_hello = now+1000
		_hello.rpc_id(1, _nonce)

func _fail() -> void:
	if _failed: return
	_failed = true
	_pending = 0
	$AudioStreamPlayer3D2.stop()
	if _online() and multiplayer.is_server(): _failed_state.rpc(_epoch)
	elif _online(): _uncertain.rpc_id(1, _epoch)

@rpc("authority", "call_remote", "reliable")
func _failed_state(epoch: String) -> void:
	if epoch == _epoch:
		_failed = true
		_pending = 0
		$AudioStreamPlayer3D2.stop()

@rpc("any_peer", "call_remote", "reliable")
func _uncertain(epoch: String) -> void:
	if multiplayer.is_server() and epoch == _epoch and multiplayer.get_remote_sender_id() in _peers(): _fail()

func _send(peer: int, method: String, args: Array) -> void:
	if peer == multiplayer.get_unique_id(): callv(method, args)
	else: callv("rpc_id", [peer, method]+args)

func _publish(method: String, args: Array) -> void:
	for peer in _peers():
		if peer != multiplayer.get_unique_id(): _send(peer, method, args)
	callv(method, args)
