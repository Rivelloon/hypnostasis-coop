extends "res://scripts/coop/targeting_natural_case.gd"

# Native animation event hit times in seconds. "*" uses the original actor's attack states.
const MOVES := {
	"addiction": {"attack1": [0.6], "attack2": [0.6,0.93]},
	"alcoholic": {"attack_fist1": [0.7], "attack_fist2": [0.6,0.8]},
	"bound": {"*": [0.75]},
	"butcher": {"attack_weapon": [0.6], "attack_weapon2": [0.6], "attack_weapon3": [0.87], "attack_weapon4": [0.87]},
	"creation": {"abnormal_attack1": [0.6], "abnormal_attack2": [0.52,0.75]},
	"cultist": {"attack_melee1": [0.7], "attack_melee2": [0.7], "attack_melee3": [0.7,1.4]},
	"cure": {"attack1": [0.82], "attack_multiple": [0.82,1.64,2.93]},
	"despair": {"attack1": [0.8], "attack2": [0.8], "attack3": [0.6]},
	"despair_shadow": {"attack2": [0.8], "attack3": [0.6]},
	"driller": {"*": [0.3,0.35,0.4,0.45]},
	"duality": {"attack_weapon1": [0.42], "attack_weapon2": [0.5]},
	"folded": {"*": [0.5]},
	"ghoul_female": {"attack_female1": [0.4], "attack_female2": [0.4]},
	"grinder": {"*": [0.3,0.35,0.4,0.45]},
	"hatred": {"attack1": [0.73], "attack_wide": [0.73]},
	"infested": {"attack_fist": [0.5], "attack_weapon1": [0.5], "attack_weapon3": [0.5], "attack_weapon5": [0.5], "attack_weapon6": [0.5], "attack_weapon2": [0.4,1], "attack_weapon4": [0.4,0.7], "attack_twisted1": [0.87], "attack_twisted2": [0.6,1.4], "attack_twisted3": [0.8,0.95,1.1]},
	"leech": {"*": [0.3]},
	"mishap": {"*": [0.5]},
	"paranoia": {"attack1": [0.65,1,1.35], "attack2": [0.63,1.07], "attack3": [0.74,1.23,1.6]},
	"psilocybin": {"*": [0.5]},
	"rotten": {"*": [0.8]},
	"rupture": {"attack_melee1": [0.6], "attack_melee2": [0.6]},
	"schizo": {"*": [0.3,0.35]},
	"teddy": {"*": [0.5]},
	"victim": {"*": [0.75]},
	"writhe": {"*": [0.7], "attack3": [1.2]},
	"abomination": {"attack1": [0.76], "attack2": [0.76], "attack3": [0.69,1.43], "attack_after_run": [0.58]},
	"vicar": {"attack_melee1": [0.7], "attack_melee2": [0.7], "attack_melee3": [0.7,1.4]},
	"surgeon": {"attack1": [0.5], "attack2": [0.5], "attack_heavy1": [1], "attack_heavy2": [1]},
	"butcher_rabbit": {"attack_chainsaw1": [0.6], "attack_chainsaw2": [0.6], "attack_chainsaw3": [0.6]},
	"butcher_bear": {"attack_weapon": [0.6], "attack_weapon2": [0.6], "attack_weapon3": [0.87], "attack_weapon4": [0.87]},
	"butcher_frog": {"attack_tongue1": [0.9], "attack_tongue2": [0.9]},
}

@rpc("authority", "call_local", "reliable")
func reset_vitals() -> void:
	var player = Util.Player()
	for status in G.StatusEffect.values():
		if player.has_status_effect(status):
			player.set_status_effect(status, false)
	player.set_health(player.MAX_HEALTH)

func moves_for(id: String) -> Dictionary:
	var moves: Dictionary = MOVES[id].duplicate(true)
	var native_states := []
	for property in specimen.anim_tree.tree_root.get_property_list():
		var path := String(property.name)
		if path.begins_with("states/") and path.ends_with("/node"):
			var state := path.get_slice("/", 1)
			if "attack" in state:
				native_states.append(state)
	print("WALL_STATES ", JSON.stringify([id, native_states]))
	if moves.has("*"):
		var times = moves["*"]
		moves.erase("*")
		for state in native_states:
			if not moves.has(state):
				moves[state] = times
	return moves

@rpc("authority", "call_local", "reliable")
func position_screen(pose: Transform3D) -> void:
	sight_wall.get_child(0).shape.size = Vector3(4.2, 8, .04)
	sight_wall.global_transform = pose
	sight_wall.force_update_transform()

@rpc("authority", "call_local", "reliable")
func isolate_contact() -> void:
	var player = Util.Player()
	player.add_collision_exception_with(sight_wall)
	specimen.add_collision_exception_with(sight_wall)
	player.set_physics_process(false)

@rpc("authority", "call_local", "reliable")
func release_contact() -> void:
	var player = Util.Player()
	player.set_physics_process(true)
	player.remove_collision_exception_with(sight_wall)

func check_impact(key: String, i: int, blocked: bool) -> void:
	var net = specimen.get_node("NpcNet")
	check(net.has_los() != blocked and specimen._can_melee_attack(), key + "/geometry/" + str(i))

func move_wall(blocked: bool) -> void:
	if not blocked:
		place_wall.rpc(Vector3(0, 2, 70))
		return
	var net = specimen.get_node("NpcNet")
	var eye := specimen.global_position + Vector3.UP * 1.5
	var chest: Vector3 = net.target.global_position + Vector3.UP
	var direction := eye.direction_to(chest)
	var up := Vector3.RIGHT if absf(direction.dot(Vector3.UP)) > .95 else Vector3.UP
	var basis := Basis.looking_at(direction, up)
	position_screen.rpc(Transform3D(basis, eye.lerp(chest, .5)))

func swing(id: String, move: String, times: Array, victim: int, phase: int) -> void:
	var key := "%s/%s/%d/%d" % [id, move, role_id(victim), phase]
	var net = specimen.get_node("NpcNet")
	move_wall(false)
	reset_vitals.rpc()
	await delay(.12)
	net._host_sync(.15)
	await delay(.06)
	var before = await sample(key + "/before", specimen)
	check(before.size() == 2 and net.has_los(), key + "/windup")
	specimen.set_meta("wall_case", key)
	# Re-arm the stationary specimen between independent animation starts.
	specimen._minimum_attack_interval = -1.0
	for i in times.size():
		specimen.safe_timer(times[i], check_impact.bind(key, i, (i + phase) % 2 == 0))
	specimen._on_animation_start(move)
	for i in times.size():
		var toggle_at := float(times[0]) * .45 if i == 0 else (float(times[i-1]) + float(times[i])) * .5
		specimen.safe_timer(toggle_at, move_wall.bind((i + phase) % 2 == 0))
	await delay(float(times.back()) + .25)
	var after = await sample(key + "/after", specimen)
	for peer in roster:
		if not before.has(peer) or not after.has(peer):
			check(false, key + "/missing peer")
			continue
		var start: float = before[peer].player_hp
		var end: float = after[peer].player_hp
		var should_hit: bool = peer == victim and (times.size() > 1 or phase == 1)
		check(end < start if should_hit else is_equal_approx(start, end), key + "/hp/" + str(role_id(peer)))
		check(after[peer].target == victim, key + "/replicated target")
		print("WALL_HEALTH ", JSON.stringify([key, role_id(peer), start, end, role_id(after[peer].target)]))
	specimen.remove_meta("wall_case")

func requested_move() -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--wall-move="):
			return arg.get_slice("=", 1)
	return ""

func measure(id: String, victim: int) -> void:
	if not await fresh(id):
		check(false, id + "/spawn")
		return
	natural_burn_clock.rpc()
	isolate_contact.rpc()
	var active := Vector3(0, 0, 1.1)
	if id == "leech":
		active = specimen.get_node("NpcNet")._from() - ORIGIN + Vector3(0, -.05, .23)
	if id == "bound":
		active = specimen.attack_start_pos.global_position - ORIGIN - Vector3.UP + Vector3(0, 0, .25)
	var points := [Vector3(-32, 0, -20), Vector3(32, 0, -20)]
	points[role_id(victim)-1] = active
	await set_positions(points, .4)
	if id == "psilocybin" and specimen.friendly:
		await stimulus(victim, "provoke")
	var net = specimen.get_node("NpcNet")
	net.notice(victim)
	await step(id + "/acquire", .08, role_id(victim))
	if net.target_peer != victim:
		check(false, id + "/target/" + str(role_id(victim)))
		release_contact.rpc()
		return
	var moves := moves_for(id)
	check(not moves.is_empty(), id + "/moves")
	for move in moves:
		if not requested_move().is_empty() and requested_move() != move:
			continue
		for phase in 2:
			await swing(id, move, moves[move], victim, phase)
	release_contact.rpc()

func run() -> void:
	assign_roster()
	if not await restore_branch():
		conclude.rpc(false)
		return
	build_stage.rpc()
	await delay(.3)
	for id in jobs:
		for victim in roster:
			await measure(id, victim)
	release_positions.rpc()
	print("NATURAL_SUMMARY ", JSON.stringify(failures))
	conclude.rpc(failures.is_empty())
