


extends "res://scripts/npc/butcher_frog.gd"

func _ready():
	var rng: = _mp_seed_begin()
	super ()
	_mp_seed_end(rng)
	net = NpcNet.attach(self)


func _custom_on_player_detected(delta):
	if state_machine.get_current_node() == "attack_spit":
		return
	_force_chase_duration = 10
	if _range_attack_cooldown > 0:
		_range_attack_cooldown -= delta
	var can_range_attack = _can_range_attack()
	if can_range_attack and _range_attack_cooldown <= 0:
		state_machine.travel("attack_spit")
		return



	var is_target_in_range = _can_melee_attack(melee_attack_range * 0.6)
	if is_target_in_range and !state_machine.get_current_node().contains("attack"):
		state_machine.travel(Util.rand_element(["attack_tongue1", "attack_tongue2"]))
		return
	if state_machine.get_current_node().contains("attack"):
		return
	if global_position.distance_squared_to(net.tp().global_position) > _keep_distance * _keep_distance:

		anim_tree.set("parameters/conditions/walk", !is_target_in_range and !can_range_attack)
	else:
		anim_tree.set("parameters/conditions/walk", false)


func _custom_handle_movement(delta) -> void :
	if _rot_when_precasting and state_machine.get_current_node() == "attack_spit":
		var dir = (net.tp().global_position - global_position).normalized()
		rot(delta, dir)


func range_attack_custom2(delay: float, initial_force_magnitude: float, heigh_aim_offset: float = 0.0, aim_mode: RangeAttackAimMode = 0, f: Callable = func(): pass):
	if not range_attack_entity:
		return
	safe_timer(
		delay, 
		func():
			if _in_flinch() or dead():
				return
			emit_sound(sounds_ranged_attack, false)



			var projectile = range_attack_entity.instantiate()
			if !_empowered:
				projectile.spawn_entity_on_remove = null
			var start_pos: Vector3
			var end_pos: Vector3
			if range_attack_entity_start_node:
				start_pos = range_attack_entity_start_node.global_position
				if range_attack_random_offset != Vector3():
					start_pos += Vector3(randf_range( - range_attack_random_offset.x, range_attack_random_offset.x), randf_range( - range_attack_random_offset.y, range_attack_random_offset.y), randf_range( - range_attack_random_offset.z, range_attack_random_offset.z))
				end_pos = net.tp().global_position + Vector3(0, 1.0 + heigh_aim_offset, 0)
			else:
				start_pos = self.global_position
				end_pos = net.tp().global_position
			var dir = get_range_attack_direction(start_pos, end_pos)
			if aim_mode != RangeAttackAimMode.CUSTOM:
				projectile.initial_force_magnitude = initial_force_magnitude
				projectile.npc_owner = self
				projectile.direction = dir
			Util.World().add_child(projectile)
			projectile.global_position = start_pos
			match aim_mode as RangeAttackAimMode:
				RangeAttackAimMode.LOOK_AT_PLAYER:
					projectile.look_at(end_pos)
				RangeAttackAimMode.FORWARD:
					var terimnal_direction = projectile.global_position + Util.get_forward(self) * 5
					projectile.look_at(terimnal_direction)

			custom_post_range_attack(projectile)

			f.call()
	)


func _on_animation_start(anim_name) -> void :
	if dead():
		return
	if anim_name.contains("attack") and _minimum_attack_interval <= 0:
		match anim_name:
			"attack_spit":
				_rot_when_precasting = true
				_range_attack_cooldown = 2.5
				var hp_ratio = float(_health) / float(max_health)
				var p = randf()
				if (hp_ratio <= 0.5 and p <= 0.5) or _empowered:
					range_attack_entity = range_attack_entity1
					var end_pos = net.tp().global_position + Vector3(0, 1, 0)
					var dir = (end_pos - range_attack_entity_start_node.global_position).normalized()
					var dir2 = dir.rotated(Vector3.UP, deg_to_rad(15))
					var dir3 = dir.rotated(Vector3.UP, deg_to_rad(-15))
					safe_timer(0.4, func(): _rot_when_precasting = false)
					range_attack_custom2(0.6, 500, 0.1)
					range_attack_custom_dir(0.7, 500, dir2)
					range_attack_custom_dir(0.8, 500, dir3)
				else:
					range_attack_entity = range_attack_entity2
					range_attack(0.6, 750, 0.1)

			"attack_tongue1", "attack_tongue2":
				melee_attack(0.9, 12, 0.5, G.DamageType.SLASH, 5.0)
	_minimum_attack_interval = 0.2

func mp_on_health_synced() -> void :
	net.sync_boss_presentation()


func mp_snapshot_bar(id: int) -> void :
	if alive() and visible and not sleep and (in_boss_arena) and Util.HUD().is_boss_healthbar_enabled():
		_net_bar_on.rpc_id(id)

@rpc("authority", "call_remote", "reliable")
func _net_bar_on() -> void :
	net.sync_boss_presentation(true)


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
