extends Node
## Shared authored ValveControl instances. Personal installation escrow and
## ephemeral rotation leases have separate terminal/recovery semantics.
const TIMEOUT := 10000
const SEND_INTERVAL := 100
const NUMBER_KEYS := ["g1_start_x", "g1_start_y", "g1_start_z", "g2_start_x", "g2_start_y", "g2_start_z", "valve_rot_x", "valve_rot_y", "valve_rot_z", "valve_radians"]
var _session_ref: WeakRef
var _world_ref: WeakRef
var _sources := {}
var _epoch := ""
var _nonce := ""
var _ready_peers := {}
var _hello_nonces := {}
var _next_hello := 0
var _serial := 0
var _pending := {}
var _tx := {}
var _active := {}
var _held := {}
var _outcomes := {}
var _committed := {}
var _requests := {}
var _leases := {}
var _recovery := false

static func finite_number(value) -> bool:
	return (value is int or value is float) and is_finite(float(value))

static func valid_motion(motion: Dictionary) -> bool:
	if not finite_number(motion.get("rad")) or not motion.get("rot") is Array or motion.rot.size() != 3: return false
	for value in motion.rot:
		if not finite_number(value): return false
	return true

static func valid_state(state: Dictionary) -> bool:
	if state.get("version") not in [1, 1.0] or not finite_number(state.get("revision")): return false
	if float(state.revision) < 0 or float(state.revision) != floor(float(state.revision)): return false
	if not state.get("vars") is Dictionary or not state.vars.get("_equipped_valve") is bool: return false
	for key in NUMBER_KEYS:
		if not finite_number(state.vars.get(key)): return false
	return true

static func install(session: Node) -> Node:
	var root = session.get_tree().root
	var service = root.get_node_or_null("CoopValveTransactions")
	if service == null:
		service = load("res://scripts/coop/valve_transactions.gd").new()
		service.name = "CoopValveTransactions"
		root.add_child(service)
	service._session_ref = weakref(session)
	return service

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("CoopInventoryTransactions")
	multiplayer.server_disconnected.connect(_host_lost)
	multiplayer.peer_disconnected.connect(_peer_left)

func _session() -> Node: return _session_ref.get_ref() if _session_ref != null else null
func _world() -> Node: return _world_ref.get_ref() if _world_ref != null else null
func _online() -> bool: return _session() != null and _session().is_online()
func _new_id() -> String: return "%d-%08x" % [Time.get_ticks_usec(), randi()]
func _node(key: String) -> Node: return _sources[key].get_ref() if _sources.has(key) else null
func _key(node: Node) -> String: return str(_world().get_path_to(node)) if _world() != null and _world().is_ancestor_of(node) else ""
func _locks() -> Node: return _session().get_node_or_null("FocusLocks") if _session() != null else null
func _focus_key(node: Node) -> String: return str(node.event_focus.target.get_path()) if node != null and node.event_focus != null and node.event_focus.target != null else ""

func bind_source(node: Node) -> void:
	var world = Util.World()
	if world == null or not world.is_ancestor_of(node) or not node is ValveControl or node.valve == null: return
	if world != _world():
		if not _tx.is_empty() or not _active.is_empty() or not _held.is_empty() or _pending.get("action") == "install": _recover()
		else: _pending.clear()
		_clear_leases()
		_sources.clear()
		_world_ref = weakref(world)
		_rebind()
	_sources[str(world.get_path_to(node))] = weakref(node)

func _rebind() -> void:
	_ready_peers.clear()
	_hello_nonces.clear()
	_nonce = _new_id()
	_next_hello = 0
	_epoch = _new_id() if _online() and multiplayer.is_server() else ""
	if _online() and multiplayer.is_server(): _ready_peers[1] = true

func is_busy() -> bool: return _recovery or has_active_transactions()
func has_active_transactions() -> bool: return not _tx.is_empty() or not _active.is_empty() or not _pending.is_empty() or not _leases.is_empty()
func requires_checkpoint() -> bool: return _recovery
func can_restore_checkpoint() -> bool: return not has_active_transactions()

func on_checkpoint_restored() -> void:
	_clear_leases()
	_tx.clear()
	_active.clear()
	_pending.clear()
	# Whole-party inventory restoration replaces escrow, never refunds it.
	_held.clear()
	_outcomes.clear()
	_committed.clear()
	_requests.clear()
	_recovery = false
	_rebind()

func reset_campaign() -> void:
	on_checkpoint_restored()
	_sources.clear()
	_world_ref = null
	_epoch = ""

func _ready_world() -> bool:
	if not _online() or _world() == null or _world() != Util.World() or not _world().is_node_ready() or _sources.is_empty(): return false
	for key in _sources:
		if _node(key) == null or not _node(key).is_node_ready(): return false
	var saves = _session().get_node("MPSaves")
	var barrier = _session().get_node_or_null("SceneBarrier")
	# Do not reserve before FocusLocks has processed the scene boundary and
	# performed its authored clear. Instance epochs cover same-path reloads.
	return not saves.loading() and not saves.saving() and (barrier == null or not barrier.is_waiting()) and _locks() != null and _locks()._scene == _world().scene_file_path

func _blocked() -> bool:
	if not _ready_world() or _recovery or get_tree().paused: return true
	for name in ["TravelCoordinator", "TransitionGate", "RescueCoordinator"]:
		var service = _session().get_node_or_null(name)
		if service != null and service.has_method("is_busy") and service.is_busy(): return true
	for group in ["CoopInventoryTransactions", "CoopNarrativeSequences"]:
		for service in get_tree().get_nodes_in_group(group):
			if service == self: continue
			if service.has_method("requires_checkpoint"):
				if bool(service.call("requires_checkpoint")): return true
			elif service.get("requires_checkpoint") is bool and service.get("requires_checkpoint"): return true
			if service.has_method("is_busy") and service.is_busy(): return true
	return false

func _peers() -> Array:
	var peers = _session().peers_in_scene().duplicate()
	peers.append(multiplayer.get_unique_id())
	peers.sort()
	return peers

func _near(peer: int, node: Node) -> bool:
	var actor = Util.Player() if peer == multiplayer.get_unique_id() else _session().get_remote_players().get(peer)
	if actor == null or node == null: return false
	if actor == Util.Player() and actor._dead: return false
	if actor != Util.Player() and actor.is_dead(): return false
	return actor.global_position.distance_to(node.global_position) < 5.0

func _local_actor_ready(node: Node) -> bool:
	var player = Util.Player()
	return player != null and not player._dead and not player.is_frozen() and not player.in_focus() and player.inventory_control.grabbed_item_data == null and _near(multiplayer.get_unique_id(), node)

func request(node: Node, action: String) -> void:
	var key = _key(node)
	if action not in ["install", "focus"] or key.is_empty() or _blocked() or not _pending.is_empty() or not _active.is_empty() or _leases.has(key) or _epoch.is_empty() or not _local_actor_ready(node):
		notice("busy"); return
	var ticket = _new_id()
	_pending = {"ticket": ticket, "key": key, "action": action, "at": Time.get_ticks_msec()}
	_dispatch.call_deferred(ticket, key, action, node.coop_state().revision, _epoch)

func _dispatch(ticket: String, key: String, action: String, revision: int, epoch: String) -> void:
	if _pending.get("ticket") != ticket or epoch != _epoch or not _online(): return
	if multiplayer.is_server(): _host_request(1, ticket, key, action, revision, epoch)
	else: _request.rpc_id(1, ticket, key, action, revision, epoch)

@rpc("any_peer", "call_remote", "reliable")
func _request(ticket: String, key: String, action: String, revision: int, epoch: String) -> void:
	if multiplayer.is_server(): _host_request(multiplayer.get_remote_sender_id(), ticket, key, action, revision, epoch)

func _host_request(peer: int, ticket: String, key: String, action: String, revision: int, epoch: String) -> void:
	var node = _node(key)
	if ticket.length() > 100 or _requests.has(str(peer) + "/" + ticket): return
	if action not in ["install", "focus"] or epoch != _epoch or peer not in _peers() or node == null or not _near(peer, node) or _blocked() or not _tx.is_empty() or _leases.has(key):
		_send(peer, "_result", [ticket, "busy"]); return
	for member in _peers():
		if not _ready_peers.has(member): _send(peer, "_result", [ticket, "busy"]); return
	for lease in _leases.values():
		if int(lease.peer) == peer: _send(peer, "_result", [ticket, "busy"]); return
	if revision != int(node.coop_state().revision) or node._equipped_valve != (action == "focus"):
		_send(peer, "_result", [ticket, "changed"]); return
	_requests[str(peer) + "/" + ticket] = true
	_serial += 1
	var token = _epoch + "/" + str(_serial)
	if action == "focus":
		if _focus_key(node).is_empty() or not _locks()._grant(_focus_key(node), peer): _send(peer, "_result", [ticket, "busy"]); return
		_publish("_lease_granted", [key, token, _epoch, peer, ticket, node.coop_state()])
		return
	_tx = {"token": token, "ticket": ticket, "peer": peer, "key": key, "phase": "inventory", "expected": node.coop_state(), "members": _peers(), "waiting": _peers(), "deadline": Time.get_ticks_msec() + TIMEOUT}
	_publish("_begin", [token, _epoch, key])
	_send(peer, "_inventory", [token, _epoch, key])

@rpc("authority", "call_remote", "reliable")
func _begin(token: String, epoch: String, key: String) -> void:
	if epoch == _epoch and token.begins_with(_epoch + "/") and _node(key) != null and not _recovery:
		_active = {"token": token, "key": key, "at": Time.get_ticks_msec()}

@rpc("authority", "call_remote", "reliable")
func _inventory(token: String, epoch: String, key: String) -> void:
	if epoch != _epoch or _active.get("token") != token or _recovery: return
	if _outcomes.has(token): _inventory_reply(token, _outcomes[token]); return
	var success = false
	var player = Util.Player()
	if _ready_world() and _local_actor_ready(_node(key)):
		for uuid in player.inventory_data.item_datas.keys():
			var item = player.inventory_data.item_datas[uuid]
			if item.unique_name != "tool_valve": continue
			_held[token] = {"item": item, "player": weakref(player)}
			# Authored tool_valve is non-stackable; use its original removal API.
			player.inventory.subtract_any_item_data("tool_valve", false)
			success = true
			break
	_outcomes[token] = success
	_inventory_reply(token, success)

func _inventory_reply(token: String, success: bool) -> void:
	if multiplayer.is_server(): _host_inventory_reply(1, token, success)
	else: _inventory_done.rpc_id(1, token, success)

@rpc("any_peer", "call_remote", "reliable")
func _inventory_done(token: String, success: bool) -> void:
	if multiplayer.is_server(): _host_inventory_reply(multiplayer.get_remote_sender_id(), token, success)

func _host_inventory_reply(peer: int, token: String, success: bool) -> void:
	if _tx.get("token") != token or _tx.phase != "inventory" or peer != int(_tx.peer): return
	var node = _node(_tx.key)
	if success and (_blocked() or node == null or node.coop_state() != _tx.expected or not _near(peer, node)):
		_recover_party(); return
	_tx.phase = "commit" if success else "abort"
	_tx.deadline = Time.get_ticks_msec() + TIMEOUT
	var state = _tx.expected.duplicate(true)
	if success:
		state.vars._equipped_valve = true
		state.revision += 1
	_publish("_installed", [token, _epoch, _tx.key, state, success])

@rpc("authority", "call_remote", "reliable")
func _installed(token: String, epoch: String, key: String, state: Dictionary, commit: bool) -> void:
	var node = _node(key)
	if epoch != _epoch or _active.get("token") != token or node == null or not _ready_world() or _recovery or not valid_state(state): return
	if not _committed.has(token):
		if commit and _held.has(token) and (_held[token].player.get_ref() != Util.Player() or not _local_actor_ready(node)):
			_recover_local(); return
		if commit: node.coop_apply(state)
		_committed[token] = commit
		_held.erase(token)
	if multiplayer.is_server(): _host_install_ack(1, token)
	else: _install_ack.rpc_id(1, token)

@rpc("any_peer", "call_remote", "reliable")
func _install_ack(token: String) -> void:
	if multiplayer.is_server(): _host_install_ack(multiplayer.get_remote_sender_id(), token)

func _host_install_ack(peer: int, token: String) -> void:
	if _tx.get("token") != token or _tx.phase not in ["commit", "abort"] or peer not in _tx.waiting: return
	_tx.waiting.erase(peer)
	if not _tx.waiting.is_empty(): return
	var finished = _tx.duplicate(true)
	_tx.clear()
	_publish("_install_released", [token, _epoch])
	_send(finished.peer, "_result", [finished.ticket, "installed" if finished.phase == "commit" else "missing"])

@rpc("authority", "call_remote", "reliable")
func _install_released(token: String, epoch: String) -> void:
	if epoch == _epoch and _active.get("token") == token: _active.clear()

@rpc("authority", "call_remote", "reliable")
func _result(ticket: String, result: String) -> void:
	if _pending.get("ticket") != ticket: return
	var node = _node(_pending.key)
	_pending.clear()
	if result == "installed" and node != null: node.coop_installed_message()
	elif result != "focus": notice(result)

@rpc("authority", "call_remote", "reliable")
func _lease_granted(key: String, token: String, epoch: String, peer: int, ticket: String, state: Dictionary) -> void:
	var node = _node(key)
	if epoch != _epoch or node == null or not _ready_world() or _recovery or not valid_state(state): return
	node.coop_apply(state)
	_leases[key] = {"token": token, "peer": peer, "ticket": ticket, "phase": "starting", "at": Time.get_ticks_msec(), "sent_at": 0, "seq": 0, "received": 0, "elapsed": 0.0, "received_elapsed": 0.0, "step": 0.0, "motion": node.coop_motion(), "members": _peers(), "waiting": [], "focus_key": _focus_key(node)}
	if peer == multiplayer.get_unique_id():
		var focused = _pending.get("ticket") == ticket and node.coop_focus()
		if multiplayer.is_server(): _host_focus_ready(peer, key, token, focused)
		else: _focus_ready.rpc_id(1, key, token, focused)

@rpc("any_peer", "call_remote", "reliable")
func _focus_ready(key: String, token: String, focused: bool) -> void:
	if multiplayer.is_server(): _host_focus_ready(multiplayer.get_remote_sender_id(), key, token, focused)

func _host_focus_ready(peer: int, key: String, token: String, focused: bool) -> void:
	if not _lease_matches(key, token) or int(_leases[key].peer) != peer or _leases[key].phase != "starting": return
	if not focused:
		var ticket = str(_leases[key].ticket)
		_host_finish(key)
		_send(peer, "_result", [ticket, "busy"])
		return
	_publish("_lease_live", [key, token, _epoch])
	_send(peer, "_result", [_leases[key].ticket, "focus"])

@rpc("authority", "call_remote", "reliable")
func _lease_live(key: String, token: String, epoch: String) -> void:
	if epoch == _epoch and _lease_matches(key, token): _leases[key].phase = "live"

func _lease_matches(key: String, token: String) -> bool:
	return _leases.has(key) and _leases[key].token == token and token.begins_with(_epoch + "/")

func can_spin(node: Node) -> bool:
	var key = _key(node)
	return _online() and not _recovery and _leases.has(key) and _leases[key].phase == "live" and int(_leases[key].peer) == multiplayer.get_unique_id() and node.coop_focused() and not Util.Player()._dead and not Util.Player().is_frozen()

func spin_frame(node: Node, delta: float) -> void:
	if not can_spin(node): return
	var lease = _leases[_key(node)]
	# Both original controls run unmodified. Controller upper speed is 40*.25
	# radians/sec; retaining per-frame budget also permits authored overshoot.
	lease.elapsed += delta
	lease.step = max(float(lease.step), delta * 10.0)
	if Time.get_ticks_msec() - int(lease.sent_at) >= SEND_INTERVAL and node.coop_motion() != lease.motion:
		_send_motion(_key(node), false)

func stop(node: Node) -> void:
	var key = _key(node)
	if not _leases.has(key) or int(_leases[key].peer) != multiplayer.get_unique_id() or _leases[key].phase not in ["starting", "live"]: return
	node.coop_stop()
	_leases[key].phase = "stopping"
	_leases[key].deadline = Time.get_ticks_msec() + TIMEOUT
	_send_motion(key, true)

func _send_motion(key: String, final: bool) -> void:
	var lease = _leases[key]
	var node = _node(key)
	if node == null or not _online(): return
	lease.seq += 1
	lease.sent_at = Time.get_ticks_msec()
	var motion = node.coop_motion()
	if multiplayer.is_server(): _host_motion(1, key, lease.token, int(lease.seq), motion, float(lease.elapsed), float(lease.step), final)
	else: _motion.rpc_id(1, key, lease.token, int(lease.seq), motion, float(lease.elapsed), float(lease.step), final)

@rpc("any_peer", "call_remote", "reliable")
func _motion(key: String, token: String, seq: int, motion: Dictionary, elapsed: float, step: float, final: bool) -> void:
	if multiplayer.is_server(): _host_motion(multiplayer.get_remote_sender_id(), key, token, seq, motion, elapsed, step, final)

func _host_motion(peer: int, key: String, token: String, seq: int, motion: Dictionary, elapsed: float, step: float, final: bool) -> void:
	if not _lease_matches(key, token) or int(_leases[key].peer) != peer or _leases[key].phase == "settling" or not _ready_world() or _recovery: return
	var lease = _leases[key]
	var node = _node(key)
	if seq <= int(lease.received): return
	if not valid_motion(motion) or not is_finite(elapsed) or not is_finite(step) or elapsed < float(lease.received_elapsed) or step < 0.0: _recover_party(); return
	var duration = elapsed - float(lease.received_elapsed)
	var wall_elapsed = (Time.get_ticks_msec() - int(lease.at)) / 1000.0
	var original_overshoot = max(max(node.valve.min_rotation_radians - float(lease.motion.rad), float(lease.motion.rad) - node.valve.max_rotation_radians), 0.0)
	var allowance = max(step, original_overshoot)
	if elapsed > wall_elapsed + 2.0 or step > elapsed * 10.0 + 0.0001 or abs(float(motion.rad) - float(lease.motion.rad)) > duration * 10.0 + 0.0001:
		_recover_party(); return
	if not node.valve.infinite_rotation and (float(motion.rad) < node.valve.min_rotation_radians - allowance - 0.0001 or float(motion.rad) > node.valve.max_rotation_radians + allowance + 0.0001):
		_recover_party(); return
	lease.received = seq
	lease.received_elapsed = elapsed
	lease.motion = motion.duplicate(true)
	# The host owns shared geometry; local prediction is only the operator's
	# original control. Other members receive bounded-frequency ordered state.
	node.coop_apply_motion(motion)
	_publish("_motion_state", [key, token, _epoch, seq, motion])
	if final: _host_finish(key)

@rpc("authority", "call_remote", "reliable")
func _motion_state(key: String, token: String, epoch: String, seq: int, motion: Dictionary) -> void:
	if epoch != _epoch or not _lease_matches(key, token) or not valid_motion(motion): return
	var lease = _leases[key]
	if seq < int(lease.received): return
	lease.received = seq
	lease.motion = motion.duplicate(true)
	# A delayed echo must not pull the operator back from later original input.
	if int(lease.peer) != multiplayer.get_unique_id(): _node(key).coop_apply_motion(motion)

func _host_finish(key: String) -> void:
	if not _leases.has(key) or _leases[key].phase == "settling": return
	var lease = _leases[key]
	lease.phase = "settling"
	lease.waiting = _peers()
	lease.deadline = Time.get_ticks_msec() + TIMEOUT
	var state = _node(key).coop_state()
	state.revision += 1
	_publish("_stopped", [key, lease.token, _epoch, state])

@rpc("authority", "call_remote", "reliable")
func _stopped(key: String, token: String, epoch: String, state: Dictionary) -> void:
	if epoch != _epoch or not _lease_matches(key, token) or not valid_state(state) or not _ready_world(): return
	var node = _node(key)
	_leases[key].phase = "settling"
	node.coop_stop()
	node.coop_apply(state)
	node.coop_clear_focus()
	if multiplayer.is_server(): _host_stop_ack(1, key, token)
	else: _stop_ack.rpc_id(1, key, token)

@rpc("any_peer", "call_remote", "reliable")
func _stop_ack(key: String, token: String) -> void:
	if multiplayer.is_server(): _host_stop_ack(multiplayer.get_remote_sender_id(), key, token)

func _host_stop_ack(peer: int, key: String, token: String) -> void:
	if not _lease_matches(key, token) or _leases[key].phase != "settling" or peer not in _leases[key].waiting: return
	_leases[key].waiting.erase(peer)
	if _leases[key].waiting.is_empty():
		_release_focus_lock(_leases[key])
		_publish("_lease_released", [key, token, _epoch])

@rpc("authority", "call_remote", "reliable")
func _lease_released(key: String, token: String, epoch: String) -> void:
	if epoch == _epoch and _lease_matches(key, token): _leases.erase(key)

func _release_focus_lock(lease: Dictionary) -> void:
	var locks = _locks()
	if locks == null: return
	if _online() and multiplayer.is_server() and locks._locks.get(lease.focus_key) == lease.peer:
		locks._locks.erase(lease.focus_key)
		locks._send_table()
	if locks._mine == lease.focus_key: locks._mine = ""

func _clear_leases() -> void:
	var focused: Node
	for key in _leases.keys():
		var node = _node(key)
		if node != null:
			node.coop_stop()
			if node.coop_focused(): focused = node
		_release_focus_lock(_leases[key])
	_leases.clear()
	# Clear before original unfocus invokes the parent's stop hook, so reset
	# never emits an old-epoch final packet or reacquires a released focus lock.
	if focused != null: focused.coop_clear_focus()

@rpc("any_peer", "call_remote", "reliable")
func _hello(nonce: String) -> void:
	if not multiplayer.is_server() or not _ready_world() or is_busy(): return
	var peer = multiplayer.get_remote_sender_id()
	if peer not in _peers() or nonce.length() > 100: return
	var states := {}
	for key in _sources: states[key] = _node(key).coop_state()
	_hello_nonces[peer] = nonce
	_sync.rpc_id(peer, nonce, _epoch, states)

@rpc("authority", "call_remote", "reliable")
func _sync(nonce: String, epoch: String, states: Dictionary) -> void:
	if nonce != _nonce or not _ready_world() or is_busy() or not _held.is_empty() or epoch.is_empty() or states.size() != _sources.size(): return
	for key in states:
		if _node(key) == null or not states[key] is Dictionary or not valid_state(states[key]): return
		if epoch == _epoch and int(states[key].revision) < int(_node(key).coop_state().revision): return
	_epoch = epoch
	for key in states: _node(key).coop_apply(states[key])
	_ready_ack.rpc_id(1, epoch, nonce)

@rpc("any_peer", "call_remote", "reliable")
func _ready_ack(epoch: String, nonce: String) -> void:
	var peer = multiplayer.get_remote_sender_id()
	if multiplayer.is_server() and epoch == _epoch and peer in _peers() and _hello_nonces.get(peer) == nonce: _ready_peers[peer] = true

func _recover_party() -> void:
	if _online() and multiplayer.is_server():
		for peer in multiplayer.get_peers(): _need_checkpoint.rpc_id(peer, _epoch)
	_recover()

@rpc("authority", "call_remote", "reliable")
func _need_checkpoint(epoch: String) -> void:
	if epoch == _epoch: _recover()

func _recover_local() -> void:
	if _online() and not multiplayer.is_server() and not _epoch.is_empty(): _uncertain.rpc_id(1, _epoch)
	_recover()

@rpc("any_peer", "call_remote", "reliable")
func _uncertain(epoch: String) -> void:
	if multiplayer.is_server() and epoch == _epoch and multiplayer.get_remote_sender_id() in _peers(): _recover_party()

func _recover() -> void:
	_recovery = true
	_tx.clear()
	_active.clear()
	_pending.clear()
	_clear_leases()
	# Do not call an uncertain installation successful or refund escrow.
	# Only the existing complete checkpoint protocol replaces this timeline.
	notice("checkpoint")

func _host_lost() -> void:
	if not _tx.is_empty() or not _active.is_empty() or not _held.is_empty() or _pending.get("action") == "install": _recover()
	else:
		_pending.clear()
		_clear_leases()
	_epoch = ""

func _peer_left(peer: int) -> void:
	_ready_peers.erase(peer)
	_hello_nonces.erase(peer)
	if not _online() or not multiplayer.is_server(): return
	if not _tx.is_empty() and peer in _tx.members: _recover_party(); return
	for key in _leases.keys():
		var lease = _leases[key]
		if lease.phase == "settling":
			_host_stop_ack(peer, key, lease.token)
		elif int(lease.peer) == peer:
			# Rotation consumes nothing. Keep the last host-confirmed pose and
			# settle the remaining party; no installation-style refund/recovery.
			_node(key).coop_apply_motion(lease.motion)
			_host_finish(key)

func _process(_delta: float) -> void:
	var now = Time.get_ticks_msec()
	if has_active_transactions() and (_world() == null or _world() != Util.World() or not _online()):
		if not _tx.is_empty() or not _active.is_empty() or not _held.is_empty() or _pending.get("action") == "install": _recover()
		else:
			_pending.clear()
			_clear_leases()
		return
	if not _online(): return
	if not _tx.is_empty() and now > int(_tx.deadline): _recover_party(); return
	if not _active.is_empty() and now - int(_active.at) > TIMEOUT + 1000: _recover_local(); return
	if not _pending.is_empty() and now - int(_pending.at) > TIMEOUT + 1000:
		if _pending.action == "install": _recover_local(); return
		# A focus request has not removed inventory. Cancel a late grant locally;
		# its original response will fail the ticket check and settle normally.
		var pending_node = _node(_pending.key)
		_pending.clear()
		if pending_node != null: stop(pending_node)
		notice("busy")
	for key in _leases.keys():
		if not _leases.has(key): continue
		var lease = _leases[key]
		var node = _node(key)
		if lease.phase == "starting" and now - int(lease.at) > TIMEOUT:
			if multiplayer.is_server(): _host_finish(key)
			continue
		if lease.phase in ["stopping", "settling"] and lease.has("deadline") and now > int(lease.deadline): _recover_local(); return
		if lease.phase == "live" and int(lease.peer) == multiplayer.get_unique_id():
			if node == null: _recover_local(); return
			if not node.coop_focused() or Util.Player() == null or Util.Player()._dead or Util.Player().is_frozen(): stop(node)
		# A paused, otherwise healthy focus has no wall-clock lease deadline.
	if not multiplayer.is_server() and _ready_world() and not is_busy() and now > _next_hello:
		_next_hello = now + 1000
		_hello.rpc_id(1, _nonce)

func _send(peer: int, method: String, args: Array) -> void:
	if peer == multiplayer.get_unique_id(): callv(method, args)
	else: callv("rpc_id", [peer, method] + args)

func _publish(method: String, args: Array) -> void:
	for peer in _peers():
		if peer != multiplayer.get_unique_id(): _send(peer, method, args)
	callv(method, args)

func notice(reason: String) -> void:
	var zh = TranslationServer.get_locale().begins_with("zh")
	var message = "请稍候，队友正在完成交互。" if zh else "Wait for your teammate to finish the interaction."
	if reason == "changed": message = "阀门状态已改变，请重新查看。" if zh else "The valve state changed. Check it again."
	elif reason == "missing": message = L10n.tr_prop("prop_valve_need_valve")
	elif reason == "checkpoint": message = "交互结果尚未确认，请让房主共同回读检查点。" if zh else "The interaction outcome is unconfirmed. Ask the host to restore a group checkpoint."
	if Util.Player() != null: Util.simple_message(message)
