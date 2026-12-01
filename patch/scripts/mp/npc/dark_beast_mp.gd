



extends "res://scripts/npc/dark_beast.gd"

func _ready():
	var rng: = _mp_seed_begin()
	super ()
	_mp_seed_end(rng)
	net = NpcNet.attach(self)


func _custom_on_player_detected(delta):
	if _facing_correction_timer > 0:
		var dir = net.tp().global_position - global_position
		dir.y = 0
		if dir.length_squared() > 0.01:
			rot(delta, dir)
		_facing_correction_timer -= delta

	if _roar_cooldown > 0:
		_roar_cooldown -= delta
	if _post_roar_cooldown > 0:
		_post_roar_cooldown -= delta
	if _post_attack_cooldown > 0:
		_post_attack_cooldown -= delta
	if _shockwave_cooldown > 0:
		_shockwave_cooldown -= delta

	var dist = global_position.distance_to(net.tp().global_position)
	var is_target_in_range = _can_melee_attack()
	anim_tree.set("parameters/conditions/walk", !is_target_in_range)

	var current_node = state_machine.get_current_node()
	var is_attacking = current_node.contains("attack")

	_stuck_check_timer -= delta
	if _stuck_check_timer <= 0.0:
		_stuck_check_timer = STUCK_CHECK_INTERVAL
		var moved = global_position.distance_to(_stuck_last_pos)
		_stuck_last_pos = global_position
		if moved < STUCK_MOVE_THRESHOLD and current_node == "walk" and dist > LEAP_DIST:
			state_machine.travel("jump_attack")

	if !is_attacking:
		if current_node != "roar":
			if _roar_cooldown <= 0 and !_roar_pending and dist <= LEAP_DIST:
				_roar_pending = true
				_roar_cooldown = randf_range(ROAR_MIN_COOLDOWN, ROAR_INTERVAL + 2)
				safe_timer(0.8, func():
					_roar_pending = false
					if state_machine.get_current_node().contains("attack"):
						return
					state_machine.start("roar")
				)
				return
			elif dist > LEAP_DIST and !_roar_pending and _post_roar_cooldown <= 0 and _post_attack_cooldown <= 0:
				_is_leap_attack = true
				var _pool = ["attack1", "attack2", "jump_attack"]
				if _shockwave_cooldown <= 0:
					_pool.append("attack_shockwave")
				state_machine.travel(Util.rand_element(_pool))
			elif !_is_leap_attack and not is_target_in_range and _shockwave_cooldown <= 0 and !_roar_pending and _post_roar_cooldown <= 0 and _post_attack_cooldown <= 0:
				state_machine.travel("attack_shockwave")
			elif is_target_in_range and _post_roar_cooldown <= 0 and _post_attack_cooldown <= 0:
				_is_leap_attack = false
				state_machine.travel(Util.rand_element(["attack1", "attack2", "attack3"]))

	if _jump_dropping and _drop_landed():
		_jump_dropping = false
		_velocity_override = Vector3.ZERO
		movement_speed = SPEED
		if state_machine.get_current_node() == "jump_attack" and not _jump_attack_chained:
			_is_leap_attack = false
			state_machine.start("walk")
		emit_sound([sound_slam], false, 2.0)
		_spawn_particle(global_position, 6.0)
		for i in range(8):
			var angle = i * PI * 0.25
			_spawn_particle(global_position + Vector3(cos(angle) * 3.5, 0.0, sin(angle) * 3.5), 2.5)
		if not _in_flinch():
			for _mp_peer in net.players():
				var _mp_p = net.player_handle(_mp_peer)
				var impact_dist = global_position.distance_to(_mp_p.global_position)
				var trauma = clampf(0.9 - impact_dist * 0.05, 0.2, 0.9)
				_mp_p.add_trauma(trauma)
				if impact_dist <= JUMP_AOE_RADIUS:
					var _base = roundi(50 * _damage_scale)
					var dmg = roundi(_base * G.HARD_DAMAGE_MULT) if Util.is_hard_or_harder() else _base
					_mp_p.take_damage(dmg, 1, G.DamageType.SLASH, G.DamageSource.ENEMY)
					_mp_p.add_knockback(
						(_mp_p.global_position - global_position).normalized(), 15
					)

	match state_machine.get_current_node():
		"roar":
			movement_speed = 0
			velocity.x = 0.0
			velocity.z = 0.0
			if !close_to_floor():
				velocity.y -= _gravity * delta
			move_and_collide(velocity * delta)
			_roar_damage_tick -= delta
			if _roar_damage_tick <= 0:
				for _mp_peer in net.players():
					var _mp_p = net.player_handle(_mp_peer)
					var roar_dist = damage_area.global_position.distance_to(_mp_p.global_position)
					if roar_dist <= ROAR_RADIUS:
						_mp_p.take_damage(roundi(20 * _damage_scale), 1, G.DamageType.DARKNESS, G.DamageSource.ENEMY)
					if roar_dist <= 30.0:
						_mp_p.force_add_psychosis()
				_roar_damage_tick = 0.5
		"walk":
			movement_speed = SPEED
			if _sound_step_interval <= 0:
				emit_sound(_sounds_step, false, 4.0)
				_sound_step_interval = SOUND_STEP_INTERVAL
				for _mp_peer in net.players():
					var _mp_p = net.player_handle(_mp_peer)
					var step_dist_sq = global_position.distance_squared_to(_mp_p.global_position)
					if step_dist_sq <= 225:
						var step_trauma = clampf(0.5 - sqrt(step_dist_sq) * 0.02, 0.15, 0.5)
						_mp_p.add_trauma_ambient(step_trauma)
			else:
				_sound_step_interval -= delta
		"jump_attack":
			if _jump_airborne:
				var above = net.tp().global_position + Vector3.UP * 12.0
				var to_above = above - global_position
				var speed = clampf(to_above.length() * 5.0, 0.0, 28.0)
				_velocity_override = to_above.normalized() * speed if to_above.length() > 0.1 else Vector3.ZERO
		_:
			_sound_step_interval = SOUND_STEP_INTERVAL
			movement_speed = SPEED

func mp_on_health_synced() -> void :
	net.sync_boss_presentation()


func mp_snapshot_bar(id: int) -> void :
	if alive() and visible and not sleep and (true) and Util.HUD().is_boss_healthbar_enabled():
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



	if net.is_host() and not dead() and not sleep:
		_check_fall()



func _custom_handle_movement(delta):
	if not net.is_host():
		return
	super (delta)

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

func emit(s: String) -> void:
	var was_started:bool=_fight_started
	super.emit(s)
	if s=="start" and not was_started and _fight_started and is_instance_valid(net):
		net.author_health_reset()
