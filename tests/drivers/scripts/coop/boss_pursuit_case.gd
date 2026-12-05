extends "res://scripts/coop/full_campaign_material_fixture.gd"

const ARENA := "res://scenes/abyss/abyss4.tscn"
# Open arena lane measured in the archived 01.45 trials.
const CENTER := Vector3(6.06, 5.06, -186.22)
var actor
var watching := false
var saw_attack := false
var watched_peer := 0
var start_hp := 0.0
var lost_hp := false
var previous_pose := ""

func _ready() -> void:
	started = Time.get_ticks_msec()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--boss-pursuit="):
			players = int(arg.get_slice("=",1))
			return
	set_process(false)

func _physics_process(_delta: float) -> void:
	if not is_instance_valid(actor): return
	var p = Util.Player()
	if p == null or not p.alive(): return
	if p.get_health() < p.MAX_HEALTH:
		if watching and p.get_health() < start_hp: lost_hp = true
		p.set_health(p.MAX_HEALTH)
	var pose := String(actor.state_machine.get_current_node())
	if watching and pose != previous_pose and actor.net.target_peer == watched_peer and (pose.begins_with("attack") or pose in actor.attack_animations):
		saw_attack = true
	previous_pose = pose

@rpc("authority","call_local","reliable")
func setup_arena() -> void:
	actor = Util.World().get_node("NPCs/wrath")
	for n in Util.World().find_children("NpcNet","",true,false):
		if n.npc != actor: n.npc.process_mode = Node.PROCESS_MODE_DISABLED
	Util.enable(actor)
	actor.sleep = false
	actor.friendly = false
	actor._invulnerable = false
	actor.global_position = CENTER
	clear_dialogue()
	Util.FL_GODMODE = false

@rpc("authority","call_local","reliable")
func stand(point: Vector3) -> void:
	var p = Util.Player()
	p.global_position = point
	p.velocity = Vector3.ZERO
	p.set_health(p.MAX_HEALTH)

@rpc("authority","call_local","reliable")
func watch(peer: int) -> void:
	watched_peer = peer
	start_hp = Util.Player().get_health()
	lost_hp = false
	saw_attack = false
	watching = true

@rpc("authority","call_local","reliable")
func screen(id: int) -> void:
	var row := {"attack":saw_attack,"hurt":lost_hp,"phase":actor.get("_is_stage_two"),"target":actor.net.target_peer}
	if multiplayer.is_server(): reports[1] = row
	else: report.rpc_id(1,id,row)

func place_party(lead: int, anchor: Vector3) -> void:
	for i in roster.size():
		var offset := Vector3(0,0,1.4) if roster[i] == lead else Vector3(10+i,0,5)
		stand.rpc_id(roster[i],anchor + offset)

func run() -> void:
	roster = [1] + Array(multiplayer.get_peers())
	if not check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL),"new party"): finish(false); return
	if not check(await until(func():return ready(TUTORIAL),75),"initial checkpoint"): finish(false); return
	_fixture_entry.rpc(ARENA)
	if not check(await until(func():return ready(ARENA),75),"original arena"): finish(false); return
	setup_arena.rpc()
	place_party(roster.back(),CENTER)
	await delay(0.7)
	actor.take_damage(ceili(actor._health)+1,1,true)
	if not check(await until(func():return actor._is_stage_two and not actor._in_transform,18),"authored phase transition"): finish(false); return
	if not check(await until(func():return actor._spell_teleport_recovery > 0,35),"natural teleport entered normal recovery"):
		print("PURSUIT_STATE ",actor.global_position," ",actor.net.target_peer," ",actor.state_machine.get_current_node()," ",actor._spell_teleport_cooldown," ",actor.can_process()," ",actor._waiting_to_teleport)
		finish(false); return
	print("PURSUIT_RECOVERY ",actor._spell_teleport_recovery," ",actor.net.target_peer)
	if not check(await until(func():return actor._spell_teleport_recovery <= 0,2),"teleport recovery expires"): finish(false); return
	for lead in [roster.back(),1]:
		place_party(lead,actor.global_position)
		watch.rpc(lead)
		if not check(await until(func():return actor.net.target_peer == lead,5),"natural target selection"): finish(false); return
		await until(func():return saw_attack,12)
		await delay(1.5)
		sample_id += 1
		reports.clear()
		screen.rpc(sample_id)
		if not check(await until(func():return reports.size()==players,4),"all endpoints sampled"): finish(false); return
		print("PURSUIT_OBSERVATIONS ",lead," ",reports)
		for peer in roster:
			check(reports[peer].phase and reports[peer].attack,"phase two attack on assigned peer visible on endpoint")
		if failed: finish(false); return
	finish(true)
