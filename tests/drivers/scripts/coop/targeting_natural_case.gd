extends "res://scripts/coop/targeting_case.gd"

var failures: Array[String] = []
var snapshots := {}

func check(condition: bool, label_: String) -> void:
	if not condition:
		failures.append(label_)
		print("NATURAL_FAIL ", label_)

@rpc("authority", "call_local", "reliable")
func inspect_local(key: String, path: String) -> void:
	var actor = Util.World().get_node_or_null(path)
	var player = Util.Player()
	var snapshot := {}
	if is_instance_valid(actor):
		var net = actor.get_node_or_null("NpcNet")
		snapshot = {
			"player_hp": player.get_health(), "bleeding": player.get("_is_bleeding"), "hp": actor.get("_health"), "burn": actor.get("_ignited"),
			"target": net.target_peer if net else 0, "sleep": actor.sleep,
			"haunted": actor.get("_haunted"), "model": actor._model.visible if actor.get("_model") else null,
			"physics": actor.is_physics_processing(), "processing": actor.can_process(), "distance": actor.global_position.distance_to(player.global_position),
			"reports": actor.get("_reports"), "busy": [actor.get("_contact_triggered"), actor.get("_mask_sequence_started"), actor.get("_peace_dialogue_active"), actor.get("_mask_removed")], "paused": get_tree().paused,
			"detected": player._detected_enemies.has(actor.get_instance_id()), "sanity": player.get_sanity()
		}
	print("NATURAL_LOCAL ", JSON.stringify([key, snapshot]))
	if multiplayer.is_server():
		snapshots[1] = snapshot
	else:
		return_sample.rpc_id(1, key, snapshot)

var sample_key := ""

@rpc("any_peer", "call_remote", "reliable")
func return_sample(key: String, snapshot: Dictionary) -> void:
	if key == sample_key:
		snapshots[multiplayer.get_remote_sender_id()] = snapshot

func sample(key: String, actor: Node) -> Dictionary:
	sample_key = key
	snapshots.clear()
	inspect_local.rpc(key, str(Util.World().get_path_to(actor)))
	var complete = await until(func(): return snapshots.size() == roster.size(), 2)
	check(complete, key + "/endpoints")
	return snapshots.duplicate(true)

func selection(key: String, dt: float, expected: int) -> void:
	await step(key, dt, expected)
	for peer in roster:
		var value = remote_reply.get(peer, [])
		var wanted = 0 if expected == 0 else roster[expected - 1]
		check(value.size() == 4 and value[0] == wanted and value[1] == (wanted != 0) and value[2] == (peer == wanted), key + "/" + str(role_id(peer)))

func sight_trials() -> void:
	for side in 2:
		if not await fresh("dysmorphia"):
			check(false, "missing Dysmorphia")
			return
		var positions = [Vector3(-35,0,-6), Vector3(35,0,-6)]
		positions[side] = Vector3(0,0,2.5)
		place_wall.rpc(Vector3(0,2,1.25))
		await set_positions(positions)
		await selection("dys_wall_"+str(side), .1, 0)
		place_wall.rpc(Vector3(0,2,70))
		await delay(.2)
		await selection("dys_visible_"+str(side), .1, side+1)
		place_wall.rpc(Vector3(0,2,1.25))
		await delay(.15)
		await selection("dys_memory_end_"+str(side), specimen.los_lost_duration_cap+.1, 0)
	if not await fresh("dysmorphia"):
		check(false,"missing two-candidate Dysmorphia")
		return
	place_wall.rpc(Vector3(0,2,1.25))
	await set_positions([Vector3(-3,0,4), Vector3(0,0,2.5)])
	await selection("dys_only_host_visible", .1, 1)
	await set_positions([Vector3(0,0,2.5), Vector3(-4,0,4)])
	await selection("dys_only_guest_after_memory", specimen.los_lost_duration_cap+.1, 2)

@rpc("authority","call_local","reliable")
func natural_burn_clock() -> void:
	# Keep the native render/process clock that owns burn ticks, with movement isolated.
	specimen.process_mode = Node.PROCESS_MODE_INHERIT
	specimen.set_process(true)
	specimen.set_physics_process(false)

@rpc("authority","call_local","reliable")
func dragon_breath_effect() -> void:
	var item = Items.item_table["weapon_pump_shotgun"].duplicate()
	var gun = Util.Player().get_weapon(item.unique_name)
	item.loaded_ammo_type = G.AmmoType.AMMO_DRAGON_BREATH
	gun.set_item_data(item)
	# Isolate the elemental effect from the pellet's separate direct-hit alert.
	gun._record_ammo_hit(specimen, 6.0)
	gun._flush_ammo_hit_effects()
	print("NATURAL_DRAGON_BREATH ", JSON.stringify([gun.name, gun.get_loaded_ammo_type(), specimen._ignited]))

func burn_trials() -> void:
	for side in 2:
		if not await fresh():
			check(false,"missing burn specimen")
			return
		await set_positions([Vector3(-5,0,-9),Vector3(6,0,-10)])
		natural_burn_clock.rpc()
		await delay(.2)
		await selection("burn_unseen_"+str(side),.1,0)
		var initial: float = specimen._health
		if side == 0:
			dragon_breath_effect()
		else:
			dragon_breath_effect.rpc_id(guest)
		var lit = await until(func(): return specimen._ignited and specimen._health < initial, 5)
		check(lit, "dragon breath ignites and ticks " + str(side))
		if not lit:
			continue
		var first: float = specimen._health
		var again = await until(func(): return specimen._health < first, 4)
		check(again,"second burn tick "+str(side))
		await selection("burn_hidden_after_ticks_"+str(side), .12, 0)
		var both = await sample("burn_hp_"+str(side),specimen)
		if both.has(1) and both.has(guest):
			print("NATURAL_BURN ",JSON.stringify([side+1,initial,first,specimen._health,both[guest].get("hp"),specimen._force_chase_duration]))
			check(both[guest].get("hp")==both[1].get("hp") and both[guest].get("burn")==true,"replicated burn "+str(side))
		await stimulus(roster[side],"hit")
		await selection("direct_hit_still_alerts_"+str(side),.1,side+1)

@rpc("authority","call_local","reliable")
func sanity(value: int) -> void:
	Util.Player().set_sanity(value)

func sleep_trials() -> void:
	remove_subjects.rpc()
	var jester = target_for("masked_jester")
	check(is_instance_valid(jester), "native Abyss Jester")
	if not is_instance_valid(jester):
		return
	sanity.rpc(100)
	await set_positions([Vector3(-22,0,-17),Vector3(22,0,-17)])
	await delay(1.0)
	for side in 2:
		if side == 0:
			sanity(0)
		else:
			sanity.rpc_id(guest,0)
		var woke = await until(func(): return jester._haunted == roster[side] and not jester.sleep, 8)
		await delay(.55)
		var active = await sample("jester_awake_"+str(side), jester)
		check(woke,"native haunt starts "+str(side))
		for row in active.values():
			check(row.get("haunted")==roster[side] and row.get("sleep")==false,"awake replica "+str(side))
		sanity.rpc(100)
		var slept = await until(func(): return jester._haunted == 0 and jester.sleep, 8)
		await delay(.6)
		var ended = await sample("jester_slept_"+str(side),jester)
		check(slept,"native haunt ends "+str(side))
		for row in ended.values():
			check(row.get("haunted")==0 and row.get("sleep")==true and row.get("detected")==false and row.get("model")==false,"sleep cleanup "+str(side))

func cover_trials() -> void:
	for side in 2:
		if not await fresh():
			check(false,"missing cover specimen")
			return
		var points = [Vector3(0,0,3),Vector3(8,0,-10)]
		if side==1: points.reverse()
		await set_positions(points)
		await selection("cover_acquire_"+str(side),.1,side+1)
		place_wall.rpc(Vector3(0,2,1.5))
		points[1-side] = Vector3(4,0,6)
		await set_positions(points)
		var cap: float = specimen.los_lost_duration_cap
		await selection("cover_just_before_expiry_"+str(side),cap-.1,side+1)
		await selection("cover_just_after_expiry_"+str(side),.11,2-side)
		place_wall.rpc(Vector3(0,2,70))
		await delay(.2)
		await selection("cover_reappears_"+str(side),.8,side+1)
		place_wall.rpc(Vector3(0,2,1.5))
		points[1-side] = Vector3(2.2,0,1.6)
		await set_positions(points)
		await selection("cover_visible_closer_"+str(side),.05,2-side)

@rpc("authority","call_local","reliable")
func conclude(ok: bool) -> void:
	if ok: print("NATURAL_ASSERTIONS_PASSED")
	else: print("NATURAL_ASSERTIONS_FAILED")
	completed()

@rpc("authority","call_local","reliable")
func fire_round() -> void:
	var player = Util.Player()
	var item = Items.item_table["weapon_pump_shotgun"].duplicate()
	item.loaded_ammo_type = G.AmmoType.AMMO_DRAGON_BREATH
	item.clip_size = 2
	player.equip_weapon(2,item,false)
	player._switch_weapon(2)
	await until(func(): return player.weapon == player.get_weapon(item.unique_name) and not player.animation.is_playing(), 4)
	await delay(.35)
	var gun = player.weapon
	if not gun or gun.get_loaded_ammo_type() != item.loaded_ammo_type:
		print("NATURAL_SHOT_SETUP failed equip")
		return
	var available = await until(func(): return gun._fire_cooldown <= 0.0 and not gun.is_reloading(),3)
	if not available:
		print("NATURAL_SHOT_SETUP draw cooldown ",gun._fire_cooldown)
		return
	var before: int = gun.clip1()
	for shape in specimen.find_children("*","CollisionShape3D",true,false):
		if shape.disabled or not shape.get_parent() is StaticBody3D or shape.shape == null:
			continue
		var point = shape.to_global(shape.shape.get_debug_mesh().get_aabb().get_center())
		var dir = player.raycast.global_position.direction_to(point)
		player.eye.global_rotation.y = atan2(-dir.x,-dir.z)
		player.cam.rotation.x = asin(clampf(dir.y,-1,1))
		player.eye.force_update_transform()
		player.cam.force_update_transform()
		player.raycast.force_update_transform()
		var hit = Util.trace_line(player.raycast.global_position, -player.cam.global_transform.basis.z, player.get_world_3d().direct_space_state, 50, 4101)
		if not hit.hit or not specimen.is_ancestor_of(hit.collider):
			continue
		player.raycast.force_raycast_update()
		print("NATURAL_TRIGGER ",JSON.stringify([gun.clip1(),gun._fire_cooldown,is_instance_valid(gun._hud),str(player.raycast.get_collider())]))
		gun.fire1(player.raycast,false)
		await delay(.4)
		print("NATURAL_SHOT ",JSON.stringify([gun.name,before,gun.clip1(),str(hit.collider.name),specimen._ignited]))
		return
	print("NATURAL_SHOT_SETUP no authored hitbox on ray")

func field_study() -> void:
	for side in 2:
		if not await fresh():
			check(false,"missing live fire specimen")
			return
		natural_burn_clock.rpc()
		var points = [Vector3(0,0,-6),Vector3(6,0,-9)]
		if side == 1: points.reverse()
		await set_positions(points)
		if side == 0: fire_round()
		else: fire_round.rpc_id(guest)
		var ignited = await until(func(): return specimen._ignited, 8)
		print("NATURAL_LIVE_FIRE ",JSON.stringify([side+1,ignited,specimen._health]))
		check(ignited, "actual dragon-breath shot "+str(side))
		if ignited:
			var hp: float = specimen._health
			check(await until(func():return specimen._health<hp,3),"actual shot causes burn damage "+str(side))
			await selection("live_shooter_after_tick_"+str(side),.1,side+1)

	if not await fresh():
		check(false,"missing navigation specimen")
		return
	await set_positions([Vector3(0,0,3),Vector3(-6,0,7)])
	await selection("nav_before_cover",.1,1)
	place_wall.rpc(Vector3(0,2,1.5))
	await set_positions([Vector3(0,0,4.5),Vector3(-6,0,7)])
	await selection("nav_remembers_host",.35,1)
	var net = specimen.get_node("NpcNet")
	net._host_move(.016)
	var goal: Vector3 = specimen.nav_agent.target_position
	print("NATURAL_COVER_NAV ",JSON.stringify([str(goal),str(Util.Player().global_position),goal.distance_to(Util.Player().global_position),net.has_los()]))

	if not await fresh():
		check(false,"missing melee specimen")
		return
	natural_burn_clock.rpc()
	await set_positions([Vector3(0,0,1.1),Vector3(-6,0,7)])
	await selection("melee_before_cover",.1,1)
	var melee = specimen.get_node("NpcNet")
	for blocked in [false,true]:
		if blocked: place_wall.rpc(Vector3(0,2,.55))
		await delay(.18)
		var hp: float = Util.Player().get_health()
		var range_ok = specimen._can_melee_attack()
		var visible = melee.has_los()
		melee.melee_attack(.12,3,1.0,G.DamageType.BLUNT,0,-1,func():pass)
		await delay(.55)
		print("NATURAL_COVER_MELEE ",JSON.stringify([blocked,visible,range_ok,hp,Util.Player().get_health(),specimen.melee_attack_range]))
		check(visible!=blocked, "solid wall controls melee line of sight")

func ghoul_wall_trials() -> void:
	for victim in roster:
		if victim != roster.front():
			release_positions.rpc()
			if not await restore_branch():
				check(false, "restore identical checkpoint before swapping roles")
				return
			build_stage.rpc()
			await delay(.3)
		for blocked in [true, false]:
			if not await fresh("ghoul"):
				check(false, "missing Ghoul")
				return
			natural_burn_clock.rpc()
			var stations = [Vector3(0,0,1.1), Vector3(-6,0,7)]
			if victim != 1:
				stations.reverse()
			await set_positions(stations)
			var label_ = "ghoul_swing_%d_%s" % [role_id(victim), "wall" if blocked else "open"]
			await selection(label_ + "_acquire", .1, role_id(victim))
			var initial = await sample(label_ + "_before", specimen)
			var net = specimen.get_node("NpcNet")
			check(net.has_los(), label_ + " initial clear sight")
			# Use Ghoul's original single-swing animation event and its own hit delay/damage.
			specimen._on_animation_start("attack_weapon1")
			check(net._attack_target_peer == victim and net._attack_target_remaining > 0, label_ + " windup")
			if blocked:
				place_wall.rpc(Vector3(0,2,.55))
			await delay(.15)
			var clear: bool = net.has_los()
			var in_range: bool = specimen._can_melee_attack()
			check(clear != blocked and in_range, label_ + " geometry")
			await delay(.65)
			var final = await sample(label_ + "_after", specimen)
			for peer in roster:
				if not initial.has(peer) or not final.has(peer):
					check(false, label_ + " missing endpoint")
					continue
				var start_hp: float = initial[peer].player_hp
				var end_hp: float = final[peer].player_hp
				check(end_hp < start_hp if peer == victim and not blocked else end_hp == start_hp, label_ + " health")
				check(final[peer].target == victim, label_ + " target")
				print("GHOUL_WALL ", JSON.stringify([role_id(victim), blocked, role_id(peer), start_hp, end_hp, clear, in_range, role_id(final[peer].target)]))

func run() -> void:
	assign_roster()
	if not await restore_branch():
		conclude.rpc(false)
		return
	build_stage.rpc()
	await delay(.3)
	if suite == "ghoul-wall":
		await ghoul_wall_trials()
		release_positions.rpc()
		print("NATURAL_SUMMARY ", JSON.stringify(failures))
		conclude.rpc(failures.is_empty())
		return
	if suite == "natural-field":
		await field_study()
		release_positions.rpc()
		print("NATURAL_SUMMARY ",JSON.stringify(failures))
		conclude.rpc(failures.is_empty())
		return
	await sight_trials()
	await burn_trials()
	await cover_trials()
	await sleep_trials()
	release_positions.rpc()
	print("NATURAL_SUMMARY ", JSON.stringify(failures))
	conclude.rpc(failures.is_empty())
