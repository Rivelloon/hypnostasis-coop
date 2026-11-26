extends Node
## PRIVATE exact original mechanism fixtures. No puzzle/quest/health writes.
const Ready=preload("res://scripts/coop/world_readiness.gd")
const TUTORIAL="res://scenes/transition/tutorial.tscn"
const CHAPEL="res://scenes/venue/venue1_chapel.scn"
const LIBRARY="res://scenes/venue/venue1_library.scn"
const PSYCHE="ViewportContainer/Viewport/NavigationRegion3D/venue1_base/Statue_Puzzle"
const RINGS="ViewportContainer/Viewport/NavigationRegion3D/contraption_occult_spin"
const BUTTONS={"sun":"OmniLight3D6/StaticBody3D","fire":"OmniLight3D3/StaticBody3D","wind":"OmniLight3D2/StaticBody3D","water":"OmniLight3D5/StaticBody3D","earth":"OmniLight3D4/StaticBody3D"}
var mode=""
var players=4
var began=false
var finished=false
var failed=false
var born=0
var roster: Array=[]
var seq=0
var replies={}
var reports={}
var operation_error=""
var prepared: Node3D

func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg=="--venue-case=psyche": mode="psyche"; players=4
		elif arg=="--venue-case=rings": mode="rings"; players=2
	if mode=="": set_process(false); return
	process_mode=Node.PROCESS_MODE_ALWAYS; born=Time.get_ticks_msec()
func session() -> Node: return get_node_or_null("/root/MPSession")
func scene() -> String: return CHAPEL if mode=="psyche" else LIBRARY
func puzzle() -> Node: return Util.World().get_node_or_null(PSYCHE if mode=="psyche" else RINGS) if Util.World()!=null else null
func delay(t: float) -> void: await get_tree().create_timer(t,true).timeout
func until(fn: Callable,seconds: float) -> bool:
	var end=Time.get_ticks_msec()+int(seconds*1000)
	while Time.get_ticks_msec()<end:
		if fn.call(): return true
		await delay(0.05)
	return false
func check(ok: bool,label: String) -> bool:
	failed=failed or not ok; print("VENUE_PUZZLE_CHECK ","PASS " if ok else "FAIL ",label); return ok
func ready(expected: String) -> bool:
	if session()==null or Util.World()==null or Util.World().scene_file_path!=expected: return false
	if multiplayer.is_server() and session().peers_in_scene().size()!=players-1: return false
	if multiplayer.is_server() and get_node("/root/CoopBootstrap")._need_initial_checkpoint: return false
	return Ready.ready(session(),Util.World()) and not get_tree().paused
func handshaken() -> bool:
	return ready(scene()) and puzzle()!=null and puzzle()._ready_peers.size()==players-1 and not puzzle().is_busy()
func _process(_delta: float) -> void:
	if finished: return
	if Time.get_ticks_msec()-born>450000: finish(false); return
	var s=session()
	if s==null or not s.is_online() or began or not multiplayer.is_server(): return
	if multiplayer.get_peers().size()!=players-1 or not Util.is_in_main_menu() or s.get_node("CampaignAdmission").connection_pending(): return
	began=true; run.call_deferred()
@rpc("authority","call_local","reliable")
func finish(ok: bool) -> void:
	finished=true; Input.action_release("fire1")
	print("VENUE_PUZZLE_PASS" if ok else "VENUE_PUZZLE_FAIL"," case=",mode); get_tree().quit(0 if ok else 2)
@rpc("authority","call_local","reliable")
func enter_fixture() -> void:
	print("VENUE_PUZZLE_SCENE_FIXTURE tutorial -> ",scene()," not natural campaign or trial qualification")
	Util.change_to_scene(scene(),"",true)
func state() -> Dictionary:
	var p=Util.Player(); var n=puzzle()
	var row={"peer":multiplayer.get_unique_id(),"scene":Util.World().scene_file_path if Util.World()!=null else "","ready":ready(scene()),"local_ready":Ready.ready(session(),Util.World()),"error":operation_error,"alive":p!=null and p.alive(),"reading":p.is_reading_messages() if p!=null else false,"hp":p.get_health() if p!=null else -1,"position":str(p.global_position) if p!=null else "","focus":str(p._focus_object.get_path()) if p!=null and is_instance_valid(p._focus_object) else "","puzzle":{}}
	row.host_initial_checkpoint_pending=get_node("/root/CoopBootstrap")._need_initial_checkpoint
	if n==null: return row
	row.puzzle={"script":n.get_script().resource_path,"solved":n._solved,"revision":n._revision,"epoch":n._epoch,"busy":n.is_busy(),"failed":n._failed}
	if mode=="psyche":
		row.puzzle.order=n.interaction_order.duplicate(); row.puzzle.pending=n._pending
		row.puzzle.reward_visible=n.reward.visible; row.puzzle.reward_enabled=n.reward.process_mode!=Node.PROCESS_MODE_DISABLED
		row.puzzle.reward_children=[]
		for child in n.reward.get_children(): row.puzzle.reward_children.append(str(child.name))
	else:
		row.puzzle.angles=[n.spin_inner.rotation.y,n.spin_middle.rotation.y,n.spin_outer.rotation.y]
		row.puzzle.holder=n._lease_holder; row.puzzle.generation=n._lease_generation
		row.puzzle.confirmed=n._lease_confirmed; row.puzzle.serial=n._serial; row.puzzle.ack=n._ack
		row.puzzle.focus_holder=session().get_node("FocusLocks")._locks.get(str(n.get_node("EventFocus").target.get_path()),0)
	return row
@rpc("authority","call_local","reliable")
func sample(id: int,label: String) -> void:
	var row=state()
	var file=FileAccess.open("user://VENUE_PUZZLE_"+mode+"_"+label+".json",FileAccess.WRITE)
	if file!=null: file.store_string(JSON.stringify(row,"  ")); file.close()
	if multiplayer.is_server(): reports[1]=row
	else: report.rpc_id(1,id,row)
@rpc("any_peer","call_remote","reliable")
func report(id: int,row: Dictionary) -> void:
	var peer=multiplayer.get_remote_sender_id()
	if multiplayer.is_server() and id==seq and peer in roster: reports[peer]=row
func collect(label: String) -> bool:
	seq+=1; reports.clear(); sample.rpc(seq,label)
	if not check(await until(func():return reports.size()==players,6),"all exact roster samples "+label): return false
	print("VENUE_PUZZLE_STATE ",label," ",JSON.stringify(reports))
	for row in reports.values():
		if not check(row.ready and row.scene==scene() and row.alive and row.error=="" and not row.puzzle.failed,"endpoint ready healthy "+str(row.peer)+" "+label): return false
	return true

func original_reach(target: Node3D,origin: Vector3) -> bool:
	var p=Util.Player()
	if not is_instance_valid(target) or p==null: return false
	var aims: Array[Vector3]=[]
	for child in target.get_children():
		if child is CollisionShape3D: aims.append(child.global_position)
	if aims.is_empty(): aims.append(target.global_position)
	for aim in aims:
		var end=aim+(aim-origin).normalized()*0.05
		var ray=PhysicsRayQueryParameters3D.create(origin,end,p.INTERACT_ASSIST_BLOCK_MASK); ray.exclude=[p.get_rid()]
		var hit=p.get_world_3d().direct_space_state.intersect_ray(ray)
		if not hit.is_empty() and (hit.collider==target or target.is_ancestor_of(hit.collider)) and origin.distance_to(hit.position)<=p.INTERACT_RANGE:
			print("VENUE_PRIVATE_ORIGINAL_REACH target=",target.get_path()," eye=",origin," hit=",hit.position," distance=",origin.distance_to(hit.position)," author_max=",p.INTERACT_RANGE," collider=",hit.collider.get_path())
			return true
	return false
func place_near(target: Node3D,ordinal: int) -> bool:
	var p=Util.Player()
	if not ready(scene()) or target==null or not p.alive() or p.in_focus(): return false
	var aims: Array[Vector3]=[]
	for child in target.get_children():
		if child is CollisionShape3D: aims.append(child.global_position)
	if aims.is_empty(): aims.append(target.global_position)
	var reasons={"no_floor":0,"slope":0,"range":0,"capsule":0,"sight":0,"blockers":{}}
	# Mounted controls have authored hit shapes offset from their node pivot.
	# Test the actual hit shape, accepting a first hit on that original trigger.
	for aim in aims:
		for radius in ([0.4,0.7,0.95,1.2,1.8,2.4] if target is PickUp or target==Util.World().get_node_or_null("Notes/Note4/StaticBody3D") else [1.2,1.8,2.4]):
			for attempt in 16:
				var angle=TAU*float((attempt+ordinal*3)%16)/16.0
				var point=aim+Vector3(cos(angle)*radius,0,sin(angle)*radius)
				var ray=PhysicsRayQueryParameters3D.create(point+Vector3.UP*0.8,point-Vector3.UP*5.5,32769); ray.exclude=[p.get_rid()]
				var hit=p.get_world_3d().direct_space_state.intersect_ray(ray)
				if hit.is_empty(): reasons.no_floor+=1; continue
				if hit.normal.y<0.7: reasons.slope+=1; continue
				var position: Vector3=hit.position+Vector3.UP*0.04
				var eye=position+(p.cam.global_position-p.global_position)
				if not original_reach(target,eye):
					reasons.range+=1
					if attempt==0 and target is PickUp:
						var trace=PhysicsRayQueryParameters3D.create(eye,aim+(aim-eye).normalized()*.08,p.INTERACT_ASSIST_BLOCK_MASK)
						trace.exclude=[p.get_rid()]
						var first=p.get_world_3d().direct_space_state.intersect_ray(trace)
						print("PICKUP_REACH_TRACE aim=",aim," eye=",eye," first=",first.collider.get_path() if not first.is_empty() else "none"," camera=",p.cam.global_position-p.global_position," layer=",target.collision_layer)
					continue
				var query=PhysicsShapeQueryParameters3D.new(); query.shape=p.collision_standing.shape
				query.transform=p.collision_standing.global_transform; query.transform.origin+=position-p.global_position
				query.collision_mask=32769; query.exclude=[p.get_rid()]; query.margin=0.001
				var overlaps=p.get_world_3d().direct_space_state.intersect_shape(query,1)
				if not overlaps.is_empty():
					reasons.capsule+=1; reasons.blockers[str(overlaps[0].collider.get_path())]="capsule"; continue
				var sight=PhysicsRayQueryParameters3D.create(eye,aim,p.INTERACT_ASSIST_BLOCK_MASK); sight.exclude=[p.get_rid()]
				var blocker=p.get_world_3d().direct_space_state.intersect_ray(sight)
				if not blocker.is_empty() and blocker.collider!=target and not target.is_ancestor_of(blocker.collider):
					reasons.sight+=1; reasons.blockers[str(blocker.collider.get_path())]="sight"; continue
				print("VENUE_PUZZLE_POSITION_FIXTURE target=",target.get_path()," aim=",aim," floor=",hit.position," collider=",hit.collider.get_path()," rejected=",JSON.stringify(reasons))
				p.global_position=position; p.velocity=Vector3.ZERO
				p._peak_fall_velocity_y=0.0; p._airborne_velocity_y=0.0; p._is_airborne=false
				prepared=target; await get_tree().physics_frame; return true
	print("VENUE_PUZZLE_POSITION_BLOCKED target=",target.get_path()," reasons=",JSON.stringify(reasons))
	return false
func finish_messages() -> bool:
	for i in 20:
		if not Util.Player().is_reading_messages(): return true
		if Util.HUD()._use_choice: return false
		Util.HUD().next_message(); await delay(0.08)
	return not Util.Player().is_reading_messages()
@rpc("authority","call_remote","reliable")
func operate(id: int,action: String,arg: String,ordinal: int) -> void:
	var ok=false; var n=puzzle(); var p=Util.Player()
	if ready(scene()) and n!=null and p.alive():
		if action=="prepare":
			var target=n.get_node_or_null(BUTTONS.get(arg,"")) if mode=="psyche" else n.get_node_or_null("StaticBody3D")
			ok=await place_near(target,ordinal)
		elif action=="press":
			ok=is_instance_valid(prepared) and not p.is_reading_messages() and not p.is_frozen() and original_reach(prepared,p.cam.global_position)
			if ok: prepared.interact()
		elif action=="messages": ok=await finish_messages()
		elif action=="unfocus":
			ok=p._focus_object==n.get_node("EventFocus").target
			if ok: p.unfocus()
		elif action=="drag": ok=await drag_ring(arg)
	if not ok:
		operation_error="original fixture operation failed: "+action+" "+arg
		print("VENUE_PUZZLE_OPERATION_FAILED ",operation_error," ",JSON.stringify(state()))
	if multiplayer.is_server(): replies[1]=ok
	else: operation_reply.rpc_id(1,id,ok)
@rpc("any_peer","call_remote","reliable")
func operation_reply(id: int,ok: bool) -> void:
	var peer=multiplayer.get_remote_sender_id()
	if multiplayer.is_server() and id==seq and peer in roster: replies[peer]=ok
func commands(rows: Array) -> bool:
	seq+=1; replies.clear()
	for row in rows:
		if row.peer==1: operate(seq,row.action,str(row.get("arg","")),int(row.get("ordinal",0)))
		else: operate.rpc_id(row.peer,seq,row.action,str(row.get("arg","")),int(row.get("ordinal",0)))
	if not check(await until(func():return replies.size()==rows.size(),10),"all operation receipts"): return false
	for ok in replies.values():
		if not check(ok,"original interface accepted"): return false
	return true
func one(peer: int,action: String,arg: String="") -> bool:
	return await commands([{"peer":peer,"action":action,"arg":arg,"ordinal":roster.find(peer)}])
func all_messages() -> bool:
	var rows=[]
	for peer in roster: rows.append({"peer":peer,"action":"messages"})
	return await commands(rows)
func save_slot(number: int) -> bool:
	if not check(number>=0 and number<G.NUM_SAVE_SLOTS,"valid author save slot"): return false
	if not check(await until(func():return session().get_node("SharedItems").ready_for_checkpoint(), 18),"equipment ledger ready before positive save"): return false
	var result: Array=[]
	session().get_node("MPSaves").save(number,func(header,error):result.assign([header,error]))
	if not check(await until(func():return not result.is_empty(),30),"original save callback"): return false
	print("VENUE_PUZZLE_SAVE_RESULT slot=",number," ",result)
	return check(str(result[1])=="" and str(result[0])!="","complete party save")
func restore_slot(number: int) -> bool:
	var old=weakref(Util.World())
	if not check(session().get_node("MPSaves").load_slot(number),"original whole checkpoint accepted"): return false
	return check(await until(func():return Util.World()!=old.get_ref() and handshaken(),80),"new World/full restored readiness and hello ACK")

func psyche_state(label: String,expected: Array,solved: bool) -> bool:
	if not await until(func():return puzzle()!=null and not puzzle().is_busy(),12): return check(false,"settled psyche host")
	await delay(0.3)
	if not await collect(label): return false
	var canonical=reports[1].puzzle
	for row in reports.values():
		var n=row.puzzle
		if not check(n.order==expected and n.solved==solved and n.revision==canonical.revision and not n.busy and n.pending==0 and n.reward_visible==solved and n.reward_enabled==solved and n.reward_children==["scarab"],"exact author order/solution/single reward "+str(row.peer)+" "+label): return false
	return true
func press_element(peer: int,element: String) -> bool:
	if not await one(peer,"prepare",element): return false
	await delay(0.3)
	if not await one(peer,"press"): return false
	return await until(func():return puzzle()!=null and not puzzle().is_busy(),10)
func run_psyche() -> bool:
	var blank=["","","","",""]
	if not await psyche_state("fresh",blank,false): return false
	var prepare=[]; var press=[]; var four=["sun","fire","wind","water"]
	for i in 4:
		prepare.append({"peer":roster[i],"action":"prepare","arg":four[i],"ordinal":i})
		press.append({"peer":roster[i],"action":"press"})
	if not await commands(prepare): return false
	await delay(0.5)
	if not await commands(press): return false
	if not await until(func():return puzzle()._revision==4 and not puzzle().is_busy(),12): return check(false,"four concurrent distinct original buttons committed")
	await delay(0.3)
	if not await collect("four_concurrent"): return false
	var actual=reports[1].puzzle.order.duplicate()
	var contents=actual.duplicate(); contents.sort()
	if not check(contents==["","fire","sun","water","wind"],"four requests retained once; host order may differ"): return false
	if not await psyche_state("shared_concurrent_order",actual,false): return false
	# The fifth sun cannot finish the author's correct order (last must earth).
	if not await press_element(roster[3],"sun"): return false
	if not await psyche_state("wrong_resets_five",blank,false): return false
	for peer in reports:
		if not check(bool(reports[peer].reading)==(peer==roster[3]),"wrong-answer caption private to actual final actor"): return false
	if not await all_messages(): return false
	if not await press_element(roster[0],"sun") or not await press_element(roster[1],"fire"): return false
	if not await psyche_state("unsolved_partial",["","","","sun","fire"],false): return false
	if not await save_slot(1) or not await restore_slot(1): return false
	if not await psyche_state("author_unsolved_reload_resets_queue",blank,false): return false
	var order=["sun","fire","wind","water","earth"]; var expected=blank.duplicate()
	for i in 5:
		if not await press_element(roster[i%4],order[i]): return false
		expected.pop_front(); expected.append(order[i])
		if not await psyche_state("correct_"+str(i+1),expected,i==4): return false
	if not await all_messages(): return false
	if not await save_slot(2) or not await restore_slot(2): return false
	# Author only persists solved, not input order or additional rewards.
	if not await psyche_state("solved_whole_reload",blank,true): return false
	if not await press_element(roster[1],"sun"): return false
	if not await all_messages(): return false
	return await psyche_state("solved_repeat_no_new_reward",blank,true)

func drag_ring(which: String) -> bool:
	var n=puzzle(); var p=Util.Player()
	if mode!="rings" or not n.coop_can_spin(): return false
	var ring=n.get_node_or_null("Cylinder_107/"+which)
	if ring==null or not ring.has_method("press"): return false
	# The hidden test windows have no moving hardware pointer. Supply only the
	# preceding mouse sample, then use the original pressed-button frame.
	var viewport=ring.get_viewport()
	var before=n._angles()
	Input.action_press("fire1")
	ring.press()
	for direction in [-1.0,1.0]:
		for frame in 5:
			ring._prev_mouse_pos=viewport.get_mouse_position()+Vector2(18.0*direction,0)
			ring._process(1.0/60.0)
			await get_tree().process_frame
		if n._angles().distance_to(before)>0.001: break
	Input.action_release("fire1")
	await get_tree().process_frame
	print("VENUE_RING_DRAG ",which," before=",before," after=",n._angles())
	return n._angles().distance_to(before)>0.001 and not n._solved

func ring_state(label: String,holder: int,expected: Array=[]) -> bool:
	await delay(0.35)
	if not await collect(label): return false
	var canonical=reports[1].puzzle
	for row in reports.values():
		var n=row.puzzle
		if not check(not n.solved and n.holder==holder and n.focus_holder==holder and n.generation==canonical.generation and n.revision==canonical.revision and n.serial==n.ack,"same canonical ring lease and final ACK "+str(row.peer)+" "+label): return false
		for i in 3:
			if not check(absf(angle_difference(float(n.angles[i]),float(canonical.angles[i])))<0.0001,"same working angle"): return false
			if not expected.is_empty() and not check(absf(angle_difference(float(n.angles[i]),float(expected[i])))<0.0001,"handover starts from previous final angle"): return false
	return true
func run_rings() -> bool:
	if not await ring_state("fresh",0): return false
	var original=reports[1].puzzle.angles.duplicate()
	for peer in roster:
		if not await one(peer,"prepare"): return false
	await delay(0.5)
	if not await one(1,"press"): return false
	if not check(await until(func():return puzzle()._lease_holder==1 and puzzle().coop_can_spin(),8),"host original focus and canonical lease ACK"): return false
	if not await one(1,"drag","spin_inner"): return false
	if not await ring_state("host_small_original_drag",1): return false
	var final_host=reports[1].puzzle.angles.duplicate()
	# Release actual focus, observe that original lock release, then request the
	# next owner. No angle assignment or direct FocusLocks RPC is used here.
	if not await one(1,"unfocus"): return false
	if not check(await until(func():return puzzle()._lease_holder==0 and not puzzle().is_busy(),8),"original holder released and final input ACK settled"): return false
	if not await one(roster[1],"press"): return false
	if not check(await until(func():return puzzle()._lease_holder==roster[1] and puzzle()._lease_confirmed,8),"guest original focus received canonical lease"): return false
	if not await ring_state("guest_handover_before_input",roster[1],final_host): return false
	if not await one(roster[1],"drag","spin_middle"): return false
	if not await ring_state("guest_small_original_drag",roster[1]): return false
	if not await one(roster[1],"unfocus"): return false
	if not check(await until(func():return puzzle()._lease_holder==0 and not puzzle().is_busy(),8),"unfocused final state settled"): return false
	if not await save_slot(1) or not await restore_slot(1): return false
	return await ring_state("original_unsolved_reload_resets_angles",0,original)

func run() -> void:
	roster=[1]; roster.append_array(multiplayer.get_peers()); roster.sort()
	print("VENUE_PUZZLE_SCOPE ",mode," declared map/floor/original-interface fixture; no campaign qualification or completion claim")
	if not check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL),"normal original tutorial bootstrap"): finish.rpc(false); return
	if not check(await until(func():return ready(TUTORIAL),80),"actual full initial party checkpoint"): finish.rpc(false); return
	enter_fixture.rpc()
	if not check(await until(handshaken,80),"actual target map and full original adapter hello ACK"): finish.rpc(false); return
	var ok=false
	if mode=="psyche": ok=await run_psyche()
	else: ok=await run_rings()
	finish.rpc(ok and not failed)
