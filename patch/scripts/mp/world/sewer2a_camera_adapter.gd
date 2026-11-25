extends "res://scripts/mp/world/cave1_intro_trigger_mp.gd"
## Exact sewer2a/NPCs/TriggerArea3. Reuse the existing party presentation
## protocol; this file supplies only the authored sewer chain and its endpoint.
const Readiness = preload("res://scripts/coop/world_readiness.gd")
const SEWER_SCENES := ["res://scenes/sewer/sewer2a.tscn", "res://scenes/sewer/sewer2a.scn"]

class ReturnGuard:
	extends Event
	var sequence_owner: Node
	func custom_activate() -> void:
		if is_instance_valid(sequence_owner): sequence_owner._original_return_due()

var _began_online := false
var _walk: AnimationPlayer
var _original_return: EventCamera
var _return_guard: Event
var _offers := {}

func _bind_chain() -> void:
	if _wired: return
	_began_online = _online()
	if _world == null or _world.scene_file_path not in SEWER_SCENES or str(_world.get_path_to(self)) != "NPCs/TriggerArea3":
		_failed = true; return
	_camera = _world.get_node("ViewportContainer/Viewport/Camera3D")
	_walk = get_node("AnimationPlayer")
	var start = event_entered
	var animation = start.next_event if start is EventCamera else null
	var finish = animation.next_event if animation is EventAnimation else null
	var valid: bool = start is EventCamera and start.cam == _camera and start.camera_type == EventCamera.CameraType.CUSTOM_NO_HUD and start.next_event_delay == 0
	valid = valid and animation is EventAnimation and animation.target == _walk and animation.animation == "walk" and animation.action == EventAnimation.Action.PLAY and animation.next_event_delay == 4.0
	valid = valid and finish is EventCamera and finish.camera_type == EventCamera.CameraType.PLAYER and finish.next_event == null
	valid = valid and oneshot and persist and not start.persist and not animation.persist and not finish.persist
	if not valid:
		_failed = true
		push_error("CoopSewerCamera: authored four-second chain differs")
		return
	_original_return = finish
	_chain = [start, animation, finish]
	_wired = true
	if not _began_online: return
	# Leave EventAnimation's original four-second timer intact. Its exact local
	# endpoint checks ownership before the author's return camera can execute.
	var guard = ReturnGuard.new()
	guard.sequence_owner = self
	_return_guard = guard
	_return_guard.name = "CoopReturnGuard"
	_return_guard.persist = false
	add_child(_return_guard)
	animation.next_event = _return_guard
	var sync = _world.get_node("NetWorldState")
	sync._mark_runs_everywhere(start)
	sync._mark_runs_everywhere(finish)

func _world_ready() -> bool:
	return _wired and not _disconnected() and Readiness.ready(_session, _world)

func _apply_completed() -> void:
	if not _began_online or not _wired: return
	# This animation has one authored track: Dolores.position. Restore its
	# terminal pose only, without replaying cameras, audio, triggers or rewards.
	_walk.play("walk")
	_walk.seek(4.0, true)
	_walk.stop(true)

func _on_body_entered(body: Node3D) -> void:
	if _began_online and (not _online() or _disconnected()): return
	super(body)

func _on_body_exited(body: Node3D) -> void:
	if _began_online and (not _online() or _disconnected()): return
	super(body)

@rpc("authority", "call_remote", "reliable")
func _begin(epoch: String, token: String) -> void:
	if not _matches(epoch, token) or _phase != "prepare" or _played_here: return
	if not _world_ready(): _report_failure(); return
	var p = Util.Player()
	if p == null: _report_failure(); return
	# Prepare froze only an idle player. Do not close or steal a late-opened UI.
	if not p._dead:
		if get_tree().paused or p.is_reading_messages() or p._is_inventory_open() or p.in_inspection() or p.in_focus() or p.inventory_control.grabbed_item_data != null: _report_failure(); return
		if p.get_viewport().get_camera_3d() != p.cam or (_actor == multiplayer.get_unique_id() and not _local_inside): _report_failure(); return
	_played_here = true
	_finish_context = {"world": weakref(_world), "epoch": epoch, "token": token}
	_view_player = weakref(p)
	_phase = "play"
	_deadline = Time.get_ticks_msec() + TIMEOUT
	_completion_deadline = Time.get_ticks_msec() + 60000
	event_entered.activate()
	_release_freeze()
	if not p._dead and p.get_viewport().get_camera_3d() != _camera: _report_failure(); return
	if multiplayer.is_server(): _host_started(1, epoch, token)
	else: _session.host_rpc(self, "_started", [epoch, token])
	print("COOP_SEWER_CAMERA begin ", token)

func _original_return_due() -> void:
	# Never associate an old timer with a later token, Player or World instance.
	var context = _finish_context
	if context.is_empty() or context.world.get_ref() != _world or not _matches(context.epoch, context.token) or _phase != "play": return
	if not _world_ready(): _report_failure(); return
	var p = _view_player.get_ref() if _view_player != null else null
	if not is_instance_valid(p) or p != Util.Player(): _report_failure(); return
	if not p._dead and p.get_viewport().get_camera_3d() != _camera: _report_failure(); return
	# EventCamera already skips dead players, preserving their death/rescue view.
	_original_return.activate()
	_author_finished(context)

func _author_finished(context: Dictionary) -> void:
	if context.world.get_ref() != _world or not _matches(context.epoch, context.token) or _phase != "play": return
	var p = _view_player.get_ref() if _view_player != null else null
	if not is_instance_valid(p) or p != Util.Player(): _report_failure(); return
	if not p._dead and p.get_viewport().get_camera_3d() != p.cam: _report_failure(); return
	_disabled = true
	_phase = "done"
	_view_player = null
	print("COOP_SEWER_CAMERA author_end ", context.token)
	if multiplayer.is_server(): _host_done(1, context.epoch, context.token)
	else: _session.host_rpc(self, "_done", [context.epoch, context.token])

func _network_tick() -> void:
	if _began_online and not _online():
		if not _lost_host: _host_lost()
		return
	super()
	if _failed or _phase not in ["play", "done"]: return
	if not is_instance_valid(_world) or _world != Util.World(): _report_failure(); return

func _host_lost() -> void:
	super()
	if _phase in ["prepare", "play", "done"]: _failed = true

func _report_failure() -> void:
	if not _online() or _disconnected():
		_failed = true
		_release_control()
		return
	super()

@rpc("any_peer", "call_remote", "reliable")
func _hello(nonce: String) -> void:
	if not multiplayer.is_server() or not _world_ready() or _phase not in ["", "wait"] or _failed: return
	var peer = multiplayer.get_remote_sender_id()
	if peer not in _party() or nonce.is_empty() or nonce.length() > 100: return
	_offers[peer] = nonce
	_send(peer, "_welcome", [nonce, _epoch, _disabled])

@rpc("any_peer", "call_remote", "reliable")
func _hello_ack(nonce: String, epoch: String) -> void:
	var peer = multiplayer.get_remote_sender_id()
	if not multiplayer.is_server() or epoch != _epoch or epoch == "" or _offers.get(peer, "") != nonce: return
	if peer not in _party(): return
	_ready_peers[peer] = nonce
	_offers.erase(peer)

func _peer_left(peer: int) -> void:
	_offers.erase(peer)
	super(peer)

func _rebind() -> void:
	_offers.clear()
	super()
