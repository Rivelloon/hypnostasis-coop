extends ButtonMenu

func _on_click():
	$"../../..".hide()
	if not Util.Player().should_enable_mouse():
		Cursor.set_mode(Cursor.MODE_CAPTURED)
	Util.timer_absolute(self, 0.1, func(): preload("res://scripts/coop/recovery_panel.gd").resume_menu_if_allowed(self))
