extends "res://scripts/puzzle_incense.gd"
## Scene-owned unique ignitions. No item debit, private eligibility or AI change.
const TIMEOUT := 10000
const MAPS := ["res://scenes/venue/venue1_hotel.scn", "res://scenes/venue/venue1_hotel2.scn", "res://scenes/venue/venue1_library.scn"]
class IncenseMonitor:
	extends Node
	func _process(_delta: float) -> void: get_parent()._network_tick()

var _session: Node
var _world_ref: WeakRef
var _epoch := ""
var _nonce := ""
var _revision := 0
var _ticket := 0
var _pending := 0
var _pending_at := 0
var _active := false
var _waiting: Array = []
var _ready_peers := {}
var _hello_nonces := {}
var _last_ticket := {}
var _deadline := 0
var _next_hello := 0
var _failed := false
var _lost_host := false
var _committing := false
var _actor := 0

func _ready() -> void:
	super()
	var world: Node = get_parent()
	while world != null and not world is Scene: world = world.get_parent()
	if world == null or world.scene_file_path not in MAPS: return
	_world_ref = weakref(world)
	_session = get_node_or_null("/root/MPSession")
	if _session == null: return
	add_to_group("CoopInventoryTransactions")
	var monitor = IncenseMonitor.new()
	monitor.name = "CoopIncenseMonitor"
	monitor.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(monitor)
	multiplayer.server_disconnected.connect(_host_lost)
	multiplayer.peer_disconnected.connect(_peer_left)
	_rebind()

func _world() -> Node: return _world_ref.get_ref() if _world_ref != null else null
func _online() -> bool: return is_instance_valid(_session) and _session.is_online()
func _id() -> String: return "%d-%08x" % [Time.get_ticks_usec(), randi()]
func coop_enabled() -> bool: return _lost_host or _online() or (is_instance_valid(_session) and bool(_session.get("_host_lost")))
func mp_syncs_itself() -> bool: return true
func is_busy() -> bool: return _failed or _pending != 0 or _active
func requires_checkpoint() -> bool: return _failed
func has_active_transactions() -> bool: return not _failed and is_busy()
func can_restore_checkpoint() -> bool: return _failed or not is_busy()

func _rebind() -> void:
	_nonce = _id()
	_epoch = _id() if _online() and multiplayer.is_server() else ""
	_revision = 0
	_ticket = 0
	_pending = 0
	_active = false
	_waiting.clear()
	_ready_peers.clear()
	_hello_nonces.clear()
	_last_ticket.clear()
	_next_hello = 0
	_failed = false

func load_vars(data) -> void:
	super(data)
	_rebind()

func on_checkpoint_restored() -> void:
	_lost_host = false
	_rebind()

func _world_ready() -> bool:
	if not _online() or _lost_host or _world() == null or _world() != Util.World() or not _world().is_node_ready() or Util.Player() == null: return false
	var saves = _session.get_node_or_null("MPSaves")
	var barrier = _session.get_node_or_null("SceneBarrier")
	return saves != null and not saves.saving() and not saves.loading() and not saves._failed_load and saves._local_load_ready and saves._notified_player == Util.Player() and (barrier == null or not barrier.is_waiting())

func _blocked() -> bool:
	if not _world_ready() or _failed or get_tree().paused or _session.is_travel_busy(): return true
	for group in ["CoopInventoryTransactions", "CoopNarrativeSequences"]:
		for service in get_tree().get_nodes_in_group(group):
			if service != self and service.has_method("is_busy") and service.is_busy(): return true
	return false

func coop_can_check() -> bool: return not _epoch.is_empty() and _pending == 0 and not _blocked()

func coop_notice() -> void:
	var zh = TranslationServer.get_locale().begins_with("zh")
	Util.simple_message(("此机关状态待恢复，请读取共同存档。" if zh else "Restore the party checkpoint to continue.") if _failed or _lost_host else ("请稍候再试。" if zh else "Please try again shortly."))

func _members() -> Array:
	var peers: Array = _session.peers_in_scene().duplicate()
	if 1 not in peers: peers.append(1)
	return peers

func _items() -> Dictionary:
	var found := {}
	if _world() == null: return found
	for node in _world().find_children("*", "Node3D", true, false):
		if node.has_method("coop_host_ignite") and node.get("incense_data") == self:
			found[str(_world().get_path_to(node))] = node
	return found

func _near(peer: int, item: Node3D) -> bool:
	var actor = Util.Player() if peer == multiplayer.get_unique_id() else _session.get_remote_players().get(peer)
	if not is_instance_valid(actor): return false
	if actor == Util.Player() and actor._dead: return false
	if actor != Util.Player() and actor.is_dead(): return false
	return actor.global_position.distance_to(item.global_position) < 5.0

func request_ignite(item: Node3D) -> void:
	var items = _items()
	var path = str(_world().get_path_to(item)) if _world() != null and is_instance_valid(item) else ""
	var player = Util.Player()
	if not coop_can_check() or not items.has(path) or player == null or player._dead or player.is_frozen() or player.in_focus() or player.is_reading_messages() or not _near(multiplayer.get_unique_id(), item):
		coop_notice()
		return
	_ticket += 1
	_pending = _ticket
	_pending_at = Time.get_ticks_msec()
	if multiplayer.is_server(): _host_request(1, _nonce, _epoch, _ticket, path)
	else: _session.host_rpc(self, "_request", [_nonce, _epoch, _ticket, path])

@rpc("any_peer", "call_remote", "reliable")
func _request(nonce: String, epoch: String, ticket: int, path: String) -> void:
	if multiplayer.is_server(): _host_request(multiplayer.get_remote_sender_id(), nonce, epoch, ticket, path)

func _host_request(peer: int, nonce: String, epoch: String, ticket: int, path: String) -> void:
	if not _online() or epoch != _epoch or peer not in _members() or nonce != (_nonce if peer == 1 else _ready_peers.get(peer, "")) or ticket <= 0: return
	if ticket <= int(_last_ticket.get(peer, 0)): return
	_last_ticket[peer] = ticket
	var items = _items()
	var ready = true
	for member in _members():
		if member != 1 and not _ready_peers.has(member): ready = false
	if _blocked() or not ready or not items.has(path) or not _near(peer, items[path]):
		_send(peer, "_result", [_epoch, ticket, path, false])
		return
	if not _valid_snapshot(_snapshot()):
		# Do not invent ignitions or repair a mismatched older checkpoint.
		_report_failure()
		return
	var item = items[path]
	if item._is_ignited:
		_send(peer, "_result", [_epoch, ticket, path, true])
		return
	# Each request is synchronous on the host. Other incense may commit while
	# a previous ACK is pending; no stale count is accepted from any client.
	_actor = peer
	_committing = true
	item.coop_host_ignite()
	_committing = false
	_actor = 0
	_revision += 1
	_waiting = _members()
	_deadline = Time.get_ticks_msec() + TIMEOUT
	_publish("_commit", [_epoch, _revision, peer, ticket, path, _snapshot()])

func emit(action: String) -> void:
	if not coop_enabled() or (_committing and multiplayer.is_server() and action == "ignited"):
		super.emit(action)

func _show_ignited_message(remaining: int) -> void:
	if not coop_enabled() or (_committing and _actor == multiplayer.get_unique_id()):
		super._show_ignited_message(remaining)

func _snapshot() -> Dictionary:
	var states := {}
	var items = _items()
	for path in items: states[path] = items[path]._is_ignited
	return {"count": _ignited_incense_count, "items": states, "remaining": _world().get_remaining_incense_count()}

func _valid_snapshot(state: Dictionary) -> bool:
	if not state.get("items") is Dictionary or not state.get("count") is int or state.count < 0 or not state.get("remaining") is int: return false
	var items = _items()
	if items.size() != state.items.size(): return false
	var ignited := 0
	for path in items:
		if not state.items.has(path) or not state.items[path] is bool: return false
		if state.items[path]: ignited += 1
	return state.count == ignited

func _apply_snapshot(state: Dictionary) -> void:
	_ignited_incense_count = state.count
	var items = _items()
	for path in items: items[path].coop_apply_ignited(state.items[path])
	super._apply_pressure_release(state.remaining)

@rpc("authority", "call_remote", "reliable")
func _commit(epoch: String, revision: int, actor: int, ticket: int, path: String, state: Dictionary) -> void:
	if epoch != _epoch or _failed or not _world_ready() or revision < _revision: return
	if not _valid_snapshot(state) or not state.items.get(path, false): _report_failure(); return
	var fresh = revision > _revision
	if fresh and revision != _revision + 1: _report_failure(); return
	_revision = revision
	_active = true
	_deadline = Time.get_ticks_msec() + TIMEOUT
	if fresh:
		_apply_snapshot(state)
		_items()[path].coop_apply_ignited(true, true)
		if actor == multiplayer.get_unique_id() and ticket == _pending and Util.Player() != null and not Util.Player()._dead:
			super._show_ignited_message(state.remaining)
	if actor == multiplayer.get_unique_id() and ticket == _pending: _pending = 0
	if multiplayer.is_server(): _host_ack(1, epoch, revision)
	else: _session.host_rpc(self, "_ack", [_epoch, _revision])

@rpc("any_peer", "call_remote", "reliable")
func _ack(epoch: String, revision: int) -> void:
	if multiplayer.is_server(): _host_ack(multiplayer.get_remote_sender_id(), epoch, revision)

func _host_ack(peer: int, epoch: String, revision: int) -> void:
	if epoch != _epoch or revision != _revision or _failed or not _active or peer not in _waiting: return
	_waiting.erase(peer)
	if _waiting.is_empty(): _publish("_settled", [_epoch, _revision])

@rpc("authority", "call_remote", "reliable")
func _settled(epoch: String, revision: int) -> void:
	if epoch == _epoch and revision == _revision and not _failed: _active = false

@rpc("authority", "call_remote", "reliable")
func _result(epoch: String, ticket: int, path: String, already: bool) -> void:
	if epoch != _epoch or ticket != _pending: return
	_pending = 0
	if already and _items().has(path): _items()[path].emit("check")
	else: coop_notice()

func _network_tick() -> void:
	if not _online() or _failed: return
	if multiplayer.is_server():
		if _epoch.is_empty() and _world_ready(): _rebind()
	elif _epoch.is_empty() and _world_ready() and Time.get_ticks_msec() >= _next_hello:
		_next_hello = Time.get_ticks_msec() + 500
		_session.host_rpc(self, "_hello", [_nonce])
	if (_active and Time.get_ticks_msec() > _deadline) or (_pending != 0 and Time.get_ticks_msec() > _pending_at + TIMEOUT): _report_failure()

@rpc("any_peer", "call_remote", "reliable")
func _hello(nonce: String) -> void:
	if not multiplayer.is_server() or not _world_ready() or is_busy(): return
	var peer = multiplayer.get_remote_sender_id()
	if peer not in _members() or nonce.is_empty() or nonce.length() > 100: return
	if not _valid_snapshot(_snapshot()): _report_failure(); return
	_hello_nonces[peer] = nonce
	_send(peer, "_welcome", [nonce, _epoch, _revision, _snapshot()])

@rpc("authority", "call_remote", "reliable")
func _welcome(nonce: String, epoch: String, revision: int, state: Dictionary) -> void:
	if nonce != _nonce or is_busy() or not _world_ready() or not _valid_snapshot(state): return
	if epoch == _epoch and revision < _revision: return
	_epoch = epoch
	_revision = revision
	_apply_snapshot(state)
	_session.host_rpc(self, "_hello_ack", [_nonce, _epoch, _revision])

@rpc("any_peer", "call_remote", "reliable")
func _hello_ack(nonce: String, epoch: String, revision: int) -> void:
	var peer = multiplayer.get_remote_sender_id()
	if multiplayer.is_server() and epoch == _epoch and revision == _revision and _world_ready() and peer in _members() and _hello_nonces.get(peer, "") == nonce:
		_ready_peers[peer] = nonce

func _send(peer: int, method: StringName, args: Array) -> void:
	if peer == multiplayer.get_unique_id(): callv(method, args)
	else: _session.scene_rpc_to(peer, self, method, args)

func _publish(method: StringName, args: Array) -> void:
	# Queue before local synchronous ACK can publish the settled packet.
	_session.scene_rpc(self, method, args.duplicate(true))
	callv(method, args)

func _report_failure() -> void:
	if _failed: return
	if multiplayer.is_server(): _publish("_recover", [_epoch])
	else:
		_recover(_epoch)
		_session.host_rpc(self, "_client_failed", [_epoch])

@rpc("authority", "call_remote", "reliable")
func _recover(epoch: String) -> void:
	if epoch == _epoch: _failed = true

@rpc("any_peer", "call_remote", "reliable")
func _client_failed(epoch: String) -> void:
	if multiplayer.is_server() and epoch == _epoch and multiplayer.get_remote_sender_id() in _members(): _report_failure()

func _host_lost() -> void:
	_lost_host = true
	if is_busy(): _failed = true

func _peer_left(peer: int) -> void:
	_ready_peers.erase(peer)
	_hello_nonces.erase(peer)
	if _online() and multiplayer.is_server() and _active and peer in _waiting: _report_failure()
