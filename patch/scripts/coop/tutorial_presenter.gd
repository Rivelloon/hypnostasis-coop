extends Node
const SHARED_LESSONS := ["room_crimson_hint", "laptop_magnum_hint", "apartment_helix_hint", "parking_power_notification", "missing_person_found"]
## Shared, presentation-only first-use lessons. Notes, choices and upgrade
## callbacks stay local. Knowledge and level II are shared; active attunement stays personal.
var catalog: Dictionary = {}
var personal_catalog: Dictionary = {}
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

func learned_symbol(symbol: int) -> void:
	# Discovery also comes from Anima's Luna purchase and SharedProgress, not
	# only a note. Each new knowledge grant queues its own presentation; the
	# existing authoritative grant/sync still owns who actually learns it.
	if not _online() or Util.World() == null or symbol <= TransformationCircle.Symbol.NONE or symbol >= TransformationCircle.Symbol.size(): return
	var key := "symbol:" + str(symbol)
	if not catalog.has(key): catalog[key] = {"symbol":symbol}
	if not seen.has(key) and key != _active and key not in _queue: _queue.append(key)

func learned_recipe(recipe: String) -> void:
	if not _online() or not Items.crafting_recipe_notes.has(recipe): return
	var key := "recipe:"+recipe
	catalog[key]={"recipe":recipe}
	if not seen.has(key) and key!=_active and key not in _queue: _queue.append(key)

func share_event(event: Node) -> bool:
	if event.get_meta("coop_personal_lesson",false): return true
	if not _online() or not _lesson_event(event): return false
	_request(Util.World().scene_file_path, str(Util.World().get_path_to(event)))
	return true

func _lesson_event(event: Node) -> bool:
	if not event is EventMessage or not _lesson_code(event.message_code) or event.event_message_end != null: return false
	for choice in event.choice_events:
		if choice != null: return false
	return true

static func _lesson_code(code: String) -> bool:
	return code.begins_with("tutorial_") or code in SHARED_LESSONS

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
	elif preload("res://scripts/coop/source_identity.gd").has(source, "res://scripts/notes/note_symbol.gd"):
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
	var data: Dictionary = personal_catalog.get(_active,catalog.get(_active,{}))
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
	elif data.has("recipe"):
		var path := "res://resources/notes/"+str(data.recipe)+".tres"
		var note: Resource=load(path) if ResourceLoader.exists(path) else null
		var title: String=L10n.tr_note(note.name) if note!=null else str(data.recipe)
		_show([tr("NOTE_RECIPE_PICKUP_MSG") % title,tr("You have unlocked new crafting recipes.")])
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
		var data: Dictionary = personal_catalog.get(_active,catalog.get(_active,{}))
		hud.message_queue.back().set_meta(&"coop_journal_source", {"kind":"event" if data.has("code") else "tutorial", "code":str(data.get("code","")), "source":_active, "scene":Util.World().scene_file_path, "scope":"private"})

func serialize_player() -> Dictionary:
	return {"seen":seen.duplicate(),"lessons":personal_catalog.duplicate(true)}

func restore_campaign(data: Dictionary) -> void:
	_generation += 1
	catalog = data.duplicate(true)
	_queue.clear(); _active = ""; _flashing = false; _opened = false

func restore_player(data: Dictionary) -> void:
	seen = data.get("seen",{}).duplicate()
	personal_catalog = data.get("lessons",{}).duplicate(true)
	for key in personal_catalog:
		if not seen.has(key) and key not in _queue: _queue.append(key)
	for key in catalog:
		if not seen.has(key) and key not in _queue: _queue.append(key)

static func valid_saved(data: Variant, campaign: bool) -> bool:
	if not data is Dictionary or data.size() > 128: return false
	var items = data if campaign else data.get("seen",{})
	if not items is Dictionary or items.size() > 128: return false
	for key in items:
		if not key is String or key.length()>160 or not ((key.begins_with("message:") and _lesson_code(key.trim_prefix("message:"))) or key.begins_with("symbol:") or (key.begins_with("recipe:") and Items.crafting_recipe_notes.has(key.trim_prefix("recipe:"))) or (not campaign and key.begins_with("personal:") and _lesson_code(key.trim_prefix("personal:")))): return false
		if not campaign:
			if items[key] != true: return false
			continue
		var row = items[key]
		if not row is Dictionary: return false
		if key.begins_with("symbol:"):
			if not _whole_number(row.get("symbol")) or row.symbol < 0 or row.symbol >= TransformationCircle.Symbol.size() or key != "symbol:"+str(int(row.symbol)): return false
		elif key.begins_with("recipe:"):
			if not row.get("recipe") is String or key!="recipe:"+row.recipe or not Items.crafting_recipe_notes.has(row.recipe): return false
		else:
			if not row.get("code") is String or key != "message:"+row.code or not _whole_number(row.get("count")) or row.count < 0 or row.count > 64 or not row.get("simple") is bool: return false
	if not campaign:
		var lessons=data.get("lessons",{})
		if not lessons is Dictionary or lessons.size()>128: return false
		for key in lessons:
			if not key is String or not key.begins_with("personal:"): return false
			var row=lessons[key]
			if not row is Dictionary or not row.get("code") is String or key!="personal:"+row.code or not _lesson_code(row.code) or not _whole_number(row.get("count")) or row.count<0 or row.count>64 or not row.get("simple") is bool: return false
	return true

static func _whole_number(value: Variant) -> bool:
	# CheckpointStore's JSON round-trip represents even integral numbers as float.
	return (value is int or value is float) and is_finite(float(value)) and float(value) == floor(float(value))

func personal_pickup_event(event: Node) -> void:
	# Separate replayable presentation from the original one-shot world chain.
	var cursor: Node=event
	var visited := {}
	while cursor!=null and not visited.has(cursor):
		visited[cursor]=true
		if _lesson_event(cursor):
			var key := "personal:"+str(cursor.message_code)
			personal_catalog[key]={"code":cursor.message_code,"count":cursor.messages.size(),"simple":cursor.simple_message}
			cursor.set_meta("coop_personal_lesson",true)
			if not seen.has(key) and key!=_active and key not in _queue: _queue.append(key)
		cursor=cursor.next_event
	event.activate()
