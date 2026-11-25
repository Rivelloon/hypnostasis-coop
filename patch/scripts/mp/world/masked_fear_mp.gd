extends "res://scripts/npc/masked_fear.gd"
## Hotel2's personal conversation drives one shared Fear/Wrath encounter.
## No NPC brain, damage, puzzle eligibility or authored delay is changed.
const Readiness = preload("res://scripts/coop/world_readiness.gd")
const MPScripts = preload("res://scripts/mp/session/mp_scripts.gd")
const FearTrigger = preload("res://scripts/mp/world/venue_fear_trigger_mp.gd")
var _session: Node
var _world: Node
var _epoch := ""
var _nonce := ""
var _hello_at := 0
var _offers := {}
var _peers := {}
var _revision := 0
var _phase := ""
var _actor := 0
var _waiting: Array = []
var _deadline := 0
var _failed := false
var _lost := false
var _request_pending := false
var _talk_started := -1
var _fade_started := -1
var _frozen_player: Node
var _owns_freeze := false
var _talk_started_at := 0
var _talk_before := 0
var _spawn_pos := Vector3.ZERO
var _queued_talk := false
var _queued_finish := false

func _ready() -> void:
	super()
	_session = get_node_or_null("/root/MPSession")
	_world = get_parent()
	while _world != null and not _world is Scene: _world = _world.get_parent()
	if current_level == "venue1_hotel2":
		for location in _get_spawn_locations_dict().values():
			var trigger = location.get_node_or_null("TriggerArea")
			if trigger is TriggerArea: MPScripts.swap_script(trigger, FearTrigger)
	_nonce = str(Time.get_ticks_usec()) + str(randi())
	_epoch = _nonce if _online() and multiplayer.is_server() else ""
	add_to_group("CoopInventoryTransactions")
	multiplayer.server_disconnected.connect(func(): _lost = true; _failed = true; _release_personal_freeze())
	multiplayer.peer_disconnected.connect(func(peer):
		_peers.erase(peer)
		if peer == _actor and _phase == "talk" and multiplayer.is_server(): _cancel_active_talk()
		elif peer in _waiting: _failed = true)
func _online() -> bool: return is_instance_valid(_session) and _session.is_online()
func mp_syncs_itself() -> bool: return true
func is_busy() -> bool: return _failed or _phase != "" or _queued_talk or _request_pending or not _waiting.is_empty()
func requires_checkpoint() -> bool: return _failed
func has_active_transactions() -> bool: return not _failed and is_busy()
func can_restore_checkpoint() -> bool: return _failed or not is_busy()
func _ready_world() -> bool: return not _failed and not _lost and Readiness.ready(_session, _world)
func _party_ready() -> bool:
	if not _ready_world() or _session.is_travel_busy() or Readiness.blocked_by_other(_world, self): return false
	for peer in _session.peers_in_scene():
		if not _peers.has(peer): return false
	return true
func _player(peer: int) -> Node:
	return Util.Player() if peer == 1 else _session.get_remote_players().get(peer)
func _alive(p: Node, peer: int) -> bool:
	return p != null and not (p._dead if peer == 1 else p.is_dead())
func emit(command: String) -> void:
	if not _online():
		if not _lost: super(command)
		return
	if current_level != "venue1_hotel2" or command == "talk":
		super(command)
		return
	if command == "hotel2_talk":
		# TriggerArea may be one-shot: retain its request until the handshake completes.
		_queued_talk = true
	elif command == "teleport_wrath" and _actor == multiplayer.get_unique_id() and _phase == "talk":
		_queued_finish = true
func _snap_to_nearest_paired_location() -> void:
	if not _online(): super()
func player_has_used_door(door_name: String):
	if not _online():
		if not _lost: super(door_name)
		return
	if current_level == "venue1_hotel2" and _phase == "" and not _request_pending and _epoch != "": _send("door", door_name)
func _send(command: String, argument: String) -> void:
	if _request_pending or not _ready_world() or _epoch == "": return
	var local_player = Util.Player()
	if command == "talk" and (local_player == null or local_player._dead or local_player.is_frozen() or local_player.is_reading_messages() or local_player.in_focus() or local_player.in_inspection() or local_player._is_inventory_open()): return
	_request_pending = true
	_deadline = Time.get_ticks_msec() + 10000
	if multiplayer.is_server(): _host_request(1, _nonce, _epoch, command, argument)
	else: _session.host_rpc(self, "_request", [_nonce, _epoch, command, argument])
@rpc("any_peer", "call_remote", "reliable")
func _request(nonce: String, epoch: String, command: String, argument: String) -> void:
	if multiplayer.is_server(): _host_request(multiplayer.get_remote_sender_id(), nonce, epoch, command, argument)
func _host_request(peer: int, nonce: String, epoch: String, command: String, argument: String) -> void:
	if epoch != _epoch or (nonce != _nonce if peer == 1 else _peers.get(peer, "") != nonce): return
	var p = _player(peer)
	var valid = _party_ready() and _alive(p, peer) and _waiting.is_empty()
	if command == "finish": valid = valid and _phase == "talk" and peer == _actor
	else: valid = valid and _phase == ""
	if not valid:
		_reject_peer(peer, nonce)
		return
	if command == "talk":
		var current = _get_current_location_name()
		var locations = _get_spawn_locations_dict()
		var nearest = current
		if current == "": _reject_peer(peer, nonce); return
		for name in locations:
			if _are_locations_exclusive(current, name) and p.global_position.distance_squared_to(locations[name].global_position) < p.global_position.distance_squared_to(locations[nearest].global_position): nearest = name
		if not _near_original_trigger(p, locations[nearest]):
			_reject_peer(peer, nonce)
			return
		_move_to_location(locations[nearest])
		var original_trigger = locations[nearest].get_node("TriggerArea")
		if original_trigger.oneshot: original_trigger._disabled = true
		_talk_before = _talked_to_times
		_actor = peer
		_phase = "talk"
	elif command == "door":
		if argument not in ["fear_curtain1", "fear_curtain2", "fear_pool1", "fear_pool2", "center", "fear_room"]:
			_reject_peer(peer, nonce)
			return
		if p.global_position.distance_to(global_position) > 6.0 and randf() > 0.5:
			var possible = _get_possible_locations(_get_current_location_name(), argument)
			_move_to_location(possible[randi_range(0, possible.size() - 1)])
	elif command == "finish":
		_phase = "fade"
		_spawn_pos = teleport_location.global_position
		if Util.is_valid(_world.wrath): _world.wrath._fear_teleport_pending = true
	else:
		_reject_peer(peer, nonce)
		return
	_broadcast(peer)
func _broadcast(requester: int, retry_trigger: bool = false) -> void:
	_revision += 1
	_waiting = _session.peers_in_scene().duplicate()
	for peer in _waiting.duplicate():
		if peer not in multiplayer.get_peers(): _waiting.erase(peer)
	_waiting.append(1)
	_deadline = Time.get_ticks_msec() + 10000
	var args = [_epoch, _revision, _phase, _actor, requester, _get_current_location_name(), _talked_to_times, retry_trigger, _trigger_state()]
	_session.scene_rpc(self, "_state", args)
	callv("_state", args)
func _trigger_state() -> Dictionary:
	var result = {}
	var locations = _get_spawn_locations_dict()
	for name in locations:
		result[name] = locations[name].get_node("TriggerArea")._disabled
	return result
func _apply_triggers(state: Dictionary) -> void:
	var locations = _get_spawn_locations_dict()
	for name in state:
		if locations.has(name): locations[name].get_node("TriggerArea")._disabled = bool(state[name])
func _near_original_trigger(player: Node3D, location: Node3D) -> bool:
	var trigger = location.get_node_or_null("TriggerArea")
	if trigger == null: return false
	for child in trigger.get_children():
		if child is CollisionShape3D and child.shape is BoxShape3D:
			var offset = child.to_local(player.global_position).abs()
			var half = child.shape.size * 0.5 + Vector3(3, 3, 3)
			if offset.x <= half.x and offset.y <= half.y and offset.z <= half.z: return true
	return false
@rpc("authority", "call_remote", "reliable")
func _state(epoch: String, revision: int, phase: String, actor: int, requester: int, location: String, times: int, retry_trigger: bool, triggers: Dictionary) -> void:
	if epoch != _epoch or revision < _revision or _failed: return
	_revision = revision
	_deadline = Time.get_ticks_msec() + 10000
	_phase = phase
	_actor = actor
	if requester == multiplayer.get_unique_id(): _request_pending = false
	var locations = _get_spawn_locations_dict()
	if locations.has(location): _move_to_location(locations[location])
	_apply_triggers(triggers)
	if retry_trigger and locations.has(location):
		var trigger = locations[location].get_node_or_null("TriggerArea")
		if trigger != null and trigger.oneshot: trigger._disabled = false
		_queued_finish = false
	_talked_to_times = times
	if phase == "talk": _queued_talk = false
	if actor == multiplayer.get_unique_id() and phase == "talk" and _talk_started != revision:
		_talk_started = revision
		_talk_started_at = Time.get_ticks_msec()
		_queued_talk = false
		super.emit("hotel2_talk")
	if phase == "fade" and actor == multiplayer.get_unique_id() and _fade_started != revision:
		_queued_finish = false
		_fade_started = revision
		var p = Util.Player()
		if p != null and not p._dead:
			_frozen_player = p
			_owns_freeze = not p.is_frozen()
			Util.screen_fade_in_out()
			if _owns_freeze: p.freeze()
		var context = [_epoch, revision, _world]
		Util.timer(self, 0.5, func(): _fade_finished(context))
	if phase == "relocate": $AnimationPlayer.play("idle2")
	if multiplayer.is_server(): _host_ack(1, epoch, revision)
	else: _session.host_rpc(self, "_ack", [epoch, revision])
@rpc("any_peer", "call_remote", "reliable")
func _ack(epoch: String, revision: int) -> void:
	if multiplayer.is_server(): _host_ack(multiplayer.get_remote_sender_id(), epoch, revision)
func _host_ack(peer: int, epoch: String, revision: int) -> void:
	if epoch == _epoch and revision == _revision: _waiting.erase(peer)
func _fade_finished(context: Array) -> void:
	if context != [_epoch, _revision, _world] or _world != Util.World(): return
	_release_personal_freeze()
	if _failed: return
	if multiplayer.is_server(): _host_faded(1, _epoch, _revision)
	else: _session.host_rpc(self, "_faded", [_epoch, _revision])
func _release_personal_freeze() -> void:
	var p = _frozen_player
	var owns = _owns_freeze
	_owns_freeze = false
	_frozen_player = null
	if not owns or not is_instance_valid(p) or p != Util.Player() or _world != Util.World() or p._dead or not is_instance_valid(_session): return
	var saves = _session.get_node_or_null("MPSaves")
	var rescue = _session.get_node_or_null("RescueCoordinator")
	if saves != null and (saves.saving() or saves.loading()): return
	if rescue != null and rescue.is_busy(): return
	if _session.is_travel_busy(): return
	p.unfreeze()
@rpc("any_peer", "call_remote", "reliable")
func _cancel_talk(epoch: String, revision: int) -> void:
	if multiplayer.is_server() and epoch == _epoch and revision == _revision and multiplayer.get_remote_sender_id() == _actor and _phase == "talk": _cancel_active_talk()
func _cancel_active_talk() -> void:
	# No original callback has committed yet. Keep the same location and allow
	# the one-shot opening trigger to be encountered again after rescue.
	_phase = ""
	_actor = 0
	_talked_to_times = _talk_before
	var location = _get_spawn_locations_dict().get(_get_current_location_name())
	if location != null:
		var trigger = location.get_node("TriggerArea")
		if trigger.oneshot: trigger._disabled = false
	_waiting.clear()
	_broadcast(0, true)
@rpc("any_peer", "call_remote", "reliable")
func _faded(epoch: String, revision: int) -> void:
	if multiplayer.is_server(): _host_faded(multiplayer.get_remote_sender_id(), epoch, revision)
func _host_faded(peer: int, epoch: String, revision: int) -> void:
	if peer != _actor or epoch != _epoch or revision != _revision or _phase != "fade": return
	_phase = "relocate"
	_talked_to_times = 2
	var possible = _get_possible_locations(_get_current_location_name())
	_move_to_location(possible[randi_range(0, possible.size() - 1)])
	_broadcast(0)
	var context = [_epoch, _revision, _world]
	Util.timer(self, 0.3, func():
		if context != [_epoch, _revision, _world] or _world != Util.World() or _failed: return
		if Util.is_valid(_world.wrath): _world.wrath.fear_teleport(_spawn_pos)
		_phase = "settling")
func _reject_peer(peer: int, nonce: String) -> void:
	if peer == 1: _rejected(nonce)
	else: _session.scene_rpc_to(peer, self, "_rejected", [nonce])
@rpc("authority", "call_remote", "reliable")
func _rejected(nonce: String) -> void:
	if nonce == _nonce: _request_pending = false
func _process(_delta: float) -> void:
	if not _online() or not _ready_world() or current_level != "venue1_hotel2": return
	var now = Time.get_ticks_msec()
	if _queued_talk and _phase == "" and not _request_pending:
		var pending_player = Util.Player()
		var still_near := false
		var locations = _get_spawn_locations_dict()
		var current = _get_current_location_name()
		if pending_player != null:
			for name in locations:
				if name == current or _are_locations_exclusive(current, name):
					if _near_original_trigger(pending_player, locations[name]): still_near = true
		if pending_player == null or pending_player._dead or not still_near:
			_queued_talk = false
			var original_location = _get_spawn_locations_dict().get(_get_current_location_name())
			if original_location != null:
				var original_trigger = original_location.get_node("TriggerArea")
				if original_trigger.oneshot: original_trigger._disabled = false
	if (_request_pending or not _waiting.is_empty() or _phase in ["fade", "relocate", "settling"]) and now > _deadline:
		_failed = true
		_release_personal_freeze()
		return
	if multiplayer.is_server() and _phase == "talk" and not _alive(_player(_actor), _actor): _cancel_active_talk()
	if _phase == "talk" and _actor == multiplayer.get_unique_id() and not _queued_finish and now > _talk_started_at + 500:
		var p = Util.Player()
		if p == null or p._dead or not p.is_reading_messages():
			if multiplayer.is_server(): _cancel_active_talk()
			elif now > _hello_at:
				_hello_at = now + 500
				_session.host_rpc(self, "_cancel_talk", [_epoch, _revision])
	if multiplayer.is_server() and _phase == "settling" and _waiting.is_empty():
		_phase = ""
		_actor = 0
		_broadcast(0)
	if _epoch == "" and now > _hello_at:
		_hello_at = now + 500
		_session.host_rpc(self, "_hello", [_nonce])
	if _queued_talk and _phase == "" and not _request_pending and _epoch != "" and now > _hello_at:
		_hello_at = now + 500
		_send("talk", "")
	if _queued_finish and _phase == "talk" and _actor == multiplayer.get_unique_id() and not _request_pending and now > _hello_at:
		_hello_at = now + 500
		_send("finish", "")
@rpc("any_peer", "call_remote", "reliable")
func _hello(nonce: String) -> void:
	if not multiplayer.is_server() or not _ready_world() or _phase != "" or not _waiting.is_empty(): return
	var peer = multiplayer.get_remote_sender_id()
	if peer not in _session.peers_in_scene(): return
	_offers[peer] = nonce
	_session.scene_rpc_to(peer, self, "_welcome", [nonce, _epoch, _revision, _get_current_location_name(), _talked_to_times, _trigger_state()])
@rpc("authority", "call_remote", "reliable")
func _welcome(nonce: String, epoch: String, revision: int, location: String, times: int, triggers: Dictionary) -> void:
	if nonce != _nonce or _epoch != "" or not _ready_world(): return
	_epoch = epoch
	_revision = revision
	_talked_to_times = times
	var locations = _get_spawn_locations_dict()
	if locations.has(location): _move_to_location(locations[location])
	_apply_triggers(triggers)
	_session.host_rpc(self, "_hello_ack", [_nonce, _epoch])
@rpc("any_peer", "call_remote", "reliable")
func _hello_ack(nonce: String, epoch: String) -> void:
	if not multiplayer.is_server() or epoch != _epoch: return
	var peer = multiplayer.get_remote_sender_id()
	if peer in _session.peers_in_scene() and _offers.get(peer, "") == nonce: _peers[peer] = nonce
