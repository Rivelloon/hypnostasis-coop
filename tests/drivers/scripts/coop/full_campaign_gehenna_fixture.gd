extends Node
## PRIVATE protocol fixture: invokes original send_player_to_gehenna, places
## bodies near real registered heads, then uses their original interact callback.
## Does not set puzzle counts, return context, enemy state, health or completion.
const Ready = preload("res://scripts/coop/world_readiness.gd")
const TUTORIAL := "res://scenes/transition/tutorial.tscn"
const DARK := "res://scenes/abyss/dark_room.scn"
const CLOCK := "res://scenes/world_clock/world_clock.tscn"
const GEHENNA := "res://scenes/gehenna/gehenna1.tscn"
var enabled := false
var players := 2
var visits := 2
var source_spacing := 0.9
var began := false
var finished := false
var failed := false
var started := 0
var role := ""
var operation_error := ""
var roster: Array = []
var reports: Dictionary = {}
var sample_id := 0

func _ready() -> void:
	process_mode=Node.PROCESS_MODE_ALWAYS
	for arg in OS.get_cmdline_user_args():
		if arg=="--late-case=gehenna": enabled=true
		elif arg.begins_with("--late-players="): players=int(arg.get_slice("=",1))
		elif arg.begins_with("--gehenna-visits="): visits=int(arg.get_slice("=",1))
		elif arg.begins_with("--gehenna-source-spacing="): source_spacing=float(arg.get_slice("=",1))
	if not enabled: set_process(false); return
	started=Time.get_ticks_msec()
	print("GEHENNA_SCOPE ISOLATED_PROTOCOL_FIXTURE original glitch/head interact/return; source-map and safe-head-position fixtures; no natural nightmare-trigger qualification or bot escape claim")
func session() -> Node: return get_node_or_null("/root/MPSession")
func saves() -> Node: return session().get_node("MPSaves")
func state() -> Node: return Util.World().get_node_or_null("CoopGehennaState") if Util.World()!=null else null
func delay(t: float) -> void: await get_tree().create_timer(t,true).timeout
func check(ok: bool,label: String) -> bool:
	print("GEHENNA_CHECK ","PASS " if ok else "FAIL ",role," ",label)
	failed=failed or not ok
	return ok
func until(predicate: Callable, seconds: float=25.0) -> bool:
	var end=Time.get_ticks_msec()+int(seconds*1000)
	while Time.get_ticks_msec()<end:
		if predicate.call(): return true
		await delay(.05)
	return false
func ready(scene: String) -> bool:
	var boot=get_node_or_null("/root/CoopBootstrap")
	return Util.World()!=null and Util.World().scene_file_path==scene and Ready.ready(session(),Util.World()) and session().peers_in_scene().size()==players-1 and boot!=null and not boot._need_initial_checkpoint and not get_tree().paused
func _process(_delta: float) -> void:
	if finished: return
	if Time.get_ticks_msec()-started>330000: finish(false); return
	var s=session()
	if s==null or not s.is_node_ready() or not s.is_online(): return
	if role=="": role="host" if multiplayer.is_server() else "guest-"+str(multiplayer.get_unique_id())
	if not began and multiplayer.is_server() and multiplayer.get_peers().size()==players-1 and not s.get_node("CampaignAdmission").connection_pending(): began=true; run.call_deferred()
@rpc("authority","call_local","reliable")
func fixture_scene(scene: String) -> void:
	print("GEHENNA_SOURCE_FIXTURE ",role," ",scene," skip_scene_save=true; preceding natural route not tested")
	Util.change_to_scene(scene,"",true)
@rpc("authority","call_local","reliable")
func trigger_trip() -> void:
	print("GEHENNA_ORIGINAL_SEND ",role," time=",Time.get_ticks_usec())
	Util.send_player_to_gehenna()

@rpc("authority","call_local","reliable")
func ground_source(index: int, anchor: Vector3) -> void:
	var point: Vector3=anchor
	if Util.World().scene_file_path==CLOCK:
		var positions=Util.World().respawn_positions
		if positions!=null and positions.get_child_count()>0: point=positions.get_child(index%positions.get_child_count()).global_position
	else: point+=Vector3(float(index)*source_spacing,0,0)
	print("GEHENNA_SOURCE_SPACING_FIXTURE ",role," index=",index," spacing=",source_spacing," scene=",Util.World().scene_file_path)
	floor_near(point)

func floor_near(point: Vector3, require_head: bool=false) -> bool:
	var p=Util.Player()
	for offset in [Vector3.ZERO,Vector3.RIGHT,Vector3.LEFT,Vector3.FORWARD,Vector3.BACK]:
		var spot=point+offset*1.2
		var query=PhysicsRayQueryParameters3D.create(spot+Vector3.UP,spot-Vector3.UP*10,1)
		query.exclude=[p.get_rid()]
		var hit=p.get_world_3d().direct_space_state.intersect_ray(query)
		if hit.is_empty() or hit.normal.y<.7: continue
		var actual: Vector3=hit.position+Vector3.UP*.04
		if require_head and (actual+Vector3.UP).distance_to(point)>4.0: continue
		p.global_position=actual; p.velocity=Vector3.ZERO
		p._peak_fall_velocity_y=0.0; p._airborne_velocity_y=0.0; p._is_airborne=false
		print("GEHENNA_POSITION_FIXTURE ",role," ",actual," collider=",hit.collider.get_path())
		return true
	operation_error="no original floor within legal head distance: "+str(point)
	return false
@rpc("authority","call_local","reliable")
func position_at_head(color: int) -> void:
	if state()==null or not state()._heads.has(color): operation_error="missing original registered head"; return
	var target=state()._heads[color].get_ref()
	if not is_instance_valid(target): operation_error="head was freed"; return
	floor_near(target.global_position,true)
@rpc("authority","call_local","reliable")
func interact_head(color: int) -> void:
	var target=state()._heads[color].get_ref()
	if not is_instance_valid(target): operation_error="head was freed"; return
	print("GEHENNA_ORIGINAL_HEAD ",role," color=",color," trigger=",target.get_path())
	target.interact()

@rpc("authority","call_local","reliable")
func sample(id: int,label: String) -> void:
	var p=Util.Player()
	var row={"role":role,"pid":str(saves().player_id),"scene":Util.World().scene_file_path,"position":[p.global_position.x,p.global_position.y,p.global_position.z],"yaw":p.eye.global_rotation.y,"health":p.get_health(),"sanity":p.get_sanity(),"dead":not p.alive(),"frozen":p.is_frozen(),"operation_error":operation_error,"sp_pending_file":FileAccess.file_exists("user://gehenna_pending.save")}
	if state()!=null:
		row["context"]=state().return_context()
		row["count"]=state()._count
		row["busy"]=state().is_busy()
		row["broken"]=state().requires_checkpoint()
		row["loaded"]=state()._loaded
		var enemies: Array=[]
		for actor in get_tree().get_nodes_in_group("mannequin7"):
			if Util.World().is_ancestor_of(actor): enemies.append({"path":str(Util.World().get_path_to(actor)),"held":actor._held,"caught":actor._caught,"NpcNet":actor.has_node("NpcNet")})
		row["personal_enemies"]=enemies
	var f=FileAccess.open("user://gehenna_"+label+".json",FileAccess.WRITE); f.store_string(JSON.stringify(row)); f.close()
	if multiplayer.is_server(): reports[1]=row
	else: report.rpc_id(1,id,row)
@rpc("any_peer","call_remote","reliable")
func report(id: int,row: Dictionary) -> void:
	if multiplayer.is_server() and id==sample_id and multiplayer.get_remote_sender_id() in roster: reports[multiplayer.get_remote_sender_id()]=row
func collect(label: String) -> bool:
	sample_id+=1; reports.clear(); sample.rpc(sample_id,label)
	if not check(await until(func():return reports.size()==players,5),"all actual endpoint reports "+label): return false
	print("GEHENNA_SNAPSHOT ",label," ",JSON.stringify(reports))
	for row in reports.values():
		if not check(row.operation_error=="" and not row.dead and not row.sp_pending_file,"no fixture error/death/SP pending file on "+row.role): return false
	return true
func checkpoint_guards() -> Dictionary:
	var busy: Array=[]
	for group in ["CoopInventoryTransactions","CoopNarrativeSequences"]:
		for service in get_tree().get_nodes_in_group(group):
			if service.has_method("is_busy") and service.is_busy(): busy.append(str(service.get_path()))
	return {"shared_ready":session().get_node("SharedItems").ready_for_checkpoint(),"travel_busy":saves()._travel_busy(),"arriving":saves()._anyone_arriving(),"joining":not saves()._join_wait_peers.is_empty(),"loading":saves().loading(),"saving":saves().saving(),"down":saves()._anyone_down(),"inventory_busy":saves()._inventory_busy(),"busy_services":busy,"committing":state()!=null and state()._committing}
func checkpoint_open() -> bool:
	var g=checkpoint_guards()
	return g.shared_ready and not g.travel_busy and not g.arriving and not g.joining and not g.loading and not g.saving and not g.down and not g.inventory_busy
func await_checkpoint_admission(label: String) -> bool:
	var accepted=await until(checkpoint_open,20)
	print("GEHENNA_SAVE_ADMISSION ",label," accepted=",accepted," guards=",JSON.stringify(checkpoint_guards()))
	return check(accepted,"original full save admission settled "+label)

func save_group(slot: int, blocked: bool=false) -> bool:
	var admission=checkpoint_guards()
	if blocked and not check(admission.committing and admission.shared_ready and not admission.arriving and not admission.joining,"head commit active with equipment/arrival already settled"): return false
	var result: Array=[]
	saves().save(slot,func(header,error):result.assign([header,error]))
	if not check(await until(func():return not result.is_empty(),30),"group save callback"): return false
	print("GEHENNA_SAVE ",slot," blocked=",blocked," result=",str(result)," admission=",JSON.stringify(admission)," after=",JSON.stringify(checkpoint_guards()))
	return check(str(result[1])=="arriving" if blocked else str(result[1])=="","active head commit blocks snapshot via original transaction guard" if blocked else "complete group checkpoint persisted context")
func same_persisted_context(actual: Dictionary, expected: Dictionary) -> bool:
	# Persistence JSON round-trips doubles; scene/token/identity remain exact.
	# Do not compare complete Variant dictionaries bit-for-bit across JSON.
	if actual.size()!=expected.size(): return false
	for key in expected:
		if not actual.has(key): return false
	for key in ["scene","token","trigger"]:
		if actual.get(key)!=expected.get(key): return false
	if not actual.get("players") is Dictionary or actual.players.size()!=expected.players.size(): return false
	var largest_error=0.0
	for pid in expected.players:
		if not actual.players.has(pid): return false
		var a: Dictionary=actual.players[pid]
		var e: Dictionary=expected.players[pid]
		if a.size()!=e.size() or not a.get("position") is Array or a.position.size()!=3 or not a.has("yaw"): return false
		for axis in range(3):
			largest_error=maxf(largest_error,absf(float(a.position[axis])-float(e.position[axis])))
		largest_error=maxf(largest_error,absf(float(a.yaw)-float(e.yaw)))
	print("GEHENNA_CONTEXT_NUMERIC_ERROR ",largest_error," tolerance=0.000001 canonical_ids/token/scene/trigger_exact=true")
	return largest_error<=0.000001

func context_ok(context: Dictionary, before: Dictionary, source: String, trigger_pid: String) -> bool:
	if not check(context.scene==source and context.trigger==trigger_pid and context.players.size()==players,"source scene / actual guest trigger / canonical cohort recorded"): return false
	for row in before.values():
		if not check(context.players.has(row.pid),"canonical player pose present "+row.pid): return false
		var expected: Array=row.position
		var actual: Array=context.players[row.pid].position
		if not check(Vector3(expected[0],expected[1],expected[2]).distance_to(Vector3(actual[0],actual[1],actual[2]))<.4,"captured own legal source pose "+row.pid): return false
	return true

func run() -> void:
	roster=[1]
	for peer in multiplayer.get_peers(): roster.append(peer)
	if not check(visits in [1,2],"bounded one/two distinct-source visits"): finish(false); return
	if not check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL),"normal tutorial bootstrap"): finish(false); return
	if not check(await until(func():return ready(TUTORIAL),80),"real tutorial initial complete checkpoint"): finish(false); return
	var previous_token=""
	for visit in range(visits):
		var source=DARK if visit==0 else CLOCK
		fixture_scene.rpc(source)
		if not check(await until(func():return ready(source),70),"all actual source Worlds ready"): finish(false); return
		var anchor: Vector3=Util.Player().global_position
		ground_source(0,anchor)
		for index in range(1,roster.size()): ground_source.rpc_id(int(roster[index]),index,anchor)
		await delay(.8)
		if not await collect("source_"+str(visit)): finish(false); return
		var before=reports.duplicate(true)
		var trigger_peer: int=int(roster[roster.size()-1])
		var trigger_pid: String=str(before[trigger_peer].pid)
		trigger_trip.rpc_id(trigger_peer)
		if not check(await until(func():return ready(GEHENNA) and state()!=null and not state().is_busy(),75),"original fade/glitch ends in shared ready Gehenna"): finish(false); return
		if not await collect("entered_"+str(visit)): finish(false); return
		var context: Dictionary=reports[1].context.duplicate(true)
		if not context_ok(context,before,source,trigger_pid): finish(false); return
		if not check(str(context.token)!=previous_token,"new excursion never reuses old return context"): finish(false); return
		previous_token=str(context.token)
		for row in reports.values():
			if not check(same_persisted_context(row.context,context) and row.count==0 and not row.broken,"all contexts match and fresh puzzle starts at zero"): finish(false); return
			for enemy in row.personal_enemies:
				if not check(not enemy.NpcNet,"original personal nightmare actor remains personal"): finish(false); return
		# The answer is read from this original seeded puzzle as a declared test
		# oracle; actual registered interaction, range and teleport ACK are used.
		var order: Array=Util.World()._color_order.duplicate()
		var color: int=int(order[0])
		position_at_head(color); await delay(.3)
		if not await await_checkpoint_admission("before_first_head"): finish(false); return
		interact_head(color)
		# Local original head callback sets committing before its physics ACK.
		if not await save_group(2,true): finish(false); return
		if not check(await until(func():return state()!=null and state()._count==1 and not state().is_busy(),20),"first actual head commit + every peer teleport ACK"): finish(false); return
		if visit==0:
			if not await await_checkpoint_admission("after_head_ack"): finish(false); return
			if not await save_group(1): finish(false); return
			var old=weakref(Util.World())
			if not check(saves().load_slot(1),"whole Gehenna checkpoint load accepted"): finish(false); return
			if not check(await until(func():return ready(GEHENNA) and Util.World()!=old.get_ref() and state()!=null and not state().is_busy(),75),"new World restored stored Gehenna context"): finish(false); return
			if not await collect("inside_restored"): finish(false); return
			for row in reports.values():
				if not check(row.loaded and row.count==1 and same_persisted_context(row.context,context),"Persist count/context restored rather than new entry cache"): finish(false); return
		for index in range(1,order.size()):
			color=int(order[index])
			position_at_head(color); await delay(.2); interact_head(color)
			if index<order.size()-1:
				if not check(await until(func():return state()!=null and state()._count==index+1 and not state().is_busy(),20),"original head step and cohort ACK "+str(index)): finish(false); return
		if not check(await until(func():return ready(source),75),"original exit fade/Gate returned entire team to correct source"): finish(false); return
		await delay(.3)
		if not await collect("returned_"+str(visit)): finish(false); return
		for row in reports.values():
			var saved: Array=context.players[row.pid].position
			var actual: Array=row.position
			if not check(row.scene==source and not row.frozen and Vector3(saved[0],saved[1],saved[2]).distance_to(Vector3(actual[0],actual[1],actual[2]))<.5,"each canonical player returns to own saved pose with control"): finish(false); return
	finish(not failed)

func finish(ok: bool) -> void:
	if finished: return
	if session()!=null and session().is_online():
		if multiplayer.is_server(): _finish.rpc(ok and not failed)
		else: _abort.rpc_id(1)
	else: _finish(false)
@rpc("any_peer","call_remote","reliable")
func _abort() -> void:
	if multiplayer.is_server(): _finish.rpc(false)
@rpc("authority","call_local","reliable")
func _finish(ok: bool) -> void:
	if finished: return
	finished=true
	print("GEHENNA_FINAL ",role," ",ok and not failed)
	await delay(.5); get_tree().quit(0 if ok and not failed else 2)
