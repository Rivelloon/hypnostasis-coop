extends "res://scripts/mp/npc/anemone_mp.gd"

func _on_animation_start(anim_name) -> void:
	if not is_instance_valid(net) or not net.online() or not String(anim_name).contains("attack"):
		super(anim_name)
		return
	if not multiplayer.is_server() or dead() or _minimum_attack_interval > 0 or not is_instance_valid(net.target):
		return
	var player = net.players().get(net.target_peer)
	if not is_instance_valid(player): return
	var floor_hit = Util.trace_line(player.global_position + Vector3.UP * 0.2, Vector3.DOWN, get_world_3d().direct_space_state)
	if not floor_hit.hit or not is_instance_valid(_pooled_projectile) or not is_instance_valid(_pooled_particle):
		return
	var generation: int = _attack_gen + 1
	net.session().scene_rpc(self, "_cast_hand_at", [generation, floor_hit.position])
	_cast_hand_at(generation, floor_hit.position)

@rpc("authority", "call_remote", "reliable")
func _cast_hand_at(generation: int, at: Vector3) -> void:
	if dead() or generation <= _attack_gen or not is_instance_valid(_pooled_particle) or not is_instance_valid(_pooled_projectile):
		return
	_attack_gen = generation
	_minimum_attack_interval = 5
	$AudioStreamPlayer3D.stop()
	emit_sound([sound_invoke])
	var particle = _pooled_particle
	particle.global_position = at + Vector3.UP
	particle.emitting = true
	_active_particle = particle
	safe_timer(1.5, func():
		if _attack_gen != generation: return
		safe_timer(0.5, func():
			if _attack_gen == generation: particle.emitting = false)
		var hand = _pooled_projectile
		_kill_hand_tween()
		hand.global_position = at - Vector3.UP * 2
		_hand_tween = create_tween()
		_hand_tween.tween_property(hand, "global_position", at, 2)
		Util.play_sound(sound_hand_attack, hand.global_position)
		Util.timer(hand, 6, func():
			if not is_instance_valid(self) or not is_instance_valid(hand) or _attack_gen != generation: return
			_kill_hand_tween()
			_hand_tween = create_tween()
			_hand_tween.tween_property(hand, "global_position", at - Vector3.UP * 2, 2)
			Util.timer(hand, 2, func():
				if not is_instance_valid(self) or _attack_gen != generation: return
				hand.global_position = _PARK_POS
				particle.global_position = _PARK_POS
				particle.emitting = false
				_active_particle = null)))

