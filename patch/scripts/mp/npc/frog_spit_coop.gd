extends "res://scripts/npc/projectile/projectile_hanged_spit.gd"

func remove(body: Node3D):
	var net = get_meta("mp_net", null)
	if not is_instance_valid(net) or not net.online() or spawn_entity_on_remove == null:
		super(body)
		return
	if _marked_for_removal:
		return
	# The original projectile still settles its local splash. Use a single floor
	# test for the persistent hazard, including copies whose projectile is gone.
	if net.is_host():
		var at = global_position
		if spawn_entity_only_when_close_to_ground:
			var ground = Util.trace_line(at + Vector3.UP * 0.02, Vector3.DOWN, get_world_3d().direct_space_state, 0.25, 1)
			at = ground.position if ground.hit else null
		if at != null:
			net._net_frog_poison(at, free_spawn_entity_after_time)
			net.session().scene_rpc(net, "_net_frog_poison", [at, free_spawn_entity_after_time])
	var authored_scene = spawn_entity_on_remove
	spawn_entity_on_remove = null
	super(body)
	spawn_entity_on_remove = authored_scene
