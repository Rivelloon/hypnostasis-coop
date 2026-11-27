extends "res://scripts/mp/npc/masked_wrath_mp.gd"
## Hotel and library TriggerAreas call emit directly, outside NetWorldState's Event hooks.
const Readiness = preload("res://scripts/coop/world_readiness.gd")
const CoopSword = preload("res://scripts/mp/npc/holy_sword_coop.gd")
var _sword_serial := 0

func _on_animation_start(anim_name) -> void:
	if net == null or not net.online() or not String(anim_name).begins_with("attack"):
		super(anim_name)
		return
	# Replica animation graphs can revisit the same pose between snapshots.
	# Only an actual host windup may arm a hit window on either machine.
	if dead() or not net.is_host(): return
	net.session().scene_rpc(self, "_begin_wrath_attack", [String(anim_name), net.target_peer])
	_begin_wrath_attack(anim_name, net.target_peer)

@rpc("authority", "call_remote", "reliable")
func _begin_wrath_attack(move: String, peer: int) -> void:
	if dead(): return
	_attack_track_time = ATTACK_TRACK_TIME.get(move, 0.0)
	match move:
		"attack_summon":
			_attack_summon_cooldown = ATTACK_SUMMON_COOLDOWN
			_attack_ground_cooldown = maxf(_attack_ground_cooldown, ATTACK_GROUND_COOLDOWN * 0.5)
			_wrath_invoke()
			if net.is_host():
				var positions := [$HolySwordPosition, $HolySwordPosition2, $HolySwordPosition3]
				for i in positions.size():
					safe_timer(0.5 + i * 0.5, _summon_sword.bind(positions[i], peer))
		"attack_ground":
			_attack_ground_cooldown = ATTACK_GROUND_COOLDOWN
			_attack_summon_cooldown = maxf(_attack_summon_cooldown, ATTACK_SUMMON_COOLDOWN * 0.5)
			_wrath_invoke()
			if net.is_host(): safe_timer(1.0, _place_wrath_flames.bind(true))
		"attack_excalibur":
			_excalibur_cooldown = EXCALIBUR_COOLDOWN
			_should_turn_during_attack = true
			Util.play_sound(_sound_charge, global_position, 0, 0)
			safe_timer(0.5, func():
				particle_excalibur.show()
				particle_excalibur.emitting = true)
			safe_timer(2.0, func(): _should_turn_during_attack = false)
			var ailment = G.StatusEffect.BURNING if _is_stage_two else G.StatusEffect.MUTILATED
			var on_hit := func():
				Util.play_sound(_sounds_sword_hit.pick_random(), global_position, 0, 0)
				if randf() < 0.33: Util.Player().set_status_effect(ailment)
			_area_lunge_attack(hurt_area_excalibur, 2.2, 2.5, 25, 0.5, G.DamageType.SLASH, 3.0, on_hit)
			if net.is_host(): safe_timer(2.4, _place_wrath_flames.bind(false))
			safe_timer(4.2, func():
				particle_excalibur.emitting = false
				particle_excalibur.hide())
		_:
			super._on_animation_start(move)
			return
	_minimum_attack_interval = 0.2

func _wrath_invoke() -> void:
	sound_spellcast.play()
	spell.show()
	spell_anim_player.play("invoke")
	safe_timer(2.0, func(): spell.hide())

func _place_wrath_flames(ground: bool) -> void:
	var points := PackedVector3Array()
	if ground:
		for pit in Util.World().get_node("FlamePits").get_children():
			points.append(pit.global_position + Vector3(randf_range(-0.25, 0.25), 0, randf_range(-0.25, 0.25)))
	else:
		var forward: Vector3 = Util.get_forward(self)
		for i in range(1, 6): points.append(global_position + 3.0 * i * forward)
	var small: bool = ground and _is_stage_two
	net.session().scene_rpc(self, "_wrath_flames", [points, ground, small, false])
	_wrath_flames(points, ground, small, false)
	safe_timer(1.0, func():
		net.session().scene_rpc(self, "_wrath_flames", [points, ground, small, true])
		_wrath_flames(points, ground, small, true))

@rpc("authority", "call_remote", "reliable")
func _wrath_flames(points: PackedVector3Array, ground: bool, small: bool, burning: bool) -> void:
	var scene = _flame_pillar if burning else _flame_pillar_prespawn
	var life := 9.0 if ground else 3.0
	if not burning: life += 1.0
	for point in points:
		var pillar = scene.instantiate()
		if small: _shrink_flame_pillar(pillar, FLAME_PIT_RADIUS_MULT_STAGE_TWO)
		var world = Util.World()
		world.add_child(pillar)
		pillar.global_position = point
		Util.timer(world, life - 1.0, func():
			if Util.is_valid(pillar): pillar.emitting = false)
		Util.timer(world, life, func(): FS.safe_free(pillar))
		if burning: draw_fire_decal(point)

func hyper_attack() -> void:
	if net == null or not net.online():
		super()
	elif net.is_host():
		net.session().scene_rpc(self, "_wrath_hyper", [])
		_wrath_hyper()

@rpc("authority", "call_remote", "reliable")
func _wrath_hyper() -> void:
	super.hyper_attack()

func _summon_sword(marker: Node3D, peer: int) -> void:
	var body: Node3D = net.players().get(peer)
	if not is_instance_valid(body): return
	_sword_serial += 1
	var origin := marker.global_position
	var aim := body.global_position + Vector3.UP
	_receive_sword(_sword_serial, peer, origin, aim)
	net.session().scene_rpc(self, "_receive_sword", [_sword_serial, peer, origin, aim])

func _sword_name(serial: int) -> String:
	return "HolySword_%s_%d" % [String(Util.World().get_path_to(self)).sha256_text().left(16), serial]

@rpc("authority", "call_remote", "reliable")
func _receive_sword(serial: int, peer: int, origin: Vector3, aim: Vector3) -> void:
	var world = Util.World()
	var key := _sword_name(serial)
	if world.has_node(key): return
	var sword = _projectile_holy_sword.instantiate()
	sword.set_script(CoopSword)
	sword.name = key
	sword.caster = self
	sword.serial = serial
	sword.set_meta("mp_target_peer", peer)
	world.add_child(sword)
	sword.global_position = origin
	sword.face(aim - origin)

func launch_sword(serial: int, origin: Vector3, direction: Vector3) -> void:
	net.session().scene_rpc(self, "_release_sword", [serial, origin, direction])
	_release_sword(serial, origin, direction)

@rpc("authority", "call_remote", "reliable")
func _release_sword(serial: int, origin: Vector3, direction: Vector3) -> void:
	var sword = Util.World().get_node_or_null(_sword_name(serial))
	if is_instance_valid(sword): sword.release(origin, direction)

var _venue_pending := false
var _venue_failed := false
var _venue_nonce := ""
var _venue_seen := {}
var _venue_next_spawn := 0
var _venue_spawned := false
var _venue_deadline := 0
var _venue_was_online := false
var _venue_world: Node
func _ready():
	super()
	_venue_nonce = str(Time.get_ticks_usec()) + str(randi())
	_venue_was_online = net != null and net.online()
	_venue_world = get_parent()
	while _venue_world != null and not _venue_world is Scene: _venue_world = _venue_world.get_parent()
	add_to_group("CoopInventoryTransactions")
func is_busy() -> bool: return _venue_pending or _venue_failed
func requires_checkpoint() -> bool: return _venue_failed
func has_active_transactions() -> bool: return _venue_pending and not _venue_failed
func can_restore_checkpoint() -> bool: return _venue_failed or not _venue_pending
func _uses_spawn_trigger() -> bool:
	var world = Util.World()
	return world != null and world.scene_file_path.get_file().get_basename() in ["venue1_hotel", "venue1_hotel2", "venue1_library"]
func emit(command: String) -> void:
	if _venue_was_online and (net == null or not net.online() or bool(net.session().get("_host_lost"))): return
	if command != "spawn" or net == null or not net.online() or not _uses_spawn_trigger():
		super(command)
		return
	if _venue_pending or _venue_failed: return
	_venue_pending = true
	_venue_deadline = Time.get_ticks_msec() + 10000
	_venue_retry()
func _venue_retry() -> void:
	if not _venue_pending or _venue_failed: return
	if Time.get_ticks_msec() > _venue_deadline or not net.online():
		_venue_failed = true
		return
	var session = net.session()
	var world = Util.World()
	if Readiness.ready(session, world):
		var barrier = session.get_node("SceneBarrier")
		var epoch = barrier._epoch if net.is_host() else barrier._completed_epoch
		if net.is_host(): _venue_host_spawn(1, _venue_nonce, epoch, barrier._context)
		else: session.host_rpc(self, "_venue_request", [_venue_nonce, epoch, barrier._context])
	if _venue_pending: Util.timer(self, 0.5, _venue_retry)
@rpc("any_peer", "call_remote", "reliable")
func _venue_request(nonce: String, epoch: int, context: String) -> void:
	if net.is_host(): _venue_host_spawn(multiplayer.get_remote_sender_id(), nonce, epoch, context)
func _venue_host_spawn(peer: int, nonce: String, epoch: int, context: String) -> void:
	var session = net.session()
	var world = Util.World()
	if not _uses_spawn_trigger() or world != _venue_world or not world.is_ancestor_of(self) or not Readiness.ready(session, world): return
	var barrier = session.get_node("SceneBarrier")
	if epoch != barrier._epoch or context != barrier._context: return
	if peer != 1 and peer not in session.peers_in_scene(): return
	var receipt = str(peer) + "|" + nonce
	if not _venue_seen.has(receipt):
		var p = Util.Player() if peer == 1 else session.get_remote_players().get(peer)
		var trigger = world.get_node_or_null("NPCs/Normal/TriggerArea")
		if p == null or trigger == null or trigger.target != self or trigger.emit_output_entered != "spawn": return
		# Remote avatars live under MPSession. Their scene was checked above.
		if peer == 1 and (not world.is_ancestor_of(p) or p._dead): return
		if peer != 1 and (not p.is_inside_tree() or p.is_dead()): return
		var nearby := false
		for child in trigger.get_children():
			if child is CollisionShape3D and child.shape is BoxShape3D:
				var offset = child.to_local(p.global_position).abs()
				var half = child.shape.size * 0.5 + Vector3(3, 3, 3)
				if offset.x <= half.x and offset.y <= half.y and offset.z <= half.z: nearby = true
		if not nearby: return
		_venue_seen[receipt] = true
		var allowed = not _venue_spawned if trigger.oneshot else Time.get_ticks_msec() >= _venue_next_spawn
		if allowed:
			_venue_spawned = true
			_venue_next_spawn = Time.get_ticks_msec() + int(trigger.cooldown * 1000)
			# The original MP teleport chooses the engaged player's nearest mirror.
			if net.target == null:
				net.target = p
				net.target_peer = peer
			super.emit("spawn")
	if peer == 1: _venue_applied(nonce)
	else: session.scene_rpc_to(peer, self, "_venue_applied", [nonce])
@rpc("authority", "call_remote", "reliable")
func _venue_applied(nonce: String) -> void:
	if nonce == _venue_nonce:
		_venue_pending = false
		_venue_nonce = str(Time.get_ticks_usec()) + str(randi())
