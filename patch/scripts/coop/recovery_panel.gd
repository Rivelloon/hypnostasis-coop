extends CanvasLayer
## A recovery path must remain usable even before the first manual save slot.
var _label: Label
var _needed := false
var _armed := false
var _paused_here := false
var _error := false
var _menu_was_visible := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 98
	_label = Label.new()
	_label.position = Vector2(24, 175)
	_label.add_theme_color_override("font_shadow_color", Color.BLACK)
	_label.add_theme_constant_override("shadow_offset_x", 2)
	_label.add_theme_constant_override("shadow_offset_y", 2)
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Microsoft YaHei", "Segoe UI"])
	_label.add_theme_font_override("font", font)
	_label.add_theme_font_size_override("font_size", 20)
	add_child(_label)
	_label.hide()

func _requires_recovery() -> bool:
	if not get_parent().is_online() or Util.World() == null:
		return false
	for service in get_tree().get_nodes_in_group("CoopInventoryTransactions"):
		if service.has_method("requires_checkpoint") and service.requires_checkpoint():
			return true
		if service.get("requires_checkpoint") is bool and service.get("requires_checkpoint"):
			return true
	return false

func _party_down() -> bool:
	if not get_parent().is_online() or Util.World() == null: return false
	var player = Util.Player()
	if player != null and player._dead: return true
	for peer in get_parent().peers_in_scene():
		var remote = get_parent().get_remote_players().get(peer)
		if remote != null and remote.is_dead(): return true
	return false

func is_waiting() -> bool:
	return _requires_recovery()

func _process(_delta: float) -> void:
	var player = Util.Player()
	_menu_was_visible = player != null and player.hud.esc_menu.visible
	var forced := _requires_recovery()
	_needed = forced or _party_down()
	var saves = get_parent().get_node_or_null("MPSaves")
	if not _needed:
		_armed = false
		_error = false
		_label.hide()
		if _paused_here:
			var barrier = get_parent().get_node_or_null("SceneBarrier")
			if (saves == null or (not saves.saving() and not saves.loading() and not saves.requires_checkpoint())) and (barrier == null or not barrier.is_waiting()):
				get_tree().paused = false
				_paused_here = false
		return
	# A downed teammate alone must not pause combat for the surviving team.
	if forced and not get_tree().paused:
		get_tree().paused = true
		_paused_here = true
	var zh := TranslationServer.get_locale().begins_with("zh")
	_label.show()
	if _error:
		_label.text = "当前没有可恢复的全队存档，或另一项操作尚未结束。F10 重试；Esc 返回菜单。" if zh else "No usable party checkpoint, or another action is still pending. F10 retries; Esc opens the menu."
	elif saves != null and saves.loading():
		_label.text = "正在恢复全队存档……" if zh else "Restoring the party checkpoint..."
	elif _armed:
		_label.text = "回到最近合作存档会撤销之后的全队进度。F6 确认；F7 取消。" if zh else "Restore the latest co-op checkpoint and discard later party progress? F6 confirms; F7 cancels."
	elif not forced and get_parent().has_node("PartyLife"):
		_label.text = get_parent().get_node("PartyLife").status_text()
	elif not forced:
		_label.text = ("有队员倒地。靠近并用 1 份纱布救援。\n无法施救时，房主可按 F10 确认全队回到最近存档。" if multiplayer.is_server() else "有队员倒地。可用 1 份纱布救援，或请房主让全队回到最近存档。") if zh else "A teammate is down. Rescue with 1 gauze.\nOr ask the host to press F10 to restore the party checkpoint."
	elif multiplayer.is_server():
		_label.text = "一项操作的结果未能确认，游戏已暂停。F10：让全队回到最近合作存档。" if zh else "An action could not be confirmed. Game paused. F10: restore the latest party checkpoint."
	else:
		_label.text = "一项操作的结果未能确认，游戏已暂停。请等待房主恢复全队存档。" if zh else "An action could not be confirmed. Game paused. Waiting for the host to restore the party checkpoint."

func _input(event: InputEvent) -> void:
	if preload("res://scripts/coop/ui_input_guard.gd").text_entry_active(get_tree()): return
	if not _needed or not event is InputEventKey or not event.pressed or event.echo:
		return
	# The original Player opens Esc from its physics tick, which is suspended
	# by recovery. Its existing always-processing Esc panel still handles close.
	if event.keycode == KEY_ESCAPE:
		# A corpse keeps this panel active even when a living player is looting.
		var gifts = get_parent().get_node_or_null("ItemGifts")
		if gifts != null and gifts.consume_corpse_cancel(): return
		var player = Util.Player()
		if not _menu_was_visible and player != null:
			player.hud.esc_menu.show()
			Cursor.set_mode(Cursor.MODE_VISIBLE)
			get_viewport().set_input_as_handled()
		return
	if not multiplayer.is_server():
		return
	if event.keycode == KEY_F10:
		_armed = true
		_error = false
	elif _armed and event.keycode == KEY_F6:
		_armed = false
		var saves = get_parent().get_node_or_null("MPSaves")
		_error = saves == null or not saves.load_latest_checkpoint()
	elif _armed and event.keycode == KEY_F7:
		_armed = false
	else:
		return
	get_viewport().set_input_as_handled()

## The original Esc/Resume buttons delay their unpause by 0.1 seconds.
## Check co-op pause owners when that callback runs, not when it is scheduled.
static func resume_menu_if_allowed(source: Node) -> void:
	if not is_instance_valid(source) or not source.is_inside_tree():
		return
	var session := source.get_node_or_null("/root/MPSession")
	if session != null and session.is_online():
		var recovery := session.get_node_or_null("RecoveryPanel")
		if recovery != null and recovery.is_waiting():
			return
		var saves := session.get_node_or_null("MPSaves")
		if saves != null and (saves.saving() or saves.loading()):
			return
		var barrier := session.get_node_or_null("SceneBarrier")
		if barrier != null and barrier.is_waiting():
			return
	source.get_tree().paused = false
