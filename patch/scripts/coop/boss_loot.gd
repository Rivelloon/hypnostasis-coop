extends Node
## One authored unique reward. Uncertain delivery is recovered with the whole
## checkpoint; a missing reply never authorizes another copy.

const SOURCE := "res://scripts/mp/npc/abomination_mp.gd"
const SCENE := "res://scenes/parking_lot/parking_lot3.scn"
const PATH := "abomination"
const TIMEOUT_MS := 10000
const RETRY_MS := 700
var _session_ref: WeakRef
var _source_ref: WeakRef
var _world_id := 0
var _bound_cohort := ""
var _generation := ""
var _hello_nonce := ""
var _hello_done := false
var _next_hello := 0
var _peers: Dictionary = {}
var _serial := 0
var _state_serial := 0
var _ticket := ""
var _ticket_at := 0
var _local_tx := ""
var _receipts: Dictionary = {}
var _resolved: Dictionary = {}
var _tx: Dictionary = {}
var _recovery := false
var _last_retry := 0

static func install(session: Node) -> Node:
	var root: Node = session.get_tree().root
	var node: Node = root.get_node_or_null("CoopBossLoot")
	if node == null:
		node = load("res://scripts/coop/boss_loot.gd").new()
		node.name = "CoopBossLoot"
		node._session_ref = weakref(session)
		root.add_child(node)
	else:
		node._session_ref = weakref(session)
	return node

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("CoopInventoryTransactions")
	multiplayer.peer_disconnected.connect(_disconnected)
	multiplayer.server_disconnected.connect(_host_lost)

func _session() -> Node: return _session_ref.get_ref() if _session_ref != null else null
func _source() -> Node: return _source_ref.get_ref() if _source_ref != null else null
func _online() -> bool: return _session() != null and _session().is_online()
func _nonce() -> String: return "%d-%08x" % [Time.get_ticks_usec(), randi()]
func _pid(peer: int) -> String:
	return str(_session().get_node("MPSaves").player_id_for_peer(peer)) if _session() != null else ""

func _cohort() -> String:
	if not _online(): return ""
	var barrier: Node = _session().get_node_or_null("SceneBarrier")
	if barrier == null or barrier.is_waiting(): return ""
	var serial: int = barrier._epoch if multiplayer.is_server() else barrier._completed_epoch
	return "%s|%s|%d" % [barrier._scene, barrier._context, serial]

func bind_source(source: Node) -> bool:
	if not is_instance_valid(source): return false
	# Children become ready before Scene refreshes Util's cached world.
	var world: Node = source.get_parent()
	while is_instance_valid(world) and world.scene_file_path != SCENE: world = world.get_parent()
	if not is_instance_valid(world) or world.scene_file_path != SCENE or not preload("res://scripts/coop/source_identity.gd").has(source, SOURCE) or str(world.get_path_to(source)) != PATH:
		print("COOP_SOURCE_REJECT boss_loot expected=", SOURCE, " actual=", preload("res://scripts/coop/source_identity.gd").chain(source), " node=", source.get_path())
		return false
	if _world_id != 0 and _world_id != world.get_instance_id() and has_active_transactions(): _mark_recovery("world")
	_source_ref = weakref(source)
	_world_id = world.get_instance_id()
	_bound_cohort = ""
	_generation = _nonce() if multiplayer.is_server() else ""
	_hello_nonce = _nonce()
	_hello_done = multiplayer.is_server()
	_peers.clear()
	_peers[1] = _hello_nonce if multiplayer.is_server() else ""
	_next_hello = 0
	_state_serial = 0
	if not _recovery:
		_ticket = ""
		_local_tx = ""
		_tx.clear()
		_receipts.clear()
		_resolved.clear()
	var identity: int = source.get_instance_id()
	var exiting: Callable = _source_exiting.bind(identity)
	if not source.tree_exiting.is_connected(exiting): source.tree_exiting.connect(exiting, CONNECT_ONE_SHOT)
	return true

func is_busy() -> bool: return _recovery or has_active_transactions()
func requires_checkpoint() -> bool: return _recovery
func has_active_transactions() -> bool:
	return not _recovery and (not _tx.is_empty() or _ticket != "" or _local_tx != "")
func can_restore_checkpoint() -> bool: return not has_active_transactions()

func on_checkpoint_restored() -> void:
	_recovery = false
	_ticket = ""
	_local_tx = ""
	_tx.clear()
	_receipts.clear()
	_resolved.clear()
	var source: Node = _source()
	if is_instance_valid(source) and source.is_inside_tree(): bind_source(source)

func reset_campaign() -> void:
	_recovery = false
	_ticket = ""
	_local_tx = ""
	_tx.clear()
	_receipts.clear()
	_resolved.clear()
	_source_ref = null
	_world_id = 0
	_generation = ""
	_hello_done = false
	_peers.clear()

func _valid_world() -> bool:
	var source: Node = _source()
	var world: Node = Util.World()
	return _online() and is_instance_valid(source) and source.is_inside_tree() and source.is_node_ready() and is_instance_valid(world) and world.get_instance_id() == _world_id and world.scene_file_path == SCENE

func _network_ready() -> bool:
	if not _valid_world(): return false
	var saves: Node = _session().get_node("MPSaves")
	return not saves.loading() and _cohort() != ""

func _block_reason() -> String:
	if not _valid_world(): return "source"
	var saves: Node = _session().get_node("MPSaves")
	if saves.saving() or saves.loading(): return "save"
	if not _network_ready() or not _hello_done: return "ready"
	if _recovery: return "recovery"
	if get_tree().paused: return "paused"
	for name in ["TravelCoordinator", "TransitionGate", "RescueCoordinator"]:
		var other: Node = _session().get_node_or_null(name)
		if other != null and other.has_method("is_busy") and other.is_busy(): return "wait:" + name
	for group in ["CoopInventoryTransactions", "CoopNarrativeSequences"]:
		for other in get_tree().get_nodes_in_group(group):
			if other != self and other.has_method("is_busy") and other.is_busy(): return "wait:" + str(other.name)
	return ""

func _blocked() -> bool: return _block_reason() != ""

func _actor(peer: int) -> Node:
	if peer == multiplayer.get_unique_id(): return Util.Player()
	if peer not in _session().peers_in_scene(): return null
	return _session().get_remote_players().get(peer)

func _near_alive(peer: int) -> bool:
	var actor: Node = _actor(peer)
	if not is_instance_valid(actor): return false
	var dead: bool = bool(actor.get("_dead")) if "_dead" in actor else actor.is_dead()
	return not dead and actor.global_position.distance_to(_source().get_node("BossBattleLoot").global_position) <= 6.0

func _process(_delta: float) -> void:
	if not _valid_world():
		if has_active_transactions(): _mark_recovery("world")
		return
	if not _network_ready(): return
	var cohort: String = _cohort()
	if _bound_cohort == "": _bound_cohort = cohort
	elif _bound_cohort != cohort:
		if has_active_transactions(): _mark_recovery("cohort")
		else: bind_source(_source())
		return
	var now: int = Time.get_ticks_msec()
	if not multiplayer.is_server() and not _hello_done and now >= _next_hello:
		_next_hello = now + RETRY_MS
		_hello.rpc_id(1, _hello_nonce, cohort)
	if _recovery: return
	if multiplayer.is_server() and not _tx.is_empty():
		if now - int(_tx.started) > TIMEOUT_MS:
			_mark_recovery("timeout")
		elif now - _last_retry >= RETRY_MS:
			_last_retry = now
			_resend_transaction()
	if _ticket != "" and now - _ticket_at > TIMEOUT_MS:
		if multiplayer.is_server(): _mark_recovery("timeout")
		else:
			_client_uncertain.rpc_id(1, _generation, _hello_nonce, _bound_cohort)
			_mark_recovery("timeout")

@rpc("any_peer", "call_remote", "reliable")
func _hello(nonce: String, cohort: String) -> void:
	if not multiplayer.is_server() or not _network_ready() or cohort != _cohort() or nonce.is_empty() or nonce.length() > 128: return
	var peer: int = multiplayer.get_remote_sender_id()
	if peer not in _session().peers_in_scene() or _pid(peer).is_empty(): return
	if _peers.has(peer) and str(_peers[peer]) != nonce: return
	_peers[peer] = nonce
	_welcome.rpc_id(peer, nonce, _generation, cohort, _state_serial, bool(_source()._has_looted), _recovery)

@rpc("authority", "call_remote", "reliable")
func _welcome(nonce: String, generation: String, cohort: String, serial: int, claimed: bool, recovery: bool) -> void:
	if not _network_ready() or nonce != _hello_nonce or cohort != _cohort() or generation.is_empty(): return
	if _generation != "" and _generation != generation: return
	_generation = generation
	_bound_cohort = cohort
	_hello_done = true
	_apply_state(serial, claimed)
	if recovery: _mark_recovery("host")

func refresh_peer(peer: int) -> void:
	if multiplayer.is_server() and _network_ready() and _peers.has(peer):
		_welcome.rpc_id(peer, str(_peers[peer]), _generation, _cohort(), _state_serial, bool(_source()._has_looted), _recovery)

func request(source: Node) -> void:
	var reason := "source" if source != _source() else _block_reason()
	if reason == "" and (_ticket != "" or _local_tx != ""): reason = "busy"
	if reason != "":
		print("COOP_BOSS_LOOT_BLOCK ", reason)
		_notice(reason)
		return
	if not source.dead() or not _near_alive(multiplayer.get_unique_id()):
		_notice("near")
		return
	_ticket = _nonce()
	_ticket_at = Time.get_ticks_msec()
	if multiplayer.is_server(): _host_request(1, _ticket, _generation, _hello_nonce, _cohort())
	else: _request.rpc_id(1, _ticket, _generation, _hello_nonce, _cohort())

@rpc("any_peer", "call_remote", "reliable")
func _request(ticket: String, generation: String, nonce: String, cohort: String) -> void:
	if multiplayer.is_server(): _host_request(multiplayer.get_remote_sender_id(), ticket, generation, nonce, cohort)

func _host_request(peer: int, ticket: String, generation: String, nonce: String, cohort: String) -> void:
	if not _network_ready() or generation != _generation or cohort != _cohort() or str(_peers.get(peer, "")) != nonce or ticket.is_empty() or ticket.length() > 128: return
	if not _tx.is_empty() and int(_tx.actor) == peer and str(_tx.packet.request) == ticket:
		_resend_transaction()
		return
	if _blocked() or not _tx.is_empty() or not _source().dead() or not _near_alive(peer) or _pid(peer).is_empty():
		_send(peer, "_denied", [ticket, generation, nonce, cohort, "busy"])
		return
	if _source()._has_looted:
		_send(peer, "_denied", [ticket, generation, nonce, cohort, "claimed"])
		return
	_serial += 1
	var packet: Dictionary = {"tx": _generation + ":" + str(_serial), "request": ticket, "generation": _generation, "receiver": nonce, "cohort": cohort, "source": PATH}
	_tx = {"actor": peer, "pid": _pid(peer), "packet": packet, "phase": "grant", "started": Time.get_ticks_msec()}
	_last_retry = Time.get_ticks_msec()
	_resend_transaction()

func _send(peer: int, method: String, args: Array) -> void:
	if peer == multiplayer.get_unique_id(): callv(method, args)
	elif peer in multiplayer.get_peers(): callv("rpc_id", [peer, method] + args)

func _resend_transaction() -> void:
	if _tx.is_empty() or _recovery: return
	var tx: Dictionary = _tx.duplicate(true)
	_send(int(tx.actor), "_grant" if tx.phase == "grant" else "_commit", [tx.packet])

func _valid_packet(packet: Dictionary) -> bool:
	return _network_ready() and _hello_done and not _recovery and str(packet.get("source", "")) == PATH and str(packet.get("generation", "")) == _generation and str(packet.get("cohort", "")) == _cohort() and str(packet.get("receiver", "")) == _hello_nonce and not str(packet.get("tx", "")).is_empty()

@rpc("authority", "call_remote", "reliable")
func _grant(packet: Dictionary) -> void:
	if not _valid_packet(packet): return
	var id: String = str(packet.tx)
	if _receipts.has(id):
		_send_delivery_result(packet, bool(_receipts[id]))
		return
	if _ticket == "" or _ticket != str(packet.get("request", "")) or not _source().dead(): return
	_local_tx = id
	var result: String = _source().coop_award_original()
	if result == "inconsistent":
		if multiplayer.is_server(): _mark_recovery("state")
		else:
			_client_uncertain.rpc_id(1, _generation, _hello_nonce, _bound_cohort)
			_mark_recovery("state")
		return
	var delivered: bool = result == "delivered"
	_receipts[id] = delivered
	if not delivered:
		_local_tx = ""
		_ticket = ""
	_send_delivery_result(packet, delivered)

func _send_delivery_result(packet: Dictionary, delivered: bool) -> void:
	if multiplayer.is_server(): _host_delivered(1, packet, delivered)
	else: _delivered.rpc_id(1, packet, delivered)

@rpc("any_peer", "call_remote", "reliable")
func _delivered(packet: Dictionary, delivered: bool) -> void:
	if multiplayer.is_server(): _host_delivered(multiplayer.get_remote_sender_id(), packet, delivered)

func _matches_actor(peer: int, packet: Dictionary) -> bool:
	return _network_ready() and not _recovery and not _tx.is_empty() and int(_tx.actor) == peer and str(_tx.pid) == _pid(peer) and _tx.packet == packet and str(packet.get("generation", "")) == _generation and str(packet.get("cohort", "")) == _cohort() and str(_peers.get(peer, "")) == str(packet.get("receiver", ""))

func _host_delivered(peer: int, packet: Dictionary, delivered: bool) -> void:
	if not _matches_actor(peer, packet):
		var old: Dictionary = _resolved.get(str(packet.get("tx", "")), {})
		if not old.is_empty() and int(old.actor) == peer and old.packet == packet and str(packet.get("generation", "")) == _generation and str(packet.get("cohort", "")) == _cohort() and bool(old.delivered): _send(peer, "_commit", [packet])
		return
	if _tx.phase == "commit":
		_resend_transaction()
		return
	if not delivered:
		_resolved[str(packet.tx)] = {"actor": peer, "packet": packet.duplicate(true), "delivered": false}
		_tx.clear()
		return
	_source()._has_looted = true
	_state_serial += 1
	_broadcast_state()
	_tx.phase = "commit"
	_tx.started = Time.get_ticks_msec()
	_resend_transaction()

@rpc("authority", "call_remote", "reliable")
func _commit(packet: Dictionary) -> void:
	if not _valid_packet(packet): return
	var id: String = str(packet.tx)
	if not bool(_receipts.get(id, false)):
		if multiplayer.is_server(): _mark_recovery("state")
		else:
			_client_uncertain.rpc_id(1, _generation, _hello_nonce, _bound_cohort)
			_mark_recovery("state")
		return
	_source()._has_looted = true
	if _local_tx == id:
		_local_tx = ""
		_ticket = ""
	if multiplayer.is_server(): _host_commit_ack(1, packet)
	else: _commit_ack.rpc_id(1, packet)

@rpc("any_peer", "call_remote", "reliable")
func _commit_ack(packet: Dictionary) -> void:
	if multiplayer.is_server(): _host_commit_ack(multiplayer.get_remote_sender_id(), packet)

func _host_commit_ack(peer: int, packet: Dictionary) -> void:
	if not _matches_actor(peer, packet) or _tx.phase != "commit": return
	_resolved[str(packet.tx)] = {"actor": peer, "packet": packet.duplicate(true), "delivered": true}
	_tx.clear()

@rpc("authority", "call_remote", "reliable")
func _denied(ticket: String, generation: String, nonce: String, cohort: String, reason: String) -> void:
	if not _network_ready() or generation != _generation or nonce != _hello_nonce or cohort != _cohort() or ticket != _ticket or _local_tx != "": return
	_ticket = ""
	_notice(reason)

func _broadcast_state() -> void:
	for peer in _session().peers_in_scene():
		if _peers.has(peer): _state.rpc_id(peer, _generation, str(_peers[peer]), _cohort(), _state_serial, bool(_source()._has_looted))

@rpc("authority", "call_remote", "reliable")
func _state(generation: String, nonce: String, cohort: String, serial: int, claimed: bool) -> void:
	if not _network_ready() or not _hello_done or generation != _generation or nonce != _hello_nonce or cohort != _cohort(): return
	_apply_state(serial, claimed)

func _apply_state(serial: int, claimed: bool) -> void:
	if serial < _state_serial: return
	_state_serial = serial
	_source()._has_looted = claimed

func _mark_recovery(reason: String) -> void:
	if _recovery: return
	_recovery = true
	print("COOP_BOSS_LOOT_RECOVERY: ", reason)
	if _online() and multiplayer.is_server():
		for peer in _session().peers_in_scene():
			if _peers.has(peer): _recover.rpc_id(peer, _generation, str(_peers[peer]), _bound_cohort)
	_notice("recovery")

@rpc("authority", "call_remote", "reliable")
func _recover(generation: String, nonce: String, cohort: String) -> void:
	if not _network_ready() or generation != _generation or nonce != _hello_nonce or cohort != _cohort(): return
	_mark_recovery("host")

@rpc("any_peer", "call_remote", "reliable")
func _client_uncertain(generation: String, nonce: String, cohort: String) -> void:
	var peer: int = multiplayer.get_remote_sender_id()
	if multiplayer.is_server() and _network_ready() and generation == _generation and cohort == _cohort() and _peers.has(peer) and not nonce.is_empty() and str(_peers[peer]) == nonce and peer in _session().peers_in_scene(): _mark_recovery("client")

func _disconnected(peer: int) -> void:
	if _online() and multiplayer.is_server() and not _tx.is_empty() and int(_tx.actor) == peer: _mark_recovery("disconnect")
	_peers.erase(peer)

func _host_lost() -> void:
	if has_active_transactions(): _mark_recovery("host_lost")

func _source_exiting(identity: int) -> void:
	if is_instance_valid(_source()) and _source().get_instance_id() == identity and has_active_transactions(): _mark_recovery("world")

func _notice(reason: String) -> void:
	if Util.Player() == null: return
	var hints := {
		"source": ["奖励来源未正确初始化，请保留日志并更新模组；等待不会解决。", "Reward source unavailable. Keep the log and update the mod."],
		"save": ["队伍正在存档或读档，请完成后重试。", "Party save/load is in progress."],
		"ready": ["正在等待队员完成当前场景同步，请稍后重试。", "Waiting for party scene synchronization."],
		"paused": ["请先关闭暂停菜单，再领取奖励。", "Resume the game before collecting the reward."],
		"wait": ["请先完成队伍正在进行的交互，再领取奖励。", "Complete the party's current interaction before collecting the reward."]
	}
	var key := "wait" if reason.begins_with("wait:") else reason
	if hints.has(key):
		Util.simple_message(str(hints[key][0 if TranslationServer.get_locale().begins_with("zh") else 1]))
		return
	if reason == "claimed": Util.simple_message("NPC_NOTHING_ON_CORPSE"); return
	var chinese: bool = TranslationServer.get_locale().begins_with("zh")
	var messages: Dictionary = {
		"busy": "奖励正在确认，或队伍正在存档/换场，请稍候。" if chinese else "Reward confirmation or a group transition is in progress. Please wait.",
		"near": "请靠近已经击败的目标再领取。" if chinese else "Move close to the defeated enemy to collect its reward.",
		"recovery": "关键奖励结果尚未确认。请由房主让全队回到同一合作检查点。" if chinese else "Unique reward outcome is uncertain. The host must restore a shared checkpoint for the whole party."
	}
	Util.simple_message(str(messages.get(reason, messages.busy)))
