extends "res://scripts/mp/world/net_throwables.gd"

@rpc("any_peer", "call_remote", "reliable")
func _net_event(n: String, ev: String, args: Array, xform: Transform3D) -> void:
	var copy = _world.get_node_or_null(NodePath(n))
	if not is_instance_valid(copy) or copy.get_meta("mp_owner", 0) != multiplayer.get_remote_sender_id():
		return
	var kind := String(copy.scene_file_path).get_file()
	var pipe := kind == "throwable_pipe_bomb.tscn" and ev == "detonate"
	var nail := kind == "throwable_nail_bomb.tscn" and ev == "explode"
	if pipe or nail:
		if copy.has_meta("coop_blast_played"):
			return
		copy.set_meta("coop_blast_played", true)
		copy.global_transform = xform
		if _session.friendly_fire:
			_team_blast(copy, pipe)
	super(n, ev, args, xform)

func _team_blast(bomb: Node3D, pipe: bool) -> void:
	var p := Util.Player()
	if not is_instance_valid(p) or not p.alive():
		return
	# Replica damage areas are disabled. Use the authored multi-height blast
	# rays against this endpoint's actual player at the owner's detonation pose.
	var radius: float = 5.0 if pipe else bomb.explosion_radius
	var origin: Vector3 = bomb._blast_origin()
	var targets: Array = bomb._blast_targets(p, bomb.BLAST_TARGET_FRACTIONS, bomb.BLAST_TARGET_HEIGHTS)
	var hit: Dictionary = bomb._blast_trace(origin, targets, radius, 3 if pipe else 33)
	if hit.get("collider") != p:
		return
	if pipe:
		p.take_damage(50)
	else:
		var ratio: float = bomb.global_position.distance_to(hit.position) / radius
		var amount: float = maxf(bomb.explosion_damage / 4.0, bomb.explosion_damage * (1.0 - ratio * ratio))
		p.take_damage(amount / 2.0, 1, bomb.explosion_damage_type)
