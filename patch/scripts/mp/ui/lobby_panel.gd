

















extends CanvasLayer

const CoopUI = preload("res://scripts/coop/ui_input_guard.gd")
const Admission = preload("res://scripts/coop/campaign_admission.gd")
const ModVersion = preload("res://scripts/coop/mod_version.gd")

const MPSession: = preload("res://scripts/mp/session/mp_session.gd")
const FONT: = preload("res://resources/fonts/ModernDOS9x16.ttf")
const BUTTON_THEME: = preload("res://resources/styles/default_button.tres")
const CLOSE_ICON: = preload("res://resources/textures/vgui/button_close_small.png")
const START_SCENE: = "res://scenes/transition/transition1.tscn"
const NODE_NAME: = "MPLobbyPanel"
const BASE_SIZE: = Vector2(620, 550)
const HOVER_COLOR: = Color(0.5, 0, 0)
const TEXT_COLOR: = Color(0.85, 0.85, 0.85)
const DIM_COLOR: = Color(0.6, 0.6, 0.6)


static func open(tree: SceneTree) -> String:
	if not Util.is_in_main_menu():
		return "Open the co-op lobby from the main menu."
	var existing: = tree.root.get_node_or_null(NODE_NAME)
	if existing != null and not existing.is_queued_for_deletion():
		return "The co-op lobby is already open."
	MPSession.get_session(tree)
	var panel: = CanvasLayer.new()
	panel.set_script(load("res://scripts/mp/ui/lobby_panel.gd"))
	panel.name = NODE_NAME
	tree.root.add_child.call_deferred(panel)
	if not tree.root.get_node("Steamworks").is_steam_enabled():
		return "Opening the co-op lobby. Steam isn't running, so it only offers the LAN test."
	return "Opening the co-op lobby."

const LANGUAGE_PATH := "user://coop_lobby_language.cfg"
var _language := "en"
var _language_picker: OptionButton
var _f: = 1.0
var _window: PanelContainer
var _status: Label
var _players: VBoxContainer
var _buttons: HBoxContainer
var _friends_header: Label
var _friends: VBoxContainer
var _lobby: Node
var _signature: = ""
var _refresh_accum: = 0.0
var _dirty: = false
var _dragging: = false
var _choosing: = false
var _games: Array[Dictionary] = []
var _notice: = ""
var _launching: = false
var _ban_armed: = 0
var _drag_offset: = Vector2.ZERO
var _lan_mode := false
var _lan_address := "127.0.0.1"
var _team_rule: CheckButton
var _connection_mode: OptionButton
var _address_row: HBoxContainer
var _address_input: LineEdit
var _capacity: OptionButton
var _capacity_count: Label

func _load_language() -> void:
	_language = "zh_CN" if CoopUI.chinese() else "en"
	var config := ConfigFile.new()
	if config.load(LANGUAGE_PATH) == OK:
		var code = config.get_value("lobby", "language", "")
		if code in ["zh_CN", "en"]: _language = code

func _select_language(index: int) -> void:
	var code := "zh_CN" if index == 0 else "en"
	if code == _language: return
	_language = code
	if _choosing: _games = _list_games()
	var config := ConfigFile.new()
	config.set_value("lobby", "language", code)
	if config.save(LANGUAGE_PATH) != OK:
		push_warning("Could not save co-op lobby language")
	# Defer rebuilding until the popup finishes delivering item_selected.
	_rebuild_language.call_deferred()

func _rebuild_language() -> void:
	if not is_inside_tree() or is_queued_for_deletion(): return
	_rescale(_scaling())
	_language_picker.grab_focus.call_deferred()

func _ready() -> void :
	_load_language()
	layer = 50
	process_mode = Node.PROCESS_MODE_ALWAYS
	_lan_mode = "--mp-lobby-lan" in OS.get_cmdline_user_args() or not Steamworks.is_steam_enabled() or not ClassDB.class_exists("SteamMultiplayerPeer")
	_f = _scaling()
	_build()
	get_viewport().gui_focus_changed.connect(_on_focus_changed)
	_refresh(true)
	_center.call_deferred()
	_focus_first.call_deferred()





func _scaling() -> float:
	var menu: = get_tree().current_scene
	var control: = menu.get_node_or_null("Control") as Control if menu else null
	var preferred := Util.get_ui_scaling_factor() * (control.scale.x if control else 1.0)
	var bounds := get_viewport().get_visible_rect().size
	return minf(preferred, minf((bounds.x - 24.0) / BASE_SIZE.x, (bounds.y - 24.0) / BASE_SIZE.y))


func _rescale(f: float) -> void :
	var centre: = _window.position + _window.size / 2.0
	_window.free()
	_f = f
	_build()
	_signature = ""
	_refresh(true)
	_window.position = centre - BASE_SIZE * _f / 2.0
	_clamp_window.call_deferred()
	_focus_first.call_deferred()

func _session() -> Node:
	return get_node_or_null("/root/MPSession")

func _get_lobby() -> Node:
	if is_instance_valid(_lobby):
		return _lobby
	var s: = _session()
	_lobby = s.get_node_or_null("SteamLobby") if s else null
	if _lobby != null:


		_lobby.changed.connect(_mark_dirty)
	return _lobby

func _mark_dirty() -> void :
	_dirty = true

func _steam_ok() -> bool:
	if _lan_mode:
		return false
	var l: = _get_lobby()
	return l != null and l._steam != null



func _build() -> void :
	_window = PanelContainer.new()
	_window.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_window.size = BASE_SIZE * _f
	_window.add_theme_stylebox_override("panel", _flat(Color(0.102, 0.102, 0.102, 0.808), 0, Color.TRANSPARENT, 3))
	add_child(_window)
	var col: = VBoxContainer.new()
	col.add_theme_constant_override("separation", 0)
	_window.add_child(col)

	var grabber: = PanelContainer.new()
	grabber.custom_minimum_size.y = 46 * _f
	grabber.mouse_default_cursor_shape = Control.CURSOR_MOVE
	var gstyle: = _flat(Color(0.133, 0.133, 0.133, 1), 0, Color(0.28, 0.28, 0.28), 0)
	gstyle.border_width_bottom = 1
	gstyle.content_margin_left = 12 * _f
	grabber.add_theme_stylebox_override("panel", gstyle)
	grabber.gui_input.connect(_on_grabber_input)
	col.add_child(grabber)
	var bar: = HBoxContainer.new()
	grabber.add_child(bar)
	var title: = _label(_tr("合作战役", "Co-op") + " · " + ModVersion.display_version(_tr("开发版", "Dev")), 22, TEXT_COLOR)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	bar.add_child(title)
	_language_picker = OptionButton.new()
	_language_picker.name = "LobbyLanguage"
	_language_picker.add_item("简体中文")
	_language_picker.add_item("English")
	_language_picker.select(0 if _language == "zh_CN" else 1)
	_language_picker.tooltip_text = _tr("大厅语言", "Lobby language")
	_language_picker.add_theme_font_size_override("font_size", roundi(17 * _f))
	_language_picker.get_popup().add_theme_font_override("font", CoopUI.font())
	_language_picker.item_selected.connect(_select_language)
	bar.add_child(_language_picker)
	var close: = Button.new()
	close.flat = true
	close.icon = CLOSE_ICON
	close.expand_icon = true
	close.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	close.custom_minimum_size = Vector2(46, 46) * _f
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(_close)
	bar.add_child(close)

	var margin: = MarginContainer.new()
	margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, roundi(20 * _f))
	for side in ["top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, roundi(16 * _f))
	col.add_child(margin)
	var body: = VBoxContainer.new()
	body.add_theme_constant_override("separation", roundi(10 * _f))
	margin.add_child(body)
	_connection_mode = OptionButton.new()
	_connection_mode.add_item(_tr("Steam 好友房间", "Steam friends"))
	_connection_mode.add_item(_tr("局域网 / IP 直连", "LAN / direct IP"))
	_connection_mode.set_item_disabled(0, not Steamworks.is_steam_enabled() or not ClassDB.class_exists("SteamMultiplayerPeer"))
	_connection_mode.select(1 if _lan_mode else 0)
	_connection_mode.add_theme_font_override("font", L10n.get_ui_font())
	_connection_mode.item_selected.connect(func(index):
		_lan_mode = index == 1
		_notice = ""
		_refresh(true)
	)
	body.add_child(_connection_mode)
	_address_row = HBoxContainer.new()
	_address_row.add_child(_label(_tr("房主地址", "Host address"), 18, TEXT_COLOR))
	_address_input = LineEdit.new()
	_address_input.text = _lan_address
	_address_input.placeholder_text = "192.168.1.100"
	_address_input.max_length = 253
	_address_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_address_input.text_changed.connect(func(value): _lan_address = value.strip_edges())
	_address_input.text_submitted.connect(func(_value): _join_lan())
	_address_row.add_child(_address_input)
	body.add_child(_address_row)
	_team_rule = CheckButton.new()
	_team_rule.text = _tr("多人设置 · 友军伤害", "Multiplayer settings · Friendly fire")
	_team_rule.tooltip_text = _tr("房主控制队友武器直击和炸弹误伤", "Host controls teammate weapon hits and bomb blasts")
	_team_rule.toggled.connect(func(on: bool):
		if _is_host(): _session().set_friendly_fire(on)
	)
	body.add_child(_team_rule)
	var capacity_row := HBoxContainer.new()
	capacity_row.add_child(_label(_tr("人数上限（含房主）", "Player limit (including host)"), 18, TEXT_COLOR))
	_capacity = OptionButton.new()
	_capacity.add_theme_font_override("font", L10n.get_ui_font())
	for count in [2, 3, 4]: _capacity.add_item(_tr("%d 人", "%d players") % count, count)
	_capacity.item_selected.connect(func(index):
		_notice = _session().set_player_limit(_capacity.get_item_id(index))
		_refresh(true)
	)
	capacity_row.add_child(_capacity)
	_capacity_count = _label("", 16, DIM_COLOR)
	capacity_row.add_child(_capacity_count)
	body.add_child(capacity_row)

	_status = _label("", 18, DIM_COLOR)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


	_status.custom_minimum_size.x = (BASE_SIZE.x - 40) * _f
	body.add_child(_status)
	body.add_child(_label("Players", 20, TEXT_COLOR))
	_players = VBoxContainer.new()
	_players.add_theme_constant_override("separation", roundi(6 * _f))
	body.add_child(_players)
	_buttons = HBoxContainer.new()
	_buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	_buttons.add_theme_constant_override("separation", roundi(24 * _f))
	body.add_child(_buttons)
	var sep: = HSeparator.new()
	sep.add_theme_constant_override("separation", roundi(12 * _f))
	body.add_child(sep)
	_friends_header = _label("Friends in a lobby", 20, TEXT_COLOR)
	body.add_child(_friends_header)
	var scroll: = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(scroll)
	_friends = VBoxContainer.new()
	_friends.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_friends.add_theme_constant_override("separation", roundi(6 * _f))
	scroll.add_child(_friends)

func _flat(bg: Color, border: int, border_color: Color, bottom_radius: int) -> StyleBoxFlat:
	var sb: = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_blend = true
	sb.set_border_width_all(border)
	sb.border_color = border_color
	sb.corner_radius_bottom_left = bottom_radius
	sb.corner_radius_bottom_right = bottom_radius
	sb.corner_detail = 5
	return sb

func _label(text: String, size: int, color: Color) -> Label:
	var l: = Label.new()
	l.text = text
	l.add_theme_font_override("font", L10n.get_ui_font())
	l.add_theme_font_size_override("font_size", roundi(size * _f))
	l.add_theme_color_override("font_color", color)
	return l

func _button(text: String, key: String, action: Callable) -> Button:
	var b: = Button.new()
	b.text = text
	b.theme = BUTTON_THEME
	b.add_theme_font_override("font", L10n.get_ui_font())
	b.add_theme_font_size_override("font_size", roundi(18 * _f))
	b.add_theme_color_override("font_hover_color", HOVER_COLOR)
	b.add_theme_color_override("font_focus_color", HOVER_COLOR)
	b.custom_minimum_size.x = 100 * _f
	b.set_meta("key", key)
	b.mouse_entered.connect(Util.play_ui_sound_hover)
	b.pressed.connect( func():
		Util.play_ui_sound_click()
		action.call()
	)
	return b

func _person_row(steam_id: int, person: String, tag: String) -> HBoxContainer:
	var row: = HBoxContainer.new()
	row.add_theme_constant_override("separation", roundi(12 * _f))
	var pic: = TextureRect.new()
	pic.custom_minimum_size = Vector2(32, 32) * _f
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var l: = _get_lobby()
	if steam_id != 0 and l != null:
		pic.texture = l.avatar(steam_id)
	row.add_child(pic)
	var n: = _label(person.replace("\n", " ").replace("\r", " ").left(24), 18, TEXT_COLOR)
	n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	n.clip_text = true
	n.set_meta("literal_player_name", true)
	n.custom_minimum_size.x = 40 * _f
	n.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(n)
	if tag != "":
		var t: = _label(tag, 16, DIM_COLOR)
		t.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(t)
	return row





func _moderation() -> Node:
	var s: = _session()
	return s.get_node_or_null("Moderation") if s != null else null

func _moderation_ids() -> Array:
	var mod: = _moderation()
	return mod._ids.keys() if mod != null else []

func _add_moderation_buttons(row: HBoxContainer, peer: int) -> void :
	var mod: = _moderation()
	if mod == null or peer <= 1:
		return
	var spacer: = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	var kick: = _button("Kick", "kick_%d" % peer, func():
		_ban_armed = 0
		mod.kick(peer, false)
		_refresh(true))
	kick.custom_minimum_size.x = 80 * _f
	row.add_child(kick)
	var armed: = _ban_armed == peer
	var ban: = _button("Sure?" if armed else "Ban", "ban_%d" % peer, func():
		if _ban_armed == peer:
			_ban_armed = 0
			mod.kick(peer, true)
		else:
			_ban_armed = peer
		_refresh(true))
	ban.custom_minimum_size.x = 80 * _f
	if armed:
		ban.add_theme_color_override("font_color", Color(0.88, 0.36, 0.3))
	row.add_child(ban)



func _process(delta: float) -> void :
	if not Util.is_in_main_menu():



		_free_session_if_unused()
		queue_free()
		return
	var f: = _scaling()
	if not is_equal_approx(f, _f):
		_rescale(f)
	_refresh_accum += delta
	if _refresh_accum >= 1.0 or _dirty:
		_refresh_accum = 0.0
		_dirty = false
		_refresh(false)
	_clamp_window()


func _refresh(force: bool) -> void :
	if not is_inside_tree():
		return
	var s: = _session()
	var l: = _get_lobby()
	var steam: = _steam_ok()
	var members: Array[Dictionary] = []
	var friends: Array[Dictionary] = []
	if steam:
		members = l.members()
		friends = l.friends_in_lobbies()
	var online: bool = s != null and s.is_online()
	var server: bool = online and s.multiplayer.is_server()
	var connecting: bool = s != null and not online and s.is_inside_tree()\
	and not s.multiplayer.multiplayer_peer is OfflineMultiplayerPeer
	_connection_mode.disabled = online or connecting or (l != null and (l.in_lobby() or l.busy()))
	_team_rule.visible = online
	_team_rule.disabled = not server
	_team_rule.set_pressed_no_signal(online and s.friendly_fire)
	if s != null:
		_capacity.select(s.player_limit() - 2)
		_capacity.tooltip_text = _localized(s.player_limit_error())
		_capacity.disabled = not _capacity.tooltip_text.is_empty()
		var count: int = members.size() if steam and not members.is_empty() else (s.multiplayer.get_peers().size() + 1 if online else 1)
		_capacity_count.text = "%d / %d" % [count, s.player_limit()]
	_address_row.visible = not steam
	_address_input.editable = not online and not connecting
	if not server or (steam and not l.in_lobby()):
		_choosing = false
	var lan_names: Array = []
	if online and not steam:
		var board = s.get_node("Scoreboard")
		lan_names.append(board.display_name(s.multiplayer.get_unique_id()))
		for id in s.multiplayer.get_peers(): lan_names.append(board.display_name(id))
	var sig: = JSON.stringify([steam, lan_names, l.status if l else "", l.in_lobby() if l else false, l.busy() if l else false,
		s.get_role() if s != null else "",
		online, server, connecting, Array(s.multiplayer.get_peers()) if online else [], 
		members.map( func(m): return [m.id, m.name, l.avatar(m.id) != null]), 
		friends.map( func(fr): return [fr.id, fr.name, fr.lobby, l.avatar(fr.id) != null]), 
		_choosing, _games, _notice, _launching, _ban_armed, _moderation_ids(), s.player_limit() if s != null else 4])
	if sig == _signature and not force:
		return
	_signature = sig
	var focused: = get_viewport().gui_get_focus_owner()
	var focus_key: String = focused.get_meta("key", "") if focused and _window.is_ancestor_of(focused) else ""

	for box in [_players, _buttons, _friends]:
		for c in box.get_children():
			box.remove_child(c)
			c.queue_free()

	if steam:
		_fill_steam(l, members, friends, server)
	else:
		_fill_lan(s, online, server, connecting)


	_window.set_deferred("size", BASE_SIZE * _f)
	_localize_controls(_window)
	_clamp_window.call_deferred()

	if focus_key != "":
		for b in _buttons.get_children() + _friends.find_children("*", "Button", true, false):
			if b.get_meta("key", "") == focus_key:
				b.grab_focus()
				return
		_focus_first.call_deferred()

func _fill_steam(l: Node, members: Array[Dictionary], friends: Array[Dictionary], server: bool) -> void :
	_status.text = _notice if not _notice.is_empty() else (l.status if l.status != "" else "Host a lobby, or join a friend's.")
	_friends_header.text = "Friends in a lobby"
	_friends_header.show()
	if members.is_empty():
		_players.add_child(_person_row(l.my_id(), Steamworks._steam.getPersonaName(), "(not in a lobby)"))
	for m in members:
		var tag: = "host" if m.host else ""
		if m.me:
			tag = (tag + ", you") if tag != "" else "you"
		var row: = _person_row(m.id, m.name, "(%s)" % tag if tag != "" else "")
		if server and not m.me:
			var mod: = _moderation()
			_add_moderation_buttons(row, mod.peer_for_player_id("steam:%d" % m.id) if mod != null else 0)
		_players.add_child(row)
	if l.busy():
		pass
	elif server and _choosing:
		_fill_choice()
		return
	elif not l.in_lobby():
		_buttons.add_child(_button("Host", "host", l.host))
	else:
		_buttons.add_child(_button("Invite friends", "invite", l.invite))
		if server:
			_buttons.add_child(_button("Start", "start", _start))
		_buttons.add_child(_button("Leave", "leave", l.leave))
	if friends.is_empty():
		_friends.add_child(_label("None right now. Friends who host show up here.", 16, DIM_COLOR))
	for fr in friends:
		var row: = _person_row(fr.id, fr.name, "")
		var spacer: = Control.new()
		spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(spacer)
		row.add_child(_button("Join", "join_%d" % fr.id, l.join.bind(fr.lobby)))
		_friends.add_child(row)

func _fill_lan(s: Node, online: bool, server: bool, connecting: bool) -> void :
	_friends_header.hide()
	if s == null:
		_status.text = "Starting the session..."
		return
	_status.text = _notice if not _notice.is_empty() else _tr("IP 直连", "Direct IP") + ": %s · UDP %d" % [_localized(s.get_role()), MPSession.port()]
	if server:
		var addresses: Array[String] = []
		for address in IP.get_local_addresses():
			if ":" not in address and not address.begins_with("127.") and address != "0.0.0.0":
				addresses.append(address)
		_status.text += "\n" + ", ".join(addresses)
	if online:
		_players.add_child(_person_row(0, s.get_node("Scoreboard").display_name(s.multiplayer.get_unique_id()), "(you)"))
		for id in s.multiplayer.get_peers():
			var row: = _person_row(0, s.get_node("Scoreboard").display_name(id), "(host)" if id == 1 else "")
			if server:
				_add_moderation_buttons(row, id)
			_players.add_child(row)
	if not online and not connecting:
		_buttons.add_child(_button(_tr("创建房间", "Host LAN"), "lan_host", s.host))
		_buttons.add_child(_button(_tr("加入房间", "Join LAN"), "lan_join", _join_lan))
		return
	if server and _choosing:
		_fill_choice()
		return
	if server:
		_buttons.add_child(_button("Start", "start", _start))
	_buttons.add_child(_button("Disconnect", "leave", func():
		s._close_peer()
		s._update_status()
		_refresh(true)
	))

func _tr(zh: String, en: String) -> String:
	return zh if _language == "zh_CN" else en

func _join_lan() -> void:
	var s = _session()
	if s == null or s.is_online() or not s.multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		return
	if _lan_address.is_empty() or _lan_address.contains(" ") or _lan_address.contains("/"):
		_notice = "Enter the host's IP address or hostname."
		_refresh(true)
		return
	_notice = ""
	s.join(_lan_address)
	_refresh(true)




func _fill_choice() -> void :
	_status.text = _notice if _notice != "" else "Start a new co-op game, or load a co-op save."
	_friends_header.text = "Choose a game"
	_friends_header.show()
	if _launching:
		_status.text = "Starting..."
		return
	_buttons.add_child(_button("Back", "back", _back))
	_friends.add_child(_game_button("New game", "game_new", _new_game, true))
	if _games.is_empty():
		_friends.add_child(_label("No co-op saves yet.", 16, DIM_COLOR))
	for g in _games:
		var text: String = g.text if g.ok else _tr("%s（版本不兼容）", "%s (another version)") % g.text
		_friends.add_child(_game_button(text, "game_%d" % g.slot, _load_game.bind(g.slot), g.ok))

func _game_button(text: String, key: String, action: Callable, enabled: bool) -> Button:
	var b: = _button(text, key, action)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.disabled = not enabled
	b.focus_mode = Control.FOCUS_ALL if enabled else Control.FOCUS_NONE
	return b

func _saves() -> Node:
	var s: = _session()
	return s.get_node_or_null("MPSaves") if s else null

func _is_host() -> bool:
	var s: = _session()
	return s != null and s.is_online() and s.multiplayer.is_server()


# Resolve the original location keys locally. Changing TranslationServer would
# also change the campaign, and the underlying main menu, for this player.
func _location(key: String) -> String:
	var locations := load("res://translations/locations.%s.translation" % _language) as Translation
	var name_local := str(locations.get_message(key)) if locations else ""
	return key if name_local.is_empty() else name_local

func _save_title(raw: String) -> String:
	var parts := raw.split("|")
	var difficulties := [_tr("普通", "Normal"), _tr("困难", "Hard"), _tr("混沌", "Chaos")]
	if parts.size() == 4:
		var mode := 0
		match int(parts[3]):
			G.Difficulty.HARD: mode = 1
			G.Difficulty.CHAOS: mode = 2
		return "[%s] %s  %s [%s]" % [_location(parts[0]), parts[1], parts[2], difficulties[mode]]
	# Older checkpoints store a formatted title rather than the four fields.
	if raw.begins_with("[") and raw.contains("]"):
		var end := raw.find("]")
		raw = "[" + _location(raw.substr(1, end - 1).strip_edges()) + raw.substr(end)
	for labels in [["Normal", "普通"], ["Hard", "困难"], ["Chaos", "混沌"]]:
		for label in labels:
			var suffix := "[%s]" % label
			if raw.ends_with(suffix):
				return raw.trim_suffix(suffix) + "[%s]" % _tr(labels[1], labels[0])
	return raw

func _list_games() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var saves: = _saves()
	if saves == null:
		return out
	var headers: Array = saves.headers()
	for slot in headers.size():
		if headers[slot] != "":
			out.append({"slot": slot, "text": _save_title(headers[slot]), "ok": saves.loadable(slot)})
	return out

func _start() -> void :
	if not _is_host():
		return
	_games = _list_games()
	_choosing = true
	_notice = ""
	_refresh(true)
	_focus_first.call_deferred()

func _back() -> void :
	_choosing = false
	_notice = ""
	_refresh(true)
	_focus_first.call_deferred()

func _new_game() -> void :
	if _launching or not _is_host():
		return
	_launching = true
	_refresh(true)
	if not get_node("/root/CoopBootstrap").start_campaign(START_SCENE):
		_launching = false
		_notice = "A teammate is connecting. Try again shortly."
		_refresh(true)



func _load_game(slot: int) -> void :
	var saves: = _saves()
	if _launching or not _is_host() or saves == null:
		return
	print("MPLobbyPanel: loading co-op slot %d from the menu" % slot)
	_launching = true
	if not saves.load_slot(slot):
		_launching = false
		_notice = "That save couldn't be loaded."
		_games = _list_games()
	_refresh(true)



func _center() -> void :
	_window.position = (_window.get_viewport_rect().size - _window.size) / 2.0

func _focus_first() -> void :
	if not is_inside_tree():
		return
	var listed: Array = _friends.find_children("*", "Button", true, false).filter( func(b): return not b.disabled)
	var all: Array = (listed + _buttons.get_children()) if _choosing else (_buttons.get_children() + listed)
	if not all.is_empty():
		all[0].grab_focus()



func _on_focus_changed(c: Control) -> void :
	if is_inside_tree() and c is ButtonMenu:
		_focus_first.call_deferred()

func _on_grabber_input(event: InputEvent) -> void :
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_dragging = event.pressed
		_drag_offset = _window.get_global_mouse_position() - _window.position
	elif event is InputEventMouseMotion and _dragging:
		_window.position = _window.get_global_mouse_position() - _drag_offset
		_clamp_window()

func _input(event: InputEvent) -> void :
	if event.is_action_pressed("esc") or event.is_action_pressed("ui_cancel"):
		if _console_open():
			return
		get_viewport().set_input_as_handled()
		if _choosing and not _launching:
			Util.play_ui_sound_click()
			_back()
		else:
			_close()


func _console_open() -> bool:
	var menu: = get_tree().current_scene
	var console: = menu.get_node_or_null("Control/Console") as Control if menu else null
	return console != null and console.visible

func _close() -> void :
	Util.play_ui_sound_click()
	_free_session_if_unused()
	queue_free()

func _free_session_if_unused() -> void :
	var s: = _session()
	if s == null or s.is_queued_for_deletion():
		return
	var l: = _get_lobby()
	var in_use: bool = s.is_inside_tree() and (s.is_online()\
	or not s.multiplayer.multiplayer_peer is OfflineMultiplayerPeer\
	or (l != null and (l.in_lobby() or l.busy())))
	if not in_use:
		s.queue_free()

func _clamp_window() -> void:
	if not is_instance_valid(_window): return
	var bounds := get_viewport().get_visible_rect().size
	_window.position.x = clampf(_window.position.x, 0, maxf(0, bounds.x - _window.size.x))
	_window.position.y = clampf(_window.position.y, 0, maxf(0, bounds.y - _window.size.y))

func _localize_controls(node: Node) -> void:
	if node is Control: node.add_theme_font_override("font", CoopUI.font())
	if (node is Label or node is Button) and not node is OptionButton and not node.get_meta("literal_player_name", false):
		node.text = _localized(node.text)
	for child in node.get_children(): _localize_controls(child)

func _localized(value: String) -> String:
	# Steam and LAN may add a transport prefix to a host-localized reason.
	var prefix := ""
	if value.begins_with("host · "):
		prefix = _tr("房主 · ", "host · ")
		value = value.trim_prefix("host · ")
	if value.begins_with("LAN connection rejected: "):
		prefix += _tr("局域网连接被拒绝。", "LAN connection rejected: ")
		value = value.trim_prefix("LAN connection rejected: ")
	elif value.begins_with("Co-op connection rejected: "):
		prefix += _tr("联机请求被拒绝。", "Co-op connection rejected: ")
		value = value.trim_prefix("Co-op connection rejected: ")
	return prefix + _local_reason(value)

func _local_reason(value: String) -> String:
	for pair in Admission.ADMISSION_REASONS.values():
		if value in pair: return _tr(pair[0], pair[1])
	if _language == "en": return ENGLISH.get(value, value)
	if value.ends_with(" players"): return value.trim_suffix(" players") + " 人"
	if value.begins_with("Invalid co-op build fingerprint: "): return "联机版本信息无效，请重新安装模组。"
	if value.begins_with("Connecting to "): return "正在连接 " + value.trim_prefix("Connecting to ")
	if value.begins_with("connecting to "): return "正在连接 " + value.trim_prefix("connecting to ")
	if value.begins_with("Co-op version mismatch: "): return "游戏或模组版本不同，请先统一版本。"
	if value.begins_with("Couldn't create a lobby (Steam result "): return "建房失败，Steam 返回 " + value.get_slice("result ", 1).trim_suffix(").")
	if value.begins_with("Couldn't join (response "): return "加入失败，Steam 返回 " + value.get_slice("response ", 1).trim_suffix(").")
	if value.begins_with("Couldn't host (") or value.begins_with("host failed ("): return "建房失败"
	if value.begins_with("Couldn't connect (") or value.begins_with("join failed ("): return "连接失败"
	if value.begins_with("The co-op team is full ("): return "队伍已满。"
	return CHINESE.get(value.strip_edges(), value)

const ENGLISH := {
	"请回到合作大厅设置人数上限。": "Return to the lobby to set the player limit.",
	"只有房主可以设置人数上限；连接期间请稍候。": "Only the host can set the player limit. Wait until connected.",
	"房间正在连接，或你不是房主，请稍候。": "Only the host can change the limit once connected.",
	"有队员正在加入，请等连接完成后修改。": "Wait for teammates to finish joining.",
	"人数上限只能选择 2、3 或 4 人（含房主）。": "Select 2, 3 or 4 players, including the host.",
	"当前房间人数超过所选上限，请先让队员离开。": "The selected limit is below the current player count.",
	"只有房主可以设置 2、3 或 4 人上限。": "Only the host can set a limit of 2, 3 or 4 players.",
	"当前 Steam 房间人数超过所选上限，请先让队员离开。": "The selected limit is below the Steam lobby member count.",
	"Steam 未能修改人数上限，请稍后重试。": "Steam could not change the player limit. Try again later.",
	"人数设置失败，请重新创建房间。": "Could not set the player limit. Please recreate the lobby.",
	"Steam 未能更新房间信息，人数设置未生效。": "Steam could not update the lobby. The player limit was not changed."
}

const CHINESE := {
	"The player identity is invalid or already connected.": "玩家身份无效或已连接。",
	"LAN connection failed or version check timed out. Check the address, player limit and matching game/mod build.": "局域网连接失败或版本检查超时，请核对地址、人数上限和游戏、模组版本。",
	"authentication failed": "身份验证失败",
	"incompatible build": "版本不兼容",
	"client · game and mod build verified": "客机 · 游戏和模组版本已验证",
	"Checking the host's game and mod build...": "正在检查房主的游戏和模组版本…",
	"A player did not complete the LAN version check. Use the same game and co-op mod build.": "有队友未完成版本检查，请统一游戏和联机模组版本。",
	"Co-op": "合作战役",
	"Players": "队伍成员",
	"Friends in a lobby": "好友房间",
	"Host": "创建房间",
	"Invite friends": "邀请好友",
	"Start": "开始",
	"Leave": "离开房间",
	"Join": "加入",
	"Back": "返回",
	"New game": "新游戏",
	"Disconnect": "断开连接",
	"Kick": "移出",
	"Ban": "禁止加入",
	"Sure?": "确认？",
	"(host)": "（房主）",
	"(you)": "（你）",
	"(host, you)": "（房主 · 你）",
	"(not in a lobby)": "（未加入房间）",
	"Host a lobby, or join a friend's.": "创建房间，或加入好友的房间。",
	"None right now. Friends who host show up here.": "暂时没有好友房间；好友建房后会显示在这里。",
	"Starting the session...": "正在建立会话…",
	"Choose a game": "选择战役",
	"Start a new co-op game, or load a co-op save.": "开始新合作战役，或读取队伍存档。",
	"Starting...": "正在开始…",
	"No co-op saves yet.": "尚无合作战役存档。",
	"That save couldn't be loaded.": "无法读取此存档，请确认游戏与模组版本并检查存档。",
	"Steam isn't running.": "Steam 未启动。",
	"Already connected; leave first.": "已连接，请先离开当前房间。",
	"Creating a lobby...": "正在创建房间…",
	"Joining...": "正在加入…",
	"Hosting. Invite friends, then start.": "房间已创建，邀请好友后即可开始。",
	"Connected. The host starts the game.": "已连接，等待房主开始游戏。",
	"Join from the main menu.": "请从主菜单加入房间。",
	"offline": "未连接",
	"host": "房主",
	"client": "客机",
	"connection failed": "连接失败",
	"Left the lobby.": "已离开房间。",
	"That lobby no longer exists.": "房间已关闭。",
	"Not allowed to join that lobby.": "无权加入此房间。",
	"That lobby is full.": "房间已满。",
	"Couldn't join (Steam error).": "Steam 出错，无法加入。",
	"Couldn't join: you're banned from that lobby.": "房主已禁止你加入。",
	"Couldn't join: limited Steam account.": "Steam 账号受限，无法加入。",
	"Couldn't join: the lobby is locked.": "房间已锁定。",
	"Couldn't join: community ban.": "账号受到社区封禁。",
	"Couldn't join: a member has blocked you.": "有队员屏蔽了你。",
	"Couldn't join: you have blocked a member.": "你屏蔽了房间内的队员。",
	"Lobby player limit is incompatible.": "房间人数设置不兼容。",
	"Lobby host identity is invalid. Reopen the lobby with the host.": "房主身份无效，请让房主重新开房。",
	"Couldn't install Steam membership and version authentication.": "无法启用 Steam 成员和版本校验。",
	"The host has a different game or co-op mod build. Rebuild both copies from the same game and mod files.": "游戏或联机模组版本与房主不同，请先统一版本。",
	"Campaign in progress. Returning players wait for the host to reload a whole-team checkpoint; unsaved progress is not merged.": "战役进行中，请等房主读取队伍存档。未保存的进度将丢失。",
	"A peer failed co-op authentication or timed out; the lobby remains open.": "一名队员验证失败或超时，房间仍然开放。",
	"Couldn't reach or authenticate with the host. Check the lobby, game and mod builds.": "连接房主或身份验证失败，请检查房间和游戏、模组版本。",
	"Co-op authentication timed out or was rejected. Check lobby membership and matching game/mod builds.": "联机验证超时或被拒绝，请核对房间成员和游戏、模组版本。",
	"Enter the host's IP address or hostname.": "请输入房主的 IP 地址或主机名。",
	"A teammate is connecting. Try again shortly.": "队友连接中，稍后再试。",
	"Already connecting or connected. Disconnect before hosting.": "请先断开当前连接再创建房间。",
	"The lobby owner changed. Host migration is unavailable.": "房主已变更，暂不支持转移房主。",
	"Missing or unsupported co-op build manifest. Rebuild the local mod.": "联机版本信息无效，请重新安装模组。",
	"The mod was built for another game build.": "模组与当前游戏版本不匹配。",
	"Local co-op build manifest is unavailable.": "无法读取本机模组版本。",
	"Connection rejected: the Steam account is not a member of this lobby.": "连接被拒绝，Steam 账号不在房间内。",
	"Connection rejected: the lobby exceeds the player limit.": "连接被拒绝，房间人数超出上限。",
	"Connection rejected: duplicate host identity.": "连接被拒绝，房主身份重复。",
	"Connection rejected: duplicate Steam identity.": "连接被拒绝，Steam 身份重复。",
	"Connection rejected: the team is full.": "连接被拒绝，队伍已满。",
	"Connection rejected: the server is not the lobby owner.": "连接被拒绝，服务器与房主身份不符。",
	"Invalid room capacity. Expected 2, 3 or 4 players.": "人数设置无效，可选 2 到 4 人。",
	"Invalid connection nonce.": "连接凭据无效。",
	"This player identity is already connected.": "该玩家已在房间内。",
	"This player identity already has a connection in progress.": "该玩家正在连接。",
	"A new teammate is still arriving. Retry after their arrival is complete and the team saves.": "新队友正在加入，请在加入完成并存档后重试。",
	"Connection identity changed during authentication.": "验证期间玩家身份发生变化。",
	"Couldn't send co-op authentication.": "无法发送联机验证。",
	"Couldn't finish co-op authentication.": "无法完成联机验证。",
	"Invalid co-op authentication packet.": "联机验证数据无效。",
	"Invalid co-op authentication message type.": "联机验证消息类型无效。",
	"Invalid host arrival permit.": "房主签发的加入许可无效。",
	"Could not finish host admission.": "无法完成房主验证。",
	"Co-op authentication belongs to another lobby.": "联机验证来自其他房间。",
	"Missing join nonce.": "缺少加入凭据。",
	"Missing persistent identity or join nonce.": "缺少玩家身份或加入凭据。",
	"Could not send the arrival permit.": "无法发送加入许可。",
	"LAN connection already in progress. Disconnect before retrying.": "局域网正在连接，请先断开再重试。",
	"Another connection is still active. Disconnect before using LAN.": "请断开现有连接再使用局域网。",
	"Could not send the LAN version check.": "无法发送局域网版本校验。",
	"Invalid LAN version-check packet.": "局域网版本校验数据无效。",
	"Could not complete the LAN version check.": "无法完成局域网版本校验。",
	"Unsupported LAN handshake. Both players must use the same current co-op mod.": "局域网版本不兼容，请先统一联机模组版本。"
}
