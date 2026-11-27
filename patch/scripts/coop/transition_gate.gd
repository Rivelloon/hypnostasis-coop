extends Node
## Prepare before saving/leaving. Only the host's accepted envelope may call
## _go(); duplicate envelopes are idempotent even after the source is unloaded.
const StoryPolicy = preload("res://scripts/coop/story_transition_policy.gd")
const REQUEST_TIMEOUT_MS: int = 16000
const RETRY_MS: int = 1000
var _serial: int = 0
var _host_serial: int = 0
var _pending: Dictionary = {}
var _history: Dictionary = {}
var _seen: Dictionary = {}
var _inflight: Dictionary = {}
var _applying: Dictionary = {}
var _prepared: Dictionary = {}
var _ready_acks: Dictionary = {}
var _deferred_story: Dictionary = {}
var _departing: Dictionary = {}
var _role: int = 0
var _gehenna_return: String = ""
var _gehenna_context: Dictionary = {}
var _gehenna_entry_pending := false
var _personal_return_destination := ""
var _subtitle_completed: Dictionary = {}

func _coordinator() -> Node:
	return get_parent()

func _session() -> Node:
	return get_parent().get_parent()

func _world() -> Node:
	var world: Node = Util.World()
	return world if is_instance_valid(world) else get_tree().current_scene

func _gehenna_return_scene() -> String:
	var record = _world().get_node_or_null("CoopGehennaState") if is_instance_valid(_world()) else null
	if record != null and record.has_method("return_context"):
		var context: Dictionary = record.return_context()
		return str(context.get("scene", ""))
	return _gehenna_return

func _scene() -> String:
	var world: Node = _world()
	return world.scene_file_path if is_instance_valid(world) else ""

func is_busy() -> bool:
	return not _pending.is_empty() or not _inflight.is_empty() or not _applying.is_empty() or not _prepared.is_empty() or not _departing.is_empty()

## 1: proceed now; 0: waiting for host; -1: rejected. No caller saves on 0.
func prepare(destination: String, door: String) -> int:
	if not _applying.is_empty() and _applying.destination == destination and _applying.door == door:
		return 1
	# Original subtitle/event timers can request the same edge again between
	# acceptance and tree exit. They must not open a second pending request.
	if not _departing.is_empty() and _same_request(_departing, _scene(), destination, door):
		return 0
	if not _pending.is_empty():
		return 0 if _pending.destination == destination and _pending.door == door else -1
	var coordinator: Node = _coordinator()
	var vote: int = coordinator.local_departure_ticket(destination)
	var story: String = ""
	if vote > 0:
		if not coordinator.allow_scene_change(destination, false, false, true):
			return -1
	else:
		if coordinator.is_voluntary_destination(destination):
			return -1
		story = StoryPolicy.find_source(_world(), destination, door, _gehenna_return_scene())
		if story == "":
			coordinator._notice("invalid")
			return -1
	# Only this local original continuation reaches prepare after its final
	# subtitle delay/fade. A remote prepare packet is never this receipt.
	if story.begins_with("subtitle:"):
		_subtitle_completed = {"scene": _scene(), "destination": destination,
			"door": door, "story": story, "world_id": _world().get_instance_id()}
		print("COOP_SUBTITLE_LOCAL_COMPLETE: ", story, " destination=", destination)
	_serial += 1
	var now: int = Time.get_ticks_msec()
	_pending = {"request": _serial, "scene": _scene(), "destination": destination,
		"door": door, "vote": vote, "story": story, "started": now, "sent": now,
		"world_id": _world().get_instance_id()}
	_send_request()
	return 0

func _send_request() -> void:
	if _pending.is_empty():
		return
	var p: Dictionary = _pending
	p.sent = Time.get_ticks_msec()
	if multiplayer.is_server():
		host_request(multiplayer.get_unique_id(), int(p.request), str(p.scene), str(p.destination), str(p.door), int(p.vote), str(p.story))
	else:
		_session()._req_transition.rpc_id(1, int(p.request), str(p.scene), str(p.destination), str(p.door), int(p.vote), str(p.story))

func _same_request(packet: Dictionary, scene: String, destination: String, door: String) -> bool:
	return packet.scene == scene and packet.destination == destination and packet.door == door

func host_request(peer: int, request_id: int, scene: String, destination: String, door: String, vote: int, story: String) -> void:
	if not multiplayer.is_server() or request_id <= 0 or (peer != 1 and peer not in multiplayer.get_peers()):
		return
	var key: String = "%d:%d" % [peer, request_id]
	# Evaluate receipts before scene/presence checks: the initiating peer can
	# already be loading by the time a reliable retry reaches the host.
	if _history.has(key):
		var receipt: Dictionary = _history[key]
		if _same_request(receipt, scene, destination, door):
			_send_accept(peer, receipt)
		return
	if not _inflight.is_empty():
		if _same_request(_inflight, scene, destination, door):
			if str(_inflight.get("state", "")) == "accepted":
				_history[key] = _inflight.duplicate(true)
				_send_accept(peer, _inflight)
			else:
				_send_prepare(peer, _inflight)
		else:
			_deny(peer, request_id, "busy")
		return
	if scene == "" or scene != _scene() or destination.length() > 512 or door.length() > 2048 or not destination.begins_with("res://scenes/") or not ResourceLoader.exists(destination):
		_deny(peer, request_id, "invalid")
		return
	if peer != 1 and str(_session().get("_peer_scene").get(peer, "")) != scene:
		_deny(peer, request_id, "changed")
		return
	var source: String = ""
	if vote > 0:
		source = _coordinator().host_departure_source(peer, vote, destination, door)
		if source == "":
			_deny(peer, request_id, "invalid")
			return
	else:
		var expected: String = StoryPolicy.find_source(_world(), destination, door, _gehenna_return_scene())
		if story == "" or story != expected:
			_deny(peer, request_id, "invalid")
			return
		# A narrative sequence may itself be busy while triggering this edge.
		# Only voluntary travel checks the narrative-read lock.
		var reason: String = _coordinator().transition_block_reason(true, true)
		if reason != "":
			_deny(peer, request_id, reason)
			return
	_host_serial += 1
	var packet: Dictionary = {"id": _host_serial, "peer": peer, "request": request_id,
		"scene": scene, "destination": destination, "door": door, "vote": vote,
		"source": source, "story": story, "world_id": _world().get_instance_id(),
		"state": "preparing", "prepared_at": Time.get_ticks_msec(), "members": Array(multiplayer.get_peers())}
	packet.members.append(multiplayer.get_unique_id())
	_inflight = packet.duplicate(true)
	_ready_acks.clear()
	_prepare.rpc(packet)
	_prepare(packet)

func _send_prepare(peer: int, packet: Dictionary) -> void:
	if peer == multiplayer.get_unique_id():
		_prepare(packet)
	else:
		_prepare.rpc_id(peer, packet)

func _subtitle_edge(packet: Dictionary) -> bool:
	return int(packet.get("vote", 0)) == 0 and str(packet.get("story", "")).begins_with("subtitle:")

func _local_subtitle_valid(packet: Dictionary) -> bool:
	return _subtitle_edge(packet) and is_instance_valid(_world()) and str(packet.get("scene", "")) == _scene() and StoryPolicy.find_source(_world(), str(packet.get("destination", "")), str(packet.get("door", "")), _gehenna_return_scene()) == str(packet.get("story", ""))

func _local_subtitle_complete(packet: Dictionary) -> bool:
	return not _subtitle_completed.is_empty() and _local_subtitle_valid(packet) and int(_subtitle_completed.world_id) == _world().get_instance_id() and _same_request(_subtitle_completed, str(packet.scene), str(packet.destination), str(packet.door)) and str(_subtitle_completed.story) == str(packet.story)

@rpc("authority", "call_remote", "reliable")
func _prepare(packet: Dictionary) -> void:
	if _seen.has(int(packet.get("id", 0))):
		return
	var reason: String = "changed" if str(packet.get("scene", "")) != _scene() else _coordinator().transition_block_reason(false, int(packet.get("vote", 0)) == 0)
	if reason == "" and _subtitle_edge(packet) and not _local_subtitle_valid(packet):
		reason = "invalid"
	if reason == "":
		_prepared = packet.duplicate(true)
		_prepared.local_world_id = _world().get_instance_id()
		# Different original translations finish at different times. Do not
		# acknowledge readiness until this member's own original timer fires.
		if _subtitle_edge(packet) and not _local_subtitle_complete(packet):
			return
	var return_pose: Dictionary = {}
	if reason == "" and str(packet.story) == "special:gehenna_enter":
		var actor = Util.Player()
		return_pose = {"position": [actor.global_position.x, actor.global_position.y, actor.global_position.z], "yaw": actor.eye.global_rotation.y}
	if multiplayer.is_server():
		_host_ready(multiplayer.get_unique_id(), int(packet.id), reason, return_pose)
	else:
		_ready_report.rpc_id(1, int(packet.id), reason, return_pose)

@rpc("any_peer", "call_remote", "reliable")
func _ready_report(id: int, reason: String, return_pose: Dictionary = {}) -> void:
	if multiplayer.is_server():
		_host_ready(multiplayer.get_remote_sender_id(), id, reason, return_pose)

func _host_ready(peer: int, id: int, reason: String, return_pose: Dictionary = {}) -> void:
	if _inflight.is_empty() or int(_inflight.id) != id or str(_inflight.state) != "preparing" or peer not in _inflight.members:
		return
	if reason != "":
		_cancel_preparation(reason)
		return
	if str(_inflight.story) == "special:gehenna_enter":
		var pid: String = _session().get_node("MPSaves").player_id_for_peer(peer)
		if pid.is_empty() or not _valid_gehenna_pose(return_pose):
			_cancel_preparation("invalid")
			return
		if not _inflight.has("gehenna"):
			_inflight.gehenna = {"scene": _scene(), "trigger": _session().get_node("MPSaves").player_id_for_peer(int(_inflight.peer)), "players": {}, "token": "%s:%d" % [_scene(), id]}
		_inflight.gehenna.players[pid] = return_pose.duplicate(true)
	_ready_acks[peer] = true
	for member in _inflight.members:
		if not _ready_acks.has(member):
			return
	var current_reason: String = _coordinator().transition_block_reason(true, int(_inflight.vote) == 0)
	if current_reason != "":
		_cancel_preparation(current_reason)
		return
	var packet: Dictionary = _inflight.duplicate(true)
	packet.state = "accepted"
	print("COOP_TRANSITION_PREPARED: ", int(packet.id), " members=", _ready_acks.size(), " mode=", "travel" if int(packet.vote) > 0 else "story")
	_inflight = packet.duplicate(true)
	var key: String = "%d:%d" % [int(packet.peer), int(packet.request)]
	_history[key] = packet.duplicate(true)
	# Preserve a bounded cache without reusing transition ids in this session.
	if _history.size() > 128:
		_history.erase(_history.keys()[0])
	_session()._do_transition.rpc(packet)
	receive_accept(packet)

func _cancel_preparation(reason: String) -> void:
	if _inflight.is_empty():
		return
	var packet: Dictionary = _inflight.duplicate(true)
	_inflight.clear()
	_ready_acks.clear()
	_prepare_cancelled.rpc(int(packet.id))
	_prepare_cancelled(int(packet.id))
	_deny(int(packet.peer), int(packet.request), reason)
	_coordinator()._cancel(reason)

@rpc("authority", "call_remote", "reliable")
func _prepare_cancelled(id: int) -> void:
	if int(_prepared.get("id", 0)) == id:
		_prepared.clear()

func _send_accept(peer: int, packet: Dictionary) -> void:
	if peer == multiplayer.get_unique_id():
		receive_accept(packet)
	else:
		_session()._do_transition.rpc_id(peer, packet)

func _deny(peer: int, request_id: int, reason: String) -> void:
	if peer == multiplayer.get_unique_id():
		receive_denial(request_id, reason)
	else:
		_session()._transition_denied.rpc_id(peer, request_id, reason)

func receive_denial(request_id: int, reason: String) -> void:
	if _pending.is_empty() or int(_pending.request) != request_id:
		return
	# A member disconnect can cancel an already prepared subtitle edge.
	# The original local callback runs once, so retain its exact receipt and
	# retry with the live party instead of waiting for a nonexistent callback.
	if reason in ["changed", "timeout"] and _local_subtitle_complete(_pending):
		return
	if int(_pending.vote) == 0 and reason in ["transaction", "checkpoint"]:
		# Retain the exact original story edge while an inventory operation
		# resolves. Do not keep the travel/save lock held: a checkpoint recovery
		# must remain possible. A new world instance invalidates this request.
		_deferred_story = _pending.duplicate(true)
		_pending.clear()
		_coordinator()._notice(reason)
		_restore_local_control()
		return
	# Preserve an already triggered story continuation during short save or
	# load windows. It has no destructive local side effect in this module.
	if int(_pending.vote) == 0 and reason in ["saving", "rescuing", "loading", "busy"]:
		return
	_pending.clear()
	_coordinator()._reject_departure(reason)
	_restore_local_control()

func receive_accept(packet: Dictionary) -> void:
	var id: int = int(packet.get("id", 0))
	if id <= 0 or _seen.has(id):
		return
	if str(packet.get("scene", "")) != _scene():
		return
	if int(_prepared.get("id", 0)) != id:
		return
	if _subtitle_edge(packet) and (not _local_subtitle_complete(packet) or int(_prepared.get("local_world_id", 0)) != _world().get_instance_id()):
		return
	_seen[id] = true
	if _seen.size() > 128:
		_seen.erase(_seen.keys()[0])
	_pending.clear()
	_prepared.clear()
	_departing = packet.duplicate(true)
	_departing.local_world_id = _world().get_instance_id()
	_coordinator().mark_departure_accepted(str(packet.destination))
	_execute.call_deferred(packet)

func _execute(packet: Dictionary) -> void:
	if not _session().is_online() or str(packet.scene) != _scene():
		return
	var world: Node = _world()
	if _subtitle_edge(packet) and (not _local_subtitle_complete(packet) or int(_departing.get("local_world_id", 0)) != world.get_instance_id()):
		return
	var destination: String = str(packet.destination)
	var player: Node = Util.Player()
	if is_instance_valid(player) and bool(player.get("_dead")) and not _session().get_node("PartyLife").is_dead(multiplayer.get_unique_id()):
		# Never use tutorial inventory reset or a scene spawn as a revival.
		_inflight.clear()
		_departing.clear()
		_coordinator()._reset()
		_coordinator()._notice("down_transition")
		_restore_local_control()
		return
	if destination == StoryPolicy.GEHENNA:
		if not packet.has("gehenna"): return
		_gehenna_return = _scene()
		_gehenna_context = packet.gehenna.duplicate(true)
		_gehenna_entry_pending = true
	elif str(packet.story) == "special:gehenna_return":
		var record = world.get_node_or_null("CoopGehennaState")
		if record == null: return
		var context: Dictionary = record.return_context()
		var pid: String = _session().get_node("MPSaves").player_id
		if str(context.get("scene", "")) != destination or not context.get("players", {}).has(pid): return
		var pose: Dictionary = context.players[pid]
		if not _valid_gehenna_pose(pose): return
		Util.pending_spawn_position = Vector3(pose.position[0], pose.position[1], pose.position[2])
		Util.pending_spawn_eye_rotation_y = float(pose.yaw)
		Util.gehenna_sanity_boost_pending = pid == str(context.trigger)
	if destination == "res://scenes/owl_room/owl_room.tscn":
		var entrance: Node = world.get_node_or_null(NodePath(str(packet.source))) if str(packet.source) != "" else null
		if entrance != null:
			_coordinator().restore_owl_return({"scene": _scene(), "door": str(entrance.get_path())})
	# Apply original door flags/tutorial inventory changes only after host
	# acceptance, on every member, immediately before each member saves.
	if str(packet.source) != "":
		var source: Node = world.get_node_or_null(NodePath(str(packet.source)))
		if source != null and source.has_method("_coop_before_scene_departure"):
			source._coop_before_scene_departure(destination)
	_personal_return_destination = destination if str(packet.story) == "special:gehenna_return" else ""
	_applying = packet.duplicate(true)
	_session()._go(destination, str(packet.door), true)
	_applying.clear()

func follow_host(destination: String, door: String) -> bool:
	if multiplayer.is_server() or destination == "" or str(_session().get("_peer_scene").get(1, "")) != destination or not ResourceLoader.exists(destination):
		return false
	var player: Node = Util.Player()
	if is_instance_valid(player) and bool(player.get("_dead")) and not _session().get_node("PartyLife").is_dead(multiplayer.get_unique_id()):
		return false
	_pending.clear()
	_personal_return_destination = ""
	_applying = {"destination": destination, "door": door}
	_session()._go(destination, door, true)
	_applying.clear()
	return true

# Consume the accepted return exactly once when its destination world loads.
func take_personal_return(destination: String) -> bool:
	var matches := destination != "" and destination == _personal_return_destination
	_personal_return_destination = ""
	return matches

func _restore_local_control() -> void:
	var player: Node = Util.Player()
	if not is_instance_valid(player):
		return
	if player.get("hud") != null:
		player.hud.clear_transition_fade()
	player.set("_door_transit_time", 0.0)
	if not bool(player.get("_dead")):
		player.unfreeze()

func snapshot() -> Dictionary:
	return {"pending": _pending.duplicate(), "accepted_count": _seen.size(), "inflight": _inflight.duplicate(), "scene": _scene()}

func _process(_delta: float) -> void:
	var role: int = multiplayer.get_unique_id() if _session().is_online() else 0
	if role != _role:
		if _role != 0:
			_pending.clear()
			_history.clear()
			_seen.clear()
			_inflight.clear()
			_applying.clear()
			_prepared.clear()
			_ready_acks.clear()
			_deferred_story.clear()
			_departing.clear()
			_gehenna_return = ""
			_personal_return_destination = ""
			_gehenna_context.clear()
			_gehenna_entry_pending = false
			_subtitle_completed.clear()
			_host_serial = 0
		_role = role
	if role == 0:
		return
	if not _subtitle_completed.is_empty() and (not is_instance_valid(_world()) or _world().get_instance_id() != int(_subtitle_completed.world_id)):
		_subtitle_completed.clear()
	if not _prepared.is_empty() and _subtitle_edge(_prepared) and (not is_instance_valid(_world()) or _world().get_instance_id() != int(_prepared.get("local_world_id", 0))):
		_prepared.clear()
	if not _departing.is_empty() and (not is_instance_valid(_world()) or _world().get_instance_id() != int(_departing.local_world_id)):
		_departing.clear()
	if not _deferred_story.is_empty():
		if not is_instance_valid(_world()) or _world().get_instance_id() != int(_deferred_story.world_id):
			_deferred_story.clear()
		elif _pending.is_empty() and not _coordinator().is_busy() and _coordinator().inventory_transaction_block_reason() == "":
			_pending = _deferred_story.duplicate(true)
			_deferred_story.clear()
			_pending.started = Time.get_ticks_msec()
			_send_request()
	if multiplayer.is_server() and not _inflight.is_empty() and str(_inflight.get("state", "")) == "preparing":
		if not _subtitle_edge(_inflight) and Time.get_ticks_msec() - int(_inflight.prepared_at) > 8000:
			_cancel_preparation("timeout")
		else:
			for member in _inflight.members:
				if int(member) != 1 and int(member) not in multiplayer.get_peers():
					_cancel_preparation("changed")
					break
	if not _inflight.is_empty() and (not is_instance_valid(_world()) or _world().get_instance_id() != int(_inflight.world_id)):
		_inflight.clear()
	if _pending.is_empty():
		return
	var now: int = Time.get_ticks_msec()
	if str(_pending.scene) != _scene() or (_subtitle_edge(_pending) and (not is_instance_valid(_world()) or int(_pending.world_id) != _world().get_instance_id())) or (not _local_subtitle_complete(_pending) and now - int(_pending.started) > REQUEST_TIMEOUT_MS):
		_pending.clear()
		_coordinator()._reject_departure("timeout")
		_restore_local_control()
	elif now - int(_pending.sent) >= RETRY_MS:
		_send_request()

func _valid_gehenna_pose(data: Dictionary) -> bool:
	var position = data.get("position")
	if not position is Array or position.size() != 3: return false
	for value in position:
		if not (value is int or value is float) or not is_finite(float(value)): return false
	var yaw = data.get("yaw")
	return (yaw is int or yaw is float) and is_finite(float(yaw))
