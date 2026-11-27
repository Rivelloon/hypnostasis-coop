extends Node
const CoopUI = preload("res://scripts/coop/ui_input_guard.gd")
## Host-coordinated, unanimous consent for voluntary cross-scene travel.
## Add this node as MPSession/TravelCoordinator on EVERY peer before gameplay.
## Forced narrative transitions are deliberately not intercepted here.

const VOTE_TIMEOUT_MS: int = 45000
const COMMIT_TIMEOUT_MS: int = 10000
const ALLOWED_SOURCES: Array[String] = [
	"res://scripts/mp/world/cultist_acolyte_mp.gd",
	"res://scripts/mp/world/door_teleport_mp.gd",
	"res://scripts/mp/world/door_teleport_void_mp.gd",
	"res://scripts/mp/world/door_teleport_owl_mp.gd",
	"res://scripts/mp/world/door_greed_mp.gd",
	"res://scripts/coop/wallet_greed.gd",
	"res://scripts/mp/world/transformation_circle_mp.gd",
	"res://scripts/mp/world/elevator_mp.gd",
]

var _request_serial: int = 0
var _proposal_serial: int = 0
var _pending_token: int = 0
var _pending_callback: Callable
var _pending_source: WeakRef
var _pending_scene: String = ""
var _pending_at: int = 0
var _proposal: Dictionary = {}
var _local_id: int = 0
var _local_scene: String = ""
var _local_deadline: int = 0
var _local_voted: bool = false
var _phase: String = ""
var _observed_role: int = 0
var _commit_destination: String = ""
var _commit_initiator: int = 0
var _departure_intent: Dictionary = {}
var _owl_return_scene: String = ""
var _owl_return_door: String = ""
var gate: Node
var _layer: CanvasLayer
var _panel: PanelContainer
var _label: Label
var _notice_until: int = 0
var _waiting_names: PackedStringArray = []

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	gate = preload("res://scripts/coop/transition_gate.gd").new()
	gate.name = "TransitionGate"
	add_child(gate)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.peer_connected.connect(_on_peer_connected)
	_build_ui()

func owl_return_checkpoint() -> Dictionary:
	if _owl_return_door.is_empty() or _owl_return_scene.is_empty():
		return {}
	return {"scene": _owl_return_scene, "door": _owl_return_door}

func restore_owl_return(anchor: Dictionary) -> void:
	var scene: String = str(anchor.get("scene", ""))
	var door: String = str(anchor.get("door", ""))
	if not scene.begins_with("res://scenes/") or ".." in scene or not scene.get_extension() in ["tscn", "scn"] or not ResourceLoader.exists(scene) or not door.begins_with("/root/World/") or ".." in door or ":" in door:
		scene = ""
		door = ""
	_owl_return_scene = scene
	_owl_return_door = door
	Util.door_owl_return_scene_path = scene
	Util.door_owl_return_door_path = door

func _session() -> Node:
	return get_parent()

func _world() -> Node:
	var world: Node = Util.World()
	return world if is_instance_valid(world) else get_tree().current_scene

func _scene() -> String:
	var world: Node = _world()
	return world.scene_file_path if is_instance_valid(world) else ""

func _online() -> bool:
	return is_instance_valid(_session()) and _session().is_online()

func is_busy() -> bool:
	return _pending_token != 0 or _phase != "" or not _proposal.is_empty() or (gate != null and gate.is_busy())

## The save layer should reject starting a new save while is_busy() is true.
## Recheck this immediately before an approved door commits its scene change.
func transition_block_reason(check_all_players: bool = false, narrative_transition: bool = false) -> String:
	var player: Node = Util.Player()
	if not is_instance_valid(player) and not narrative_transition:
		return "down"
	var saves: Node = _session().get_node_or_null("MPSaves")
	if saves != null and saves.has_method("saving") and saves.saving():
		return "saving"
	var transaction_reason: String = inventory_transaction_block_reason()
	# Unknown outcomes require recovery, even when another ordinary operation
	# or the legacy rescue busy check would otherwise hide that reason.
	if transaction_reason == "checkpoint":
		return transaction_reason
	var rescue: Node = _session().get_node_or_null("RescueCoordinator")
	if rescue != null and rescue.is_busy():
		return "rescuing"
	if transaction_reason != "":
		return transaction_reason
	if not narrative_transition:
		for sequence in get_tree().get_nodes_in_group("CoopNarrativeSequences"):
			if sequence.has_method("is_busy") and sequence.is_busy():
				return "narrative"
	if bool(_session().get("_group_reloading")):
		return "loading"
	if check_all_players and _online():
		var here: Array = _session().peers_in_scene()
		var remotes: Dictionary = _session().get_remote_players()
		for peer in multiplayer.get_peers():
			if peer not in here:
				return "loading"
			if not is_instance_valid(player) and narrative_transition:
				continue
			var remote: Node = remotes.get(peer)
			if not is_instance_valid(remote):
				return "loading"
			# Downed participants can explicitly vote and travel without revival.
	return ""

func inventory_transaction_block_reason() -> String:
	var busy: bool = false
	for transaction in get_tree().get_nodes_in_group("CoopInventoryTransactions"):
		var checkpoint: bool = false
		if transaction.has_method("requires_checkpoint"):
			checkpoint = bool(transaction.call("requires_checkpoint"))
		elif "requires_checkpoint" in transaction:
			checkpoint = bool(transaction.get("requires_checkpoint"))
		if checkpoint:
			return "checkpoint"
		if transaction.has_method("is_busy") and transaction.is_busy():
			busy = true
	return "transaction" if busy else ""

func is_voluntary_destination(destination: String) -> bool:
	return not _departure_intent.is_empty() and str(_departure_intent.scene) == _scene() and str(_departure_intent.destination) == destination

func local_departure_ticket(destination: String) -> int:
	return _local_id if has_authorized_travel(destination, multiplayer.get_unique_id()) and is_voluntary_destination(destination) and not bool(_departure_intent.used) else 0

func _source_spawn(source: Node, destination: String) -> String:
	if source.has_method("_coop_destination_spawn"):
		return str(source._coop_destination_spawn(destination))
	var path: String = source.get_script().resource_path
	if path.ends_with("door_teleport_owl_mp.gd"):
		if not bool(source.get("flip")):
			return "ViewportContainer/Viewport/NavigationRegion3D/Door"
		if _owl_return_door != "":
			return _owl_return_door
		var remembered: String = str(Util.get("door_owl_return_door_path"))
		return remembered if remembered != "" and remembered != "<null>" else "ViewportContainer/Viewport/NavigationRegion3D/Doors/DoorOwl"
	if path.ends_with("door_teleport_void_mp.gd") and str(source.get("token_item")) == "token_owl":
		return "ViewportContainer/Viewport/NavigationRegion3D/Door"
	return str(source.get("destination_scene_door_path")) if "destination_scene_door_path" in source else ""

## Host checks the committed proposal before anybody saves or leaves. The
## transport caches its acceptance; retries must not recheck changed presence.
func host_departure_source(peer: int, ticket: int, destination: String, door: String) -> String:
	if not multiplayer.is_server() or _proposal.is_empty() or ticket != int(_proposal.id) or peer != int(_proposal.sender) or str(_proposal.scene) != _scene() or not has_authorized_travel(destination, peer):
		return ""
	if transition_block_reason(true) != "":
		return ""
	var source: Node = _proposal.source.get_ref()
	if not is_instance_valid(source) or not _destination_allowed(source, destination) or _source_spawn(source, destination) != door:
		return ""
	return str(_world().get_path_to(source))

func mark_departure_accepted(destination: String) -> void:
	if is_voluntary_destination(destination):
		_departure_intent.used = true
	_phase = "departing"
	_local_scene = _scene()
	_local_deadline = Time.get_ticks_msec() + 60000

## Useful for MPSession's final transition guard. Empty destination means a
## confirmed non-door travel source (e.g. a transformation circle).
func has_authorized_travel(destination: String = "", initiator: int = 0) -> bool:
	return _phase == "committing" and Time.get_ticks_msec() < _local_deadline \
		and (initiator == 0 or initiator == _commit_initiator) \
		and (destination == "" or _commit_destination == "" or destination == _commit_destination)

func request(source: Node, on_yes: Callable, destination_hint: String = "") -> void:
	if not _online():
		if on_yes.is_valid():
			on_yes.call()
		return
	if Util.Player() == null or Util.Player()._dead:
		_notice("down")
		return
	if is_busy():
		_notice("busy")
		return
	var reason: String = transition_block_reason()
	if reason != "":
		_notice(reason)
		return
	var world: Node = _world()
	if not is_instance_valid(source) or not is_instance_valid(world) or not world.is_ancestor_of(source) or not on_yes.is_valid():
		_notice("invalid")
		return
	_request_serial += 1
	_pending_token = _request_serial
	_pending_callback = on_yes
	_pending_source = weakref(source)
	_pending_scene = _scene()
	_pending_at = Time.get_ticks_msec()
	var path: String = str(world.get_path_to(source))
	if multiplayer.is_server():
		_host_request(multiplayer.get_unique_id(), _pending_token, _pending_scene, path, destination_hint)
	else:
		_request_vote.rpc_id(1, _pending_token, _pending_scene, path, destination_hint)

@rpc("any_peer", "call_remote", "reliable")
func _request_vote(token: int, scene: String, path: String, destination_hint: String = "") -> void:
	if multiplayer.is_server():
		_host_request(multiplayer.get_remote_sender_id(), token, scene, path, destination_hint)

func _source_is_allowed(source: Node) -> bool:
	var script: Script = source.get_script()
	return script != null and script.resource_path in ALLOWED_SOURCES

func _source_destination(source: Node) -> String:
	var script_path: String = source.get_script().resource_path
	if script_path.ends_with("transformation_circle_mp.gd"):
		if _scene().get_file().get_basename() == "dark_room":
			return "res://scenes/flower_field/flower_field.scn"
		if _scene().get_file().get_basename() == "flower_field":
			return "res://scenes/abyss/dark_room.scn"
		return ""
	if script_path.ends_with("door_teleport_owl_mp.gd"):
		if not bool(source.get("flip")):
			return "res://scenes/owl_room/owl_room.tscn"
		if _owl_return_scene != "":
			return _owl_return_scene
		var remembered: String = str(Util.get("door_owl_return_scene_path"))
		return remembered if remembered != "" and remembered != "<null>" else "res://scenes/community_center/community_center1.tscn"
	if script_path.ends_with("door_teleport_void_mp.gd") and str(source.get("token_item")) == "token_owl":
		return "res://scenes/owl_room/owl_room.tscn"
	return str(source.get("destination_scene")) if "destination_scene" in source else ""

func _destination_allowed(source: Node, destination: String) -> bool:
	if source.get_script().resource_path.ends_with("elevator_mp.gd"):
		return source.has_method("_coop_allows_destination") and source._coop_allows_destination(destination)
	return destination != "" and destination == _source_destination(source)

func _host_request(sender: int, token: int, scene: String, path: String, destination_hint: String = "") -> void:
	if not _proposal.is_empty() or _phase != "":
		_reject(sender, token, "busy")
		return
	var reason: String = transition_block_reason(true)
	if reason != "":
		_reject(sender, token, reason)
		return
	var participants: Array = _session().peers_in_scene().duplicate()
	participants.append(multiplayer.get_unique_id())
	if sender not in participants or scene == "" or scene != _scene() or token <= 0 or path.length() > 2048:
		_reject(sender, token, "invalid")
		return
	var actor = _session().get_node("PartyLife").player_for(sender)
	var actor_down: bool = actor == null or (bool(actor._dead) if sender == multiplayer.get_unique_id() else actor.is_dead())
	if actor_down:
		_reject(sender, token, "down")
		return
	var world: Node = _world()
	var source: Node = world.get_node_or_null(NodePath(path))
	if source == null or not world.is_ancestor_of(source) or not _source_is_allowed(source):
		_reject(sender, token, "invalid")
		return
	var destination: String = destination_hint if destination_hint != "" else _source_destination(source)
	if not _destination_allowed(source, destination):
		_reject(sender, token, "invalid")
		return
	_proposal_serial += 1
	_proposal = {"id": _proposal_serial, "sender": sender, "token": token, "scene": scene,
		"source": weakref(source), "destination": destination, "participants": participants,
		"yes": {}, "deadline": Time.get_ticks_msec() + VOTE_TIMEOUT_MS}
	_offer.rpc(_proposal_serial, scene)
	_receive_offer(_proposal_serial, scene)
	_publish_waiting()

func _reject(peer: int, token: int, reason: String) -> void:
	if peer == multiplayer.get_unique_id():
		_rejected(token, reason)
	else:
		_rejected.rpc_id(peer, token, reason)

@rpc("authority", "call_remote", "reliable")
func _rejected(token: int, reason: String) -> void:
	if token == _pending_token:
		_clear_pending()
	_notice(reason)

@rpc("authority", "call_remote", "reliable")
func _offer(proposal_id: int, scene: String) -> void:
	_receive_offer(proposal_id, scene)

func _receive_offer(proposal_id: int, scene: String) -> void:
	_local_id = proposal_id
	_local_scene = scene
	_local_deadline = Time.get_ticks_msec() + VOTE_TIMEOUT_MS
	_local_voted = false
	_phase = "voting"
	_notice_until = 0
	if _scene() != scene or transition_block_reason() != "":
		vote(false)
		return
	if _session().get_node("PartyLife").is_dead(multiplayer.get_unique_id()):
		vote.call_deferred(true)
	_update_ui()

## Explicit local input only. The initiator must vote too.
func vote(agree: bool) -> void:
	if _phase != "voting" or _local_id == 0:
		return
	if agree and _local_voted:
		return
	if agree and transition_block_reason() != "":
		agree = false
	_local_voted = agree
	if multiplayer.is_server():
		_host_vote(multiplayer.get_unique_id(), _local_id, agree)
	else:
		_vote.rpc_id(1, _local_id, agree)
	_update_ui()

@rpc("any_peer", "call_remote", "reliable")
func _vote(proposal_id: int, agree: bool) -> void:
	if multiplayer.is_server():
		_host_vote(multiplayer.get_remote_sender_id(), proposal_id, agree)

func _host_vote(peer: int, proposal_id: int, agree: bool) -> void:
	if _proposal.is_empty() or int(_proposal.id) != proposal_id or peer not in _proposal.participants or _phase != "voting":
		return
	if not agree:
		_cancel("declined")
		return
	_proposal.yes[peer] = true
	_publish_waiting()
	_maybe_commit()

func _publish_waiting() -> void:
	if _proposal.is_empty() or not multiplayer.is_server(): return
	var names := PackedStringArray()
	var board = _session().get_node_or_null("Scoreboard")
	for peer in _proposal.participants:
		if _proposal.yes.has(peer): continue
		var row: Dictionary = board.rows.get(peer, {}) if board != null else {}
		var fallback := CoopUI.text("玩家 %d", "Player %d") % peer
		names.append(str(row.get("name", fallback)).replace("\n", " ").replace("\r", " ").left(16))
	_waiting_names = names
	_vote_progress.rpc(int(_proposal.id), names)

@rpc("authority", "call_remote", "reliable")
func _vote_progress(proposal_id: int, names: PackedStringArray) -> void:
	if _local_id == proposal_id and _phase == "voting": _waiting_names = names

func _maybe_commit() -> void:
	if _proposal.is_empty() or _phase != "voting":
		return
	for peer in _proposal.participants:
		if not _proposal.yes.has(peer):
			return
	var reason: String = transition_block_reason(true)
	if reason != "":
		_cancel(reason)
		return
	var source: Node = _proposal.source.get_ref()
	if not is_instance_valid(source) or _scene() != _proposal.scene:
		_cancel("changed")
		return
	if not _destination_allowed(source, str(_proposal.destination)):
		_cancel("changed")
		return
	var id: int = _proposal.id
	var sender: int = _proposal.sender
	var token: int = _proposal.token
	var scene: String = _proposal.scene
	var destination: String = _proposal.destination
	_commit.rpc(id, sender, token, scene, destination)
	_receive_commit(id, sender, token, scene, destination)

@rpc("authority", "call_remote", "reliable")
func _commit(proposal_id: int, initiator: int, token: int, scene: String, destination: String) -> void:
	_receive_commit(proposal_id, initiator, token, scene, destination)

func _receive_commit(proposal_id: int, initiator: int, token: int, scene: String, destination: String) -> void:
	if _phase != "voting" or _local_id != proposal_id or scene != _scene():
		return
	_phase = "committing"
	_local_deadline = Time.get_ticks_msec() + COMMIT_TIMEOUT_MS
	_commit_destination = destination
	_commit_initiator = initiator
	if initiator == multiplayer.get_unique_id():
		_departure_intent = {"scene": scene, "world_id": _world().get_instance_id(), "destination": destination, "used": false,
			"source": _pending_source}
	_update_ui()
	if initiator != multiplayer.get_unique_id():
		_clear_pending()
		return
	if token != _pending_token or _pending_scene != scene or _pending_source == null or not is_instance_valid(_pending_source.get_ref()) or transition_block_reason() != "":
		if multiplayer.is_server():
			_cancel("changed")
		else:
			_abort_commit.rpc_id(1, proposal_id)
		return
	var action: Callable = _pending_callback
	_clear_pending()
	if action.is_valid():
		action.call_deferred()

## Called by Util immediately BEFORE it saves scene/player state or pauses.
## Only a voluntary initiator consumes this ticket. Network followers have
## already been authorized by the host and must not require peers to remain
## in the old scene after the initiator has started loading.
func allow_scene_change(destination: String, network_follow: bool = false, consume: bool = true, require_vote: bool = false) -> bool:
	if not _online():
		return true
	if network_follow:
		if transition_block_reason(false, true) != "":
			return false
		if consume and destination == "res://scenes/owl_room/owl_room.tscn":
			_owl_return_scene = _scene()
		return true
	var voluntary: bool = not _departure_intent.is_empty() and str(_departure_intent.scene) == _scene() \
		and (str(_departure_intent.destination) == "" or str(_departure_intent.destination) == destination)
	if require_vote and not voluntary:
		_notice("invalid")
		return false
	if voluntary:
		var reason: String = transition_block_reason(true)
		if bool(_departure_intent.used):
			return false
		if not has_authorized_travel(destination, multiplayer.get_unique_id()):
			reason = "changed"
		if reason != "":
			_reject_departure(reason)
			return false
		if consume:
			_departure_intent.used = true
			if destination == "res://scenes/owl_room/owl_room.tscn":
				_owl_return_scene = _scene()
		return true
	# A forced narrative transition is not a door request. Drop any uncommitted
	# vote rather than replaying the door callback after the story moves on.
	if _phase != "":
		if multiplayer.is_server():
			_cancel("changed")
		else:
			if _phase == "voting":
				vote(false)
			else:
				_abort_commit.rpc_id(1, _local_id)
			_reset()
	return true

func _reject_departure(reason: String) -> void:
	if _departure_intent.has("source") and _departure_intent.source != null:
		var source: Node = _departure_intent.source.get_ref()
		if is_instance_valid(source) and source.has_method("_coop_travel_cancelled"):
			source._coop_travel_cancelled.call_deferred()
	if multiplayer.is_server() and not _proposal.is_empty():
		_cancel(reason)
	elif _local_id != 0:
		_abort_commit.rpc_id(1, _local_id)
		_reset()
	_notice(reason)

@rpc("any_peer", "call_remote", "reliable")
func _abort_commit(proposal_id: int) -> void:
	if multiplayer.is_server() and not _proposal.is_empty() and int(_proposal.id) == proposal_id and int(_proposal.sender) == multiplayer.get_remote_sender_id():
		_cancel("changed")

func _cancel(reason: String) -> void:
	if _proposal.is_empty():
		return
	var id: int = _proposal.id
	_cancelled.rpc(id, reason)
	_cancelled(id, reason)

@rpc("authority", "call_remote", "reliable")
func _cancelled(proposal_id: int, reason: String) -> void:
	if _local_id != proposal_id:
		return
	if not _departure_intent.is_empty() and not bool(_departure_intent.used) and _departure_intent.source != null:
		var source: Node = _departure_intent.source.get_ref()
		if is_instance_valid(source) and source.has_method("_coop_travel_cancelled"):
			source._coop_travel_cancelled.call_deferred()
	_reset()
	_notice(reason)

func _clear_pending() -> void:
	_pending_token = 0
	_pending_callback = Callable()
	_pending_source = null
	_pending_scene = ""
	_pending_at = 0

func _reset() -> void:
	_waiting_names.clear()
	_clear_pending()
	_proposal.clear()
	_local_id = 0
	_local_scene = ""
	_local_deadline = 0
	_local_voted = false
	_phase = ""
	_commit_destination = ""
	_commit_initiator = 0
	if is_instance_valid(_panel):
		_panel.hide()

func _process(_delta: float) -> void:
	var role: int = multiplayer.get_unique_id() if _online() else 0
	if role != _observed_role:
		if _observed_role != 0:
			_reset()
			_departure_intent.clear()
			restore_owl_return({})
		_observed_role = role
	if role == 0:
		if is_busy():
			_reset()
		return
	if not _departure_intent.is_empty() and (not is_instance_valid(_world()) or _world().get_instance_id() != int(_departure_intent.world_id)):
		_departure_intent.clear()
	var now: int = Time.get_ticks_msec()
	if _phase != "" and _scene() != _local_scene:
		if _phase == "voting" and multiplayer.is_server():
			_cancel("changed")
		else:
			_reset()
		return
	if _pending_token != 0 and now - _pending_at > VOTE_TIMEOUT_MS + 5000:
		_clear_pending()
		_notice("timeout")
	if _phase == "voting":
		if multiplayer.is_server():
			var reason: String = transition_block_reason(true)
			if reason != "":
				_cancel(reason)
			elif now >= _local_deadline:
				_cancel("timeout")
		elif transition_block_reason() != "":
			vote(false)
		elif now > _local_deadline + 3000:
			_reset()
			_notice("timeout")
	elif _phase == "committing" and now >= _local_deadline:
		if multiplayer.is_server():
			_cancel("changed")
		else:
			_reset()
	if _phase != "":
		_update_ui()
	elif _notice_until > 0 and now >= _notice_until:
		_panel.hide()
		_notice_until = 0

func _on_peer_disconnected(peer: int) -> void:
	if not _online() or not multiplayer.is_server() or _proposal.is_empty():
		return
	if peer == int(_proposal.sender):
		_cancel("changed")
		return
	_proposal.participants.erase(peer)
	_proposal.yes.erase(peer)
	_publish_waiting()
	# A disconnected player is removed, never counted as a yes vote.
	_maybe_commit.call_deferred()

func _on_peer_connected(_peer: int) -> void:
	if _online() and multiplayer.is_server() and not _proposal.is_empty():
		_cancel("changed")

func _input(event: InputEvent) -> void:
	if _phase != "voting" or not event is InputEventKey or not event.pressed or event.echo:
		return
	if CoopUI.gameplay_shortcuts_blocked(get_tree()):
		var p = Util.Player()
		if get_tree().paused or CoopUI.text_entry_active(get_tree()) or p == null or not p._dead or p.hud.esc_menu.visible or not _session()._is_downed_message(p.hud): return
	if event.keycode == KEY_F6:
		get_viewport().set_input_as_handled()
		vote(true)
	elif event.keycode == KEY_F7:
		get_viewport().set_input_as_handled()
		vote(false)

func _chinese() -> bool:
	return TranslationServer.get_locale().begins_with("zh")

func _build_ui() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 95
	add_child(_layer)
	_panel = PanelContainer.new()
	_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_panel.offset_left = -270
	_panel.offset_right = 270
	_panel.offset_top = -140
	_panel.offset_bottom = -25
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(_panel)
	var margin := MarginContainer.new()
	for side in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 14)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(margin)
	_label = Label.new()
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.custom_minimum_size = Vector2(500, 78)
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Microsoft YaHei", "Segoe UI"])
	_label.add_theme_font_override("font", font)
	_label.add_theme_font_size_override("font_size", 19)
	margin.add_child(_label)
	_panel.hide()

func _update_ui() -> void:
	if not is_instance_valid(_label) or _phase == "":
		return
	_panel.show()
	if _phase in ["committing", "departing"]:
		_label.text = "全员已同意，正在前往下一区域。" if _chinese() else "Everyone agreed. Travelling to the next area."
		return
	var seconds: int = maxi(0, ceili(float(_local_deadline - Time.get_ticks_msec()) / 1000.0))
	if _local_voted:
		_label.text = ("你已同意，等待其他队友。F7 撤回\n剩余 %d 秒；世界仍在运行。" if _chinese() else "You agreed. Waiting for teammates. F7: cancel\n%d seconds remaining; the world keeps running.") % seconds
	else:
		_label.text = ("队友请求全队前往下一区域。\nF6 同意 · F7 拒绝 · 剩余 %d 秒\n所有在场玩家均须同意；世界仍在运行。" if _chinese() else "A teammate requests travel to the next area.\nF6: agree · F7: decline · %d seconds remaining\nEveryone must agree; the world keeps running.") % seconds
	if not _waiting_names.is_empty():
		_label.text += "\n" + CoopUI.text("等待：", "Waiting: ") + ", ".join(_waiting_names)

func _notice(reason: String) -> void:
	var english: Dictionary = {"down_transition": "A player went down during departure. Restore the party checkpoint.", "transaction": "Finish the current item interaction before travelling.", "checkpoint": "An item transaction is unresolved. Restore the party checkpoint before travelling.", "narrative": "Wait until everyone finishes the sequence.", "busy": "Another travel request is already active.", "down": "A living teammate must initiate travel; downed teammates can vote and follow.", "saving": "Saving in progress. Try travelling after it finishes.", "rescuing": "Finish the rescue before travelling.", "loading": "Wait for every teammate to finish loading.", "invalid": "This travel request is no longer available.", "declined": "Travel cancelled: a teammate declined.", "changed": "Travel cancelled: the party or scene changed.", "timeout": "Travel cancelled: the request timed out."}
	var chinese: Dictionary = {"down_transition": "换场时有玩家倒地，请全队恢复检查点。", "transaction": "请先完成当前物品交互，再一起换场。", "checkpoint": "物品交易尚未确认，请全队恢复检查点后再换场。", "narrative": "请等待所有队友读完当前剧情。", "busy": "已有换场请求，请先处理。", "down": "请由存活队友发起换场；倒地队友可参与投票并随队移动。", "saving": "正在存档，请稍后换场。", "rescuing": "请先完成救援，再一起换场。", "loading": "请等待所有队友加载完成。", "invalid": "此换场请求已失效。", "declined": "队友拒绝，已取消换场。", "changed": "队伍或场景状态变化，已取消换场。", "timeout": "等待超时，已取消换场。"}
	if not is_instance_valid(_label):
		return
	_label.text = str((chinese if _chinese() else english).get(reason, reason))
	_panel.show()
	_notice_until = Time.get_ticks_msec() + 4000
