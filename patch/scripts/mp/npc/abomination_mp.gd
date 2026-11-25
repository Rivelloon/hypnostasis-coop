



extends "res://scripts/npc/abomination.gd"

func _ready():
	var rng: = _mp_seed_begin()
	super ()
	_mp_seed_end(rng)
	net = NpcNet.attach(self)
	_coop_loot = preload("res://scripts/coop/boss_loot.gd").install(net.session())
	_coop_loot.bind_source(self)

func mp_can_detect(_p: Node3D) -> bool:
	return true

func mp_should_hold() -> bool:
	return state_machine.get_current_node() == "roar"

func _custom_on_damage_taken(dmg: int, hitgroup: int):
	var had_left: bool = head_left.visible
	super (dmg, hitgroup)
	if had_left and not head_left.visible and net != null and net.online() and net.is_host():
		net.session().scene_rpc(self, "_net_left_head")

@rpc("authority", "call_remote", "reliable")
func _net_left_head() -> void :
	head_left.hide()
	Util.disable(head_hitbox_left)


func _custom_on_player_detected(delta):
	if state_machine.get_current_node() == "roar":
		return
	var is_target_in_range_attack_range = _target_in_range_attack_range() and _next_range_attack_cooldown <= 0 and head_left.visible
	var is_target_in_melee_attack_range = _can_melee_attack(melee_attack_range * 0.5)
	if _chase_cooldown <= 0:
		anim_tree.set("parameters/conditions/run", !is_target_in_melee_attack_range)
	else:
		_chase_cooldown -= delta
	if _next_range_attack_cooldown > 0:
		_next_range_attack_cooldown -= delta
		anim_tree.set("parameters/conditions/walk", !is_target_in_melee_attack_range and !is_target_in_range_attack_range)
	if state_machine.get_current_node() == "run":

		if head_right.visible:
			movement_speed = SPEED * 2
		else:
			movement_speed = SPEED * 1.5
		if is_target_in_melee_attack_range and ( !state_machine.get_current_node().contains("attack")):
			state_machine.travel("attack_after_run")
	else:
		movement_speed = SPEED
		if is_target_in_range_attack_range and !state_machine.get_current_node().contains("attack"):
			state_machine.travel("attack_tentacle1")
			return
		if is_target_in_melee_attack_range and ( !state_machine.get_current_node().contains("attack")):
			state_machine.travel(Util.rand_element(["attack1", "attack2", "attack3"]))

	match state_machine.get_current_node():
		"walk", "run":
			if _sound_step_interval <= 0:
				emit_sound(_sounds_step, false, 1.0, 0.0, 0.02)
				_sound_step_interval = SOUND_STEP_INTERVAL
				net.effect_near(global_position, 8.0, "add_trauma_ambient", 0.2)
			else:
				if state_machine.get_current_node() == "run":
					_sound_step_interval -= delta * 2
				else:
					_sound_step_interval -= delta


func _spawn_tentacle():
	if _in_flinch():
		return
	var t = _tentacles.instantiate()
	Util.World().add_child(t)
	t.global_position = net.tp().global_position
	t.get_node("AnimationPlayer").play("spike")
	t.get_node("GPUParticles3D").emitting = true
	_tentacle_trauma(t)
	Util.play_sound(sound_pre_tentacle_pop, t.global_position, 0.0, 20)
	Util.timer(t, 0.1, func(): _tentacle_trauma(t))
	Util.timer(t, 0.2, func(): _tentacle_trauma(t))
	Util.timer(t, 0.3, func(): _tentacle_trauma(t))
	Util.timer(t, 0.4, func(): _tentacle_trauma(t))
	Util.timer(t, 0.5, func(): Util.play_sound(Util.rand_element(sound_tentacle_pop), t.global_position, 0.0, 20))

	FS.safe_free_timer(t, 3)


func _spawn_tentacle_ring():
	if _in_flinch():
		return
	var t = _tentacles_ring.instantiate()
	Util.World().add_child(t)
	t.global_position = net.tp().global_position
	t.get_node("AnimationPlayer").play("rise")
	Util.play_sound(Util.rand_element(sound_tentacle_pop), net.tp().global_position, 5.0, 20)
	net.tp().add_trauma(0.3)
	FS.safe_free_timer(t, 15)

func mp_on_health_synced() -> void :
	if not net.is_host():
		_custom_on_damage_taken(0, 1)

var _coop_loot: Node

func emit(s: String) -> void:
	# Preserve the validated entrance processing fix.
	if s == "wake" and net != null and net.online():
		Util.enable(self)
	if s == "loot" and net != null and net.online():
		_coop_loot.request(self)
		return
	super(s)

func coop_award_original() -> String:
	# Only the authoritative transaction grant calls this. The original path
	# retains its capacity check, item resource and authored HUD messages.
	if _has_looted: return "inconsistent"
	super.emit("loot")
	return "delivered" if _has_looted else "full"

func mp_snapshot_extra(id: int) -> void:
	if _coop_loot != null: _coop_loot.refresh_peer(id)


func mp_snapshot_bar(id: int) -> void :
	if alive() and visible and not sleep and (true) and Util.HUD().is_boss_healthbar_enabled():
		_net_bar_on.rpc_id(id)

@rpc("authority", "call_remote", "reliable")
func _net_bar_on() -> void :
	Util.HUD().enable_boss_healthbar(true, ["Abomination"])
	_custom_on_damage_taken(0, 1)

func mp_snapshot_fight(id: int) -> void :
	if not head_right.visible:
		_net_right_head.rpc_id(id)
	if not head_left.visible:
		_net_left_head.rpc_id(id)
	if Util.is_valid(soundtrack) and soundtrack.playing:
		_net_soundtrack.rpc_id(id)

@rpc("authority", "call_remote", "reliable")
func _net_soundtrack() -> void :
	if Util.is_valid(soundtrack) and not soundtrack.playing:
		soundtrack.play()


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
	var had_right: bool = head_right.visible
	super ()
	net.after_head_depleted(had_head)
	# This boss uses a custom right hitbox, not NPCBase.head_hitbox.
	# Replicate only the state transition already performed by the original.
	if had_right and not head_right.visible and net.online() and net.is_host():
		net.session().scene_rpc(self, "_net_right_head")

@rpc("authority", "call_remote", "reliable")
func _net_right_head() -> void:
	head_right.hide()
	head_right_bar.hide()
	Util.disable(head_hitbox_right)

func load_vars(node_data):
	super(node_data)
	# The original save contains the two destroyed flags. Rebuild hitbox
	# availability as well as meshes, without replaying depletion callbacks.
	if head_right.visible:
		Util.enable(head_hitbox_right)
	else:
		_net_right_head()
	if head_left.visible:
		Util.enable(head_hitbox_left)
	else:
		_net_left_head()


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
