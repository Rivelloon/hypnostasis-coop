












extends CanvasLayer

const CoopUI = preload("res://scripts/coop/ui_input_guard.gd")

const FONT: = preload("res://resources/fonts/ModernDOS9x16.ttf")
const WIDTH: = 600.0
const FONT_SIZE: = 18
const TEXT_COLOR: = Color(0.87, 0.87, 0.87)
const DIM_COLOR: = Color(0.62, 0.62, 0.62)
const NAME_COLOR: = Color(0.88, 0.36, 0.3)
const DEAD_COLOR: = Color(0.72, 0.1, 0.08)
const PANEL_BG: = Color(0.102, 0.102, 0.102, 0.808)
const FIELD_BG: = Color(0.05, 0.05, 0.05, 0.85)
const EDGE: = Color(0.28, 0.28, 0.28)
const HOLD: = 10.0
const FADE: = 1.5
const CLOSED_LINES: = 5
const OPEN_LINES: = 9
const GAP_ABOVE_HUD: = 56.0

const CHAT_KEYS: = [KEY_Y, KEY_T, KEY_U]

var _chat: Node
var _f: = 1.0
var _root: Control
var _window: PanelContainer
var _lines_box: VBoxContainer
var _input_row: HBoxContainer
var _say_label: Label
var _field: LineEdit
var _open: = false
var _scroll: = 0
var _signature: = ""
var _shown: Array = []
var _args: PackedStringArray = OS.get_cmdline_user_args() + OS.get_cmdline_args()
var _shot_path: = ""
var _shot_delay: = 4.0
var _shot_armed: = false

func _ready() -> void :
	layer = 55
	process_mode = Node.PROCESS_MODE_ALWAYS
	_chat = get_parent()
	for a in _args:
		if a.begins_with("--mp-test-chat-shot="):
			_shot_path = a.get_slice("=", 1)
		elif a.begins_with("--mp-test-chat-shot-delay="):
			_shot_delay = float(a.get_slice("=", 1))
	_build()
	_chat.line_added.connect(_on_line_added)
	_chat.cleared.connect( func(): _signature = "")



func _build() -> void :
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	_window = PanelContainer.new()
	_window.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_window)
	var col: = VBoxContainer.new()
	col.name = "Col"
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_window.add_child(col)
	_lines_box = VBoxContainer.new()
	_lines_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(_lines_box)
	_input_row = HBoxContainer.new()
	_input_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(_input_row)
	_say_label = Label.new()
	_say_label.text = CoopUI.text("队伍", "Say :")
	_say_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_say_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_input_row.add_child(_say_label)
	_field = LineEdit.new()
	_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_field.max_length = _chat.MAX_LENGTH
	_field.placeholder_text = CoopUI.text("输入消息，回车发送", "Type a message, Enter to send")
	_field.context_menu_enabled = false
	_field.middle_mouse_paste_enabled = false
	_field.caret_blink = true
	_field.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_field.text_submitted.connect(_on_submitted)
	_input_row.add_child(_field)
	_window.hide()
	_apply_scale()

func _apply_scale() -> void :
	var col: VBoxContainer = _window.get_node("Col")
	col.add_theme_constant_override("separation", roundi(6 * _f))
	_lines_box.add_theme_constant_override("separation", roundi(2 * _f))
	_input_row.add_theme_constant_override("separation", roundi(8 * _f))
	_say_label.add_theme_font_override("font", CoopUI.font())
	_say_label.add_theme_font_size_override("font_size", roundi(FONT_SIZE * _f))
	_say_label.add_theme_color_override("font_color", TEXT_COLOR)
	_field.add_theme_font_override("font", CoopUI.font())
	_field.add_theme_font_size_override("font_size", roundi(FONT_SIZE * _f))
	_field.add_theme_color_override("font_color", TEXT_COLOR)
	_field.add_theme_color_override("caret_color", TEXT_COLOR)
	_field.add_theme_color_override("selection_color", Color(0.5, 0, 0, 0.6))
	var fs: = StyleBoxFlat.new()
	fs.bg_color = FIELD_BG
	fs.set_border_width_all(1)
	fs.border_color = EDGE
	fs.content_margin_left = 6 * _f
	fs.content_margin_right = 6 * _f
	fs.content_margin_top = 2 * _f
	fs.content_margin_bottom = 2 * _f
	for state in ["normal", "focus", "read_only"]:
		_field.add_theme_stylebox_override(state, fs)
	_window.custom_minimum_size.x = WIDTH * _f
	_set_box_style()

func _set_box_style() -> void :
	var sb: = StyleBoxFlat.new()
	if _open:
		sb.bg_color = PANEL_BG
		sb.set_border_width_all(1)
		sb.border_color = EDGE
		sb.corner_radius_top_right = 3
		sb.corner_radius_top_left = 3
		sb.corner_detail = 5
	else:
		sb.bg_color = Color.TRANSPARENT
	sb.content_margin_left = 10 * _f
	sb.content_margin_right = 10 * _f
	sb.content_margin_top = 8 * _f
	sb.content_margin_bottom = 8 * _f
	_window.add_theme_stylebox_override("panel", sb)

func _make_line(line: Dictionary) -> RichTextLabel:
	var l: = RichTextLabel.new()
	l.bbcode_enabled = true
	l.fit_content = true
	l.scroll_active = false
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var w: = (WIDTH - 20) * _f
	l.custom_minimum_size.x = w
	l.size.x = w
	l.add_theme_font_override("normal_font", CoopUI.font())
	l.add_theme_font_size_override("normal_font_size", roundi(FONT_SIZE * _f))
	l.add_theme_color_override("default_color", TEXT_COLOR)

	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.9))
	l.add_theme_constant_override("shadow_offset_x", maxi(1, roundi(2 * _f)))
	l.add_theme_constant_override("shadow_offset_y", maxi(1, roundi(2 * _f)))
	l.text = _bbcode(line)
	return l

static func _esc(s: String) -> String:
	return s.replace("[", "[lb]")

func _bbcode(line: Dictionary) -> String:
	if line.kind == _chat.Kind.SYSTEM:
		return "[color=#%s]%s[/color]" % [DIM_COLOR.to_html(false), _esc(line.text)]
	var head: = ""
	if line.dead:
		head = "[color=#%s]%s[/color] " % [DEAD_COLOR.to_html(false), CoopUI.text("【倒地】", "*DEAD*")]
	return "%s[color=#%s]%s[/color] :  %s" % [head, NAME_COLOR.to_html(false), _esc(line.name), _esc(line.text)]



func _process(_delta: float) -> void :


	if _open and ( not _can_stay_open() or not _field.has_focus()):
		_close()
	if not _in_level():
		_window.hide()
		return
	var bounds := get_viewport().get_visible_rect().size
	var f: = minf(Util.get_ui_scaling_factor(), minf(bounds.x / (WIDTH + 40.0), bounds.y / 620.0))
	if f != _f:
		_f = f
		_apply_scale()
		_signature = ""
	var visible_lines: = _visible_lines()
	var sig: = "%s|%s|%d|%d" % [_open, _f, visible_lines.size(), (visible_lines[0].time if visible_lines.size() > 0 else 0)]
	if visible_lines.size() > 0:
		sig += "|%d" % visible_lines[-1].time
	sig += "|%d" % _chat.history.size()
	if sig != _signature:
		_signature = sig
		_rebuild(visible_lines)

	var now: = Time.get_ticks_msec()
	for pair in _shown:
		var age: float = (now - int(pair[0].time)) / 1000.0
		pair[1].modulate.a = 1.0 if _open else clampf((HOLD + FADE - age) / FADE, 0.0, 1.0)
	_window.visible = _open or not _shown.is_empty()
	_place()

func _in_level() -> bool:
	return _chat.online() and not Util.is_in_main_menu() and Util.World() != null and Util.Player() != null

func _visible_lines() -> Array:
	var h: Array = _chat.history
	if _open:
		_scroll = clampi(_scroll, 0, maxi(0, h.size() - OPEN_LINES))
		var end: = h.size() - _scroll
		return h.slice(maxi(0, end - OPEN_LINES), end)
	var now: = Time.get_ticks_msec()
	var out: = []
	for line in h.slice(maxi(0, h.size() - CLOSED_LINES)):
		if (now - int(line.time)) / 1000.0 < HOLD + FADE:
			out.append(line)
	return out

func _rebuild(lines: Array) -> void :
	for c in _lines_box.get_children():
		c.free()
	_shown.clear()
	for line in lines:
		var l: = _make_line(line)
		_lines_box.add_child(l)
		_shown.append([line, l])
	if _open and _scroll > 0:
		var more: = Label.new()
		more.text = CoopUI.text("（还有 %d 条新消息，PageDown 查看）", "(%d newer, PageDown)") % _scroll
		more.add_theme_font_override("font", CoopUI.font())
		more.add_theme_font_size_override("font_size", roundi((FONT_SIZE - 2) * _f))
		more.add_theme_color_override("font_color", DIM_COLOR)
		more.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_lines_box.add_child(more)
	_lines_box.visible = _lines_box.get_child_count() > 0
	_input_row.visible = _open
	_set_box_style()



func _place() -> void :
	var vp: = get_viewport().get_visible_rect().size
	var x: = 20.0 * _f
	var bottom: = vp.y - 200.0 * _f
	var hud: Node = Util.HUD()
	var bars: Node = hud.get_node_or_null("Status/VBoxContainer") if hud != null else null
	if bars != null and bars.is_inside_tree():

		var top: = INF
		for row in bars.get_children():
			if row is Control and row.visible and row.name != "AilmentBar":
				var xf: Transform2D = row.get_global_transform_with_canvas()
				if xf.origin.y < top:
					top = xf.origin.y
					x = xf.origin.x
					bottom = top - GAP_ABOVE_HUD * xf.get_scale().y
	_window.size = _window.get_combined_minimum_size()
	_window.position = Vector2(clampf(x - 10 * _f, 0, maxf(0, vp.x - _window.size.x)), clampf(bottom - _window.size.y, 0, maxf(0, vp.y - _window.size.y)))



func _chat_key() -> Key:
	for k in CHAT_KEYS:
		if not _key_bound(k):
			return k
	return CHAT_KEYS[0]

func _key_bound(k: Key) -> bool:
	for action in InputMap.get_actions():
		if String(action).begins_with("ui_"):
			continue
		for e in InputMap.action_get_events(action):
			if e is InputEventKey and (e.physical_keycode == k or e.keycode == k):
				return true
	return false

func _can_open() -> bool:
	if not _in_level() or get_tree().paused:
		return false
	var p: Node = Util.Player()
	var hud: Node = Util.HUD()
	if hud != null and (hud.esc_menu.visible or hud.save_screen.visible):
		return false
	if p.should_enable_mouse() or p.get("_reading_messages"):
		return false
	if Util.World().get("is_ending"):
		return false
	var focus: = get_viewport().gui_get_focus_owner()
	return not (focus is LineEdit or focus is TextEdit)

func _can_stay_open() -> bool:
	if not _in_level() or get_tree().paused:
		return false
	var hud: Node = Util.HUD()
	var p = Util.Player()
	if Util.World().is_ending or p._reading_messages or p.should_enable_mouse(): return false
	return hud == null or not (hud.esc_menu.visible or hud.save_screen.visible)

func open_chat() -> void :
	if _open or not _can_open():
		return
	_open = true
	_scroll = 0
	_unbind_game_actions()
	_field.text = ""
	_signature = ""
	_rebuild(_visible_lines())
	_window.show()
	_field.grab_focus()

func _close() -> void :
	if not _open:
		return
	_open = false
	_scroll = 0
	_field.text = ""
	if _field.has_focus():
		_field.release_focus()
	_signature = ""
	_restore_game_actions()

func _exit_tree() -> void :
	_restore_game_actions()

func _on_submitted(text: String) -> void :
	if DisplayServer.has_feature(DisplayServer.FEATURE_IME) and not DisplayServer.ime_get_text().is_empty(): return
	_chat.say(text)
	_close()

func _input(event: InputEvent) -> void :
	if not _open:
		if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == _chat_key() and _can_open():
			open_chat()
			get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed:
		if DisplayServer.has_feature(DisplayServer.FEATURE_IME) and not DisplayServer.ime_get_text().is_empty(): return
		match event.physical_keycode:
			KEY_ESCAPE:
				_close()
				get_viewport().set_input_as_handled()
			KEY_PAGEUP:
				_scroll += OPEN_LINES - 1
				get_viewport().set_input_as_handled()
			KEY_PAGEDOWN:
				_scroll = maxi(0, _scroll - (OPEN_LINES - 1))
				get_viewport().set_input_as_handled()
	elif event is InputEventMouse:
		if event is InputEventMouseButton and event.pressed:
			if event.button_index == MOUSE_BUTTON_WHEEL_UP:
				_scroll += 1
			elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				_scroll = maxi(0, _scroll - 1)
		get_viewport().set_input_as_handled()








var _taken: Dictionary = {}

func _unbind_game_actions() -> void :
	if not _taken.is_empty():
		return
	for action in InputMap.get_actions():
		if String(action).begins_with("ui_"):
			continue
		if Input.is_action_pressed(action):
			Input.action_release(action)
		var events: = InputMap.action_get_events(action)
		if events.is_empty():
			continue
		_taken[action] = events
		InputMap.action_erase_events(action)

func _restore_game_actions() -> void :
	for action in _taken:
		if not InputMap.has_action(action):
			continue

		if not InputMap.action_get_events(action).is_empty():
			continue
		for e in _taken[action]:
			InputMap.action_add_event(action, e)
	_taken.clear()



func _on_line_added(line: Dictionary) -> void :
	if line.kind == _chat.Kind.SAY and line.id != _chat.my_id() and Util.HUD() != null:
		Util.play_sound(Util.HUD().sound_ui_generic, Vector3(), -8.0)
	if _args.has("--mp-test-chat-input") and not _shot_armed:
		_shot_armed = true
		get_tree().create_timer(2.0, true, false, true).timeout.connect(_test_input)
	if _shot_path != "" and not _shot_armed:
		_shot_armed = true
		get_tree().create_timer(_shot_delay, true, false, true).timeout.connect( func():
			open_chat()
			_field.text = "typing a reply"
			_field.caret_column = _field.text.length()
			get_tree().create_timer(0.5, true, false, true).timeout.connect(_save_shot)
		)




func _test_input() -> void :
	_send_key(KEY_Y, "y")
	await get_tree().physics_frame
	print("ChatInput: open after Y = %s, field = '%s'" % [_open, _field.text])
	_send_key(KEY_W, "w", false)
	await get_tree().physics_frame
	await get_tree().physics_frame
	print("ChatInput: forward held = %s, field = '%s', use bindings = %d" % [Input.is_action_pressed("forward"), _field.text, InputMap.action_get_events("use").size()])
	_send_key(KEY_W, "w", true, false)
	_send_key(KEY_ESCAPE, "")
	await get_tree().physics_frame
	await get_tree().physics_frame
	print("ChatInput: open after Esc = %s, esc menu = %s, use bindings = %d" % [_open, Util.HUD().esc_menu.visible, InputMap.action_get_events("use").size()])

	_send_key(KEY_Y, "y")
	await get_tree().physics_frame
	for ch in "ok":
		_send_key(ch.unicode_at(0) - 32 as Key, ch)
	_send_key(KEY_ENTER, "")
	await get_tree().physics_frame
	print("ChatInput: open after Enter = %s, confirm held = %s" % [_open, Input.is_action_pressed("confirm")])

func _send_key(k: Key, ch: String, release: = true, press: = true) -> void :
	for pressed in ([true, false] if press and release else [press]):
		var e: = InputEventKey.new()
		e.physical_keycode = k
		e.keycode = k
		e.unicode = ch.unicode_at(0) if ch != "" and pressed else 0
		e.pressed = pressed
		Input.parse_input_event(e)

func _save_shot() -> void :
	var img: = get_viewport().get_texture().get_image()
	var err: = img.save_png(_shot_path)
	print("Chat: screenshot -> %s (%s)" % [_shot_path, error_string(err)])
