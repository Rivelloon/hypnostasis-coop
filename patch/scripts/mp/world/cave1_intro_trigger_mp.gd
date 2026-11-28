extends "res://scripts/triggers/trigger_area.gd"
## One authored cave1 chain, owned by this World. No inventory or root escrow.
const SCENE := "res://scenes/cave/cave1.tscn"
const TIMEOUT := 10000
class IntroMonitor:
	extends Node
	func _process(_delta: float) -> void: get_parent()._network_tick()

var _session: Node
var _world: Node
var _fall: Node
var _dolores: Node3D
var _squad: Node3D
var _crane: Node3D
var _camera: Camera3D
var _chain: Array = []
var _wired := false
var _epoch := ""
var _nonce := ""
var _ready_peers := {}
var _phase := ""
var _token := ""
var _actor := 0
var _ticket := ""
var _members: Array = []
var _reports := {}
var _waiting: Array = []
var _start_waiting: Array = []
var _deadline := 0
var _completion_deadline := 0
var _clock_at := 0
var _next_hello := 0
var _next_request := 0
var _next_report := 0
var _reported = null
var _pending := ""
var _pending_deadline := 0
var _local_inside := false
var _wanted := false
var _failed := false
var _lost_host := false
var _freeze_player: WeakRef
var _view_player: WeakRef
var _played_here := false
# Set exactly once, at actual begin. Never reassigned on cancellation/rebind.
var _finish_context := {}

func _ready() -> void:
	super()
	_session = get_node_or_null("/root/MPSession")
	_world = get_parent()
	while _world != null and not _world is Scene: _world = _world.get_parent()
	add_to_group("CoopInventoryTransactions")
	var monitor = IntroMonitor.new()
	monitor.name = "CoopCave1IntroMonitor"
	monitor.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(monitor)
	multiplayer.server_disconnected.connect(_host_lost)
	multiplayer.peer_disconnected.connect(_peer_left)
	_bind_chain()
	_rebind()

func mp_syncs_itself() -> bool: return true
func is_busy() -> bool: return _failed or _phase in ["prepare", "play", "done"]
func requires_checkpoint() -> bool: return _failed
func has_active_transactions() -> bool: return not _failed and is_busy()
func can_restore_checkpoint() -> bool: return _failed or not is_busy()
func _online() -> bool: return is_instance_valid(_session) and _session.is_online()
func _id() -> String: return "%d-%08x" % [Time.get_ticks_usec(), randi()]
func _disconnected() -> bool: return _lost_host or (is_instance_valid(_session) and bool(_session.get("_host_lost")))

func _bind_chain() -> void:
	if _wired or _world == null or _world.scene_file_path != SCENE: return
	_fall = _world.get_node("NPCs/AnimationPlayerFall")
	_dolores = _world.get_node("NPCs/dolores")
	_squad = _world.get_node("NPCs/cultists_squad")
	_crane = _world.get_node("ViewportContainer/Viewport/crane")
	_camera = _world.get_node("ViewportContainer/Viewport/Camera3D")
	var event: Event = event_entered
	while event != null and event not in _chain and _chain.size() < 9:
		_chain.append(event)
		event = event.next_event
	var valid: bool = _chain.size() == 8 and event == null and event_entered == _world.get_node("NPCs/EventEmit")
	if valid:
		valid = _chain[0] is EventEmit and _chain[0].target == _fall and _chain[0].emit_string == "play" and _chain[0].next_event_delay == 0
		valid = valid and _chain[1] is EventCamera and _chain[1].cam == _camera and _chain[1].camera_type == EventCamera.CameraType.CUSTOM_NO_HUD and _chain[1].next_event_delay == 2.0
		valid = valid and _chain[2] is EventEmit and _chain[2].target == _dolores and _chain[2].emit_string == "stand" and _chain[2].next_event_delay == 0.5
		valid = valid and _chain[3] is EventEmit and _chain[3].target == _dolores and _chain[3].emit_string == "suicide" and _chain[3].next_event_delay == 9.5
		valid = valid and _chain[4] is EventCamera and _chain[4].camera_type == EventCamera.CameraType.PLAYER and _chain[4].next_event_delay == 0
		for index in range(5, 8):
			valid = valid and _chain[index] is EventProperties and _chain[index].next_event_delay == 0
		if valid: valid = _chain[5].target == _dolores and not _chain[5].visible and _chain[6].target == _squad and not _chain[6].visible and _chain[7].target == _crane and _chain[7].visible
	if not valid:
		_failed = true
		push_error("CoopCave1Intro: authored chain differs from the supported cave1 sequence")
		return
	# Child ready precedes World.ready/NetWorldState's state scan. The latter
	# wraps this callback normally, preserving its original ordering.
	_world.get_node("NetWorldState")._mark_runs_everywhere(event_entered)
	var old: Callable = _chain[7]._callback
	_chain[7].set_callback(func():
		if old.is_valid(): old.call()
		# Event.activate already executed the final original custom_activate.
		# Context is the immutable actual begin, not an early ready-time epoch.
		if not _finish_context.is_empty(): _author_finished(_finish_context)
	)
	_wired = true

func _rebind() -> void:
	# A begun chain can still have original timers in this World. Only actual
	# World replacement may retry it; never attach old timers to a new token.
	if _played_here:
		_failed = true
		_release_control()
		return
	_release_control()
	_nonce = _id()
	_epoch = _id() if _online() and multiplayer.is_server() else ""
	_ready_peers.clear()
	_phase = ""
	_token = ""
	_actor = 0
	_ticket = ""
	_members.clear()
	_reports.clear()
	_waiting.clear()
	_start_waiting.clear()
	_pending = ""
	_wanted = _local_inside and not _disabled
	_reported = null
	_next_hello = 0
	if _wired: _failed = false
	if _disabled and _wired: _apply_completed()

func load_vars(data: Dictionary) -> void:
	super(data)
	_rebind()

func scene_loaded() -> void: _rebind()
func on_checkpoint_restored() -> void: _rebind()

func _apply_completed() -> void:
	# Exact authored SceneCave1 stable terminal, also for a late welcome after
	# its original 0.1s load hook. Do not activate or replay any historical event.
	Util.disable(_squad)
	Util.disable(_dolores)
	Util.enable(_crane)
	_fall._has_played = true

func _world_ready() -> bool:
	if not _wired or not _online() or _disconnected() or not is_instance_valid(_world) or _world != Util.World() or not _world.is_node_ready() or Util.Player() == null: return false
	var saves = _session.get_node("MPSaves")
	var barrier = _session.get_node("SceneBarrier")
	return not saves.saving() and not saves.loading() and not saves._failed_load and saves._local_load_ready and saves._notified_player == Util.Player() and not barrier.is_waiting() and barrier._late_world != null and barrier._late_world.get_ref() == _world

func _blocked() -> bool:
	if not _world_ready() or _failed or _session.is_travel_busy(): return true
	for group in ["CoopInventoryTransactions", "CoopNarrativeSequences"]:
		for service in get_tree().get_nodes_in_group(group):
			if service != self and service.has_method("is_busy") and service.is_busy(): return true
	return false

func _available() -> bool:
	var p = Util.Player()
	if preload("res://scripts/coop/presentation_view.gd").dead_ready(p): return not _blocked()
	return not _blocked() and not get_tree().paused and p != null and not p._dead and not p.is_frozen() and not p.is_reading_messages() and not p._is_inventory_open() and not p.in_inspection() and not p.in_focus() and p.inventory_control.grabbed_item_data == null and p.get_viewport().get_camera_3d() == p.cam

func _party() -> Array:
	var peers: Array = _session.peers_in_scene().duplicate()
	peers.append(1)
	peers.sort()
	return peers

func _inside(peer: int) -> bool:
	var player = Util.Player() if peer == multiplayer.get_unique_id() else _session.get_remote_players().get(peer)
	if player == null: return false
	if player == Util.Player() and (player._dead or not _local_inside): return false
	if player != Util.Player() and player.is_dead(): return false
	var shape = get_node("CollisionShape3D")
	if not shape.shape is BoxShape3D: return false
	var local: Vector3 = shape.to_local(player.global_position + Vector3.UP)
	# Conservative capsule extent; the initiator's actual body_exited is the
	# precise cancellation signal and its prepare checks that local overlap.
	var half: Vector3 = shape.shape.size * 0.5 + Vector3.ONE
	return abs(local.x) <= half.x and abs(local.y) <= half.y and abs(local.z) <= half.z

func _on_body_entered(body: Node3D) -> void:
	if _disconnected(): return
	if not _online(): super(body); return
	if body is Player and not _disabled and not _played_here:
		_local_inside = true
		_wanted = true

func _on_body_exited(body: Node3D) -> void:
	if _disconnected(): return
	if not _online(): super(body); return
	if not body is Player: return
	_local_inside = false
	_wanted = false
	if _pending != "":
		if multiplayer.is_server(): _host_cancel(1, _epoch, _pending)
		else: _session.host_rpc(self, "_cancel_request", [_epoch, _pending])
		_pending = ""

func _send_request() -> void:
	if not _wanted or not _local_inside or _pending != "" or _disabled or _played_here or _failed or _epoch == "" or not _world_ready() or Time.get_ticks_msec() < _next_request: return
	_next_request = Time.get_ticks_msec() + 500
	_pending = _id()
	_pending_deadline = Time.get_ticks_msec() + TIMEOUT
	if multiplayer.is_server(): _host_request(1, _nonce, _epoch, _pending)
	else: _session.host_rpc(self, "_request", [_nonce, _epoch, _pending])

@rpc("any_peer", "call_remote", "reliable")
func _request(nonce: String, epoch: String, ticket: String) -> void:
	if multiplayer.is_server(): _host_request(multiplayer.get_remote_sender_id(), nonce, epoch, ticket)

func _host_request(peer: int, nonce: String, epoch: String, ticket: String) -> void:
	if not _world_ready() or peer not in _party() or ticket.is_empty() or ticket.length() > 100: return
	if epoch != _epoch or (peer != 1 and _ready_peers.get(peer, "") != nonce): _send(peer, "_retry", [nonce, ticket, true]); return
	if _disabled or _played_here or _failed or _phase != "" or not _inside(peer): _send(peer, "_decline", [nonce, ticket]); return
	var members = _party()
	for member in members:
		if member != 1 and not _ready_peers.has(member): _send(peer, "_retry", [nonce, ticket, false]); return
	_publish("_offer", [_epoch, _id(), peer, ticket, members])

@rpc("authority", "call_remote", "reliable")
func _decline(nonce: String, ticket: String) -> void:
	if nonce != _nonce or ticket != _pending: return
	_pending = ""
	_wanted = false

@rpc("authority", "call_remote", "reliable")
func _retry(nonce: String, ticket: String, refresh: bool) -> void:
	if nonce != _nonce or ticket != _pending: return
	_pending = ""
	_wanted = _local_inside and not _disabled
	if refresh and not multiplayer.is_server(): _epoch = ""

@rpc("authority", "call_remote", "reliable")
func _offer(epoch: String, token: String, actor: int, ticket: String, members: Array) -> void:
	if epoch != _epoch or _failed or _disabled or _played_here or _phase != "": return
	_token = token
	_actor = actor
	_ticket = ticket
	_members = members.duplicate()
	_phase = "wait"
	_reports.clear()
	_reported = null
	_deadline = Time.get_ticks_msec() + TIMEOUT
	_next_report = 0
	print("COOP_CAVE1_INTRO waiting ", token, " actor=", actor)

@rpc("any_peer", "call_remote", "reliable")
func _cancel_request(epoch: String, ticket: String) -> void:
	if multiplayer.is_server(): _host_cancel(multiplayer.get_remote_sender_id(), epoch, ticket)

func _host_cancel(peer: int, epoch: String, ticket: String) -> void:
	if epoch == _epoch and peer == _actor and ticket == _ticket and _phase in ["wait", "prepare"]:
		_publish("_cancel", [_epoch, _token])

func _matches(epoch: String, token: String) -> bool:
	return epoch == _epoch and token == _token and _token != "" and not _failed

@rpc("any_peer", "call_remote", "reliable")
func _ready_report(epoch: String, token: String, ready: bool) -> void:
	if multiplayer.is_server(): _host_ready(multiplayer.get_remote_sender_id(), epoch, token, ready)

func _host_ready(peer: int, epoch: String, token: String, ready: bool) -> void:
	if not _matches(epoch, token) or _phase != "wait" or peer not in _members: return
	_reports[peer] = ready
	if _reports.size() != _members.size() or not _reports.values().all(func(value): return value): return
	if _members != _party() or not _inside(_actor): _publish("_cancel", [_epoch, _token]); return
	_waiting = _members.duplicate()
	_publish("_prepare", [_epoch, _token])

@rpc("authority", "call_remote", "reliable")
func _prepare(epoch: String, token: String) -> void:
	if not _matches(epoch, token) or _phase != "wait": return
	var ok = _available() and (_actor != multiplayer.get_unique_id() or (_local_inside and _pending == _ticket))
	_phase = "prepare"
	_deadline = Time.get_ticks_msec() + TIMEOUT
	if ok:
		_freeze_player = weakref(Util.Player())
		Util.Player().freeze()
	if multiplayer.is_server(): _host_prepared(1, epoch, token, ok)
	else: _session.host_rpc(self, "_prepared", [epoch, token, ok])

@rpc("any_peer", "call_remote", "reliable")
func _prepared(epoch: String, token: String, ok: bool) -> void:
	if multiplayer.is_server(): _host_prepared(multiplayer.get_remote_sender_id(), epoch, token, ok)

func _host_prepared(peer: int, epoch: String, token: String, ok: bool) -> void:
	if not _matches(epoch, token) or _phase != "prepare" or peer not in _waiting: return
	if not ok or not _inside(_actor): _publish("_cancel", [epoch, token]); return
	_waiting.erase(peer)
	if _waiting.is_empty():
		_waiting = _members.duplicate()
		_start_waiting = _members.duplicate()
		_publish("_begin", [epoch, token])

@rpc("authority", "call_remote", "reliable")
func _begin(epoch: String, token: String) -> void:
	if not _matches(epoch, token) or _phase != "prepare" or _played_here: return
	var p = Util.Player()
	if p == null: _report_failure(); return
	# A participant can be hit between prepare and this reliable start packet.
	# Run the world chain for every viewer, including dead spectators.
	if not p._dead:
		# A delayed start must not steal a newly opened reader/inspection view.
		if get_tree().paused or p.is_reading_messages() or p._is_inventory_open() or p.in_inspection() or p.in_focus() or p.inventory_control.grabbed_item_data != null: _report_failure(); return
		if p.get_viewport().get_camera_3d() != p.cam or (_actor == multiplayer.get_unique_id() and not _local_inside): _report_failure(); return
	preload("res://scripts/coop/presentation_view.gd").begin(p, self)
	_played_here = true
	_finish_context = {"world": weakref(_world), "epoch": epoch, "token": token}
	_view_player = weakref(p)
	_phase = "play"
	_deadline = Time.get_ticks_msec() + TIMEOUT
	_completion_deadline = Time.get_ticks_msec() + 60000
	print("COOP_CAVE1_INTRO begin ", token)
	event_entered.activate()
	# The original custom camera now rejects movement/input itself. Keep only
	# the short preparation freeze, never add a new twelve-second freeze rule.
	_release_freeze()
	if (not p._dead and p.get_viewport().get_camera_3d() != _camera) or not _fall._has_played: _report_failure(); return
	if multiplayer.is_server(): _host_started(1, epoch, token)
	else: _session.host_rpc(self, "_started", [epoch, token])

@rpc("any_peer", "call_remote", "reliable")
func _started(epoch: String, token: String) -> void:
	if multiplayer.is_server(): _host_started(multiplayer.get_remote_sender_id(), epoch, token)

func _host_started(peer: int, epoch: String, token: String) -> void:
	if _matches(epoch, token): _start_waiting.erase(peer)

func _author_finished(context: Dictionary) -> void:
	if context.world.get_ref() != _world or not _matches(context.epoch, context.token) or _phase != "play": return
	var p = _view_player.get_ref() if _view_player != null else null
	if not _crane.visible or _dolores.visible or _squad.visible: _report_failure(); return
	# Dead viewers return to their spectator after the authored camera chain.
	# World completion does not revive them.
	if p != null and p == Util.Player() and not p._dead and p.get_viewport().get_camera_3d() != p.cam: _report_failure(); return
	preload("res://scripts/coop/presentation_view.gd").end(p, self)
	_disabled = true
	_phase = "done"
	_view_player = null
	print("COOP_CAVE1_INTRO author_end ", context.token)
	if multiplayer.is_server(): _host_done(1, context.epoch, context.token)
	else: _session.host_rpc(self, "_done", [context.epoch, context.token])

@rpc("any_peer", "call_remote", "reliable")
func _done(epoch: String, token: String) -> void:
	if multiplayer.is_server(): _host_done(multiplayer.get_remote_sender_id(), epoch, token)

func _host_done(peer: int, epoch: String, token: String) -> void:
	if not _matches(epoch, token) or _phase not in ["play", "done"] or peer not in _waiting: return
	_waiting.erase(peer)
	if _waiting.is_empty(): _publish("_settled", [epoch, token])

@rpc("authority", "call_remote", "reliable")
func _settled(epoch: String, token: String) -> void:
	if not _matches(epoch, token) or _phase != "done": return
	_clear_operation()
	print("COOP_CAVE1_INTRO settled ", token)

@rpc("authority", "call_remote", "reliable")
func _cancel(epoch: String, token: String) -> void:
	if not _matches(epoch, token) or _phase not in ["wait", "prepare"]: return
	_release_control()
	_clear_operation()
	print("COOP_CAVE1_INTRO canceled_before_start ", token)

func _clear_operation() -> void:
	_phase = ""
	_token = ""
	_actor = 0
	_ticket = ""
	_members.clear()
	_reports.clear()
	_waiting.clear()
	_start_waiting.clear()
	_pending = ""
	_wanted = false

func _release_freeze() -> void:
	var p = _freeze_player.get_ref() if _freeze_player != null else null
	_freeze_player = null
	# Release only this preparation hold in its original World. A note opened
	# after prepare owns its original inspect/uninspect freeze pair instead.
	if not is_instance_valid(_world) or _world != Util.World(): return
	if is_instance_valid(p) and p == Util.Player() and _world.is_ancestor_of(p) and not p._dead and not p.in_inspection(): p.unfreeze()

func _release_control() -> void:
	_release_freeze()
	var p = _view_player.get_ref() if _view_player != null else null
	_view_player = null
	preload("res://scripts/coop/presentation_view.gd").end(p, self)
	if p == null or p != Util.Player() or not p.is_inside_tree() or not is_instance_valid(_camera): return
	if p.get_viewport().get_camera_3d() != _camera: return
	p.cam.make_current()
	p.show_basic_gui()

func _network_tick() -> void:
	var clock_now := Time.get_ticks_msec()
	# Original sequence timers pause with the game. Suspend watchdog time too.
	if get_tree().paused and _clock_at > 0 and _phase in ["prepare", "play", "done"]:
		_deadline += clock_now - _clock_at
		_completion_deadline += clock_now - _clock_at
	_clock_at = clock_now
	if not _online() or _failed: return
	if multiplayer.is_server() and _epoch == "" and _world_ready(): _rebind()
	if not multiplayer.is_server() and _epoch == "" and _world_ready() and Time.get_ticks_msec() >= _next_hello:
		_next_hello = Time.get_ticks_msec() + 500
		_session.host_rpc(self, "_hello", [_nonce])
	_send_request()
	var now = Time.get_ticks_msec()
	if _phase == "wait":
		if multiplayer.is_server() and (_members != _party() or not _inside(_actor) or (_reports.size() < _members.size() and now > _deadline)):
			_publish("_cancel", [_epoch, _token]); return
		if now >= _next_report:
			_next_report = now + 100
			var ready = _available()
			if _reported == null or ready != _reported:
				_reported = ready
				if multiplayer.is_server(): _host_ready(1, _epoch, _token, ready)
				else: _session.host_rpc(self, "_ready_report", [_epoch, _token, ready])
	elif _phase == "prepare" and now > _deadline:
		if multiplayer.is_server(): _publish("_cancel", [_epoch, _token])
		else: _report_failure()
	elif _phase in ["play", "done"]:
		if multiplayer.is_server() and not _start_waiting.is_empty() and now > _deadline: _report_failure()
		elif _completion_deadline > 0 and now > _completion_deadline:
			# Missing actual finish/ACK is recovery, never manufactured completion.
			_report_failure()
	elif _pending != "" and _world_ready() and now > _pending_deadline:
		_pending = ""
		_wanted = false

@rpc("any_peer", "call_remote", "reliable")
func _hello(nonce: String) -> void:
	if not multiplayer.is_server() or not _world_ready() or _phase not in ["", "wait"] or _failed: return
	var peer = multiplayer.get_remote_sender_id()
	if peer not in _party() or nonce.is_empty() or nonce.length() > 100: return
	_send(peer, "_welcome", [nonce, _epoch, _disabled])

@rpc("authority", "call_remote", "reliable")
func _welcome(nonce: String, epoch: String, completed: bool) -> void:
	if nonce != _nonce or not _world_ready() or _failed or _phase != "" or _played_here: return
	_epoch = epoch
	_disabled = completed
	if completed: _apply_completed()
	_session.host_rpc(self, "_hello_ack", [_nonce, _epoch])

@rpc("any_peer", "call_remote", "reliable")
func _hello_ack(nonce: String, epoch: String) -> void:
	if multiplayer.is_server() and epoch == _epoch and _world_ready() and multiplayer.get_remote_sender_id() in _party(): _ready_peers[multiplayer.get_remote_sender_id()] = nonce

func _send(peer: int, method: StringName, args: Array) -> void:
	if peer == multiplayer.get_unique_id(): callv(method, args)
	else: _session.scene_rpc_to(peer, self, method, args)

func _publish(method: StringName, args: Array) -> void:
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
	_release_control()

@rpc("any_peer", "call_remote", "reliable")
func _client_failed(epoch: String) -> void:
	if multiplayer.is_server() and epoch == _epoch and multiplayer.get_remote_sender_id() in _party(): _report_failure()

func _peer_left(peer: int) -> void:
	_ready_peers.erase(peer)
	if not _online() or not multiplayer.is_server() or peer not in _members: return
	if _phase in ["wait", "prepare"]: _publish("_cancel", [_epoch, _token])
	elif _phase in ["play", "done"]: _report_failure()

func _host_lost() -> void:
	_lost_host = true
	if _phase in ["play", "done"]: _failed = true
	_release_control()

func _exit_tree() -> void: _release_control()
