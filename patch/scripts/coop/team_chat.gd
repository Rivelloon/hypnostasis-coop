extends "res://scripts/mp/session/chat.gd"

var _hint_shown := false
var _font := SystemFont.new()

func _add(kind: int, id: int, player_name: String, text: String, dead: bool) -> void:
	if kind == Kind.SYSTEM and TranslationServer.get_locale().begins_with("zh"):
		if text.ends_with(" joined the game"):
			text = text.trim_suffix(" joined the game") + " 加入了队伍"
		elif text.ends_with(" left the game"):
			text = text.trim_suffix(" left the game") + " 离开了队伍"
	super(kind, id, player_name, text, dead)

func _ready() -> void:
	super()
	var panel = get_node("Panel")
	if TranslationServer.get_locale().begins_with("zh"):
		_font.font_names = PackedStringArray(["Microsoft YaHei UI", "Noto Sans CJK SC", "sans-serif"])
		panel._say_label.text = "队伍"
		panel._field.placeholder_text = "输入消息，回车发送"
		panel._say_label.add_theme_font_override("font", _font)
		panel._field.add_theme_font_override("font", _font)
		panel._lines_box.child_entered_tree.connect(_font_for_message)

func _font_for_message(node: Node) -> void:
	if node is RichTextLabel:
		node.add_theme_font_override("normal_font", _font)
		node.add_theme_font_override("bold_font", _font)

func _process(delta: float) -> void:
	super(delta)
	if not online():
		_hint_shown = false
	elif not _hint_shown and Util.Player() != null and not Util.is_in_main_menu():
		_hint_shown = true
		var key := OS.get_keycode_string(get_node("Panel")._chat_key())
		notice(("按 %s 打开队伍聊天，回车发送，Esc 取消" if TranslationServer.get_locale().begins_with("zh") else "Press %s for team chat. Enter sends, Esc cancels.") % key)
