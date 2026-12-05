extends "res://scripts/coop/boss_pursuit_survey.gd"

var paths: Dictionary = {}

func _ready() -> void:
	started = Time.get_ticks_msec()
	players = 4
	if "--boss-bars-four" not in OS.get_cmdline_user_args(): set_process(false)

@rpc("authority","call_local","reliable")
func prepare_arena(selected: Dictionary) -> void:
	paths = selected
	clear_dialogue()
	Util.FL_GODMODE = true
	for path in paths.values():
		var n = Util.World().get_node(path)
		Util.enable(n)
		n.sleep = false
		n.friendly = false
		if Bosses.kind(n) == "surgeon" and multiplayer.is_server(): n.boss_wakeup()
		# Control movement and damage timing while keeping the real NPC, HUD and RPCs.
		n.set_physics_process(false)
		n._invulnerable = false
		n.net.sync_boss_presentation(true)

@rpc("authority","call_local","reliable")
func hit(kind: String, amount: int, group: int) -> void:
	var n = Util.World().get_node(paths[kind])
	n.take_damage(amount,group,true)

@rpc("authority","call_local","reliable")
func read_slots(id: int) -> void:
	var bar = Util.HUD().boss_healthbar
	var result := {}
	for kind in paths:
		var n = Util.World().get_node(paths[kind])
		var slot: int = Bosses.TYPES[kind][1]
		result[kind] = {"hp":n._health,"max":n.get_max_health(),"dead":n.dead(),
			"instant":bar.health_bar_instant[slot].ratio*100,"goal":bar.value[slot],
			"title":bar.boss_name[slot],"visible":bar.visible and bar.health_bars[slot].visible}
		if kind == "vicar": result[kind]["shield"] = n._get_shield_alpha()>0.1
		if kind == "abomination": result[kind]["left"] = n.head_left.visible
	if multiplayer.is_server(): reports[1]=result
	else: report.rpc_id(1,id,result)

@rpc("authority","call_remote","reliable")
func replay_absorption_health(raw_health: int) -> void:
	# Replay the stock set_health() write after this endpoint received full party HP.
	Util.World().get_node(paths["dark_beast"]).set_health(raw_health)

func sample_slots(label: String) -> void:
	# The stock state channel is unreliable and sends continuously during combat.
	# Keep its normal cadence during the sampling window while movement is frozen.
	for tick in 6:
		for path in paths.values():
			var n = Util.World().get_node(path)
			if not n.dead(): n.net._host_sync(0.12)
		await delay(0.12)
	reports.clear()
	sample_id += 1
	read_slots.rpc(sample_id)
	if not check(await until(func():return reports.size()==4,5),"four endpoints "+label): return
	print("BOSS_SLOTS ",label," ",JSON.stringify(reports))
	for kind in paths:
		var host: Dictionary = reports[1][kind]
		var expected := 0.0 if host.dead else 100.0 * maxf(0,host.hp)/float(host.max)
		for peer in reports:
			var row: Dictionary = reports[peer][kind]
			check(row.dead==host.dead and row.hp==host.hp and row.max==host.max,"HP and phase maximum "+label+" "+kind)
			check(absf(row.instant-expected)<0.6 and absf(row.goal-expected)<0.11,"visible fill and target "+label+" "+kind)
			check(row.title==Bosses.TYPES[kind][0] and row.visible==(expected>0),"correct bar slot and visibility "+label+" "+kind)
			if label=="vicar-shield": check(row.shield,"shield active on each endpoint")
			if kind=="abomination": check(row.left==host.left,"head transition "+label)

func run() -> void:
	roster = [1]+Array(multiplayer.get_peers())
	if not check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL),"isolated party"): finish(false); return
	if not check(await until(func():return ready(TUTORIAL),75),"initial checkpoint"): finish(false); return
	for map in MAPS:
		var scene := "res://scenes/"+String(map)
		_fixture_entry.rpc(scene)
		if not check(await until(func():return ready(scene),60),"original map "+map): continue
		var selected := {}
		for network in get_tree().get_nodes_in_group(Bosses.GROUP):
			var n = network.npc
			if not Util.World().is_ancestor_of(n): continue
			var kind := Bosses.kind(n)
			if kind not in MAPS[map]: continue
			if kind=="surgeon" and not n.should_use_health_bar: continue
			if kind.begins_with("butcher") and not n.in_boss_arena: continue
			selected[kind] = str(Util.World().get_path_to(n))
		if not check(selected.size()==MAPS[map].size(),"all named bars "+map): continue
		prepare_arena.rpc(selected)
		await delay(2.2)
		await sample_slots("opening-"+map)
		for kind in MAPS[map]:
			var n = Util.World().get_node(paths[kind])
			if kind=="dark_beast":
				var initial: float = n.get_max_health()
				Util.World().get_node("NPCs/StaticBody3D2/EventProperties").activate()
				check(await until(func():return n._fight_started and n.get_max_health()>initial and not n.sleep and not n._invulnerable,20),"original dark orb absorption and new maximum")
				await delay(1)
				await sample_slots("dark-orb-absorption")
				replay_absorption_health.rpc_id(roster.back(),4500)
				await delay(0.2)
				await sample_slots("dark-late-absorption-write")
			for step in 3:
				var before: float = n._health
				var amount := ceili(float(n.get_max_health())*[0.12,0.45,1.5][step])
				var group := 3 if kind=="abomination" and step==0 else 1
				if group==3: amount=ceili(n.get_max_health()*0.18)
				if step==1: hit.rpc_id(roster.back(),kind,amount,group)
				else: hit(kind,amount,group)
				check(await until(func():return n.dead() or n._health<before,3),"hit accepted "+kind+" "+str(step))
				await sample_slots(kind+"-"+str(step))
				if group==3: check(not n.head_left.visible and n.alive(),"left head lost while boss is alive")
				if kind=="vicar" and step==1:
					n._on_animation_start("attack_alchemy")
					if check(await until(func():return n._get_shield_alpha()>0.1,16),"authored shield up"):
						var shield_hp: float = n._health
						hit(kind,10,1)
						check(n._health==shield_hp,"shield prevented damage")
						await sample_slots("vicar-shield")
						check(await until(func():return n._get_shield_alpha()<=0.1,32),"authored shield down")
						await sample_slots("vicar-shield-down")
			check(n.dead(),"actual lethal hit "+kind)
	finish(not failed)
