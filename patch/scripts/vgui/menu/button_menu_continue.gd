extends ButtonMenu

var has_save_: bool = false
@export var is_esc_menu_continue: bool = false
var load_screen

func _ready():
	if is_esc_menu_continue:
		load_screen = $"../../../../LoadScreen"
	else:
		load_screen = $"../../../LoadScreen"
	if load_screen:
		load_screen.hide()
	focus_mode = Control.FOCUS_ALL
	add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	connect("mouse_entered", _handle_mouse_entered)
	connect("mouse_exited", _on_mouse_exited)
	connect("focus_entered", _on_mouse_entered)
	connect("focus_exited", _on_mouse_exited)
	connect("gui_input", _gui_input)
	connect("visibility_changed", _on_visibility_changed)
	_refresh_available()

func _coop_saves() -> Node:
	if not is_esc_menu_continue or not is_inside_tree(): return null
	var session = get_tree().get_first_node_in_group("mp_session")
	return session.get_node_or_null("MPSaves") if session != null and session.is_online() else null

func _refresh_available() -> void:
	has_save_ = false
	tooltip_text = ""
	var saves = _coop_saves()
	if saves != null:
		if not saves.headers_changed.is_connected(_refresh_available):
			saves.headers_changed.connect(_refresh_available)
		if saves.can_load():
			for header in saves.headers():
				if not str(header).is_empty(): has_save_ = true; break
			if not has_save_:
				tooltip_text = "尚无手动保存的合作存档。" if TranslationServer.get_locale().begins_with("zh") else "No manually saved co-op checkpoint yet."
		else:
			tooltip_text = "请由房主读取全队存档。" if TranslationServer.get_locale().begins_with("zh") else "Ask the host to load the party checkpoint."
	else:
		for i in range(G.NUM_SAVE_SLOTS):
			if FileAccess.file_exists("user://inventory" + str(i) + ".save"):
				has_save_ = true
				break
	self_modulate = Color.WHITE if has_save_ else Util.color_from_255(100, 100, 100)

func _on_visibility_changed():
	_refresh_available()

func _on_mouse_entered():
	if !has_save_:
		return
	self.add_theme_color_override("font_color", Color(0.5, 0, 0))
	Util.play_ui_sound_hover()

func _on_mouse_exited():
	if !has_save_:
		return
	self.add_theme_color_override("font_color", Color(1, 1, 1))

func _on_click():
	_refresh_available()
	if !has_save_:
		return
	super ()
	load_screen.show()
