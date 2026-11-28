extends Node
## The original three ending scenes only. Their author-owned cameras, animation,
## localized text timing and temporary inventory clear are left in place.
const CREDITS := "res://scenes/credits.scn"
const ENDINGS := {
	"res://scenes/ending/ending1.tscn": "ending1",
	"res://scenes/ending/ending2.tscn": "ending2",
	"res://scenes/ending/ending3.tscn": "ending3",
}
var _session_ref: WeakRef
var _world_ref: WeakRef
var _epoch := ""
var _mode := ""
var _protected := false
var _recovery := false
var _members: Array = []
var _votes: Dictionary = {}
var _prepared: Dictionary = {}
var _finished: Dictionary = {}
var _confirmed: Dictionary = {}
var _arrived: Dictionary = {}
var _local_finished := false
var _own_freeze := false
var _deadline := 0
var _ui: Label
var _poll := 0.0
var _sent_arrived := false
var _abnormal := false
var started_at := 0
var finished_at := 0

static func install(session: Node) -> Node:
	var root = session.get_tree().root
	var existing = root.get_node_or_null("CoopEndingSequence")
	if existing != null:
		existing._session_ref = weakref(session)
		return existing
	var node = load("res://scripts/coop/ending_sequence.gd").new()
	node.name = "CoopEndingSequence"
	node._session_ref = weakref(session)
	root.add_child(node)
	return node

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Save protection includes the exploration interval after the author's
	# temporary inventory clear, before anyone starts the presentation.
	add_to_group("CoopInventoryTransactions")
	multiplayer.peer_disconnected.connect(_peer_left)
	multiplayer.server_disconnected.connect(_server_left)
	var layer := CanvasLayer.new()
	layer.layer = 48
	add_child(layer)
	_ui = Label.new()
	_ui.position = Vector2(24, 90)
	_ui.size = Vector2(800, 90)
	_ui.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_ui.add_theme_font_size_override("font_size", 23)
	_ui.add_theme_color_override("font_outline_color", Color.BLACK)
	_ui.add_theme_constant_override("outline_size", 5)
	layer.add_child(_ui)
	L10n.apply_ui_font(_ui)
	_update_ui()

func _session() -> Node: return _session_ref.get_ref() if _session_ref != null else null
func _world() -> Node: return _world_ref.get_ref() if _world_ref != null else null
func owns(world: Node) -> bool: return _world() == world and _protected
func selected_abnormal() -> bool: return _abnormal
func online() -> bool: return _session() != null and _session().is_online()
func is_busy() -> bool: return _protected or _recovery
func has_active_transactions() -> bool: return not _recovery and _mode in ["voting", "preparing", "playing", "credits"]
func requires_checkpoint() -> bool: return _recovery
func can_restore_checkpoint() -> bool: return _recovery or not has_active_transactions()

func _cohort() -> String:
	if not online(): return ""
	var b = _session().get_node_or_null("SceneBarrier")
	if b == null: return ""
	return "%s|%s|%d" % [b._scene, b._context, b._epoch if multiplayer.is_server() else b._completed_epoch]

func bind_ending(world: Node) -> void:
	if not ENDINGS.has(world.scene_file_path): return
	if _world() != world and has_active_transactions(): _recover_local()
	_world_ref = weakref(world)
	_protected = true
	if not _recovery:
		_clear_protocol()
		_mode = "waiting"
	_update_ui()

func _clear_protocol() -> void:
	_epoch = ""
	_members.clear(); _votes.clear(); _prepared.clear()
	_finished.clear(); _confirmed.clear(); _arrived.clear()
	_local_finished = false
	_sent_arrived = false
	_abnormal = false
	_deadline = 0
	started_at = 0; finished_at = 0

func on_checkpoint_restored() -> void:
	_release_control()
	_clear_protocol()
	_recovery = false
	_protected = _world() != null and _world() == Util.World() and ENDINGS.has(_world().scene_file_path)
	_mode = "waiting" if _protected else ""
	_update_ui()

func reset_campaign() -> void:
	_release_control()
	_clear_protocol()
	_world_ref = null
	_recovery = false
	_protected = false
	_mode = ""
	_update_ui()

func _party() -> Array:
	var result: Array = _session().peers_in_scene().duplicate()
	result.append(multiplayer.get_unique_id()); result.sort()
	return result

func _available() -> bool:
	var p = Util.Player()
	if preload("res://scripts/coop/presentation_view.gd").dead_ready(p): return true
	return p != null and not p._dead and not p.is_reading_messages() and not p._is_inventory_open() and not p.in_focus() and (not p.is_frozen() or _own_freeze) and p.inventory_control.grabbed_item_data == null

func _blocked() -> bool:
	if not online() or _world() == null or _world() != Util.World() or get_tree().paused: return true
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

func request_start(action: String) -> void:
	if not online() or _world() == null or action != ENDINGS.get(_world().scene_file_path, "") or _recovery: return
	if _mode == "playing" and _local_finished: confirm_credits(); return
	if _mode == "voting": vote(true); return
	if _mode != "waiting" or _blocked() or not _available(): return
	if multiplayer.is_server(): _host_request(1, action, _cohort())
	else: _request.rpc_id(1, action, _cohort())

@rpc("any_peer", "call_remote", "reliable")
func _request(action: String, cohort: String) -> void:
	if multiplayer.is_server(): _host_request(multiplayer.get_remote_sender_id(), action, cohort)

func _host_request(peer: int, action: String, cohort: String) -> void:
	if cohort != _cohort() or _blocked() or peer not in _party() or _recovery or action != ENDINGS.get(_world().scene_file_path, ""): return
	if _mode == "waiting":
		_epoch = "%d-%08x" % [Time.get_ticks_usec(), randi()]
		_members = _party()
		_publish("_offer", [_epoch, _cohort(), _members])
	if _mode == "voting": _host_vote(peer, _epoch, true)

@rpc("authority", "call_remote", "reliable")
func _offer(epoch: String, cohort: String, members: Array) -> void:
	if cohort != _cohort() or _mode != "waiting" or _world() != Util.World() or _blocked() or _recovery: return
	_epoch = epoch; _members = members.duplicate()
	_votes.clear(); _prepared.clear()
	_mode = "voting"
	_deadline = Time.get_ticks_msec() + 90000
	_update_ui()

func vote(agree: bool) -> void:
	if _mode != "voting" or (agree and not _available()): return
	if multiplayer.is_server(): _host_vote(1, _epoch, agree)
	else: _vote.rpc_id(1, _epoch, agree)

@rpc("any_peer", "call_remote", "reliable")
func _vote(epoch: String, agree: bool) -> void:
	if multiplayer.is_server(): _host_vote(multiplayer.get_remote_sender_id(), epoch, agree)

func _host_vote(peer: int, epoch: String, agree: bool) -> void:
	if epoch != _epoch or _mode != "voting" or peer not in _members: return
	if not agree: _publish("_cancel", [epoch]); return
	_votes[peer] = true
	if _votes.size() == _members.size() and not _blocked(): _publish("_prepare", [epoch])

@rpc("authority", "call_remote", "reliable")
func _prepare(epoch: String) -> void:
	if epoch != _epoch or _mode != "voting": return
	var ok := _available()
	_mode = "preparing"
	_deadline = Time.get_ticks_msec() + 16000
	if ok:
		Util.Player().freeze()
		_own_freeze = true
	if multiplayer.is_server(): _host_prepared(1, epoch, ok)
	else: _prepared_report.rpc_id(1, epoch, ok)

@rpc("any_peer", "call_remote", "reliable")
func _prepared_report(epoch: String, ok: bool) -> void:
	if multiplayer.is_server(): _host_prepared(multiplayer.get_remote_sender_id(), epoch, ok)

func _host_prepared(peer: int, epoch: String, ok: bool) -> void:
	if epoch != _epoch or _mode != "preparing" or peer not in _members: return
	if not ok: _publish("_cancel", [epoch]); return
	_prepared[peer] = true
	if _prepared.size() == _members.size():
		var extra: bool = _world().scene_file_path.ends_with("ending3.tscn") and Util.has_defeated_dark_beast()
		_publish("_play", [epoch, extra])

@rpc("authority", "call_remote", "reliable")
func _play(epoch: String, abnormal: bool) -> void:
	if epoch != _epoch or _mode != "preparing" or _recovery: return
	_mode = "playing"
	_abnormal = abnormal
	_deadline = 0
	started_at = Time.get_ticks_msec()
	_update_ui()
	preload("res://scripts/coop/presentation_view.gd").begin(Util.Player(), self)
	_world()._play_ending(ENDINGS[_world().scene_file_path])
	print("COOP_ENDING_STARTED ", _world().scene_file_path, " locale=", TranslationServer.get_locale())

func local_finished(world: Node) -> void:
	if world != _world() or _mode != "playing" or _recovery or _local_finished: return
	_local_finished = true
	finished_at = Time.get_ticks_msec()
	print("COOP_ENDING_PRESENTED ", world.scene_file_path, " seconds=", (finished_at-started_at)/1000.0)
	_update_ui()
	if multiplayer.is_server(): _host_finished(1, _epoch)
	else: _finished_report.rpc_id(1, _epoch)

@rpc("any_peer", "call_remote", "reliable")
func _finished_report(epoch: String) -> void:
	if multiplayer.is_server(): _host_finished(multiplayer.get_remote_sender_id(), epoch)

func _host_finished(peer: int, epoch: String) -> void:
	if epoch != _epoch or _mode != "playing" or peer not in _members: return
	_finished[peer] = true
	_maybe_credits()

func confirm_credits() -> void:
	if _mode != "playing" or not _local_finished or _recovery: return
	if multiplayer.is_server(): _host_confirmed(1, _epoch)
	else: _credits_confirmed.rpc_id(1, _epoch)

@rpc("any_peer", "call_remote", "reliable")
func _credits_confirmed(epoch: String) -> void:
	if multiplayer.is_server(): _host_confirmed(multiplayer.get_remote_sender_id(), epoch)

func _host_confirmed(peer: int, epoch: String) -> void:
	if epoch != _epoch or _mode != "playing" or peer not in _members or not _finished.has(peer): return
	_confirmed[peer] = true
	_maybe_credits()

func _maybe_credits() -> void:
	if _finished.size() == _members.size() and _confirmed.size() == _members.size():
		_publish("_to_credits", [_epoch, _cohort()])

@rpc("authority", "call_remote", "reliable")
func _to_credits(epoch: String, cohort: String) -> void:
	if epoch != _epoch or cohort != _cohort() or _mode != "playing" or not _local_finished or _recovery: return
	_mode = "credits"
	_update_ui()
	# Match the author's direct, non-saving ending transfer. The current
	# session stays alive; every participant already completed their own locale.
	_enter_credits.call_deferred(epoch)

func _enter_credits(epoch: String) -> void:
	# A load/new campaign can invalidate a deferred scene change. An already
	# committed ending may still enter credits after its transport disconnects.
	if epoch != _epoch or _mode not in ["credits", "complete"] or _world() == null or _world() != Util.World(): return
	if online() and _session().get_node("MPSaves").loading(): return
	get_tree().change_scene_to_packed(_world().credits)

@rpc("any_peer", "call_remote", "reliable")
func _arrived_report(epoch: String) -> void:
	if multiplayer.is_server(): _host_arrived(multiplayer.get_remote_sender_id(), epoch)

func _host_arrived(peer: int, epoch: String) -> void:
	if epoch != _epoch or _mode != "credits" or peer not in _members: return
	_arrived[peer] = true
	if _arrived.size() == _members.size(): _publish("_completed", [epoch])

@rpc("authority", "call_remote", "reliable")
func _completed(epoch: String) -> void:
	if epoch != _epoch or _mode != "credits": return
	_mode = "complete"
	_protected = false
	_own_freeze = false
	_update_ui()
	print("COOP_ENDING_COMPLETE ", _members.size(), " participants in original credits")

@rpc("authority", "call_remote", "reliable")
func _cancel(epoch: String) -> void:
	if epoch != _epoch or _mode not in ["voting", "preparing"]: return
	_release_control()
	_mode = "waiting"
	_votes.clear(); _prepared.clear()
	_update_ui()

@rpc("authority", "call_remote", "reliable")
func _recover(epoch: String, cohort: String) -> void:
	if epoch != _epoch or cohort != _cohort() or _world() == null or _world() != Util.World(): return
	_recover_local()

func _recover_local() -> void:
	if not _protected or _mode not in ["waiting", "voting", "preparing", "playing", "recovery"]: return
	_recovery = true
	_protected = true
	_mode = "recovery"
	_release_control()
	_update_ui()

func interrupt() -> void:
	if _mode not in ["waiting", "voting", "preparing", "playing"]: return
	if multiplayer.is_server():
		if _members.is_empty(): _members = _party()
		_publish("_recover", [_epoch, _cohort()])
	else: _interrupt_request.rpc_id(1, _epoch, _cohort())

@rpc("any_peer", "call_remote", "reliable")
func _interrupt_request(epoch: String, cohort: String) -> void:
	if multiplayer.is_server() and epoch == _epoch and cohort == _cohort() and _protected and _world() != null and _world() == Util.World() and _mode in ["waiting", "voting", "preparing", "playing"] and multiplayer.get_remote_sender_id() in _party():
		if _members.is_empty(): _members = _party()
		_publish("_recover", [epoch, cohort])

func _release_control() -> void:
	preload("res://scripts/coop/presentation_view.gd").end(Util.Player(), self)
	if _own_freeze and Util.Player() != null: Util.Player().unfreeze()
	_own_freeze = false

func _peer_left(_peer: int) -> void:
	if online() and multiplayer.is_server():
		if _mode in ["voting", "preparing", "playing"]: _publish("_recover", [_epoch, _cohort()])
		elif _mode == "credits": _publish("_credits_transport_closed", [_epoch])

func _server_left() -> void:
	if _mode == "credits": _credits_transport_closed(_epoch)
	else: _recover_local()

@rpc("authority", "call_remote", "reliable")
func _credits_transport_closed(epoch: String) -> void:
	if epoch != _epoch or _mode != "credits": return
	# Presentation was already completed and confirmed by every participant.
	# Do not leave a dead arrival protocol holding the campaign save gate.
	# Keep the normal-save guard only while the temporary ending world exists;
	# a complete checkpoint restore is safe and invalidates the deferred exit.
	_mode = "complete"
	_protected = _world() != null and _world() == Util.World()
	_update_ui()

func _process(delta: float) -> void:
	_poll += delta
	if _poll < 0.15: return
	_poll = 0
	_update_ui()
	if _mode == "credits":
		var current = get_tree().current_scene
		if not _sent_arrived and current != null and current.scene_file_path == CREDITS:
			_protected = false
			_sent_arrived = true
			if online():
				if multiplayer.is_server(): _host_arrived(1, _epoch)
				else: _arrived_report.rpc_id(1, _epoch)
		return
	if _mode == "complete" and _protected and (_world() == null or _world() != Util.World()):
		_protected = false
		_own_freeze = false
	if _mode in ["", "complete", "recovery"]: return
	if not online() or _world() == null or _world() != Util.World():
		_recover_local()
		return
	if not multiplayer.is_server(): return
	if _mode in ["voting", "preparing", "playing"] and _party() != _members:
		_publish("_recover", [_epoch, _cohort()])
		return
	if _mode in ["voting", "preparing"] and Time.get_ticks_msec() > _deadline:
		_publish("_cancel", [_epoch])

func _publish(method: String, args: Array) -> void:
	for peer in _members:
		if peer != multiplayer.get_unique_id() and peer in multiplayer.get_peers(): callv("rpc_id", [peer, method]+args)
	callv(method, args)

func _input(event: InputEvent) -> void:
	if preload("res://scripts/coop/ui_input_guard.gd").text_entry_active(get_tree()): return
	if not event is InputEventKey or not event.pressed or event.echo: return
	if event.keycode == KEY_F6:
		if _mode == "voting": vote(true); get_viewport().set_input_as_handled()
		elif _mode == "playing" and _local_finished: confirm_credits(); get_viewport().set_input_as_handled()
	elif event.keycode == KEY_F7 and _mode in ["waiting", "voting", "preparing", "playing"]:
		if _mode == "voting": vote(false)
		else: interrupt()
		get_viewport().set_input_as_handled()

func _update_ui() -> void:
	if _ui == null: return
	var zh := TranslationServer.get_locale().begins_with("zh")
	_ui.visible = _world() != null and _world() == Util.World() and (_recovery or _mode == "voting" or (_mode == "playing" and _local_finished))
	if _recovery:
		_ui.text = "结局流程已中断。F10：恢复全队进入前的合作存档与物品。" if zh else "Ending interrupted. F10 restores the party's earlier campaign checkpoint and inventory."
	elif _mode == "voting":
		_ui.text = "准备好一起观看后按 F6，或使用原触发物；F7 取消。" if zh else "Ready to watch together? Press F6 or use the original trigger. F7 cancels."
	elif _local_finished:
		_ui.text = "看完后按 F6。所有人看完并确认后，一起进入制作名单。" if zh else "Press F6 when finished. Credits begin after everyone has watched and confirmed."
