extends Node
## Shared, presentation-only first-use lessons. Notes, choices and upgrade
## callbacks stay local. Knowledge is shared; individual rune levels are not.
var catalog: Dictionary = {}
var seen: Dictionary = {}
var _queue: Array[String] = []
var _active := ""
var _active_player: Node
var _flashing := false
var _opened := false
var _generation := 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("CoopNarrativeSequences")
	multiplayer.peer_connected.connect(_peer_joined)

func _online() -> bool: return get_parent().is_online()

func share_event(event: Node) -> bool:
	if not _online() or not _lesson_event(event): return false
	_request(Util.World().scene_file_path, str(Util.World().get_path_to(event)))
	return true

func _lesson_event(event: Node) -> bool:
	if not event is EventMessage or not event.message_code.begins_with("tutorial_") or event.event_message_end != null: return false
	for choice in event.choice_events:
		if choice != null: return false
	return true

func share_symbol(note: Node) -> bool:
	if not _online() or Util.Player() == null or Util.Player().alchemy_symbols.has(note.symbol): return false
	_request(Util.World().scene_file_path, str(Util.World().get_path_to(note)))
	return true

func _request(world: String, path: String) -> void:
	if multiplayer.is_server(): _accept(1, world, path)
	else: _request_lesson.rpc_id(1, world, path)

@rpc("any_peer", "call_remote", "reliable")
func _request_lesson(world: String, path: String) -> void:
	if multiplayer.is_server(): _accept(multiplayer.get_remote_sender_id(), world, path)

func _accept(peer: int, world: String, path: String) -> void:
	if not _online() or Util.World() == null or Util.World().scene_file_path != world: return
	if peer != 1 and get_parent()._peer_scene.get(peer, "") != world: return
	if path.begins_with("/") or ".." in path: return
	var source = Util.World().get_node_or_null(path)
	if source == null: return
	var key := ""
	var data: Dictionary = {}
	if _lesson_event(source):
		key = "message:" + source.message_code
		data = {"code":source.message_code, "count":source.messages.size(), "simple":source.simple_message}
	elif source.get_script() != null and source.get_script().resource_path == "res://scripts/notes/note_symbol.gd":
		key = "symbol:" + str(source.symbol)
		data = {"symbol":int(source.symbol)}
	else: return
	if not catalog.has(key): catalog[key] = data
	_receive.rpc(key, catalog[key])

@rpc("authority", "call_local", "reliable")
func _receive(key: String, data: Dictionary) -> void:
	catalog[key] = data.duplicate(true)
	if data.has("symbol") and Util.Player() != null and not Util.Player().alchemy_symbols.has(int(data.symbol)):
		Util.Player().add_symbol(int(data.symbol))
	if not seen.has(key) and key != _active and key not in _queue: _queue.append(key)

func _peer_joined(peer: int) -> void:
	if not _online() or not multiplayer.is_server(): return
	await get_tree().create_timer(2.0, true).timeout
	if not _online() or peer not in multiplayer.get_peers(): return
	for key in catalog: _receive.rpc_id(peer, key, catalog[key])

func is_busy() -> bool: return is_presenting()

func is_presenting() -> bool: return not _active.is_empty()

func _process(_delta: float) -> void:
	if not _online(): return
	var p = Util.Player()
	if not _active.is_empty():
		if not is_instance_valid(_active_player) or p != _active_player:
			_queue.push_front(_active); _active = ""; _flashing = false; _opened = false
		elif not _flashing and _opened and not p._reading_messages and p.hud.message_queue.is_empty():
			seen[_active] = true; _active = ""; _opened = false
		return
	if _queue.is_empty() or p == null or get_tree().paused or get_parent()._group_reloading: return
	if get_parent().get_node("TravelCoordinator").is_busy() or get_parent().get_node("MPSaves").has_active_transactions(): return
	var spectator = p.get_node_or_null("CoopSpectator")
	if not p.cam.current and (spectator == null or not spectator.current): return
	# Dismiss only our automatic downed prompt; genuine reading queues first.
	if get_parent()._is_downed_message(p.hud): p.hud.end_multiple_messages()
	if p._reading_messages or p.should_enable_mouse() or not p.hud.message_queue.is_empty(): return
	_active = _queue.pop_front(); _active_player = p
	var data: Dictionary = catalog[_active]
	if data.has("symbol"):
		var symbol := int(data.symbol)
		if not p.alchemy_symbols.has(symbol): p.add_symbol(symbol)
		_flashing = true
		var was_frozen: bool = p._frozen
		p.freeze()
		var generation := _generation
		p.hud.flash_symbol(symbol, func():
			if generation != _generation or not is_instance_valid(p) or p != Util.Player(): return
			p.hud.flash_symbol_tree(symbol, func():
				if generation != _generation or not is_instance_valid(p) or p != Util.Player(): return
				p._frozen = was_frozen
				_flashing = false
				var name_key: String = TransformationCircle.Symbol.keys()[symbol].to_lower()
				var icon: String = "[color=#FF0000][img=" + str(maxf(25,30*Util.get_ui_scaling_factor())) + "]res://resources/textures/alchemy/symbol_" + name_key + ".png[/img] " + L10n.tr_msg("tc_symbol_name_" + name_key) + "[/color]"
				_show([L10n.tr_msg("tc_discovered") % icon, L10n.tr_msg("tc_discovered_learned")])
			)
		)
	else:
		var lines: Array[String] = []
		if data.get("simple",false): lines.append(L10n.tr_msg("msg_"+str(data.code)))
		else:
			for i in range(int(data.count)): lines.append(L10n.tr_msg("msg_"+str(data.code)+"_"+str(i)))
		_show(lines)

func _show(lines: Array[String]) -> void:
	_opened = true
	Util.multiple_messages(lines)
	var hud = Util.Player().hud
	if not hud.message_queue.is_empty():
		var data: Dictionary = catalog[_active]
		hud.message_queue.back().set_meta(&"coop_journal_source", {"kind":"event" if data.has("code") else "tutorial", "code":str(data.get("code","")), "source":_active, "scene":Util.World().scene_file_path, "scope":"shared"})

func serialize_player() -> Dictionary:
	return {"seen":seen.duplicate()}

func restore_campaign(data: Dictionary) -> void:
	_generation += 1
	catalog = data.duplicate(true)
	_queue.clear(); _active = ""; _flashing = false; _opened = false

func restore_player(data: Dictionary) -> void:
	seen = data.get("seen",{}).duplicate()
	for key in catalog:
		if not seen.has(key) and key not in _queue: _queue.append(key)
