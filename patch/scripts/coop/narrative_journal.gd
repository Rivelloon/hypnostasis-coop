extends Node
## Read-only campaign transcript. Never runs dialogue choices, callbacks or rewards.
## Broadcast eligibility is deliberately narrower than HUD visibility.

const MPSession = preload("res://scripts/mp/session/mp_session.gd")
const NODE_NAME := "CoopNarrativeJournal"
const MESSAGE_META := &"coop_journal_source"
const MAX_RECORDS := 6000
const MAX_TEXT := 4000
const PAGE_SIZE := 8
const PUBLIC_MESSAGE_CODES := [
	"tutorial_painkiller", "tutorial_beer", "room_crimson_hint", "laptop_magnum_hint",
	"apartment_helix_hint", "missing_person_found", "parking_power_notification", "slaughterhouse_contraption",
]
const PUBLIC_NPCS := [
	"anima", "corvid_male", "butcher_friendly", "cultist_acolyte",
	"masked_sorrow", "masked_fear", "masked_joy", "masked_servant", "owlman",
	"mannequin", "masked", "masked_jester", "prophet", "sage", "toy_friendly", "visage", "butcher_gatekeeper", "psilocybin", "afflicted", "dark_beast", "abomination",
]

var _shared: Dictionary = {}
var _private: Dictionary = {}
var _read: Dictionary = {}
var _observed: Dictionary = {}
var _timeline: Array[String] = []
var _sequence := 0
var _campaign_id := ""
var _reverse_locale := ""
var _reverse_keys: Dictionary = {}
var _layer: CanvasLayer
var _panel: PanelContainer
var _text: RichTextLabel
var _notice: Label
var _notice_time := 0.0
var _page := 0
var _open := false
var _live_message: Object
var _live_lines: Dictionary = {}
var _live_serial := 0

static func install(tree: SceneTree) -> Node:
	var existing := tree.root.get_node_or_null(NODE_NAME)
	if existing != null:
		return existing
	var journal: Node = load("res://scripts/coop/narrative_journal.gd").new()
	journal.name = NODE_NAME
	tree.root.add_child(journal)
	return journal

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	multiplayer.peer_connected.connect(_on_peer_connected)
	_build_ui()
	print("COOP_JOURNAL_READY: F8, read-only, public dialogue whitelist")

func _session() -> Node:
	return MPSession.current()

func _online() -> bool:
	var s := _session()
	return s != null and s.is_online()

func _scene() -> String:
	var scene := get_tree().current_scene
	return scene.scene_file_path if scene != null else ""

func _zh() -> bool:
	return TranslationServer.get_locale().begins_with("zh")

func _process(delta: float) -> void:
	_notice_time = maxf(0.0, _notice_time - delta)
	if is_instance_valid(_notice):
		_notice.visible = _notice_time > 0.0 and not _open
	_sample_hud()

func _sample_hud() -> void:
	var p = Util.Player()
	if p == null or not p.is_inside_tree():
		return
	var hud = p.hud
	if hud == null or not hud.is_node_ready() or hud.current_message == null:
		return
	if not hud.is_text_being_displayed():
		return
	var msg = hud.current_message
	var source: Dictionary = _source_for_message(msg)
	if source.is_empty():
		return
	var index := 0
	if int(msg.message_type) == 1:
		if hud.messages.is_empty():
			return
		index = msg.message.size() - hud.messages.size()
	elif not msg.has_meta(MESSAGE_META):
		return
	if index < 0 or index >= msg.message.size():
		return
	var raw: String = str(msg.message[index])
	var key: String = raw
	var channel := "general"
	if source.get("kind", "") == "event" and not str(source.get("code", "")).is_empty():
		key = "msg_%s_%d" % [source.code, index] if int(msg.message_type) == 1 else "msg_" + str(source.code)
		channel = "msg"
	else:
		key = _translation_key(raw)
	var entry := {
		"campaign_id": _campaign_id,
		"scene": source.get("scene", _scene()), "source": source.get("source", ""),
		"kind": source.get("kind", "local"), "code": source.get("code", ""),
		"scope": source.get("scope", "private"), "line": index,
		"group": str(source.get("code", "")) if source.get("kind", "") == "event" and not str(source.get("code", "")).is_empty() else JSON.stringify(msg.message).sha256_text(), "key": key.left(MAX_TEXT),
		"channel": channel, "fallback": str(hud.simple_message.get_parsed_text()).left(MAX_TEXT),
		"locale": TranslationServer.get_locale(),
	}
	entry["id"] = _entry_id(entry)
	var id: String = entry.id
	if hud.simple_message.visible_ratio >= 1.0:
		_read[id] = true
	if msg != _live_message:
		_live_message = msg
		_live_lines.clear()
		_live_serial += 1
	if entry.kind == "npc" and not _live_lines.has(index):
		_live_lines[index] = true
		if _online():
			if multiplayer.is_server(): _relay_npc(1,entry,_live_serial)
			else: _submit_npc.rpc_id(1,entry,_live_serial)
	if _observed.has(id):
		return
	_observed[id] = true
	if entry.scope == "shared" and _online():
		if multiplayer.is_server():
			_accept_proposal(entry, multiplayer.get_unique_id())
		else:
			_submit.rpc_id(1, entry)
	else:
		_add_private(entry)

func _source_for_message(msg: Object) -> Dictionary:
	if msg.has_meta(MESSAGE_META):
		return msg.get_meta(MESSAGE_META)
	if int(msg.get("message_type")) != 1:
		return {}
	var s := _session()
	var locks: Node = s.get_node_or_null("TalkLocks") if s != null else null
	if locks == null:
		return {}
	var path: String = str(locks.get("_mine"))
	if path.is_empty():
		return {}
	var npc := get_node_or_null(NodePath(path))
	if npc == null or not _public_npc(npc):
		return {}
	var source := {"scene": _scene(), "source": path, "kind": "npc", "scope": "shared"}
	msg.set_meta(MESSAGE_META, source)
	return source

func _public_npc(node: Node) -> bool:
	var script: Script = node.get_script()
	while script != null:
		if script.resource_path.get_file().get_basename() in PUBLIC_NPCS:
			return true
		script = script.get_base_script()
	return false

func _entry_id(entry: Dictionary) -> String:
	return JSON.stringify([
		entry.get("campaign_id", ""),
		entry.get("scene", ""), entry.get("source", ""), entry.get("kind", ""),
		entry.get("group", ""), entry.get("line", 0), entry.get("key", ""),
	]).sha256_text()

@rpc("any_peer", "call_remote", "reliable")
func _submit(entry: Dictionary) -> void:
	if multiplayer.is_server():
		_accept_proposal(entry, multiplayer.get_remote_sender_id())

func _accept_proposal(entry: Dictionary, peer: int) -> void:
	if not _validate_source(entry, peer):
		return
	var clean := _clean_entry(entry)
	var id: String = clean.id
	if _shared.has(id):
		return
	_sequence += 1
	clean["sequence"] = _sequence
	clean["speaker"] = peer
	_commit(clean, peer != multiplayer.get_unique_id())
	if _online():
		_receive.rpc(clean)

func _validate_source(entry: Dictionary, peer: int) -> bool:
	if str(entry.get("campaign_id", "")) != _campaign_id:
		return false
	if str(entry.get("scene", "")) != _scene():
		return false
	var s := _session()
	if s == null:
		return false
	if peer != multiplayer.get_unique_id() and peer not in s.peers_in_scene():
		return false
	var path: String = str(entry.get("source", ""))
	var node := get_node_or_null(NodePath(path)) if not path.is_empty() else null
	if node == null:
		return false
	if str(entry.get("kind", "")) == "npc":
		var locks := s.get_node_or_null("TalkLocks")
		return locks != null and _public_npc(node) and int(locks._locks.get(path, 0)) == peer
	if str(entry.get("kind", "")) == "event" and node is EventMessage:
		var code: String = str(entry.get("code", ""))
		var line := int(entry.get("line", -1))
		if code not in PUBLIC_MESSAGE_CODES or node.message_code != code or line < 0:
			return false
		if node.simple_message:
			return line == 0 and entry.get("key", "") == "msg_" + code
		return line < node.messages.size() and entry.get("key", "") == "msg_%s_%d" % [code, line]
	return false

func _clean_entry(entry: Dictionary) -> Dictionary:
	var clean: Dictionary = {}
	for key in ["campaign_id", "scene", "source", "kind", "code", "group", "key", "channel", "fallback", "locale"]:
		clean[key] = str(entry.get(key, "")).left(MAX_TEXT)
	clean["line"] = maxi(0, int(entry.get("line", 0)))
	clean["scope"] = "shared"
	clean["id"] = _entry_id(clean)
	return clean

@rpc("authority", "call_remote", "reliable")
func _receive(entry: Dictionary) -> void:
	_commit(entry, true)

func _commit(entry: Dictionary, announce: bool) -> void:
	var id: String = str(entry.get("id", ""))
	if id.is_empty() or _shared.has(id):
		return
	_shared[id] = entry.duplicate(true)
	if not id in _timeline:
		_timeline.append(id)
	_trim()
	if announce and not _read.has(id):
		_notice.text = "队友的新记录 · F8 回看" if _zh() else "New team transcript · F8 to read"
		_notice_time = 3.0
	if _open:
		_render()

func _add_private(entry: Dictionary) -> void:
	var id: String = entry.id
	if _private.has(id):
		return
	_private[id] = entry.duplicate(true)
	_timeline.append(id)
	_trim()

func _trim() -> void:
	while _timeline.size() > MAX_RECORDS:
		var id: String = _timeline.pop_front()
		_shared.erase(id)
		_private.erase(id)
		_read.erase(id)

func _translation_key(value: String) -> String:
	var locale := TranslationServer.get_locale()
	if locale != _reverse_locale:
		_reverse_locale = locale
		_reverse_keys.clear()
		var tables: Array = []
		var main: Translation = TranslationServer.get_translation_object(locale)
		if main != null:
			tables.append(main)
		for property in ["_msg_translations", "_prop_translations", "_puzzle_translations"]:
			var bank = L10n.get(property)
			if bank is Array:
				for table in bank:
					if table is Translation and table.locale == locale:
						tables.append(table)
		for table in tables:
			for key in table.get_message_list():
				var translated: String = table.get_message(key)
				if not translated.is_empty():
					_reverse_keys[translated] = str(key)
	return str(_reverse_keys.get(value, value))

func _display_line(entry: Dictionary) -> String:
	var key: String = str(entry.get("key", ""))
	var value: String = L10n.tr_msg(key) if entry.get("channel", "") == "msg" or key.begins_with("msg_") else str(TranslationServer.translate(key))
	if value == key:
		value = str(entry.get("fallback", key))
	var regex := RegEx.new()
	regex.compile("\\[img[^\\]]*\\].*?\\[/img\\]")
	value = regex.sub(value, "", true)
	regex.compile("\\[[^\\]]*\\]")
	return regex.sub(value, "", true)

func _build_ui() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 90
	add_child(_layer)
	_panel = PanelContainer.new()
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.hide()
	_layer.add_child(_panel)
	_text = RichTextLabel.new()
	_text.bbcode_enabled = false
	_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_text.add_theme_font_size_override("normal_font_size", 18)
	_text.scroll_active = true
	_panel.add_child(_text)
	_notice = Label.new()
	_notice.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_notice.add_theme_color_override("font_color", Color(0.85, 0.9, 0.85))
	_notice.add_theme_font_size_override("font_size", 17)
	_layer.add_child(_notice)
	L10n.apply_ui_font(_panel)
	L10n.apply_ui_font(_notice)
	get_viewport().size_changed.connect(_layout)
	_layout()

func _layout() -> void:
	var size := get_viewport().get_visible_rect().size
	var width := minf(760.0, size.x * 0.68)
	_panel.position = Vector2(size.x - width - 24.0, 40.0)
	_panel.size = Vector2(width, maxf(240.0, size.y - 100.0))
	_notice.position = Vector2(maxf(12.0, size.x - 360.0), 18.0)

func _input(event: InputEvent) -> void:
	if preload("res://scripts/coop/ui_input_guard.gd").text_entry_active(get_tree()): return
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	if event.keycode == KEY_F8:
		_open = not _open
		_panel.visible = _open
		if _open:
			_page = maxi(0, (_timeline.size() - 1) / PAGE_SIZE)
			_render()
		get_viewport().set_input_as_handled()
	elif _open and event.keycode == KEY_ESCAPE:
		_open = false
		_panel.hide()
		get_viewport().set_input_as_handled()
	elif _open and event.keycode in [KEY_PAGEUP, KEY_PAGEDOWN]:
		_page += -1 if event.keycode == KEY_PAGEUP else 1
		_page = clampi(_page, 0, maxi(0, (_timeline.size() - 1) / PAGE_SIZE))
		_render()
		get_viewport().set_input_as_handled()
	elif _open and event.keycode in [KEY_HOME, KEY_END]:
		_text.scroll_to_line(0 if event.keycode == KEY_HOME else maxi(0, _text.get_line_count() - 1))
		get_viewport().set_input_as_handled()

func _render() -> void:
	var lines: Array[String] = []
	lines.append("同行记录 · F8 / Esc 关闭" if _zh() else "Campaign transcript · F8 / Esc to close")
	lines.append("PgUp / PgDn 翻页 · Home / End 页内滚动 · 游戏继续运行" if _zh() else "PgUp / PgDn: pages · Home / End: scroll · Game keeps running")
	lines.append("%d / %d\n" % [_page + 1, maxi(1, ceili(_timeline.size() / float(PAGE_SIZE)))])
	if _timeline.is_empty():
		lines.append("尚无已发生的记录。" if _zh() else "No observed dialogue yet.")
	for i in range(_page * PAGE_SIZE, mini(_timeline.size(), (_page + 1) * PAGE_SIZE)):
		var id := _timeline[i]
		var entry: Dictionary = _shared.get(id, _private.get(id, {}))
		if entry.is_empty():
			continue
		var label := "共同记录" if _zh() else "Team transcript"
		if _private.has(id):
			label = "个人记录" if _zh() else "Personal transcript"
		lines.append("— %s —\n%s\n" % [label, _display_line(entry)])
		_read[id] = true
	_text.text = "\n".join(lines)
	_text.scroll_to_line(0)

func _tutorials() -> Node:
	return get_node_or_null("/root/MPSession/TutorialPresenter")

func serialize_campaign() -> Dictionary:
	var entries: Array = []
	for id in _timeline:
		if _shared.has(id):
			entries.append(_shared[id].duplicate(true))
	return {"version": 1, "campaign_id": _campaign_id, "sequence": _sequence, "entries": entries, "tutorials": _tutorials().catalog.duplicate(true) if _tutorials() != null else {}}

func serialize_player() -> Dictionary:
	return {"version": 1, "read": _read.duplicate(), "private": _private.values().duplicate(true), "tutorials": _tutorials().serialize_player() if _tutorials() != null else {}}

func serialize() -> Dictionary:
	return {"campaign": serialize_campaign(), "player": serialize_player()}

func restore_campaign(data: Dictionary) -> void:
	if _tutorials() != null: _tutorials().restore_campaign(data.get("tutorials", {}))
	_open = false
	if is_instance_valid(_panel):
		_panel.hide()
	_shared.clear()
	_npc_seen.clear()
	_timeline = _timeline.filter(func(id): return _private.has(id))
	_observed.clear()
	_campaign_id = str(data.get("campaign_id", ""))
	_sequence = int(data.get("sequence", 0))
	for entry in data.get("entries", []):
		if entry is Dictionary:
			_commit(entry, false)
	if _open:
		_render()

func restore_player(data: Dictionary) -> void:
	if _tutorials() != null: _tutorials().restore_player(data.get("tutorials", {}))
	_private.clear()
	_timeline = _timeline.filter(func(id): return _shared.has(id))
	_observed.clear()
	_read = data.get("read", {}).duplicate()
	for entry in data.get("private", []):
		if entry is Dictionary and entry.has("id"):
			_add_private(entry)

func restore(data: Dictionary) -> void:
	reset_campaign()
	restore_campaign(data.get("campaign", {}))
	restore_player(data.get("player", {}))

func reset_campaign(campaign_id: String = "") -> void:
	if _tutorials() != null:
		_tutorials().restore_campaign({})
		_tutorials().restore_player({})
	_shared.clear()
	_npc_seen.clear()
	_private.clear()
	_read.clear()
	_observed.clear()
	_timeline.clear()
	_sequence = 0
	_campaign_id = campaign_id
	_open = false
	if is_instance_valid(_panel):
		_panel.hide()

func _on_peer_connected(peer: int) -> void:
	if _online() and multiplayer.is_server():
		_send_snapshot.call_deferred(peer)

func _send_snapshot(peer: int) -> void:
	if not _online() or peer not in multiplayer.get_peers():
		return
	_snapshot_begin.rpc_id(peer, _campaign_id, _sequence)
	var entries: Array = serialize_campaign().entries
	for start in range(0, entries.size(), 32):
		_snapshot_chunk.rpc_id(peer, entries.slice(start, start + 32))

@rpc("authority", "call_remote", "reliable")
func _snapshot_begin(campaign_id: String, sequence: int) -> void:
	_shared.clear()
	_npc_seen.clear()
	_timeline = _timeline.filter(func(id): return _private.has(id))
	_campaign_id = campaign_id
	_sequence = sequence

@rpc("authority", "call_remote", "reliable")
func _snapshot_chunk(entries: Array) -> void:
	for entry in entries:
		if entry is Dictionary:
			_commit(entry, false)

var _npc_seen: Dictionary = {}

@rpc("any_peer","call_remote","reliable")
func _submit_npc(entry: Dictionary, serial: int) -> void:
	if multiplayer.is_server(): _relay_npc(multiplayer.get_remote_sender_id(),entry,serial)

func _relay_npc(peer: int,entry: Dictionary,serial: int) -> void:
	if entry.get("kind") != "npc" or not _validate_source(entry,peer): return
	var token := "%s:%d:%d:%s" % [_campaign_id,peer,serial,str(entry.get("id",""))]
	if _npc_seen.has(token): return
	_npc_seen[token] = true
	var source := get_node_or_null(NodePath(str(entry.source)))
	var name := _npc_name(source)
	var clean := _clean_entry(entry)
	# Live relay is separate from saved F8 entries: re-reading a conversation
	# is visible again, while reconnect/history restore never floods chat.
	_npc_chat.rpc(name,_display_line(clean))

@rpc("authority","call_local","reliable")
func _npc_chat(npc_name: String,line: String) -> void:
	var chat = _session().get_node_or_null("Chat")
	if chat != null: chat.npc_line(npc_name,line)

func _npc_name(node: Node) -> String:
	var names := {"anima":"阿尼玛","owlman":"猫头鹰人","mannequin":"人偶","corvid_male":"渡鸦","butcher_friendly":"屠夫","butcher_gatekeeper":"看门屠夫","cultist_acolyte":"信徒","masked_sorrow":"悲伤面具","masked_fear":"恐惧面具","masked_joy":"喜悦面具","masked_servant":"侍者","masked":"面具客人","masked_jester":"小丑","prophet":"先知","sage":"贤者","toy_friendly":"玩具","visage":"面容","psilocybin":"迷幻者","afflicted":"受难者","dark_beast":"黑暗野兽","abomination":"畸变"}
	if node == null: return "NPC"
	var script: Script = node.get_script()
	while script != null:
		var key := script.resource_path.get_file().get_basename()
		if names.has(key): return str(names[key]) if _zh() else key.capitalize()
		script = script.get_base_script()
	return str(node.name)
