extends "res://scripts/sequence/sequence_chapel.gd"
## World-owned two-phase presentation. Joy's original personal dialogue stays local.
const Readiness = preload("res://scripts/coop/world_readiness.gd")
var _session: Node
var _world: Node
var _epoch := ""
var _nonce := ""
var _token := ""
var _kind := ""
var _phase := ""
var _members: Array = []
var _acks := {}
var _ready_peers := {}
var _hello_nonces := {}
var _failed := false
var _lost := false
var _hello_at := 0
var _deadline := 0
var _held: WeakRef
var _label: Label

func _ready() -> void:
	super()
	_session = get_node_or_null("/root/MPSession")
	_world = get_parent()
	while _world != null and not _world is Scene: _world = _world.get_parent()
	_nonce = str(Time.get_ticks_usec()) + str(randi())
	_epoch = _nonce if _online() and multiplayer.is_server() else ""
	add_to_group("CoopInventoryTransactions")
	process_mode = Node.PROCESS_MODE_ALWAYS
	multiplayer.server_disconnected.connect(func(): _lost = true; _recover(_epoch))
	multiplayer.peer_disconnected.connect(_left)
	anim_player.animation_finished.connect(_animation_finished)
	var layer = CanvasLayer.new()
	layer.layer = 95
	add_child(layer)
	_label = Label.new()
	_label.position = Vector2(24, 120)
	_label.add_theme_font_size_override("font_size", 20)
	layer.add_child(_label)
	_stable.call_deferred()

func _online() -> bool: return is_instance_valid(_session) and _session.is_online()
func mp_syncs_itself() -> bool: return true
func is_busy() -> bool: return _failed or _phase != ""
func requires_checkpoint() -> bool: return _failed
func has_active_transactions() -> bool: return not _failed and _phase != ""
func can_restore_checkpoint() -> bool: return _failed or _phase == ""
func _party() -> Array:
	var a = _session.peers_in_scene().duplicate()
	a.append(1)
	a.sort()
	return a
func _ready_world() -> bool:
	return not _lost and not _failed and Readiness.ready(_session, _world)
func _available(kind: String) -> bool:
	if not _ready_world() or get_tree().paused or Readiness.blocked_by_other(_world, self) or _session.is_travel_busy(): return false
	var p = Util.Player()
	if p != null and p._dead:
		if not preload("res://scripts/coop/presentation_view.gd").dead_ready(p,self): return false
	elif p == null or p.is_frozen() or p.is_reading_messages() or p.in_focus() or p.in_inspection() or p._is_inventory_open() or p.inventory_control.grabbed_item_data != null: return false
	if kind == "begin_trial": return not _in_trial and not _sentenced and is_ready_for_trial()
	return kind == "begin_sentence" and _in_trial and not _sentenced and (p._dead or _on_platform())
func _on_platform() -> bool:
	var p = Util.Player()
	var body = _world.get_node("ViewportContainer/Viewport/NavigationRegion3D/venue1_base/StaticBody3D")
	var ray = PhysicsRayQueryParameters3D.create(p.global_position + Vector3.UP * 0.25, p.global_position - Vector3.UP * 0.7, 32771)
	ray.exclude = [p.get_rid()]
	var hit = p.get_world_3d().direct_space_state.intersect_ray(ray)
	return not hit.is_empty() and hit.collider == body

func emit(s: String) -> void:
	if not _online():
		if not _lost: super(s)
		return
	if s not in ["begin_trial", "begin_sentence"]: return
	_request_local.call_deferred(s)
func _request_local(kind: String) -> void:
	if _epoch == "" or _phase != "" or not _available(kind): return
	if multiplayer.is_server(): _host_request(1, _nonce, _epoch, kind)
	else: _session.host_rpc(self, "_request", [_nonce, _epoch, kind])
@rpc("any_peer", "call_remote", "reliable")
func _request(nonce: String, epoch: String, kind: String) -> void:
	if multiplayer.is_server(): _host_request(multiplayer.get_remote_sender_id(), nonce, epoch, kind)
func _host_request(peer: int, nonce: String, epoch: String, kind: String) -> void:
	if epoch != _epoch or _phase != "" or not _available(kind) or peer not in _party(): return
	if not preload("res://scripts/coop/presentation_view.gd").living_actor(_session,peer): return
	if peer != 1 and _ready_peers.get(peer, "") != nonce: return
	for member in _party():
		if member != 1 and not _ready_peers.has(member): return
	_publish("_offer", [_epoch, str(Time.get_ticks_usec()), kind, _party()])
@rpc("authority", "call_remote", "reliable")
func _offer(epoch: String, token: String, kind: String, members: Array) -> void:
	if epoch != _epoch or _phase != "" or _failed: return
	_token = token
	_kind = kind
	_members = members
	_phase = "vote"
	_acks.clear()
	_deadline = Time.get_ticks_msec() + 45000
	_label.text = "礼拜堂：全队按 F6 同意继续，F7 取消。" if TranslationServer.get_locale().begins_with("zh") else "Chapel: F6 to agree, F7 to cancel."
func _input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo or _phase != "vote": return
	if event.keycode not in [KEY_F6, KEY_F7]: return
	var agree = event.keycode == KEY_F6
	if agree and not _available(_kind): return
	if multiplayer.is_server(): _host_vote(1, _epoch, _token, agree)
	else: _session.host_rpc(self, "_vote", [_epoch, _token, agree])
	get_viewport().set_input_as_handled()
@rpc("any_peer", "call_remote", "reliable")
func _vote(epoch: String, token: String, agree: bool) -> void:
	if multiplayer.is_server(): _host_vote(multiplayer.get_remote_sender_id(), epoch, token, agree)
func _matches(epoch: String, token: String) -> bool: return epoch == _epoch and token == _token and token != "" and not _failed
func _host_vote(peer: int, epoch: String, token: String, agree: bool) -> void:
	if not _matches(epoch, token) or _phase != "vote" or peer not in _members: return
	if not agree or _party() != _members: _publish("_cancel", [epoch, token]); return
	_acks[peer] = true
	if _acks.size() == _members.size(): _publish("_prepare", [epoch, token])
@rpc("authority", "call_remote", "reliable")
func _prepare(epoch: String, token: String) -> void:
	if not _matches(epoch, token) or _phase != "vote": return
	var ok = _available(_kind)
	_phase = "prepare"
	_acks.clear()
	_deadline = Time.get_ticks_msec() + 10000
	if ok:
		_held = weakref(Util.Player())
		Util.Player().freeze()
	if multiplayer.is_server(): _host_prepared(1, epoch, token, ok)
	else: _session.host_rpc(self, "_prepared", [epoch, token, ok])
@rpc("any_peer", "call_remote", "reliable")
func _prepared(epoch: String, token: String, ok: bool) -> void:
	if multiplayer.is_server(): _host_prepared(multiplayer.get_remote_sender_id(), epoch, token, ok)
func _host_prepared(peer: int, epoch: String, token: String, ok: bool) -> void:
	if not _matches(epoch, token) or _phase != "prepare" or peer not in _members: return
	if not ok or _party() != _members: _publish("_cancel", [epoch, token]); return
	_acks[peer] = true
	if _acks.size() == _members.size(): _publish("_begin", [epoch, token])
@rpc("authority", "call_remote", "reliable")
func _begin(epoch: String, token: String) -> void:
	if not _matches(epoch, token) or _phase != "prepare": return
	var p = Util.Player()
	if p == null or get_tree().paused or (p._dead and not preload("res://scripts/coop/presentation_view.gd").dead_ready(p,self)) or (not p._dead and (p.is_reading_messages() or p.in_focus() or p.in_inspection() or p._is_inventory_open() or p.inventory_control.grabbed_item_data != null or (_kind == "begin_sentence" and not _on_platform()))):
		if multiplayer.is_server(): _publish("_recover", [epoch])
		else:
			_recover(epoch)
			_session.host_rpc(self, "_client_failed", [epoch, token])
		return
	_phase = "play"
	_acks.clear()
	_label.text = ""
	preload("res://scripts/coop/presentation_view.gd").begin(p,self)
	super.emit(_kind)
	if _kind == "begin_sentence": _release()
func author_trial_context() -> Dictionary:
	return {"world": weakref(_world), "epoch": _epoch, "token": _token} if _online() else {}
func author_trial_arrived(context: Dictionary) -> void:
	if not context.is_empty() and context.world.get_ref() == _world and _matches(context.epoch, context.token) and _phase == "play" and _kind == "begin_trial": _local_done()
@rpc("any_peer", "call_remote", "reliable")
func _client_failed(epoch: String, token: String) -> void:
	if multiplayer.is_server() and _matches(epoch, token) and multiplayer.get_remote_sender_id() in _members: _publish("_recover", [epoch])
func _animation_finished(anim: StringName) -> void:
	if _online() and anim == "descent" and _phase == "play" and _kind == "begin_sentence": _local_done()
func _local_done() -> void:
	_release()
	_phase = "done"
	if multiplayer.is_server(): _host_done(1, _epoch, _token)
	else: _session.host_rpc(self, "_done", [_epoch, _token])
@rpc("any_peer", "call_remote", "reliable")
func _done(epoch: String, token: String) -> void:
	if multiplayer.is_server(): _host_done(multiplayer.get_remote_sender_id(), epoch, token)
func _host_done(peer: int, epoch: String, token: String) -> void:
	if not _matches(epoch, token) or _phase not in ["play", "done"] or peer not in _members: return
	_acks[peer] = true
	if _acks.size() == _members.size(): _publish("_settled", [epoch, token])
@rpc("authority", "call_remote", "reliable")
func _settled(epoch: String, token: String) -> void:
	if _matches(epoch, token) and _phase == "done": _clear()
@rpc("authority", "call_remote", "reliable")
func _cancel(epoch: String, token: String) -> void:
	if _matches(epoch, token) and _phase in ["vote", "prepare"]: _release(); _clear()
func _clear() -> void:
	preload("res://scripts/coop/presentation_view.gd").end(Util.Player(),self)
	_phase = ""
	_token = ""
	_acks.clear()
	_members.clear()
	_label.text = ""
func _release() -> void:
	var p = _held.get_ref() if _held != null else null
	_held = null
	if p != null and p == Util.Player(): p.unfreeze()
func _publish(method: String, args: Array) -> void:
	_session.scene_rpc(self, method, args)
	callv(method, args)
func _left(peer: int) -> void:
	_ready_peers.erase(peer)
	if not _online() or not multiplayer.is_server() or peer not in _members: return
	if _phase in ["vote", "prepare"]: _publish("_cancel", [_epoch, _token])
	else: _publish("_recover", [_epoch])
@rpc("authority", "call_remote", "reliable")
func _recover(epoch: String) -> void:
	if epoch != _epoch: return
	preload("res://scripts/coop/presentation_view.gd").end(Util.Player(),self)
	_failed = true
	_release()
	_label.text = "请恢复共同存档。" if TranslationServer.get_locale().begins_with("zh") else "Restore the party checkpoint."
func _process(_delta: float) -> void:
	var p = Util.Player()
	if _phase == "play" and p != null and p._dead and preload("res://scripts/coop/presentation_view.gd").active(p):
		p.cam.global_position = player_spawn.global_position + Vector3.UP * p.STANDING_EYE_HEIGHT
		p.cam.global_rotation = player_spawn.global_rotation
	if not _ready_world(): return
	if not multiplayer.is_server() and _epoch == "" and Time.get_ticks_msec() > _hello_at:
		_hello_at = Time.get_ticks_msec() + 500
		_session.host_rpc(self, "_hello", [_nonce])
	if multiplayer.is_server() and _phase in ["vote", "prepare"] and Time.get_ticks_msec() > _deadline: _publish("_cancel", [_epoch, _token])
@rpc("any_peer", "call_remote", "reliable")
func _hello(nonce: String) -> void:
	if not multiplayer.is_server() or not _ready_world() or _phase != "": return
	var peer = multiplayer.get_remote_sender_id()
	if peer not in _party(): return
	_hello_nonces[peer] = nonce
	_session.scene_rpc_to(peer, self, "_welcome", [nonce, _epoch, _in_trial, _sentenced])
@rpc("authority", "call_remote", "reliable")
func _welcome(nonce: String, epoch: String, trial: bool, sentenced: bool) -> void:
	if nonce != _nonce or _epoch != "" or not _ready_world(): return
	_epoch = epoch
	_in_trial = trial
	_sentenced = sentenced
	_stable()
	_session.host_rpc(self, "_hello_ack", [_nonce, _epoch])
@rpc("any_peer", "call_remote", "reliable")
func _hello_ack(nonce: String, epoch: String) -> void:
	if not multiplayer.is_server() or epoch != _epoch: return
	var peer = multiplayer.get_remote_sender_id()
	if peer in _party() and _hello_nonces.get(peer, "") == nonce: _ready_peers[peer] = nonce
func save_vars(data) -> void:
	super(data)
	data["_coop_in_trial"] = _in_trial
func load_vars(data) -> void:
	super(data)
	_in_trial = bool(data.get("_coop_in_trial", _sentenced))
	_stable.call_deferred()
func scene_loaded() -> void: _stable.call_deferred()
func _stable() -> void:
	if not is_instance_valid(_world) or _phase != "": return
	if not _online():
		super.scene_loaded()
		return
	if _sentenced:
		# Restore the original final VALUE keys, not historical playback/audio.
		var animation = anim_player.get_animation("descent")
		var base = anim_player.get_node(anim_player.root_node)
		for track in animation.get_track_count():
			if animation.track_get_type(track) != Animation.TYPE_VALUE or animation.track_get_key_count(track) == 0: continue
			var path = animation.track_get_path(track)
			var target = base.get_node_or_null(NodePath(path.get_concatenated_names()))
			if target != null: target.set_indexed(NodePath(path.get_concatenated_subnames()), animation.track_get_key_value(track, animation.track_get_key_count(track) - 1))
		super.scene_loaded()
	elif _in_trial: check_npcs()
func _exit_tree() -> void: _release()
