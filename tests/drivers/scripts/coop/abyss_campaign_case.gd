extends "res://scripts/coop/sulfur_campaign_case.gd"
## Private campaign continuation. Use real switches, trigger volumes, votes and saves.
const PREFIX := "res://scenes/abyss/abyss"
const VIEW := "ViewportContainer/Viewport/"
const BUTTON := VIEW+"NavigationRegion3D/Map/abyss2/abyss_button"
const TRUTH := VIEW+"NavigationRegion3D/abyss3/"
const STEPS := ["entry","two","released","three","blood","truth_done","four","gate","branch"]
const MAP_NUMBERS := [1,2,2,3,3,3,4,4,4]
const SLOTS := [3,0,1,2,3,4,0,1,1]
var switch_animations := {}
@onready var amb=get_node("/root/FullCampaignAbyss2Fixture")
@onready var ending=get_node("/root/FullCampaignEndingFixture")
@onready var reader=get_node("/root/VenueStoryFixture")

func _process(delta: float) -> void:
	# This case includes the unshortened Truth and ending presentations.
	if began: born=Time.get_ticks_msec()
	super(delta)

func run() -> void:
	guest=multiplayer.get_peers()[0]
	roster=[1,guest]
	configure.rpc(guest)
	var start="entry"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--abyss-from="): start=arg.get_slice("=",1)
	var ok=await campaign(start)
	end_abyss.rpc(ok,stage,failure)

@rpc("authority","call_local","reliable")
func configure(other: int) -> void:
	began=true
	enable_vote()
	checkpoint_prefix="3_"
	reader.players=2
	for helper in [amb,ending]:
		helper.role="host" if multiplayer.is_server() else "guest"
		helper.roster=[1,other]
		helper.players=2
		helper.began=true

@rpc("authority","call_local","reliable")
func end_abyss(ok: bool, section: String, detail: String) -> void:
	finished=true
	if ok and section=="credits":
		var credits=get_tree().current_scene
		var observed_scroll=false
		var observed_tail=false
		var deadline=Time.get_ticks_msec()+210000
		while is_instance_valid(credits) and get_tree().current_scene==credits and Time.get_ticks_msec()<deadline:
			if credits.scrolling_active:
				if not observed_scroll:
					print("ABYSS_CREDITS_LAYOUT width=",credits.get_viewport_rect().size.x," height=",credits.credits_text.size.y," y=",credits.credits_text.position.y," speed=",credits.scroll_speed)
					var remaining=(credits.credits_text.position.y+credits.credits_text.size.y)/maxf(1.0,credits.scroll_speed)
					deadline=Time.get_ticks_msec()+int((remaining+25.0)*1000.0)
				observed_scroll=true
				if credits.credits_text.position.y+credits.credits_text.size.y<48: observed_tail=true
			await delay(.1)
		ok=observed_scroll and observed_tail and await until(func():return Util.is_in_main_menu(),30)
		print("ABYSS_CREDITS_RETURN scrolling=",observed_scroll," tail=",observed_tail," menu=",Util.is_in_main_menu())
	print("ABYSS_CAMPAIGN ","PASS" if ok else "STOP"," ",section," ",detail)
	await delay(.3)
	get_tree().quit(0 if ok else 2)

func map_path(number: int) -> String: return PREFIX+str(number)+".tscn"
func mark(name_: String) -> bool: return await checkpoint(name_,SLOTS[STEPS.find(name_)])
func together(op: String, arg: String="") -> bool:
	return await task(guest,op,arg) and await task(1,op,arg)
func truth(): return get_node_or_null("/root/CoopAbyssTruth")
func judgement(): return get_node_or_null("/root/CoopJudgementSequence")

func campaign(start: String) -> bool:
	if start in ["seed","seed_cold"]:
		return await seed_checkpoint(start=="seed_cold")
	var idx=STEPS.find(start)
	if idx<0: return false
	stage="restore_"+start
	if not saves().load_slot(SLOTS[idx]) or not await until(func():return ready(map_path(MAP_NUMBERS[idx])) and not saves().loading(),85): return false
	if not await together("alive"): return false
	if start=="branch":
		stage="cold_judgement"
		if not await together("gate_open") or not await together("branch_valid"): return false
	if idx==0:
		if not await travel_to(map_path(2)) or not await mark("two"): return false
	if idx<=1:
		stage="two_switches_and_ambushes"
		if not await press_switch(BUTTON) or not await press_switch(BUTTON+"_before_choice"): return false
		if not await amb.play_ambushes() or not await mark("released"): return false
	if idx<=2:
		if not await travel_to(map_path(3)) or not await mark("three"): return false
	if idx<=3:
		if not await truth_step("door8",0) or not await truth_step("DoorApartmentNext",0): return false
		if not await truth_step("TriggerArea",1) or not await truth_step("DoorApartmentNext",1): return false
		if not await truth_step("DoorHospitalNext",2) or not await truth_step("DoorApartmentNext",3): return false
		if not await mark("blood"): return false
	if idx<=4:
		if not await truth_step("DoorApartmentEntrance3",3): return false
		for phase in [4,5,6]:
			if not await truth_step("DoorApartmentNext",phase): return false
		if not await mark("truth_done"): return false
	if idx<=5:
		if not await travel_to(map_path(4)) or not await mark("four"): return false
		return true # restart both processes at the original pre-boss checkpoint
	if idx==6:
		stage="arena"
		if not await press_switch(VIEW+"abyss_button"): return false
		if not await judge_action("arena"): return false
		if not await together("arena_active"): return false
		if "--test-wrath-death" not in OS.get_cmdline_user_args(): return false
		var boss=Util.World().wrath
		if not await until(func():return not boss._invulnerable,10): return false
		print("ABYSS_BOSS original damage fixture, Wrath health=",boss._health)
		boss.take_damage(boss.get_max_health()+1.0)
		if not await together("archangel"): return false
		if not await until(func():return not boss._in_transform and not boss._invulnerable,12): return false
		print("ABYSS_BOSS original damage fixture, Archangel health=",boss._health)
		boss.take_damage(boss.get_max_health()+1.0)
		if not await together("gate_open") or not await mark("gate"): return false
	if idx<=7:
		if not await together("gate_open"): return false
		if not await judge_action("judgement"): return false
		if not await together("branch_valid") or not await mark("branch"): return false
	var branch=Util.World()._coop_branch
	var kind={"enter_hell":"exit1","enter_heaven":"exit2","ladder_drop":"ascend"}.get(branch,"")
	if kind=="": return false
	var number={"exit1":1,"exit2":2,"ascend":3}[kind]
	ending_setup.rpc(number)
	ending.checkpoint_hash=FileAccess.get_sha256(saves().mp_path(1))
	stage="earned_"+kind
	if not await judge_action(kind): return false
	if not await until(func():return ready(ending.ending_path),80): return false
	var trigger_path=["NPCs/StaticBody3D","Notes/Note4/StaticBody3D","ViewportContainer/EndingTrigger"][number-1]
	if not await task(1,"near",trigger_path): return false
	stage="credits"
	return await ending.play_ending()

@rpc("authority","call_local","reliable")
func ending_setup(number: int) -> void:
	ending.ending_number=number
	ending.ending_path="res://scenes/ending/ending%d.tscn"%number
	ending.case_name="ending"

# Independent altar reward checkpoint. Its original test supplied the offerings.
func seed_checkpoint(cold: bool) -> bool:
	stage="seed_cold" if cold else "seed_reward"
	var slot=0 if cold else 4
	var dark_room="res://scenes/abyss/dark_room.scn"
	var start_scene=dark_room if cold else "res://scenes/cave/arena_descension.tscn"
	if not saves().load_slot(slot) or not await until(func():return ready(start_scene) and not saves().loading(),85): return false
	if cold: return await together("seed_owned")
	if not await together("seed_available"): return false
	if not await task(guest,"near","PickUps/unsettling_seed") or not await task(guest,"interact","PickUps/unsettling_seed"): return false
	if not await together("seed_collected"): return false
	# Picking up the seed launches the original Madness interlude before saving is legal.
	if not await until(func():return ready(dark_room),95):
		failure="waiting for the post-seed return to the dark room"
		return false
	if not await together("seed_owned"): return false
	return await checkpoint("seed_collected",0)

func press_switch(path: String) -> bool:
	if not await together("watch_switch",path) or not await task(guest,"switch",path): return false
	return await together("switch_played",path)

func truth_step(leaf: String, phase_after: int) -> bool:
	stage="truth_"+leaf+"_"+str(phase_after)
	if not await until(func():return truth()!=null and truth().source()!=null and not truth()._blocked(),12): return false
	var path=TRUTH+leaf
	if leaf=="TriggerArea":
		if not await together("volume",path): return false
	else:
		if not await together("near",path): return false
		if not await until(func():return truth()._near(guest,path) and truth()._near(1,path),6): return false
		if not await together("truth_ready",path) or not await task(guest,"interact",path): return false
	if not await until(func():return truth()._mode=="voting",12):
		await together("truth_trace",path)
		failure="no Truth vote, phase="+str(truth().source()._coop_phase)
		return false
	if not await together("truth_yes"): return false
	if not await until(func():return truth()._mode=="" and truth().source()._coop_phase==phase_after,32): return false
	return await together("truth_phase",str(phase_after))

func judge_action(kind: String) -> bool:
	stage=kind
	var j=judgement()
	if j==null or not await until(func():return not j._blocked(),12): return false
	var path=str(Util.World().get_path_to(j._anchor(kind)))
	if not await together("judge_ready"): return false
	if kind in ["exit1","exit2"]:
		if not await together("gather_outside",path): return false
		if not await until(func():return j._near(1,kind) and j._near(guest,kind),8): return false
		if not await task(guest,"volume",path): return false
	else:
		if not await together("near",path): return false
		if not await until(func():return j._near(1,kind) and j._near(guest,kind),6): return false
		if not await task(guest,"interact",path): return false
	if not await until(func():return j._mode=="voting",15):
		failure="no offer, mode="+j._mode+" blocked="+str(j._blocked())+" all near="+str(j._near(1,kind) and j._near(guest,kind))
		return false
	if kind in ["exit1","exit2"] and not await task(1,"volume",path): return false
	if not await together("judgement_yes",kind): return false
	if kind == "ascend" and not await together("ladder_dialogue"): return false
	if kind in ["arena","judgement"]: return await until(func():return j._mode=="",20)
	return true

@rpc("authority","call_remote","reliable")
func perform(id: int, op: String, arg: String) -> void:
	var w=Util.World()
	var p=Util.Player()
	var ok=false
	var n=w.get_node_or_null(NodePath(arg)) if not arg.is_empty() else null
	match op:
		"seed_available","seed_collected":
			var altar=w.get_node("ViewportContainer/Viewport/NavigationRegion3D/altar")
			var pickup=w.get_node_or_null("PickUps/unsettling_seed")
			var shared=session().get_node("SharedProgress")
			if op=="seed_available":
				ok=altar._done and not p.has_item("unsettling_seed") and is_instance_valid(pickup) and pickup.is_visible_in_tree() and pickup.can_process()
			else:
				ok=await until(func():return altar._done and p.has_item("unsettling_seed") and int(shared._read_keychain(p).get("unsettling_seed",0))==1 and (not is_instance_valid(pickup) or not pickup.is_visible_in_tree() or not pickup.can_process()),10)
			print("ABYSS_SEED altar=",altar._done," picked=",p.has_item("unsettling_seed")," keychain=",shared._read_keychain(p).get("unsettling_seed",0)," floor_active=",is_instance_valid(pickup) and pickup.is_visible_in_tree() and pickup.can_process())
		"seed_owned":
			var count=int(session().get_node("SharedProgress")._read_keychain(p).get("unsettling_seed",0))
			ok=p.has_item("unsettling_seed") and count==1
			print("ABYSS_SEED_OWNED scene=",w.scene_file_path," count=",count)
		"alive": ok=p.alive() and not p.is_frozen()
		"near":
			reader.expected_scene=w.scene_file_path
			if n!=null and await until(func():return reader.call("ready",w.scene_file_path) and p.alive() and not p.in_focus(),15):
				ok=await reader.place_near(n,0 if multiplayer.is_server() else 1)
			else:
				print("ABYSS_INTERACTION_WAIT target=",arg," ready=",reader.call("ready",w.scene_file_path)," alive=",p.alive()," focus=",p.in_focus())
		"interact":
			if n!=null and n.can_process() and not p.is_frozen() and not p.is_reading_messages():
				n.interact()
				ok=true
		"watch_switch":
			var event=n.get_node("EventAnimation") if n.has_node("EventAnimation") else n.get_node("EventEmit")
			var player=event.target
			if player is AnimationPlayer:
				switch_animations[arg]=""
				player.animation_started.connect(func(anim):switch_animations[arg]=anim,CONNECT_ONE_SHOT)
				ok=true
		"switch_played":
			ok=await until(func():return str(switch_animations.get(arg,""))!="",5)
		"switch":
			if n!=null and n.can_process() and amb.floor_near_button(n):
				await delay(.35)
				n.interact()
				ok=true
		"gather_outside":
			var shape=n.get_node("CollisionShape3D")
			var center=shape.global_position
			for offset in [2.4,3.2,-2.4,-3.2,4.2,-4.2]:
				var point=center+shape.global_basis.z.normalized()*float(offset)
				if not amb.floor_at(point): continue
				await get_tree().physics_frame
				await get_tree().physics_frame
				if p.global_position.distance_to(n.global_position)<9.5 and not n.overlaps_body(p):
					ok=true
					break
		"volume":
			var shape=n.get_node_or_null("CollisionShape3D") if n!=null else null
			if shape!=null:
				var hit=floor_sample(shape.global_position,9.0)
				if hit.get("standing_clear",false) and float(hit.normal[1])>=0.7:
					var pos=hit.position
					p.global_position=Vector3(pos[0],pos[1]+0.04,pos[2])
					p.velocity=Vector3.ZERO
					p._peak_fall_velocity_y=0.0
					p._airborne_velocity_y=0.0
					p._is_airborne=false
					ok=await until(func():return n.overlaps_body(p),2)
				print("ABYSS_VOLUME ",arg," center=",shape.global_position," feet=",p.global_position," floor=",hit," overlap=",ok)
		"truth_ready","truth_trace":
			var t=truth()
			if op=="truth_ready": ok=await until(func():return t._hello_done and saves()._shared().ready_for_checkpoint() and not t._blocked() and t._request_pending.is_empty() and not p.is_frozen() and not p.is_reading_messages(),12)
			else: ok=true
			print("ABYSS_TRUTH_TRACE ",arg," script=",n.get_script().resource_path," mode=",t._mode," blocked=",t._blocked()," pending=",t._request_pending," hello=",t._hello_done," near=",t._near(multiplayer.get_unique_id(),arg)," cohort=",t._cohort()," desc=",t._descriptor(arg)," dead=",p._dead," reading=",p.is_reading_messages())
		"truth_yes":
			ok=await until(func():return truth()!=null and truth()._mode=="voting" and truth()._available(),5)
			if ok: truth().vote(true)
		"truth_phase": ok=truth().source()._coop_phase==int(arg) and not truth().is_busy() and p.alive() and not p.is_frozen()
		"judge_ready":
			var j=judgement()
			ok=await until(func():return j!=null and j._hello_done and not j._blocked() and saves()._shared().ready_for_checkpoint() and not p.is_frozen() and not p.is_reading_messages(),12)
		"judgement_yes":
			var j=judgement()
			ok=await until(func():return j!=null and j._mode=="voting",6)
			if ok and arg in ["judgement","arena"]:
				if not p.is_reading_messages(): j._show_choice()
				ok=await reader.advance_to_choice() and await reader.choose_original(0)
			elif ok:
				var key=InputEventKey.new()
				key.keycode=KEY_F6
				key.pressed=true
				j._input(key)
		"ladder_dialogue":
			ok=await until(func():return judgement()._mode=="exit_reading" and p.is_reading_messages(),8)
			if ok and Util.HUD()._use_choice:
				ok=await reader.advance_to_choice() and await reader.choose_original(0)
			elif ok:
				ok=await reader.finish_messages()
		"arena_active":
			ok=await until(func():return w._has_entered_arena and p.global_position.z < -168.0 and p.alive() and not w.wrath.dead() and w.wrath.can_process(),6)
			print("ABYSS_ARENA entered=",w._has_entered_arena," actor=",p.global_position," hp=",p.get_health()," boss_alive=",not w.wrath.dead()," enabled=",w.wrath.can_process()," visible=",w.wrath.is_visible_in_tree()," stage=",judgement()._mode," trigger=",w.boss_trigger._disabled)
		"archangel": ok=await until(func():return w.wrath._is_stage_two and p.alive() and not w.wrath.dead(),10)
		"gate_open":
			ok=await until(func():return w.wrath.dead() and w._coop_gate_open and p.alive(),12)
			print("ABYSS_GATE dead=",w.wrath.dead()," gate=",w._coop_gate_open," health=",p.get_health())
		"branch_valid":
			ok=w._coop_branch==w._coop_author_branch() and not w._coop_branch.is_empty() and w._coop_gate_open
			print("ABYSS_JUDGEMENT ",w._coop_branch," flower=",p.has_item("flower_brooch")," disc=",p.has_item("record_disc")," seed=",p.has_item("unsettling_seed"))
		_: await super(id,op,arg); return
	print("ABYSS_ACTION ",op," ",arg," ",ok)
	if multiplayer.is_server(): responses[id]=ok
	else: reply.rpc_id(1,id,ok)

