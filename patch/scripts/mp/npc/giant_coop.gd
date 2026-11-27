extends "res://scripts/mp/npc/giant_mp.gd"

func _custom_can_detect_player(delta):
	if net == null or not net.online():
		return super(delta)
	var destination: Vector3 = net.tp().global_position
	if absf(global_position.y - destination.y) > 10.0:
		return false
	if global_position.distance_squared_to(destination) > detection_range * detection_range:
		return null
	# The agent's current path belongs to the previous chase goal.
	var map: RID = nav_agent.get_navigation_map()
	if not map.is_valid() or NavigationServer3D.map_get_iteration_id(map) == 0:
		return false
	var path := NavigationServer3D.map_get_path(map, global_position, destination, false, nav_agent.navigation_layers)
	return not path.is_empty() and path[-1].distance_to(destination) <= nav_agent.target_desired_distance
