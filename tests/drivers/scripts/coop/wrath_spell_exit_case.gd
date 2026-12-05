extends "res://scripts/coop/boss_pursuit_case.gd"

func _ready() -> void:
	started = Time.get_ticks_msec()
	players = 4
	if "--wrath-spell-exit" not in OS.get_cmdline_user_args(): set_process(false)

@rpc("authority","call_local","reliable")
func hold_in_air(hold: bool) -> void:
	Util.FL_GODMODE = true
	Util.Player().set_physics_process(not hold)

@rpc("authority","call_local","reliable")
func checkpoint_read(id: int) -> void:
	var row := {"dead":actor.dead(),"open":Util.World()._coop_gate_open,"phase":actor._is_stage_two}
	if multiplayer.is_server(): reports[1] = row
	else: report.rpc_id(1,id,row)

func run() -> void:
	roster = [1]+Array(multiplayer.get_peers())
	if not check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL),"new four-person campaign"): finish(false); return
	if not check(await until(func():return ready(TUTORIAL),75),"four-person checkpoint"): finish(false); return
	_fixture_entry.rpc(ARENA)
	if not check(await until(func():return ready(ARENA),75),"original arena"): finish(false); return
	setup_arena.rpc()
	hold_in_air.rpc(false)
	var lead: int = roster.back()
	place_party(lead,CENTER)
	await delay(1)
	actor.take_damage(ceili(actor._health)+1,1,true)
	if not check(await until(func():return actor._is_stage_two and not actor._in_transform,18),"original transformation"): finish(false); return
	if not check(await until(func():return actor.net.target_peer!=0,4),"real target acquired"): finish(false); return
	# Isolate a failed cast: every candidate is high above the map. Keep
	# selection still while the actual spell callback checks its four landings.
	actor.set_physics_process(false)
	hold_in_air.rpc(true)
	for i in roster.size(): stand.rpc_id(roster[i],CENTER+Vector3(i,150,0))
	await delay(0.4)
	if not check(actor._find_spell_teleport_position()==null,"no valid spell landing"): finish(false); return
	var before: Vector3 = actor.global_position
	actor._do_spell_teleport()
	await delay(2.35)
	check(before.distance_to(actor.global_position)<0.2,"failed cast kept boss in place")
	place_party(lead,before)
	hold_in_air.rpc(false)
	await delay(0.5)
	watch.rpc(lead)
	actor.set_physics_process(true)
	check(await until(func():return actor.net.target_peer==lead,5),"living target reacquired")
	var attacks := await until(func():return saw_attack,12)
	print("WRATH_FAILED_CAST ",actor.state_machine.get_current_node()," ",actor.net.target_peer," recovery=",actor._spell_teleport_recovery)
	check(attacks,"failed cast releases next natural attack")
	actor.take_damage(ceili(actor._health)+100,1,true)
	await until(func():return Util.World()._coop_gate_open,12)
	sample_id+=1
	reports.clear()
	checkpoint_read.rpc(sample_id)
	check(await until(func():return reports.size()==4,4),"four death reports")
	print("WRATH_EXIT ",reports)
	check(reports.size()==4 and reports.values().all(func(row):return row.phase and row.dead and row.open),"judgement door open after death on all four")
	finish(not failed)
