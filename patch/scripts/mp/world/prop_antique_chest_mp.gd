extends "res://scripts/props/prop_antique_chest.gd"
## One shared chest: one key, then a separate press opens one original pickup.
const KEY := "antique_chest_key"
const TIMEOUT := 10000
class ChestMonitor:
	extends Node
	func _process(delta: float) -> void: get_parent()._network_tick(delta)

var _session: Node
var _epoch := ""
var _nonce := ""
var _revision := 0
var _ready_peers: Dictionary = {}
var _pending := ""
var _active := ""
var _waiting: Array = []
var _network_waiting: Array = []
var _deadline := 0
var _next_hello := 0
var _settling: Dictionary = {}
var _failed := false
var _lost_host := false
var _spawned: Node
var _lid_target := Vector3.ZERO

func _ready() -> void:
	super()
	_session = get_node_or_null("/root/MPSession")
	add_to_group("CoopInventoryTransactions")
	# Only networking keeps ticking during a menu/read pause. The original chest
	# and its bound one-second tween retain their inherited pause behavior.
	var monitor = ChestMonitor.new()
	monitor.name = "CoopChestMonitor"
	monitor.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(monitor)
	multiplayer.server_disconnected.connect(_on_host_lost)
	multiplayer.peer_disconnected.connect(_on_peer_left)
	_rebind()

func mp_syncs_itself() -> bool: return true
func is_busy() -> bool: return _failed or _active != "" or _pending != ""
func requires_checkpoint() -> bool: return _failed
func can_restore_checkpoint() -> bool: return _failed or not is_busy()
func _online() -> bool: return _session != null and _session.is_online()
func _id() -> String: return "%d-%08x" % [Time.get_ticks_usec(), randi()]
func _state() -> Dictionary: return {"_locked": locked, "_opened": opened}

func _rebind() -> void:
	_nonce = _id()
	_epoch = _id() if _online() and multiplayer.is_server() else ""
	_revision = 0
	_ready_peers.clear()
	_pending = ""
	_active = ""
	_waiting.clear()
	_network_waiting.clear()
	_settling.clear()
	_failed = false
	_next_hello = 0

func load_vars(data: Dictionary) -> void:
	super(data)
	_rebind()

func scene_loaded() -> void: _rebind()
func on_checkpoint_restored() -> void: _rebind()

func _progress_ready() -> bool:
	var progress = _session.get_node_or_null("SharedProgress")
	if progress == null: return false
	if progress.has_method("_restore_blocked") and progress._restore_blocked(): return false
	return progress._resync_after == 0 and progress._pending.is_empty() and progress._baseline_player == Util.Player()

func _progress_cohort() -> String:
	var cohort = _session.get_node("SharedProgress").get("_restore_cohort")
	return cohort if cohort is String else ""

func _world_ready() -> bool:
	if not _online() or Util.World() == null or Util.Player() == null: return false
	var saves = _session.get_node_or_null("MPSaves")
	var barrier = _session.get_node_or_null("SceneBarrier")
	return (saves == null or (not saves.saving() and not saves.loading())) and (barrier == null or not barrier.is_waiting()) and _progress_ready()

func _blocked() -> bool:
	if not _world_ready() or _failed or get_tree().paused or _session.is_travel_busy(): return true
	for group in ["CoopInventoryTransactions", "CoopNarrativeSequences"]:
		for service in get_tree().get_nodes_in_group(group):
			if service != self and service.has_method("is_busy") and service.is_busy(): return true
	return false

func _near(peer: int) -> bool:
	var actor = Util.Player() if peer == multiplayer.get_unique_id() else _session.get_remote_players().get(peer)
	if actor == null: return false
	if actor == Util.Player() and actor._dead: return false
	if actor != Util.Player() and actor.is_dead(): return false
	return actor.global_position.distance_to(interaction_body.global_position) < 3.0

func _keys() -> int:
	var p = Util.Player()
	var count := 0
	if p != null:
		for item in p.inventory_data.keychain_item_datas:
			if item.unique_name == KEY: count += item.quantity if item.is_stackable else 1
	return count

func emit(input: String) -> void:
	# A disconnected guest still has the old world during the return-to-menu wait.
	if _lost_host or (_session != null and bool(_session.get("_host_lost"))): return
	if not _online():
		super(input)
		return
	if opened or is_busy() or _blocked() or _epoch == "": return
	_pending = _id()
	_deadline = Time.get_ticks_msec() + TIMEOUT
	print("COOP_ANTIQUE_CHEST request ", JSON.stringify({"actor": multiplayer.get_unique_id(), "ticket": _pending, "epoch": _epoch, "revision": _revision, "locked": locked, "opened": opened}))
	if multiplayer.is_server(): _host_request(1, _pending, _epoch, _revision, _state())
	else: _session.host_rpc(self, "_request", [_pending, _epoch, _revision, _state()])

@rpc("any_peer", "call_remote", "reliable")
func _request(ticket: String, epoch: String, revision: int, expected: Dictionary) -> void:
	if multiplayer.is_server(): _host_request(multiplayer.get_remote_sender_id(), ticket, epoch, revision, expected)

func _host_request(peer: int, ticket: String, epoch: String, revision: int, expected: Dictionary) -> void:
	var members: Array = _session.peers_in_scene().duplicate()
	members.append(1)
	if peer not in members or ticket.length() > 100: return
	# Never reinterpret a request made while locked as the following open press.
	if epoch != _epoch or revision != _revision or expected != _state() or opened or _active != "" or _blocked() or not _near(peer):
		_send(peer, "_result", [ticket, ""])
		return
	for member in members:
		if member != 1 and (not _ready_peers.has(member) or _ready_peers[member] != _progress_cohort()):
			_send(peer, "_result", [ticket, ""])
			return
	if locked and not Util.Player().has_item(KEY):
		_publish("_locked_sound", [])
		_send(peer, "_result", [ticket, "prop_antique_chest_need_key"])
		return
	_revision += 1
	_active = _epoch + "/" + str(_revision)
	_waiting = members
	_network_waiting = members.duplicate()
	_deadline = Time.get_ticks_msec() + TIMEOUT
	_publish("_begin", [_epoch, _active])
	if locked:
		locked = false
		Util.Player().remove_item(KEY)
		# Both RPCs use the host's default reliable channel 0. SharedProgress's
		# same-cohort _net_keychain/_queue applies this delta before our commit;
		# restored/deferred progress is excluded by hello and _world_ready.
		# Another peer's legitimate key gain need not match an absolute total.
		_session.get_node("SharedProgress")._flush_local(Util.Player())
		_publish("_commit", [_epoch, _revision, _state(), "unlock", _progress_cohort(), ""])
		_send(peer, "_result", [ticket, "prop_antique_chest_unlocked"])
	else:
		# Only the host executes the author's item creation, sound and 1s tween.
		_spawned = null
		var world = Util.World()
		world.child_entered_tree.connect(_capture_item)
		_lid_target = rotate_target.rotation_degrees + Vector3(-95, 0, 0)
		super.emit("check")
		world.child_entered_tree.disconnect(_capture_item)
		_finish_open.call_deferred(_epoch, _active, peer, ticket)

func _capture_item(node: Node) -> void:
	if node is PickUp:
		# Captured synchronously before NetPickups names the deferred spawn.
		node.set_meta("coop_world_reward", true)
		_spawned = node

func _finish_open(epoch: String, token: String, actor: int, ticket: String) -> void:
	if epoch != _epoch or token != _active or _failed: return
	var drop := ""
	if item_res != null:
		var net = Util.World().get_node_or_null("NetPickups")
		if not is_instance_valid(_spawned) or net == null: _fail_party(); return
		drop = str(Util.World().get_path_to(_spawned))
		if not net._dynamic.has(drop): _fail_party(); return
	_publish("_commit", [_epoch, _revision, _state(), "open", _progress_cohort(), drop])
	_send(actor, "_result", [ticket, ""])

@rpc("authority", "call_remote", "reliable")
func _begin(epoch: String, token: String) -> void:
	if epoch != _epoch or _failed: return
	_active = token
	_deadline = Time.get_ticks_msec() + TIMEOUT

@rpc("authority", "call_remote", "reliable")
func _commit(epoch: String, revision: int, state: Dictionary, effect: String, cohort: String, drop: String) -> void:
	if epoch != _epoch or _failed or _active != epoch + "/" + str(revision) or not _settling.is_empty(): return
	if cohort != _progress_cohort():
		_failed = true
		if multiplayer.is_server(): _fail_party()
		else: _session.host_rpc(self, "_client_failed", [_epoch])
		return
	_revision = revision
	locked = bool(state._locked)
	opened = bool(state._opened)
	if effect == "unlock": Util.play_sound(sound_unlocked, global_position)
	elif effect == "open" and not multiplayer.is_server():
		_lid_target = rotate_target.rotation_degrees + Vector3(-95, 0, 0)
		get_tree().create_tween().tween_property(rotate_target, "rotation_degrees", _lid_target, 1.0)
		interaction_body.process_mode = Node.PROCESS_MODE_DISABLED
		interaction_body.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		Util.play_sound(sound_open, global_position)
	_settling = {"cohort": cohort, "open": effect == "open", "drop": drop, "registered": drop == "", "ready": false, "acked": false}
	_poll_settle()

func _poll_settle() -> void:
	if _settling.is_empty() or _settling.acked or _failed: return
	if not _settling.registered:
		var net = Util.World().get_node_or_null("NetPickups")
		if net != null and net._dynamic.has(_settling.drop): _settling.registered = true
	# Once registered, normal pickup/claim may proceed during the lid animation.
	if not _settling.registered or not _progress_ready() or _settling.cohort != _progress_cohort(): return
	if not _settling.ready:
		_settling.ready = true
		if multiplayer.is_server(): _host_ready(1, _epoch, _active)
		else: _session.host_rpc(self, "_ready_ack", [_epoch, _active])
	# Pausing/reading can suspend the author's tween for any length of time.
	# Confirm the actual final lid angle, never a wall-clock one-second delay.
	if _settling.open and rotate_target.rotation_degrees.distance_to(_lid_target) > 0.00001: return
	_settling.acked = true
	if multiplayer.is_server(): _host_ack(1, _epoch, _active)
	else: _session.host_rpc(self, "_ack", [_epoch, _active])

@rpc("any_peer", "call_remote", "reliable")
func _ready_ack(epoch: String, token: String) -> void:
	if multiplayer.is_server(): _host_ready(multiplayer.get_remote_sender_id(), epoch, token)

func _host_ready(peer: int, epoch: String, token: String) -> void:
	if epoch == _epoch and token == _active and not _failed: _network_waiting.erase(peer)

@rpc("any_peer", "call_remote", "reliable")
func _ack(epoch: String, token: String) -> void:
	if multiplayer.is_server(): _host_ack(multiplayer.get_remote_sender_id(), epoch, token)

func _host_ack(peer: int, epoch: String, token: String) -> void:
	if epoch != _epoch or token != _active or peer not in _waiting or _failed: return
	_waiting.erase(peer)
	if _waiting.is_empty():
		print("COOP_ANTIQUE_CHEST settled ", token, " locked=", locked, " opened=", opened, " keys=", _keys())
		_publish("_release", [_epoch, _active])

@rpc("authority", "call_remote", "reliable")
func _release(epoch: String, token: String) -> void:
	if epoch != _epoch or token != _active or _failed: return
	_active = ""
	_settling.clear()

@rpc("authority", "call_remote", "reliable")
func _result(ticket: String, message: String) -> void:
	if ticket != _pending: return
	_pending = ""
	if message != "": Util.simple_message(L10n.tr_prop(message))

@rpc("authority", "call_remote", "reliable")
func _locked_sound() -> void: Util.play_sound(sound_locked, global_position)

func _network_tick(_delta: float) -> void:
	if not _online() or _failed: return
	if multiplayer.is_server() and _epoch == "" and _world_ready(): _rebind()
	_poll_settle()
	var awaiting_network: bool = not _network_waiting.is_empty() if multiplayer.is_server() else (_settling.is_empty() or not _settling.ready)
	if is_busy() and awaiting_network and Time.get_ticks_msec() > _deadline:
		if multiplayer.is_server(): _fail_party()
		else:
			_failed = true
			_session.host_rpc(self, "_client_failed", [_epoch])
	if not multiplayer.is_server() and _epoch == "" and _world_ready() and Time.get_ticks_msec() >= _next_hello:
		_next_hello = Time.get_ticks_msec() + 500
		_session.host_rpc(self, "_hello", [_nonce, _progress_cohort()])

@rpc("any_peer", "call_remote", "reliable")
func _hello(nonce: String, cohort: String) -> void:
	if not multiplayer.is_server() or not _world_ready() or _active != "" or _failed: return
	var peer = multiplayer.get_remote_sender_id()
	if peer not in _session.peers_in_scene() or nonce.length() > 100 or cohort != _progress_cohort(): return
	_ready_peers[peer] = cohort
	_session.scene_rpc_to(peer, self, "_welcome", [nonce, _epoch, _revision, _state(), cohort])

@rpc("authority", "call_remote", "reliable")
func _welcome(nonce: String, epoch: String, revision: int, state: Dictionary, cohort: String) -> void:
	if nonce != _nonce or _active != "" or _failed or not _world_ready() or cohort != _progress_cohort(): return
	_epoch = epoch
	_revision = revision
	# Restore/late join is state only: no unlock text, sound, tween or new item.
	super.load_vars(state)

func _send(peer: int, method: StringName, args: Array) -> void:
	if peer == multiplayer.get_unique_id(): callv(method, args)
	else: _session.scene_rpc_to(peer, self, method, args)

func _publish(method: StringName, args: Array) -> void:
	# Local delivery may clear _active; never rebuild the outgoing token from it.
	var packet: Array = args.duplicate(true)
	callv(method, args)
	_session.scene_rpc(self, method, packet)

func _fail_party() -> void:
	_publish("_recover", [_epoch])

@rpc("authority", "call_remote", "reliable")
func _recover(epoch: String) -> void:
	if epoch == _epoch: _failed = true

@rpc("any_peer", "call_remote", "reliable")
func _client_failed(epoch: String) -> void:
	if multiplayer.is_server() and epoch == _epoch and multiplayer.get_remote_sender_id() in _session.peers_in_scene(): _fail_party()

func _on_host_lost() -> void:
	_lost_host = true
	if is_busy(): _failed = true

func _on_peer_left(peer: int) -> void:
	_ready_peers.erase(peer)
	if _online() and multiplayer.is_server() and peer in _waiting: _fail_party()
