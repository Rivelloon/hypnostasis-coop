extends "res://scripts/coop/boss_pursuit_survey.gd"

const SCENE := "res://scenes/sulfur_pit/sulfur_pit2.tscn"
var tag := ""
var last_peer := -1

func _ready() -> void:
	players = 4
	started = Time.get_ticks_msec()
	if "--vicar-swap" not in OS.get_cmdline_user_args(): set_process(false)

func trace_choice() -> void:
	var rows := {}
	var net = actor.net
	var forward: Vector3 = Util.get_forward(actor) * (1 if actor.angle_radius_flip else -1)
	for id in net.players():
		var p = net.players()[id]
		var delta_pos: Vector3 = p.global_position - actor.global_position
		var senses: Vector3 = net._senses(p)
		var space = actor.get_world_3d().direct_space_state
		var ray = PhysicsRayQueryParameters3D.create(actor.global_position+Vector3.UP*1.5,p.global_position+Vector3.UP,1)
		rows[id] = [snappedf(delta_pos.length(),0.01),snappedf(forward.slide(Vector3.UP).normalized().dot(delta_pos.slide(Vector3.UP).normalized()),0.01),space.intersect_ray(ray).is_empty(),str(senses),net._aware.has(id)]
	print("VICAR_TRACE ",tag," ",last_peer," -> ",net.target_peer," ",actor.state_machine.get_current_node()," lock=",net._attack_target_peer," remaining=",net._attack_target_remaining," ",JSON.stringify(rows))

func _physics_process(delta: float) -> void:
	super(delta)
	if tag != "" and multiplayer.is_server() and is_instance_valid(actor) and last_peer != actor.net.target_peer:
		trace_choice()
		last_peer = actor.net.target_peer

func floor_point(point: Vector3) -> Variant:
	var ray := PhysicsRayQueryParameters3D.create(point+Vector3.UP*1.5,point-Vector3.UP*2,1)
	var hit: Dictionary = actor.get_world_3d().direct_space_state.intersect_ray(ray)
	if hit.is_empty() or hit.normal.y < 0.7: return null
	return hit.position+Vector3.UP*0.06

func lane(origin: Vector3) -> Array:
	for i in 16:
		var axis := Vector3.FORWARD.rotated(Vector3.UP,i*TAU/16)
		var points := []
		for distance in [2.0,6.0,9.0,11.0]:
			var p = floor_point(origin + axis * distance)
			if p == null: break
			var ray := PhysicsRayQueryParameters3D.create(origin+Vector3.UP*1.5,p+Vector3.UP,1)
			if not actor.get_world_3d().direct_space_state.intersect_ray(ray).is_empty(): break
			points.append(p)
		if points.size()==4: return points
	return []

func run() -> void:
	roster = [1] + Array(multiplayer.get_peers())
	if not check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL),"new four-person campaign"): finish(false); return
	if not check(await until(func():return ready(TUTORIAL),75),"initial checkpoint"): finish(false); return
	_fixture_entry.rpc(SCENE)
	if not check(await until(func():return ready(SCENE),75),"all four in original Vicar map"): finish(false); return
	if not check(await until(func():return session().get_node("SharedItems").ready_for_checkpoint(),20),"checkpoint ready"): finish(false); return
	if not await save_group(2): finish(false); return
	var boss: Node3D
	for n in get_tree().get_nodes_in_group(Bosses.GROUP):
		if Util.World().is_ancestor_of(n.npc) and Bosses.kind(n.npc)=="vicar": boss=n.npc; break
	if not check(boss != null,"original Vicar"): finish(false); return
	stage.rpc(str(Util.World().get_path_to(boss)))
	var origin := boss.global_position
	var guest: int = roster.back()
	tag = "previous layout"
	place_party(guest,origin)
	await delay(7)
	trace_choice()
	var points := lane(origin)
	if not check(points.size()==4,"four unobstructed stations"): finish(false); return
	for lead in [guest,1,guest]:
		tag = "near="+str(lead)
		actor.set_physics_process(false)
		actor.global_position = origin
		var heading: Vector3 = points[0] - origin
		actor.global_rotation.y = atan2(heading.x,heading.z) + (0.0 if actor.angle_radius_flip else PI)
		for i in roster.size():
			var id: int = roster[i]
			var slot := 0 if id == lead else (1 if id in [1,guest] else i+1)
			stand.rpc_id(id,points[slot])
		await delay(0.7)
		trace_choice()
		watch.rpc(lead)
		actor.set_physics_process(true)
		if not check(await until(func():return actor.net.target_peer==lead,4),"near participant selected"): finish(false); return
		var seen := false
		for i in 10:
			await delay(0.5)
			seen = await observe_party()
			if seen: break
		print("VICAR_ENDPOINTS ",tag," ",reports)
		if not check(seen,"all four observed attack on near participant"): finish(false); return
	await shield_and_scream()
	finish(not failed)

@rpc("authority","call_local","reliable")
func phase_read(id: int) -> void:
	var row := {"dead":actor.dead(),"shield":float(actor._get_shield_alpha()),"scream":actor._scream_attack_cooldown,"hp":actor._health}
	if multiplayer.is_server(): reports[1] = row
	else: report.rpc_id(1,id,row)

func phase_sample(label: String) -> bool:
	sample_id += 1
	reports.clear()
	phase_read.rpc(sample_id)
	if not check(await until(func():return reports.size()==4,4),"four phase observations"): return false
	print("VICAR_PHASE ",label," ",reports)
	return true

func shield_and_scream() -> void:
	if not check(is_instance_valid(actor.afflicted),"original afflicted linked"): return
	# Isolate the phase callbacks from random melee chains after the swap.
	actor._health = floori(actor.max_health*0.5)
	if not check(await until(func():return actor._minimum_attack_interval<=0,3),"windup available"): return
	actor._on_animation_start("attack_alchemy")
	if not check(actor._scream_attack_cooldown>0,"low-health alchemy selected scream"): return
	await delay(2)
	if not await phase_sample("scream"): return
	check(reports.values().all(func(row):return row.scream>0),"scream on all four")
	if not check(await until(func():return actor._get_shield_alpha()>0.1,16),"closed shield"): return
	var hp: float = actor._health
	actor.take_damage(10,1,true)
	check(actor._health==hp,"shield blocks ordinary hit")
	if not check(await until(func():return actor._get_shield_alpha()<=0.1,32),"shield vulnerable again"): return
	actor.take_damage(ceili(actor._health)+100,1,true)
	await delay(1)
	if not await phase_sample("death"): return
	check(reports.values().all(func(row):return row.dead),"death reaches all four")
