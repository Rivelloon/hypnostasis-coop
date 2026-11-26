extends "res://scripts/coop/venue_puzzle_fixture.gd"
## PRIVATE tests only. Qualification comes from original interactions and real
## door/cache transitions; floor placements are explicit independent fixtures.
const LOUNGE="res://scenes/venue/venue1_lounge.scn"
const VENUE="res://scenes/venue/venue1.scn"
const HOTEL="res://scenes/venue/venue1_hotel.scn"
const HOTEL2="res://scenes/venue/venue1_hotel2.scn"
const NAV="ViewportContainer/Viewport/NavigationRegion3D/"
const VP="ViewportContainer/Viewport/"
const SORROW="NPCs/Normal/sorrow"
var expected_scene=LOUNGE
var travel_vote=false
var trace_world: Node
var phase_before=""
var phase_started=0
var play_ms={}
var phase_trace: Array=[]
var fade_started=0
var fade_ms=0

func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg=="--venue-case=sorrow": mode="sorrow"
		elif arg=="--venue-case=chapel-earned": mode="chapel-earned"
	if mode=="": set_process(false); return
	players=2; process_mode=Node.PROCESS_MODE_ALWAYS; born=Time.get_ticks_msec()
func scene() -> String: return expected_scene
func puzzle() -> Node: return Util.World().get_node_or_null("SequenceChapel") if Util.World()!=null else null
func handshaken() -> bool:
	if not ready(scene()): return false
	var n=puzzle()
	return n==null or (n._ready_peers.size()==1 and not n.is_busy())
func _process(delta: float) -> void:
	if mode=="" or finished: return
	var s=session(); var world=Util.World()
	if s!=null and s.is_online() and travel_vote:
		var travel=s.get_node_or_null("TravelCoordinator")
		if travel!=null and travel._phase=="voting" and not travel._local_voted: travel.vote(true)
	if world!=null:
		if not is_instance_valid(trace_world) or trace_world!=world:
			trace_world=world; phase_before=""; play_ms.clear(); phase_trace.clear(); fade_started=0; fade_ms=0
		var seq_node=puzzle()
		if seq_node!=null:
			if seq_node._phase!=phase_before:
				if phase_before=="play": play_ms[seq_node._kind]=Time.get_ticks_msec()-phase_started
				if seq_node._phase=="play": phase_started=Time.get_ticks_msec()
				phase_before=seq_node._phase
				phase_trace.append({"ms":Time.get_ticks_msec(),"phase":phase_before,"kind":seq_node._kind,"position":str(Util.Player().global_position) if Util.Player()!=null else ""})
		var sorrow=world.get_node_or_null(SORROW)
		if sorrow!=null:
			if sorrow._leave_running and fade_started==0: fade_started=Time.get_ticks_msec()
			if not sorrow._leave_running and fade_started>0 and fade_ms==0: fade_ms=Time.get_ticks_msec()-fade_started
	super(delta)
@rpc("authority","call_local","reliable")
func finish(ok: bool) -> void:
	finished=true; print("VENUE_STORY_PASS" if ok else "VENUE_STORY_FAIL"," case=",mode); get_tree().quit(0 if ok else 2)
@rpc("authority","call_local","reliable")
func enter_fixture() -> void:
	expected_scene=LOUNGE
	print("VENUE_STORY_SCENE_FIXTURE real initial tutorial checkpoint -> lounge; subsequent changes use original doors, local floor approaches declared")
	Util.change_to_scene(LOUNGE,"",true)
@rpc("authority","call_local","reliable")
func expect_destination(destination: String) -> void: expected_scene=destination
@rpc("authority","call_local","reliable")
func enable_travel_vote() -> void: travel_vote=true
func state() -> Dictionary:
	var p=Util.Player(); var world=Util.World(); var q=puzzle()
	var row={"peer":multiplayer.get_unique_id(),"scene":world.scene_file_path if world!=null else "","ready":ready(scene()),"error":operation_error,"alive":p!=null and p.alive(),"hp":p.get_health() if p!=null else -1,"position":str(p.global_position) if p!=null else "","reading":p.is_reading_messages() if p!=null else false,"frozen":p.is_frozen() if p!=null else true,"puzzle":{"failed":q._failed if q!=null else false},"play_ms":play_ms.duplicate(),"trace":phase_trace.duplicate(true),"fade_ms":fade_ms}
	if p!=null:
		var hud=Util.HUD(); var camera=p.get_viewport().get_camera_3d()
		row.messages=hud.messages.size(); row.choice=hud._use_choice; row.camera_player=camera==p.cam
	if world==null: return row
	var sorrow=world.get_node_or_null(SORROW)
	if sorrow!=null:
		row.sorrow={"agreed":sorrow._agreed_to_leave,"question":sorrow._current_question_index,"talked":sorrow._talked_to_times,"visible":sorrow.visible,"enabled":sorrow.process_mode!=Node.PROCESS_MODE_DISABLED,"completion_pending":sorrow._completion_pending,"leave_running":sorrow._leave_running}
	var incense=world.get_node_or_null(NAV+"PuzzleIncense")
	if incense!=null: row.incense={"count":incense._ignited_incense_count,"revision":incense._revision,"ready_peers":incense._ready_peers.size(),"busy":incense.is_busy(),"failed":incense._failed}
	if world.has_method("get_current_incense_count"): row.total_incense=world.get_current_incense_count()
	if q!=null:
		row.chapel={"phase":q._phase,"kind":q._kind,"trial":q._in_trial,"sentenced":q._sentenced,"eligible":q.is_ready_for_trial(),"incense":q.get_current_incense_count(),"acks":q._acks.duplicate(),"on_platform":q._on_platform(),"group1":q.npc_group1.visible,"group2":q.npc_group2.visible,"wrath":q.wrath.visible,"sorrow":q.sorrow.visible,"fear":q.fear.visible,"descent_playing":q.sound_descent.playing,"animation_playing":q.anim_player.is_playing(),"platform":str(world.get_node(NAV+"venue1_base/StaticBody3D").global_transform),"fog":q.env.environment.fog_density}
	row.sorrow_cache_actual=FS.get_global_node_cache_data("venue1_lounge","/root/World/NPCs/Normal/sorrow")
	row.sorrow_cache_legacy=FS.get_global_node_cache_data("venue1_lounge","/root/World/NPCs/sorrow")
	return row
func advance_to_choice() -> bool:
	for i in 32:
		var p=Util.Player(); var hud=Util.HUD()
		if not p.is_reading_messages(): return false
		if hud._use_choice and hud.messages.size()==1: return true
		hud.next_message(); await delay(0.08)
	return false
func choose_original(index: int) -> bool:
	var hud=Util.HUD(); var count=0
	for container in hud.message_choices_containers:
		if container.visible: count+=1
	if not Util.Player().is_reading_messages() or not hud._use_choice or hud.messages.size()!=1 or index<0 or index>=count: return false
	for i in count:
		if hud._message_choice_idx==index: break
		hud.next_choice(true)
	hud.confirm_choice(); await delay(0.12); return true
func platform_near(target: Node3D,ordinal: int) -> bool:
	var p=Util.Player(); var platform=Util.World().get_node(NAV+"venue1_base/StaticBody3D")
	var reasons={"not_platform":0,"capsule":0,"original_reach":0}
	for i in 24:
		var angle=TAU*float((i+ordinal*5)%24)/24.0
		var point=target.global_position+Vector3(cos(angle)*1.7,0,sin(angle)*1.7)
		var ray=PhysicsRayQueryParameters3D.create(point+Vector3.UP*1.5,point-Vector3.UP*4,32769); ray.exclude=[p.get_rid()]
		var hit=p.get_world_3d().direct_space_state.intersect_ray(ray)
		if hit.is_empty() or hit.collider!=platform or hit.normal.y<0.7: reasons.not_platform+=1; continue
		var pos: Vector3=hit.position+Vector3.UP*0.04
		var query=PhysicsShapeQueryParameters3D.new(); query.shape=p.collision_standing.shape; query.transform=p.collision_standing.global_transform
		query.transform.origin+=pos-p.global_position; query.exclude=[p.get_rid()]; query.collision_mask=32769; query.margin=0.001
		if not p.get_world_3d().direct_space_state.intersect_shape(query,1).is_empty(): reasons.capsule+=1; continue
		if not original_reach(target,pos+(p.cam.global_position-p.global_position)): reasons.original_reach+=1; continue
		print("VENUE_STORY_PLATFORM_POSITION_FIXTURE ",pos," actual collider=",hit.collider.get_path())
		p.global_position=pos; p.velocity=Vector3.ZERO; p._peak_fall_velocity_y=0.0; p._airborne_velocity_y=0.0; p._is_airborne=false
		prepared=target; await get_tree().physics_frame; return true
	print("VENUE_STORY_PLATFORM_BLOCKED target=",target.get_path()," reasons=",JSON.stringify(reasons))
	return false
@rpc("authority","call_remote","reliable")
func operate(id: int,action: String,arg: String,ordinal: int) -> void:
	var ok=false; var p=Util.Player()
	if ready(scene()) and p.alive():
		if action=="prepare" or action=="platform":
			var target=Util.World().get_node_or_null(arg)
			if target is Node3D:
				if action=="platform": ok=await platform_near(target,ordinal)
				else: ok=await place_near(target,ordinal)
		elif action=="press":
			ok=is_instance_valid(prepared) and prepared.can_process() and original_reach(prepared,p.cam.global_position) and not p.is_frozen() and not p.is_reading_messages()
			if ok: prepared.interact()
		elif action=="messages": ok=await finish_messages()
		elif action=="choice-page": ok=await advance_to_choice()
		elif action=="choose": ok=await choose_original(int(arg))
		elif action=="vote":
			var event=InputEventKey.new(); event.keycode=KEY_F6 if arg=="yes" else KEY_F7; event.pressed=true
			Input.parse_input_event(event); await delay(0.08)
			event=InputEventKey.new(); event.keycode=KEY_F6 if arg=="yes" else KEY_F7; event.pressed=false; Input.parse_input_event(event); ok=true
	if not ok:
		operation_error="original story operation failed: "+action+" "+arg
		print("VENUE_STORY_OPERATION_FAILED ",operation_error," ",JSON.stringify(state()))
	if multiplayer.is_server(): replies[1]=ok
	else: operation_reply.rpc_id(1,id,ok)
func open_original(peer: int,path: String,platform: bool=false) -> bool:
	if not await one(peer,"platform" if platform else "prepare",path): return false
	await delay(0.35)
	if not await one(peer,"press"): return false
	await delay(0.25); return true
func reject_save(label: String) -> bool:
	var chapel_busy=puzzle()!=null and puzzle().has_active_transactions() and ready(CHAPEL)
	var path="user://mp_save3.save"
	var before=FileAccess.get_sha256(path) if FileAccess.file_exists(path) else ""
	var answer: Array=[]
	session().get_node("MPSaves").save(3,func(header,error):answer.assign([header,error]))
	if not check(await until(func():return not answer.is_empty(),25),"busy save callback "+label): return false
	print("VENUE_STORY_EXPECTED_SAVE_REJECTION ",label," ",answer)
	var after=FileAccess.get_sha256(path) if FileAccess.file_exists(path) else ""
	var rejected=str(answer[1]) in ["busy","inventory_busy","freeze_refused"] or (str(answer[1])=="arriving" and chapel_busy)
	return check(rejected and str(answer[0]).is_empty() and before==after,"original transaction blocks save "+label)
func original_door(path: String,destination: String) -> bool:
	var node=Util.World().get_node_or_null(path)
	if not check(node is DoorTeleport and not node.is_locked and not node.is_blocked and node.destination_scene==destination,"actual unlocked original door destination "+path): return false
	enable_travel_vote.rpc()
	if not await open_original(1,path): return false
	expect_destination.rpc(destination)
	if not check(await until(func():return ready(destination),80),"actual original whole party door arrival "+destination): return false
	return await collect("door_"+destination.get_file().get_basename())
func sorrow_run() -> bool:
	var actor=roster[1]; var path=SORROW+"/StaticBody3D"
	if not await open_original(actor,path): return false
	if not await collect("sorrow_private_intro"): return false
	if not check(reports[actor].reading and not reports[1].reading,"Sorrow original intro private to guest"): return false
	await delay(1.0)
	if not await one(actor,"messages"): return false
	await delay(0.6)
	if not await open_original(actor,path): return false
	var answers=[0,2,4,3,1]
	for i in 5:
		if not await one(actor,"choice-page") or not await one(actor,"choose",str(answers[i])): return false
		await delay(0.25)
		if not await collect("sorrow_answer_"+str(i+1)): return false
		if not check(reports[actor].sorrow.question==i+1,"original question advanced exactly once"): return false
	# Original completion sets agreed before its private ending/fade. Preserve it.
	if not check(reports[actor].sorrow.agreed and reports[actor].reading and not reports[1].reading,"final actor reading with actual agreed flag"): return false
	if not await reject_save("Sorrow final private reading"): return false
	if not await one(actor,"messages"): return false
	await delay(0.9)
	if not await collect("sorrow_original_fade_completed"): return false
	for row in reports.values():
		if not check(row.sorrow.agreed and not row.sorrow.enabled and not row.sorrow.completion_pending and not row.sorrow.leave_running and not row.frozen and row.camera_player,"original ending releases controls and shares leave state"): return false
	if not check(int(reports[actor].fade_ms)>=400,"actual original half-second fade observed"): return false
	if not await save_slot(0) or not await restore_slot(0): return false
	if not await collect("sorrow_complete_whole_reload"): return false
	for row in reports.values():
		if not check(row.sorrow.agreed and row.sorrow.question==5 and not row.sorrow.enabled and not row.frozen,"whole reload retains actual Sorrow completion"): return false
	return await original_door(NAV+"DoorArchedToVenue1",VENUE)
func incense_one(path: String) -> bool:
	var data=Util.World().get_node_or_null(NAV+"PuzzleIncense")
	if not check(await until(func():return data!=null and data._ready_peers.size()==1 and data.coop_can_check(),15),"incense original hello ready"): return false
	var count=data._ignited_incense_count
	if not await open_original(1,path+"/StaticBody3D"): return false
	if not await one(1,"choice-page") or not await one(1,"choose","0"): return false
	if not check(await until(func():return data._ignited_incense_count==count+1 and not data.is_busy(),12),"one actual unique original incense contribution"): return false
	if not await one(1,"messages"): return false
	return true
func earn_eight() -> bool:
	if not await original_door(NAV+"DoorArchedHotel",HOTEL): return false
	for name in ["incense2","incense3","incense4"]:
		if not await incense_one(VP+name): return false
	if not await original_door(NAV+"DoorArchedToLibrary",LIBRARY): return false
	for name in ["incense","incense2","incense3","incense4"]:
		if not await incense_one(NAV+name): return false
	if not await original_door(NAV+"DoorArchedToVenue1",VENUE): return false
	if not await original_door(NAV+"DoorArchedHotel2",HOTEL2): return false
	if not await incense_one(VP+"incense"): return false
	if not await original_door(NAV+"DoorArchedToChapel",CHAPEL): return false
	if not check(await until(handshaken,15),"chapel full original welcome ACK"): return false
	if not await collect("actual_eight_and_sorrow_qualification"): return false
	for row in reports.values():
		if not check(row.chapel.incense==8 and row.chapel.eligible and row.sorrow_cache_actual is Dictionary and row.sorrow_cache_actual.get("_agreed_to_leave",false),"actual cached eight + original Sorrow qualify Joy"): return false
	return await save_slot(1)
func request_trial() -> bool:
	if not await open_original(1,"NPCs/Setup1/joy/StaticBody3D"): return false
	if not await one(1,"choice-page") or not await one(1,"choose","0"): return false
	return check(await until(func():return puzzle()._phase=="vote",8),"original Joy yes opened team offer")
func chapel_run() -> bool:
	if not await earn_eight(): return false
	return await play_chapel()

func play_chapel() -> bool:
	if not await request_trial() or not await one(roster[1],"vote","no"): return false
	if not check(await until(func():return puzzle()._phase=="",8) and not puzzle()._in_trial,"original F7 cancels trial without advancing"): return false
	await delay(0.6)
	# Chapel Sorrow's original one-line multiple_messages holds real reading.
	# The neighboring Wrath TriggerInteract only shows a simple caption, so it
	# would not be a valid slow-reader fixture.
	if not await open_original(roster[1],"NPCs/Setup1/sorrow/StaticBody3D"): return false
	if not await request_trial() or not await one(1,"vote","yes") or not await one(roster[1],"vote","yes"): return false
	await delay(1.0)
	if not await collect("trial_waits_for_original_reader"): return false
	if not check(reports[roster[1]].reading and puzzle()._phase=="vote" and not puzzle()._acks.has(roster[1]) and not puzzle()._in_trial,"reader cannot consent before finishing original text"): return false
	if not await reject_save("Chapel vote with reader"): return false
	if not await one(roster[1],"messages") or not await one(roster[1],"vote","yes"): return false
	if not check(await until(func():return puzzle()._in_trial and puzzle()._phase=="",15),"original trial timer and complete party done ACK"): return false
	if not await collect("original_trial_complete"): return false
	for row in reports.values():
		if not check(row.chapel.trial and not row.chapel.sentenced and not row.frozen and row.camera_player and int(row.play_ms.get("begin_trial",0))>=900,"actual original one-second presentation and controls"): return false
	if not await save_slot(2) or not await restore_slot(2): return false
	if not await collect("whole_trial_reload"): return false
	for row in reports.values():
		if not check(row.chapel.trial and not row.chapel.sentenced and row.chapel.phase=="","trial stage persisted through whole checkpoint"): return false
	var joy="NPCs/Setup2/joy/StaticBody3D"
	# Explicit floor fixture must stand on the actual platform collider.
	if not await open_original(1,joy,true) or not await one(1,"messages"): return false
	if not await one(roster[1],"platform",joy): return false
	await delay(0.6)
	if not await open_original(1,joy,true) or not await one(1,"messages"): return false
	if not check(await until(func():return puzzle()._phase=="vote",8),"original final Joy lines request sentence"): return false
	if not await one(1,"vote","yes") or not await one(roster[1],"vote","yes"): return false
	if not check(await until(func():return puzzle()._phase=="play",8),"all eligible actors begin original descent"): return false
	if not await reject_save("actual original descent"): return false
	if not check(await until(func():return puzzle()._sentenced and puzzle()._phase=="",25),"original animation_finished and every done ACK"): return false
	if not await collect("original_sentence_complete"): return false
	for row in reports.values():
		if not check(row.chapel.sentenced and not row.frozen and row.camera_player and int(row.play_ms.get("begin_sentence",0))>=9500,"actual full original descent and view restored"): return false
	if not await save_slot(2) or not await restore_slot(2): return false
	if not await collect("sentence_whole_reload_no_replay"): return false
	for row in reports.values():
		if not check(row.chapel.sentenced and row.chapel.phase=="" and not row.chapel.descent_playing and not row.chapel.animation_playing,"restored terminal platform without historical descent playback"): return false
	if not await original_door(NAV+"DoorAbyss","res://scenes/abyss/abyss1.tscn"): return false
	return await save_slot(3)
func run() -> void:
	roster=[1]; roster.append_array(multiplayer.get_peers()); roster.sort()
	print("VENUE_STORY_SCOPE ",mode," independent lounge entry; original source interactions/doors/cache; declared local floor approaches, no natural campaign claim")
	if not check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL),"normal tutorial start"): finish.rpc(false); return
	if not check(await until(func():return ready(TUTORIAL),80),"real full initial checkpoint"): finish.rpc(false); return
	enter_fixture.rpc()
	if not check(await until(func():return ready(LOUNGE),80),"actual lounge and both original restored players"): finish.rpc(false); return
	var ok=await sorrow_run()
	if ok and mode=="chapel-earned": ok=await chapel_run()
	finish.rpc(ok and not failed)
