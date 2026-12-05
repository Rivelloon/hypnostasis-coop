






extends "res://scripts/npc/masked_wrath.gd"

func _ready():
	var rng: = _mp_seed_begin()
	super ()
	_mp_seed_end(rng)
	net = NpcNet.attach(self)

func mp_can_detect(p: Node3D) -> bool:
	if _always_follow_player:
		return true
	if p.global_position.distance_squared_to(global_position) > detection_range * detection_range:
		return false
	if abs(p.global_position.y - global_position.y) > MAXIMUM_VERTICAL_DETECTION_DISTANCE:
		return false
	var from: Vector3 = global_position + Vector3(0, 1.5, 0)
	var to: Vector3 = p.global_position + Vector3(0, 1.0, 0)
	return not Util.trace_line(from, (to - from).normalized(), get_world_3d().direct_space_state, from.distance_to(to), 1).hit


func mp_on_engaged(on: bool) -> void :
	if on and not dead() and in_boss_arena and not Util.HUD().is_boss_healthbar_enabled():
		net.sync_boss_presentation(true)
		Util.World().emit("play_music1")

func _begin_stage_two_transform() -> void :
	if dead() or _in_transform or _is_stage_two:
		return
	super ()
	if net != null and net.online() and net.is_host():
		net.session().scene_rpc(self, "_net_stage_two")

@rpc("authority", "call_remote", "reliable")
func _net_stage_two() -> void :
	if not dead() and not _in_transform and not _is_stage_two:
		super._begin_stage_two_transform()

func mp_on_health_synced() -> void :
	net.sync_boss_presentation()


func _custom_on_player_detected(delta):
	if _waiting_to_teleport or _in_transform:
		return
	if _spell_teleport_recovery > 0:
		anim_tree.set("parameters/conditions/walk", false)
		return
	var is_target_in_range = _can_melee_attack(melee_attack_range * 0.6)
	anim_tree.set("parameters/conditions/walk", !is_target_in_range)


	if state_machine.get_current_node() == "attack_excalibur" and _should_turn_during_attack:
		var dir = global_position.direction_to(net.tp().global_position).normalized()
		rot(delta, dir)

	if !state_machine.get_current_node().contains("attack") and state_machine.get_current_node() != "spell_teleport" and !_in_flinch():
		if _spell_teleport_cooldown <= 0 and _is_stage_two:
			_do_spell_teleport()
		elif is_target_in_range:
			state_machine.travel(_pick_attack())
		else:
			var ranged = _pick_ranged_attack()
			if ranged != "":
				state_machine.travel(ranged)


func _custom_handle_movement(delta) -> void :


	if _waiting_to_teleport or _in_transform or dead() or !net.tp():
		return


	var current = String(state_machine.get_current_node())


	if _attack_track_time > 0.0 and ATTACK_TRACK_TIME.has(current):
		_attack_track_time -= delta
		var track_speed = ATTACK_TRACK_TANGENTIAL_SPEED_STAGE_TWO if _is_stage_two else ATTACK_TRACK_TANGENTIAL_SPEED
		turn_toward_player(delta, player_track_rate(track_speed, ATTACK_TRACK_RATE_MIN, ATTACK_TRACK_RATE_MAX))
		return
	if current in attack_animations or _in_flinch():
		return


	if _target_in_melee_attack_range(melee_attack_range * 0.6) and !_target_in_melee_attack_angle_radius():
		turn_toward_player(delta, OFF_CONE_TURN_RATE)


func teleport(delay: float = 3):
	_waiting_to_teleport = true
	var closest_mirror: Node3D
	var mirror_dist2: float = 9999999
	for node in _mirrors:
		var dist2 = node.global_position.distance_squared_to(net.tp().global_position)
		if dist2 < mirror_dist2:
			mirror_dist2 = dist2
			closest_mirror = node
	if !closest_mirror:
		_waiting_to_teleport = false
		return
	safe_timer(delay, 
		func():
			if Util.is_valid(self):
				if _fear_teleport_pending or _cancel_teleport_wearoff > 0:
					_waiting_to_teleport = false
					return
				$OmniLight3D.show()
				$OmniLight3D / AnimationPlayer.play("fade")
				Util.play_sound(_sound_teleport, global_position, 5, 0)
				var mirror_forward = closest_mirror.get_transform().basis.z
				global_position = closest_mirror.global_position - Vector3(0, 1.6, 0)
				look_at( - mirror_forward + closest_mirror.global_position - Vector3(0, 1.6, 0))
				_velocity_override = Vector3()
				_waiting_to_teleport = false
				state_machine.travel("crawl")
				safe_timer(1.45, 
					func():
						$OmniLight3D.hide()
						global_position = closest_mirror.global_position + mirror_forward * 0.4 - Vector3(0, 1.8, 0)
						apply_floor_snap()
				)
	)


func _do_spell_teleport() -> void :
	_attack_summon_cooldown = maxf(_attack_summon_cooldown, 3.0)
	_attack_ground_cooldown = maxf(_attack_ground_cooldown, 3.0)
	state_machine.travel("spell_teleport")
	spell.show()
	spell_anim_player.play("invoke_teleport")
	var particle = _particle_wrath_teleport.instantiate()
	safe_timer(1.25, 
		func():
			Util.play_sound(_sound_spell_teleport, global_position, 0, 0)
			Util.World().add_child(particle)
			particle.global_position = global_position
			particle.emitting = true
			particle.get_node("GPUParticles3D2").emitting = true
			Util.timer(particle, 0.75, 
				func():
					particle.get_node("GPUParticles3D").emitting = true
			)
	)
	var particle2 = _particle_wrath_teleport.instantiate()
	safe_timer(2.1, 
		func():
			spell.hide()
			var teleport_pos = _find_spell_teleport_position()
			if teleport_pos == null:

				Util.play_sound(_sound_spell_teleport, global_position, 0, 0)
				return
			global_position = teleport_pos
			var dir_to_player = global_position.direction_to(net.tp().global_position)
			global_rotation.y = atan2(dir_to_player.x, dir_to_player.z)
			_attack_summon_cooldown = maxf(_attack_summon_cooldown, 3.0)
			_attack_ground_cooldown = maxf(_attack_ground_cooldown, 3.0)
			Util.play_sound(_sound_spell_teleport, global_position, 0, 0)
			Util.World().add_child(particle2)
			particle2.global_position = global_position
			particle2.emitting = true
			particle2.get_node("GPUParticles3D2").emitting = true
			Util.timer(particle2, 0.75, 
				func():
					particle2.get_node("GPUParticles3D").emitting = true
			)



			if !dead() and !_in_flinch() and !state_machine.get_current_node().contains("attack"):
				_spell_teleport_recovery = 0.0 if Util.is_hard_or_harder() else SPELL_TELEPORT_RECOVERY
				state_machine.travel("idle_weapon")
	)
	safe_timer(5, 
		func():
			FS.safe_free(particle)
			FS.safe_free(particle2)
	)
	_spell_teleport_cooldown = SPELL_TELEPORT_INTERVAL


func _find_spell_teleport_position() -> Variant:
	var player = net.tp()
	var forward: Vector3 = player.get_forward()

	forward.y = 0
	if forward.length_squared() < 0.0001:
		forward = - Util.get_forward(player)
		forward.y = 0
	forward = forward.normalized()
	var right = forward.cross(Vector3.UP)
	var dirs: Array[Vector3] = [ - forward, forward, right, - right]
	if randf() > 0.5:
		dirs[0] = forward
		dirs[1] = - forward
	var space = get_world_3d().direct_space_state
	var body = CapsuleShape3D.new()
	body.radius = 0.4
	body.height = 2.0
	var query = PhysicsShapeQueryParameters3D.new()
	query.shape = body
	query.collision_mask = 1
	var player_chest: Vector3 = player.global_position + Vector3(0, 1, 0)
	for dir in dirs:
		var pos: Vector3 = player.global_position + dir * SPELL_TELEPORT_DISTANCE


		var floor_ray = PhysicsRayQueryParameters3D.create(pos + Vector3(0, 1, 0), pos - Vector3(0, SPELL_TELEPORT_MAX_DROP, 0), 1)
		var floor_hit = space.intersect_ray(floor_ray)
		if floor_hit.is_empty() or floor_hit.normal.y < 0.7:
			continue
		pos = floor_hit.position
		var ray = PhysicsRayQueryParameters3D.create(player_chest, pos + Vector3(0, 1, 0), 1)
		if !space.intersect_ray(ray).is_empty():
			continue

		query.transform = Transform3D(Basis(), pos + Vector3(0, 1.15, 0))
		if !space.intersect_shape(query, 1).is_empty():
			continue
		return pos
	return null


func hyper_attack():
	_velocity_override = Vector3(0, 2, 0)
	var dir = (net.tp().global_position - Vector3(0, 1, 0) - global_position).normalized()
	global_rotation.y = atan2(dir.x, dir.z)
	_area_melee_attack(hurt_area_normal, 0.85, 35, 0.5, G.DamageType.SLASH, 10.0)
	safe_timer(0.8, 
	func():
		_velocity_override = dir * SPEED * 100
	)
	safe_timer(0.9, 
		func():
			_velocity_override = Vector3()
			apply_floor_snap()
	)


func _on_animation_start(anim_name) -> void :
	if dead():
		return
	if anim_name.contains("attack"):


		_attack_track_time = ATTACK_TRACK_TIME.get(String(anim_name), 0.0)
		var status_effect = G.StatusEffect.MUTILATED if !_is_stage_two else G.StatusEffect.BURNING
		var on_hit = func():
			Util.play_sound(_sounds_sword_hit[randi() % _sounds_sword_hit.size()], global_position, 0, 0)
			if randf() < 0.33: Util.call("Player").set_status_effect(status_effect)
		var melee_area = hurt_area_normal if _is_stage_two else hurt_area_no_flame
		match anim_name:

			"attack_weapon1", "attack_weapon3":
				_area_melee_attack(melee_area, 0.6, 15, 0.5, G.DamageType.SLASH, 3.0, on_hit)
				safe_timer(0.55, 
				func():
					_velocity_override = Util.get_forward(self).normalized() * SPEED * 2
				)
				safe_timer(0.65, 
					func():
						_velocity_override = Vector3()
						apply_floor_snap()
				)
			"attack_weapon2":
				_area_lunge_attack(melee_area, 0.78, 1.1, 22, 0.5, G.DamageType.SLASH, 3.0, on_hit)
				safe_timer(0.8, 
				func():
					_velocity_override = Util.get_forward(self).normalized() * SPEED * 8
				)
				safe_timer(0.9, 
					func():
						_velocity_override = Vector3()
						apply_floor_snap()
				)

			"attack_summon":
				_attack_summon_cooldown = ATTACK_SUMMON_COOLDOWN
				_attack_ground_cooldown = maxf(_attack_ground_cooldown, ATTACK_GROUND_COOLDOWN * 0.5)

				sound_spellcast.play()
				spell.show()
				spell_anim_player.play("invoke")
				var _summon_positions = [$HolySwordPosition, $HolySwordPosition2, $HolySwordPosition3]
				for i in _summon_positions.size():
					safe_timer(0.5 + i * 0.5, func():
						var sword = _projectile_holy_sword.instantiate()
						Util.World().add_child(sword)
						sword.global_position = _summon_positions[i].global_position
						sword.look_at(net.tp().global_position)
					)
				safe_timer(2, func(): spell.hide())
			"attack_excalibur":
				_excalibur_cooldown = EXCALIBUR_COOLDOWN
				_should_turn_during_attack = true

				Util.play_sound(_sound_charge, global_position, 0, 0)
				safe_timer(0.5, 
					func():
						particle_excalibur.show()
						particle_excalibur.emitting = true
				)
				safe_timer(2, func(): _should_turn_during_attack = false)
				_area_lunge_attack(hurt_area_excalibur, 2.2, 2.5, 25, 0.5, G.DamageType.SLASH, 3.0, on_hit)
				safe_timer(2.4, 
					func():
						var forward = Util.get_forward(self)
						for i in range(5):
							var pos = global_position + 3 * forward * (i + 1)
							var pillar_prespawn = _flame_pillar_prespawn.instantiate()
							Util.World().add_child(pillar_prespawn)
							var spawn_location = pos
							pillar_prespawn.global_position = spawn_location
							Util.timer(Util.World(), 3, func(): if Util.is_valid(pillar_prespawn): pillar_prespawn.emitting = false)
							Util.timer(Util.World(), 4, func(): FS.safe_free(pillar_prespawn))
							safe_timer(1, 
								func():
									var pillar = _flame_pillar.instantiate()
									Util.World().add_child(pillar)
									pillar.global_position = spawn_location
									Util.timer(Util.World(), 2, func(): if Util.is_valid(pillar): pillar.emitting = false)
									Util.timer(Util.World(), 3, func(): FS.safe_free(pillar))
									draw_fire_decal(spawn_location)
							)
				)
				safe_timer(4.2, 
					func():
						particle_excalibur.emitting = false
						particle_excalibur.hide()
				)

			"attack_ground":
				_attack_ground_cooldown = ATTACK_GROUND_COOLDOWN
				_attack_summon_cooldown = maxf(_attack_summon_cooldown, ATTACK_SUMMON_COOLDOWN * 0.5)

				sound_spellcast.play()
				spell.show()
				spell_anim_player.play("invoke")
				safe_timer(1, 
					func():
						for pit in Util.World().get_node("FlamePits").get_children():
							var pillar_prespawn = _flame_pillar_prespawn.instantiate()
							if _is_stage_two:
								_shrink_flame_pillar(pillar_prespawn, FLAME_PIT_RADIUS_MULT_STAGE_TWO)
							Util.World().add_child(pillar_prespawn)
							var spawn_location = Vector3(pit.global_position.x + randf_range(-0.25, 0.25), pit.global_position.y, pit.global_position.z + randf_range(-0.25, 0.25))
							pillar_prespawn.global_position = spawn_location
							Util.timer(Util.World(), 9, func(): if Util.is_valid(pillar_prespawn): pillar_prespawn.emitting = false)
							Util.timer(Util.World(), 10, func(): FS.safe_free(pillar_prespawn))
							safe_timer(1, 
								func():
									var pillar = _flame_pillar.instantiate()
									if _is_stage_two:
										_shrink_flame_pillar(pillar, FLAME_PIT_RADIUS_MULT_STAGE_TWO)
									Util.World().add_child(pillar)
									pillar.global_position = spawn_location
									Util.timer(Util.World(), 8, func(): if Util.is_valid(pillar): pillar.emitting = false)
									Util.timer(Util.World(), 9, func(): FS.safe_free(pillar))
									draw_fire_decal(spawn_location)
							)
				)
				safe_timer(2, 
					func():
						spell.hide()
				)

	_minimum_attack_interval = 0.2


func mp_snapshot_bar(id: int) -> void :
	if alive() and visible and not sleep and (in_boss_arena) and Util.HUD().is_boss_healthbar_enabled():
		_net_bar_on.rpc_id(id)

@rpc("authority", "call_remote", "reliable")
func _net_bar_on() -> void :
	net.sync_boss_presentation(true)

func mp_snapshot_fight(id: int) -> void :
	if _is_stage_two:
		_net_stage_two_done.rpc_id(id)
	elif _in_transform:
		_net_stage_two.rpc_id(id)



@rpc("authority", "call_remote", "reliable")
func _net_stage_two_done() -> void :
	# Snapshot of a completed phase, not a second live transformation. The
	# preceding NpcNet snapshot/flags already carry authoritative health/max.
	# Reapply appearance even on a corpse, without replaying world events.
	_in_transform = false
	_invulnerable = false
	_is_stage_two = true
	melee_attack_range = 4
	head_wrath.hide()
	torso_wrath.hide()
	mask.hide()
	head_archangle.show()
	torso_archangle.show()
	sword_particle.show()
	attack_animations = [
		"attack_weapon1", 
		"attack_weapon2", 
		"attack_weapon3", 
		"attack_excalibur", 
		"attack_summon", 
	]
	if _has_flame_pit_attack:
		attack_animations.push_back("attack_ground")
	Util.disable($male / Skeleton3D / hitbox_head / StaticBody3D2)
	net.sync_boss_presentation(Util.HUD().is_boss_healthbar_enabled())


const NpcNet: = preload("res://scripts/mp/npc/npc_net.gd")
var net: Node







func _mp_seed_begin() -> Array:
	var st: int = Util.RNG.state
	var old_seed: int = Util.RNG.seed
	var s: = hash(String(get_path()))
	Util.RNG.seed = s
	seed(s)
	var d = Util._difficulty
	var session: = NpcNet.MPSession.current()
	if session != null:
		Util._difficulty = session.world_difficulty()
	return [st, d, old_seed]

func _mp_seed_end(st: Array) -> void :
	Util.RNG.seed = st[2]
	Util.RNG.state = st[0]
	Util._difficulty = st[1]
	randomize()

func _physics_process(delta):
	net.physics(delta)
	# The host replaces MaskedWrath's physics loop. Its post-teleport pause
	# must still expire before the original attack selector can run again.
	if net.is_host() and _spell_teleport_recovery > 0.0:
		_spell_teleport_recovery = maxf(0.0, _spell_teleport_recovery - delta)

func _mp_stock_physics(delta: float) -> void :
	super._physics_process(delta)

func turn_toward_player(delta: float, max_rate: float) -> void :
	net.turn_toward_target(delta, max_rate)

func player_track_rate(tangential_speed: float, rate_min: float, rate_max: float) -> float:
	return net.target_track_rate(tangential_speed, rate_min, rate_max)

func _target_in_melee_attack_range(range_override: float = -1.0):
	return net.in_melee_range(range_override)

func _target_in_melee_attack_angle_radius():
	return net.in_melee_angle()

func _target_in_range_attack_range():
	return net.in_range_attack_range()

func _target_in_range_attack_angle_radius():
	return net.in_range_attack_angle()

func _has_player_LOS(_dot_product_threshold: float = 0.0) -> bool:
	return net.has_los()

func melee_attack(delay: float, damage: int, slow_multiplier: float, damage_type: G.DamageType, knockback: float = 0.0, range_override: float = -1.0, f: Callable = func(): pass):
	net.melee_attack(delay, damage, slow_multiplier, damage_type, knockback, range_override, f)

func melee_mutilation_attack(delay: float, damage: int, slow_multiplier: float, damage_type: G.DamageType, knockback: float = 0.0, range_override: float = -1.0, mutilation_chance: float = 0.33):
	net.melee_attack(delay, damage, slow_multiplier, damage_type, knockback, range_override, func(): pass, G.StatusEffect.MUTILATED, mutilation_chance)

func melee_burn_attack(delay: float, damage: int, slow_multiplier: float, damage_type: G.DamageType, knockback: float = 0.0, range_override: float = -1.0, burn_chance: float = 0.33):
	net.melee_attack(delay, damage, slow_multiplier, damage_type, knockback, range_override, func(): pass, G.StatusEffect.BURNING, burn_chance)

func multi_melee_attack(start_delay: float, delay: Array[float], damage: Array[int], slow_multiplier: float, damage_type: G.DamageType, knockback: float = 0.0, range_override: float = -1.0, f: Callable = func(): pass):
	for i in delay.size():
		net.melee_attack(start_delay + delay[i], damage[i], slow_multiplier, damage_type, knockback, range_override, f if i == 0 else func(): pass)

func range_attack(delay: float, initial_force_magnitude: float, heigh_aim_offset: float = 0.0, aim_mode: RangeAttackAimMode = 0, f: Callable = func(): pass):
	net.range_attack(delay, initial_force_magnitude, heigh_aim_offset, aim_mode, f)


func _on_animation_finish(anim_name) -> void :
	if net.is_host():
		super (anim_name)

func take_damage(dmg: float, hit_group: int = 1, is_from_player: bool = true) -> void :
	if net.on_take_damage(dmg, hit_group, is_from_player):
		_mp_forced_chase = false
		super (dmg, hit_group, is_from_player)
		net.after_host_take_damage(is_from_player)



var _mp_forced_chase: = false
var _mp_block_force_chase: = false

func force_chase(force_chase_duration: float = 5):
	if _mp_block_force_chase:
		return
	_mp_forced_chase = true
	super (force_chase_duration)

func _mp_stock_take_damage(dmg: float, hit_group: int, is_from_player: bool) -> void :
	super.take_damage(dmg, hit_group, is_from_player)

func die(silent: bool = false, _no_anim: bool = false):
	if not net.may_die():
		return
	var was_alive: bool = not dead()
	super (silent, _no_anim)
	net.after_die(was_alive, silent)

func _on_head_health_depleted():
	var had_head: bool = not _head_popped and head_hitbox != null
	super ()
	net.after_head_depleted(had_head)

func ignite(duration: float = IGNITE_DEFAULT_DURATION, tick_damage: float = IGNITE_DEFAULT_TICK_DAMAGE):
	if net.on_ignite(duration, tick_damage):
		super (duration, tick_damage)

func corrode(duration: float) -> void :
	if net.on_corrode(duration):
		super (duration)

func _mp_stock_corrode(duration: float) -> void :
	super.corrode(duration)

func dissolve_blood_armor():
	if net.on_dissolve_blood_armor():
		super ()

func _mp_stock_dissolve_blood_armor() -> void :
	super.dissolve_blood_armor()

func throwable_flinch(forced: bool = false) -> bool:
	if net.on_throwable_flinch(forced):
		return super (forced)
	return false

func looted_once():
	super ()
	net.after_looted_once()


func emit_sound(sound_array: Array[AudioStream], use_cooldown: bool = true, volume: float = 0.0, pitch: float = 0.0, pitch_variation: float = 0.1):
	var ready_to_play: bool = not use_cooldown or _sound_emit_cooldown <= 0
	super (sound_array, use_cooldown, volume, pitch, pitch_variation)
	if ready_to_play and net != null and net.in_host_brain:
		net.forward_sound(sound_array, volume, pitch, pitch_variation)

func _mp_stock_emit_sound(sound_array: Array[AudioStream], use_cooldown: bool, volume: float, pitch: float, pitch_variation: float) -> void :
	super.emit_sound(sound_array, use_cooldown, volume, pitch, pitch_variation)


func chase_from_noise(force_chase_duration: float = 5):
	if net == null or net.on_noise(force_chase_duration):
		super (force_chase_duration)

func _mp_stock_chase_from_noise(force_chase_duration: float) -> void :
	super.chase_from_noise(force_chase_duration)

func _set_max_health(health: int) -> void:
	# Replica transformation timers can run after the host's scaled HP arrives.
	# The animation still plays, but only the host resets the encounter's HP.
	if is_instance_valid(net) and net.online() and not net.is_host() and _is_stage_two:
		return
	super._set_max_health(health)
	if is_instance_valid(net): net.author_health_reset()
