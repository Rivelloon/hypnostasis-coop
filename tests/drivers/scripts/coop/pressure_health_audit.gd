extends "res://scripts/coop/enemy_pressure_case.gd"
## PRIVATE diagnostic: outcomes describe defects, not release acceptance.
const APARTMENT_AUDIT = "res://scenes/apartment/apartment1.scn"
const ROOM_AUDIT = "res://scenes/room.scn"
var subject_paths: Array = []
var findings: Dictionary = {}
var scene_rows: Array = []
var phase_only := false
var acceptance := false
var control_path := ""
var control_original := 0.0
func _ready() -> void:
	process_mode=Node.PROCESS_MODE_ALWAYS
	started=Time.get_ticks_msec()
	phase_only = "--health-phase" in OS.get_cmdline_user_args()
	acceptance = "--health-accept" in OS.get_cmdline_user_args()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--pressure-audit="): players=int(arg.get_slice("=",1));case_name="health_audit"
	if case_name.is_empty():set_process(false);return
	print("HEALTH_AUDIT_SCOPE fresh isolated profiles; frozen AI, declared injury and scene callbacks; diagnostic not acceptance")

func _flatten(state: SceneState,prefix: String,nodes: Dictionary,depth: int) -> void:
	if depth>24:return
	var base=state.get_base_scene_state()
	if base!=null:_flatten(base,prefix,nodes,depth+1)
	for i in state.get_node_count():
		var path=(prefix+"/"+str(state.get_node_path(i))).simplify_path().trim_prefix("/")
		var instance=state.get_node_instance(i)
		if instance!=null:_flatten(instance.get_state(),path,nodes,depth+1)
		if not nodes.has(path):nodes[path]={}
		for j in state.get_node_property_count(i):
			var key=str(state.get_node_property_name(i,j))
			if key in ["script","friendly","animation_only","hard_mode_only","visible","process_mode","running"]:
				nodes[path][key]=state.get_node_property_value(i,j)

func _scan_maps() -> void:
	var count:=0
	for scene in SCENE_PATHS:
		var pack=load(scene)
		if not pack is PackedScene:check(false,"scene resource available "+scene);continue
		var nodes:Dictionary={};_flatten(pack.get_state(),"",nodes,0)
		for path in nodes:
			var script=nodes[path].get("script")
			while script is Script:
				if script.resource_path.get_file().get_basename()=="ghoul_female":
					var props=nodes[path].duplicate();props.erase("script")
					scene_rows.append({"scene":scene,"path":path,"properties":props});break
				script=script.get_base_script()
		count+=1
		if count%20==0:print("HEALTH_SCENE_SCAN_PROGRESS ",count)
	print("HEALTH_SCENE_SCAN ",JSON.stringify({"scanned":count,"female_nodes":scene_rows}))
	FileAccess.open("user://health-scene-audit.json",FileAccess.WRITE).store_string(JSON.stringify({"scanned":count,"female_nodes":scene_rows},"  "))

func _record(label: String) -> Dictionary:
	await delay(.3)
	var rows=await snap(label)
	var all:Dictionary={}
	for peer in rows:
		var stats:Dictionary={}
		for path in subject_paths:
			if rows[peer].pressure.stats.has(path):
				stats[path]=rows[peer].pressure.stats[path].duplicate(true)
				stats[path]["dead"]=rows[peer].stats[path].dead
		all[str(peer)]=stats
	if acceptance and findings.has("initial_scaled_with_injury_and_death"):
		var baseline:Dictionary=findings.initial_scaled_with_injury_and_death["1"]
		var restored:bool=label.begins_with("load_") or label in ["resave_then_reload","map_revisit_without_manual_save"]
		for peer in all:
			if not restored and peer!="1":continue
			for path in baseline:
				if not check(all[peer].has(path),label+" subject exists "+peer+" "+path):continue
				var row:Dictionary=all[peer][path]
				check(row.dead==baseline[path].dead,label+" death unchanged "+peer+" "+path)
				if row.dead:continue
				check(is_equal_approx(float(row.health),float(baseline[path].health)),label+" body preserved "+peer+" "+path)
				check(row.max==baseline[path].max,label+" maximum stable "+peer+" "+path)
		if restored and not control_path.is_empty():
			var control=Util.World().get_node(control_path)
			check(is_equal_approx(control._health,control_original),label+" original nonpersistent NPC reset unchanged")
	findings[label]=all
	FileAccess.open("user://health-observations.json",FileAccess.WRITE).store_string(JSON.stringify({"players":players,"subjects":subject_paths,"observations":findings},"  "))
	print("HEALTH_AUDIT_OBSERVATION ",label," ",JSON.stringify(all))
	return all.get("1",{})

@rpc("authority","call_local","reliable")
func _visit_preserving(scene: String) -> void:
	# Declared lifecycle fixture: same author FS callbacks used by real travel.
	# No travel envelope is forged; actual door voting is outside this diagnostic.
	FS.save_scene_state(Util.get_simple_filename(Util.World()),true)
	FS.save_player_state()
	print("HEALTH_VISIT_FIXTURE original FS scene/player write followed by isolated entry")
	Util.change_to_scene(scene,"",true)

func run() -> void:
	roster=[1]+Array(multiplayer.get_peers())
	if players==4 and not acceptance:_scan_maps()
	if not check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL),"fresh normal campaign"):finish(false);return
	if not check(await until(func():return ready(TUTORIAL),90),"fresh party ready"):finish(false);return
	stimulus.rpc("freeze")
	if phase_only:
		await _phase_probe();finish(not failed);return
	if not await enter(APARTMENT_AUDIT):finish(false);return
	var females:Array=[]
	for n in pressure()._npcs():
		if PressureRules.kind(n)=="ghoul_female" and n.has_node("NpcNet") and not n.dead() and not n.friendly:females.append(n)
	if not check(females.size()>=3,"three original female ghouls for full wounded dead observations"):finish(false);return
	for n in (females if acceptance else females.slice(0,3)):subject_paths.append(str(Util.World().get_path_to(n)))
	# Declared injury fixture, testing persistence rather than weapon/aiming damage.
	females[1]._health=17.25 if acceptance else females[1]._health-17.25;females[1]._head_health=maxf(1.0,females[1]._head_health-3.0)
	females[2].die(true,true)
	if acceptance:
		for n in pressure()._npcs():
			if PressureRules.kind(n)=="ghoul" and not n.dead() and n.has_node("NpcNet"):
				control_path=str(Util.World().get_path_to(n));control_original=n._health;n._health=9.0;break
		check(not control_path.is_empty(),"ordinary nonpersistent body control available")
		var packet:Dictionary=pressure().snapshot()
		check(packet.get("health_revision",0)==1,"new pressure revision recorded")
		check(pressure().valid(JSON.parse_string(JSON.stringify(packet))),"new revision accepted after JSON numeric conversion")
		packet.health_revision=0.0;check(pressure().valid(packet),"legacy numeric zero revision accepted")
		packet.health_revision=1.5;check(not pressure().valid(packet),"fractional revision rejected")
		packet.erase("health_revision");check(pressure().valid(packet),"legacy pressure revision accepted")
		packet.health_revision=2;check(not pressure().valid(packet),"unknown revision rejected")
		packet.health_revision="1";check(not pressure().valid(packet),"invalid revision rejected")
	await _record("initial_scaled_with_injury_and_death")
	for n in females:pressure().ensure(n);pressure().ensure(n)
	await _record("repeat_ensure_same_instance")
	if not await until(quiet,20) or not await save_group(0):finish(false);return
	await _record("save_only_once")
	if not await save_group(0):finish(false);return
	await _record("save_only_twice")
	if not await restore_group(0,APARTMENT_AUDIT):finish(false);return
	await _record("load_original_checkpoint_first")
	if not await restore_group(0,APARTMENT_AUDIT):finish(false);return
	await _record("load_same_checkpoint_second")
	if not await until(quiet,20) or not await save_group(1):finish(false);return
	if not await restore_group(1,APARTMENT_AUDIT):finish(false);return
	await _record("resave_then_reload")
	_visit_preserving.rpc(ROOM_AUDIT);actual_scene=ROOM_AUDIT
	if not check(await until(func():return ready(ROOM_AUDIT),90),"author leaving-map save and room entry"):finish(false);return
	await delay(3);clear_dialogue.rpc()
	_visit_preserving.rpc(APARTMENT_AUDIT);actual_scene=APARTMENT_AUDIT
	if not check(await until(func():return ready(APARTMENT_AUDIT),90),"saved map revisited"):finish(false);return
	await _record("map_revisit_without_manual_save")
	FileAccess.open("user://health-observations.json",FileAccess.WRITE).store_string(JSON.stringify({"players":players,"subjects":subject_paths,"observations":findings},"  "))
	print("HEALTH_ACCEPT_COMPLETE ",not failed) if acceptance else print("HEALTH_AUDIT_COMPLETE players=",players," product_success_not_claimed")
	finish(not failed)

func _phase_probe() -> void:
	if not await enter("res://scenes/highway/highway1.tscn"):return
	var n:Node=null
	for candidate in pressure()._npcs():
		if PressureRules.kind(candidate)=="dark_beast":n=candidate;break
	if not check(n!=null and not n._fight_started,"original dark beast before authored scaling"):return
	var before=pressure()._stats(n)
	var p=Util.Player()
	p._orb_health_upgrades=3;p._orb_damage_upgrades=0;p._orb_stamina_upgrades=0
	print("HEALTH_PHASE_FIXTURE host has three orb upgrades for exact numeric collision")
	n.emit("start")
	await delay(.5)
	pressure().ensure(n)
	var after=pressure()._stats(n)
	var expected=roundi(3000*PressureRules.multiplier("dark_beast",players))
	print("HEALTH_PHASE_OBSERVATION ",JSON.stringify({"players":players,"before":before,"after":after,"expected_max":expected,"factor":n.get_node("NpcNet")._pressure_factor,"damage_scale":n._damage_scale,"fight_started":n._fight_started}))
	FileAccess.open("user://health-phase.json",FileAccess.WRITE).store_string(JSON.stringify({"players":players,"before":before,"after":after,"expected_max":expected,"factor":n.get_node("NpcNet")._pressure_factor},"  "))
	if acceptance:
		check(n.max_health==expected and is_equal_approx(n._health,float(expected)),"author max collision reapplied exactly once")
		n.emit("start");pressure().ensure(n);pressure().ensure(n)
		check(n.max_health==expected and is_equal_approx(n._health,float(expected)),"repeat start and ensure idempotent")
		check(await until(func():return not n.sleep,15),"author orb intro releases boss sleep")
		print("HEALTH_PHASE_FIXTURE enable Boss and unfreeze host AI for actual network heartbeat; no client health injection")
		Util.enable(n);n.set_physics_process(true);Util.FL_FREEZE_NPC=false
		await delay(1)
		Util.FL_FREEZE_NPC=true
		subject_paths=[str(Util.World().get_path_to(n))]
		var rows=await snap("phase_sync")
		for peer in rows:
			var row:Dictionary=rows[peer].pressure.stats[subject_paths[0]]
			check(int(row.max)==expected and is_equal_approx(float(row.health),float(expected)),"phase clients agree "+str(peer))
		print("HEALTH_ACCEPT_COMPLETE ",not failed)
	else: print("HEALTH_AUDIT_COMPLETE phase diagnostic; product success not claimed")

const SCENE_PATHS = ["res://scenes/abyss/abyss1.tscn", "res://scenes/abyss/abyss1_base.tscn", "res://scenes/abyss/abyss2.tscn", "res://scenes/abyss/abyss2_base.tscn", "res://scenes/abyss/abyss3.tscn", "res://scenes/abyss/abyss3_base.tscn", "res://scenes/abyss/abyss4.tscn", "res://scenes/abyss/abyss4_base.tscn", "res://scenes/abyss/dark_room.scn", "res://scenes/abyss/dark_room_base.scn", "res://scenes/abyss/dark_room_base_abnormal.scn", "res://scenes/apartment/apartment1.scn", "res://scenes/apartment/apartment1_animation_only.scn", "res://scenes/apartment/apartment1_basement.tscn", "res://scenes/apartment/apartment1a.scn", "res://scenes/backalley/residential1.tscn", "res://scenes/backalley/residential2.tscn", "res://scenes/cave/arena_descension.tscn", "res://scenes/cave/arena_descension_base.tscn", "res://scenes/cave/cave1.tscn", "res://scenes/cave/cave1_base.tscn", "res://scenes/cave/cave1_base_demo.tscn", "res://scenes/cave/cave1_demo.tscn", "res://scenes/cave/cave1a.tscn", "res://scenes/cave/cave2.scn", "res://scenes/cave/cave2a.tscn", "res://scenes/cave/cave3.scn", "res://scenes/cave/cave4.scn", "res://scenes/cave/cave_2a_base.tscn", "res://scenes/cave_test.tscn", "res://scenes/community_center/community_center1.tscn", "res://scenes/community_center/community_center1_alt.scn", "res://scenes/crash_test.tscn", "res://scenes/crash_testb.tscn", "res://scenes/credits.scn", "res://scenes/ending/ending1.tscn", "res://scenes/ending/ending1_base.tscn", "res://scenes/ending/ending2.tscn", "res://scenes/ending/ending2_base.tscn", "res://scenes/ending/ending3.tscn", "res://scenes/ending/ending3_base.tscn", "res://scenes/flower_field/flower_field.scn", "res://scenes/flower_field/flower_field_base.scn", "res://scenes/garden/arena_surgery_room.tscn", "res://scenes/garden/deep_forest1.tscn", "res://scenes/garden/deep_forest_base1.tscn", "res://scenes/garden/garden1.scn", "res://scenes/garden/garden3.scn", "res://scenes/gehenna/gehenna1.tscn", "res://scenes/gehenna/gehenna2.tscn", "res://scenes/gehenna/gehenna_0.tscn", "res://scenes/gehenna/gehenna_cell.tscn", "res://scenes/highway/highway1.tscn", "res://scenes/highway/highway1_base.tscn", "res://scenes/highway/room_highway.tscn", "res://scenes/jump_test.tscn", "res://scenes/lighthouse/lighthouse1.tscn", "res://scenes/lighthouse/lighthouse_base.tscn", "res://scenes/lighthouse/lighthouse_base_inside.tscn", "res://scenes/owl_room/owl_room.tscn", "res://scenes/owl_room/owl_room_base.tscn", "res://scenes/parking_lot/parking_lot0_normal.tscn", "res://scenes/parking_lot/parking_lot0_normal_base.tscn", "res://scenes/parking_lot/parking_lot1.scn", "res://scenes/parking_lot/parking_lot1_demo.tscn", "res://scenes/parking_lot/parking_lot1a.scn", "res://scenes/parking_lot/parking_lot1a_demo.scn", "res://scenes/parking_lot/parking_lot2.scn", "res://scenes/parking_lot/parking_lot2_base.scn", "res://scenes/parking_lot/parking_lot3.scn", "res://scenes/parking_lot/parking_lot3_base.scn", "res://scenes/parking_lot/parking_lot_0_base.tscn", "res://scenes/parking_lot/parking_lot_demo_base.tscn", "res://scenes/parking_lot/parking_lot_room_power.tscn", "res://scenes/parking_lot/parking_lot_stair_room.tscn", "res://scenes/parking_lot/parking_lot_stair_room2.tscn", "res://scenes/parking_lot/parking_lot_stair_room_right.tscn", "res://scenes/parking_lot/parking_seq_3.tscn", "res://scenes/parking_lot/room_security.tscn", "res://scenes/precompile_shaders.tscn", "res://scenes/precompile_shaders_targets.scn", "res://scenes/room.scn", "res://scenes/root.tscn", "res://scenes/root_ending2.tscn", "res://scenes/root_ending3.tscn", "res://scenes/sewer/sewer1.tscn", "res://scenes/sewer/sewer2.tscn", "res://scenes/sewer/sewer2_demo.tscn", "res://scenes/sewer/sewer2a.tscn", "res://scenes/sewer/sewer3.tscn", "res://scenes/shooting_range/shooting_range.tscn", "res://scenes/shooting_range/shooting_range_base.tscn", "res://scenes/slaughterhouse/arena_guilt.tscn", "res://scenes/slaughterhouse/arena_guilt_base.tscn", "res://scenes/slaughterhouse/slaughterhouse1.scn", "res://scenes/slaughterhouse/slaughterhouse1_base.scn", "res://scenes/slaughterhouse/slaughterhouse1a.tscn", "res://scenes/slaughterhouse/slaughterhouse1a_base.tscn", "res://scenes/slaughterhouse/slaughterhouse2.scn", "res://scenes/slaughterhouse/slaughterhouse2_base.scn", "res://scenes/slaughterhouse/slaughterhouse2a.scn", "res://scenes/slaughterhouse/slaughterhouse2a_base.scn", "res://scenes/slaughterhouse/slaughterhouse3.scn", "res://scenes/slaughterhouse/slaughterhouse3_base.scn", "res://scenes/slaughterhouse/slaughterhouse3a.scn", "res://scenes/slaughterhouse/slaughterhouse3a_base.scn", "res://scenes/slaughterhouse/slaughterhouse4.scn", "res://scenes/slaughterhouse/slaughterhouse4_base.tscn", "res://scenes/step_test.tscn", "res://scenes/sulfur_pit/sulfur_pit1.tscn", "res://scenes/sulfur_pit/sulfur_pit1_base.tscn", "res://scenes/sulfur_pit/sulfur_pit2.tscn", "res://scenes/sulfur_pit/sulfur_pit2_base.tscn", "res://scenes/sulfur_pit/sulfur_pit3.tscn", "res://scenes/sulfur_pit/sulfur_pit3_base.tscn", "res://scenes/sulfur_pit/sulfur_pit3a.tscn", "res://scenes/sulfur_pit/sulfur_pit3a_base.tscn", "res://scenes/test.tscn", "res://scenes/transition/loading.tscn", "res://scenes/transition/transition1.tscn", "res://scenes/transition/transition1_hard.tscn", "res://scenes/transition/transition2.tscn", "res://scenes/transition/transition3.tscn", "res://scenes/transition/transition4.tscn", "res://scenes/transition/transition_defeated_madness.tscn", "res://scenes/transition/transition_defeated_surgeon.tscn", "res://scenes/transition/transition_defeated_trio.tscn", "res://scenes/transition/tutorial.tscn", "res://scenes/transition/tutorial_base.tscn", "res://scenes/transition/tutorial_light_group1.tscn", "res://scenes/transition/tutorial_light_group2.tscn", "res://scenes/use_for_trailer.tscn", "res://scenes/venue/venue1.scn", "res://scenes/venue/venue1_base.scn", "res://scenes/venue/venue1_chapel.scn", "res://scenes/venue/venue1_chapel_base.scn", "res://scenes/venue/venue1_hotel.scn", "res://scenes/venue/venue1_hotel2.scn", "res://scenes/venue/venue1_hotel_base.scn", "res://scenes/venue/venue1_library.scn", "res://scenes/venue/venue1_library_base.scn", "res://scenes/venue/venue1_lounge.scn", "res://scenes/venue/venue1_lounge_base.tscn", "res://scenes/venue/venue_1_hotel2_base.scn", "res://scenes/world_clock/world_clock.tscn", "res://scenes/world_clock/world_clock_base.tscn"]
