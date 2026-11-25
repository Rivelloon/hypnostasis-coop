extends Node
## One Owl-room visit. This is deliberately not a persistent story flag.
const SCENE := "res://scenes/owl_room/owl_room.tscn"
const WAIT_TIMEOUT_MS := 30000
var _world: Node
var _session: Node
var _forced: Dictionary
var _cohort := ""
var _token := ""
var _members: Array = []
var _reports: Dictionary = {}
var _pending_acks: Dictionary = {}
var _mode := ""
var _revision := 0
var _opened := false
var _broken := false
var _applied := false
var _settled := false
var _timer_started := false
var _exit_requested := false
var _exit_fired := false
var _exit_sequence := 0
var _poll := 0.0
var _initial_ready := false
var _failed := false
var _wait_started := 0

func begin() -> void:
	_initial_ready = true

func setup(world: Node, session: Node, forced: Dictionary) -> void:
	_world = world
	_session = session
	_forced = forced
	_world._coop_hold_owl()

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("CoopInventoryTransactions")

func _recovering() -> bool:
	return _session.get_node("MPSaves").requires_checkpoint() or _session.get_node("CampaignAdmission").requires_checkpoint()

func is_busy() -> bool:
	# A known returning member needs the existing complete-checkpoint recovery
	# path. Never let this uncommitted scene decision prevent that load.
	if not is_instance_valid(_world) or Util.World() != _world or not _session.is_online() or _recovering(): return false
	return _failed or not _settled or (multiplayer.is_server() and not _pending_acks.is_empty())

func requires_checkpoint() -> bool: return _failed
func has_active_transactions() -> bool: return is_busy() and not _failed
func can_restore_checkpoint() -> bool:
	# This node owns no inventory escrow. A complete checkpoint replaces the
	# temporary visit and its personal qualification consumption together.
	return is_instance_valid(_world) and Util.World() == _world
func on_checkpoint_restored() -> void:
	_failed = false
	_wait_started = 0

func _current_cohort() -> String:
	return "" if _failed else _raw_cohort()

func _raw_cohort() -> String:
	if not _initial_ready or not is_instance_valid(_world) or Util.World() != _world or not _session.is_online() or _recovering(): return ""
	var saves = _session.get_node("MPSaves")
	var barrier = _session.get_node("SceneBarrier")
	if saves.loading() or not saves._local_load_ready or saves._notified_player != Util.Player(): return ""
	if barrier._scene != SCENE or barrier.is_waiting() or barrier._late_world == null or barrier._late_world.get_ref() != _world: return ""
	var epoch: int = barrier._epoch if multiplayer.is_server() else barrier._completed_epoch
	if epoch <= 0 or (multiplayer.is_server() and not barrier._released): return ""
	return "%s|%s|%d" % [SCENE, barrier._context, epoch]

func _party() -> Array:
	var peers: Array = _session.peers_in_scene().duplicate()
	peers.append(multiplayer.get_unique_id())
	peers.sort()
	return peers

func _authorized(peer: int) -> bool:
	if peer == 1: return true
	if peer not in _party() or _session.get_node("MPSaves").player_id_for_peer(peer).is_empty(): return false
	var admission = _session.get_node("CampaignAdmission")
	var grant: Dictionary = admission._grants.get(peer, {})
	if not grant.is_empty() and not str(grant.ticket.scene).is_empty() and grant.world_ref != null and grant.world_ref.get_ref() == _world:
		return bool(grant.arrived) and not bool(grant.pending) and admission.validate_arrival(peer, grant.ticket)
	return true

func _local_report() -> Dictionary:
	return {"flag": int(Util.Player()._owl_abnormal_state), "arrived": FS.world_state.has("parking_lot1"),
		"departed": bool(_forced.departed) or Util.has_fulfilled_all_prophecies(),
		"forced": bool(_forced.present), "forced_abnormal": bool(_forced.abnormal)}

func _process(delta: float) -> void:
	_poll += delta
	if _poll < 0.2: return
	_poll = 0.0
	var raw := _raw_cohort()
	if _failed:
		if raw == _cohort and not raw.is_empty():
			if multiplayer.is_server(): _failure.rpc(_cohort, _token)
			else: _failure_request.rpc_id(1, _cohort, _token)
		return
	var current := _current_cohort()
	if current.is_empty(): return
	if is_busy():
		if _wait_started == 0: _wait_started = Time.get_ticks_msec()
		elif Time.get_ticks_msec() - _wait_started >= WAIT_TIMEOUT_MS:
			if _cohort.is_empty(): _cohort = current
			_mark_failed()
			return
	else: _wait_started = 0
	if multiplayer.is_server():
		for peer in _pending_acks.keys():
			if peer not in _party(): _pending_acks.erase(peer)
		if _mode.is_empty():
			var members := _party()
			for peer in members:
				if not _authorized(int(peer)): return
			if current != _cohort or members != _members:
				_cohort = current
				_token = "%d-%08x" % [Time.get_ticks_usec(), randi()]
				_members = members
				_reports = {1: _local_report()}
			for peer in _members:
				if peer != 1 and not _reports.has(peer): _offer.rpc_id(int(peer), _cohort, _token)
			_try_decide()
		else:
			for peer in _pending_acks.keys():
				if _authorized(int(peer)): _send_snapshot(int(peer))
			_try_seal()
	elif not _settled:
		_request.rpc_id(1, current)

@rpc("any_peer", "call_remote", "reliable")
func _request(cohort: String) -> void:
	var peer := multiplayer.get_remote_sender_id()
	if not multiplayer.is_server() or cohort != _current_cohort() or not _authorized(peer): return
	if _mode.is_empty():
		if cohort == _cohort and peer in _members: _offer.rpc_id(peer, _cohort, _token)
	else:
		_pending_acks[peer] = true
		_send_snapshot(peer)

@rpc("authority", "call_remote", "reliable")
func _offer(cohort: String, token: String) -> void:
	if _applied or cohort != _current_cohort() or token.is_empty(): return
	_cohort = cohort
	_token = token
	_report.rpc_id(1, cohort, token, _local_report())

@rpc("any_peer", "call_remote", "reliable")
func _report(cohort: String, token: String, report: Dictionary) -> void:
	var peer := multiplayer.get_remote_sender_id()
	if not multiplayer.is_server() or not _mode.is_empty() or cohort != _current_cohort() or cohort != _cohort or token != _token: return
	if peer not in _members or _members != _party() or not _authorized(peer) or _reports.has(peer): return
	if report.size() != 5 or not report.get("flag") is int or int(report.flag) not in [0, 1, 2]: return
	for key in ["arrived", "departed", "forced", "forced_abnormal"]:
		if not report.get(key) is bool: return
	_reports[peer] = report
	_try_decide()

func _try_decide() -> void:
	if not _mode.is_empty() or _members.is_empty() or _members != _party() or _cohort != _current_cohort(): return
	for peer in _members:
		if not _reports.has(peer) or not _authorized(int(peer)): return
	# World availability follows the host's original world/forced conditions.
	# Pending personal eligibility is exact 1, never max(0,1,2).
	var host: Dictionary = _reports[1]
	_mode = "departed" if bool(_forced.departed) or (not bool(host.forced) and bool(host.departed)) else "absent" if not bool(host.forced) and not bool(host.arrived) else "normal"
	if _mode == "normal":
		for report in _reports.values():
			if int(report.flag) == 1 or bool(report.forced_abnormal): _mode = "abnormal"
	_opened = _mode != "abnormal"
	_revision = 1
	_pending_acks.clear()
	for peer in _members:
		if peer != 1: _pending_acks[peer] = true
	_apply_snapshot(_snapshot())
	for peer in _pending_acks: _send_snapshot(int(peer))
	_try_seal()

func _snapshot() -> Dictionary:
	return {"mode": _mode, "revision": _revision, "opened": _opened, "broken": _broken}

func _send_snapshot(peer: int) -> void:
	_commit.rpc_id(peer, _cohort, _token, _snapshot())

@rpc("authority", "call_remote", "reliable")
func _commit(cohort: String, token: String, state: Dictionary) -> void:
	if cohort != _current_cohort() or token.is_empty(): return
	if not _token.is_empty() and (token != _token or cohort != _cohort): return
	if state.size() != 4 or not state.get("revision") is int or int(state.revision) < 1: return
	if str(state.get("mode", "")) not in ["normal", "abnormal", "absent", "departed"] or not state.get("opened") is bool or not state.get("broken") is bool: return
	if _applied and (state.mode != _mode or int(state.revision) < _revision or (_opened and not state.opened) or (_broken and not state.broken)): return
	_cohort = cohort
	_token = token
	_apply_snapshot(state)
	_ack.rpc_id(1, _cohort, _token, _revision)

func _apply_snapshot(state: Dictionary) -> void:
	var first := not _applied
	var break_now: bool = _applied and not _broken and bool(state.broken)
	_mode = str(state.mode)
	_revision = int(state.revision)
	_opened = bool(state.opened)
	_broken = bool(state.broken)
	_applied = true
	if first:
		if _mode == "abnormal" and not bool(_forced.abnormal) and Util.Player()._owl_abnormal_state == 1: Util.Player()._owl_abnormal_state = 2
		_world._coop_apply_owl(_mode)
	if _broken: _world._coop_window_broken(break_now)
	_world.door.is_locked = not _opened
	print("COOP_OWL_PHASE: ", _mode, " rev=", _revision, " opened=", _opened, " broken=", _broken, " cohort=", _cohort)

@rpc("any_peer", "call_remote", "reliable")
func _ack(cohort: String, token: String, revision: int) -> void:
	var peer := multiplayer.get_remote_sender_id()
	if not multiplayer.is_server() or cohort != _current_cohort() or cohort != _cohort or token != _token or revision != _revision or not _authorized(peer): return
	if not _pending_acks.has(peer): return
	_pending_acks.erase(peer)
	if _settled: _seal.rpc_id(peer, _cohort, _token, _revision)
	else: _try_seal()

func _try_seal() -> void:
	if not _applied or _settled or not _pending_acks.is_empty() or _cohort != _current_cohort(): return
	_seal.rpc(_cohort, _token, _revision)
	_seal(_cohort, _token, _revision)

@rpc("authority", "call_remote", "reliable")
func _seal(cohort: String, token: String, revision: int) -> void:
	if not _applied or cohort != _current_cohort() or cohort != _cohort or token != _token or revision != _revision: return
	if not _settled:
		_settled = true
		_world._coop_release_owl(_mode)
		if multiplayer.is_server() and _mode == "abnormal" and not _timer_started:
			_timer_started = true
			Util.timer(self, _world.WINDOW_BREAK_DELAY, _break_window)

func _break_window() -> void:
	if not multiplayer.is_server() or not _settled or _mode != "abnormal" or _broken or _cohort != _current_cohort(): return
	_broken = true
	_revision += 1
	_world._coop_window_broken(true)
	for peer in _party():
		if peer != 1 and _authorized(int(peer)): _send_snapshot(int(peer))

func managed_lock(node: Node):
	if _applied and node == _world.door and _cohort == _current_cohort() and not _cohort.is_empty(): return not _opened
	return null

func request_exit() -> void:
	if not _settled or _mode != "abnormal" or _cohort != _current_cohort(): return
	_exit_requested = true
	_exit_fired = false
	_exit_sequence += 1
	if multiplayer.is_server(): _accept_exit(1, _cohort, _token, _exit_sequence)
	else: _request_exit.rpc_id(1, _cohort, _token, _exit_sequence)

@rpc("any_peer", "call_remote", "reliable")
func _request_exit(cohort: String, token: String, sequence: int) -> void:
	if multiplayer.is_server(): _accept_exit(multiplayer.get_remote_sender_id(), cohort, token, sequence)

func _accept_exit(peer: int, cohort: String, token: String, sequence: int) -> void:
	if sequence <= 0 or not _settled or _mode != "abnormal" or cohort != _current_cohort() or cohort != _cohort or token != _token or not _authorized(peer): return
	if not _opened:
		_opened = true
		_revision += 1
		_world.door.is_locked = false
		for member in _party():
			if member != 1 and _authorized(int(member)): _send_snapshot(int(member))
	if peer == 1: _exit_granted(cohort, token, _revision, sequence)
	else: _exit_granted.rpc_id(peer, cohort, token, _revision, sequence)

@rpc("authority", "call_remote", "reliable")
func _exit_granted(cohort: String, token: String, revision: int, sequence: int) -> void:
	if not _exit_requested or _exit_fired or sequence != _exit_sequence or not _opened or cohort != _current_cohort() or cohort != _cohort or token != _token or revision != _revision: return
	_exit_requested = false
	_exit_fired = true
	_world._coop_exit_authorized()

func _mark_failed() -> void:
	if not _failed: print("COOP_OWL_RECOVERY_REQUIRED: ", _cohort)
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
	if not _failed: print("COOP_OWL_RECOVERY_REQUIRED: ", _cohort)
	_failed = true
