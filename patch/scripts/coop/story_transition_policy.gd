extends RefCounted
## Enumerate only transitions present in this loaded original scene. This is
## a friend-session campaign boundary, not verification of all puzzle state.

const GEHENNA: String = "res://scenes/gehenna/gehenna1.tscn"
const NODE_ROUTES: Dictionary = {
	"res://scripts/scenes/scene_slaughterhouse4.gd": ["res://scenes/slaughterhouse/slaughterhouse3.scn", "ViewportContainer/Viewport/NavigationRegion3D/slaughterhouse3/NightmareExit"],
	"res://scripts/npc/anima.gd": ["res://scenes/abyss/dark_room.scn", "@parking_lot3_dark_room_spawn"],
	"res://scripts/npc/cultist_acolyte.gd": ["res://scenes/sulfur_pit/sulfur_pit3.tscn", ""],
	"res://scripts/npc/surgeon.gd": ["res://scenes/transition/transition_defeated_surgeon.tscn", "dark_room_base/DoorAltar"],
	"res://scripts/puzzle_telephone.gd": ["res://scenes/highway/highway1.tscn", "ViewportContainer/Viewport/NavigationRegion3D/Doors/DoorApartment"],
	"res://scripts/scenes/scene_abyss4.gd": ["res://scenes/ending/ending3.tscn", "ViewportContainer/Viewport/Spawn"],
}

static func script_has(node: Node, path: String) -> bool:
	var script: Script = node.get_script()
	while script != null:
		if script.resource_path == path:
			return true
		script = script.get_base_script()
	return false

static func find_source(world: Node, destination: String, door: String, gehenna_return: String = "") -> String:
	if not is_instance_valid(world) or not destination.begins_with("res://scenes/"):
		return ""
	if destination == GEHENNA and door == "" and world.scene_file_path != GEHENNA and not world.scene_file_path.begins_with("res://scenes/transition/"):
		return "special:gehenna_enter"
	if world.scene_file_path == GEHENNA and door == "":
		if gehenna_return != "" and destination == gehenna_return:
			return "special:gehenna_return"
	var nodes: Array[Node] = [world]
	nodes.append_array(world.find_children("*", "", true, false))
	for node in nodes:
		if script_has(node, "res://scripts/events/event_scene_change.gd") and str(node.get("scene")) == destination and str(node.get("destination_node_path")) == door:
			return "event:" + str(world.get_path_to(node))
		if script_has(node, "res://scripts/vgui/subtitle_text.gd") and str(node.get("next_scene")) == destination and door == "":
			return "subtitle:" + str(world.get_path_to(node))
		for script_path in NODE_ROUTES:
			if not script_has(node, script_path):
				continue
			var rule: Array = NODE_ROUTES[script_path]
			var expected_door: String = str(rule[1])
			if expected_door.begins_with("@"):
				expected_door = str(node.get(expected_door.substr(1)))
			if destination == str(rule[0]) and door == expected_door:
				return "node:" + str(world.get_path_to(node))
	return ""

