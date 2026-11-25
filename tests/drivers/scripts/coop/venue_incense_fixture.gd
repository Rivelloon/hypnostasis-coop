extends Node
## PRIVATE autonomous real-entity fixture, never part of a normal install.
## Tutorial initial checkpoint is real. Target-map entry and floor positions
## are explicit fixtures; no campaign route / human interaction claim.
const Ready = preload("res://scripts/coop/world_readiness.gd")
const TUTORIAL := "res://scenes/transition/tutorial.tscn"
const HOTEL := "res://scenes/venue/venue1_hotel.scn"
const DATA := "ViewportContainer/Viewport/NavigationRegion3D/PuzzleIncense"
const PROPS := ["ViewportContainer/Viewport/incense2", "ViewportContainer/Viewport/incense3", "ViewportContainer/Viewport/incense4"]
var active := false
var began := false
var finished := false
var failed := false
var players := 4
var started := 0
var roster: Array = []
var reports := {}
var sample_id := 0
var operation_error := ""
var assigned_path := ""
var fixture_position := {}

func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg == "--venue-case=incense": active = true
		elif arg.begins_with("--venue-members="): players = int(arg.get_slice("=", 1))
	if not active: set_process(false); return
	process_mode = Node.PROCESS_MODE_ALWAYS
	started = Time.get_ticks_msec()
	print("VENUE_FIXTURE_SCOPE incense real TriggerButton + original Chinese choices + party checkpoint; scene/floor fixtures, not natural campaign navigation")
func session() -> Node: return get_node_or_null("/root/MPSession")
func data() -> Node: return Util.World().get_node_or_null(DATA) if Util.World()!=null else null
func delay(seconds: float) -> void: await get_tree().create_timer(seconds, true).timeout
func until(predicate: Callable, seconds: float = 30.0) -> bool:
	var deadline = Time.get_ticks_msec() + int(seconds * 1000)
	while Time.get_ticks_msec() < deadline:
		if predicate.call(): return true
		await delay(0.05)
	return false
func check(ok: bool, label: String) -> bool:
	print("VENUE_FIXTURE_CHECK ", "PASS " if ok else "FAIL ", label)
	failed = failed or not ok
	return ok
func ready(scene: String) -> bool:
	var boot = get_node_or_null("/root/CoopBootstrap")
	# peers_in_scene reads this endpoint's _peer_scene table. Full roster is
	# authoritative only on host; every endpoint reports its own actual Ready.
	if session()==null or Util.World()==null or Util.World().scene_file_path!=scene: return false
	if multiplayer.is_server() and session().peers_in_scene().size()!=players-1: return false
	if boot==null or (multiplayer.is_server() and boot._need_initial_checkpoint): return false
	return Ready.ready(session(),Util.World()) and not get_tree().paused
func _process(_delta: float) -> void:
	if finished: return
	if Time.get_ticks_msec()-started > 300000:
		check(false,"fixture deadline")
		if multiplayer.is_server(): finish.rpc(false)
		else: finish(false)
		return
	var s = session()
	if s==null or not s.is_online(): return
	if not began and multiplayer.is_server() and multiplayer.get_peers().size()==players-1 and Util.is_in_main_menu() and not s.get_node("CampaignAdmission").connection_pending():
		began=true; run.call_deferred()
@rpc("authority", "call_local", "reliable")
func finish(ok: bool) -> void:
	finished=true
	print("VENUE_INCENSE_PASS" if ok else "VENUE_INCENSE_FAIL")
	get_tree().quit(0 if ok else 2)
@rpc("authority", "call_local", "reliable")
func entry() -> void:
	print("VENUE_SCENE_FIXTURE tutorial -> hotel, skip_scene_save=true")
	Util.change_to_scene(HOTEL,"",true)

@rpc("authority", "call_local", "reliable")
func observe(id: int, label: String) -> void:
	var p = Util.Player()
	var d = data()
	var row = {"peer":multiplayer.get_unique_id(),"scene":Util.World().scene_file_path if Util.World()!=null else "","ready":ready(HOTEL),"error":operation_error,"position_fixture":fixture_position,"alive":p!=null and not p._dead,"frozen":p.is_frozen() if p!=null else true,"reading":p.is_reading_messages() if p!=null else false,"choice":Util.HUD()._use_choice if p!=null else false,"world":Util.World().get_instance_id() if Util.World()!=null else 0,"items":{},"visuals":{},"count":-1,"busy":true}
	row.local_ready=Ready.ready(session(),Util.World()); row.local_scene_peers=session().peers_in_scene()
	row.host_initial_checkpoint_pending=get_node("/root/CoopBootstrap")._need_initial_checkpoint
	if d!=null:
		row.count=d._ignited_incense_count; row.busy=d.is_busy(); row.revision=d._revision; row.epoch=d._epoch
		for path in PROPS:
			var prop=Util.World().get_node_or_null(path)
			row.items[path]=prop._is_ignited if prop!=null else null
			if prop!=null:
				row.visuals[path]={"particles":prop.get_node("GPUParticles3D").visible,"energy":prop.get_node("OmniLight3D").light_energy}
	var file=FileAccess.open("user://venue_incense_"+label+".json",FileAccess.WRITE)
	if file!=null: file.store_string(JSON.stringify(row)); file.close()
	if multiplayer.is_server(): reports[1]=row
	else: report.rpc_id(1,id,row)
@rpc("any_peer", "call_remote", "reliable")
func report(id: int,row: Dictionary) -> void:
	var peer=multiplayer.get_remote_sender_id()
	if multiplayer.is_server() and id==sample_id and peer in roster: reports[peer]=row
func collect(label: String) -> bool:
	sample_id+=1; reports.clear(); observe.rpc(sample_id,label)
	if not check(await until(func():return reports.size()==players,8),"all endpoints report "+label): return false
	print("VENUE_INCENSE_STATE ",label," ",JSON.stringify(reports))
	for row in reports.values():
		if not check(row.ready and row.alive and row.error=="","healthy ready actor "+str(row.peer)+" "+label): return false
	return true
func expect_count(label: String, count: int) -> bool:
	await delay(1.0)
	if not await collect(label): return false
	for row in reports.values():
		var lit:=0
		for value in row.items.values():
			if value==true: lit+=1
		if not check(row.count==count and lit==count and not row.busy,"unique count, flags and settled protocol "+str(row.peer)+" "+label): return false
		for i in PROPS.size():
			var expected=count==3 or (count==1 and i==0)
			var visual=row.visuals.get(PROPS[i],{})
			if not check(row.items.get(PROPS[i])==expected and visual.get("particles")==expected and is_equal_approx(float(visual.get("energy",-1)),0.35 if expected else 0.15),"specific original flag/light/particles "+str(row.peer)+" "+PROPS[i]): return false
	return true

func local_prop() -> Node: return Util.World().get_node_or_null(assigned_path) if Util.World()!=null else null
@rpc("authority", "call_local", "reliable")
func approach(path: String, ordinal: int) -> void:
	assigned_path=path
	var prop=local_prop(); var p=Util.Player()
	if prop==null or p==null or not ready(HOTEL) or p._dead: operation_error="approach target/readiness missing"; return
	# Only local placement fixture. Search actual floor, require an upright
	# capsule to fit and a clear world ray to the original interact body.
	for attempt in 16:
		var angle=TAU*float((attempt+ordinal*4)%16)/16.0
		var point=prop.global_position+Vector3(cos(angle)*1.7,0,sin(angle)*1.7)
		var ray=PhysicsRayQueryParameters3D.create(point+Vector3.UP*1.2,point-Vector3.UP*3.0,32769)
		ray.exclude=[p.get_rid()]
		var hit=p.get_world_3d().direct_space_state.intersect_ray(ray)
		if hit.is_empty() or hit.normal.y<0.75: continue
		var capsule=CapsuleShape3D.new(); capsule.radius=0.3; capsule.height=1.7
		var shape=PhysicsShapeQueryParameters3D.new(); shape.shape=capsule; shape.collision_mask=32769
		shape.transform=Transform3D(Basis.IDENTITY,hit.position+Vector3.UP*0.91)
		shape.exclude=[p.get_rid()]
		if not p.get_world_3d().direct_space_state.intersect_shape(shape,1).is_empty(): continue
		var sight=PhysicsRayQueryParameters3D.create(hit.position+Vector3.UP*1.5,prop.global_position+Vector3.UP*0.35,1)
		sight.exclude=[p.get_rid()]
		if not p.get_world_3d().direct_space_state.intersect_ray(sight).is_empty(): continue
		p.global_position=hit.position+Vector3.UP*0.04; p.velocity=Vector3.ZERO
		p._peak_fall_velocity_y=0.0; p._airborne_velocity_y=0.0; p._is_airborne=false
		fixture_position={"floor":str(hit.position),"collider":str(hit.collider.get_path()),"target":path}
		print("VENUE_FLOOR_FIXTURE ",JSON.stringify(fixture_position)); return
	operation_error="no safe real floor with clear interaction ray for "+path
func place(split: bool) -> bool:
	for i in roster.size():
		var path=PROPS[1+i%2] if split else PROPS[0]
		if roster[i]==1: approach(path,i)
		else: approach.rpc_id(roster[i],path,i)
	await delay(0.7)
	return await collect("placed_split" if split else "placed_same")

@rpc("authority", "call_local", "reliable")
func open_original() -> void:
	var prop=local_prop(); var p=Util.Player()
	if prop==null or p._dead or p.is_reading_messages() or not data().coop_can_check() or p.global_position.distance_to(prop.global_position)>=4.0:
		operation_error="original check precondition missing"; return
	var trigger=prop.get_node_or_null("StaticBody3D")
	if trigger==null or not trigger.has_method("interact"): operation_error="authored incense TriggerButton absent"; return
	trigger.interact()
	# Advance text via authored HUD only. Stop at choice; do not auto-select.
	for i in 16:
		await delay(0.08)
		if not p.is_reading_messages(): return
		if Util.HUD()._use_choice and Util.HUD().messages.size()==1:
			return
		Util.HUD().next_message()
	operation_error="original incense dialogue did not settle within bound"
@rpc("authority", "call_local", "reliable")
func confirm_original() -> void:
	var p=Util.Player(); var hud=Util.HUD()
	if not p.is_reading_messages() or not hud._use_choice or hud.messages.size()!=1:
		operation_error="original yes/no choice not present"; return
	for i in 4:
		if hud._message_choice_idx==0: break
		hud.next_choice(true)
	hud.confirm_choice()
@rpc("authority", "call_local", "reliable")
func finish_reading() -> void:
	for i in 24:
		if not Util.Player().is_reading_messages(): return
		if Util.HUD()._use_choice: operation_error="unexpected choice while closing notification"; return
		Util.HUD().next_message(); await delay(0.08)
	operation_error="notification exceeded bounded original next_message steps"
func ignite(split: bool, count: int, label: String) -> bool:
	if not await place(split): return false
	open_original.rpc(); await delay(1.8)
	if not await collect(label+"_choice"): return false
	for row in reports.values():
		if not check(row.reading and row.choice,"original visible choice "+str(row.peer)): return false
	confirm_original.rpc()
	if not await until(func():return data()!=null and data()._ignited_incense_count==count and not data().is_busy(),20):
		return check(false,"expected committed incense count "+label)
	finish_reading.rpc(); await delay(2.0)
	return await expect_count(label,count)
func save_group(slot: int) -> bool:
	if not check(slot>=0 and slot<G.NUM_SAVE_SLOTS,"valid author save slot"): return false
	var answer: Array=[]
	session().get_node("MPSaves").save(slot,func(header,error):answer.assign([header,error]))
	if not check(await until(func():return not answer.is_empty(),30),"whole checkpoint callback"): return false
	print("VENUE_INCENSE_SAVE_RESULT slot=",slot," ",answer)
	return check(str(answer[1])=="" and str(answer[0])!="","whole checkpoint committed")
func run() -> void:
	roster=[1]; roster.append_array(multiplayer.get_peers()); roster.sort()
	if not check(players in [2,4],"supported full roster"): finish.rpc(false); return
	if not check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL),"normal tutorial bootstrap"): finish.rpc(false); return
	if not check(await until(func():return ready(TUTORIAL),80),"real initial party checkpoint"): finish.rpc(false); return
	entry.rpc()
	if not check(await until(func():return ready(HOTEL) and data()!=null and data()._ready_peers.size()==players-1,80),"hotel and full incense hello ACK"): finish.rpc(false); return
	if not await expect_count("initial",0): finish.rpc(false); return
	if not await ignite(false,1,"same_source_concurrent"): finish.rpc(false); return
	if not await save_group(1): finish.rpc(false); return
	if not await ignite(true,3,"different_sources_concurrent"): finish.rpc(false); return
	var old_world=weakref(Util.World())
	if not check(session().get_node("MPSaves").load_slot(1),"original whole checkpoint load accepted"): finish.rpc(false); return
	if not check(await until(func():return ready(HOTEL) and Util.World()!=old_world.get_ref() and data()!=null and data()._ready_peers.size()==players-1,80),"new restored World and full handshake"): finish.rpc(false); return
	if not await expect_count("restored_one_of_three",1): finish.rpc(false); return
	if not await place(false): finish.rpc(false); return
	open_original.rpc(); await delay(2.0)
	if not await collect("already_lit_private_reading"): finish.rpc(false); return
	for row in reports.values():
		if not check(not row.choice,"already-lit interaction offers no second ignition"): finish.rpc(false); return
	finish_reading.rpc(); await delay(1.0)
	if not await expect_count("repeat_does_not_increment",1): finish.rpc(false); return
	if not await ignite(true,3,"post_restore_new_sources"): finish.rpc(false); return
	if not await save_group(1): finish.rpc(false); return
	finish.rpc(not failed)
