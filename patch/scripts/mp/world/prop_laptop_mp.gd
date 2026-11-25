extends "res://scripts/props/prop_laptop.gd"

func _coordinator() -> Node:
	if Util.World() == null or Util.World().scene_file_path != "res://scenes/room.scn": return null
	return get_node_or_null("/root/CoopRoomSequence")

func mp_syncs_itself() -> void: pass

func emit(action: String) -> void:
	var coop = _coordinator()
	if coop == null or not coop.online():
		super.emit(action)
		return
	match action:
		"power": coop.request_begin()
		"end_seq": coop.request_end()

func interact(button_id: int) -> void:
	var coop = _coordinator()
	if coop == null or not coop.online():
		super.interact(button_id)
		return
	coop.request_page()

func coop_power() -> void:
	_powered = true
	set_state()

func coop_page(page: int) -> void:
	# The authored screens and audio are retained; position/focus are applied
	# once by the party coordinator, never by a second local super.interact.
	$AudioStreamPlayer.play()
	screen.hide()
	for i in screens.size(): screens[i].visible = i == page
	screen_index = page

func coop_mirror() -> void:
	coop_page(2)
	mirror_laptop._powered = true
	mirror_laptop.screen_index = 3
	mirror_laptop.screen.hide()
	for i in mirror_laptop.screens.size(): mirror_laptop.screens[i].visible = i == 2
	Util.enable(heart_lock)
	Util.enable(recipe_prescription)

func coop_mirror_reveal() -> void:
	screens[2].hide()
	screens[3].show()
	mirror_laptop.screens[2].hide()
	mirror_laptop.screens[3].show()
	$AudioStreamPlayer2.play()

func coop_finished() -> void:
	_powered = true
	_end_seq = true
	set_state()
	Util.disable(heart_lock)
