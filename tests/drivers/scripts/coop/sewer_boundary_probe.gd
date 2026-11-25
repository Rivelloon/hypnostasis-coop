extends Node
## PRIVATE finite continuation helper. No movement/teleport/scene/flag/HP edits.
## Observe mode restores the exact real party checkpoint and reads geometry.
## Door modes are usable only once the actor has actually reached that door.
const Ready = preload("res://scripts/coop/world_readiness.gd")
const LOWER := "res://scenes/sewer/sewer2a.tscn"
const C := "res://scenes/sewer/sewer3.tscn"
const SULFUR := "res://scenes/sulfur_pit/sulfur_pit1.tscn"
const DOORS := "ViewportContainer/Viewport/NavigationRegion3D/Doors/"
var mode := ""
var slot := 4
var born := 0
var began := false
var finished := false
var auto_vote := false
var reports := {}
var sample_id := 0
var roster: Array = []

func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--sewer-continuation="): mode=arg.get_slice("=",1)
		elif arg.begins_with("--sewer-resume-slot="): slot=int(arg.get_slice("=",1))
	if mode=="": set_process(false); return
	process_mode=Node.PROCESS_MODE_ALWAYS; born=Time.get_ticks_msec()
func session() -> Node: return get_node_or_null("/root/MPSession")
func saves() -> Node: return session().get_node("MPSaves")
func delay(t: float) -> void: await get_tree().create_timer(t,true).timeout
func until(predicate: Callable, seconds: float) -> bool:
	var end=Time.get_ticks_msec()+int(seconds*1000)
	while Time.get_ticks_msec()<end:
		if predicate.call(): return true
		await delay(0.05)
	return false
func ready(scene: String) -> bool:
	if session()==null or Util.World()==null or Util.World().scene_file_path!=scene: return false
	if multiplayer.is_server() and session().peers_in_scene().size()!=1: return false
	return Ready.ready(session(),Util.World()) and not get_tree().paused
func _process(_delta: float) -> void:
	if finished: return
	if Time.get_ticks_msec()-born>290000:
		finish("FAIL_TIMEOUT",2); return
	var s=session()
	if s==null or not s.is_online(): return
	if auto_vote:
		var travel=s.get_node("TravelCoordinator")
		if travel._phase=="voting" and not travel._local_voted: travel.vote(true)
	if began or not multiplayer.is_server() or not Util.is_in_main_menu(): return
	if multiplayer.get_peers().size()!=1 or saves()._peer_ids.size()!=1 or s.get_node("CampaignAdmission").connection_pending(): return
	began=true; run.call_deferred()
@rpc("authority","call_local","reliable")
func finish(label: String, code: int) -> void:
	finished=true; print("SEWER_BOUNDARY_RESULT ",label); get_tree().quit(code)
@rpc("authority","call_local","reliable")
func enable_vote() -> void: auto_vote=true
func run() -> void:
	print("SEWER_BOUNDARY_SCOPE exact whole-party input; observe has no locomotion; door modes use original aimed Input only when already nearby; no natural corridor completion inferred")
	roster=[1]; roster.append_array(multiplayer.get_peers())
	if mode not in ["observe","door-c","door-sulfur"] or slot<0 or slot>=G.NUM_SAVE_SLOTS:
		finish.rpc("FAIL_ARGS",2); return
	var initial=C if mode=="door-sulfur" else LOWER
	if not saves().load_slot(slot): finish.rpc("FAIL_CHECKPOINT_REJECTED",2); return
	if not await until(func():return ready(initial),90): finish.rpc("FAIL_RESTORE_READINESS",2); return
	if not await collect("restored",mode=="observe"): finish.rpc("FAIL_PARTY_OBSERVATION",2); return
	if mode=="observe":
		# These observations intentionally do not assert route reachability.
		finish.rpc("OBSERVED_ONLY_NOT_ROUTE_PASS",0); return
	var path=DOORS+("DoorSewerB3" if mode=="door-c" else "DoorSewerB3East")
	var expected=C if mode=="door-c" else SULFUR
	var target=Util.World().get_node_or_null(path)
	var p=Util.Player()
	if target==null or p==null or not p.alive() or p.is_frozen() or p.is_reading_messages() or p.global_position.distance_to(target.global_position)>3.0:
		finish.rpc("STOP_NOT_AT_AUTHORED_DOOR",3); return
	if target.is_locked or target.is_blocked or target.destination_scene!=expected:
		finish.rpc("STOP_ORIGINAL_DOOR_QUALIFICATION",3); return
	enable_vote.rpc()
	if not await original_use(target): finish.rpc("STOP_ORIGINAL_TARGET_NOT_SELECTED",3); return
	if not await until(func():return ready(expected),70):
		await collect("door_incomplete",false); finish.rpc("FAIL_ORIGINAL_DOOR_TRANSITION",2); return
	if not await collect("actual_arrival",false): finish.rpc("FAIL_ARRIVAL_OBSERVATION",2); return
	var output_slot=0 if mode=="door-c" else 1
	var result: Array=[]
	saves().save(output_slot,func(header,error):result.assign([header,error]))
	if not await until(func():return not result.is_empty(),25) or str(result[1])!="":
		finish.rpc("FAIL_WHOLE_SAVE",2); return
	var old_world=weakref(Util.World())
	if not saves().load_slot(output_slot): finish.rpc("FAIL_OUTPUT_RESTORE",2); return
	if not await until(func():return ready(expected) and Util.World()!=old_world.get_ref(),70): finish.rpc("FAIL_OUTPUT_RESTORE_READINESS",2); return
	if not await collect("whole_arrival_reload",false): finish.rpc("FAIL_RELOAD_OBSERVATION",2); return
	finish.rpc("ORIGINAL_DOOR_AND_WHOLE_RESTORE_PASS",0)

func original_use(target: Node3D) -> bool:
	var p=Util.Player()
	var aims: Array[Vector3]=[target.global_position]
	for child in target.get_children():
		if child is CollisionShape3D: aims.push_front(child.global_position)
	for point in aims:
		var direction: Vector3=point-p.eye.global_position
		p.eye.global_rotation.y=atan2(-direction.x,-direction.z)
		await get_tree().physics_frame; await get_tree().physics_frame
		direction=point-p.cam.global_position
		p.cam.rotation.x=atan2(direction.y,Vector2(direction.x,direction.z).length())
		await get_tree().physics_frame; await get_tree().physics_frame
		p.shapecast_interact.force_shapecast_update(); p.shapecast_item.force_shapecast_update()
		var found=p._find_interact_target()
		print("SEWER_ORIGINAL_TARGET ",str(found.get_path()) if found!=null else "none")
		if found!=target: continue
		var event=InputEventAction.new(); event.action="use"; event.pressed=true
		Input.parse_input_event(event); await delay(0.12)
		event=InputEventAction.new(); event.action="use"; event.pressed=false; Input.parse_input_event(event)
		return true
	return false

func floor_sample(point: Vector3, depth: float) -> Dictionary:
	var p=Util.Player()
	var ray=PhysicsRayQueryParameters3D.create(point,point-Vector3.UP*depth,32769)
	ray.exclude=[p.get_rid()]
	var hit=p.get_world_3d().direct_space_state.intersect_ray(ray)
	var row={"from":point,"to":point-Vector3.UP*depth,"hit":not hit.is_empty()}
	if hit.is_empty(): return row
	row.position=hit.position; row.normal=hit.normal; row.collider=str(hit.collider.get_path())
	# Capsule fit is local clearance only. It does not establish a path to it.
	var query=PhysicsShapeQueryParameters3D.new()
	query.shape=p.collision_standing.shape
	query.transform=p.collision_standing.global_transform
	query.transform.origin+=hit.position+Vector3.UP*0.04-p.global_position
	query.collision_mask=32769; query.exclude=[p.get_rid()]; query.margin=0.001
	var overlaps=p.get_world_3d().direct_space_state.intersect_shape(query,4)
	row.standing_clear=overlaps.is_empty(); row.overlap=[]
	for overlap in overlaps: row.overlap.append(str(overlap.collider.get_path()))
	return clean(row)
func door_state(node: Node3D) -> Dictionary:
	var p=Util.Player()
	var row={"path":str(Util.World().get_path_to(node)),"script":node.get_script().resource_path,"position":node.global_position,"body_distance":p.global_position.distance_to(node.global_position),"side_dot":(p.global_position-node.global_position).dot(node.global_transform.basis.z)}
	for field in ["is_locked","is_blocked","blocked_type","enter","destination_scene","destination_scene_door_path","destination_position_offset","transition_time","event_only"]:
		if field in node: row[field]=node.get(field)
	if "key" in node: row.key=node.key.unique_name if node.key!=null else ""
	if "destination_door" in node: row.local_destination=str(node.destination_door.get_path()) if is_instance_valid(node.destination_door) else ""
	return clean(row)
@rpc("authority","call_local","reliable")
func sample(id: int,label: String,geometry: bool) -> void:
	var p=Util.Player(); var world=Util.World()
	var row={"peer":multiplayer.get_unique_id(),"scene":world.scene_file_path if world!=null else "","ready":Ready.ready(session(),world),"alive":p!=null and p.alive(),"health":p.get_health() if p!=null else -1,"position":p.global_position if p!=null else Vector3.ZERO,"frozen":p.is_frozen() if p!=null else true,"doors":{},"floor":{},"camera":"","vicar_defeated":Util.has_defeated_vicar()}
	if p!=null and world!=null:
		var camera=p.get_viewport().get_camera_3d(); row.camera=str(camera.get_path()) if camera!=null else ""
		for node in world.find_children("*","",true,false):
			if node is DoorTeleport: row.doors[str(world.get_path_to(node))]=door_state(node)
		if geometry:
			row.floor.local=[]
			row.floor.local.append(floor_sample(p.global_position+Vector3.UP*0.6,3.0))
			for i in 8:
				row.floor.local.append(floor_sample(p.global_position+Vector3(cos(TAU*i/8.0)*1.2,0.6,sin(TAU*i/8.0)*1.2),3.0))
			# Exactly 18 source-bounded gap stations, no flood fill/nav search.
			for zone in ["bend","hall"]:
				row.floor[zone]=[]
				for x in ([20.0,22.0,24.0] if zone=="bend" else [24.0,26.0,28.0]):
					for z in ([-10.0,-7.0,-4.0] if zone=="bend" else [10.0,15.0,20.0]):
						row.floor[zone].append(floor_sample(Vector3(x,-21.5,z),14.0))
		var barrier=world.get_node_or_null("NPCs/StaticBody3D")
		if world.scene_file_path==SULFUR and barrier!=null:
			row.mine_barrier={"visible":barrier.visible,"process_mode":barrier.process_mode,"collision_layer":barrier.collision_layer}
			row.pickaxes={}
			if "pickaxe_group" in world and world.pickaxe_group!=null:
				for pickaxe in world.pickaxe_group.get_children():
					if "is_enabled" in pickaxe: row.pickaxes[str(world.get_path_to(pickaxe))]=pickaxe.is_enabled
	row=clean(row)
	var file=FileAccess.open("user://SEWER_BOUNDARY_"+label+".json",FileAccess.WRITE)
	if file!=null: file.store_string(JSON.stringify(row,"  ")); file.close()
	print("SEWER_BOUNDARY_SAMPLE ",JSON.stringify(row))
	if DisplayServer.get_name()!="headless":
		await RenderingServer.frame_post_draw
		if Util.Player()==p: p.get_viewport().get_texture().get_image().save_png("user://SEWER_BOUNDARY_"+label+".png")
	if multiplayer.is_server(): reports[1]=row
	else: report.rpc_id(1,id,row)
@rpc("any_peer","call_remote","reliable")
func report(id: int,row: Dictionary) -> void:
	var peer=multiplayer.get_remote_sender_id()
	if multiplayer.is_server() and id==sample_id and peer in roster: reports[peer]=row
func collect(label: String,geometry: bool) -> bool:
	sample_id+=1; reports.clear(); sample.rpc(sample_id,label,geometry)
	if not await until(func():return reports.size()==2,6): return false
	for row in reports.values():
		if not row.ready or not row.alive or row.scene!=Util.World().scene_file_path: return false
	print("SEWER_BOUNDARY_PARTY ",label," ",JSON.stringify(reports))
	return true
func clean(value: Variant) -> Variant:
	if value is Vector3: return [value.x,value.y,value.z]
	if value is Dictionary:
		var result={}
		for key in value: result[str(key)]=clean(value[key])
		return result
	if value is Array:
		var result=[]
		for child in value: result.append(clean(child))
		return result
	return value
