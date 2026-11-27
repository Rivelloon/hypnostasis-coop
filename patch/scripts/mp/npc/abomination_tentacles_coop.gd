extends "res://scripts/mp/npc/abomination_mp.gd"

func _spawn_tentacle() -> void:
	if not net.online():
		super()
	elif multiplayer.is_server():
		_publish_tentacle(false)

func _spawn_tentacle_ring() -> void:
	if not net.online():
		super()
	elif multiplayer.is_server():
		_publish_tentacle(true)

func _publish_tentacle(ring: bool) -> void:
	if _in_flinch() or dead() or not is_instance_valid(net.target):
		return
	var at: Vector3 = net.target.global_position
	net.session().scene_rpc(self, "_place_tentacle", [at, ring, net.target_peer])
	_place_tentacle(at, ring, net.target_peer)

@rpc("authority", "call_remote", "reliable")
func _place_tentacle(at: Vector3, ring: bool, peer: int) -> void:
	var hazard = (_tentacles_ring if ring else _tentacles).instantiate()
	Util.World().add_child(hazard)
	hazard.global_position = at
	if ring:
		hazard.get_node("AnimationPlayer").play("rise")
		Util.play_sound(Util.rand_element(sound_tentacle_pop), at, 5.0, 20)
		if peer == multiplayer.get_unique_id():
			Util.Player().add_trauma(0.3)
		FS.safe_free_timer(hazard, 15)
	else:
		hazard.get_node("AnimationPlayer").play("spike")
		hazard.get_node("GPUParticles3D").emitting = true
		_tentacle_trauma(hazard)
		Util.play_sound(sound_pre_tentacle_pop, at, 0.0, 20)
		for interval in [0.1, 0.2, 0.3, 0.4]:
			Util.timer(hazard, interval, _tentacle_trauma.bind(hazard))
		Util.timer(hazard, 0.5, func(): Util.play_sound(Util.rand_element(sound_tentacle_pop), at, 0.0, 20))
		FS.safe_free_timer(hazard, 3)

