extends SceneTree

func _initialize() -> void:
	call_deferred("_check")

func _check() -> void:
	var loot = root.get_node("LootTable")
	var cyclops = loot._loot_table_events("cyclops")
	var common = loot._loot_table_events("ghoul")
	var circle = load("res://scripts/mp/world/transformation_circle_mp.gd").new()
	var reminder = load(circle.CIRCLE_REMINDER_PATH)
	var valid: bool = cyclops.size() == 9 and cyclops == common and reminder != null
	circle.pre_drawn_symbol = circle.Symbol.VERDIGRIS
	circle.touched = true
	var stored := {}
	circle.save_vars(stored)
	circle.load_vars({})
	valid = valid and stored.get("touched") == true and not circle.touched
	circle.load_vars(stored)
	valid = valid and circle.touched and not circle._reminder_armed
	circle._arm_reminder()
	valid = valid and circle._reminder_armed
	circle.free()
	for path in [
		"res://scripts/npc/devourer.gd", "res://scripts/npc/devourer_reach_modifier.gd",
		"res://scripts/scenes/scene_dark_room.gd", "res://scripts/scenes/shader_warmup.gd",
		"res://scripts/vgui/inspection.gd", "res://scripts/vgui/inventory/inventory_player.gd",
		"res://scenes/transition/tutorial.tscn", "res://scenes/sewer/sewer3.tscn",
		"res://vgui/inventory.tscn", "res://scenes/apartment/apartment1.scn",
		"res://scenes/credits.scn", "res://translations/items.pt_BR.translation"
	]:
		if load(path) == null:
			push_error("Missing patched resource " + path)
			valid = false
	print("PORT_PATCH_CHECK ", "PASS" if valid else "FAIL")
	quit(0 if valid else 1)
