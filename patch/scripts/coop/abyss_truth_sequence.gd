extends Node
const SCENE := "res://scenes/abyss/abyss3.tscn"
const BASE := "ViewportContainer/Viewport/NavigationRegion3D/abyss3"
const Placement = preload("res://scripts/coop/spawn_placement.gd")
var _session_ref: WeakRef
var _source_ref: WeakRef
var _world_ref: WeakRef
var _mode := ""
var _tx: Dictionary = {}
var _members: Array = []
var _votes: Dictionary = {}
var _acks: Dictionary = {}
var _retired: Dictionary = {}
var _recovery := false
var _own_freeze := false
var _mutated := false
var _deadline := 0
var _poll := 0.0
var _hello_nonce := ""
var _hello_done := false
var _hello_at := 0
var _request_pending := ""
var _request_at := 0
var _ui: Label

## Call before preparing any group load. Older co-op snapshots can have a
## matching outer save schema but omit the authored route/geometry phase.
## Inspect cached worlds too: a later return must not resurrect such a state.
static func checkpoint_error(files: Dictionary) -> String:
	var text = files.get("data")
	if not text is String: return "Invalid co-op checkpoint world data."
	var lines: PackedStringArray = text.split("\n")
	if lines.size() < 4: return "Invalid co-op checkpoint world data."
	var parser := JSON.new()
	if parser.parse(lines[3]) != OK or not parser.data is Dictionary: return "Invalid co-op checkpoint world data."
	var worlds: Dictionary = parser.data
	if not worlds.has("abyss3"): return ""
	var saved = worlds.abyss3
	var phase_ok := false
	if saved is Dictionary and saved.get("state") is Array:
		for row in saved.state:
			if not row is Dictionary or not str(row.get("path", "")).ends_with("/" + BASE + "/Seq"): continue
			var state = row.get("_coop_abyss_truth")
			if state is Dictionary and state.get("version") in [1, 1.0] and (state.get("phase") is float or state.get("phase") is int):
				var phase: float = float(state.phase)
				phase_ok = is_finite(phase) and phase >= 0 and phase <= 6 and phase == floor(phase)
			break
	if phase_ok: return ""
	return "此共同存档缺少该区域的合作阶段记录，无法安全恢复。请选择进入该区域前的共同存档。" if TranslationServer.get_locale().begins_with("zh") else "This party checkpoint lacks a supported co-op phase record for this area. Load a party checkpoint from before entering this area."

static func install(session: Node) -> Node:
	var root = session.get_tree().root
	var existing = root.get_node_or_null("CoopAbyssTruth")
	if existing != null:
		existing._session_ref = weakref(session)
		return existing
	var n = load("res://scripts/coop/abyss_truth_sequence.gd").new()
	n.name = "CoopAbyssTruth"
	n._session_ref = weakref(session)
	root.add_child(n)
	return n

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("CoopInventoryTransactions")
	multiplayer.peer_disconnected.connect(_peer_left)
	multiplayer.server_disconnected.connect(_lost_world)
	var layer := CanvasLayer.new()
	layer.layer = 45
	add_child(layer)
	_ui = Label.new()
	_ui.position = Vector2(24, 90)
	_ui.size = Vector2(780, 100)
	_ui.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_ui.add_theme_font_size_override("font_size", 24)
	_ui.add_theme_color_override("font_outline_color", Color.BLACK)
	_ui.add_theme_constant_override("outline_size", 5)
	layer.add_child(_ui)
	L10n.apply_ui_font(_ui)
	_update_ui()

func _session() -> Node: return _session_ref.get_ref() if _session_ref != null else null
func source() -> Node: return _source_ref.get_ref() if _source_ref != null else null
func _world() -> Node: return _world_ref.get_ref() if _world_ref != null else null
func online() -> bool: return _session() != null and _session().is_online()
func is_busy() -> bool: return _recovery or _mode not in ["", "checkpoint"]
func has_active_transactions() -> bool: return not _recovery and _mode != ""
func requires_checkpoint() -> bool: return _recovery
func can_restore_checkpoint() -> bool: return _recovery or not has_active_transactions()

func _cohort() -> String:
	if not online(): return ""
	var b = _session().get_node_or_null("SceneBarrier")
	if b == null: return ""
	return "%s|%s|%d" % [b._scene, b._context, b._epoch if multiplayer.is_server() else b._completed_epoch]

func bind_sequence(n: Node) -> void:
	var next_world = Util.World() if Util.World() != null and Util.World().is_ancestor_of(n) else n.get_parent().get_parent().get_parent().get_parent().get_parent()
	# A freed WeakRef is still a lost world while a commit is unresolved.
	# Inspect that state before replacing either reference or clearing the tx.
	if source() != n or _world() != next_world: _lost_world()
	_source_ref = weakref(n)
	_world_ref = weakref(next_world)
	_hello_nonce = "%d-%08x" % [Time.get_ticks_usec(), randi()]
	_hello_done = multiplayer.is_server()
	if not _recovery: _clear()

func on_checkpoint_restored() -> void:
	_release_control()
	_recovery = false
	_clear()
	_hello_nonce = "%d-%08x" % [Time.get_ticks_usec(), randi()]
	_hello_done = multiplayer.is_server()
	if source() != null: source().apply_phase(source()._coop_phase)

func reset_campaign() -> void:
	on_checkpoint_restored()
	_source_ref = null
	_world_ref = null

func _party() -> Array:
	var list: Array = _session().peers_in_scene().duplicate()
	list.append(multiplayer.get_unique_id())
	list.sort()
	return list

func _actor(peer: int) -> Node:
	return Util.Player() if peer == multiplayer.get_unique_id() else _session().get_remote_players().get(peer)

func _near(peer: int, path: String) -> bool:
	var n = _world().get_node_or_null(path) if _world() != null else null
	var p = _actor(peer)
	return n != null and p != null and p.global_position.distance_to(n.global_position) < (12.0 if n is Area3D else 8.0)

func _blocked() -> bool:
	if not online() or source() == null or _world() != Util.World() or get_tree().paused: return true
	if _session().peers_in_scene().size() != multiplayer.get_peers().size(): return true
	var saves = _session().get_node("MPSaves")
	if saves.saving() or saves.loading(): return true
	for name in ["TravelCoordinator", "SceneBarrier", "RescueCoordinator"]:
		var other = _session().get_node_or_null(name)
		if other != null and ((other.has_method("is_busy") and other.is_busy()) or (other.has_method("is_waiting") and other.is_waiting())): return true
	for group in ["CoopInventoryTransactions", "CoopNarrativeSequences"]:
		for other in get_tree().get_nodes_in_group(group):
			if other != self and other.has_method("is_busy") and other.is_busy(): return true
	return false

func _available() -> bool:
	var p = Util.Player()
	if p != null and p._dead: return preload("res://scripts/coop/presentation_view.gd").dead_ready(p,self)
	if p == null or p.is_reading_messages() or p._is_inventory_open() or p.inventory_control.grabbed_item_data != null: return false
	if p.is_frozen() and not _own_freeze: return false
	return not p.in_focus() and _near(multiplayer.get_unique_id(), str(_tx.path))

func request(n: Node) -> void:
	if _mode != "" or _recovery or not _request_pending.is_empty() or _blocked(): return
	var path: String = str(_world().get_path_to(n))
	var id := "%s:%d-%08x" % [_cohort(), Time.get_ticks_usec(), randi()]
	_request_pending = id
	_request_at = Time.get_ticks_msec()
	if multiplayer.is_server(): _host_request(1, id, path, _cohort())
	else: _request.rpc_id(1, id, path, _cohort())

@rpc("any_peer", "call_remote", "reliable")
func _request(id: String, path: String, cohort: String) -> void:
	if multiplayer.is_server(): _host_request(multiplayer.get_remote_sender_id(), id, path, cohort)

func _descriptor(path: String) -> Dictionary:
	if source() == null: return {}
	var phase: int = source()._coop_phase
	var result := {"old_phase": phase, "phase": phase, "path": path, "action": "door", "destination": ""}
	match path.trim_prefix(BASE + "/"):
		"door8":
			if source().event_enter_door.is_locked: return {}
			result.destination = "DoorApartmentEntrance"
		"DoorApartmentNext":
			if source().door_apartment_next.is_locked: return {}
			match phase:
				0: result.destination = "TeleportCrash"
				1: result.destination = "DoorHospitalEntrance"
				2: result.destination = "DoorApartmentEntrance"; result.action = "first_loop"; result.phase = 3
				3, 4: result.destination = "DoorApartmentEntrance"; result.phase = phase + 1
				5, 6: result.destination = "TeleportAbyss4"; result.phase = 6
		"DoorHospitalNext":
			if phase != 1: return {}
			result.destination = "DoorApartmentEntrance2"
			result.phase = 2
		"DoorApartmentEntrance3":
			if phase < 3: return {}
			result.destination = "DoorApartmentEntrance"
		"TriggerArea":
			if phase != 0: return {}
			result.destination = "Teleport"
			result.phase = 1
			result.action = "lightsoff"
		_: return {}
	if path != BASE + "/" + path.get_file(): return {}
	return result

func _host_request(peer: int, id: String, path: String, cohort: String) -> void:
	if not preload("res://scripts/coop/presentation_view.gd").living_actor(_session(),peer): _send(peer,"_rejected",[id]); return
	if cohort != _cohort() or _mode != "" or _recovery or _retired.has(id) or _blocked() or peer not in _party() or not _near(peer, path):
		print("AbyssTruth: declined ",path," mode=",_mode," near=",_near(peer,path)," blocked=",_blocked()," current_cohort=",cohort==_cohort())
		_send(peer, "_rejected", [id]); return
	var row := _descriptor(path)
	if row.is_empty(): _send(peer, "_rejected", [id]); return
	_mode = "checkpoint"
	_tx = row
	_tx.id = id
	_tx.cohort = cohort
	_session().get_node("MPSaves").ensure_presentation_checkpoint(func(_header, error):
		if _mode != "checkpoint" or _tx.get("id", "") != id: return
		if str(error) != "" or _cohort() != cohort:
			print("AbyssTruth: cannot checkpoint ",path," reason=",error," current_cohort=",cohort==_cohort())
			_send(peer, "_rejected", [id]); _clear(); return
		_members = _party()
		_tx.members = _members.duplicate()
		_publish("_offer", [_tx.duplicate(true)])
	)

@rpc("authority", "call_remote", "reliable")
func _rejected(id: String) -> void:
	if id == _request_pending:
		_request_pending = ""
		Util.simple_message("Gather the party and finish other interactions before continuing.")

@rpc("authority", "call_remote", "reliable")
func _offer(row: Dictionary) -> void:
	if _recovery or source() == null or _world() != Util.World() or row.get("cohort", "") != _cohort() or _retired.has(row.get("id", "")): return
	if _session().get_node("MPSaves").loading() or _session().get_node("SceneBarrier").is_waiting(): return
	if _mode not in ["", "checkpoint"] or int(row.get("old_phase", -1)) != source()._coop_phase: return
	_tx = row.duplicate(true)
	_members = row.members.duplicate()
	_mode = "voting"
	_votes.clear()
	_acks.clear()
	_mutated = false
	_request_pending = ""
	_deadline = Time.get_ticks_msec() + 90000
	_update_ui()

func vote(agree: bool) -> void:
	if _mode != "voting": return
	if agree and not _available():
		Util.simple_message("Gather near the doorway or trigger and close other interfaces."); return
	if multiplayer.is_server(): _host_vote(1, str(_tx.id), agree)
	else: _vote.rpc_id(1, str(_tx.id), agree)

@rpc("any_peer", "call_remote", "reliable")
func _vote(id: String, agree: bool) -> void:
	if multiplayer.is_server(): _host_vote(multiplayer.get_remote_sender_id(), id, agree)

func _host_vote(peer: int, id: String, agree: bool) -> void:
	if _mode != "voting" or id != _tx.get("id", "") or peer not in _members: return
	if not agree: _publish("_cancel", [id]); return
	if not preload("res://scripts/coop/presentation_view.gd").peer_dead(_session(),peer) and not _near(peer, _tx.path): return
	_votes[peer] = true
	if _votes.size() == _members.size():
		if _blocked(): _publish("_cancel", [id]); return
		_publish("_prepare", [id])

@rpc("authority", "call_remote", "reliable")
func _prepare(id: String) -> void:
	if _mode != "voting" or id != _tx.get("id", ""): return
	var ok := _available()
	_mode = "preparing"
	_deadline = Time.get_ticks_msec() + 12000
	if ok: Util.Player().freeze(); _own_freeze = true
	if multiplayer.is_server(): _host_prepared(1, id, ok)
	else: _prepared.rpc_id(1, id, ok)

@rpc("any_peer", "call_remote", "reliable")
func _prepared(id: String, ok: bool) -> void:
	if multiplayer.is_server(): _host_prepared(multiplayer.get_remote_sender_id(), id, ok)

func _host_prepared(peer: int, id: String, ok: bool) -> void:
	if _mode != "preparing" or id != _tx.get("id", "") or peer not in _members: return
	if not ok: _publish("_cancel", [id]); return
	_acks[peer] = true
	if _acks.size() != _members.size(): return
	_acks.clear()
	var dest: Node3D = source().get_parent().get_node(_tx.destination)
	var origin: Vector3 = dest.global_position
	if _tx.action != "lightsoff": origin -= Util.get_forward(dest)
	var positions := {}
	for member in _members: positions[member] = origin
	positions = Placement.plan(Util.Player(), positions)
	var water_positions := {}
	if _tx.action == "first_loop":
		for member in _members: water_positions[member] = source().teleport_booze.global_position
		water_positions = Placement.plan(Util.Player(), water_positions)
	_publish("_commit", [id, positions, water_positions])

func _current(id: String) -> bool:
	return not _recovery and _mode == "presenting" and _tx.get("id", "") == id and source() != null and _world() == Util.World()

@rpc("authority", "call_remote", "reliable")
func _commit(id: String, positions: Dictionary, water_positions: Dictionary) -> void:
	if _mode != "preparing" or _tx.get("id", "") != id or _recovery: return
	_mode = "presenting"
	preload("res://scripts/coop/presentation_view.gd").begin(Util.Player(),self)
	_mutated = true
	_deadline = Time.get_ticks_msec() + 35000
	var action: String = _tx.action
	var source_door = _world().get_node_or_null(_tx.path)
	if source_door is DoorTeleport and source_door.open_sound: Util.play_sound(source_door.open_sound)
	Util.screen_fade_in()
	Util.Player().start_door_transit(0.7)
	if action == "first_loop": source().begin_first_loop()
	await get_tree().create_timer(0.5, false).timeout
	if not _current(id): return
	if action != "first_loop": source().apply_phase(int(_tx.phase))
	_move(positions)
	Util.screen_fade_out()
	_release_control()
	if action == "lightsoff": source().original_lightsoff_tail()
	if action == "first_loop":
		await get_tree().create_timer(4.5, false).timeout
		if not _current(id): return
		source().blood_rise()
		await get_tree().create_timer(15.0, false).timeout
		if not _current(id): return
		source().apply_phase(3)
		_move(water_positions)
		source().finish_blood()
		await get_tree().create_timer(0.1, false).timeout
		if not _current(id): return
		Util.Player().set_in_water(true, Color(175.702, 146.447, 0.139, 0.18))
	if multiplayer.is_server(): _host_presented(1, id)
	else: _presented.rpc_id(1, id)

func _move(positions: Dictionary) -> void:
	var p = Util.Player()
	var mine := multiplayer.get_unique_id()
	if p == null or not positions.get(mine) is Vector3: return
	p.global_position = positions[mine]
	p.velocity = Vector3.ZERO
	p.start_door_arrival_grace()
	var dest = source().get_parent().get_node(_tx.destination)
	if _tx.action == "lightsoff": p.eye.global_rotation = dest.global_rotation
	elif "destination_rotation_y" in dest and dest.destination_rotation_y > 0: p.eye.global_rotation_degrees.y = dest.destination_rotation_y

@rpc("any_peer", "call_remote", "reliable")
func _presented(id: String) -> void:
	if multiplayer.is_server(): _host_presented(multiplayer.get_remote_sender_id(), id)

func _host_presented(peer: int, id: String) -> void:
	if not _current(id) or peer not in _members: return
	_acks[peer] = true
	if _acks.size() == _members.size(): _publish("_settled", [id])

@rpc("authority", "call_remote", "reliable")
func _settled(id: String) -> void:
	if not _current(id): return
	_clear()

@rpc("authority", "call_remote", "reliable")
func _cancel(id: String) -> void:
	if id != _tx.get("id", ""): return
	if _mutated: _recover(id); return
	_clear()

@rpc("authority", "call_remote", "reliable")
func _recover(id: String) -> void:
	if id != _tx.get("id", ""): return
	preload("res://scripts/coop/presentation_view.gd").end(Util.Player(),self)
	_recovery = true
	_mode = ""
	_request_pending = ""
	_release_control()
	if source() != null: source().abort_presentation()
	_update_ui()

func _release_control() -> void:
	if _own_freeze and Util.Player() != null: Util.Player().unfreeze()
	_own_freeze = false

func _clear() -> void:
	preload("res://scripts/coop/presentation_view.gd").end(Util.Player(),self)
	_release_control()
	if not str(_tx.get("id", "")).is_empty(): _retired[_tx.id] = true
	_tx.clear()
	_members.clear()
	_votes.clear()
	_acks.clear()
	_mode = ""
	_mutated = false
	_request_pending = ""
	_update_ui()

func _lost_world() -> void:
	if _recovery or _mode == "": return
	if _mode in ["checkpoint", "voting"]: _clear()
	else: _recover(str(_tx.get("id", "")))

func _peer_left(_peer: int) -> void:
	if online() and multiplayer.is_server() and _mode != "":
		_publish("_cancel" if _mode in ["checkpoint", "voting"] else "_recover", [str(_tx.id)])

func _process(delta: float) -> void:
	_poll += delta
	if _poll < 0.15: return
	_poll = 0.0
	if not online() or _world() == null or _world() != Util.World(): _lost_world(); return
	if not _request_pending.is_empty() and Time.get_ticks_msec() - _request_at > 12000: _request_pending = ""
	if not multiplayer.is_server() and not _hello_done and _mode == "" and not _blocked() and Time.get_ticks_msec() >= _hello_at:
		_hello.rpc_id(1, _hello_nonce, _cohort())
		_hello_at = Time.get_ticks_msec() + 1500
	if not multiplayer.is_server(): return
	if _mode not in ["", "checkpoint"] and _party() != _members:
		_publish("_cancel" if not _mutated else "_recover", [str(_tx.id)]); return
	if _mode in ["voting", "preparing", "presenting"] and Time.get_ticks_msec() > _deadline:
		_publish("_recover" if _mutated else "_cancel", [str(_tx.id)])

@rpc("any_peer", "call_remote", "reliable")
func _abort(id: String) -> void:
	if multiplayer.is_server() and _mode == "presenting" and id == _tx.get("id", "") and multiplayer.get_remote_sender_id() in _members: _publish("_recover", [id])

@rpc("any_peer", "call_remote", "reliable")
func _hello(nonce: String, cohort: String) -> void:
	if not multiplayer.is_server() or source() == null or cohort != _cohort() or multiplayer.get_remote_sender_id() not in _party(): return
	_welcome.rpc_id(multiplayer.get_remote_sender_id(), nonce, cohort, source()._coop_phase, _recovery)

@rpc("authority", "call_remote", "reliable")
func _welcome(nonce: String, cohort: String, phase: int, recovery: bool) -> void:
	if nonce != _hello_nonce or cohort != _cohort() or source() == null or _mode != "": return
	_hello_done = true
	if recovery: _recovery = true; _update_ui()
	elif not _recovery: source().apply_phase(phase)

func _send(peer: int, method: String, args: Array) -> void:
	if peer == multiplayer.get_unique_id(): callv(method, args)
	elif peer in multiplayer.get_peers(): callv("rpc_id", [peer, method] + args)

func _publish(method: String, args: Array) -> void:
	for peer in _members:
		if peer != multiplayer.get_unique_id(): _send(peer, method, args)
	callv(method, args)

func _input(event: InputEvent) -> void:
	if preload("res://scripts/coop/ui_input_guard.gd").text_entry_active(get_tree()): return
	if not event is InputEventKey or not event.pressed or event.echo: return
	if _mode == "voting" and event.keycode in [KEY_F6, KEY_F7]:
		get_viewport().set_input_as_handled()
		vote(event.keycode == KEY_F6)
	elif _mode == "presenting" and event.keycode == KEY_F7:
		get_viewport().set_input_as_handled()
		if multiplayer.is_server(): _publish("_recover", [str(_tx.id)])
		else: _abort.rpc_id(1, str(_tx.id))

func _update_ui() -> void:
	if _ui == null: return
	var zh := TranslationServer.get_locale().begins_with("zh")
	_ui.visible = _recovery or _mode in ["voting", "presenting"]
	if _recovery: _ui.text = "这段流程已中断。F10：全队恢复开始前的检查点。" if zh else "Sequence interrupted. F10: restore the party checkpoint before this step."
	elif _mode == "voting": _ui.text = "请在入口集合，准备好后每人按 F6；F7 取消。未确认的队友不会被跳过。" if zh else "Gather near the entrance. Everyone presses F6 when ready; F7 cancels. Waiting for every teammate."
	else: _ui.text = "共同经历原场景流程；F7 中断并恢复全队检查点。" if zh else "The original scene sequence is playing. F7 interrupts for party checkpoint recovery."
