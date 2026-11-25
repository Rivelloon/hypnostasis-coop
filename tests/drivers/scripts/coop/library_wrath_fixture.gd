extends Node
## PRIVATE two-endpoint original body-entry regression. No emit/trigger/AI edits.
const Ready = preload("res://scripts/coop/world_readiness.gd")
const TUTORIAL := "res://scenes/transition/tutorial.tscn"
const LIBRARY := "res://scenes/venue/venue1_library.scn"
const AREA := "NPCs/Normal/TriggerArea"
const WRATH := "NPCs/Normal/wrath"
var enabled := false
var began := false
var finished := false
var failed := false
var born := 0
var guest := 0
var sequence := 0
var reports := {}
var commands := {}
var watched: Node
var body_entries := 0
var body_exits := 0
var spawn_edges := 0
var prior_spawn := false
var outside := Vector3.ZERO
var operation_error := ""

func _ready() -> void:
	enabled="--venue-case=library-wrath" in OS.get_cmdline_user_args()
	if not enabled: set_process(false); return
	process_mode=Node.PROCESS_MODE_ALWAYS; born=Time.get_ticks_msec()
func session() -> Node: return get_node_or_null("/root/MPSession")
func area() -> Node: return Util.World().get_node_or_null(AREA) if Util.World()!=null else null
func wrath() -> Node: return Util.World().get_node_or_null(WRATH) if Util.World()!=null else null
func delay(seconds: float) -> void: await get_tree().create_timer(seconds,true).timeout
func until(predicate: Callable, seconds: float) -> bool:
	var end=Time.get_ticks_msec()+int(seconds*1000)
	while Time.get_ticks_msec()<end:
		if predicate.call(): return true
		await delay(0.03)
	return false
func check(ok: bool,label: String) -> bool:
	print("LIBRARY_WRATH_CHECK ","PASS " if ok else "FAIL ",label)
	failed=failed or not ok; return ok
func ready(scene: String) -> bool:
	var bootstrap=get_node_or_null("/root/CoopBootstrap")
	if session()==null or Util.World()==null or Util.World().scene_file_path!=scene: return false
	if multiplayer.is_server() and session().peers_in_scene().size()!=1: return false
	if bootstrap==null or (multiplayer.is_server() and bootstrap._need_initial_checkpoint): return false
	return Ready.ready(session(),Util.World()) and not get_tree().paused
func _process(_delta: float) -> void:
	if finished: return
	if Time.get_ticks_msec()-born>210000:
		check(false,"bounded fixture deadline"); finish(false); return
	var s=session()
	if s==null or not s.is_online(): return
	if Util.World()!=null and Util.World().scene_file_path==LIBRARY and area()!=null and wrath()!=null:
		watch()
		var spawned=bool(wrath().get("_venue_spawned"))
		if spawned and not prior_spawn: spawn_edges+=1
		prior_spawn=spawned
	if not began and multiplayer.is_server() and multiplayer.get_peers().size()==1 and Util.is_in_main_menu() and not s.get_node("CampaignAdmission").connection_pending():
		began=true; guest=multiplayer.get_peers()[0]; run.call_deferred()
func watch() -> void:
	if is_instance_valid(watched) and watched==Util.World(): return
	watched=Util.World(); body_entries=0; body_exits=0; spawn_edges=0; prior_spawn=false
	area().body_entered.connect(func(body):
		if body==Util.Player():
			body_entries+=1; print("LIBRARY_WRATH_ORIGINAL_BODY_ENTER ",Time.get_ticks_msec()," ",body.global_position)
	)
	area().body_exited.connect(func(body):
		if body==Util.Player(): body_exits+=1; print("LIBRARY_WRATH_ORIGINAL_BODY_EXIT ",Time.get_ticks_msec())
	)
@rpc("authority","call_local","reliable")
func finish(ok: bool) -> void:
	finished=true; Input.action_release("forward")
	print("LIBRARY_WRATH_PASS" if ok else "LIBRARY_WRATH_FAIL"); get_tree().quit(0 if ok else 2)
@rpc("authority","call_local","reliable")
func entry() -> void:
	print("LIBRARY_WRATH_SCENE_FIXTURE actual tutorial initial party checkpoint -> library skip_scene_save; not campaign route")
	Util.change_to_scene(LIBRARY,"",true)
func state() -> Dictionary:
	var p=Util.Player(); var a=area(); var w=wrath()
	var row={"peer":multiplayer.get_unique_id(),"scene":Util.World().scene_file_path if Util.World()!=null else "","ready":ready(LIBRARY),"error":operation_error,"alive":p!=null and p.alive(),"hp":p.get_health() if p!=null else -1,"position":str(p.global_position) if p!=null else "","body_entries":body_entries,"body_exits":body_exits,"spawn_edges":spawn_edges,"inside":false,"disabled":false,"oneshot":false,"wrath":{}}
	row.local_ready=Ready.ready(session(),Util.World()); row.local_scene_peers=session().peers_in_scene()
	row.host_initial_checkpoint_pending=get_node("/root/CoopBootstrap")._need_initial_checkpoint
	if a!=null:
		row.inside=p in a.get_overlapping_bodies(); row.disabled=a._disabled; row.oneshot=a.oneshot
		row.target_path=str(a.target.get_path()) if a.target!=null else ""; row.emit=a.emit_output_entered
	if w!=null:
		row.wrath={"script":w.get_script().resource_path,"visible":w.visible,"tree_visible":w.is_visible_in_tree(),"enabled":w.process_mode!=Node.PROCESS_MODE_DISABLED,"process_mode":w.process_mode,"position":str(w.global_position),"pending":w.get("_venue_pending"),"failed":w.get("_venue_failed"),"nonce":w.get("_venue_nonce"),"seen":w.get("_venue_seen"),"spawned":w.get("_venue_spawned"),"next_spawn":w.get("_venue_next_spawn"),"waiting_teleport":w.get("_waiting_to_teleport"),"target_peer":w.net.target_peer if w.net!=null else 0}
	return row
@rpc("authority","call_local","reliable")
func sample(id: int,label: String) -> void:
	var row=state()
	var file=FileAccess.open("user://LIBRARY_WRATH_"+label+".json",FileAccess.WRITE)
	if file!=null: file.store_string(JSON.stringify(row,"  ")); file.close()
	if multiplayer.is_server(): reports[1]=row
	else: report.rpc_id(1,id,row)
@rpc("any_peer","call_remote","reliable")
func report(id: int,row: Dictionary) -> void:
	if multiplayer.is_server() and id==sequence and multiplayer.get_remote_sender_id()==guest: reports[guest]=row
func collect(label: String) -> bool:
	sequence+=1; reports.clear(); sample.rpc(sequence,label)
	if not check(await until(func():return reports.size()==2,5),"both endpoint receipts "+label): return false
	print("LIBRARY_WRATH_STATE ",label," ",JSON.stringify(reports))
	for row in reports.values():
		if not check(row.ready and row.error=="" and row.alive,"ready living actor/no fixture error "+label+" "+str(row.peer)): return false
	return true

func floor_position(point: Vector3) -> Dictionary:
	var p=Util.Player()
	var ray=PhysicsRayQueryParameters3D.create(point+Vector3.UP*1.5,point-Vector3.UP*4.0,32769)
	ray.exclude=[p.get_rid()]
	var hit=p.get_world_3d().direct_space_state.intersect_ray(ray)
	if hit.is_empty() or hit.normal.y<0.7: return {}
	var position: Vector3=hit.position+Vector3.UP*0.04
	var query=PhysicsShapeQueryParameters3D.new(); query.shape=p.collision_standing.shape
	query.transform=p.collision_standing.global_transform; query.transform.origin+=position-p.global_position
	query.exclude=[p.get_rid()]; query.collision_mask=32769; query.margin=0.001
	if not p.get_world_3d().direct_space_state.intersect_shape(query,1).is_empty(): return {}
	return {"position":position,"floor":str(hit.position),"collider":str(hit.collider.get_path())}
func place_outside() -> bool:
	var shape=area().get_node_or_null("CollisionShape3D")
	var p=Util.Player()
	if shape==null or not shape.shape is BoxShape3D or not p.alive(): return false
	var half: Vector3=shape.shape.size*0.5
	for sign_x in [-1.0,1.0]:
		for fraction in [0.0,-0.5,0.5]:
			var proposed=shape.to_global(Vector3(sign_x*(half.x+1.2),0,half.z*fraction))
			var floor=floor_position(proposed)
			if floor.is_empty(): continue
			# A short entry trajectory requires actual floor on both sides.
			var inside_floor=floor_position(shape.to_global(Vector3(sign_x*maxf(half.x-0.8,0.0),0,half.z*fraction)))
			if inside_floor.is_empty() or absf(inside_floor.position.y-floor.position.y)>0.4: continue
			var sight=PhysicsRayQueryParameters3D.create(floor.position+Vector3.UP,inside_floor.position+Vector3.UP,1)
			sight.exclude=[p.get_rid()]
			if not p.get_world_3d().direct_space_state.intersect_ray(sight).is_empty(): continue
			outside=floor.position
			print("LIBRARY_WRATH_OUTSIDE_POSITION_FIXTURE from=",p.global_position," to=",outside," floor=",floor.floor," collider=",floor.collider," original_box=",shape.global_transform," half=",half)
			p.global_position=outside; p.velocity=Vector3.ZERO
			p._peak_fall_velocity_y=0.0; p._airborne_velocity_y=0.0; p._is_airborne=false
			await get_tree().physics_frame; await get_tree().physics_frame
			return p not in area().get_overlapping_bodies() and body_entries==0
	return false
func walk_boundary(entering: bool) -> bool:
	var p=Util.Player(); var shape=area().get_node("CollisionShape3D")
	if not p.alive() or p.is_frozen(): return false
	var target: Vector3=shape.global_position if entering else outside
	var direction=target-p.global_position; direction.y=0; direction=direction.normalized()
	p.eye.global_rotation.y=atan2(-direction.x,-direction.z)
	var initial_entries=body_entries; var initial_exits=body_exits
	var start=p.global_position; var deadline=Time.get_ticks_msec()+2500
	Input.action_press("forward")
	var ok:=false
	while Time.get_ticks_msec()<deadline:
		await get_tree().physics_frame
		if not p.alive() or p.is_frozen(): break
		var inside=p in area().get_overlapping_bodies()
		var crossed=(inside and body_entries>initial_entries) if entering else (not inside and body_exits>initial_exits)
		if crossed:
			ok=true; break
		if p.global_position.distance_to(start)>5.0: break
		# Native movement obeys original collision. Abort if its immediate floor
		# disappears; no jump, velocity write, collision bypass or fallback warp.
		var ahead=floor_position(p.global_position+direction*0.45)
		if ahead.is_empty() or absf(ahead.position.y-p.global_position.y)>0.5: break
	Input.action_release("forward")
	await get_tree().physics_frame
	return ok
func command(name: String) -> bool:
	sequence+=1; var id=sequence
	operate.rpc_id(guest,id,name)
	if not check(await until(func():return commands.has(id),7),"guest native operation receipt "+name): return false
	return check(bool(commands[id]),"guest original body operation "+name)
@rpc("authority","call_remote","reliable")
func operate(id: int,name: String) -> void:
	var ok:=false
	if ready(LIBRARY):
		watch()
		if name=="approach": ok=await place_outside()
		elif name=="enter": ok=await walk_boundary(true)
		elif name=="exit": ok=await walk_boundary(false)
	if not ok: operation_error="bounded native operation failed: "+name
	operation_reply.rpc_id(1,id,ok)
@rpc("any_peer","call_remote","reliable")
func operation_reply(id: int,ok: bool) -> void:
	if multiplayer.is_server() and multiplayer.get_remote_sender_id()==guest: commands[id]=ok

func run() -> void:
	print("LIBRARY_WRATH_SCOPE independent original-map fixture; host remains outside; guest real body trigger only; original AI/damage untouched, no combat-win requirement")
	if not check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL),"original tutorial bootstrap"): finish.rpc(false); return
	if not check(await until(func():return ready(TUTORIAL),80),"complete real tutorial party checkpoint"): finish.rpc(false); return
	entry.rpc()
	if not check(await until(func():return ready(LIBRARY) and area()!=null and wrath()!=null,80),"actual library plus full readiness"): finish.rpc(false); return
	if not await collect("initial"): finish.rpc(false); return
	for row in reports.values():
		if not check(row.oneshot and row.emit=="spawn" and not row.disabled and not row.inside and row.body_entries==0 and not row.wrath.spawned and row.wrath.script=="res://scripts/mp/world/venue_wrath_mp.gd","fresh authored trigger and actual adapter "+str(row.peer)):
			finish.rpc(false); return
	if not await command("approach"): finish.rpc(false); return
	if not await collect("outside_before_entry"): finish.rpc(false); return
	var request_nonce=str(reports[guest].wrath.nonce)
	var receipt=str(guest)+"|"+request_nonce
	if not await command("enter"): finish.rpc(false); return
	if not check(await until(func():return wrath()._venue_spawned and wrath()._venue_seen.has(receipt),8),"host accepted exact guest request and spawn once"): finish.rpc(false); return
	# Give original NpcNet flags and NWS one-shot commits one bounded interval.
	await delay(0.6)
	if not await collect("first_entry_committed"): finish.rpc(false); return
	for peer in reports:
		var row=reports[peer]
		if not check(row.disabled and row.wrath.visible and row.wrath.enabled and not row.wrath.failed and not row.wrath.pending,"both original oneshot and live NPC flags "+str(peer)):
			finish.rpc(false); return
	if not check(not reports[1].inside and reports[1].body_entries==0 and reports[1].spawn_edges==1 and reports[guest].body_entries==1 and str(reports[guest].wrath.nonce)!=request_nonce,"host never touched trigger; guest body and changed receipt nonce"):
		finish.rpc(false); return
	var stamp=int(reports[1].wrath.next_spawn)
	var receipts=reports[1].wrath.seen.duplicate(true)
	if not await command("exit") or not await command("enter"): finish.rpc(false); return
	await delay(0.6)
	if not await collect("repeat_original_entry"): finish.rpc(false); return
	if not check(reports[guest].body_entries>=2 and reports[guest].body_exits>=1 and reports[1].body_entries==0 and not reports[1].inside,"actual guest exit/re-entry while host remains outside"):
		finish.rpc(false); return
	if not check(reports[1].spawn_edges==1 and reports[1].wrath.seen==receipts and int(reports[1].wrath.next_spawn)==stamp,"repeat body entry did not submit or spawn again"):
		finish.rpc(false); return
	for row in reports.values():
		if not check(row.disabled and not row.wrath.pending and not row.wrath.failed and row.wrath.visible and row.wrath.enabled,"settled shared original trigger/NPC after repeat"):
			finish.rpc(false); return
	finish.rpc(not failed)
