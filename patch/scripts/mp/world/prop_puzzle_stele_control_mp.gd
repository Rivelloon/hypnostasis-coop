extends "res://scripts/props/prop_puzzle_stele_control.gd"
## One scene-owned FIFO for all four authored steles. No inventory escrow.
const TIMEOUT := 10000
class SteleMonitor:
	extends Node
	func _process(_delta: float) -> void: get_parent()._network_tick()

var _session: Node
var _world: Node
var _epoch := ""
var _nonce := ""
var _revision := 0
var _serial := 0
var _ready_peers := {}
var _seen := {}
var _queue: Array = []
var _pending := ""
var _pending_queued := false
var _active := {}
var _phase := ""
var _waiting: Array = []
var _network_waiting: Array = []
var _deadline := 0
var _pending_deadline := 0
var _next_hello := 0
var _failed := false
var _lost_host := false
var _view_player: WeakRef

func _ready() -> void:
	super()
	_session = get_node_or_null("/root/MPSession")
	# Child _ready can precede Util's cached World refresh.
	_world = get_parent()
	while _world != null and not _world is Scene: _world = _world.get_parent()
	add_to_group("CoopInventoryTransactions")
	var monitor = SteleMonitor.new()
	monitor.name = "CoopSteleMonitor"
	monitor.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(monitor)
	multiplayer.server_disconnected.connect(_host_lost)
	multiplayer.peer_disconnected.connect(_peer_left)
	_rebind()

func mp_syncs_itself() -> bool: return true
func is_busy() -> bool: return _failed or _pending != "" or not _active.is_empty() or not _queue.is_empty()
func requires_checkpoint() -> bool: return _failed
func has_active_transactions() -> bool: return not _failed and is_busy()
func can_restore_checkpoint() -> bool: return _failed or not is_busy()
func _online() -> bool: return is_instance_valid(_session) and _session.is_online()
func _id() -> String: return "%d-%08x" % [Time.get_ticks_usec(), randi()]
func coop_enabled() -> bool: return _lost_host or _online() or (is_instance_valid(_session) and bool(_session.get("_host_lost")))
func coop_can_touch() -> bool: return not _lost_host and not _failed and _pending == "" and _world_ready()

func _rebind() -> void:
	_restore_view()
	_nonce = _id()
	_epoch = _id() if _online() and multiplayer.is_server() else ""
	_revision = 0
	_serial = 0
	_ready_peers.clear()
	_seen.clear()
	_queue.clear()
	_pending = ""
	_pending_queued = false
	_active.clear()
	_phase = ""
	_waiting.clear()
	_network_waiting.clear()
	_failed = false
	_next_hello = 0

func load_vars(data: Dictionary) -> void:
	_rebind()
	super(data)

func scene_loaded() -> void:
	super()
	_rebind()

func on_checkpoint_restored() -> void: _rebind()

func _world_ready() -> bool:
	if not _online() or _lost_host or not is_instance_valid(_world) or _world != Util.World() or not _world.is_node_ready() or Util.Player() == null: return false
	var saves = _session.get_node_or_null("MPSaves")
	var barrier = _session.get_node_or_null("SceneBarrier")
	return saves != null and not saves.saving() and not saves.loading() and not saves._failed_load and saves._local_load_ready and saves._notified_player == Util.Player() and (barrier == null or not barrier.is_waiting())

func _blocked() -> bool:
	if not _world_ready() or _failed or _session.is_travel_busy(): return true
	for group in ["CoopInventoryTransactions", "CoopNarrativeSequences"]:
		for service in get_tree().get_nodes_in_group(group):
			if service != self and service.has_method("is_busy") and service.is_busy(): return true
	return false

func _members() -> Array:
	var peers: Array = _session.peers_in_scene().duplicate()
	peers.append(1)
	return peers

func _near(peer: int, index: int) -> bool:
	if index < 0 or index >= steles.size(): return false
	var actor = Util.Player() if peer == multiplayer.get_unique_id() else _session.get_remote_players().get(peer)
	if actor == null: return false
	if actor == Util.Player() and actor._dead: return false
	if actor != Util.Player() and actor.is_dead(): return false
	return actor.global_position.distance_to(steles[index].global_position) < 5.0

func _actor_ready(index: int) -> bool:
	var p = Util.Player()
	return p != null and not p._dead and not p.is_frozen() and not p.in_focus() and not p.is_reading_messages() and not get_tree().paused and p.inventory_control.grabbed_item_data == null and _near(multiplayer.get_unique_id(), index) and p.get_viewport().get_camera_3d() == p.cam

func coop_toggle(stele: Node) -> void:
	var index = steles.find(stele)
	if _lost_host or _pending != "" or _epoch == "" or _blocked() or not _actor_ready(index): return
	_pending = _id()
	_pending_queued = false
	_pending_deadline = Time.get_ticks_msec() + TIMEOUT
	if multiplayer.is_server(): _host_request(1, _nonce, _epoch, _pending, index)
	else: _session.host_rpc(self, "_request", [_nonce, _epoch, _pending, index])

@rpc("any_peer", "call_remote", "reliable")
func _request(nonce: String, epoch: String, ticket: String, index: int) -> void:
	if multiplayer.is_server(): _host_request(multiplayer.get_remote_sender_id(), nonce, epoch, ticket, index)

func _host_request(peer: int, nonce: String, epoch: String, ticket: String, index: int) -> void:
	if peer not in _members() or ticket.is_empty() or ticket.length() > 100: return
	if epoch != _epoch or (peer != 1 and _ready_peers.get(peer, "") != nonce):
		_send(peer, "_stale", [nonce])
		return
	var key = str(peer) + "/" + ticket
	if _seen.has(key): return
	if _blocked() or not _near(peer, index) or is_complete():
		_send(peer, "_result", [_epoch, ticket, 1 if is_complete() else 2])
		return
	# At most one outstanding confirmed action per actor, even under retries.
	for request in _queue:
		if request.actor == peer: return
	if not _active.is_empty() and _active.actor == peer: return
	_seen[key] = true
	_queue.append({"actor": peer, "ticket": ticket, "index": index})
	_send(peer, "_queued", [_epoch, ticket])
	_start_next.call_deferred()

func _start_next() -> void:
	if not _online() or not multiplayer.is_server() or not _active.is_empty() or _queue.is_empty() or _blocked(): return
	var members = _members()
	for peer in members:
		if peer != 1 and not _ready_peers.has(peer): return
	var request: Dictionary = _queue.pop_front()
	if request.actor not in members or not _near(request.actor, request.index) or is_complete():
		_send(request.actor, "_result", [_epoch, request.ticket, 1 if is_complete() else 2])
		_start_next.call_deferred()
		return
	_serial += 1
	request.token = _epoch + "/" + str(_serial)
	_waiting = members.duplicate()
	_network_waiting = members.duplicate()
	_deadline = Time.get_ticks_msec() + TIMEOUT
	_publish("_prepare", [_epoch, _revision, request, _snapshot()])

@rpc("authority", "call_remote", "reliable")
func _prepare(epoch: String, revision: int, request: Dictionary, before: Dictionary) -> void:
	if epoch != _epoch or _failed: return
	if not _active.is_empty() or revision != _revision or before != _snapshot():
		_report_failure()
		return
	_active = request.duplicate(true)
	_phase = "prepare"
	_deadline = Time.get_ticks_msec() + TIMEOUT
	var accepted = not _blocked()
	if request.actor == multiplayer.get_unique_id():
		accepted = accepted and request.ticket == _pending and _actor_ready(request.index)
		if accepted: _take_view()
	if multiplayer.is_server(): _host_prepared(1, epoch, request.token, accepted)
	else: _session.host_rpc(self, "_prepared", [epoch, request.token, accepted])

@rpc("any_peer", "call_remote", "reliable")
func _prepared(epoch: String, token: String, accepted: bool) -> void:
	if multiplayer.is_server(): _host_prepared(multiplayer.get_remote_sender_id(), epoch, token, accepted)

func _matches(epoch: String, token: String) -> bool:
	return epoch == _epoch and not _failed and not _active.is_empty() and _active.token == token

func _host_prepared(peer: int, epoch: String, token: String, accepted: bool) -> void:
	if not _matches(epoch, token) or _phase != "prepare" or peer not in _waiting: return
	if not accepted:
		_send(_active.actor, "_result", [_epoch, _active.ticket, 2])
		_publish("_release", [_epoch, token])
		_start_next.call_deferred()
		return
	_waiting.erase(peer)
	if _waiting.is_empty():
		_publish("_started", [epoch, token])
		# The author's timer pauses with the game, not with wall-clock time.
		Util.timer(self, SHOW_CHANGE_DELAY, _host_toggle.bind(epoch, token))

@rpc("authority", "call_remote", "reliable")
func _started(epoch: String, token: String) -> void:
	if _matches(epoch, token): _phase = "delay"

func _host_toggle(epoch: String, token: String) -> void:
	if not _matches(epoch, token) or _phase != "delay" or not _online() or not multiplayer.is_server(): return
	var stele = steles[_active.index]
	stele._activated = not stele._activated
	_apply_state(stele.symbol_left, stele.symbol_center, stele.symbol_right)
	_revision += 1
	_waiting = _members()
	_network_waiting = _waiting.duplicate()
	_deadline = Time.get_ticks_msec() + TIMEOUT
	_publish("_commit", [epoch, token, _revision, _snapshot()])

func _apply_state(a: PuzzleStele.Symbol, b: PuzzleStele.Symbol, c: PuzzleStele.Symbol) -> bool:
	if not coop_enabled(): return super._apply_state(a, b, c)
	# Exact authored reversible XOR; move only the completion message to actor.
	symbol_state[a] = not symbol_state[a]
	symbol_state[b] = not symbol_state[b]
	symbol_state[c] = not symbol_state[c]
	_update_decals()
	return is_complete()

@rpc("authority", "call_remote", "reliable")
func _commit(epoch: String, token: String, revision: int, state: Dictionary) -> void:
	if not _matches(epoch, token) or _phase != "delay": return
	if not _valid_snapshot(state) or revision != _revision + (0 if multiplayer.is_server() else 1):
		_report_failure()
		return
	_revision = revision
	_apply_snapshot(state)
	_update_decals()
	_phase = "effect"
	_deadline = Time.get_ticks_msec() + TIMEOUT
	if multiplayer.is_server(): _host_state_ack(1, epoch, token)
	else: _session.host_rpc(self, "_state_ack", [epoch, token])
	if is_complete():
		var p = Util.Player()
		if _active.actor == multiplayer.get_unique_id() and p != null and not p._dead and p.get_viewport().get_camera_3d() == camera:
			Util.multiple_messages([L10n.tr_prop("prop_stele_control_all_activated")])
		# Author's actual animation_finished callback, not an elapsed-time guess.
		_drop_door(_effect_done.bind(epoch, token))
	else:
		Util.timer(self, SHOW_DURATION - SHOW_CHANGE_DELAY, _effect_done.bind(epoch, token))

@rpc("any_peer", "call_remote", "reliable")
func _state_ack(epoch: String, token: String) -> void:
	if multiplayer.is_server(): _host_state_ack(multiplayer.get_remote_sender_id(), epoch, token)

func _host_state_ack(peer: int, epoch: String, token: String) -> void:
	if _matches(epoch, token): _network_waiting.erase(peer)

func _effect_done(epoch: String, token: String) -> void:
	if not _matches(epoch, token) or _phase != "effect": return
	_restore_view()
	_phase = "done"
	if multiplayer.is_server(): _host_done(1, epoch, token)
	else: _session.host_rpc(self, "_done", [epoch, token])

@rpc("any_peer", "call_remote", "reliable")
func _done(epoch: String, token: String) -> void:
	if multiplayer.is_server(): _host_done(multiplayer.get_remote_sender_id(), epoch, token)

func _host_done(peer: int, epoch: String, token: String) -> void:
	if not _matches(epoch, token) or peer not in _waiting: return
	_waiting.erase(peer)
	if _waiting.is_empty():
		print("COOP_STELE settled ", token, " revision=", _revision, " symbols=", _snapshot().symbol_state)
		_send(_active.actor, "_result", [epoch, _active.ticket, 0])
		_publish("_release", [epoch, token])
		_start_next.call_deferred()

@rpc("authority", "call_remote", "reliable")
func _release(epoch: String, token: String) -> void:
	if not _matches(epoch, token): return
	_restore_view()
	_active.clear()
	_phase = ""
	_waiting.clear()
	_network_waiting.clear()

func _take_view() -> void:
	if camera == null: return
	var p = Util.Player()
	_view_player = weakref(p)
	p.freeze()
	p.hide_basic_gui()
	camera.make_current()

func _restore_view() -> void:
	var p = _view_player.get_ref() if _view_player != null else null
	_view_player = null
	# Never steal a newer/death/reading view or unfreeze a replacement Player.
	if p == null or p != Util.Player() or p._dead or not p.is_inside_tree() or not is_instance_valid(camera): return
	if p.get_viewport().get_camera_3d() != camera: return
	p.cam.make_current()
	p.show_basic_gui()
	p.unfreeze()

func _snapshot() -> Dictionary:
	var data := {}
	super.save_vars(data)
	data["steles"] = []
	for stele in steles: data.steles.append(stele._activated)
	return data

func _valid_snapshot(data: Dictionary) -> bool:
	if not data.get("symbol_state") is Array or data.symbol_state.size() != 4 or not data.get("steles") is Array or data.steles.size() != steles.size(): return false
	for value in data.symbol_state + data.steles:
		if not value is bool: return false
	return true

func _apply_snapshot(data: Dictionary) -> void:
	super.load_vars(data)
	for index in steles.size(): steles[index]._activated = data.steles[index]

@rpc("authority", "call_remote", "reliable")
func _queued(epoch: String, ticket: String) -> void:
	if epoch == _epoch and ticket == _pending: _pending_queued = true

@rpc("authority", "call_remote", "reliable")
func _result(epoch: String, ticket: String, notice: int) -> void:
	if epoch != _epoch or ticket != _pending: return
	_pending = ""
	_pending_queued = false
	if notice == 1: Util.simple_message(L10n.tr_prop("prop_stele_activated"))
	elif notice == 2: Util.simple_message("石碑暂时无法操作，请稍后重试。")

@rpc("authority", "call_remote", "reliable")
func _stale(nonce: String) -> void:
	if nonce != _nonce or not _active.is_empty(): return
	_epoch = ""
	_pending = ""
	_pending_queued = false

func _network_tick() -> void:
	if not _online() or _failed: return
	if multiplayer.is_server():
		if _epoch == "" and _world_ready(): _rebind()
		_start_next()
	elif _epoch == "" and _world_ready() and Time.get_ticks_msec() >= _next_hello:
		_next_hello = Time.get_ticks_msec() + 500
		_session.host_rpc(self, "_hello", [_nonce])
	var network_wait = _phase == "prepare" or (multiplayer.is_server() and _phase in ["effect", "done"] and not _network_waiting.is_empty())
	if (network_wait and Time.get_ticks_msec() > _deadline) or (_pending != "" and not _pending_queued and Time.get_ticks_msec() > _pending_deadline): _report_failure()

@rpc("any_peer", "call_remote", "reliable")
func _hello(nonce: String) -> void:
	if not multiplayer.is_server() or not _world_ready() or _failed or not _active.is_empty(): return
	var peer = multiplayer.get_remote_sender_id()
	if peer not in _members() or nonce.is_empty() or nonce.length() > 100: return
	_send(peer, "_welcome", [nonce, _epoch, _revision, _snapshot()])

@rpc("authority", "call_remote", "reliable")
func _welcome(nonce: String, epoch: String, revision: int, state: Dictionary) -> void:
	if nonce != _nonce or not _active.is_empty() or _failed or not _world_ready() or not _valid_snapshot(state): return
	_epoch = epoch
	_revision = revision
	_apply_snapshot(state)
	set_emission()
	_session.host_rpc(self, "_hello_ack", [_nonce, _epoch])

@rpc("any_peer", "call_remote", "reliable")
func _hello_ack(nonce: String, epoch: String) -> void:
	if multiplayer.is_server() and epoch == _epoch and _world_ready() and multiplayer.get_remote_sender_id() in _members(): _ready_peers[multiplayer.get_remote_sender_id()] = nonce

func _send(peer: int, method: StringName, args: Array) -> void:
	if peer == multiplayer.get_unique_id(): callv(method, args)
	else: _session.scene_rpc_to(peer, self, method, args)

func _publish(method: StringName, args: Array) -> void:
	# Enqueue the wire packet first; local callbacks can synchronously ACK/release.
	_session.scene_rpc(self, method, args.duplicate(true))
	callv(method, args)

func _report_failure() -> void:
	if multiplayer.is_server(): _publish("_recover", [_epoch])
	else:
		_recover(_epoch)
		_session.host_rpc(self, "_client_failed", [_epoch])

@rpc("authority", "call_remote", "reliable")
func _recover(epoch: String) -> void:
	if epoch != _epoch: return
	_failed = true
	_restore_view()

@rpc("any_peer", "call_remote", "reliable")
func _client_failed(epoch: String) -> void:
	if multiplayer.is_server() and epoch == _epoch and multiplayer.get_remote_sender_id() in _members(): _report_failure()

func _host_lost() -> void:
	_lost_host = true
	if is_busy(): _failed = true
	_restore_view()

func _peer_left(peer: int) -> void:
	var participated = _ready_peers.has(peer)
	_ready_peers.erase(peer)
	if not _online() or not multiplayer.is_server(): return
	if not _active.is_empty() and participated: _report_failure()
	else:
		_queue = _queue.filter(func(request): return request.actor != peer)

func _exit_tree() -> void: _restore_view()
