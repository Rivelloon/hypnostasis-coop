extends Node
## Only the author's final map. No reward injection or ending presentation rewrite.
const MAP := "res://scenes/abyss/abyss4.tscn"
const VIEW := "ViewportContainer/Viewport/"
const BRANCHES := ["enter_hell", "enter_heaven", "ladder_drop"]
const ROUTES := {"exit1": "enter_hell", "exit2": "enter_heaven", "ascend": "ladder_drop"}
var _session_ref: WeakRef
var _world_ref: WeakRef
var _id := ""
var _kind := ""
var _mode := ""
var _cohort_id := ""
var _members: Array = []
var _votes: Dictionary = {}
var _acks: Dictionary = {}
var _retired: Dictionary = {}
var _branch := ""
var _hard_policy := 0
var _deadline := 0
var _recovery := false
var _own_freeze := false
var _held_player: Node
var _was_frozen := false
var _local_done := false
var _dialogue_opened := false
var _request_pending := false
var _hello_nonce := ""
var _hello_done := false
var _poll := 0.0
var _presentation_started := 0
var _gate_queued := false
var _exit_events: Dictionary = {}
var _ui: Label

static func checkpoint_error(files: Dictionary) -> String:
	var text = files.get("data")
	if not text is String: return "Invalid co-op checkpoint world data."
	var lines: PackedStringArray = text.split("\n")
	if lines.size() < 4: return "Invalid co-op checkpoint world data."
	var parser := JSON.new()
	if parser.parse(lines[3]) != OK or not parser.data is Dictionary: return "Invalid co-op checkpoint world data."
	var worlds: Dictionary = parser.data
	if not worlds.has("abyss4"): return ""
	var cached = worlds.abyss4
	var root_count := 0
	var valid_root := false
	if cached is Dictionary and cached.get("state") is Array:
		for row in cached.state:
			if not row is Dictionary or str(row.get("path", "")) != "/root/World": continue
			root_count += 1
			var version = row.get("_coop_schema")
			valid_root = (version is int or version is float) and float(version) == 1.0 and row.get("_coop_branch") is String and row._coop_branch in ["", "enter_hell", "enter_heaven", "ladder_drop"] and row.get("_coop_gate_open") is bool and row.get("_has_entered_arena") is bool
	if root_count == 1 and valid_root: return ""
	return "此共同存档缺少该区域的合作分支记录，无法安全恢复。请选择进入该区域前的共同存档。" if TranslationServer.get_locale().begins_with("zh") else "This party checkpoint lacks a supported co-op branch record for this area. Load a party checkpoint from before entering this area."

static func install(session: Node) -> Node:
	var root: Node = session.get_tree().root
	var old: Node = root.get_node_or_null("CoopJudgementSequence")
	if old != null:
		old._session_ref = weakref(session)
		return old
	var node: Node = load("res://scripts/coop/judgement_sequence.gd").new()
	node.name = "CoopJudgementSequence"
	node._session_ref = weakref(session)
	root.add_child(node)
	return node

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("CoopInventoryTransactions")
	multiplayer.peer_disconnected.connect(_peer_left)
	multiplayer.server_disconnected.connect(_server_left)
	var layer := CanvasLayer.new(); layer.layer = 48; add_child(layer)
	_ui = Label.new(); _ui.position = Vector2(24, 90); _ui.size = Vector2(850, 90)
	_ui.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_ui.add_theme_font_size_override("font_size", 23)
	_ui.add_theme_color_override("font_outline_color", Color.BLACK)
	_ui.add_theme_constant_override("outline_size", 5)
	layer.add_child(_ui); L10n.apply_ui_font(_ui); _update_ui()

func _session() -> Node: return _session_ref.get_ref() if _session_ref != null else null
func _world() -> Node: return _world_ref.get_ref() if _world_ref != null else null
func online() -> bool: return _session() != null and _session().is_online()
func is_busy() -> bool: return _recovery or _mode not in ["", "checkpoint", "departing"]
func has_active_transactions() -> bool: return not _recovery and _mode not in ["", "checkpoint", "departing"]
func requires_checkpoint() -> bool: return _recovery
func can_restore_checkpoint() -> bool: return not has_active_transactions()
func _nonce() -> String: return "%d-%08x" % [Time.get_ticks_usec(), randi()]

func _cohort() -> String:
	if not online(): return ""
	var b: Node = _session().get_node("SceneBarrier")
	return "%s|%s|%d" % [b._scene, b._context, b._epoch if multiplayer.is_server() else b._completed_epoch]

func bind_world(world: Node) -> void:
	if world.scene_file_path != MAP: return
	if _world() != world and has_active_transactions(): _recover_local()
	_world_ref = weakref(world)
	# The original scene already restores this gate for a genuinely dead boss.
	if multiplayer.is_server() and world.wrath.dead(): world._coop_gate_open = true
	_hello_nonce = _nonce(); _hello_done = multiplayer.is_server()
	if not _recovery: _clear()
	_exit_events.clear()
	for row in [["exit1", "TriggerArea"], ["exit2", "TriggerArea2"]]:
		var trigger: Node = world.get_node(VIEW + row[1])
		_exit_events[row[0]] = trigger.event_entered
		var callback := Event.new(); callback.persist = false
		callback._callback = func(): request(str(row[0]))
		trigger.add_child(callback); trigger.event_entered = callback
	world._coop_restore_geometry()
	_update_ui()

func _clear() -> void:
	if not _id.is_empty(): _retired[_id] = true
	_id = ""; _kind = ""; _mode = ""; _cohort_id = ""
	_members.clear(); _votes.clear(); _acks.clear()
	_branch = ""; _deadline = 0; _local_done = false
	_dialogue_opened = false; _request_pending = false
	_presentation_started = 0

func on_checkpoint_restored() -> void:
	_release_control(); _recovery = false; _clear()
	if _world() != null: _world()._coop_restore_geometry()
	_update_ui()

func reset_campaign() -> void:
	on_checkpoint_restored()
	_world_ref = null; _exit_events.clear(); _gate_queued = false
	_update_ui()

func _party() -> Array:
	var result: Array = _session().peers_in_scene().duplicate()
	result.append(multiplayer.get_unique_id()); result.sort(); return result

func _actor(peer: int) -> Node:
	return Util.Player() if peer == multiplayer.get_unique_id() else _session().get_remote_players().get(peer)

func _anchor(kind: String) -> Node3D:
	if _world() == null: return null
	var paths := {"arena": "DoorArena", "judgement": "statue1/StaticBody3D2", "exit1": "TriggerArea", "exit2": "TriggerArea2", "ascend": "NavigationRegion3D/ladder/StaticBody3D"}
	return _world().get_node_or_null(VIEW + str(paths.get(kind, "missing")))

func _near(peer: int, kind: String) -> bool:
	var actor: Node = _actor(peer); var anchor: Node3D = _anchor(kind)
	if not is_instance_valid(actor) or anchor == null: return false
	return actor.global_position.distance_squared_to(anchor.global_position) <= 100.0

func _available(kind: String) -> bool:
	var p = Util.Player()
	if p != null and p._dead: return preload("res://scripts/coop/presentation_view.gd").dead_ready(p,self)
	return p != null and not p.is_reading_messages() and not p._is_inventory_open() and not p.in_focus() and (not p.is_frozen() or _own_freeze) and p.inventory_control.grabbed_item_data == null and _near(multiplayer.get_unique_id(), kind)

func _blocked() -> bool:
	if not online() or _world() == null or _world() != Util.World() or get_tree().paused: return true
	if _party().size() != multiplayer.get_peers().size() + 1: return true
	var saves: Node = _session().get_node("MPSaves")
	if saves.saving() or saves.loading(): return true
	for name in ["TravelCoordinator", "RescueCoordinator", "SceneBarrier"]:
		var other: Node = _session().get_node_or_null(name)
		if other != null and ((other.has_method("is_busy") and other.is_busy()) or (other.has_method("is_waiting") and other.is_waiting())): return true
	for group in ["CoopInventoryTransactions", "CoopNarrativeSequences"]:
		for other in get_tree().get_nodes_in_group(group):
			if other != self and other.has_method("is_busy") and other.is_busy(): return true
	return false

func handle_emit(world: Node, output: String) -> bool:
	if not online() or world != _world(): return false
	match output:
		"door_arena_warning", "enter_arena": request("arena"); return true
		"judgement_dialogue", "judgement": request("judgement"); return true
		"ascend", "do_ascend": request("ascend"); return true
		"open_judgement_door":
			if multiplayer.is_server():
				_gate_queued = true
				if _mode == "": _publish("_open_gate", [_cohort()])
			return true
	return false

func request(kind: String) -> void:
	if kind not in ["arena", "judgement", "exit1", "exit2", "ascend"] or _recovery or not _available(kind): return
	if _mode == "voting" and _kind == kind:
		if kind in ["arena", "judgement"]: _show_choice()
		return
	if _mode != "" or _request_pending or _blocked(): return
	if kind == "judgement" and not str(_world()._coop_branch).is_empty(): return
	if ROUTES.has(kind) and _world()._coop_branch != ROUTES[kind]: return
	_request_pending = true
	if multiplayer.is_server(): _host_request(1, kind, _cohort())
	else: _request.rpc_id(1, kind, _cohort())

@rpc("any_peer", "call_remote", "reliable")
func _request(kind: String, cohort: String) -> void:
	if multiplayer.is_server(): _host_request(multiplayer.get_remote_sender_id(), kind, cohort)

func _host_request(peer: int, kind: String, cohort: String) -> void:
	if kind not in ["arena", "judgement", "exit1", "exit2", "ascend"]: return
	if not preload("res://scripts/coop/presentation_view.gd").living_actor(_session(),peer): _decline_peer(peer); return
	if cohort != _cohort() or _mode != "" or _blocked() or _recovery or peer not in _party(): _decline_peer(peer); return
	if kind == "judgement" and not str(_world()._coop_branch).is_empty(): _decline_peer(peer); return
	if ROUTES.has(kind) and _world()._coop_branch != ROUTES[kind]: _decline_peer(peer); return
	for member in _party():
		if not preload("res://scripts/coop/presentation_view.gd").peer_dead(_session(),int(member)) and not _near(int(member), kind): _decline_peer(peer); return
	_mode = "checkpoint"
	var world_ref := weakref(_world()); var party := _party(); var generation := _nonce()
	_id = generation
	_session().get_node("MPSaves").ensure_presentation_checkpoint(func(_header, error):
		if _id != generation or _mode != "checkpoint" or _world() != world_ref.get_ref(): return
		if not str(error).is_empty() or _party() != party:
			_clear(); _decline_peer(peer); return
		_publish("_offer", [generation, kind, cohort, party, peer]))

func _decline_peer(peer: int) -> void:
	if peer == multiplayer.get_unique_id(): _declined()
	else: _declined.rpc_id(peer)

@rpc("authority", "call_remote", "reliable")
func _declined() -> void:
	_request_pending = false
	Util.simple_message(_text("请等全队到达这里，并结束其它操作后再继续。", "Wait for everyone to gather here and finish other actions before continuing."))

@rpc("authority", "call_remote", "reliable")
func _offer(id: String, kind: String, cohort: String, members: Array, initiator: int) -> void:
	if _world() != Util.World() or _recovery or _retired.has(id) or cohort != _cohort() or _mode not in ["", "checkpoint"]: return
	if _session().get_node("MPSaves").loading() or _session().get_node("SceneBarrier").is_waiting(): return
	_id = id; _kind = kind; _cohort_id = cohort; _members = members.duplicate()
	_mode = "voting"; _votes.clear(); _acks.clear(); _deadline = 0
	_request_pending = false; _dialogue_opened = false; _local_done = false
	_update_ui()
	if multiplayer.get_unique_id() == initiator and kind in ["arena", "judgement"]: _show_choice()

func _event(agree: bool) -> Event:
	var callback := Event.new(); callback.persist = false; callback.one_shot = true
	var id := _id; var kind := _kind
	callback._callback = func(): _choice.call_deferred(id, kind, agree)
	add_child(callback)
	return callback

func _show_choice() -> void:
	if get_tree().paused or _mode != "voting" or _dialogue_opened or not _available(_kind): return
	preload("res://scripts/coop/presentation_view.gd").begin(Util.Player(),self)
	_dialogue_opened = true
	_world()._coop_show_dialogue(_kind, _event(true), _event(false))

func _choice(id: String, kind: String, agree: bool) -> void:
	if id != _id or kind != _kind or _world() != Util.World(): return
	if _mode == "voting":
		if multiplayer.is_server(): _host_vote(1, id, agree)
		else: _vote.rpc_id(1, id, agree)
	elif _mode == "exit_reading":
		if not agree:
			if multiplayer.is_server(): _host_vote(1, id, false)
			else: _vote.rpc_id(1, id, false)
			return
		_local_done = true
		if multiplayer.is_server(): _host_done(1, id)
		else: _done.rpc_id(1, id)

@rpc("any_peer", "call_remote", "reliable")
func _vote(id: String, agree: bool) -> void:
	if multiplayer.is_server(): _host_vote(multiplayer.get_remote_sender_id(), id, agree)

func _host_vote(peer: int, id: String, agree: bool) -> void:
	if id != _id or peer not in _members or _cohort_id != _cohort(): return
	if _mode == "exit_reading" and _kind == "ascend" and _hard_policy == 2 and not agree and not _acks.has(peer):
		_publish("_cancel", [id])
		return
	if _mode != "voting": return
	if not agree: _publish("_cancel", [id]); return
	if not preload("res://scripts/coop/presentation_view.gd").peer_dead(_session(),peer) and not _near(peer, _kind): return
	_votes[peer] = true; _publish("_progress", [id, _votes.keys()])
	if _votes.size() == _members.size() and not _blocked(): _publish("_prepare", [id])

@rpc("authority", "call_remote", "reliable")
func _progress(id: String, peers: Array) -> void:
	if id != _id or _mode != "voting": return
	_votes.clear()
	for peer in peers: _votes[peer] = true
	_update_ui()

@rpc("authority", "call_remote", "reliable")
func _prepare(id: String) -> void:
	if id != _id or _mode != "voting" or _cohort_id != _cohort(): return
	var ok := _available(_kind)
	_mode = "preparing"; _acks.clear(); _deadline = Time.get_ticks_msec() + 16000
	if ok:
		_held_player = Util.Player(); _was_frozen = _held_player.is_frozen()
		_held_player.freeze(); _own_freeze = true
	if multiplayer.is_server(): _host_prepared(1, id, ok)
	else: _prepared.rpc_id(1, id, ok)
	_update_ui()

@rpc("any_peer", "call_remote", "reliable")
func _prepared(id: String, ok: bool) -> void:
	if multiplayer.is_server(): _host_prepared(multiplayer.get_remote_sender_id(), id, ok)

func _host_prepared(peer: int, id: String, ok: bool) -> void:
	if id != _id or _mode != "preparing" or peer not in _members: return
	if not ok: _publish("_cancel", [id]); return
	_acks[peer] = true
	if _acks.size() != _members.size(): return
	var branch: String = _world()._coop_author_branch() if _kind == "judgement" else ""
	var hard_policy := 0
	if _kind == "ascend":
		hard_policy = 1 if Util.has_defeated_dark_beast() else 2
	_publish("_present", [id, branch, hard_policy])

@rpc("authority", "call_remote", "reliable")
func _present(id: String, branch: String, hard_policy: int) -> void:
	if id != _id or _mode != "preparing" or _world() != Util.World() or _cohort_id != _cohort(): return
	preload("res://scripts/coop/presentation_view.gd").begin(Util.Player(),self)
	_mode = "presenting"; _branch = branch; _hard_policy = hard_policy
	_acks.clear(); _local_done = false; _presentation_started = Time.get_ticks_msec()
	_deadline = _presentation_started + 16000
	match _kind:
		"judgement": _world()._coop_present_branch(branch)
		"arena":
			_world().boss_trigger._disabled = true
			_world()._coop_original_emit("enter_arena")
		"ascend":
			_mode = "exit_reading"; _deadline = 0
			_world()._coop_show_dialogue("ascend", _event(true), _event(false), hard_policy)
		_:
			_local_done = true
			if multiplayer.is_server(): _host_done(1, id)
			else: _done.rpc_id(1, id)
	_update_ui()

@rpc("any_peer", "call_remote", "reliable")
func _done(id: String) -> void:
	if multiplayer.is_server(): _host_done(multiplayer.get_remote_sender_id(), id)

func _host_done(peer: int, id: String) -> void:
	if id != _id or _mode not in ["presenting", "exit_reading"] or peer not in _members: return
	_acks[peer] = true
	if _acks.size() != _members.size(): return
	if _kind in ["arena", "judgement"]: _publish("_stable", [id, _branch])
	else: _publish("_start_exit", [id])

@rpc("authority", "call_remote", "reliable")
func _stable(id: String, branch: String) -> void:
	if id != _id or _mode != "presenting" or _world() != Util.World(): return
	var arena := _kind == "arena"
	if arena: _world()._has_entered_arena = true
	else:
		_world()._coop_branch = branch
		_world()._has_passed_judgement = true
	_release_control(); _clear()
	if arena:
		_world().boss_trigger._disabled = true
		if multiplayer.is_server() and not _world().wrath.dead(): _world().boss_trigger._trigger_entered()
	if _gate_queued and multiplayer.is_server(): _publish("_open_gate", [_cohort()])
	_update_ui()

@rpc("authority", "call_remote", "reliable")
func _start_exit(id: String) -> void:
	if id != _id or _mode not in ["presenting", "exit_reading"]: return
	_mode = "exit_requesting"; _acks.clear(); _local_done = false
	_deadline = Time.get_ticks_msec() + 20000
	if _kind == "ascend": _world()._coop_original_emit("do_ascend")
	elif _exit_events.has(_kind): _exit_events[_kind].activate()
	_update_ui()

@rpc("any_peer", "call_remote", "reliable")
func _exit_requested(id: String) -> void:
	if not multiplayer.is_server(): return
	var peer := multiplayer.get_remote_sender_id()
	_host_exit_requested(peer, id)

func _host_exit_requested(peer: int, id: String) -> void:
	if id != _id or _mode != "exit_requesting" or peer not in _members: return
	_acks[peer] = true
	if _acks.size() == _members.size(): _publish("_allow_departure", [id])

@rpc("authority", "call_remote", "reliable")
func _allow_departure(id: String) -> void:
	if id != _id or _mode != "exit_requesting": return
	# Every author's real 1s fade/timer has reached TransitionGate. Its pending
	# transition now owns admission/save protection; release only our own lock.
	_mode = "departing"; _deadline = 0; _presentation_started = Time.get_ticks_msec()
	_own_freeze = false; _held_player = null
	# Retry through the public gate immediately, while it owns the actual
	# pending transition. This avoids an admission gap before its next process.
	_session().get_node("TravelCoordinator/TransitionGate").prepare(_destination(), "ViewportContainer/Viewport/Spawn")
	_update_ui()

func _destination() -> String:
	return "res://scenes/ending/ending%d.tscn" % ({"exit1": 1, "exit2": 2, "ascend": 3}.get(_kind, 0))

@rpc("authority", "call_remote", "reliable")
func _open_gate(cohort: String) -> void:
	if cohort != _cohort() or _world() == null: return
	_gate_queued = false; _world()._coop_gate_open = true
	_world()._coop_original_emit("open_judgement_door")

func interrupt() -> void:
	if _id.is_empty() or _mode in ["", "departing"]: return
	if multiplayer.is_server(): _host_interrupt(1, _id, _cohort_id)
	else: _interrupt.rpc_id(1, _id, _cohort_id)

@rpc("any_peer", "call_remote", "reliable")
func _interrupt(id: String, cohort: String) -> void:
	if multiplayer.is_server(): _host_interrupt(multiplayer.get_remote_sender_id(), id, cohort)

func _host_interrupt(peer: int, id: String, cohort: String) -> void:
	if id != _id or cohort != _cohort_id or peer not in _members: return
	_publish("_cancel", [id]) if _mode == "voting" else _publish("_recover", [id])

@rpc("authority", "call_remote", "reliable")
func _cancel(id: String) -> void:
	if id != _id: return
	if _mode == "exit_reading" and _kind == "ascend" and _hard_policy == 2:
		if not _local_done and Util.Player() != null and Util.Player().is_reading_messages():
			Util.HUD().end_multiple_messages()
	elif _mode not in ["voting", "preparing"]: return
	_release_control(); _clear(); _update_ui()

@rpc("authority", "call_remote", "reliable")
func _recover(id: String) -> void:
	if id == _id and not id.is_empty() and _mode != "" and _world() == Util.World(): _recover_local()

func _recover_local() -> void:
	_release_control(); _recovery = true; _mode = "recovery"; _deadline = 0
	_update_ui()

func _release_control() -> void:
	preload("res://scripts/coop/presentation_view.gd").end(Util.Player(),self)
	if _own_freeze and is_instance_valid(_held_player) and _held_player == Util.Player() and not _was_frozen:
		_held_player.unfreeze()
	_own_freeze = false; _held_player = null

func _peer_left(_peer: int) -> void:
	if _mode == "": return
	if _mode in ["checkpoint", "voting"]:
		if multiplayer.is_server():
			if _mode == "checkpoint": _clear()
			else: _publish("_cancel", [_id])
	elif _mode != "departing" or _world() == Util.World():
		if multiplayer.is_server(): _publish("_recover", [_id])
		else: _recover_local()

func _server_left() -> void:
	if _mode not in ["", "checkpoint", "voting"] and _world() == Util.World(): _recover_local()
	else: _release_control(); _clear(); _update_ui()

@rpc("any_peer", "call_remote", "reliable")
func _hello(nonce: String, cohort: String) -> void:
	if multiplayer.is_server() and _world() == Util.World() and cohort == _cohort() and _mode == "" and multiplayer.get_remote_sender_id() in _party():
		_welcome.rpc_id(multiplayer.get_remote_sender_id(), nonce, cohort, _world()._coop_branch, _world()._coop_gate_open, _world()._has_entered_arena)

@rpc("authority", "call_remote", "reliable")
func _welcome(nonce: String, cohort: String, branch: String, gate: bool, entered: bool) -> void:
	if nonce != _hello_nonce or cohort != _cohort() or _world() != Util.World() or _mode != "" or _recovery: return
	_hello_done = true
	_world()._coop_branch = branch; _world()._coop_gate_open = gate; _world()._has_entered_arena = entered
	_world()._coop_restore_geometry()

func _process(delta: float) -> void:
	if _mode != "" and (not online() or _world() == null or _world() != Util.World()):
		if _mode in ["checkpoint", "voting", "departing"]: _release_control(); _clear(); _update_ui()
		elif not _recovery: _recover_local()
	if not online() or _world() == null or _world() != Util.World(): return
	_ui.visible = not get_tree().paused and _mode not in ["", "departing", "recovery"]
	_poll += delta
	if _poll > 0.75:
		_poll = 0
		if not multiplayer.is_server() and not _hello_done and not _session().get_node("SceneBarrier").is_waiting() and not _session().get_node("MPSaves").loading(): _hello.rpc_id(1, _hello_nonce, _cohort())
	if _own_freeze and is_instance_valid(_held_player) and _held_player == Util.Player(): _held_player.freeze()
	if _mode == "departing" and Time.get_ticks_msec() - _presentation_started > 1000:
		var departure: Node = _session().get_node("TravelCoordinator/TransitionGate")
		if not departure.is_busy() and departure._deferred_story.is_empty():
			if multiplayer.is_server(): _publish("_recover", [_id])
			else: _recover_local()
	if multiplayer.is_server() and _deadline > 0 and Time.get_ticks_msec() > _deadline: _publish("_recover", [_id]); return
	if _mode == "presenting" and not _local_done:
		var done := false
		if _kind == "judgement": done = Time.get_ticks_msec() - _presentation_started > 100 and not _world().anim_judgement.is_playing()
		elif _kind == "arena": done = Time.get_ticks_msec() - _presentation_started > 650 and Util.Player().global_position.z < -168.0
		if done:
			_local_done = true
			if multiplayer.is_server(): _host_done(1, _id)
			else: _done.rpc_id(1, _id)
	if _mode == "exit_requesting" and not _local_done:
		var gate: Node = _session().get_node("TravelCoordinator/TransitionGate")
		var pending: Dictionary = gate._pending if not gate._pending.is_empty() else gate._deferred_story
		if not pending.is_empty() and str(pending.destination) == _destination() and str(pending.scene) == MAP and int(pending.world_id) == _world().get_instance_id():
			_local_done = true
			if multiplayer.is_server(): _host_exit_requested(1, _id)
			else: _exit_requested.rpc_id(1, _id)
	# A last choice can arrive while the host's pause menu is open. Keep the
	# recorded consent and prepare after resume rather than requiring another click.
	if multiplayer.is_server() and _mode == "voting" and not _members.is_empty() and _votes.size() == _members.size() and not _blocked(): _publish("_prepare", [_id])

func _input(event: InputEvent) -> void:
	if preload("res://scripts/coop/ui_input_guard.gd").text_entry_active(get_tree()): return
	if get_tree().paused or not event is InputEventKey or not event.pressed or event.echo or _world() != Util.World(): return
	if event.keycode == KEY_F7 and _mode not in ["", "departing"]: interrupt(); get_viewport().set_input_as_handled()
	elif event.keycode == KEY_F6 and _mode == "voting" and _available(_kind):
		if _kind in ["arena", "judgement"]: _show_choice()
		else: _choice(_id, _kind, true)
		get_viewport().set_input_as_handled()

func _publish(method: String, args: Array) -> void:
	if online(): rpc.callv([method] + args)
	callv(method, args)

func _text(zh: String, en: String) -> String:
	return zh if TranslationServer.get_locale().begins_with("zh") else en

func _update_ui() -> void:
	if _ui == null: return
	_ui.visible = not get_tree().paused and _world() != null and _world() == Util.World() and _mode not in ["", "departing", "recovery"]
	if _mode == "voting":
		_ui.text = _text("全队准备继续（%d/%d）。在同一处交互或按 F6；F7 取消。", "Ready to continue (%d/%d). Interact here or press F6; F7 cancels.") % [_votes.size(), _members.size()]
	elif _mode == "exit_reading": _ui.text = _text("请按自己的节奏阅读，等待所有队友完成。F7 中断并共同回档。", "Read at your own pace. Waiting for everyone; F7 interrupts for a shared restore.")
	else: _ui.text = _text("正在等全队完成这一步。F7 中断并共同回档。", "Waiting for everyone to finish this step. F7 interrupts for a shared restore.")
