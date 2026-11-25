extends Node
## PRIVATE unified-batch control/observation autoload. Never install normally.
## Authored interface calls only; no position, inventory, HP, puzzle or FS edits.
const Readiness = preload("res://scripts/coop/world_readiness.gd")
const FIELDS := ["_phase", "_kind", "_failed", "_actor", "_waiting", "_revision", "_epoch", "_pending", "_serial", "_ack", "_settling", "_lease_holder", "_lease_generation", "_lease_confirmed", "_ready_peers", "_peers", "_solved", "interaction_order", "_is_ignited", "_ignited_incense_count", "_agreed_to_leave", "_current_question_index", "_talked_to_times", "_completion_pending", "_leave_running", "_crossing", "_venue_pending", "_venue_failed", "_sentenced", "_coop_in_trial", "is_locked", "is_blocked", "_disabled"]
const WATCH := ["incense", "occult", "psyche", "masked_fear", "masked_sorrow", "masked_servant", "sequence_chapel", "venue_wrath"]
var _enabled := false
var _role := ""
var _expected := 2
var _mailbox := "user://venue_batch_commands.json"
var _roles := {}
var _last_seq := 0
var _active_seq := 0
var _replies := {}
var _seen := {}
var _running := false
var _blocked := false
var _poll := 0.0
var _rows: Array = []
var _session: Node
var _assertions := 0
var _had_failure := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for arg in OS.get_cmdline_user_args():
		if arg == "--venue-case=control": _enabled = true
		elif arg.begins_with("--venue-role="): _role = arg.get_slice("=", 1)
		elif arg.begins_with("--venue-members="): _expected = int(arg.get_slice("=", 1))
		elif arg.begins_with("--venue-commands="): _mailbox = arg.trim_prefix("--venue-commands=")
	if not _enabled: set_process(false)
func _process(delta: float) -> void:
	_poll += delta
	if _poll < 0.5 or not _enabled: return
	_poll = 0.0
	_session = get_node_or_null("/root/MPSession")
	if _session == null or not _session.is_online() or _role == "": return
	if not multiplayer.is_server():
		_register.rpc_id(1, _role)
		return
	_roles[1] = _role
	if _running or not _roster_ready() or not FileAccess.file_exists(_mailbox): return
	var document = JSON.parse_string(FileAccess.get_file_as_string(_mailbox))
	if not document is Dictionary: return
	for step in document.get("steps", []):
		if not step is Dictionary or int(step.get("seq", 0)) <= _last_seq: continue
		if _blocked and str(step.get("op", "")) not in ["snapshot", "resume", "finish"]: return
		_last_seq = int(step.seq)
		_running = true
		_run_step.call_deferred(step)
		break
@rpc("any_peer", "call_remote", "reliable")
func _register(role: String) -> void:
	if not multiplayer.is_server(): return
	var peer = multiplayer.get_remote_sender_id()
	if peer in multiplayer.get_peers() and role in ["guest1", "guest2", "guest3"]: _roles[peer] = role
func _roster_ready() -> bool:
	var peers: Array = [1]
	peers.append_array(multiplayer.get_peers())
	if peers.size() != _expected or _expected not in [2, 4]: return false
	var names := []
	for peer in peers:
		if not _roles.has(peer) or _roles[peer] in names: return false
		names.append(_roles[peer])
	return true
func _delay(seconds: float) -> void: await get_tree().create_timer(seconds, true).timeout
func _run_step(step: Dictionary) -> void:
	var op = str(step.get("op", ""))
	var ok := true
	var detail = ""
	_active_seq = int(step.seq)
	_replies.clear()
	if op == "finish":
		var passed = not _had_failure and _assertions >= int(step.get("minimum_assertions", 1)) and _roster_ready()
		_finish.rpc(passed, _assertions)
		return
	if op == "resume": _blocked = false
	elif op == "wait": await _delay(clampf(float(step.get("seconds", 0)), 0, 60))
	elif op in ["save", "load"]:
		ok = await _checkpoint(step)
	else:
		var targets := []
		for peer in _roles:
			if (peer == 1 or peer in multiplayer.get_peers()) and (str(step.get("role", "all")) == "all" or _roles[peer] == str(step.role)): targets.append(peer)
		if targets.is_empty(): ok = false; detail = "role absent"
		for peer in targets:
			if peer == 1: _command(step)
			else: _command.rpc_id(peer, step)
		var deadline = Time.get_ticks_msec() + int(clampf(float(step.get("timeout", 12)), 1, 180) * 1000)
		while _replies.size() < targets.size() and Time.get_ticks_msec() < deadline: await _delay(0.05)
		if _replies.size() != targets.size(): ok = false; detail = "missing peer receipt"
		for peer in targets:
			if not _replies.has(peer) or not bool(_replies[peer].get("accepted", false)): ok = false
		if op == "assert" and ok:
			if not bool(step.get("same", false)) and not step.has("equals"): ok = false
			else: _assertions += 1
			var path = str(step.get("field", ""))
			var values := []
			for peer in targets: values.append(_at(_replies[peer].snapshot, path))
			if bool(step.get("same", false)):
				for value in values:
					if value == null or value != values[0]: ok = false
			if step.has("equals"):
				for value in values:
					if value != step.equals: ok = false
			detail = "assert " + path + " = " + str(values)
	var row = {"seq":_active_seq,"step":step,"accepted":ok,"detail":detail,"replies":_replies.duplicate(true),"at_ms":Time.get_ticks_msec()}
	_rows.append(row)
	var file = FileAccess.open("user://venue_batch_results.json", FileAccess.WRITE)
	if file != null: file.store_string(JSON.stringify(_clean(_rows), "  ")); file.close()
	print("VENUE_BATCH_STEP ", JSON.stringify(_clean(row)))
	# Interface delivery != gameplay success. Only explicit assertions assess results.
	if not ok:
		_blocked = true
		_had_failure = true
		print("VENUE_BATCH_FAILURE seq=", _active_seq, " ", detail)
	_running = false
@rpc("authority", "call_local", "reliable")
func _finish(passed: bool, assertions: int) -> void:
	print("VENUE_BATCH_PASS" if passed else "VENUE_BATCH_FAIL", " role=", _role, " explicit_assertions=", assertions)
	get_tree().quit(0 if passed else 2)
func _at(data: Variant, path: String) -> Variant:
	var value = data
	for key in path.split("|"):
		if not value is Dictionary or not value.has(key): return null
		value = value[key]
	return value
@rpc("authority", "call_remote", "reliable")
func _command(step: Dictionary) -> void:
	var seq = int(step.get("seq", 0))
	if _seen.has(seq):
		_send_reply(seq, _seen[seq])
		return
	var result = {"accepted":false,"reason":"unsupported command"}
	var op = str(step.get("op", ""))
	var world = Util.World()
	var p = Util.Player()
	var observed = op in ["snapshot", "assert"]
	var valid = observed or (world != null and str(step.get("scene", "")) == world.scene_file_path and Readiness.ready(_session, world) and p != null and not p._dead)
	if not valid: result.reason = "exact scene/player/readiness precondition missing"
	elif observed: result = {"accepted":true,"reason":"observation only"}
	elif op == "interact":
		var target = world.get_node_or_null(str(step.get("path", "")))
		if target is Node3D and target.has_method("interact") and p.global_position.distance_to(target.global_position) <= 4.0:
			var ray = PhysicsRayQueryParameters3D.create(p.eye.global_position, target.global_position, 1)
			ray.exclude = [p.get_rid()]
			var hit = p.get_world_3d().direct_space_state.intersect_ray(ray)
			var clear = hit.is_empty() or hit.collider == target or target.is_ancestor_of(hit.collider) or hit.collider.is_ancestor_of(target)
			if clear:
				target.interact()
				result = {"accepted":true,"reason":"original interact interface; not target-selection/navigation proof"}
			else: result.reason = "original world wall blocks interaction"
		else: result.reason = "original interact target missing or actor not at actual reachable approach"
	elif op == "advance":
		var hud = Util.HUD()
		if p.is_reading_messages() and not hud._use_choice:
			hud.next_message()
			result = {"accepted":true,"reason":"one original HUD next_message"}
		elif p.is_reading_messages() and hud.messages.size() > 1:
			hud.next_message()
			result = {"accepted":true,"reason":"original pre-choice line"}
		else: result.reason = "no pending line or choice must be explicit"
	elif op == "choice":
		var hud = Util.HUD()
		var wanted = int(step.get("index", -1))
		var visible_choices := 0
		for container in hud.message_choices_containers:
			if container.visible: visible_choices += 1
		if p.is_reading_messages() and hud._use_choice and hud.messages.size() <= 1 and wanted >= 0 and wanted < visible_choices:
			for i in visible_choices:
				if hud._message_choice_idx == wanted: break
				hud.next_choice(true)
			hud.confirm_choice()
			result = {"accepted":true,"reason":"original visible choice selected and confirmed"}
		else: result.reason = "original visible choices not ready"
	elif op == "vote":
		var key = KEY_F6 if bool(step.get("agree", true)) else KEY_F7
		var event = InputEventKey.new()
		event.keycode = key; event.pressed = true; Input.parse_input_event(event)
		await _delay(0.08)
		event = InputEventKey.new(); event.keycode = key; event.pressed = false; Input.parse_input_event(event)
		result = {"accepted":true,"reason":"actual F6/F7 input; phase outcome requires assertion"}
	result.snapshot = _snapshot()
	_seen[seq] = result
	_send_reply(seq, result)
func _send_reply(seq: int, result: Dictionary) -> void:
	if multiplayer.is_server(): _replies[1] = result
	else: _reply.rpc_id(1, seq, result)
@rpc("any_peer", "call_remote", "reliable")
func _reply(seq: int, result: Dictionary) -> void:
	if multiplayer.is_server() and seq == _active_seq: _replies[multiplayer.get_remote_sender_id()] = result
func _snapshot() -> Dictionary:
	var world = Util.World()
	var p = Util.Player()
	var state = {"role":_role,"scene":world.scene_file_path if world != null else "","world_instance":world.get_instance_id() if world != null else 0,"ready":Readiness.ready(_session, world),"nodes":{},"player":{},"at_ms":Time.get_ticks_msec()}
	if p != null:
		var camera = p.get_viewport().get_camera_3d()
		var items := {}
		for item in p.inventory_data.item_datas.values(): items[item.unique_name] = int(items.get(item.unique_name, 0)) + (int(item.quantity) if item.is_stackable else 1)
		var keys := {}
		for item in p.inventory_data.keychain_item_datas: keys[item.unique_name] = int(keys.get(item.unique_name, 0)) + (int(item.quantity) if item.is_stackable else 1)
		state.player = {"position":p.global_position,"hp":p.get_health(),"dead":p._dead,"frozen":p.is_frozen(),"reading":p.is_reading_messages(),"focus":str(p._focus_object.get_path()) if is_instance_valid(p._focus_object) else "","camera":str(camera.get_path()) if camera != null else "","items":items,"choices":[]}
		for label in Util.HUD().message_choices_text: state.player.choices.append(label.text)
		state.player.messages_remaining = Util.HUD().messages.size()
		state.player.choice_mode = Util.HUD()._use_choice
		state.player.keychain = keys
	if world != null:
		for n in world.find_children("*", "", true, false):
			var script = n.get_script()
			if script == null: continue
			var included := false
			for needle in WATCH:
				if needle in script.resource_path: included = true
			if not included: continue
			var values = {"script":script.resource_path,"process_mode":n.process_mode}
			for property in FIELDS:
				if property in n: values[property] = n.get(property)
			if n is Node3D: values.position = n.global_position; values.rotation = n.global_rotation; values.visible = n.is_visible_in_tree()
			if n.has_method("is_busy"): values.busy = n.is_busy()
			if n.has_method("_angles"): values.angles = n._angles()
			state.nodes[str(world.get_path_to(n))] = values
	return _clean(state)
func _clean(value: Variant) -> Variant:
	if value is Vector3: return [value.x, value.y, value.z]
	if value is Dictionary:
		var clean := {}
		for key in value: clean[str(key)] = _clean(value[key])
		return clean
	if value is Array:
		var clean := []
		for child in value: clean.append(_clean(child))
		return clean
	return value
func _checkpoint(step: Dictionary) -> bool:
	var saves = _session.get_node_or_null("MPSaves")
	if saves == null or not step.has("slot"): return false
	var slot = int(step.slot)
	if slot < 0 or slot >= G.NUM_SAVE_SLOTS: return false
	if str(step.op) == "save":
		var result := []
		saves.save(slot, func(header, error): result.assign([header, error]))
		var deadline = Time.get_ticks_msec() + 25000
		while result.is_empty() and Time.get_ticks_msec() < deadline: await _delay(0.1)
		_replies[1] = {"save_callback":result,"snapshot":_snapshot()}
		if result.is_empty(): return false
		return (str(result[1]) != "") if bool(step.get("expect_rejected", false)) else (str(result[1]) == "" and str(result[0]) != "")
	var old_world = weakref(Util.World()) if Util.World() != null else null
	if not saves.load_slot(slot): return false
	var deadline = Time.get_ticks_msec() + 180000
	while Time.get_ticks_msec() < deadline:
		await _delay(0.1)
		if Util.World() != null and (old_world == null or Util.World() != old_world.get_ref()) and not saves.loading() and Readiness.ready(_session, Util.World()): return true
	return false
