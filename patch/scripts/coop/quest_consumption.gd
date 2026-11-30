extends Node
## Shared escrow protocol. Defaults retain the authored parking generator.
## A battery stays in escrow until a host commit or an explicit host abort.
## Unknown host outcome requires a complete group checkpoint, never a guess.

const ITEM := "generator_battery"
const SOURCE := "res://scripts/mp/world/prop_parking_generator_mp.gd"
const TIMEOUT_MS := 10000
const CAPACITY := 3
var _source: WeakRef
var _world_ref: WeakRef
var _session_ref: WeakRef
var _generation := ""
var _scene := ""
var _path := ""
var _ready_peers: Dictionary = {}
var _hello_offers: Dictionary = {}
var _queue: Array = []
var _tx: Dictionary = {}
var _decisions: Dictionary = {}
var _requests: Dictionary = {}
var _serial := 0
var _ticket := ""
var _ticket_at := 0
var _active_token := ""
var _held: Dictionary = {}
var _refunding: Dictionary = {}
var _local_decisions: Dictionary = {}
var _recovery := false
var _next_hello := 0
var _last_poll := 0
var _last_retry := 0
var _hello_nonce := ""
var _presentation_until := 0

static func install(session: Node) -> Node:
	# MPSession is intentionally destroyed when returning to the main menu.
	# Keep unresolved escrow alive until a validated checkpoint or a new campaign.
	var root: Node = session.get_tree().root
	var existing := root.get_node_or_null("CoopQuestConsumption")
	if existing != null:
		existing._session_ref = weakref(session)
		return existing
	var node: Node = load("res://scripts/coop/quest_consumption.gd").new()
	node.name = "CoopQuestConsumption"
	node._session_ref = weakref(session)
	root.add_child(node)
	return node

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("CoopInventoryTransactions")
	multiplayer.peer_disconnected.connect(_disconnected)
	multiplayer.server_disconnected.connect(_host_lost)

func _session() -> Node:
	return _session_ref.get_ref() if _session_ref != null else null

func _generator() -> Node:
	return _source.get_ref() if _source != null else null

# Narrow specialization points; all transaction/recovery machinery is shared.
func _item_names() -> Array: return [ITEM]
func _accepts_source(source: Node) -> bool: return preload("res://scripts/coop/source_identity.gd").has(source, SOURCE)
func _capacity() -> int: return CAPACITY
func _committed_count() -> int: return _generator()._inserted_batteries
func _presentation_ms(count: int) -> int: return 5200 if count in [1, 3] else 0
func _apply_commit(token: String, count: int, donor: String, requester: int, _item_name: String) -> void:
	_generator().coop_apply_commit(token, count, donor, requester)

func bind_generator(source: Node, refresh_handshake: bool = false) -> void:
	if not is_instance_valid(source) or not _accepts_source(source):
		print("COOP_SOURCE_REJECT ", name, " actual=", preload("res://scripts/coop/source_identity.gd").chain(source))
		return
	# Child readiness can precede Scene._ready refreshing Util's cached World.
	# Bind the source's real owner, never a previous/preview World instance.
	var world: Node = source.get_parent()
	while world != null and not world is Scene:
		world = world.get_parent()
	if world == null: return
	var previous_world: Node = _world_ref.get_ref() if _world_ref != null else null
	if source == _generator() and world == previous_world and not refresh_handshake:
		return
	# Retire the old owner before replacing references; its later tree_exiting
	# callback must not be able to miss unresolved escrow by seeing the new one.
	if has_active_transactions() or not _held.is_empty():
		_retire_context()
	_source = weakref(source)
	_world_ref = weakref(world)
	var exiting := _source_exiting.bind(source.get_instance_id())
	if not source.tree_exiting.is_connected(exiting):
		source.tree_exiting.connect(exiting, CONNECT_ONE_SHOT)
	_scene = world.scene_file_path
	_path = str(world.get_path_to(source))
	_ready_peers.clear()
	_hello_offers.clear()
	_hello_nonce = "%d-%08x" % [Time.get_ticks_usec(), randi()]
	_next_hello = Time.get_ticks_msec() + 1000
	if multiplayer.is_server():
		_generation = "%d-%08x" % [Time.get_ticks_usec(), randi()]
		_ready_peers[1] = true
	else:
		_generation = ""

func is_busy() -> bool:
	return has_active_transactions() or _recovery

func has_active_transactions() -> bool:
	return not _tx.is_empty() or not _queue.is_empty() or _ticket != "" or _active_token != "" or not _refunding.is_empty() or Time.get_ticks_msec() < _presentation_until

func requires_checkpoint() -> bool:
	return _recovery

func can_restore_checkpoint() -> bool:
	return not has_active_transactions()

func on_checkpoint_restored() -> void:
	# Called only after validated FS player+world restore. Reissuing a held item
	# here would duplicate the copy already restored in that player's inventory.
	_tx.clear()
	_queue.clear()
	_held.clear()
	_refunding.clear()
	_decisions.clear()
	_requests.clear()
	_local_decisions.clear()
	_ticket = ""
	_active_token = ""
	_recovery = false
	_presentation_until = 0
	if is_instance_valid(_generator()):
		# Completed whole restore starts a fresh handshake, even for a bound node.
		bind_generator(_generator(), true)

func reset_campaign() -> void:
	# Bootstrap may invoke only after explicitly starting a fresh campaign.
	# Its new player inventory supersedes all receipts/escrow from the old one.
	on_checkpoint_restored()

func _ready_for_network() -> bool:
	if _session() == null or not _session().is_online() or not is_instance_valid(_generator()) or not _generator().is_node_ready():
		return false
	var saves: Node = _session().get_node_or_null("MPSaves")
	if saves != null and (saves.saving() or saves.loading()):
		return false
	var barrier: Node = _session().get_node_or_null("SceneBarrier")
	return barrier == null or not barrier.is_waiting()

func _blocked() -> bool:
	if not _ready_for_network() or _recovery or get_tree().paused:
		return true
	for name in ["TravelCoordinator", "TransitionGate", "RescueCoordinator"]:
		var other: Node = _session().get_node_or_null(name)
		if other != null and other.has_method("is_busy") and other.is_busy():
			return true
	for group in ["CoopNarrativeSequences", "CoopInventoryTransactions"]:
		for other in get_tree().get_nodes_in_group(group):
			if other != self and other.has_method("is_busy") and other.is_busy():
				return true
	return false

func _peers() -> Array:
	var peers: Array = _session().peers_in_scene().duplicate()
	peers.append(multiplayer.get_unique_id())
	peers.sort()
	return peers

func _peer_id(peer: int) -> String:
	var saves: Node = _session().get_node_or_null("MPSaves")
	return str(saves.player_id_for_peer(peer)) if saves != null else str(peer)

func _near(peer: int) -> bool:
	var actor: Node3D = Util.Player() if peer == multiplayer.get_unique_id() else _session().get_remote_players().get(peer)
	return is_instance_valid(actor) and is_instance_valid(_generator()) and actor.global_position.distance_to(_generator().global_position) < 6.0

func request_install(source: Node) -> void:
	if source != _generator() or _generation == "" or _ticket != "" or _blocked():
		_notice("busy")
		return
	_ticket = "%d-%d-%08x" % [multiplayer.get_unique_id(), Time.get_ticks_usec(), randi()]
	_ticket_at = Time.get_ticks_msec()
	if multiplayer.is_server():
		_host_request(1, _ticket, _generation)
	else:
		_request.rpc_id(1, _ticket, _generation)

@rpc("any_peer", "call_remote", "reliable")
func _request(ticket: String, generation: String) -> void:
	if multiplayer.is_server():
		_host_request(multiplayer.get_remote_sender_id(), ticket, generation)

func _host_request(peer: int, ticket: String, generation: String) -> void:
	if ticket.length() > 120 or _requests.has(ticket):
		return
	if generation != _generation or peer not in _peers() or not _near(peer) or _blocked() or _queue.size() >= 4:
		_send(peer, "_result", [ticket, "busy"])
		return
	for id in _peers():
		if not _ready_peers.has(id):
			_send(peer, "_result", [ticket, "busy"])
			return
	_requests[ticket] = peer
	_queue.append({"peer": peer, "ticket": ticket})
	_start_next()

func _start_next() -> void:
	if not multiplayer.is_server() or not _tx.is_empty() or _queue.is_empty() or Time.get_ticks_msec() < _presentation_until:
		return
	var request: Dictionary = _queue.pop_front()
	if _blocked() or request.peer not in _peers() or not _near(request.peer):
		_send(request.peer, "_result", [request.ticket, "busy"])
		_start_next.call_deferred()
		return
	var count: int = _committed_count()
	if count >= _capacity():
		_send(request.peer, "_result", [request.ticket, "full"])
		_start_next.call_deferred()
		return
	_serial += 1
	var token := _generation + "/" + str(_serial)
	_tx = {"token": token, "requester": request.peer, "ticket": request.ticket, "expected": count,
		"phase": "offer", "waiting": _peers(), "offers": {}, "donor": 0, "deadline": Time.get_ticks_msec() + TIMEOUT_MS}
	_publish("_offer", [token, _generation])

@rpc("authority", "call_remote", "reliable")
func _offer(token: String, generation: String) -> void:
	if generation != _generation or _recovery:
		return
	_active_token = token
	var can_supply := _local_can_supply()
	if multiplayer.is_server():
		_offer_reply(1, token, can_supply)
	else:
		_offered.rpc_id(1, token, can_supply)

func _local_can_supply() -> bool:
	var player: Node = Util.Player()
	if player == null or player._dead or player.is_frozen() or player.inventory_control.grabbed_item_data != null:
		return false
	var gifts: Node = _session().get_node_or_null("ItemGifts")
	if gifts != null and (not gifts._pending.is_empty() or not gifts._owed.is_empty()):
		return false
	# The author's HUD count refresh is deferred. Inspect the real inventory so
	# a just-returned resource can be supplied without waiting for that cache.
	for item in player.inventory_data.item_datas.values():
		if item.unique_name in _item_names():
			return true
	return false

@rpc("any_peer", "call_remote", "reliable")
func _offered(token: String, available: bool) -> void:
	if multiplayer.is_server():
		_offer_reply(multiplayer.get_remote_sender_id(), token, available)

func _offer_reply(peer: int, token: String, available: bool) -> void:
	if _tx.get("token", "") != token or _tx.phase != "offer" or peer not in _tx.waiting:
		return
	_tx.waiting.erase(peer)
	_tx.offers[peer] = available
	if not _tx.waiting.is_empty():
		return
	var donors: Array = []
	if _tx.offers.get(_tx.requester, false):
		donors.append(_tx.requester)
	for candidate in _peers():
		if _tx.offers.get(candidate, false) and candidate not in donors:
			donors.append(candidate)
	if donors.is_empty():
		_abort("missing")
		return
	_tx.donor = donors[0]
	_tx.phase = "consume"
	_tx.deadline = Time.get_ticks_msec() + TIMEOUT_MS
	_send(_tx.donor, "_consume", [token, _generation])

@rpc("authority", "call_remote", "reliable")
func _consume(token: String, generation: String) -> void:
	if generation != _generation or _local_decisions.has(token) or _recovery:
		return
	var success := _held.has(token)
	if not success and _active_token == token and _local_can_supply():
		var player: Node = Util.Player()
		# Ordered names preserve original choice priority for multi-item users.
		for allowed_name in _item_names():
			for uuid in player.inventory_data.item_datas.keys():
				var item: Resource = player.inventory_data.item_datas[uuid]
				if item.unique_name != allowed_name: continue
				_held[token] = {"item": item, "player": weakref(player)}
				player.inventory_data.clear_item_data(item, uuid)
				success = true
				break
			if success: break
	var item_name: String = str(_held[token].item.unique_name) if success else ""
	if multiplayer.is_server():
		_consume_reply(1, token, success, item_name)
	else:
		_consumed.rpc_id(1, token, success, item_name)

@rpc("any_peer", "call_remote", "reliable")
func _consumed(token: String, success: bool, item_name: String) -> void:
	if multiplayer.is_server():
		_consume_reply(multiplayer.get_remote_sender_id(), token, success, item_name)

func _consume_reply(peer: int, token: String, success: bool, item_name: String) -> void:
	if _tx.get("token", "") != token or _tx.phase != "consume" or peer != _tx.donor:
		return
	if not success or _blocked() or _committed_count() != _tx.expected or item_name not in _item_names():
		_abort("changed")
		return
	_tx.phase = "commit"
	_tx.waiting = _peers()
	_tx.deadline = Time.get_ticks_msec() + TIMEOUT_MS
	var count: int = _tx.expected + 1
	_decisions[token] = true
	_publish("_committed", [token, count, _peer_id(peer), int(_tx.requester), item_name])

@rpc("authority", "call_remote", "reliable")
func _committed(token: String, count: int, donor: String, requester: int, item_name: String) -> void:
	if not token.begins_with(_generation + "/") or not is_instance_valid(_generator()):
		return
	_apply_commit(token, count, donor, requester, item_name)
	var duration := _presentation_ms(count)
	if duration > 0 and not _local_decisions.has(token):
		_presentation_until = Time.get_ticks_msec() + duration
	_local_decisions[token] = true
	_held.erase(token)
	_refunding.erase(token)
	_ack(token)

func _ack(token: String) -> void:
	if multiplayer.is_server():
		_terminal_reply(1, token)
	else:
		_terminal_ack.rpc_id(1, token)

@rpc("any_peer", "call_remote", "reliable")
func _terminal_ack(token: String) -> void:
	if multiplayer.is_server():
		_terminal_reply(multiplayer.get_remote_sender_id(), token)

func _terminal_reply(peer: int, token: String) -> void:
	if _tx.get("token", "") != token or _tx.phase not in ["commit", "abort"]:
		return
	_tx.waiting.erase(peer)
	if not _tx.waiting.is_empty():
		return
	var request: Dictionary = _tx.duplicate()
	_tx.clear()
	_publish("_released", [token])
	_send(request.requester, "_result", [request.ticket, "ok" if _decisions.get(token, false) else request.get("reason", "changed")])
	_start_next.call_deferred()

func cancel_pending() -> void:
	if _ticket == "":
		return
	if multiplayer.is_server():
		_cancel_requested(1, _ticket)
	else:
		_cancel_request.rpc_id(1, _ticket)

@rpc("any_peer", "call_remote", "reliable")
func _cancel_request(ticket: String) -> void:
	if multiplayer.is_server():
		_cancel_requested(multiplayer.get_remote_sender_id(), ticket)

func _cancel_requested(peer: int, ticket: String) -> void:
	if _tx.get("ticket", "") == ticket and _tx.requester == peer and _tx.phase in ["offer", "consume"]:
		_abort("cancelled")
	for request in _queue.duplicate():
		if request.peer == peer and request.ticket == ticket:
			_queue.erase(request)
			_send(peer, "_result", [ticket, "cancelled"])

func _abort(reason: String) -> void:
	if _tx.is_empty() or _tx.phase in ["commit", "abort"]:
		return
	_tx.phase = "abort"
	_tx.reason = reason
	_tx.waiting = _peers()
	_tx.deadline = Time.get_ticks_msec() + TIMEOUT_MS
	_decisions[_tx.token] = false
	_publish("_aborted", [str(_tx.token)])

@rpc("authority", "call_remote", "reliable")
func _aborted(token: String) -> void:
	if not token.begins_with(_generation + "/") or _local_decisions.get(token, false):
		return
	_local_decisions[token] = false
	if _held.has(token):
		_refunding[token] = true
		_refund(token)
	else:
		_ack(token)

func _refund(token: String) -> void:
	var held: Dictionary = _held.get(token, {})
	if held.is_empty():
		_refunding.erase(token)
		_ack(token)
		return
	var player: Node = held.player.get_ref()
	if player == null or player != Util.Player():
		_need_checkpoint()
		return
	if player.inventory_control.grabbed_item_data != null or not player.inventory_data.can_pick_up_item_data(held.item):
		if not held.get("notified", false):
			held.notified = true
			_notice("refund_full")
		return
	if player.inventory_data.pick_up_item_data(held.item):
		_held.erase(token)
		_refunding.erase(token)
		_notice("refunded")
		_ack(token)

@rpc("authority", "call_remote", "reliable")
func _released(token: String) -> void:
	if _active_token == token:
		_active_token = ""

@rpc("authority", "call_remote", "reliable")
func _result(ticket: String, result: String) -> void:
	if ticket == _ticket:
		_ticket = ""
		if result != "ok":
			_notice(result)

func _need_checkpoint() -> void:
	_recovery = true
	_tx.clear()
	_queue.clear()
	_refunding.clear()
	_ticket = ""
	_active_token = ""
	_presentation_until = 0
	_notice("checkpoint")

func _source_exiting(identity: int) -> void:
	var source := _generator()
	if is_instance_valid(source) and source.get_instance_id() == identity:
		_retire_context()

func _retire_context() -> void:
	# Local host exit does not emit server_disconnected. Preserve unresolved
	# escrow until the complete checkpoint replaces both inventory and world.
	if not _recovery and (has_active_transactions() or not _held.is_empty()):
		_need_checkpoint()
	# Reject any late commit/abort from the discarded source, including a refund.
	_generation = ""

func _host_lost() -> void:
	if not _held.is_empty() or has_active_transactions():
		_need_checkpoint()
	_generation = ""

func _disconnected(peer: int) -> void:
	_ready_peers.erase(peer)
	_hello_offers.erase(peer)
	if not multiplayer.is_server():
		return
	for request in _queue.duplicate():
		if request.peer == peer:
			_queue.erase(request)
	if _tx.is_empty():
		return
	if _tx.phase in ["offer", "consume"]:
		_abort("changed")
	elif _tx.phase in ["commit", "abort"]:
		_terminal_reply(peer, str(_tx.token))

func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if now - _last_poll < 200:
		return
	_last_poll = now
	var session := _session()
	var source := _generator()
	var world: Node = _world_ref.get_ref() if _world_ref != null else null
	if session == null or not session.is_online() or not is_instance_valid(source) or not source.is_inside_tree() or world == null or world != Util.World():
		_retire_context()
		return
	if _ready_for_network() and now >= _next_hello and not multiplayer.is_server() and _generation == "" and not _recovery:
		_hello.rpc_id(1, _scene, _path, _hello_nonce)
		_next_hello = now + 2000
	for token in _refunding.keys():
		_refund(str(token))
	if multiplayer.is_server() and _tx.is_empty() and not _queue.is_empty():
		_start_next()
	if multiplayer.is_server() and not _tx.is_empty() and now >= _tx.deadline:
		if _tx.phase in ["offer", "consume"]:
			_abort("timeout")
		elif _tx.phase == "commit":
			# A committed world cannot be rolled back independently of inventory.
			_publish("_uncertain", [])
		elif _tx.phase == "abort":
			# Keep owed refunds visible and prevent a partial save. Re-send abort;
			# a full bag is not a reason to discard the original resource.
			_tx.deadline = now + TIMEOUT_MS
			_publish("_aborted", [str(_tx.token)])
	if _ticket != "" and now - _ticket_at > TIMEOUT_MS * 3 and _active_token == "":
		_ticket = ""
		_notice("timeout")

@rpc("authority", "call_remote", "reliable")
func _uncertain() -> void:
	_need_checkpoint()

@rpc("any_peer", "call_remote", "reliable")
func _hello(scene: String, path: String, nonce: String) -> void:
	var peer := multiplayer.get_remote_sender_id()
	if not multiplayer.is_server() or not _ready_for_network() or is_busy() or scene != _scene or path != _path or peer not in _peers():
		return
	# An offered snapshot is not proof the receiver accepted this generation.
	# Otherwise a readiness change can drop welcome yet allow a host consume.
	_ready_peers.erase(peer)
	_hello_offers[peer] = nonce
	_welcome.rpc_id(peer, nonce, _generation, _generator().coop_state())

@rpc("authority", "call_remote", "reliable")
func _welcome(nonce: String, generation: String, data: Dictionary) -> void:
	if nonce != _hello_nonce or generation == "" or not _ready_for_network() or is_busy():
		return
	_generation = generation
	_generator().coop_apply_state(data)
	_welcome_ack.rpc_id(1, nonce, generation)

@rpc("any_peer", "call_remote", "reliable")
func _welcome_ack(nonce: String, generation: String) -> void:
	var peer := multiplayer.get_remote_sender_id()
	if not multiplayer.is_server() or generation != _generation or generation == "" or _hello_offers.get(peer, "") != nonce:
		return
	if not is_instance_valid(_generator()) or peer not in _peers(): return
	# This acknowledges the current source generation, not current readiness;
	# _host_request/_blocked separately gate readiness before any transaction.
	_ready_peers[peer] = true
	_hello_offers.erase(peer)

func _send(peer: int, method: String, args: Array) -> void:
	if peer == multiplayer.get_unique_id():
		callv(method, args)
	elif peer in multiplayer.get_peers():
		callv("rpc_id", [peer, method] + args)

func _publish(method: String, args: Array) -> void:
	for peer in _peers():
		if peer != multiplayer.get_unique_id() and _ready_peers.has(peer):
			_send(peer, method, args)
	callv(method, args)

func _input(event: InputEvent) -> void:
	if preload("res://scripts/coop/ui_input_guard.gd").text_entry_active(get_tree()): return
	if _ticket != "" and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F7:
		get_viewport().set_input_as_handled()
		cancel_pending()

func _notice(reason: String) -> void:
	var zh := {"busy": "任务交互暂不可用，请等队友载入或当前操作结束。", "full": "发电机已完全供电。", "missing": "在场队友没有可用电池，或持有人正在整理物品。", "changed": "队伍状态变化，安装已取消。", "cancelled": "已取消安装。", "timeout": "安装请求超时，未提交新的供电进度。", "refund_full": "电池保留待退回：请在背包腾出 2×2 空间。", "refunded": "已退回原电池。", "checkpoint": "电池安装结果尚未确认。请全队读取合作检查点以恢复一致状态。"}
	var en := {"busy": "Wait for the party to load or finish its current operation.", "full": "The generator is fully powered.", "missing": "No available teammate battery; finish moving inventory items first.", "changed": "Party changed. Installation cancelled.", "cancelled": "Installation cancelled.", "timeout": "Installation timed out; no new power stage was committed.", "refund_full": "Battery refund is held safely. Make a 2x2 space in your bag.", "refunded": "Your original battery was returned.", "checkpoint": "Battery installation is unresolved. Reload a group checkpoint to restore a consistent state."}
	if Util.Player() != null:
		if reason == "missing":
			# Preserve the author's first-visit clue directing players to the notes.
			Util.multiple_messages([L10n.tr_prop("prop_generator_needs_power"), L10n.tr_prop("prop_generator_check_notes") % str(G.COLOR_ITEM_KEY_ITEM)])
		elif reason == "full":
			Util.simple_message(L10n.tr_prop("prop_generator_fully_powered"))
		else:
			Util.simple_message(str((zh if TranslationServer.get_locale().begins_with("zh") else en).get(reason, reason)))
	print("COOP_QUEST_NOTICE: ", reason)
