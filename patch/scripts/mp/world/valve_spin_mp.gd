extends "res://scripts/button_3d_spin.gd"
# Injected only into a ValveControl's direct authored Button3DSpin child.
# The venue's unrelated infinite-rotation buttons retain their original script.
func mp_syncs_itself() -> bool: return true

func press() -> void:
	if get_parent().coop_can_spin(): super()

func _process(delta: float) -> void:
	if not get_parent().coop_can_spin():
		coop_stop()
		return
	super(delta)
	get_parent().coop_spin_frame(delta)

func coop_stop() -> void:
	_pressed = false
	_controller_spin_active = false
	pause_spin_sound()
