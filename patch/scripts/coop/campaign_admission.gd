extends Node
## Admission runs before a transport becomes a gameplay peer.
const PROTOCOL := 2
const ARRIVAL_TIMEOUT_MS := 180000
var _client_nonce := ""
var _local_ticket: Dictionary = {}
var _local_used := false
var _local_rejoin_wait := false
var _local_arrived := false
var _fresh_prepared := false
var _grants: Dictionary = {}

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("CoopInventoryTransactions")
	multiplayer.peer_disconnected.connect(forget)
	multiplayer.server_disconnected.connect(transport_ended)

func _session() -> Node: return get_parent()
func _saves() -> Node: return _session().get_node("MPSaves")
func _nonce() -> String: return "%d-%08x-%08x" % [Time.get_ticks_usec(), randi(), randi()]

func transport_started() -> void:
	_client_nonce = _nonce()
	_local_ticket.clear()
	_local_used = false
	_local_rejoin_wait = false
	_local_arrived = false
	_fresh_prepared = false
	_grants.clear()

func transport_ended() -> void:
	_grants.clear()
	_local_ticket.clear()
	_local_used = true
	_local_rejoin_wait = false
	_local_arrived = false
	_fresh_prepared = false
	_client_nonce = ""

func hello() -> Dictionary:
	if _client_nonce.is_empty(): _client_nonce = _nonce()
	return {"admission": PROTOCOL, "player_id": _saves().player_id, "join_nonce": _client_nonce}

func bound_identity(peer: int) -> String:
	return str(_grants.get(peer, {}).get("pid", ""))

func connection_pending() -> bool:
	var api := multiplayer as SceneMultiplayer
	if api != null and not api.get_authenticating_peers().is_empty(): return true
	for peer in _grants:
		if peer not in multiplayer.get_peers() or _saves().player_id_for_peer(peer) != _grants[peer].pid: return true
	return false

func has_late_reservation(peer: int) -> bool:
	return _grants.has(peer) and bool(_grants[peer].pending) and not str(_grants[peer].ticket.scene).is_empty()

const ADMISSION_REASONS := {
	"busy": ["队伍正在存读档、切场或进行共同事件，请等到安全点后重新加入。", "The team is saving, loading, travelling or in a shared event. Retry at a safe point."],
	"recovering": ["队伍正在恢复原队员的检查点。请等恢复完成，再以新队员加入。", "The team is recovering its existing roster. Join as a new player after recovery completes."],
	"no_checkpoint": ["你加入后尚无完整检查点。请先离开，让房主与原队员共同回读你加入前的存档，再重试。回档后的未保存进度会丢弃。", "No complete checkpoint includes you. Leave while the host and original party restore a checkpoint from before you joined, then retry. Unsaved progress after that checkpoint is discarded."],
}

func _message(code: String) -> String:
	return ADMISSION_REASONS[code][0 if TranslationServer.get_locale().begins_with("zh") else 1]

func _recovering(service: Node) -> bool:
	if service.has_method("requires_checkpoint"): return bool(service.requires_checkpoint())
	return service.get("requires_checkpoint") == true

func _active(service: Node) -> bool:
	if service.has_method("has_active_transactions"): return bool(service.has_active_transactions())
	return not _recovering(service)

func admission_error(pid: String, peer: int) -> String:
	if pid.is_empty() or pid.length() > 128 or pid == _saves().player_id:
		return "The player identity is invalid or already connected."
	for other in _saves()._peer_ids:
		if int(other) != peer and str(_saves()._peer_ids[other]) == pid:
			return "This player identity is already connected."
	for other in _grants:
		if int(other) != peer and str(_grants[other].pid) == pid:
			return "This player identity already has a connection in progress."
	var active := false
	var recovery: bool = not _saves()._join_wait_peers.is_empty()
	var normal_arrival := false
	var reserved_rejoins: Array = []
	for grant in _grants.values():
		if not grant.pending: continue
		if grant.rejoin:
			recovery = true
			reserved_rejoins.append(str(grant.pid))
		else: normal_arrival = true
	if _saves().saving() or _saves().loading() or _session()._group_reloading or not str(_session()._net_transition).is_empty(): active = true
	for name in ["SceneBarrier", "TravelCoordinator", "RescueCoordinator"]:
		var node: Node = _session().get_node_or_null(name)
		if node == null: continue
		if node.has_method("is_waiting") and node.is_waiting(): active = true
		if node.has_method("is_busy") and node.is_busy():
			if _recovering(node) and not _active(node): recovery = true
			else: active = true
	for group in ["CoopInventoryTransactions", "CoopNarrativeSequences"]:
		for service in get_tree().get_nodes_in_group(group):
			if service == self or not service.has_method("is_busy") or not service.is_busy(): continue
			if _recovering(service) and not _active(service): recovery = true
			else: active = true
	if Util.World() == null and not Util.is_in_main_menu(): active = true
	if active:
		return _message("busy")
	var known: bool = _saves().is_campaign_member(pid)
	if known and normal_arrival:
		return "A new teammate is still arriving. Retry after their arrival is complete and the team saves."
	if recovery and not known:
		return _message("recovering")
	if known and not _saves().has_rejoin_checkpoint(pid, reserved_rejoins):
		return _message("no_checkpoint")
	return ""

func reserve(peer: int, pid: String, nonce: String) -> Dictionary:
	if nonce.is_empty() or nonce.length() > 128: return {"error": "Invalid connection nonce."}
	var reason := admission_error(pid, peer)
	if not reason.is_empty(): return {"error": reason}
	if _grants.has(peer):
		var old: Dictionary = _grants[peer]
		return {"ticket": old.ticket.duplicate(true)} if old.pid == pid and old.client_nonce == nonce else {"error": "Connection identity changed during authentication."}
	var world: Node = Util.World()
	var barrier: Node = _session().get_node_or_null("SceneBarrier")
	var ticket: Dictionary = {"protocol": PROTOCOL, "pid": pid, "client_nonce": nonce, "server_nonce": _nonce(),
		"scene": world.scene_file_path if world != null else "", "epoch": int(barrier._epoch) if world != null and barrier != null else 0,
		"context": str(barrier._context) if world != null and barrier != null else "", "world": world.get_instance_id() if world != null else 0,
		"rejoin": _saves().is_campaign_member(pid)}
	_grants[peer] = {"pid": pid, "client_nonce": nonce, "ticket": ticket.duplicate(true), "world_ref": weakref(world) if world != null else null,
		"pending": world != null, "rejoin": bool(ticket.rejoin), "created": Time.get_ticks_msec(), "arrived": false}
	print("COOP_ADMISSION_GRANTED: ", peer, " rejoin=", ticket.rejoin, " scene=", ticket.scene)
	return {"ticket": ticket}

func accept_ticket(ticket: Dictionary) -> bool:
	ticket = normalize_ticket(ticket)
	if ticket.is_empty(): return false
	if int(ticket.get("protocol", 0)) != PROTOCOL or str(ticket.get("pid", "")) != _saves().player_id or str(ticket.get("client_nonce", "")) != _client_nonce: return false
	if not ticket.get("server_nonce") is String or str(ticket.server_nonce).is_empty() or not ticket.get("scene") is String or not ticket.get("context") is String: return false
	if not (ticket.get("epoch") is int or ticket.get("epoch") is float) or not (ticket.get("world") is int or ticket.get("world") is float): return false
	if not _local_ticket.is_empty(): return _local_ticket == ticket and not _local_used
	_local_ticket = ticket.duplicate(true)
	_local_used = false
	_local_rejoin_wait = bool(ticket.get("rejoin", false))
	_local_arrived = str(ticket.scene).is_empty()
	return true

func local_arrival(scene: String) -> Dictionary:
	if _local_used or _local_ticket.is_empty() or _local_ticket.scene != scene or _saves().loading(): return {}
	return _local_ticket.duplicate(true)

func can_follow_paused_menu(scene: String) -> bool:
	var ticket: Dictionary = local_arrival(scene)
	return Util.is_in_main_menu() and Util.World() == null and not _local_arrived and not ticket.is_empty()

func prepare_fresh_follow(scene: String) -> void:
	# Only an authenticated host may retire an unsaved personal timeline. A
	# returning saved member keeps all escrow until the shared load completes.
	var ticket: Dictionary = local_arrival(scene)
	if multiplayer.is_server() or _fresh_prepared or not Util.is_in_main_menu() or Util.World() != null or ticket.is_empty() or bool(ticket.rejoin): return
	_fresh_prepared = true
	FS.reset_game_state()
	_saves().reset_campaign("", true)
	_session().get_node("SharedItems").reset_campaign()
	_session().get_node("ItemGifts").reset_campaign()
	# The wallet is host-authoritative. Retire only this client's old delivery
	# receipts/projection; normal scene-ready requests the current host balance.
	var wallet: Node = _session().get_node_or_null("PurchaseCoordinator")
	if wallet != null:
		wallet._ready_player = null
		wallet._initialized = false
		wallet._accept_epoch_change = true
		wallet.restore_player({"version": 1, "receipts": {}})
		wallet.on_checkpoint_restored()
	# Shared progress must not execute queued operations from a discarded world.
	var progress: Node = _session().get_node_or_null("SharedProgress")
	if progress != null:
		progress._pending.clear()
		progress._full_owed.clear()
		progress._baseline_player = null
		progress._resync_after = 0
	for name in ["CoopBossLoot", "CoopQuestConsumption", "CoopRopeWell1", "CoopRopeWell2", "CoopOfferingSlot1", "CoopOfferingSlot2", "CoopOfferingSlot3", "CoopAcolyteRedElixir", "CoopAfflictedElixir", "CoopRoomSequence", "CoopAbyssTruth", "CoopEndingSequence", "CoopJudgementSequence", "CoopDarkAltar", "CoopAlchemyInstallation", "CoopWaterMachine", "CoopValveTransactions"]:
		var service: Node = get_tree().root.get_node_or_null(name)
		if service != null: service.reset_campaign()
	print("COOP_ADMISSION_FRESH_TIMELINE: ", ticket.server_nonce)

func awaiting_local_checkpoint() -> bool: return _local_rejoin_wait

func validate_arrival(peer: int, ticket: Dictionary) -> bool:
	ticket = normalize_ticket(ticket)
	if ticket.is_empty(): return false
	if not _grants.has(peer) or _saves().loading(): return false
	var grant: Dictionary = _grants[peer]
	if grant.ticket != ticket or grant.world_ref == null or grant.world_ref.get_ref() != Util.World(): return false
	var barrier: Node = _session().get_node_or_null("SceneBarrier")
	if barrier == null or barrier._scene != ticket.scene or barrier._epoch != int(ticket.epoch) or barrier._context != ticket.context: return false
	# A failed whole load retires its barrier without releasing gameplay. An
	# authenticated returning member must still finish arrival so the host can
	# restore the complete checkpoint. Their admission hold remains in force.
	if not barrier._released and not (grant.rejoin and _saves().can_restore_checkpoint() and not barrier.is_waiting()): return false
	return _saves().player_id_for_peer(peer) == grant.pid

func finish_arrival(peer: int, ticket: Dictionary) -> void:
	if not validate_arrival(peer, ticket): return
	var fresh_first: bool = not bool(_grants[peer].rejoin) and not bool(_grants[peer].arrived)
	_grants[peer].pending = bool(_grants[peer].rejoin)
	_grants[peer].arrived = true
	if fresh_first and Util.Player() != null:
		# Fresh reset drops pre-world queues; after the first real arrival ACK,
		# resend only current shared progress, never personal inventory.
		_session().get_node("SharedProgress")._send_full(peer, Util.Player())

func finish_local(ticket: Dictionary) -> bool:
	ticket = normalize_ticket(ticket)
	if _local_used or _local_ticket != ticket or str(ticket.get("client_nonce", "")) != _client_nonce: return false
	_local_used = true
	_local_arrived = true
	return true

static func normalize_ticket(ticket: Dictionary) -> Dictionary:
	if ticket.size() != 9: return {}
	for key in ["pid", "client_nonce", "server_nonce", "scene", "context"]:
		if not ticket.get(key) is String: return {}
	for key in ["protocol", "epoch", "world"]:
		if not (ticket.get(key) is int or ticket.get(key) is float): return {}
		if float(ticket[key]) != float(int(ticket[key])): return {}
	if not ticket.get("rejoin") is bool: return {}
	return {"protocol":int(ticket.protocol), "pid":str(ticket.pid), "client_nonce":str(ticket.client_nonce), "server_nonce":str(ticket.server_nonce),
		"scene":str(ticket.scene), "epoch":int(ticket.epoch), "context":str(ticket.context), "world":int(ticket.world), "rejoin":bool(ticket.rejoin)}

func forget(peer: int) -> void: _grants.erase(peer)

func is_busy() -> bool:
	if _local_rejoin_wait: return true
	for grant in _grants.values():
		if grant.pending: return true
	return false

func has_active_transactions() -> bool:
	if _local_rejoin_wait and not _local_arrived: return true
	for peer in _grants:
		var grant: Dictionary = _grants[peer]
		if grant.pending and (not grant.rejoin or not grant.arrived or peer not in multiplayer.get_peers() or _saves().player_id_for_peer(peer) != grant.pid): return true
	return false

func requires_checkpoint() -> bool:
	if _local_rejoin_wait: return true
	for peer in _grants:
		var grant: Dictionary = _grants[peer]
		if grant.pending and grant.rejoin and grant.arrived and peer in multiplayer.get_peers() and _saves().player_id_for_peer(peer) == grant.pid: return true
	return false
func can_restore_checkpoint() -> bool: return not has_active_transactions()

func on_checkpoint_restored() -> void:
	for grant in _grants.values(): grant.pending = false
	_local_used = true
	_local_rejoin_wait = false
	_local_arrived = false
	_local_ticket.clear()

func reset_campaign() -> void:
	on_checkpoint_restored()

func _process(_delta: float) -> void:
	if not _session().is_online() or not multiplayer.is_server(): return
	for peer in _grants.keys():
		var grant: Dictionary = _grants[peer]
		if grant.pending and (not grant.rejoin or not grant.arrived) and Time.get_ticks_msec() - int(grant.created) > ARRIVAL_TIMEOUT_MS:
			forget(int(peer))
			if peer in multiplayer.get_peers(): multiplayer.multiplayer_peer.disconnect_peer(int(peer))
