extends RefCounted
## Small, host-chosen offsets at a shared entrance. Never crosses a wall or a drop.
## A tight entrance may keep an overlapping position: teammates do not block each other.
const MIN_SEPARATION := 0.9
const WORLD_MASK := 32771

static func plan(player: CollisionObject3D, origins: Dictionary) -> Dictionary:
	var result := {}
	if player == null or not player.is_inside_tree():
		return result
	var peers: Array = origins.keys()
	peers.sort()
	var occupied: Array[Vector3] = []
	for peer in peers:
		var origin: Vector3 = origins[peer]
		var target := origin
		if not _separate(origin, occupied):
			var found := false
			for radius in [1.0, 1.4, 1.8, 2.2]:
				for direction in [Vector3.RIGHT, Vector3.LEFT, Vector3.BACK, Vector3.FORWARD,
					Vector3(1, 0, 1).normalized(), Vector3(-1, 0, 1).normalized(),
					Vector3(1, 0, -1).normalized(), Vector3(-1, 0, -1).normalized()]:
					var candidate: Vector3 = origin + direction * radius
					var floor_position = _safe_position(player, origin, candidate)
					if floor_position is Vector3 and _separate(floor_position, occupied):
						target = floor_position
						found = true
						break
				if found:
					break
			if not found:
				print("COOP_SPAWN_TIGHT: peer=", peer, " retained original entrance position")
		occupied.append(target)
		result[peer] = target
	return result

static func _separate(candidate: Vector3, occupied: Array[Vector3]) -> bool:
	for point in occupied:
		if Vector2(candidate.x - point.x, candidate.z - point.z).length() < MIN_SEPARATION and absf(candidate.y - point.y) < 2.0:
			return false
	return true

static func _safe_position(player: CollisionObject3D, origin: Vector3, candidate: Vector3):
	var space := player.get_world_3d().direct_space_state
	var ray := PhysicsRayQueryParameters3D.create(candidate + Vector3.UP * 0.8, candidate - Vector3.UP * 0.6, WORLD_MASK)
	ray.exclude = [player.get_rid()]
	var floor_hit := space.intersect_ray(ray)
	if floor_hit.is_empty() or floor_hit.normal.y < 0.7 or absf(floor_hit.position.y - origin.y) > 0.4:
		return null
	var target: Vector3 = floor_hit.position + Vector3.UP * 0.04
	# Check the short route as well as the destination, so a clear spot behind a
	# closed door or thin wall is never selected.
	ray.from = origin + Vector3.UP
	ray.to = target + Vector3.UP
	if not space.intersect_ray(ray).is_empty():
		return null
	var body_shape: CollisionShape3D = player.get("collision_standing")
	if body_shape == null or body_shape.shape == null:
		return null
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = body_shape.shape
	query.transform = body_shape.global_transform
	query.transform.origin += target - player.global_position
	query.collision_mask = WORLD_MASK
	query.exclude = [player.get_rid()]
	query.margin = 0.001
	if not space.intersect_shape(query, 1).is_empty():
		return null
	# Sweep the entire standing body, not only its centre ray: a low railing
	# or a wall corner must not let the entrance adjustment skip a barrier.
	var route_start := origin + Vector3.UP * 0.05
	query.transform.origin += route_start - target
	query.motion = target - route_start
	var fractions := space.cast_motion(query)
	if fractions.size() != 2 or fractions[0] < 0.999:
		return null
	# A clear body sweep alone could still cross an opening in the floor.
	# Only consider a short continuous walkable patch around the original door.
	var steps := maxi(1, ceili(origin.distance_to(target) / 0.25))
	for i in range(1, steps):
		var point := origin.lerp(target, float(i) / steps)
		ray.from = point + Vector3.UP * 0.5
		ray.to = point - Vector3.UP * 0.5
		var support := space.intersect_ray(ray)
		if support.is_empty() or support.normal.y < 0.7 or absf(support.position.y - origin.y) > 0.4:
			return null
	return target
