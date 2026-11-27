extends "res://entities/npc/negative2.gd"

const Remote = preload("res://scripts/mp/session/remote_player.gd")
var mp_followups_net_aware := true

func _ready():
	var rng := _mp_seed_begin()
	super()
	_mp_seed_end(rng)
	net = NpcNet.attach(self)
	if net.online() and net.is_host():
		for area in attack2_damage_areas:
			area.collision_mask |= Remote.NPC_BLOCKER_LAYER

func _custom_on_player_detected(delta):
	if not net.online():
		super(delta)
		return
	var body = net.target
	if not is_instance_valid(body):
		return
	_attack2_cooldown = maxf(0.0, _attack2_cooldown - delta)
	var distance := global_position.distance_to(body.global_position)
	var close: bool = _can_melee_attack(melee_attack_range * 0.65)
	var long_range := distance <= 7.0 and distance > melee_attack_range * 0.65
	anim_tree.set("parameters/conditions/walk", not close and not long_range)
	var anim := String(state_machine.get_current_node())
	if anim == "walk_weapon":
		if _sound_footstep_cooldown <= 0:
			Util.play_sound(Util.rand_element(sound_footsteps), global_position, 1.0, 25)
			_sound_footstep_cooldown = _sound_footstep_interval
		_sound_footstep_cooldown -= delta
	else:
		_sound_footstep_cooldown = 0.5
	if _attack2_tracking:
		rot(delta, global_position.direction_to(body.global_position))
	if not anim.contains("attack"):
		if close:
			state_machine.travel(Util.rand_element(["attack1", "attack3"]))
		elif long_range and _attack2_cooldown <= 0:
			state_machine.travel("attack2")

func _on_animation_start(anim_name) -> void:
	if not is_instance_valid(net) or not net.online() or anim_name not in ["attack1", "attack3"]:
		super(anim_name)
		return
	if dead() or _minimum_attack_interval > 0:
		return
	var victim: int = net.target_peer
	melee_attack(0.5, 15, 0.5, G.DamageType.SLASH, 0.0, -1.0, func():
		for i in 2:
			net.session().player_call(victim, "force_add_psychosis", [])
	)
	_minimum_attack_interval = 0.2

func _register_attack2_hit(window_start: float = 0.78, window_end: float = 1.0) -> void:
	if not is_instance_valid(net) or not net.online():
		super(window_start, window_end)
		return
	if not net.is_host():
		return
	var hit := [false]
	var contact := func(body):
		if hit[0] or dead():
			return
		var victim := 0
		if body == Util.Player() and body.alive():
			victim = 1
		else:
			for id in net.session().peers_in_scene():
				var avatar = net.session().get_remote_players().get(id)
				if is_instance_valid(avatar) and avatar.get_node_or_null("NpcBlocker") == body:
					victim = id
					break
		if victim != 0:
			hit[0] = true
			net.session().player_call(victim, "take_damage", [25, 1, G.DamageType.SLASH, G.DamageSource.ENEMY])
			for i in 2:
				net.session().player_call(victim, "force_add_psychosis", [])
			emit_sound(sounds_player_hit, false)
	safe_timer(window_start, func():
		if dead(): return
		for area in attack2_damage_areas:
			area.body_entered.connect(contact)
			for body in area.get_overlapping_bodies():
				contact.call(body)
	)
	safe_timer(window_end, func():
		for area in attack2_damage_areas:
			if area.body_entered.is_connected(contact):
				area.body_entered.disconnect(contact)
	)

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
