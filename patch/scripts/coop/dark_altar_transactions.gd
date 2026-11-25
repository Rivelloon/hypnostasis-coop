extends Node
## Only the authored dark-room altar. Inventory outcome is never guessed.
const MAP := "res://scenes/abyss/dark_room.scn"
const PATH := "ViewportContainer/Viewport/dark_room_base/Altar"
const ITEMS := {1: "effigy_limbs", 2: "effigy_toy", 3: "effigy_embryo"}
const TIMEOUT := 10000
var _source: WeakRef
var _world_ref: WeakRef
var _session_ref: WeakRef
var _epoch := ""
var _nonce := ""
var _ready_peers: Dictionary = {}
var _next_hello := 0
var _serial := 0
var _tx: Dictionary = {}
var _requests: Dictionary = {}
var _local_pending := ""
var _pending_at := 0
var _active := ""
var _active_at := 0
var _outcomes: Dictionary = {}
var _committed: Dictionary = {}
var _held: Dictionary = {}
var _recovery := false

static func install(session: Node) -> Node:
	var root := session.get_tree().root
	var service: Node = root.get_node_or_null("CoopDarkAltar")
	if service == null:
		service = load("res://scripts/coop/dark_altar_transactions.gd").new()
		service.name = "CoopDarkAltar"
		root.add_child(service)
	service._session_ref = weakref(session)
	return service

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("CoopInventoryTransactions")
	multiplayer.server_disconnected.connect(_host_lost)
	multiplayer.peer_disconnected.connect(_peer_left)

func _session() -> Node: return _session_ref.get_ref() if _session_ref != null else null
func source() -> Node: return _source.get_ref() if _source != null else null
func _world() -> Node: return _world_ref.get_ref() if _world_ref != null else null
func _online() -> bool: return _session() != null and _session().is_online()
func _nonce_value() -> String: return "%d-%08x" % [Time.get_ticks_usec(), randi()]

func bind_source(node: Node) -> void:
	var world = Util.World()
	if world == null or world.scene_file_path != MAP or str(world.get_path_to(node)) != PATH: return
	if source() == node and _world() == world: return
	if has_active_transactions() or not _held.is_empty(): _recover()
	_source = weakref(node)
	_world_ref = weakref(world)
	_rebind()

func _rebind() -> void:
	_ready_peers.clear()
	_nonce = _nonce_value()
	_next_hello = 0
	_epoch = _nonce_value() if _online() and multiplayer.is_server() else ""
	if _online() and multiplayer.is_server(): _ready_peers[1] = true

func is_busy() -> bool: return _recovery or has_active_transactions()
func has_active_transactions() -> bool: return not _tx.is_empty() or _local_pending != "" or _active != ""
func requires_checkpoint() -> bool: return _recovery
func can_restore_checkpoint() -> bool: return not has_active_transactions()

func on_checkpoint_restored() -> void:
	# The restored player inventory replaces both successful deliveries and escrow.
	# Never give an old held item back during a checkpoint/fresh-timeline reset.
	_tx.clear()
	_requests.clear()
	_local_pending = ""
	_active = ""
	_outcomes.clear()
	_committed.clear()
	_held.clear()
	_recovery = false
	_rebind()

func reset_campaign() -> void:
	on_checkpoint_restored()
	_source = null
	_world_ref = null
	_epoch = ""

func _ready_world() -> bool:
	if not _online() or source() == null or _world() == null or _world() != Util.World() or not source().is_node_ready(): return false
	var saves = _session().get_node("MPSaves")
	var barrier = _session().get_node_or_null("SceneBarrier")
	return not saves.saving() and not saves.loading() and (barrier == null or not barrier.is_waiting())

func _blocked() -> bool:
	if not _ready_world() or _recovery or get_tree().paused: return true
	for name in ["TravelCoordinator", "TransitionGate", "RescueCoordinator"]:
		var service = _session().get_node_or_null(name)
		if service != null and service.has_method("is_busy") and service.is_busy(): return true
	for group in ["CoopInventoryTransactions", "CoopNarrativeSequences"]:
		for service in get_tree().get_nodes_in_group(group):
			if service == self: continue
			# A method is exposed as Callable by Object.get, not as a bool.
			# Select the protocol once so a false method result cannot fall
			# through to a Callable/bool comparison in the native release VM.
			if service.has_method("requires_checkpoint"):
				if bool(service.call("requires_checkpoint")): return true
			elif service.get("requires_checkpoint") is bool and service.get("requires_checkpoint"):
				return true
			if service.has_method("is_busy") and service.is_busy(): return true
	return false

func _peers() -> Array:
	var peers: Array = _session().peers_in_scene().duplicate()
	peers.append(multiplayer.get_unique_id())
	peers.sort()
	return peers

func _near(peer: int) -> bool:
	var actor: Node = Util.Player() if peer == multiplayer.get_unique_id() else _session().get_remote_players().get(peer)
	if actor == null or source() == null: return false
	if actor == Util.Player() and actor._dead: return false
	if actor != Util.Player() and actor.is_dead(): return false
	return actor.global_position.distance_to(source().global_position) < 5.0

func request(kind: int, removing: bool) -> void:
	if not ITEMS.has(kind) or is_busy() or _blocked() or _epoch.is_empty(): notice("busy"); return
	_local_pending = _nonce_value()
	_pending_at = Time.get_ticks_msec()
	# Finish the authored confirmation callback before local dispatch, so
	# host inventory/world mutation cannot re-enter that UI callback.
	_dispatch_request.call_deferred(_local_pending, _epoch, kind, removing)

func _dispatch_request(ticket: String, epoch: String, kind: int, removing: bool) -> void:
	if ticket != _local_pending or epoch != _epoch or not _online(): return
	if multiplayer.is_server():
		_host_request(1, ticket, epoch, kind, removing)
	else:
		_request.rpc_id(1, ticket, epoch, kind, removing)

@rpc("any_peer", "call_remote", "reliable")
func _request(ticket: String, epoch: String, kind: int, removing: bool) -> void:
	if multiplayer.is_server(): _host_request(multiplayer.get_remote_sender_id(), ticket, epoch, kind, removing)

func _host_request(peer: int, ticket: String, epoch: String, kind: int, removing: bool) -> void:
	if ticket.length() > 100 or _requests.has(ticket): return
	if not ITEMS.has(kind) or epoch != _epoch or peer not in _peers() or not _near(peer) or _blocked() or not _tx.is_empty():
		_send(peer, "_result", [ticket, "busy"]); return
	for member in _peers():
		if not _ready_peers.has(member): _send(peer, "_result", [ticket, "busy"]); return
	var expected: int = source().coop_kind()
	if expected != (kind if removing else 0) or source().coop_defeated(kind):
		_send(peer, "_result", [ticket, "changed"]); return
	_requests[ticket] = true
	_serial += 1
	var token := _epoch + "/" + str(_serial)
	_tx = {"token": token, "ticket": ticket, "peer": peer, "kind": kind, "removing": removing,
		"expected": expected, "phase": "inventory", "deadline": Time.get_ticks_msec() + TIMEOUT,
		"members": _peers(), "waiting": _peers()}
	_publish("_begin", [token, _epoch])
	_send(peer, "_inventory", [token, _epoch, kind, removing])

@rpc("authority", "call_remote", "reliable")
func _begin(token: String, epoch: String) -> void:
	if epoch == _epoch and token.begins_with(_epoch + "/") and not _recovery and not _committed.has(token):
		if _active == token: return
		_active = token
		_active_at = Time.get_ticks_msec()

@rpc("authority", "call_remote", "reliable")
func _inventory(token: String, epoch: String, kind: int, removing: bool) -> void:
	if epoch != _epoch or not ITEMS.has(kind) or _active != token or _recovery: return
	if _outcomes.has(token): _inventory_reply(token, bool(_outcomes[token])); return
	var player = Util.Player()
	var success := false
	if _ready_world() and player != null and _near(multiplayer.get_unique_id()) and not player.is_frozen() and player.inventory_control.grabbed_item_data == null:
		if removing:
			# Original non-stackable item, original inventory fit/give operation.
			success = player.give_item(str(ITEMS[kind]))
		else:
			for uuid in player.inventory_data.item_datas.keys():
				var item: Resource = player.inventory_data.item_datas[uuid]
				if item.unique_name != ITEMS[kind]: continue
				_held[token] = {"item": item, "player": weakref(player)}
				player.inventory_data.clear_item_data(item, uuid)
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
	if _tx.get("token", "") != token or _tx.phase != "inventory" or peer != int(_tx.peer): return
	if not success:
		# Explicit negative outcome means inventory was not changed.
		_tx.phase = "abort"
		_tx.deadline = Time.get_ticks_msec() + TIMEOUT
		_publish("_terminal", [token, _epoch, int(_tx.expected), false])
		return
	if _blocked() or source().coop_kind() != int(_tx.expected) or not _near(peer): _recover_party(); return
	_tx.phase = "commit"
	_tx.deadline = Time.get_ticks_msec() + TIMEOUT
	_publish("_terminal", [token, _epoch, 0 if bool(_tx.removing) else int(_tx.kind), true])

@rpc("authority", "call_remote", "reliable")
func _terminal(token: String, epoch: String, kind: int, commit: bool) -> void:
	if epoch != _epoch or _active != token or source() == null or _world() != Util.World() or _recovery: return
	if not _committed.has(token):
		if commit: source().coop_apply(kind)
		if commit and kind != 0 and bool(_outcomes.get(token, false)): source().coop_insert_feedback(kind)
		_committed[token] = commit
		_held.erase(token)
	if multiplayer.is_server(): _host_ack(1, token)
	else: _terminal_ack.rpc_id(1, token)

@rpc("any_peer", "call_remote", "reliable")
func _terminal_ack(token: String) -> void:
	if multiplayer.is_server(): _host_ack(multiplayer.get_remote_sender_id(), token)

func _host_ack(peer: int, token: String) -> void:
	if _tx.get("token", "") != token or _tx.phase not in ["commit", "abort"] or peer not in _tx.waiting: return
	_tx.waiting.erase(peer)
	if not _tx.waiting.is_empty(): return
	var finished: Dictionary = _tx.duplicate(true)
	_tx.clear()
	_publish("_released", [token, _epoch])
	_send(int(finished.peer), "_result", [str(finished.ticket), "ok" if finished.phase == "commit" else "missing"])
	print("COOP_ALTAR_COMMIT ", token, " actor=", finished.peer, " kind=", finished.kind, " remove=", finished.removing, " outcome=", finished.phase)

@rpc("authority", "call_remote", "reliable")
func _released(token: String, epoch: String) -> void:
	if epoch == _epoch and _active == token: _active = ""

@rpc("authority", "call_remote", "reliable")
func _result(ticket: String, result: String) -> void:
	if ticket != _local_pending: return
	_local_pending = ""
	if result != "ok": notice(result)

@rpc("any_peer", "call_remote", "reliable")
func _hello(nonce: String) -> void:
	if not multiplayer.is_server() or not _ready_world() or not _tx.is_empty() or _recovery: return
	var peer := multiplayer.get_remote_sender_id()
	if peer not in _peers() or nonce.length() > 100: return
	_sync.rpc_id(peer, nonce, _epoch, source().coop_kind())

@rpc("authority", "call_remote", "reliable")
func _sync(nonce: String, epoch: String, kind: int) -> void:
	if nonce != _nonce or not _ready_world() or _recovery or not _held.is_empty() or _active != "" or epoch.is_empty(): return
	if kind not in [0, 1, 2, 3]: return
	_epoch = epoch
	source().coop_apply(kind)
	_ready_ack.rpc_id(1, epoch, nonce)

@rpc("any_peer", "call_remote", "reliable")
func _ready_ack(epoch: String, _client_nonce: String) -> void:
	if multiplayer.is_server() and epoch == _epoch and multiplayer.get_remote_sender_id() in _peers(): _ready_peers[multiplayer.get_remote_sender_id()] = true

func _recover_party() -> void:
	if _online() and multiplayer.is_server():
		for peer in multiplayer.get_peers(): _need_checkpoint.rpc_id(peer, _epoch)
	_recover()

@rpc("authority", "call_remote", "reliable")
func _need_checkpoint(epoch: String) -> void:
	if epoch == _epoch: _recover()

func _recover_local() -> void:
	if _online() and not multiplayer.is_server() and not _epoch.is_empty():
		_client_uncertain.rpc_id(1, _epoch)
	_recover()

@rpc("any_peer", "call_remote", "reliable")
func _client_uncertain(epoch: String) -> void:
	if multiplayer.is_server() and epoch == _epoch and multiplayer.get_remote_sender_id() in _peers():
		_recover_party()

func _recover() -> void:
	_recovery = true
	_tx.clear()
	_active = ""
	_local_pending = ""
	# Both delivered items and removed escrow remain as observed. Only a whole
	# checkpoint or explicitly authenticated fresh timeline may replace them.
	notice("checkpoint")

func _host_lost() -> void:
	if has_active_transactions() or not _held.is_empty(): _recover()
	_epoch = ""

func _peer_left(peer: int) -> void:
	_ready_peers.erase(peer)
	if _online() and multiplayer.is_server() and not _tx.is_empty() and peer in _tx.members: _recover_party()

func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if has_active_transactions() and (_world() == null or _world() != Util.World() or not _online()): _recover(); return
	if not _online(): return
	if not _tx.is_empty() and now > int(_tx.deadline): _recover_party(); return
	if _local_pending != "" and now - _pending_at > TIMEOUT + 1000: _recover_local(); return
	if _active != "" and now - _active_at > TIMEOUT + 1000: _recover_local(); return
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
	var zh := TranslationServer.get_locale().begins_with("zh")
	var message := "请稍候，队友正在完成交互。" if zh else "Wait for your teammate to finish the interaction."
	if reason == "changed": message = "祭坛状态已改变，请重新查看。" if zh else "The altar changed. Check it again."
	elif reason == "missing": message = "未能移动物品，请检查物品与背包空间。" if zh else "The item could not be moved. Check your item and inventory space."
	elif reason == "checkpoint": message = "物品结果尚未确认，请让房主共同回读检查点。" if zh else "The item outcome is unconfirmed. Ask the host to restore a group checkpoint."
	if Util.Player() != null: Util.simple_message(message)
