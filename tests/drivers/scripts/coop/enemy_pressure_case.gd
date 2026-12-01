extends "res://scripts/coop/economy_case.gd"
## PRIVATE: original maps, fixed cohort, frozen combat/placement fixtures.
## No natural route, combat difficulty or human reaction-time claim.
const PressureRules = preload("res://scripts/coop/enemy_pressure_rules.gd")
var tested_extras := 0

func _ready() -> void:
	if not Array(OS.get_cmdline_user_args()).any(func(arg):return str(arg).begins_with("--pressure-case=")):
		set_process(false);return
	super()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--pressure-case="): case_name=arg.get_slice("=",1)
		elif arg.begins_with("--pressure-players="): players=int(arg.get_slice("=",1))
	if case_name.is_empty():return
	set_process(true)
	print("PRESSURE_SCOPE original maps and save protocol; isolated placement/frozen combat; no human balance verdict")

func _process(delta: float) -> void:
	# Extend the inherited private deadline for the single batched map tour.
	if not finished:started=Time.get_ticks_msec()
	super(delta)

func pressure() -> Node: return Util.World().get_node("CoopEnemyPressure")

@rpc("authority","call_local","reliable")
func stimulus(action: String,path: String="") -> void:
	match action:
		"freeze": Util.FL_FREEZE_NPC=true;Util.FL_NPC_IGNORE=true
		"kill": Util.World().get_node(path).take_damage(999999)
		"damage": Util.World().get_node(path).take_damage(10)
		"dynamic":
			var n=load("res://entities/npc/ghoul.tscn").instantiate()
			n.name="PressureDynamicFixture";Util.World().add_child(n)
			n.global_position=Util.Player().global_position+Vector3(0,20,0)
		"move": Util.Player().global_position=Util.World().get_node(path).global_position+Vector3(1,0,0)
		"loot":
			# Exercise host denial ACK as well as the disabled physical hotspot.
			var c=claims();c.serial+=1;c.local_pending="pressure-denied:"+str(c.serial)
			c.local_deadline=Time.get_ticks_msec()+10000
			if multiplayer.is_server():c._request(1,c.local_pending,Util.World().scene_file_path,path,"corpse","",c.context())
			else:c._request_rpc.rpc_id(1,c.local_pending,Util.World().scene_file_path,path,"corpse","",c.context())

@rpc("authority","call_local","reliable")
func sample(id: int,label: String) -> void:
	var pr=pressure()
	var row={"pressure":pr.snapshot(),"initialized":pr.initialized,"stats":{},"economy":claims().serialize_campaign() if multiplayer.is_server() else {},"inventory":saves()._player_part().get("files",{}).get("inventory","")}
	for n in pr._npcs():
		if not n.has_node("NpcNet"):continue
		row.stats[str(Util.World().get_path_to(n))]={"max":n.max_health,"health":n._health,"head":n.max_head_health,"dead":n.dead(),"loot":n.has_loot,"factor":n.get_node("NpcNet")._pressure_factor,"flinch":n.flinch_damage_threshold,"speed":n.movement_speed,"kind":PressureRules.kind(n)}
	print("PRESSURE_SAMPLE ",label," ",JSON.stringify(row.pressure))
	if multiplayer.is_server():reports[1]=row
	else:report.rpc_id(1,id,row)

func inspect(label: String) -> Dictionary:
	var rows=await snap(label)
	var h=rows[1]
	check(h.initialized and h.pressure.members==players,"host initialization uses actual cohort")
	for peer in rows:
		var row=rows[peer]
		check(row.initialized and row.pressure.members==players,"replica initialized before barrier release")
		check(row.pressure.entries.keys()==h.pressure.entries.keys(),"stable addition identities on all endpoints")
		for path in h.stats:
			if not check(row.stats.has(path),"same NPC path "+path):continue
			check(row.stats[path].max==h.stats[path].max and row.stats[path].head==h.stats[path].head,"body/head max synchronized "+path)
	for id in h.pressure.entries:
		var path="CoopExtra_"+id
		if not h.pressure.entries[id].dead:
			check(h.stats.has(path) and not h.stats[path].loot,"addition has no corpse loot")
	return rows

func run() -> void:
	roster=[1];roster.append_array(multiplayer.get_peers())
	check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL),"original campaign bootstrap")
	if not check(await until(func():return ready(TUTORIAL),80),"tutorial ready without pressure barrier"):finish(false);return
	check(not pressure().initialized,"tutorial is exempt")
	stimulus.rpc("freeze")
	if case_name=="maps": await maps()
	elif case_name=="boss": await bosses()
	elif case_name=="late": await late()
	else:check(false,"known case")
	finish(not failed)

func enter(scene: String) -> bool:
	actual_scene=scene;_fixture_entry.rpc(scene)
	if not check(await until(func():return ready(scene),80),"map and pressure barrier ready "+scene):return false
	await delay(.3)
	return true

func maps() -> void:
	var map_index:=0
	for scene in PressureRules.ENCOUNTERS:
		if not await enter(scene):return
		for spec in PressureRules.ENCOUNTERS[scene]:check(Util.World().has_node(spec[1]),"exact current-build encounter anchor "+spec[1])
		var rows=await inspect("map_"+str(map_index));map_index+=1
		var pr=pressure()
		check(pr.valid(pr.snapshot()),"in-memory pressure state validates")
		check(pr.valid(JSON.parse_string(JSON.stringify(pr.snapshot()))),"JSON round trip preserves valid pressure state")
		var bad=pr.snapshot();bad.members=2.5
		check(not pr.valid(bad),"fractional cohort rejected")
		if players==2:check(pr.entries.is_empty(),"two players never add enemies")
		else:check(pr.entries.size()<=PressureRules.ENCOUNTERS[scene].size()*(players-2),"per-map additions capped")
		if map_index==1:
			stimulus.rpc("dynamic")
			check(await until(func():return Util.World().get_node("PressureDynamicFixture").has_node("NpcNet"),5),"dynamic original NPC network ready")
			var dynamic=Util.World().get_node("PressureDynamicFixture")
			check(dynamic.max_health==roundi(105*PressureRules.multiplier("ghoul",players)),"dynamic NPC scaled before first hit")
			dynamic.take_damage(10)
			check(dynamic._health<dynamic.max_health,"first hit preserved after scaling")
		var before=rows[1].stats.duplicate(true)
		for n in pr._npcs():
			pr.ensure(n);pr.ensure(n)
		for path in before:
			check(Util.World().get_node(path).max_health==before[path].max,"ensure never compounds multiplier")
		if pr.entries.size()>0 and tested_extras==0:
			tested_extras=pr.entries.size()
			var id:String=pr.entries.keys()[0]
			var path="CoopExtra_"+id
			var n=Util.World().get_node(path)
			var before_flinch=n.flinch_damage_threshold
			stimulus("kill",path);await delay(.7)
			check(n.dead(),"original damage kills added enemy")
			check(n.flinch_damage_threshold==before_flinch,"no hidden hard-control change")
			stimulus.rpc("move",path);await delay(.3)
			var economy=claims().serialize_campaign().duplicate(true)
			stimulus.rpc("loot",path);await delay(.5)
			check(claims().serialize_campaign()==economy,"all-player corpse requests create no resource or currency source")
			if not await until(quiet,15):check(false,"save ready after additions");return
			if not await save_group(3):return
			if not await restore_group(3,scene):return
			await delay(.3)
			var after=await inspect("after_extra_reload")
			check(pressure().entries.has(id) and pressure().entries[id].dead and not Util.World().has_node(path),"dead extra tombstone survives full reload")
			for npc_path in before:
				if after[1].stats.has(npc_path):check(after[1].stats[npc_path].max==before[npc_path].max,"reload does not double scale originals")
			if not await restore_group(3,scene):return
			check(not Util.World().has_node(path),"repeated load cannot respawn dead extra")
	if players>2:check(tested_extras>0,"at least one reviewed original encounter actually adds enemies")

func bosses() -> void:
	var specs=[
		["res://scenes/parking_lot/parking_lot3.scn","abomination",3000,"abomination"],
		["res://scenes/sulfur_pit/sulfur_pit2.tscn","NPCs/bosssquad/vicar",1500,"vicar"],
		["res://scenes/abyss/abyss4.tscn","NPCs/wrath",900,"masked_wrath"],
		["res://scenes/garden/arena_surgery_room.tscn","",2000,"surgeon"],
		["res://scenes/slaughterhouse/arena_guilt.tscn","",900,"butcher_rabbit"],
		["res://scenes/highway/highway1.tscn","",2000,"dark_beast"]]
	for spec in specs:
		if not await enter(spec[0]):return
		var n=Util.World().get_node_or_null(spec[1]) if spec[1]!="" else null
		if n==null:
			for candidate in pressure()._npcs():
				if PressureRules.kind(candidate)==spec[3]:n=candidate;break
		if not check(n!=null,"original Boss exists "+spec[3]):continue
		var mult:float=PressureRules.multiplier(spec[3],players)
		check(n.max_health==roundi(spec[2]*mult),"original Boss body multiplier "+spec[3])
		await inspect(spec[3])
		if spec[3]=="butcher_rabbit":
			for other in pressure()._npcs():
				if PressureRules.kind(other) in ["butcher_bear","butcher_frog"]:
					check(is_equal_approx(other.get_node("NpcNet")._pressure_factor,mult),"trio uses shared lower multiplier "+PressureRules.kind(other))
		if spec[3]=="dark_beast":
			var p=Util.Player();var orbs=p._orb_health_upgrades+p._orb_damage_upgrades+p._orb_stamina_upgrades
			n.emit("start")
			var target:=roundi(roundi(2000*(1.0+maxi(0,5-orbs)*.25))*mult)
			check(await until(func():return n.max_health==target,6),"original Dark Beast host orb calculation plus party multiplier")
			await delay(.5);await inspect("beast_started")
		var threshold=n.flinch_damage_threshold
		if spec[3]=="masked_wrath":
			n._begin_stage_two_transform()
			check(await until(func():return n._is_stage_two and n.max_health==roundi(2500*mult),25),"original transformation reapplies stage-two health exactly once")
			await delay(.5);await inspect("archangel")
			check(n.flinch_damage_threshold==threshold,"transformation does not add control immunity")
	# The small and special families remain unscaled, not imported hard mode.
	for kind in ["leech","mishap","despair","rupture","froggy","trauma","negative","negative2","madness","reflection","dolores_haunt"]:
		check(PressureRules.multiplier(kind,players)==1.0,"special rule exclusion "+kind)

func late() -> void:
	if not await enter("res://scenes/parking_lot/parking_lot1.scn"):return
	check(pressure().members==3 and pressure().entries.size()>0,"three-person world includes additions before late arrival")
	var ids=pressure().entries.keys()
	var path="CoopExtra_"+str(ids[0])
	stimulus("kill",path);await delay(.5)
	check(await until(func():return multiplayer.get_peers().size()==3,65),"fourth endpoint joins actual live room")
	var incoming:Array=Array(multiplayer.get_peers()).filter(func(peer):return peer not in roster)
	if not check(incoming.size()==1,"one late endpoint identified"):return
	var late_peer:int=int(incoming[0])
	players=4;roster=[1];roster.append_array(multiplayer.get_peers());stimulus.rpc("freeze")
	if not check(await until(func():return ready(actual_scene) and pressure()._late.has(late_peer) and bool(pressure()._late[late_peer].ready) and not session().get_node("CampaignAdmission").connection_pending(),90),"late arrival completes pressure ACK and original admission"):return
	await delay(2)
	var rows=await snap("late_fourth")
	for row in rows.values():
		check(row.initialized and row.pressure.members==3,"late arrival inherits frozen encounter count")
		check(row.pressure.entries.keys()==ids,"late arrival receives original identities without new additions")
		for id in ids:
			if str(id)==str(ids[0]):continue
			check(row.stats.has("CoopExtra_"+str(id)),"late endpoint has every live addition")
