extends Scene

var generator_path: String = "/root/World/ViewportContainer/Viewport/NavigationRegion3D/Map/room_power/parking_power_generator"

@export var nightmare_entrance: Node3D
@export var stuff_pre_nightmare: Node3D
@export var stuff_post_nightmare: Node3D
@export var seals: Array[Node3D]
@export var door_medical: DoorTeleport
@export var door_owl: DoorTeleport
@export var door_owl_lights: Array[LightDynamic]

func _ready():
	super ()

	var generator_data = FS.get_global_node_cache_data("parking_lot1", generator_path)
	var generator_level = 0
	if generator_data and !generator_data.is_empty():
		generator_level = generator_data["_inserted_batteries"]
	set_state(generator_level)
	var session = get_node_or_null("/root/MPSession")
	if session != null and session.is_online() and scene_file_path == "res://scenes/community_center/community_center1.tscn":
		var phase = load("res://scripts/coop/community_party_phase.gd").new()
		phase.name = "CoopCommunityPhase"
		phase.setup(self, session)
		add_child(phase)
		Util.timer(phase, 0.2, phase.begin)
		return
	Util.timer(self, 0.2, 
		func():
			if Util.has_obtained_effigy("effigy_limbs"):
				nightmare_entrance.queue_free()
				stuff_pre_nightmare.hide()
				stuff_post_nightmare.show()
				for seal in seals:
					Util.disable(seal)
				door_owl.emit("unlock_silent")
				door_medical.emit("unlock_silent")
				for light in door_owl_lights:
					light.turn_on(true)
			else:
				stuff_pre_nightmare.show()
				stuff_post_nightmare.hide()
				for light in door_owl_lights:
					light.turn_off(true)
	)
func set_state(generator_level):
	if generator_level >= 3:
		for node in get_tree().get_nodes_in_group("elevator_system"):
			node.set_disabled(false)
	else:
		for node in get_tree().get_nodes_in_group("elevator_system"):
			node.set_disabled(true)

func _coop_apply_community(post: bool) -> void:
	if post:
		if is_instance_valid(nightmare_entrance): nightmare_entrance.queue_free()
		stuff_pre_nightmare.hide()
		stuff_post_nightmare.show()
		for seal in seals: Util.disable(seal)
		door_owl.emit("unlock_silent")
		door_medical.emit("unlock_silent")
		for light in door_owl_lights: light.turn_on(true)
	else:
		stuff_pre_nightmare.show()
		stuff_post_nightmare.hide()
		for light in door_owl_lights: light.turn_off(true)
