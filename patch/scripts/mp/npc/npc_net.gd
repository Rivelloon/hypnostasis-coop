














extends Node

const MPSession: = preload("res://scripts/mp/session/mp_session.gd")
const RemoteTarget: = preload("res://scripts/mp/npc/remote_target.gd")
const EventLootMP: = preload("res://scripts/mp/world/event_loot_mp.gd")
const BossPresentation = preload("res://scripts/coop/boss_presentation.gd")
const SYNC_INTERVAL: = 1.0 / 20.0
const FOLLOW_RATE: = 12.0
const REMOTE_CAPSULE_HEIGHT: = 2.25

var npc: Node
var _pressure_max := 0
var _pressure_factor := 1.0
var _pressure_applied := false
var _pressure_body_reset := false


var uses_base_damage_multipliers: = true

var target: Node3D
var target_peer: = 0
var _probe: Node3D
var _probe_peer: = 0
var _remote_targets: = {}


var in_host_brain: = false
var _sound_cache: = {}
var _sync_accum: = 0.0
var _has_net_state: = false
var _net_pos: = Vector3.ZERO
var _net_yaw: = 0.0
var _net_anim: = ""
var allow_die: = false
var _loot_claimed_by: = 0


var _last_hitter: = 0
var visual_ignite: = false

static func attach(to: Node) -> Node:
	var n: Node = (load("res://scripts/mp/npc/npc_net.gd") as GDScript).new()
	n.name = "NpcNet"
	n.npc = to
	to.add_child(n)
	n._ensure_pressure()
	return n




func _notification(what: int) -> void :
	if what == NOTIFICATION_PARENTED and get_parent() != npc:
		queue_free()






var _last_flags: = []

func _flags() -> Array:
	return [npc.visible, npc.process_mode, bool(npc.sleep), bool(npc.friendly), int(npc.max_health), int(npc.max_head_health)]

func _process(_delta: float) -> void :
	if not online() or not is_host() or not is_instance_valid(npc):
		return
	_ensure_pressure()
	var f: = _flags()
	if f != _last_flags:
		_last_flags = f
		_pressure_broadcast(self, "_net_flags", [f])

@rpc("authority", "call_remote", "reliable")
func _net_flags(f: Array) -> void :
	if f.size() < 5:
		return
	var mode: int = f[1]
	if mode == Node.PROCESS_MODE_DISABLED and npc.process_mode != Node.PROCESS_MODE_DISABLED:
		Util.disable(npc)
	elif mode != Node.PROCESS_MODE_DISABLED and npc.process_mode == Node.PROCESS_MODE_DISABLED:
		Util.enable(npc)
		npc.process_mode = mode
	if f.size() > 5: npc.max_head_health = int(f[5])
	npc.visible = f[0]
	npc.sleep = f[2]
	npc.friendly = f[3]
	if int(f[4]) != int(npc.max_health):
		npc.max_health = f[4]
		if npc.has_method("mp_on_health_synced"):
			npc.mp_on_health_synced()

func _ready() -> void :
	process_mode = Node.PROCESS_MODE_ALWAYS
	if BossPresentation.kind(npc) != "": add_to_group(BossPresentation.GROUP)

	MPSession.get_session(get_tree()).peer_entered_scene.connect(_on_peer_entered_scene)
	multiplayer.peer_disconnected.connect( func(id): if _loot_claimed_by == id: _loot_claimed_by = 0)
	_swap_corpse_loot_event()

func session() -> Node:
	return MPSession.current()

func online() -> bool:
	var s: = session()
	return s != null and s.is_online()

func is_host() -> bool:
	return multiplayer.is_server()

func _tag() -> String:
	return "%s(%s)" % [npc.name, npc.get_script().resource_path.get_file().get_basename()]



func physics(delta: float) -> void :
	if npc.get("animation_only"):
		npc._mp_stock_physics(delta)
		return
	if npc.dead() or not Util.is_valid(npc.nav_agent):
		return
	if npc.sleep or Util.FL_FREEZE_NPC or npc.friendly:
		return
	npc._sound_emit_cooldown = max(0.0, npc._sound_emit_cooldown - delta)
	npc._minimum_attack_interval = max(0.0, npc._minimum_attack_interval - delta)
	npc._corroded_duration = max(0.0, npc._corroded_duration - delta)
	if not is_host():
		_client_follow(delta)
		return
	npc._flinch_cooldown_internal = max(0.0, npc._flinch_cooldown_internal - delta)
	npc.range_attack_cooldown = max(0.0, npc.range_attack_cooldown - delta)
	in_host_brain = true
	_host_think(delta)
	in_host_brain = false
	_host_sync(delta)

func _host_think(delta: float) -> void :
	var prev_target_peer: = target_peer
	var sm: AnimationNodeStateMachinePlayback = npc.state_machine



	var far: = _far_idle()
	if far:
		_attack_target_peer = 0
		_attack_target_remaining = 0.0
		target = null
		target_peer = 0
		_aware.clear()
	else:
		_pick_target(delta)


	npc._npc_state = NPCBase.NPCState.CHASE if target != null else NPCBase.NPCState.PATROL
	_update_detected(prev_target_peer)
	if npc.has_method("mp_should_hold") and npc.mp_should_hold():
		npc._apply_gravity_only(delta)
		return

	if npc._custom_handle_idle(delta):
		npc._apply_gravity_only(delta)
		return
	# Preserve NPCBase._handle_idle: avoidance must not reuse the last chase
	# velocity while attack/idle branches skip move(). Actual movement below
	# supplies a fresh velocity, including NPC-specific mp_move overrides.
	npc.nav_agent.set_velocity(Vector3.ZERO)
	if far:
		if sm.get_current_node() != npc.idle_animation:
			sm.travel(npc.idle_animation)
		npc._apply_gravity_only(delta)
		return
	if target == null:


		var sleep_d: float = npc.detection_range * NPCBase.PHYSICS_SLEEP_DIST_MULT
		if _nearest_player_dist_sq() > sleep_d * sleep_d:
			return
		if npc._force_patrol_duration > 0:
			npc._force_patrol_duration -= delta
		if npc._patrol_target_change_duration > 0:
			npc._patrol_target_change_duration -= delta
	else:
		if npc._keep_distance_mode != NPCBase.KeepDistanceMode.SOFT and npc._in_animation_like(npc.idle_animation) and npc.walk_animations.size() > 0:
			sm.travel(npc.walk_animations[npc.walk_animation_index])

		npc._custom_on_player_detected(delta)
	npc._custom_handle_movement(delta)


	if target != null and npc.has_method("mp_move") and npc.mp_move(delta):
		return
	_host_move(delta)



func _far_idle() -> bool:
	if npc.idle_animation == "" or npc._force_chase_duration > 0:
		return false
	if target_peer == 0 and npc._force_patrol_duration > 0:
		return false
	return _nearest_player_dist_sq() > npc.detection_range * npc.detection_range





func _host_move(delta: float) -> void :
	if npc._velocity_override != Vector3():
		npc.move_and_collide(npc._velocity_override * delta)
		return
	var sm: AnimationNodeStateMachinePlayback = npc.state_machine

	if npc.movement_speed <= 0 or sm.get_current_node() in npc.attack_animations:
		return
	var agent: NavigationAgent3D = npc.nav_agent
	if target == null:
		if npc.auto_patrol and npc._patrol_target_change_duration <= 0:
			if npc._force_patrol_position != Vector3() and npc._force_patrol_duration > 0:
				agent.set_target_position(npc._force_patrol_position)
			else:
				agent.set_target_position(npc.global_position + Vector3(randf_range(-5, 5), 0, randf_range(-5, 5)))
			if not agent.is_target_reachable():
				agent.set_target_position(npc.global_position)
			npc._patrol_target_change_duration = randf_range(3, 7)
			if npc._in_animation_like(npc.idle_animation) and npc.walk_animations.size() > 0:
				sm.travel(npc.walk_animations[npc.walk_animation_index])
	elif npc._keep_distance > 0 and npc._keep_distance_mode == NPCBase.KeepDistanceMode.STRICT:
		agent.set_target_position(target.global_position - npc.global_position.direction_to(target.global_position) * npc._keep_distance)
	else:
		agent.set_target_position(target.global_position)
	if target == null and npc.global_position.distance_squared_to(agent.get_final_position()) < NPCBase.DISTANCE_SQRT_TO_TARGET_ALLOW_MOVEMENT:
		if npc._has_idle_animation() and not npc._in_animation_like("flinch") and not npc._in_animation_like(npc.idle_animation):
			sm.travel(npc.idle_animation)
		npc._apply_gravity_only(delta)
		return
	if sm.get_current_node() in npc.walk_animations:
		npc.move(delta)
	else:
		npc._apply_gravity_only(delta)


func _nearest_player_dist_sq() -> float:
	var best: = INF
	var p: = Util.Player()
	if p != null and not p._dead:
		best = npc.global_position.distance_squared_to(p.global_position)
	var remotes: Dictionary = session().get_remote_players()
	for id in remotes:
		var r: Node3D = remotes[id]
		if is_instance_valid(r) and r.visible and not r.is_dead():
			best = min(best, npc.global_position.distance_squared_to(r.global_position))
	return best









const VIEW_CONE_DOT: = 0.174
var _aware: Dictionary = {}
# Ignore small distance crossings between teammates; preserve original sensing.
const TARGET_MIN_HOLD := 0.6
const TARGET_SWITCH_RATIO := 0.8
const TARGET_SWITCH_MARGIN := 0.45
var _target_held := 0.0
var _attack_target_peer := 0
var _attack_target_remaining := 0.0
var _attack_target_flinch := 0


func notice(peer: int) -> void :
	_aware[peer] = 0.0



func on_noise(duration: float) -> bool:
	if not online() or is_host():
		if online():
			notice(multiplayer.get_unique_id())
		return true
	session().host_rpc(self, "_net_noise", [duration])
	return false

@rpc("any_peer", "call_remote", "reliable")
func _net_noise(duration: float) -> void :
	if not is_host():
		return
	notice(multiplayer.get_remote_sender_id())
	npc._mp_stock_chase_from_noise(duration)

func _pick_target(delta: float) -> void :
	var prev: = target_peer
	_target_held += delta
	_attack_target_remaining = maxf(0.0, _attack_target_remaining - delta)
	target = null
	target_peer = 0
	npc._force_chase_duration = max(0.0, npc._force_chase_duration - delta)
	if npc.friendly or Util.FL_NPC_IGNORE:
		_aware.clear()
		return
	var candidates: = {}
	var p: = Util.Player()
	if p != null and not p._dead:
		candidates[multiplayer.get_unique_id()] = p
	var remotes: Dictionary = session().get_remote_players()
	for id in remotes:
		var r: Node3D = remotes[id]
		if is_instance_valid(r) and r.visible and not r.is_dead():
			candidates[id] = r
	for id in _aware.keys():
		if not candidates.has(id):
			_aware.erase(id)
	var eligible: Dictionary = {}
	var detected: Dictionary = {}
	var chasing: bool = npc._force_chase_duration > 0 or bool(npc.get("_always_follow_player"))
	var best: = INF
	var nearest: Node3D = null
	var nearest_peer: = 0
	var nearest_d: = INF
	for id in candidates:
		var c: Node3D = candidates[id]
		var senses: = _senses(c)
		if senses.y > 0.5:
			_aware.erase(id)
			continue
		eligible[id] = c
		if _can_detect(c, senses.x, id, delta):
			if senses.z > 0.5 and not _aware.has(id) and not chasing:
				continue
			_aware[id] = 0.0
			detected[id] = true
		elif _aware.has(id):
			_aware[id] += delta
			if _aware[id] >= npc.los_lost_duration_cap:
				_aware.erase(id)
		var d: float = npc.global_position.distance_squared_to(c.global_position)
		if d < nearest_d:
			nearest_d = d
			nearest = c
			nearest_peer = id
		if _aware.has(id) and d < best:
			best = d
			target = c
			target_peer = id
	if target == null and chasing:
		target = nearest
		target_peer = nearest_peer
	# An already-started attack stays aimed at its original living participant.
	# A dead, departed or protected player releases the lock immediately.
	if _attack_target_remaining > 0.0 and _attack_target_flinch == npc._flinch_serial and eligible.has(_attack_target_peer):
		target_peer = _attack_target_peer
		target = eligible[target_peer]
	else:
		_attack_target_peer = 0
		_attack_target_remaining = 0.0
		if target_peer != 0 and target_peer != prev and eligible.has(prev) and (_aware.has(prev) or chasing):
			var current: Node3D = eligible[prev]
			var current_distance: float = npc.global_position.distance_to(current.global_position)
			var next_distance: float = npc.global_position.distance_to(target.global_position)
			# Prefer a visible alternative when the current target leaves sight.
			var lost_to_visible: bool = not detected.has(prev) and detected.has(target_peer)
			var clear_advantage: bool = next_distance < current_distance * TARGET_SWITCH_RATIO and next_distance + TARGET_SWITCH_MARGIN < current_distance
			if not lost_to_visible and (_target_held < TARGET_MIN_HOLD or not clear_advantage):
				target = current
				target_peer = prev
	if target_peer != prev:
		_target_held = 0.0
		print("NpcNet %s: target -> peer %d" % [_tag(), target_peer])


func _senses(c: Node3D) -> Vector3:
	if c is Player:
		return Vector3(c.get_stealth_factor(), 1.0 if c.in_sanity_haven() else 0.0, 1.0 if c.is_unnoticed_after_door() else 0.0)
	return c.senses if "senses" in c else Vector3(1, 0, 0)

func _can_detect(c: Node3D, stealth: float, peer: int = 0, delta: float = 0.0) -> bool:
	if npc.has_method("mp_can_detect"):
		return npc.mp_can_detect(c)


	if npc.get("mp_custom_detect"):
		_probe = c
		_probe_peer = peer
		var r = npc._custom_can_detect_player(delta)
		_probe = null
		_probe_peer = 0
		if r != null:
			return bool(r)
	var range: float = npc.detection_range * stealth
	var to: Vector3 = c.global_position - npc.global_position
	if to.length_squared() > range * range:
		return false
	var vertical: float = npc.detection_range_vertical_override if npc.detection_range_vertical_override > 0 else NPCBase.MAXIMUM_VERTICAL_DETECTION_DISTANCE
	if abs(to.y) > vertical:
		return false
	var forward: Vector3 = Util.get_forward(npc) if npc.angle_radius_flip else - Util.get_forward(npc)
	var flat: = Vector3(to.x, 0, to.z).normalized()
	if Vector3(forward.x, 0, forward.z).normalized().dot(flat) < VIEW_CONE_DOT:
		return false
	var from: Vector3 = npc.global_position + Vector3(0, 1.5, 0)
	var eye_to: Vector3 = c.global_position + Vector3(0, 1.0, 0)
	return not Util.trace_line(from, (eye_to - from).normalized(), npc.get_world_3d().direct_space_state, from.distance_to(eye_to), 1).hit







func tp():
	var c: Node3D = _probe if _probe != null else target
	var peer: = _probe_peer if _probe != null else target_peer
	if not online() or (is_host() and (c == null or c is Player or peer == 0)):
		return Util.Player()
	if c == null:
		c = Util.Player()
		peer = multiplayer.get_unique_id()
	return _handle(peer, c)

func _handle(peer: int, node: Node3D):
	var key: = peer if is_host() else - peer
	var rt = _remote_targets.get(key)
	if rt == null or rt.node != node:
		rt = RemoteTarget.new(peer, node, session(), not is_host())
		_remote_targets[key] = rt
	return rt



func target_is_me() -> bool:
	if not online():
		return target != null
	return target_peer != 0 and target_peer == multiplayer.get_unique_id()


func target_pos() -> Vector3:
	var t = tp()
	return t.global_position if t != null else npc.global_position


func players() -> Dictionary:
	var out: = {}
	var p: = Util.Player()
	if p != null and not p._dead:
		out[multiplayer.get_unique_id() if online() else 1] = p
	if online():
		var remotes: Dictionary = session().get_remote_players()
		for id in remotes:
			var r: Node3D = remotes[id]
			if is_instance_valid(r) and r.visible and not r.is_dead():
				out[id] = r
	return out


func player_handle(peer: int):
	var node: Node3D = players().get(peer)
	if node == null or not online() or (node is Player and is_host()):
		return Util.Player()
	return _handle(peer, node)



func effect_near(pos: Vector3, radius: float, method: String, amount) -> void :
	var all: = players()
	for id in all:
		var d: float = pos.distance_to(all[id].global_position)
		if d > radius:
			continue
		var v = amount.call(d) if amount is Callable else amount
		if online():
			session().player_call(id, method, [v])
		else:
			Util.Player().callv(method, [v])




func _update_detected(prev_peer: int) -> void :
	if not is_inside_tree():
		return
	var me: = multiplayer.get_unique_id() if online() else 1
	var p: = Util.Player()
	if p != null:


		var gone: bool = npc.has_method("mp_is_gone") and npc.mp_is_gone()
		if target_peer == me and not npc._detected and not gone:
			npc._detected = true
			p.add_detected_enemy(npc)
		elif target_peer != me and npc._detected:
			npc._remove_from_player_detected_enemies()
	if prev_peer == 0 and target_peer != 0 and npc.sounds_alert.size() > 0 and not npc._has_played_alert_sound:
		npc.emit_sound(npc.sounds_alert)
		npc._has_played_alert_sound = true

	if (prev_peer == 0) != (target_peer == 0) and npc.has_method("mp_on_engaged"):
		npc.mp_on_engaged(target_peer != 0)




func ray_sees_target(ray: RayCast3D) -> bool:
	var t = tp()
	if t is Player:
		ray.force_raycast_update()
		return ray.is_colliding() and ray.get_collider() is Player
	var from: Vector3 = ray.global_position
	var to: Vector3 = t.global_position + Vector3(0, 1.0, 0)
	return not Util.trace_line(from, (to - from).normalized(), npc.get_world_3d().direct_space_state, from.distance_to(to), 1).hit





func explosive_damage(damage, damage_type, radius, origin: Vector3, space_state, deal_damage_to_player: bool = true, player_trauma: float = 0.8, source: G.DamageSource = G.DamageSource.ENEMY) -> void :
	if not online() or is_host():
		Util.explosive_damage(damage, damage_type, radius, origin, space_state, deal_damage_to_player, player_trauma, source)
		return
	var p: = Util.Player()
	if p == null or p._dead or not deal_damage_to_player:
		return
	if origin.distance_to(p.global_position) > radius:
		return

	var target_pos: Vector3 = p.global_position + Vector3.UP
	if Util.trace_line(origin, (target_pos - origin).normalized(), space_state, origin.distance_to(target_pos), 1).hit:
		return
	var dist: float = radius - origin.distance_to(p.global_position)
	var actual_damage = max(damage / 4, damage * dist / radius)
	p.take_damage(actual_damage, 1, damage_type, source)
	p.add_trauma(player_trauma)

func target_capsule_height() -> float:
	if target is Player:
		return target.collision_standing.shape.height
	if is_instance_valid(target) and target.has_method("capsule_height"):
		return float(target.capsule_height())
	return REMOTE_CAPSULE_HEIGHT



func _from() -> Vector3:
	return npc.pivot.global_position if npc.pivot else npc.global_position

func in_melee_range(range_override: float) -> bool:
	if not is_instance_valid(target):
		return false
	var r: float = range_override if range_override > 0 else npc.melee_attack_range
	return _from().distance_squared_to(target.global_position) < r * r

func in_melee_angle() -> bool:
	if not is_instance_valid(target):
		return false
	if npc.melee_attack_angle_radius_degrees == 360:
		return true
	return (1 if npc.angle_radius_flip else -1) * Util.get_forward(npc).dot((target.global_position - npc.global_position).normalized()) > cos(deg_to_rad(npc.melee_attack_angle_radius_degrees))

func in_range_attack_range() -> bool:
	if not is_instance_valid(target):
		return false
	return _from().distance_squared_to(target.global_position) < npc.range_attack_range * npc.range_attack_range

func in_range_attack_angle() -> bool:
	if not is_instance_valid(target):
		return false
	return (1 if npc.angle_radius_flip else -1) * Util.get_forward(npc).dot((target.global_position - npc.global_position).normalized()) > cos(deg_to_rad(npc.range_attack_angle_radius_degrees))


func turn_toward_target(delta: float, max_rate: float) -> void :
	if not is_host() or not is_instance_valid(target):
		return
	var to_t: Vector3 = target.global_position - npc.global_position
	if Vector2(to_t.x, to_t.z).is_zero_approx():
		return
	var target_yaw: float = atan2(to_t.x, to_t.z) if npc.angle_radius_flip else atan2( - to_t.x, - to_t.z)
	var diff: = wrapf(target_yaw - npc.global_rotation.y, - PI, PI)
	var step: = max_rate * delta
	npc.global_rotation.y += clampf(diff, - step, step)

func target_track_rate(tangential_speed: float, rate_min: float, rate_max: float) -> float:
	if not is_instance_valid(target):
		return rate_min
	var to_t: Vector3 = target.global_position - npc.global_position
	var dist: = Vector2(to_t.x, to_t.z).length()
	return clampf(tangential_speed / maxf(dist, 0.2), rate_min, rate_max)


func has_los() -> bool:
	# During acquisition the selector probes each candidate before committing a target.
	var subject: Node3D = _probe if _probe != null else target
	if not is_instance_valid(subject):
		return false
	var from: Vector3 = npc.global_position + Vector3(0, 1.5, 0)
	var to: Vector3 = subject.global_position + Vector3(0, 1.0, 0)
	var r = Util.trace_line(from, (to - from).normalized(), npc.get_world_3d().direct_space_state, from.distance_to(to), 1)
	return not r.hit





func _commit_attack_target(delay: float) -> int:
	if not is_instance_valid(target) or target_peer == 0: return 0
	_attack_target_peer = target_peer
	_attack_target_remaining = maxf(_attack_target_remaining, maxf(0.0, delay) + 0.1)
	_attack_target_flinch = npc._flinch_serial
	return target_peer

func _attack_target_is_current(peer: int) -> bool:
	if peer == 0 or target_peer != peer or not is_instance_valid(target): return false
	var current: Node3D = players().get(peer)
	return current == target and current != null and _senses(current).y <= 0.5

func melee_attack(delay: float, damage: int, slow_multiplier: float, damage_type: int, knockback: float, range_override: float, f: Callable, ailment: int = -1, ailment_chance: float = 0.0) -> void :
	var serial: int = npc._flinch_serial
	if not is_host():
		npc.safe_timer(delay, func():
			if npc._attack_interrupted(serial):
				return
			npc.emit_sound(npc.sounds_melee_attack, false)
			npc.emit_sound(npc.sounds_melee_attack_extra, false)
		)
		return
	var attack_peer: int = _commit_attack_target(delay)
	npc.safe_timer(delay, func():
		if not _attack_target_is_current(attack_peer): return
		if npc._attack_interrupted(serial):
			return
		npc.emit_sound(npc.sounds_melee_attack, false)
		npc.emit_sound(npc.sounds_melee_attack_extra, false)
		if npc._can_melee_attack(range_override):
			if not has_los():
				return
			var dmg: int = damage
			var kb_dir: Vector3 = (1 if npc.angle_radius_flip else -1) * Util.get_forward(npc)
			var status: = ailment if ailment >= 0 and randf() < ailment_chance else -1
			session().damage_player(target_peer, dmg, slow_multiplier, damage_type, kb_dir, knockback, status, true)
			npc.emit_sound(npc.sounds_player_hit, false)



			if target is Player or not online() or npc.get("mp_followups_net_aware") == true:
				f.call()
	)




func range_attack(delay: float, initial_force_magnitude: float, height_aim_offset: float, aim_mode: int, f: Callable) -> void :
	if npc.range_attack_entity == null or not is_host():
		return
	var attack_peer: int = _commit_attack_target(delay)
	npc.safe_timer(delay, func():
		if not _attack_target_is_current(attack_peer): return
		if npc._in_flinch() or npc.dead() or not is_instance_valid(target):
			return
		var start_pos: Vector3
		var end_pos: Vector3
		if npc.range_attack_entity_start_node:
			start_pos = npc.range_attack_entity_start_node.global_position
			var off: Vector3 = npc.range_attack_random_offset
			if off != Vector3():
				start_pos += Vector3(randf_range( - off.x, off.x), randf_range( - off.y, off.y), randf_range( - off.z, off.z))
			end_pos = target.global_position + Vector3(0, min(1.0 + height_aim_offset, target_capsule_height() - 0.1), 0)
		else:
			start_pos = npc.global_position
			end_pos = target.global_position
		var dir: Vector3 = npc.get_range_attack_direction(start_pos, end_pos)
		_proj_seq += 1
		var proj_id: = "r%d" % _proj_seq
		spawn_projectile(start_pos, end_pos, dir, initial_force_magnitude, aim_mode, proj_id, target_peer)
		if online():


			_pressure_broadcast(self, "_net_projectile", [start_pos, end_pos, dir, initial_force_magnitude, aim_mode, npc.range_attack_entity.resource_path, proj_id, target_peer])
		f.call()
	)

@rpc("authority", "call_remote", "reliable")
func _net_projectile(start_pos: Vector3, end_pos: Vector3, dir: Vector3, force: float, aim_mode: int, entity_path: String = "", proj_id: String = "", target_id: int = 0) -> void :
	var entity: PackedScene = npc.range_attack_entity
	if entity_path != "" and (entity == null or entity.resource_path != entity_path) and ResourceLoader.exists(entity_path):
		entity = load(entity_path)
	if entity == null:
		return
	var was: PackedScene = npc.range_attack_entity
	npc.range_attack_entity = entity
	spawn_projectile(start_pos, end_pos, dir, force, aim_mode, proj_id, target_id)
	npc.range_attack_entity = was



func spawn_projectile(start_pos: Vector3, end_pos: Vector3, dir: Vector3, force: float, aim_mode: int, proj_id: String = "", target_id: int = 0) -> void :
	npc.emit_sound(npc.sounds_ranged_attack, false)
	var projectile = npc.range_attack_entity.instantiate()
	projectile.set_meta("mp_net", self)
	if proj_id != "":
		projectile.set_meta("mp_id", proj_id)
		projectile.set_meta("mp_target_peer", target_id)
	if aim_mode != NPCBase.RangeAttackAimMode.CUSTOM:
		projectile.initial_force_magnitude = force
		projectile.npc_owner = npc
		projectile.direction = dir
	Util.World().add_child(projectile)
	projectile.global_position = start_pos
	match aim_mode:
		NPCBase.RangeAttackAimMode.LOOK_AT_PLAYER:
			if not start_pos.is_equal_approx(end_pos):
				projectile.look_at(end_pos)
		NPCBase.RangeAttackAimMode.FORWARD:
			projectile.look_at(projectile.global_position + Util.get_forward(npc) * 5)
	if Util.is_hard_or_harder() and "damage" in projectile:
		projectile.damage = roundi(projectile.damage * G.HARD_DAMAGE_MULT)
		if projectile.aoe_damage > 0:
			projectile.aoe_damage = roundi(projectile.aoe_damage * G.HARD_DAMAGE_MULT)
	npc.custom_post_range_attack(projectile)
	print("NpcNet %s: projectile %s" % [_tag(), "thrown" if is_host() else "copy"])







var _proj_seq: = 0
var _local_proj_seq: = 0
var _projectiles: = {}

@rpc("authority", "call_remote", "reliable")
func _net_frog_poison(at: Vector3, lifetime: float) -> void:
	var world = Util.World()
	if not is_instance_valid(world):
		return
	var patch = preload("res://entities/npc/projectile/projectile_frog_ground_poison.tscn").instantiate()
	patch.position = world.to_local(at) if world is Node3D else at
	world.add_child(patch)
	if lifetime > 0:
		FS.safe_free_timer(patch, lifetime)

# Zero denotes scenery. Ignore unrelated bodies on the shared blocker layer.
func projectile_contact_peer(body: Node) -> int:
	if body == Util.Player():
		return 1
	if body is CollisionObject3D and body.collision_layer & preload("res://scripts/mp/session/remote_player.gd").NPC_BLOCKER_LAYER:
		for peer in session().peers_in_scene():
			var avatar = session().get_remote_players().get(peer)
			if is_instance_valid(avatar) and avatar.get_node_or_null("NpcBlocker") == body:
				return peer
		return -1
	return 0

func register_projectile(p: Node) -> void :
	if not p.has_meta("mp_id"):
		_local_proj_seq += 1
		p.set_meta("mp_id", "l%d" % _local_proj_seq)
		p.set_meta("mp_target_peer", target_peer)
	var id: String = p.get_meta("mp_id")
	_projectiles[id] = p
	p.tree_exiting.connect( func(): if _projectiles.get(id) == p: _projectiles.erase(id))

func projectile_event(p: Node, ev: String, args: Array = []) -> void :
	if online() and is_inside_tree():
		_pressure_broadcast(self, "_net_projectile_event", [String(p.get_meta("mp_id", "")), ev, args])

@rpc("any_peer", "call_remote", "reliable")
func _net_projectile_event(id: String, ev: String, args: Array) -> void :
	var p = _projectiles.get(id)
	if p == null or not is_instance_valid(p) or p.is_queued_for_deletion():
		return
	print("NpcNet %s: projectile %s %s (from %d)" % [_tag(), id, ev, multiplayer.get_remote_sender_id()])
	p.mp_net_event(ev, args)




func on_take_damage(dmg: float, hit_group: int, is_from_player: bool) -> bool:
	_ensure_pressure()
	if is_host():
		if online() and npc._is_dealing_damage_tick:
			# The host settles the existing effect. A tick supplies no new attacker.
			var previous_block: bool = npc._mp_block_force_chase
			npc._mp_block_force_chase = true
			npc._mp_stock_take_damage(dmg, hit_group, is_from_player)
			npc._mp_block_force_chase = previous_block
			return false
		if online() and is_from_player and not npc.dead():
			_last_hitter = multiplayer.get_unique_id()
		return true
	if npc.dead() or npc._is_dealing_damage_tick:
		return false
	npc.emit_sound(npc.sounds_pain)
	var p: = Util.Player()
	var mult: = player_damage_multiplier(p, hit_group, is_from_player) if p and uses_base_damage_multipliers else 1.0
	var relief: = _flinch_relief(p, hit_group, is_from_player) if p else 0.0
	var onyx: bool = npc._is_throwable_hit and p != null and p.has_equipment("accessory_onyx_amulet")


	var weapon = p.get_active_weapon() if p else null
	var alerts: bool = not (is_from_player and weapon != null and weapon.is_suppressed() and randf() < 0.5)
	session().host_rpc(self, "_net_hit", [dmg, hit_group, mult, relief, onyx, alerts])
	return false



func after_host_take_damage(is_from_player: bool) -> void :
	if is_from_player and online() and npc._mp_forced_chase:
		notice(multiplayer.get_unique_id())


func player_damage_multiplier(p: Player, hit_group: int, is_from_player: bool) -> float:
	var weak: = HitBox.is_weak_point(hit_group)
	var weapon = p.get_active_weapon()
	var m: float = max(0.0, 1.0 + p.get_equipment_damage_bonus(weak, hit_group == HitBox.HitGroup.HEAD, weapon))
	m *= p.get_equipment_damage_penalty(weak)
	if is_from_player and not npc._is_dealing_damage_tick:
		m *= p.get_airborne_damage_multiplier()
	if is_from_player and weak and !p.is_detected() and p.has_attuned_cloak(TransformationCircle.Symbol.LUNA):
		m *= 1.25
	return m

func _flinch_relief(p: Player, hit_group: int, is_from_player: bool) -> float:
	if not (is_from_player and HitBox.is_weak_point(hit_group)):
		return 0.0
	var relief: float = NPCBase.FLINCH_COOLDOWN_WEAK_POINT_RELIEF
	var weapon = p.get_active_weapon()
	if weapon != null and weapon.is_melee and p.has_attuned_cloak(TransformationCircle.Symbol.SALT):
		relief *= 2.0
	return relief


@rpc("any_peer", "call_remote", "reliable")
func _net_hit(dmg: float, hit_group: int, shooter_mult: float, relief: float, onyx: bool, alerts: bool) -> void :
	_ensure_pressure()
	if not is_host() or npc.dead():
		return
	var shooter: = multiplayer.get_remote_sender_id()
	_last_hitter = shooter
	if alerts:
		notice(shooter)
	var scaled: = dmg
	if uses_base_damage_multipliers:
		var host_mult: = player_damage_multiplier(Util.Player(), hit_group, false) if Util.Player() else 1.0
		scaled = dmg * shooter_mult / host_mult if host_mult > 0.0 else 0.0

		npc._flinch_damage_taken += (dmg - scaled) * npc.flinch_threshold_coefficients.get(hit_group, 1.0)
	npc._flinch_cooldown_internal = max(0.0, npc._flinch_cooldown_internal - relief)
	var cd_before: float = npc._flinch_cooldown_internal


	npc._mp_block_force_chase = not alerts
	npc._mp_stock_take_damage(scaled, hit_group, false)
	npc._mp_block_force_chase = false
	if onyx and npc._flinch_cooldown_internal > cd_before:
		npc._slow_flinch()
	if npc.dead():
		session().scene_rpc_to(shooter, self, "_net_kill_reward", [])

@rpc("authority", "call_remote", "reliable")
func _net_kill_reward() -> void :
	var p: = Util.Player()
	if p and p.has_item("accessory_ring_of_devouring"):
		var leech_amount = 5
		if p.has_equipment("head_birch_crown"):
			leech_amount = roundi(leech_amount * 1.15)
		p.heal(leech_amount)


func may_die() -> bool:


	return is_host() or allow_die or npc.dead()

func after_die(was_alive: bool, silent: bool) -> void :
	sync_boss_presentation()
	if not was_alive:
		return
	# Reinforcements use the stock empty-corpse response without entering a loot transaction.
	if npc.has_meta("coop_pressure_extra") and is_instance_valid(npc._loot_hitbox):
		Util.enable(npc._loot_hitbox)
	print("NpcNet %s: died (%s) host=%s" % [_tag(), npc._death_animation_selected, is_host()])
	if is_host() and online():
		_pressure_broadcast(self, "_net_die", [npc._death_animation_selected, silent, float(npc._health)])
		var board: Node = session().get_node_or_null("Scoreboard")
		if board != null and _last_hitter != 0:
			board.credit_kill(_last_hitter)

@rpc("authority", "call_remote", "reliable")
func _net_die(anim: String, silent: bool, final_health: float) -> void :
	if npc.dead():
		sync_boss_presentation()
		return
	npc._health = final_health
	npc._death_animation_selected = anim
	allow_die = true
	npc.die(silent)
	sync_boss_presentation()

func after_head_depleted(had_head: bool) -> void :
	if had_head and is_host() and online():
		_pressure_broadcast(self, "_net_head_pop")

@rpc("authority", "call_remote", "reliable")
func _net_head_pop() -> void :
	if not npc._head_popped:
		npc._on_head_health_depleted()



static func brooch_factor(p: Node) -> float:
	return 1.3 if p and p.has_equipment("accessory_spider_brooch") else 1.0


func on_ignite(duration: float, tick_damage: float) -> bool:
	if visual_ignite:
		return true
	if is_host() or not online():
		if online():
			_pressure_broadcast(self, "_net_ignite", [duration * brooch_factor(Util.Player()), tick_damage])
		return true
	session().host_rpc(self, "_net_req_ignite", [duration * brooch_factor(Util.Player()), tick_damage])
	return false

@rpc("any_peer", "call_remote", "reliable")
func _net_req_ignite(final_duration: float, tick_damage: float) -> void :
	if is_host() and not npc.dead():
		_last_hitter = multiplayer.get_remote_sender_id()
		npc.ignite(final_duration / brooch_factor(Util.Player()), tick_damage)

@rpc("authority", "call_remote", "reliable")
func _net_ignite(final_duration: float, tick_damage: float) -> void :
	if npc.dead():
		return
	visual_ignite = true
	npc.ignite(final_duration / brooch_factor(Util.Player()), tick_damage)
	visual_ignite = false

func on_corrode(duration: float) -> bool:
	if is_host() or not online():
		if online():
			_pressure_broadcast(self, "_net_corrode", [duration * brooch_factor(Util.Player())])
		return true
	session().host_rpc(self, "_net_req_corrode", [duration * brooch_factor(Util.Player())])
	return false

@rpc("any_peer", "call_remote", "reliable")
func _net_req_corrode(final_duration: float) -> void :
	if is_host():
		npc.corrode(final_duration / brooch_factor(Util.Player()))

@rpc("authority", "call_remote", "reliable")
func _net_corrode(final_duration: float) -> void :
	npc._mp_stock_corrode(final_duration / brooch_factor(Util.Player()))

func on_dissolve_blood_armor() -> bool:
	if is_host() or not online():
		if online():
			_pressure_broadcast(self, "_net_dissolve_blood_armor")
		return true
	session().host_rpc(self, "_net_req_dissolve_blood_armor")
	return false

@rpc("any_peer", "call_remote", "reliable")
func _net_req_dissolve_blood_armor() -> void :
	if is_host():
		npc.dissolve_blood_armor()

@rpc("authority", "call_remote", "reliable")
func _net_dissolve_blood_armor() -> void :
	npc._mp_stock_dissolve_blood_armor()


func on_throwable_flinch(forced: bool) -> bool:
	if is_host() or not online():
		return true
	var p: = Util.Player()
	session().host_rpc(self, "_net_throwable_flinch", [forced, p != null and p.has_equipment("accessory_onyx_amulet")])
	return false



@rpc("any_peer", "call_remote", "reliable")
func _net_throwable_flinch(forced: bool, onyx: bool) -> void :
	if is_host() and npc.flinch(forced) and onyx:
		npc._slow_flinch()



func _swap_corpse_loot_event() -> void :
	var corpse: LootCorpse = npc._loot_hitbox as LootCorpse if npc.has_loot else null
	if corpse == null or corpse.loot_event == null:
		return
	var old: EventLoot = corpse.loot_event
	var ev: = EventLootMP.new()
	ev.persist = false
	ev.npc = npc
	ev.net = self
	corpse.add_child(ev)
	corpse.loot_event = ev
	old.queue_free()

func loot_claim_needed() -> bool:
	return online()

func request_loot_claim(ev: Node) -> void :
	if is_host():
		if npc.is_looted() or (_loot_claimed_by != 0 and _loot_claimed_by != 1):
			Util.simple_message("NPC_NOTHING_ON_CORPSE")
			return
		_loot_claimed_by = 1
		_run_granted_loot(ev)
		return
	if not session().host_in_my_scene():
		Util.simple_message("NPC_NOTHING_ON_CORPSE")
		return
	session().host_rpc(self, "_req_loot")

@rpc("any_peer", "call_remote", "reliable")
func _req_loot() -> void :
	if not is_host():
		return
	var from: = multiplayer.get_remote_sender_id()
	var ok: bool = not npc.is_looted() and _loot_claimed_by == 0
	if ok:
		_loot_claimed_by = from
	print("NpcNet %s: loot claim by %d -> %s" % [_tag(), from, ok])
	_loot_result.rpc_id(from, ok)

@rpc("authority", "call_remote", "reliable")
func _loot_result(ok: bool) -> void :
	if not ok:
		Util.simple_message("NPC_NOTHING_ON_CORPSE")
		return
	_run_granted_loot((npc._loot_hitbox as LootCorpse).loot_event)

func _run_granted_loot(ev: Node) -> void :
	ev.run_granted()
	if not npc.is_looted():
		if is_host():
			_loot_claimed_by = 0
		else:
			session().host_rpc(self, "_release_loot")

@rpc("any_peer", "call_remote", "reliable")
func _release_loot() -> void :
	if is_host() and _loot_claimed_by == multiplayer.get_remote_sender_id():
		_loot_claimed_by = 0

func after_looted_once() -> void :
	print("NpcNet %s: corpse looted here" % _tag())
	if not online():
		return
	if is_host():
		_loot_claimed_by = 0
		_pressure_broadcast(self, "_net_looted")
	else:
		session().host_rpc(self, "_req_mark_looted")

@rpc("any_peer", "call_remote", "reliable")
func _req_mark_looted() -> void :
	if not is_host():
		return
	var from: = multiplayer.get_remote_sender_id()
	_mark_looted()
	_loot_claimed_by = 0
	for id in session().peers_in_scene():
		if id != from:
			_net_looted.rpc_id(id)

@rpc("authority", "call_remote", "reliable")
func _net_looted() -> void :
	_mark_looted()

func _mark_looted() -> void :
	npc._has_looted = true
	npc._looted_times_remaining = 0



func forward_sound(sounds: Array, volume: float, pitch: float, pitch_variation: float) -> void :
	if not online() or sounds.is_empty():
		return
	var paths: = PackedStringArray()
	for a in sounds:
		if a is AudioStream and a.resource_path != "":
			paths.append(a.resource_path)
	if not paths.is_empty():
		_pressure_broadcast(self, "_net_sound", [paths, volume, pitch, pitch_variation])

@rpc("authority", "call_remote", "unreliable")
func _net_sound(paths: PackedStringArray, volume: float, pitch: float, pitch_variation: float) -> void :
	var arr: Array[AudioStream] = []
	for path in paths:
		if not _sound_cache.has(path):
			_sound_cache[path] = load(path) if ResourceLoader.exists(path) else null
		if _sound_cache[path] != null:
			arr.append(_sound_cache[path])
	if not arr.is_empty():
		npc._mp_stock_emit_sound(arr, false, volume, pitch, pitch_variation)





var _spawn_count: = 0
var _spawned: Array = []

func host_spawn(kind: String, scene: PackedScene, data: Dictionary = {}) -> Node:
	if online() and not is_host():
		return null
	_spawn_count += 1
	var node_name: = "%s_%s%d" % [npc.name, kind, _spawn_count]
	var node: = _spawn_here(kind, scene.resource_path, node_name, npc.global_transform, data)
	if node != null:
		_spawned.append([kind, scene.resource_path, node_name, data, node])
	if online():
		_pressure_broadcast(self, "_net_spawn", [kind, scene.resource_path, node_name, npc.global_transform, data])
	return node

@rpc("authority", "call_remote", "reliable")
func _net_spawn(kind: String, scene_path: String, node_name: String, xform: Transform3D, data: Dictionary) -> void :
	_spawn_here(kind, scene_path, node_name, xform, data)

func _spawn_here(kind: String, scene_path: String, node_name: String, xform: Transform3D, data: Dictionary) -> Node:
	if Util.World() == null or Util.World().has_node(node_name):
		return null
	var node: Node = (load(scene_path) as PackedScene).instantiate()
	node.name = node_name
	Util.World().add_child(node)
	if node is Node3D:
		node.global_position = xform.origin
	npc.mp_setup_spawn(kind, node, data)
	return node



func _host_sync(delta: float) -> void :
	if not online():
		return
	_sync_accum += delta
	if _sync_accum < SYNC_INTERVAL:
		return
	_sync_accum = 0.0
	_pressure_broadcast(self, "_net_state", [npc.global_position, npc.global_rotation.y, String(npc.state_machine.get_current_node()), float(npc._health), target_peer])

@rpc("authority", "call_remote", "unreliable_ordered")
func _net_state(pos: Vector3, yaw: float, anim: String, health: float, target_id: int = 0) -> void :


	if npc.dead():
		return
	_net_pos = pos
	_net_yaw = yaw
	_net_anim = anim
	_apply_health(health)
	_set_target_from_host(target_id)
	if not _has_net_state:
		_has_net_state = true
		npc.global_position = pos
		npc.global_rotation.y = yaw



func sync_boss_presentation(activate: bool = false) -> bool:
	return BossPresentation.refresh(npc, activate)

func _apply_health(health: float) -> void :
	# An authored client animation can write unscaled HP after a valid packet.
	# Compare the live body so an unchanged host sample also repairs that write.
	if is_equal_approx(health, npc._health):
		sync_boss_presentation()
		return
	npc._health = health
	if not sync_boss_presentation() and npc.has_method("mp_on_health_synced"):
		npc.mp_on_health_synced()


func _set_target_from_host(id: int) -> void :
	if not is_inside_tree():
		return
	var prev: = target_peer
	target_peer = id
	if id == 0:
		target = null
	elif id == multiplayer.get_unique_id():
		target = Util.Player()
	else:
		target = session().get_remote_players().get(id)
	_update_detected(prev)

func _client_follow(delta: float) -> void :
	if not _has_net_state:
		return
	var t: = 1.0 - exp( - FOLLOW_RATE * delta)
	npc.global_position = npc.global_position.lerp(_net_pos, t)
	npc.global_rotation.y = lerp_angle(npc.global_rotation.y, _net_yaw, t)
	if _net_anim != "" and String(npc.state_machine.get_current_node()) != _net_anim:
		npc.state_machine.travel(_net_anim)
	npc._custom_handle_movement(delta)

func _on_peer_entered_scene(id: int) -> void :
	if not is_host() or not _pressure_peer_ready(id):
		return


	for rec in _spawned:
		var node: Node = rec[4]
		if is_instance_valid(node) and node.is_inside_tree() and not (node.has_method("dead") and node.dead()):
			_net_spawn.rpc_id(id, rec[0], rec[1], rec[2], (node as Node3D).global_transform if node is Node3D else npc.global_transform, rec[3])
	_net_snapshot.rpc_id(id, npc.global_position, npc.global_rotation.y, npc._head_popped, npc.dead(), npc._death_animation_selected, bool(npc.is_looted()), float(npc._health))
	_net_flags.rpc_id(id, _flags())

	for m in ["mp_snapshot_extra", "mp_snapshot_bar", "mp_snapshot_fight"]:
		if npc.has_method(m):
			npc.call(m, id)

@rpc("authority", "call_remote", "reliable")
func _net_snapshot(pos: Vector3, yaw: float, head_popped: bool, is_dead: bool, death_anim: String, looted: bool, health: float) -> void :
	if looted:
		_mark_looted()
	npc.global_position = pos
	npc.global_rotation.y = yaw
	_net_pos = pos
	_net_yaw = yaw
	_has_net_state = true
	_apply_health(health)
	if head_popped and not npc._head_popped:
		npc._on_head_health_depleted()
	if is_dead and not npc.dead():
		npc._death_animation_selected = death_anim
		allow_die = true
		npc.die(true, true)
	sync_boss_presentation()

# Additions do not exist on a loading/late endpoint until its pressure ACK.
# Keep the original RPC path for all author NPCs.
func _pressure_peer_ready(peer: int) -> bool:
	if not npc.has_meta("coop_pressure_extra"):return true
	var world=Util.World()
	var pressure=world.get_node_or_null("CoopEnemyPressure") if world!=null else null
	return pressure!=null and pressure.can_sync(peer,npc)

func _pressure_broadcast(node: Node, method: StringName, args: Array = []) -> void:
	if not npc.has_meta("coop_pressure_extra"):
		session().scene_rpc(node,method,args)
		return
	for peer in session().peers_in_scene():
		if _pressure_peer_ready(peer):session().scene_rpc_to(peer,node,method,args)

func _ensure_pressure() -> void:
	if not online() or not is_host():return
	var world=Util.World()
	var pressure=world.get_node_or_null("CoopEnemyPressure") if world!=null else null
	if pressure!=null:pressure.ensure(npc)

# Author stage resets are explicit events. Equal numeric maxima do not prove
# that a freshly assigned author body has already received the party factor.
func author_health_reset() -> void:
	if not online() or not is_host(): return
	_pressure_body_reset=true
	_ensure_pressure()
