extends "res://scripts/coop/camera_opening_driver.gd"
## PRIVATE TEST ONLY. Full input checkpoint, explicit local door-approach fixture,
## then original Input interaction/body trigger. Never sets production terminal flags.
const LOWER := "res://scenes/sewer/sewer2a.tscn"
const GATE := "ViewportContainer/Viewport/NavigationRegion3D/Doors/AirtightGateNorth2"
const TRIGGER := "NPCs/TriggerArea3"
const NOTE := "Notes/Note4"
var _case := "idle"
var _enabled := false
var _guest := 0
var _sequence := 0
var _rows := {}
var _commands := {}
var _watch_world: Node
var _trace: Array = []
var _signature := ""
var _body_entries := 0
var _camera_started := 0
var _camera_ended := 0
var _world_number := 0

func _ready() -> void:
	super()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--camera-case="):
			_case = arg.get_slice("=", 1)
			_enabled = true
	if not _enabled: set_process(false)

func _defend() -> void: pass

func _process(delta: float) -> void:
	if not _enabled: return
	super(delta)
	var world = Util.World()
	if world == null or world.scene_file_path != LOWER or Util.Player() == null: return
	var trigger = world.get_node_or_null(TRIGGER)
	if trigger == null or not trigger.is_node_ready(): return
	if not is_instance_valid(_watch_world) or world != _watch_world:
		_watch_world = world
		_world_number += 1
		_trace.clear(); _signature = ""; _body_entries = 0
		_camera_started = 0; _camera_ended = 0
		trigger.body_entered.connect(func(body):
			if body == Util.Player():
				_body_entries += 1
				print("CAMERA_ORIGINAL_BODY_ENTER ", Time.get_ticks_msec(), " position=", body.global_position)
		)
	var row := _state()
	var signature := str([row.phase, row.camera, row.frozen, row.reading, row.inspection, row.focus, row.hud_hidden, row.disabled, row.failed, row.alive, row.paused])
	if signature != _signature:
		_signature = signature
		_trace.append(row)
		print("CAMERA_TRACE ", JSON.stringify(row))
		if row.custom_camera and _camera_started == 0:
			_camera_started = int(row.ms)
			_capture.call_deferred("cutaway")
		if _camera_started > 0 and not row.custom_camera and _camera_ended == 0:
			_camera_ended = int(row.ms)
			_capture.call_deferred("return")

func _state() -> Dictionary:
	var p = Util.Player(); var trigger = Util.World().get_node(TRIGGER)
	var camera = p.get_viewport().get_camera_3d()
	return {"ms":Time.get_ticks_msec(), "peer":multiplayer.get_unique_id(), "world":_world_number,
		"scene":_scene(), "position":p.global_position, "alive":p.alive(), "health":p.get_health(),
		"phase":str(trigger.get("_phase")), "disabled":trigger._disabled,
		"failed":bool(trigger.get("_failed")), "busy":trigger.is_busy() if trigger.has_method("is_busy") else false,
		"camera":str(camera.get_path()) if camera != null else "", "player_camera":camera == p.cam,
		"custom_camera":camera == Util.World().get_node("ViewportContainer/Viewport/Camera3D"),
		"frozen":p.is_frozen(), "reading":p.is_reading_messages(), "inspection":p.in_inspection(),
		"focus":p.in_focus(), "hud_hidden":p._hide_basic_gui, "paused":get_tree().paused,
		"body_entries":_body_entries, "camera_started":_camera_started, "camera_ended":_camera_ended,
		"duration_ms":_camera_ended-_camera_started if _camera_ended > 0 else 0,
		"trigger_script":trigger.get_script().resource_path}

func _resume() -> void:
	print("CAMERA_SCOPE LINKED_CHECKPOINT_ISOLATED_LOCAL_MECHANISM: input full lower-entry-a slot3; only collision-checked north-side approach fixture, original North2 Input, original body entry, original four seconds. No natural corridor/navigation/combat claim; no item/HP/AI/terminal mutation.")
	if not _check(_case in ["idle", "reader"], "recognized camera case"): _finish.rpc(false); return
	if not _check(_saves().load_slot(_resume_slot), "whole first lower-entry slot3 accepted"): _finish.rpc(false); return
	if not _check(await _await_scene_ready(LOWER), "whole lower-entry checkpoint released"): _finish.rpc(false); return
	_guest = multiplayer.get_peers()[0]
	await _sample_party("initial")
	for row in _rows.values():
		_check(not row.disabled and row.alive and row.player_camera and not row.busy and not row.failed, "untriggered original live camera precondition peer="+str(row.peer))
		_check(row.trigger_script == "res://scripts/mp/world/sewer2a_camera_adapter.gd", "actual candidate injected peer="+str(row.peer))
	if _failed: _finish.rpc(false); return
	if _case == "reader" and not await _command(_guest, "read_existing_map"): _finish.rpc(false); return
	if not await _command(1, "original_gate_and_body_entry"): _finish.rpc(false); return
	if _case == "reader":
		if not _check(await _until(func():return Util.World().get_node(TRIGGER)._phase == "wait", 8), "party waits for original map reader"): _finish.rpc(false); return
		await _delay(1.5)
		await _sample_party("reader_wait")
		if _failed: _finish.rpc(false); return
		for peer in _rows:
			var row = _rows[peer]
			_check(not row.disabled and not row.custom_camera and not row.hud_hidden and row.camera_started == 0, "no premature cutaway or oneshot while reading peer="+str(peer))
		_check(_rows[_guest].inspection and _rows[_guest].frozen, "original note inspection and its freeze retained")
		if _failed or not await _command(_guest, "close_original_reader"): _finish.rpc(false); return
	if not _check(await _until(func():return Util.World().get_node(TRIGGER)._disabled and not Util.World().get_node(TRIGGER).is_busy(), 25), "host observes actual original chain and full-party completion"):
		await _sample_party("blocked"); _finish.rpc(false); return
	await _sample_party("completed")
	if _failed: _finish.rpc(false); return
	for row in _rows.values():
		_check(row.disabled and not row.busy and not row.failed and row.alive and row.player_camera and not row.frozen and not row.reading and not row.inspection and not row.focus and not row.hud_hidden and not row.paused, "actual post-chain camera/UI/control restored peer="+str(row.peer))
		_check(row.camera_started > 0 and row.camera_ended > row.camera_started and row.duration_ms >= 3800 and row.duration_ms <= 6500, "actual original four-second camera interval peer="+str(row.peer))
	_check(_rows[1].body_entries >= 1, "host entered original body trigger")
	if _failed: _finish.rpc(false); return
	if not _check(await _until(func():return _session().get_node("SharedItems").ready_for_checkpoint(),20), "shared item state settled before full save"): _finish.rpc(false); return
	if not await _save(4, "CAMERA local mechanism from real lower-entry slot3; original four-second cutaway completed all peers; "+_case): _finish.rpc(false); return
	if not _check(_saves().load_slot(4), "whole completed camera slot4 accepted"): _finish.rpc(false); return
	if not _check(await _await_scene_ready(LOWER), "whole completed camera checkpoint released"): _finish.rpc(false); return
	await _delay(4.5)
	await _sample_party("whole_completed_reload")
	for row in _rows.values():
		_check(row.disabled and not row.failed and not row.busy and row.alive and row.player_camera and not row.frozen and not row.hud_hidden and row.camera_started == 0, "whole reload retains oneshot without replay or view residue peer="+str(row.peer))
	_finish.rpc(not _failed)

func _sample_party(label: String) -> void:
	_sequence += 1; _rows.clear()
	_take_sample.rpc(_sequence, label)
	_check(await _until(func():return _rows.size() == 2, 6), "both camera samples "+label)

@rpc("authority", "call_local", "reliable")
func _take_sample(sequence: int, label: String) -> void:
	var row := _state()
	var evidence := {"state":row, "trace":_trace.duplicate(true), "scope":"LINKED_CHECKPOINT_ISOLATED_LOCAL_MECHANISM", "case":_case}
	var file = FileAccess.open("user://CAMERA_"+label+".json", FileAccess.WRITE)
	file.store_string(JSON.stringify(evidence, "  "))
	_capture.call_deferred(label)
	if multiplayer.is_server(): _rows[1] = row
	else: _sample_reply.rpc_id(1, sequence, row)

@rpc("any_peer", "call_remote", "reliable")
func _sample_reply(sequence: int, row: Dictionary) -> void:
	if multiplayer.is_server() and sequence == _sequence: _rows[multiplayer.get_remote_sender_id()] = row

func _command(peer: int, command: String) -> bool:
	_sequence += 1; var sequence := _sequence
	if peer == 1: _run_command(sequence, command)
	else: _run_command.rpc_id(peer, sequence, command)
	if not _check(await _until(func():return _commands.has(sequence), 25), "private command replied "+command): return false
	return _check(bool(_commands[sequence]), "original input operation "+command)

@rpc("authority", "call_remote", "reliable")
func _run_command(sequence: int, command: String) -> void:
	var ok := false
	if command == "read_existing_map":
		if await _place(Vector3(-.55,-22.6,-19.45), "north-side existing map approach"):
			# This case tests original inspection/camera coexistence, not aim
			# selection of a small floor note with mouse assist disabled.
			var world = Util.World(); var note = world.get_node_or_null(NOTE)
			var p = Util.Player()
			ok = note is Note and world.is_ancestor_of(note) and world.is_ancestor_of(p) and note.can_process() and note.is_visible_in_tree() and p.alive() and not p.is_frozen() and p.global_position.distance_to(note.global_position) <= 2.15
			if ok:
				print("CAMERA_DECLARED_ORIGINAL_NOTE_API_FIXTURE path=",NOTE," resource=",note.data.resource_path," body_distance=",p.global_position.distance_to(note.global_position)," camera_distance=",p.cam.global_position.distance_to(note.global_position)," method=Note.interact no_aim_validation_claim=true")
				note.interact()
			if ok: ok = await _until(func():return Util.Player().in_inspection(), 3)
	elif command == "original_gate_and_body_entry":
		if await _place(Vector3(-.55,-22.6,-18.45), "North2 original north-side approach"):
			var trigger = Util.World().get_node(TRIGGER)
			if not trigger._disabled and not trigger._local_inside: ok = await _original_use(GATE)
			if ok: ok = await _until(func():return not Util.Player().is_frozen() and Util.Player().global_position.z > Util.World().get_node(GATE).global_position.z, 5)
			if ok and not trigger._local_inside:
				var direction: Vector3 = trigger.get_node("CollisionShape3D").global_position-Util.Player().eye.global_position
				Util.Player().eye.global_rotation.y = atan2(-direction.x,-direction.z)
				Input.action_press("forward")
				ok = await _until(func():return trigger._local_inside or not Util.Player().alive(), 1.5)
				Input.action_release("forward")
			if ok: ok = Util.Player().alive() and trigger._local_inside
	elif command == "close_original_reader":
		# Original Inspection._input handles use; original Player handles the
		# map-key hint afterwards. No direct uninspect/end_messages mutation.
		for index in range(12):
			if not Util.Player().in_inspection() and not Util.Player().is_reading_messages(): break
			await _press_use(); await _delay(.35)
		ok = not Util.Player().in_inspection() and not Util.Player().is_reading_messages()
	if multiplayer.is_server(): _commands[sequence] = ok
	else: _command_reply.rpc_id(1, sequence, ok)

@rpc("any_peer", "call_remote", "reliable")
func _command_reply(sequence: int, ok: bool) -> void:
	if multiplayer.is_server(): _commands[sequence] = ok

func _place(point: Vector3, label: String) -> bool:
	var p = Util.Player()
	if not p.alive() or p.is_frozen(): return false
	var floor_query = PhysicsRayQueryParameters3D.create(point+Vector3.UP, point-Vector3.UP*2, 32771)
	floor_query.exclude = [p.get_rid()]
	var floor_hit = p.get_world_3d().direct_space_state.intersect_ray(floor_query)
	if floor_hit.is_empty() or floor_hit.normal.y < .6: return false
	point.y = floor_hit.position.y + .04
	var shape = PhysicsShapeQueryParameters3D.new()
	shape.shape = p.collision_standing.shape; shape.transform = p.collision_standing.global_transform
	shape.transform.origin += point-p.global_position
	shape.collision_mask = 32771; shape.exclude = [p.get_rid()]; shape.margin = .001
	if not p.get_world_3d().direct_space_state.intersect_shape(shape, 8).is_empty(): return false
	print("CAMERA_DECLARED_LOCAL_POSITION_FIXTURE ", label, " from=",p.global_position," to=",point," no_corridor_traversal_claim=true no_terminal_mutation=true")
	p.global_position = point; p.velocity = Vector3.ZERO
	await get_tree().physics_frame; await get_tree().physics_frame
	return true

func _original_use(path: String) -> bool:
	var p = Util.Player(); var node = Util.World().get_node_or_null(path)
	if node == null or not node.can_process() or not p.alive(): return false
	var targets: Array[Vector3] = [node.global_position]
	for child in node.get_children():
		if child is CollisionShape3D: targets.push_front(child.global_position)
	for at in targets:
		var direction: Vector3 = at-p.eye.global_position
		p.eye.global_rotation.y = atan2(-direction.x,-direction.z)
		await get_tree().physics_frame; await get_tree().physics_frame
		direction = at-p.cam.global_position
		p.cam.rotation.x = atan2(direction.y,Vector2(direction.x,direction.z).length())
		await get_tree().physics_frame; await get_tree().physics_frame
		p.shapecast_interact.force_shapecast_update(); p.shapecast_item.force_shapecast_update()
		var found = p._find_interact_target()
		print("CAMERA_ORIGINAL_USE requested=",path," actual=",found.get_path() if found != null else "none")
		if found != node: continue
		await _press_use(); await _delay(.25); return true
	return false

func _press_use() -> void:
	var press = InputEventAction.new(); press.action = "use"; press.pressed = true
	Input.parse_input_event(press); await _delay(.12)
	var release = InputEventAction.new(); release.action = "use"; release.pressed = false
	Input.parse_input_event(release)

func _capture(label: String) -> void:
	if DisplayServer.get_name() == "headless": return
	await RenderingServer.frame_post_draw
	if Util.Player() == null: return
	Util.Player().get_viewport().get_texture().get_image().save_png("user://CAMERA_"+str(_world_number)+"_"+label+".png")
