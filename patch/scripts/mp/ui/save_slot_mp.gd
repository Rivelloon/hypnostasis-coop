


extends "res://scripts/vgui/saving/save_slot.gd"

var _waiting: = false

func save_data():
	var s: = get_tree().get_first_node_in_group("mp_session") if is_inside_tree() else null
	var saves: Node = s.get_node_or_null("MPSaves") if s else null
	if saves == null:
		super ()
		return
	if Util.Player()._dead:
		Util.simple_message("Cannot save while you are dead.")
		return
	if _waiting:
		return
	_waiting = true
	saves.save(save_slot, func(header: String, error: String):
		_waiting = false
		if not is_instance_valid(self):
			return
		if error == "down":
			Util.simple_message("MP_SAVE_TEAMMATE_DOWN")
			return
		if error == "arriving":
			Util.simple_message("MP_SAVE_TEAMMATE_ARRIVING")
			return
		if error == "unsupported_scene":
			Util.simple_message("此区域原版暂不支持存档。请返回完整区域后再保存；上一份队伍存档未改动。" if TranslationServer.get_locale().begins_with("zh") else "The original game does not support saves in this area. Return to a supported area to save; your previous party checkpoint is unchanged.")
			return
		if header == "":
			Util.simple_message(tr("Could not save the game."))
			return
		set_text(header)
		save_menu._on_button_pressed()
		Util.simple_message(tr("Game progress saved."))
	)
