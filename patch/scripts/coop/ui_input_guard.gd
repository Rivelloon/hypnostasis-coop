extends RefCounted
## Shared local UI policy; never changes network/gameplay state.
static var _font: SystemFont

static func chinese() -> bool:
	return TranslationServer.get_locale().begins_with("zh")

static func text(zh: String, en: String) -> String:
	return zh if chinese() else en

static func font() -> Font:
	if _font == null:
		_font = SystemFont.new()
		_font.font_names = PackedStringArray(["Microsoft YaHei UI", "Noto Sans CJK SC", "Segoe UI", "sans-serif"])
	return _font

static func text_entry_active(tree: SceneTree) -> bool:
	var viewports: Array = [tree.root]
	var player = Util.Player()
	if is_instance_valid(player): viewports.append(player.get_viewport())
	for viewport in viewports:
		var focus = viewport.gui_get_focus_owner()
		if focus is LineEdit or focus is TextEdit: return true
	var chat = tree.root.get_node_or_null("MPSession/Chat/Panel")
	return chat != null and bool(chat.get("_open"))

static func gameplay_shortcuts_blocked(tree: SceneTree) -> bool:
	if tree.paused or text_entry_active(tree): return true
	var player = Util.Player()
	if not is_instance_valid(player): return true
	return player._reading_messages or player.should_enable_mouse()
