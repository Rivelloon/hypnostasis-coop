extends Node
## Current community visit only. Personal effigy ownership is never changed.
const SCENE := "res://scenes/community_center/community_center1.tscn"
const WAIT_TIMEOUT_MS := 30000
var _world: Node
var _session: Node
var _initial_ready := false
var _cohort := ""
var _token := ""
var _members: Array = []
var _reports: Dictionary = {}
var _pending_acks: Dictionary = {}
var _decided := false
var _post := false
var _applied := false
var _settled := false
var _failed := false
var _reserved := false
var _query := false
var _wait_started := 0
var _poll := 0.0

func setup(world: Node, session: Node) -> void:
	_world = world
	_session = session

func begin() -> void: _initial_ready = true

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("CoopInventoryTransactions")

func _recovering() -> bool:
	return _session.get_node("MPSaves").requires_checkpoint() or _session.get_node("CampaignAdmission").requires_checkpoint()

func _party_down() -> bool:
	var player = Util.Player()
	if player == null or not player.alive(): return true
	for remote in _session.get_remote_players().values():
		if is_instance_valid(remote) and remote.visible and remote.is_dead(): return true
	return false

func _other_action_busy() -> bool:
	var saves = _session.get_node("MPSaves")
	if saves.saving() or saves.part_pending(): return true
	for group in ["CoopInventoryTransactions", "CoopNarrativeSequences"]:
		for other in get_tree().get_nodes_in_group(group):
			if other != self and other.has_method("is_busy") and other.is_busy(): return true
	for name in ["TravelCoordinator", "RescueCoordinator"]:
		var other = _session.get_node_or_null(name)
		if other != null and other.has_method("is_busy") and other.is_busy(): return true
	return false

func is_busy() -> bool:
	if not is_instance_valid(_world) or Util.World() != _world or not _session.is_online() or _recovering(): return false
	if _failed: return true
	if _settled and _pending_acks.is_empty(): return false
	# This decision owns no escrow. Yield to a real rescue or an already
	# running transaction before reserving; don't invalidate its late ACK.
	if _party_down():
		_reserved = false # Yield ownership to a rescue, then still resolve world state.
	if _reserved: return true
	if _query or _raw_cohort().is_empty(): return false
	_query = true
	var waiting := _other_action_busy()
	_query = false
	if not waiting: _reserved = true
	return _reserved

func requires_checkpoint() -> bool: return _failed
func has_active_transactions() -> bool: return not _failed and is_busy()
func can_restore_checkpoint() -> bool: return true
func on_checkpoint_restored() -> void:
	# The actual World replacement retires this visit. Never replay a decision
	# from the discarded World into a newly restored pre-effigy checkpoint.
	if Util.World() != _world:
		_failed = false
		_reserved = false

func _raw_cohort() -> String:
	if not _initial_ready or not is_instance_valid(_world) or Util.World() != _world or _world.scene_file_path != SCENE or not _session.is_online() or _recovering(): return ""
	var saves = _session.get_node("MPSaves")
	var barrier = _session.get_node("SceneBarrier")
	if saves.loading() or not saves._local_load_ready or saves._notified_player != Util.Player(): return ""
	if barrier.is_waiting() or barrier._scene != SCENE or barrier._late_world == null or barrier._late_world.get_ref() != _world: return ""
	var epoch: int = barrier._epoch if multiplayer.is_server() else barrier._completed_epoch
	if epoch <= 0 or (multiplayer.is_server() and not barrier._released): return ""
	return "%s|%s|%d" % [SCENE, barrier._context, epoch]

func _current_cohort() -> String: return "" if _failed else _raw_cohort()

func _party() -> Array:
	var members: Array = _session.peers_in_scene().duplicate()
	members.append(multiplayer.get_unique_id())
	members.sort()
	return members

func _authorized(peer: int) -> bool:
	if peer == 1: return true
	if peer not in _party() or _session.get_node("MPSaves").player_id_for_peer(peer).is_empty(): return false
	var admission = _session.get_node("CampaignAdmission")
	var grant: Dictionary = admission._grants.get(peer, {})
	if not grant.is_empty() and not str(grant.ticket.scene).is_empty() and grant.world_ref != null and grant.world_ref.get_ref() == _world:
		return bool(grant.arrived) and not bool(grant.pending) and admission.validate_arrival(peer, grant.ticket)
	return true

func _process(delta: float) -> void:
	_poll += delta
	if _poll < 0.2: return
	_poll = 0.0
	var raw := _raw_cohort()
	if _failed:
		if not raw.is_empty() and raw == _cohort:
			if multiplayer.is_server(): _failure.rpc(_cohort, _token)
			else: _failure_request.rpc_id(1, _cohort, _token)
		return
	if raw.is_empty(): return
	if not is_busy():
		_wait_started = 0
		return
	if _wait_started == 0: _wait_started = Time.get_ticks_msec()
	elif Time.get_ticks_msec() - _wait_started >= WAIT_TIMEOUT_MS:
		if _cohort.is_empty(): _cohort = raw
		_mark_failed()
		return
	if multiplayer.is_server():
		if not _decided:
			var members := _party()
			for peer in members:
				if not _authorized(int(peer)): return
			if _cohort != raw or members != _members:
				_cohort = raw
				_token = "%d-%08x" % [Time.get_ticks_usec(), randi()]
				_members = members
				_reports = {1: Util.has_obtained_effigy("effigy_limbs")}
			for peer in _members:
				if peer != 1 and not _reports.has(peer): _offer.rpc_id(int(peer), _cohort, _token)
			_try_decide()
		else:
			for peer in _pending_acks:
				if peer not in _party():
					_mark_failed()
					return
				if _authorized(int(peer)): _send_commit(int(peer))
			_try_seal()
	elif not _settled:
		_request.rpc_id(1, raw)

@rpc("any_peer", "call_remote", "reliable")
func _request(cohort: String) -> void:
	var peer := multiplayer.get_remote_sender_id()
	if not multiplayer.is_server() or cohort != _current_cohort() or not _authorized(peer): return
	if not _decided:
		if cohort == _cohort and peer in _members and is_busy(): _offer.rpc_id(peer, _cohort, _token)
	else:
		# A verified late arrival inherits this visit; its personal false report
		# cannot downgrade the already confirmed post-nightmare phase.
		_pending_acks[peer] = true
		if is_busy(): _send_commit(peer)

@rpc("authority", "call_remote", "reliable")
func _offer(cohort: String, token: String) -> void:
	if _applied or cohort != _current_cohort() or token.is_empty() or not is_busy(): return
	_cohort = cohort
	_token = token
	_report.rpc_id(1, cohort, token, Util.has_obtained_effigy("effigy_limbs"))

@rpc("any_peer", "call_remote", "reliable")
func _report(cohort: String, token: String, obtained: bool) -> void:
	var peer := multiplayer.get_remote_sender_id()
	if not multiplayer.is_server() or _decided or cohort != _current_cohort() or cohort != _cohort or token != _token or not is_busy(): return
	if peer not in _members or _members != _party() or not _authorized(peer) or _reports.has(peer): return
	_reports[peer] = obtained
	_try_decide()

func _try_decide() -> void:
	if _decided or _members.is_empty() or _members != _party() or _cohort != _current_cohort() or not is_busy(): return
	for peer in _members:
		if not _reports.has(peer) or not _authorized(int(peer)): return
	_post = false
	for obtained in _reports.values(): _post = _post or bool(obtained)
	_decided = true
	_pending_acks.clear()
	for peer in _members:
		if peer != 1: _pending_acks[peer] = true
	_apply(_post)
	for peer in _pending_acks: _send_commit(int(peer))
	_try_seal()

func _send_commit(peer: int) -> void: _commit.rpc_id(peer, _cohort, _token, _post)

@rpc("authority", "call_remote", "reliable")
func _commit(cohort: String, token: String, post: bool) -> void:
	if cohort != _current_cohort() or token.is_empty(): return
	if not _token.is_empty() and (_token != token or _cohort != cohort): return
	if _applied and post != _post: return
	if not _applied and not is_busy(): return
	_cohort = cohort
	_token = token
	_apply(post)
	_ack.rpc_id(1, _cohort, _token)

func _apply(post: bool) -> void:
	if _applied: return
	_post = post
	_applied = true
	_world._coop_apply_community(post)
	print("COOP_COMMUNITY_PHASE: post=", post, " cohort=", _cohort)

@rpc("any_peer", "call_remote", "reliable")
func _ack(cohort: String, token: String) -> void:
	var peer := multiplayer.get_remote_sender_id()
	if not multiplayer.is_server() or cohort != _current_cohort() or cohort != _cohort or token != _token or not _authorized(peer) or not _pending_acks.has(peer): return
	_pending_acks.erase(peer)
	if _settled:
		if _pending_acks.is_empty():
			_reserved = false
			_wait_started = 0
		_seal.rpc_id(peer, _cohort, _token)
	else: _try_seal()

func _try_seal() -> void:
	if not _applied or _settled or not _pending_acks.is_empty() or _cohort != _current_cohort(): return
	_seal.rpc(_cohort, _token)
	_seal(_cohort, _token)

@rpc("authority", "call_remote", "reliable")
func _seal(cohort: String, token: String) -> void:
	if not _applied or cohort != _current_cohort() or cohort != _cohort or token != _token: return
	_settled = true
	_reserved = false
	_wait_started = 0

func managed_door_state(node: Node) -> Dictionary:
	if not _applied or not _post or _cohort.is_empty() or _cohort != _current_cohort(): return {}
	if node == _world.door_medical or node == _world.door_owl:
		return {"is_locked": false, "is_blocked": false}
	return {}

func restore_managed_light(node: Node) -> void:
	# Original turn_on is a visual operation; preserve its original _is_on
	# value while rebuilding only these two lights after a generic snapshot.
	if not _applied or not _post or _cohort.is_empty() or _cohort != _current_cohort(): return
	if node is LightDynamic and node in _world.door_owl_lights: node.turn_on(true)

func _mark_failed() -> void:
	if not _failed: print("COOP_COMMUNITY_RECOVERY_REQUIRED: ", _cohort)
	_failed = true
	if multiplayer.is_server(): _failure.rpc(_cohort, _token)
	else: _failure_request.rpc_id(1, _cohort, _token)

@rpc("any_peer", "call_remote", "reliable")
func _failure_request(cohort: String, token: String) -> void:
	var peer := multiplayer.get_remote_sender_id()
	if not multiplayer.is_server() or cohort != _raw_cohort() or cohort != _cohort or not _authorized(peer): return
	if token != _token:
		if not token.is_empty() or not (_pending_acks.has(peer) or (peer in _members and not _reports.has(peer))): return
	_mark_failed()

@rpc("authority", "call_remote", "reliable")
func _failure(cohort: String, token: String) -> void:
	if cohort != _raw_cohort() or token.is_empty(): return
	if not _token.is_empty() and (_token != token or _cohort != cohort): return
	_cohort = cohort
	_token = token
	if not _failed: print("COOP_COMMUNITY_RECOVERY_REQUIRED: ", _cohort)
	_failed = true
