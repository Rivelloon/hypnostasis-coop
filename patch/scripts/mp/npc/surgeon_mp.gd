










extends "res://scripts/npc/surgeon.gd"

var _woke: = false
var _gas_state: = [-2, false, false]

func _ready():
	super ()
	net = NpcNet.attach(self)



func mp_should_hold() -> bool:
	return _invulnerable or _despawning or _waiting_to_teleport


func mp_on_health_synced() -> void :
	net.sync_boss_presentation()

func boss_wakeup():
	if not net.online():
		super ()
		return
	if net.is_host():
		_net_wakeup()
		net.session().scene_rpc(self, "_net_wakeup")
	else:
		net.session().host_rpc(self, "_req_wakeup")

@rpc("any_peer", "call_remote", "reliable")
func _req_wakeup() -> void :
	if multiplayer.is_server():
		boss_wakeup()

@rpc("authority", "call_remote", "reliable")
func _net_wakeup() -> void :
	if dead() or _woke:
		return
	_woke = true
	print("SurgeonMP: boss wakes up (host=%s)" % net.is_host())
	super.boss_wakeup()

func mp_snapshot_extra(id: int) -> void :
	_net_wake_snapshot.rpc_id(id, _woke)

@rpc("authority", "call_remote", "reliable")
func _net_wake_snapshot(woke: bool) -> void:
	# Restore state; do not rewind mourning/wake or replay gas/arena actions.
	_woke = woke
	net.sync_boss_presentation(woke and not dead())




func _process(delta):
	if net and net.online() and not net.is_host():
		var waiting: = _waiting_to_teleport
		_waiting_to_teleport = true
		super (delta)
		_waiting_to_teleport = waiting
		return
	var gas_before: = _enabled_gas_generator_index
	super (delta)
	if net and net.is_host() and net.online():
		if gas_before < 0 and _enabled_gas_generator_index >= 0:
			_regas_near_target()
		_sync_gas()



func _regas_near_target() -> void :
	var t: Node3D = net.target
	if not is_instance_valid(t):
		return
	var best: = INF
	for i in _gas_generators.size():
		var d: float = _gas_generators[i].global_position.distance_squared_to(t.global_position)
		if d < best:
			best = d
			_enabled_gas_generator_index = i

func _sync_gas() -> void :
	if _gas_generators.is_empty():
		return
	var i: = _enabled_gas_generator_index
	var g: GPUParticles3D = _gas_generators[i] if i >= 0 else null
	var state: = [i, g.emitting if g else false, g.get_node("OmniLight3D").visible if g else false]
	if state != _gas_state:
		_gas_state = state
		net.session().scene_rpc(self, "_net_gas", state)

@rpc("authority", "call_remote", "reliable")
func _net_gas(index: int, emitting: bool, light: bool) -> void :
	if _gas_generators.is_empty():
		return
	print("SurgeonMP: gas generator %d emitting=%s" % [index, emitting])
	if index >= 0 and light and not _gas_generators[index].get_node("OmniLight3D").visible:
		Util.play_sound(_sound_gas_face, _gas_generators[index].global_position, 2.0, 20)
	if index >= 0 and emitting and not _gas_generators[index].emitting:
		Util.play_sound(_sound_gas_release, _gas_generators[index].global_position, 1.0, 20)
	for k in _gas_generators.size():
		var gen: GPUParticles3D = _gas_generators[k]
		var on: = k == index
		gen.emitting = on and emitting
		gen.get_node("OmniLight3D").visible = on and light
		if on and emitting:
			Util.enable(gen.get_node("TriggerAreaHurt"))
		else:
			Util.disable(gen.get_node("TriggerAreaHurt"))
	_enabled_gas_generator_index = index

func _remove_self():
	if net and net.online() and not net.is_host():
		_mp_on_despawned()
		return
	super ()
	if net and net.online():
		net.session().scene_rpc(self, "_net_fx", ["despawn", Vector3.ZERO])





var _mp_gone: = false

func mp_is_gone() -> bool:
	return _mp_gone

func _mp_on_despawned() -> void :
	_mp_gone = true
	net._set_target_from_host(0)
	_remove_from_player_detected_enemies()

func respawn():
	_mp_gone = false
	super ()
	if net and net.online() and net.is_host():
		net.session().scene_rpc(self, "_net_fx", ["respawn", Vector3.ZERO])

func teleport():
	if not (net and net.online()):
		super ()
		return
	if not net.is_host() or not surgeon_control:
		return

	_waiting_to_teleport = true
	var spawn_pos: = _spawn_point_near_target()
	Util.World().negative_teleport_effect(spawn_pos)
	net.session().scene_rpc(self, "_net_fx", ["teleport", spawn_pos])
	safe_timer(5, 
		func():
			Util.play_sound(crazy_voice, global_position, 1.0, 50)
			global_position = spawn_pos
			_waiting_to_teleport = false
			force_chase(30)
	)




func _spawn_point_near_target() -> Vector3:
	var players: Array[Node3D] = []
	if is_instance_valid(net.target):
		players.append(net.target)
	else:
		if Util.Player() and not Util.Player()._dead:
			players.append(Util.Player())
		for r in net.session().get_remote_players().values():
			if is_instance_valid(r) and r.visible and not r.is_dead():
				players.append(r)
	if players.is_empty():
		return surgeon_control.get_teleport_spawn_point()
	var best: = INF
	var chosen: = global_position
	for totem in surgeon_control.flesh_totems:
		for p in players:
			var d: float = totem.global_position.distance_to(p.global_position) + 100 * abs(p.global_position.y - totem.global_position.y)
			if d <= best:
				best = d
				chosen = totem.global_position
	return chosen




func emit(input: String):
	if input != "loot" or not (net and net.online()) or _has_given_loot:
		super (input)
		return
	if net.is_host():
		super (input)
		net.session().scene_rpc(self, "_net_looted")
	else:
		net.session().host_rpc(self, "_req_loot")

@rpc("any_peer", "call_remote", "reliable")
func _req_loot() -> void :
	if not multiplayer.is_server():
		return
	var from: = multiplayer.get_remote_sender_id()
	var ok: = not _has_given_loot
	if ok:
		_has_given_loot = true
		for id in net.session().peers_in_scene():
			if id != from:
				_net_looted.rpc_id(id)
	print("SurgeonMP: loot claim by %d -> %s" % [from, ok])
	_loot_result.rpc_id(from, ok)

@rpc("authority", "call_remote", "reliable")
func _loot_result(ok: bool) -> void :
	if ok:
		_has_given_loot = false
		super.emit("loot")
	else:
		Util.simple_message("NPC_NOTHING_ON_CORPSE")

@rpc("authority", "call_remote", "reliable")
func _net_looted() -> void :
	_has_given_loot = true

@rpc("authority", "call_remote", "reliable")
func _net_fx(kind: String, pos: Vector3) -> void :
	print("SurgeonMP: %s" % kind)
	match kind:
		"despawn":
			_mp_on_despawned()
			despawn_particles.emitting = true
			state_machine.travel("idle")
			safe_timer(5, func(): despawn_particles.emitting = false)
		"respawn":
			despawn_particles.emitting = true
			safe_timer(3, func(): despawn_particles.emitting = false)
		"teleport":
			Util.World().negative_teleport_effect(pos)
			safe_timer(5, func(): Util.play_sound(crazy_voice, pos, 1.0, 50))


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
