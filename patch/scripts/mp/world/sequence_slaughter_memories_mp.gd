extends "res://scripts/sequence/sequence_slaughter_memories.gd"
## Author's sequence, coordinated at its original action / reading boundaries.
## No camera stealing or map-wide teleport: everyone walks into the real room.
## is_busy() must be included in the group save/travel guards.

const Session = preload("res://scripts/mp/session/mp_session.gd")
const VOTE_MS := 60000
const PREPARE_MS := 10000
const OWN_MESSAGE := &"coop_slaughter_sequence"
const QUESTIONS := ["sequence_slaughter_saw_open", "sequence_slaughter_hack_head", "sequence_slaughter_take_apart"]
const NIGHTMARE_SCENE := "res://scenes/slaughterhouse/slaughterhouse4.scn"
const NIGHTMARE_DOOR := "ViewportContainer/Viewport/NavigationRegion3D/DoorNightmare"

var _epoch := 0
var _phase := ""
var _action := -1
var _stable_stage := 0
var _door_closed := false
var _participants: Array = []
var _votes: Dictionary = {}
var _prepared: Dictionary = {}
var _completed: Dictionary = {}
var _deadline := 0
var _voted := false
var _local_done := false
var _own_freeze := false
var _generation := 0
var _request_pending := false
var _label: Label
var _notice_until := 0
var _poll := 0.0
var _before_reveal: Array = []
var _before_reveal_light := true
var _restoring_save := false
var _request_at := 0
var _sync_after := 0
var _needs_snapshot := false
var _snapshot_peers: Dictionary = {}

func _ready() -> void:
	super._ready()
	if not _online():
		return
	add_to_group("CoopNarrativeSequences")
	# This one-shot door is reconstructed with its owning sequence. Otherwise
	# NetWorldState can apply its _has_played midway through a group presentation.
	anim_player.remove_from_group("Persist")
	led.remove_from_group("Persist")
	_build_ui()
	multiplayer.peer_disconnected.connect(_peer_disconnected)
	multiplayer.peer_connected.connect(_peer_connected)
	multiplayer.server_disconnected.connect(_connection_lost)
	_session().peer_entered_scene.connect(_peer_entered)
	_sync_after = Time.get_ticks_msec() + 750
	_needs_snapshot = not multiplayer.is_server()

func _session() -> Node:
	return Session.current()

func _online() -> bool:
	var session: Node = _session()
	return is_instance_valid(session) and session.is_online()

func mp_syncs_itself() -> void:
	pass

func is_busy() -> bool:
	return _phase != "" or _request_pending

func _release_shut_out_player() -> void:
	if not _online():
		super._release_shut_out_player()

func _physics_process(delta: float) -> void:
	if not _online():
		super._physics_process(delta)
	else:
		set_physics_process(false)

func _update_interact_target() -> void:
	if not _online():
		super._update_interact_target()
		return
	# An open room remains interactable, so a cancelled readiness check is retryable.
	interact_target.collision_layer = _interact_layer if not is_busy() else 0

func _process(delta: float) -> void:
	if not _online():
		super._process(delta)
		return
	_update_interact_target()
	var viewer = Util.Player()
	if _phase in ["closing","action","reading","reveal"] and viewer != null and viewer._dead and preload("res://scripts/coop/presentation_view.gd").active(viewer):
		viewer.cam.global_position = global_position + global_basis * Vector3(0,viewer.STANDING_EYE_HEIGHT,2.5)
		viewer.cam.look_at(pig_carcass_open.global_position + Vector3.UP*.6,Vector3.UP)
	if _request_pending and Time.get_ticks_msec() - _request_at > PREPARE_MS:
		_request_pending = false
		_notice("timeout")
	if _phase == "reading" and not _local_done and _stage == _action + 1:
		var player: Node = Util.Player()
		if is_instance_valid(player) and not player.is_reading_messages() and player.hud.message_queue.is_empty():
			_report_complete()
	_poll += delta
	if _poll < 0.15:
		return
	_poll = 0.0
	_flush_snapshots()
	if multiplayer.is_server() and _phase != "":
		if _party_blocked():
			_host_cancel("changed")
		elif _phase in ["voting", "preparing"] and Time.get_ticks_msec() >= _deadline:
			_host_cancel("timeout")
		elif _phase == "voting":
			_maybe_prepare()
	if _phase == "" and _notice_until > 0 and Time.get_ticks_msec() >= _notice_until:
		_label.hide()
		_notice_until = 0
	elif _phase != "":
		_update_ui()

func emit(input: String) -> void:
	if not _online():
		super.emit(input)
		return
	match input:
		"room_entered":
			if not _has_finished_nightmare and _stable_stage < 3 and not _door_closed and not is_busy():
				_request_action(-1)
		"room_exited":
			if _phase == "voting" and _voted and not _inside(Util.Player()):
				vote(false)
		"interact":
			if is_busy():
				return
			if _has_finished_nightmare or _stable_stage >= 3:
				super.emit(input)
			elif not _door_closed:
				_request_action(-1)
			else:
				super.emit(input)
		"next_stage":
			# Original final-text callback is never allowed to launch the reveal.
			if _phase == "reading":
				return
			if not is_busy() and _stable_stage < 3:
				_request_action(_stable_stage)
		"nightmare_exit":
			_request_flag("finished")
		"place_flower":
			if _has_finished_nightmare and not _has_placed_flower and Util.Player().has_item("flower_brooch"):
				_request_flag("flower")

func _inside(actor: Node3D) -> bool:
	if not is_instance_valid(actor):
		return false
	var pos := to_local(actor.global_position)
	# Room-space bounds, not the trigger's tiny doorway volume. Feet must clear
	# the rotating door; no forced relocation is required even with four players.
	return absf(pos.x) <= 1.35 and pos.z >= DOORWAY_TELEPORT_DEPTH and pos.z <= 3.1 and pos.y >= -0.5 and pos.y <= 1.5

func _actor(peer: int) -> Node3D:
	if peer == multiplayer.get_unique_id():
		return Util.Player()
	return _session().get_remote_players().get(peer)

func _party() -> Array:
	var peers: Array = _session().peers_in_scene().duplicate()
	peers.append(multiplayer.get_unique_id())
	peers.sort()
	return peers

func _party_blocked() -> bool:
	if _session().peers_in_scene().size() != multiplayer.get_peers().size():
		return true
	var travel: Node = _session().get_node_or_null("TravelCoordinator")
	if travel != null and travel.is_busy():
		return true
	if bool(_session().get("_group_reloading")):
		return true
	var rescue: Node = _session().get_node_or_null("RescueCoordinator")
	if rescue != null and rescue.is_busy():
		return true
	var saves: Node = _session().get_node_or_null("MPSaves")
	if saves != null and saves.saving():
		return true
	for peer in _party():
		var actor: Node = _actor(peer)
		if not is_instance_valid(actor):
			return true
	return false

func _local_available() -> bool:
	var player: Node = Util.Player()
	if is_instance_valid(player) and player._dead: return preload("res://scripts/coop/presentation_view.gd").dead_ready(player,self)
	return is_instance_valid(player) and _inside(player) \
		and not player.is_reading_messages() and not player.is_frozen() and not player._is_inventory_open() and not player.in_focus()

func _request_action(action: int) -> void:
	_request_pending = true
	_request_at = Time.get_ticks_msec()
	if multiplayer.is_server():
		_host_request(multiplayer.get_unique_id(), action)
	else:
		_request.rpc_id(1, action)

@rpc("any_peer", "call_remote", "reliable")
func _request(action: int) -> void:
	if multiplayer.is_server():
		_host_request(multiplayer.get_remote_sender_id(), action)

func _host_request(peer: int, action: int) -> void:
	if _phase != "" or _has_finished_nightmare or _stable_stage >= 3 or _party_blocked() \
		or peer not in _party() or not preload("res://scripts/coop/presentation_view.gd").living_actor(_session(),peer) or not _near_room(_actor(peer)) or (action != -1 and action != _stable_stage):
		if peer == multiplayer.get_unique_id():
			_request_pending = false
		else:
			_request_rejected.rpc_id(peer)
		return
	if action >= 0 and not _door_closed:
		action = -1
	_epoch += 1
	_votes.clear()
	_prepared.clear()
	_completed.clear()
	_participants = _party()
	_broadcast("_offer", [_epoch, action, _stable_stage, _participants])

func _near_room(actor: Node3D) -> bool:
	return is_instance_valid(actor) and global_position.distance_to(actor.global_position) < 7.0

@rpc("authority", "call_remote", "reliable")
func _request_rejected() -> void:
	_request_pending = false
	_notice("changed")

@rpc("authority", "call_remote", "reliable")
func _offer(epoch: int, action: int, stage: int, participants: Array) -> void:
	if epoch < _epoch:
		return
	_epoch = epoch
	_needs_snapshot = false
	_action = action
	_stage = stage
	_stable_stage = stage
	_participants = participants.duplicate()
	_phase = "voting"
	_deadline = Time.get_ticks_msec() + VOTE_MS
	_voted = false
	_request_pending = false
	_update_ui()

func vote(agree: bool) -> void:
	if _phase != "voting":
		return
	if agree and not _local_available():
		_notice("gather")
		return
	_voted = agree
	if multiplayer.is_server():
		_host_vote(multiplayer.get_unique_id(), _epoch, agree)
	else:
		_vote.rpc_id(1, _epoch, agree)

@rpc("any_peer", "call_remote", "reliable")
func _vote(epoch: int, agree: bool) -> void:
	if multiplayer.is_server():
		_host_vote(multiplayer.get_remote_sender_id(), epoch, agree)

func _host_vote(peer: int, epoch: int, agree: bool) -> void:
	if epoch != _epoch or _phase != "voting" or peer not in _participants:
		return
	if not agree:
		_host_cancel("declined")
		return
	# Reliable consent may arrive before the next position sample. Keep it
	# only for this offer. _maybe_prepare still requires everyone inside,
	# and every participant checks their own position again in _prepare.
	_votes[peer] = true
	_maybe_prepare()

func _maybe_prepare() -> void:
	if _phase != "voting" or _party_blocked():
		return
	for peer in _participants:
		if not _votes.has(peer) or (not preload("res://scripts/coop/presentation_view.gd").peer_dead(_session(),peer) and not _inside(_actor(peer))):
			return
	_broadcast("_prepare", [_epoch])

@rpc("authority", "call_remote", "reliable")
func _prepare(epoch: int) -> void:
	if epoch != _epoch or _phase != "voting":
		return
	_phase = "preparing"
	_deadline = Time.get_ticks_msec() + PREPARE_MS
	var valid := _local_available()
	if valid:
		Util.Player().freeze()
		_own_freeze = true
	if multiplayer.is_server():
		_host_prepared(multiplayer.get_unique_id(), epoch, valid)
	else:
		_prepared_report.rpc_id(1, epoch, valid)

@rpc("any_peer", "call_remote", "reliable")
func _prepared_report(epoch: int, valid: bool) -> void:
	if multiplayer.is_server():
		_host_prepared(multiplayer.get_remote_sender_id(), epoch, valid)

func _host_prepared(peer: int, epoch: int, valid: bool) -> void:
	if epoch != _epoch or _phase != "preparing" or peer not in _participants:
		return
	if not valid:
		_host_cancel("changed")
		return
	_prepared[peer] = true
	for id in _participants:
		if not _prepared.has(id):
			return
	if _party_blocked():
		_host_cancel("changed")
		return
	_broadcast("_commit", [_epoch, _action, _stable_stage])

@rpc("authority", "call_remote", "reliable")
func _commit(epoch: int, action: int, stage: int) -> void:
	if epoch != _epoch or _phase != "preparing":
		return
	preload("res://scripts/coop/presentation_view.gd").begin(Util.Player(),self)
	_generation += 1
	_local_done = false
	_stage = stage
	_action = action
	if action == -1:
		_phase = "closing"
		_door_closed = true
		anim_player._has_played = true
		anim_player.play("close_door")
		_after_close(_generation)
	else:
		_phase = "action"
		_run_action(_generation, action)

func _after_close(generation: int) -> void:
	await get_tree().create_timer(0.6, false).timeout
	if generation != _generation:
		return
	_release_freeze()
	_report_complete()

func _run_action(generation: int, action: int) -> void:
	Util.screen_fade_in()
	Util.play_sound(sound_draw)
	await get_tree().create_timer(1.6, false).timeout
	if generation != _generation:
		return
	var lines: Array[String] = []
	match action:
		0:
			lines = [tr("sequence_slaughter_sawed_open")]
			pig_carcass_open.show()
			pig_carcass.hide()
		1:
			lines = [tr("sequence_slaughter_sawed_head")]
			pig_head.hide()
		2:
			lines = [tr("sequence_slaughter_piece_by_piece"), tr("sequence_slaughter_hack_apart"), tr("sequence_slaughter_dismembered")]
	# Each client advances their own real HUD. No replicated choice callback.
	Util.multiple_messages(lines)
	var queue: Array = Util.Player().hud.message_queue
	if not queue.is_empty():
		queue.back().set_meta(OWN_MESSAGE, get_instance_id())
	_stage = action + 1
	_phase = "reading"
	Util.screen_fade_out()
	_release_freeze()

func _report_complete() -> void:
	if _local_done:
		return
	_local_done = true
	if multiplayer.is_server():
		_host_complete(multiplayer.get_unique_id(), _epoch)
	else:
		_complete_report.rpc_id(1, _epoch)

@rpc("any_peer", "call_remote", "reliable")
func _complete_report(epoch: int) -> void:
	if multiplayer.is_server():
		_host_complete(multiplayer.get_remote_sender_id(), epoch)

func _host_complete(peer: int, epoch: int) -> void:
	if epoch != _epoch or _phase not in ["closing", "reading", "reveal"] or peer not in _participants:
		return
	_completed[peer] = true
	for id in _participants:
		if not _completed.has(id):
			return
	if _phase == "reading" and _action == 2:
		_completed.clear()
		_broadcast("_reveal", [_epoch])
	else:
		var stage: int = 3 if _phase == "reveal" else (_action + 1 if _action >= 0 else _stable_stage)
		_broadcast("_settled", [_epoch, stage])

@rpc("authority", "call_remote", "reliable")
func _reveal(epoch: int) -> void:
	if epoch != _epoch or _phase != "reading":
		return
	_phase = "reveal"
	_local_done = false
	_capture_reveal_state()
	_run_reveal(_generation)

func _run_reveal(generation: int) -> void:
	# Original timings and light/body changes, with cancellation-safe awaits.
	for delay: float in [0.2, 0.1, 0.2, 0.2, 0.15, 0.1, 0.1]:
		await get_tree().create_timer(delay, false).timeout
		if generation != _generation:
			return
		match _reveal_step:
			0, 1: led.toggle()
			2, 4: girl_dismembered.show(); pig_carcass_open.hide()
			3, 5: girl_dismembered.hide(); pig_carcass_open.show()
			6:
				Util.enable(girl_dismembered)
				pig_carcass_open.hide()
				disable_butchers()
				Util.disable(fans)
				Util.enable(fans_nightmare)
		_reveal_step += 1
	await get_tree().create_timer(5.0, false).timeout
	if generation != _generation:
		return
	anim_player.play_backwards("close_door")
	await get_tree().create_timer(0.55, false).timeout
	if generation == _generation:
		_report_complete()

var _reveal_step := 0

@rpc("authority", "call_remote", "reliable")
func _settled(epoch: int, stage: int) -> void:
	if epoch != _epoch:
		return
	preload("res://scripts/coop/presentation_view.gd").end(Util.Player(),self)
	_stable_stage = stage
	_stage = stage
	_phase = ""
	_request_pending = false
	if stage == 3:
		_before_reveal.clear()
		_door_closed = false
		door_nightmare.destination_scene = NIGHTMARE_SCENE
		door_nightmare.destination_scene_door_path = NIGHTMARE_DOOR
	_label.hide()
	_release_freeze()

func _host_cancel(reason: String) -> void:
	_broadcast("_cancel", [_epoch, reason, _stable_stage])

@rpc("authority", "call_remote", "reliable")
func _cancel(epoch: int, reason: String, stage: int) -> void:
	if epoch != _epoch:
		return
	preload("res://scripts/coop/presentation_view.gd").end(Util.Player(),self)
	_generation += 1
	_clear_owned_messages()
	_release_freeze()
	Util.screen_fade_out()
	_stage = stage
	_stable_stage = stage
	_phase = ""
	_request_pending = false
	_reveal_step = 0
	_door_closed = false
	_rebuild()
	_notice(reason)

func _release_freeze() -> void:
	if _own_freeze:
		var player: Node = Util.Player()
		if is_instance_valid(player):
			player.unfreeze()
		_own_freeze = false

func _clear_owned_messages() -> void:
	var player: Node = Util.Player()
	if not is_instance_valid(player):
		return
	var hud: Node = player.hud
	for message in hud.message_queue.duplicate():
		if message.get_meta(OWN_MESSAGE, 0) == get_instance_id():
			hud.message_queue.erase(message)
	if hud.current_message != null and hud.current_message.get_meta(OWN_MESSAGE, 0) == get_instance_id():
		# End the actual HUD normally, but never execute an obsolete callback.
		hud._event_message_end = null
		hud._choice_events.clear()
		hud.end_multiple_messages()

func _connection_lost() -> void:
	_cancel(_epoch, "changed", _stable_stage)

func _peer_connected(_peer: int) -> void:
	if multiplayer.is_server() and is_busy():
		_host_cancel("changed")

func _peer_disconnected(peer: int) -> void:
	if not multiplayer.is_server() or not is_busy():
		return
	# A smaller party must explicitly reconfirm; a disconnect is never a yes.
	if peer in _participants:
		_host_cancel("changed")

func _peer_entered(peer: int) -> void:
	if not multiplayer.is_server():
		return
	# Scene IDs may still match while a same-scene checkpoint is reloading.
	# Do not send RPCs to scene nodes until the group loading barrier released.
	_snapshot_peers[peer] = true
	_sync_after = Time.get_ticks_msec() + 750

func _sync_ready() -> bool:
	if Time.get_ticks_msec() < _sync_after or bool(_session().get("_group_reloading")):
		return false
	var saves: Node = _session().get_node_or_null("MPSaves")
	if saves != null and (saves.loading() or saves.saving()):
		return false
	var barrier: Node = _session().get_node_or_null("SceneBarrier")
	return barrier == null or not barrier.is_waiting()

func _flush_snapshots() -> void:
	if not _sync_ready():
		return
	if not multiplayer.is_server():
		if _needs_snapshot:
			_request_snapshot()
			_sync_after = Time.get_ticks_msec() + 2000
		return
	if _snapshot_peers.is_empty():
		return
	if is_busy():
		_host_cancel("changed")
	_snapshot_peers.clear()
	if _stable_stage < 3 and not _has_finished_nightmare:
		_door_closed = false
	_broadcast("_snapshot", [_snapshot_data()])

func _request_snapshot() -> void:
	if _online() and not multiplayer.is_server():
		_snapshot_request.rpc_id(1)

@rpc("any_peer", "call_remote", "reliable")
func _snapshot_request() -> void:
	if multiplayer.is_server() and _sync_ready() and not is_busy() and multiplayer.get_remote_sender_id() in _session().peers_in_scene():
		_snapshot.rpc_id(multiplayer.get_remote_sender_id(), _snapshot_data())

func _snapshot_data() -> Dictionary:
	return {"epoch": _epoch, "stage": _stable_stage, "finished": _has_finished_nightmare,
		"flower": _has_placed_flower, "door_closed": _door_closed}

@rpc("authority", "call_remote", "reliable")
func _snapshot(data: Dictionary) -> void:
	if int(data.get("epoch", 0)) < _epoch:
		return
	_epoch = int(data.get("epoch", 0))
	_needs_snapshot = false
	_stable_stage = clampi(int(data.get("stage", 0)), 0, 3)
	_stage = _stable_stage
	_has_finished_nightmare = bool(data.get("finished", false))
	_has_placed_flower = bool(data.get("flower", false))
	_door_closed = bool(data.get("door_closed", false))
	_rebuild()

func _rebuild() -> void:
	if not is_node_ready():
		return
	_reveal_step = 0
	if _has_finished_nightmare:
		state_after_nightmare()
		if _restoring_save:
			door_nightmare.is_locked = true
		door_tomb_anim.play("RESET")
	else:
		pig_carcass.visible = _stable_stage == 0
		pig_carcass_open.visible = _stable_stage in [1, 2]
		# The author initially hides the detached head; do not invent a new prop.
		pig_head.hide()
		if _stable_stage >= 3:
			Util.enable(girl_dismembered)
			disable_butchers()
			Util.disable(fans)
			Util.enable(fans_nightmare)
			door_nightmare.destination_scene = NIGHTMARE_SCENE
			door_nightmare.destination_scene_door_path = NIGHTMARE_DOOR
			_door_closed = false
		else:
			Util.disable(girl_dismembered)
			Util.enable(fans)
			Util.disable(fans_nightmare)
			_restore_reveal_state()
		anim_player._has_played = _door_closed
		anim_player.play("close_door" if _door_closed else "RESET")
		anim_player.advance(0.5 if _door_closed else 0.001)
	flower.visible = _has_placed_flower
	_update_interact_target()

func _capture_reveal_state() -> void:
	_before_reveal.clear()
	_before_reveal_light = led.is_on()
	var affected: Array = butchers.duplicate()
	affected.append_array([fans, fans_nightmare, girl_dismembered])
	for actor: Node3D in affected:
		if is_instance_valid(actor):
			_before_reveal.append({"ref": weakref(actor), "visible": actor.visible, "mode": actor.process_mode,
				"process": actor.is_processing(), "physics": actor.is_physics_processing(), "input": actor.is_processing_input()})

func _restore_reveal_state() -> void:
	# Restore only nodes actually changed by this interrupted reveal. Health,
	# death flags and inventories are never reconstructed from a story phase.
	if _before_reveal.is_empty():
		return
	for saved: Dictionary in _before_reveal:
		var actor: Node3D = saved.ref.get_ref()
		if is_instance_valid(actor):
			actor.visible = saved.visible
			actor.process_mode = saved.mode
			actor.set_process(saved.process)
			actor.set_physics_process(saved.physics)
			actor.set_process_input(saved.input)
	led._is_on = _before_reveal_light
	led.set_state(true)
	_before_reveal.clear()

func _request_flag(flag: String) -> void:
	if multiplayer.is_server():
		_host_flag(multiplayer.get_unique_id(), flag)
	else:
		_flag_request.rpc_id(1, flag)

@rpc("any_peer", "call_remote", "reliable")
func _flag_request(flag: String) -> void:
	if multiplayer.is_server():
		_host_flag(multiplayer.get_remote_sender_id(), flag)

func _host_flag(peer: int, flag: String) -> void:
	if peer not in _party() or is_busy():
		return
	if flag == "finished" and _stable_stage >= 3:
		_has_finished_nightmare = true
	elif flag == "flower" and _has_finished_nightmare and not _has_placed_flower and _near_room(_actor(peer)):
		_has_placed_flower = true
	else:
		return
	_broadcast("_snapshot", [_snapshot_data()])
	if flag == "flower":
		if peer == multiplayer.get_unique_id():
			_flower_message()
		else:
			_flower_message.rpc_id(peer)

@rpc("authority", "call_remote", "reliable")
func _flower_message() -> void:
	Util.multiple_messages([tr("sequence_slaughter_flower_placed")])

func save_vars(data) -> void:
	super.save_vars(data)
	if _online():
		# Interrupted action/reveal rewinds to a complete, replayable boundary.
		data["_stage"] = _stable_stage
		data["_coop_slaughter"] = {"version": 1, "stage": _stable_stage, "door_closed": _door_closed and not is_busy(), "led_on": _before_reveal_light if not _before_reveal.is_empty() else led.is_on()}

func load_vars(data) -> void:
	if not _online():
		super.load_vars(data)
		return
	preload("res://scripts/coop/presentation_view.gd").end(Util.Player(),self)
	_generation += 1
	_clear_owned_messages()
	_release_freeze()
	_phase = ""
	_request_pending = false
	_stage = clampi(int(data.get("_stage", 0)), 0, 3)
	_stable_stage = _stage
	_has_finished_nightmare = bool(data.get("_has_finished_nightmare", false))
	_has_placed_flower = bool(data.get("_has_placed_flower", false))
	# Always reopen an incomplete room on load: spawn positions may be outside.
	_door_closed = false
	# Retain the author's inventory/global-cache completion inference.
	_restoring_save = true
	var extra: Dictionary = data.get("_coop_slaughter", {})
	led._is_on = bool(extra.get("led_on", true))
	led.set_state(true)
	super.load_vars(data)
	_finish_restore.call_deferred()

func _finish_restore() -> void:
	_rebuild()
	_restoring_save = false

func _broadcast(method: String, args: Array) -> void:
	_session().scene_rpc(self, StringName(method), args)
	callv(method, args)

func _input(event: InputEvent) -> void:
	if _phase != "voting" or not event is InputEventKey or not event.pressed or event.echo:
		return
	if event.keycode == KEY_F6:
		get_viewport().set_input_as_handled()
		vote(true)
	elif event.keycode == KEY_F7:
		get_viewport().set_input_as_handled()
		vote(false)

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 96
	add_child(layer)
	_label = Label.new()
	_label.position = Vector2(24, 120)
	_label.add_theme_color_override("font_shadow_color", Color.BLACK)
	_label.add_theme_constant_override("shadow_offset_x", 2)
	_label.add_theme_constant_override("shadow_offset_y", 2)
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Microsoft YaHei", "Segoe UI"])
	_label.add_theme_font_override("font", font)
	_label.add_theme_font_size_override("font_size", 19)
	layer.add_child(_label)
	_label.hide()

func _chinese() -> bool:
	return TranslationServer.get_locale().begins_with("zh")

func _update_ui() -> void:
	if not is_instance_valid(_label):
		return
	_label.show()
	if _phase == "voting":
		var heading: String = ("请全员走入房间，离开门扇。" if _chinese() else "Gather inside the room, clear of the door.") if _action == -1 else tr(QUESTIONS[_action])
		_label.text = heading + "\n" + (("你已准备。F7 取消；等待队友。" if _chinese() else "Ready. F7: cancel; waiting for teammates.") if _voted else ("F6 准备 · F7 取消（不会替你选择剧情选项）" if _chinese() else "F6: ready · F7: cancel"))
	elif _phase == "reading":
		_label.text = "等待每个人读完，再继续。" if _chinese() else "Waiting for everyone to finish reading."
	else:
		_label.text = "正在一起经历此段剧情。" if _chinese() else "Experiencing this sequence together."

func _notice(reason: String) -> void:
	if not is_instance_valid(_label):
		return
	var zh := {"changed": "队伍状态变化，已回到本段开始。集合后重新互动。", "timeout": "准备超时，已取消。可重新互动。", "declined": "队友取消。准备好后可重新互动。", "gather": "请先进入房间、离开门扇并关闭当前对话/物品栏。"}
	var en := {"changed": "Party state changed. This segment was reset; regroup and interact again.", "timeout": "Readiness timed out. Interact to retry.", "declined": "A teammate cancelled. Interact when ready.", "gather": "Enter the room, clear the doorway, and finish dialogue / inventory first."}
	_label.text = str((zh if _chinese() else en).get(reason, reason))
	_label.show()
	_notice_until = Time.get_ticks_msec() + 5000
