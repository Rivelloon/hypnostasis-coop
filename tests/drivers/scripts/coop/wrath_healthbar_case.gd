extends "res://scripts/coop/boss_pursuit_case.gd"

func _ready() -> void:
	started = Time.get_ticks_msec()
	players = 4
	if "--wrath-healthbar" not in OS.get_cmdline_user_args(): set_process(false)

@rpc("authority","call_local","reliable")
func strike(amount: int) -> void:
	actor.take_damage(amount,1,true)

@rpc("authority","call_remote","reliable")
func replay_late_phase_reset() -> void:
	# Emulate the stock transformation timer firing after the host max arrived.
	actor._set_max_health(2500)

@rpc("authority","call_local","reliable")
func read_bar(id: int) -> void:
	var bar = Util.HUD().boss_healthbar
	var row := {"hp":actor._health,"maximum":actor.get_max_health(),"instant":bar.health_bar_instant[0].ratio*100,
		"goal":bar.value[0],"slow":bar.health_bar_slow[0].ratio*100,"name":bar.boss_name[0],"visible":bar.visible and bar.health_bars[0].visible}
	if multiplayer.is_server(): reports[1]=row
	else: report.rpc_id(1,id,row)

func sample_bar(label: String) -> void:
	await delay(0.55)
	sample_id+=1
	reports.clear()
	read_bar.rpc(sample_id)
	if not check(await until(func():return reports.size()==4,4),"four bar samples "+label): return
	var hp: float = reports[1].hp
	var maximum: float = reports[1].maximum
	var pct := maxf(0.0,hp)/maximum*100.0
	print("BOSS_BAR ",label," ",JSON.stringify(reports))
	for row in reports.values():
		check(row.hp==hp and row.maximum==maximum,"same health and maximum "+label)
		check(absf(row.instant-pct)<0.6 and absf(row.goal-pct)<0.1,"actual instant bar matches host fraction "+label)
		if actor._is_stage_two and hp>0: check(row.name=="Archangel" and row.visible,"active phase bar "+label)

func run() -> void:
	roster=[1]+Array(multiplayer.get_peers())
	if not check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL),"new campaign"): finish(false); return
	if not check(await until(func():return ready(TUTORIAL),75),"initial checkpoint"): finish(false); return
	_fixture_entry.rpc(ARENA)
	if not check(await until(func():return ready(ARENA),75),"original arena"): finish(false); return
	setup_arena.rpc()
	place_party(roster.back(),CENTER)
	if not check(await until(func():return actor.net.target_peer!=0,8),"engaged"): finish(false); return
	await sample_bar("phase-one")
	strike(ceili(actor._health)+1)
	if not check(await until(func():return actor._is_stage_two and not actor._in_transform,18),"live transform"): finish(false); return
	await sample_bar("phase-two")
	var maximum: float=actor.get_max_health()
	check(maximum>2500,"party scaling active")
	strike(ceili(maximum*0.1))
	await sample_bar("host-first-hit")
	check(actor._health<maximum,"first hit dealt damage")
	replay_late_phase_reset.rpc_id(roster.back())
	await sample_bar("late-reset")
	for fraction in [0.10,0.35,0.30]:
		var before: float = actor._health
		strike.rpc_id(roster.back(),ceili(maximum*fraction))
		check(await until(func():return actor._health<before,4),"guest hit accepted")
		await sample_bar("guest-"+str(fraction))
	strike(ceili(actor._health)+100)
	await sample_bar("death")
	finish(not failed)
