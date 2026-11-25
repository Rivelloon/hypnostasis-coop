extends "res://scripts/button_3d_spin.gd"
func _allowed() -> bool:
	return emit_target != null and emit_target.coop_can_spin()
func press() -> void:
	if _allowed(): super()
func _process(delta: float) -> void:
	if not _allowed():
		_pressed = false
		_controller_spin_active = false
		pause_spin_sound()
		return
	super(delta)
