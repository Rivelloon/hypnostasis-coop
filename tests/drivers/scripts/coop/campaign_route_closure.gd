extends "res://scripts/coop/full_campaign_material_fixture.gd"
## PRIVATE original-scene roundtrips. Initial map, ordinary inventory and
## safe door-side placement are fixtures, never earned campaign progress.
const Policy = preload("res://scripts/coop/story_transition_policy.gd")
const FOREST := "res://scenes/garden/deep_forest1.tscn"
const HIGHWAY := "res://scenes/highway/highway1.tscn"
const CLOCK := "res://scenes/world_clock/world_clock.tscn"
const FLOWER := "res://scenes/flower_field/flower_field.scn"
const APARTMENT := "res://scenes/apartment/apartment1.scn"
var baseline: Dictionary = {}
var arrival_path := ""

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	started = Time.get_ticks_msec()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--route-case="): case_name = arg.get_slice("=",1)
		elif arg.begins_with("--route-players="): players = int(arg.get_slice("=",1))
	if case_name == "": set_process(false); return
	TranslationServer.set_locale("zh_CN")
	print("ROUTE_SCOPE isolated original maps/callbacks; local safe placement and ordinary inventory setup; no earned route, combat, natural navigation or human playthrough claim")

func _process(_delta: float) -> void:
	if finished: return
	if Time.get_ticks_msec()-started > 600000: check(false,"fixture deadline"); finish(false); return
	var s = session()
	if s == null or not s.is_node_ready() or not s.is_online(): return
	if role == "": role = "host" if multiplayer.is_server() else "guest-"+str(multiplayer.get_unique_id())
	if not began and multiplayer.is_server() and multiplayer.get_peers().size() == players-1 and not s.get_node("CampaignAdmission").connection_pending():
		began = true
		run.call_deferred()

func check(ok: bool, label: String) -> bool:
	print("ROUTE_CHECK ","PASS " if ok else "FAIL ",role," ",label)
	failed = failed or not ok
	return ok

func travel() -> Node: return session().get_node("TravelCoordinator")
func nodes() -> Array: return Util.World().find_children("*","",true,false)
func door_to(destination: String) -> Node:
	for n in nodes():
		if n is DoorTeleport and n.destination_scene == destination: return n
	return null
func luna_circle() -> Node:
	for n in nodes():
		if n is TransformationCircle and n.drawn_symbol == TransformationCircle.Symbol.LUNA: return n
	return null
func telephone() -> Node:
	for n in nodes():
		if Policy.script_has(n,"res://scripts/puzzle_telephone.gd") and not n.undialable: return n
	return null

func floor_near(source: Node3D) -> bool:
	# Door origins can lie inside their opaque frame. This fixture exercises
	# the semantic callback, not aiming: require floor + a clear real capsule,
	# without mistaking the door's own geometry for an inaccessible NPC.
	var p = Util.Player()
	var collider = p.get_node("CollisionShape3D") as CollisionShape3D
	var space = p.get_world_3d().direct_space_state
	var local_shape = p.global_transform.affine_inverse() * collider.global_transform
	for radius in [.55,.85,1.2,1.8,2.4,3.0]:
		for step in range(24):
			var angle = TAU * float(step)/24.0
			var point = source.global_position + Vector3(cos(angle)*radius,0,sin(angle)*radius)
			var ray = PhysicsRayQueryParameters3D.create(point+Vector3.UP*2,point-Vector3.UP*4,32769)
			ray.exclude = [p.get_rid()]
			var hit = space.intersect_ray(ray)
			if hit.is_empty() or hit.normal.y < .7: continue
			var foot: Vector3 = hit.position + Vector3.UP*.06
			if foot.distance_to(source.global_position) > 4.0: continue
			var shape = PhysicsShapeQueryParameters3D.new()
			shape.shape = collider.shape
			shape.transform = Transform3D(p.global_basis,foot) * local_shape
			shape.collision_mask = p.collision_mask
			shape.exclude = [p.get_rid()]
			shape.margin = .01
			if not space.intersect_shape(shape,8).is_empty(): continue
			p.global_position = foot; p.velocity = Vector3.ZERO
			p._peak_fall_velocity_y = 0.0; p._airborne_velocity_y = 0.0; p._is_airborne = false
			print("ROUTE_FLOOR_FIXTURE ",role," ",foot," collider=",hit.collider.get_path())
			return true
	operation_error = "no original floor and clear standing capsule near "+str(source.get_path())
	return false

@rpc("authority","call_local","reliable")
func sample(id: int, label: String) -> void:
	var p = Util.Player()
	var inventory: Array = []
	for uuid in p.inventory_data.item_datas:
		var item = p.inventory_data.item_datas[uuid]
		inventory.append(JSON.stringify({"name":item.unique_name,"quantity":int(item.quantity),"grid":[item.grid_coord.x,item.grid_coord.y],"rotated":item.rotated,"equip_slot":item.equip_slot}))
	inventory.sort()
	var doors: Array = []
	var circles: Array = []
	for n in nodes():
		if n is DoorTeleport and n.destination_scene != "": doors.append({"path":str(Util.World().get_path_to(n)),"to":n.destination_scene,"arrival":n.destination_scene_door_path,"locked":n.is_locked,"blocked":n.is_blocked,"script":n.get_script().resource_path})
		if n is TransformationCircle: circles.append({"path":str(Util.World().get_path_to(n)),"symbol":int(n.drawn_symbol)})
	var dest = Util.World().get_node_or_null(NodePath(arrival_path)) if arrival_path != "" else null
	var row = {"role":role,"pid":str(saves().player_id),"scene":Util.World().scene_file_path,"ready":Ready.ready(session(),Util.World()),"dead":not p.alive(),"frozen":p.is_frozen(),"position":[p.global_position.x,p.global_position.y,p.global_position.z],"inventory":inventory,"keys":session().get_node("SharedProgress")._read_keychain(p),"operation_error":operation_error,"travel_busy":travel().is_busy(),"doors":doors,"circles":circles,"arrival_distance":p.global_position.distance_to(dest.global_position) if dest is Node3D else -1.0}
	row["save_ready"] = settled()
	row["save_gate"] = {"saving":saves().saving(),"loading":saves().loading(),"travel":saves()._travel_busy(),"inventory":saves()._inventory_busy(),"equipment":session().get_node("SharedItems").ready_for_checkpoint()}
	print("ROUTE_SAMPLE ",label," ",JSON.stringify(row))
	var file = FileAccess.open("user://route_"+label+".json",FileAccess.WRITE)
	file.store_string(JSON.stringify(row)); file.close()
	if multiplayer.is_server(): reports[1] = row
	else: report.rpc_id(1,id,row)

@rpc("authority","call_local","reliable")
func command(action: String, path: String = "") -> void:
	var n = Util.World().get_node_or_null(NodePath(path)) if path != "" else null
	match action:
		"position":
			while n != null and not n is Node3D: n = n.get_parent()
			if n == null: operation_error = "missing spatial source "+path; return
			if Util.Player().is_on_floor() and Util.Player().global_position.distance_to(n.global_position) < 3.5:
				print("ROUTE_EXISTING_LEGAL_FLOOR ",role," ",path)
			else: floor_near(n)
		"interact":
			print("ROUTE_ORIGINAL_INTERACT ",role," ",path)
			n.interact()
		"confirm_door":
			clear_dialogue()
			n.emit("enter_confirmed")
		"luna":
			print("ROUTE_ORIGINAL_LUNA ",role," ",path)
			n.emit("luna_touch")
		"telephone":
			print("ROUTE_ORIGINAL_TELEPHONE ",role," original 212 sequence with original timers")
			n.interact(2); n.interact(1); n.interact(2)
		"vote": travel().vote(true)
		"decline": travel().vote(false)
		"arrival": arrival_path = path
		"clock_fall":
			Util.World()._on_teleport_area_body_entered(Util.Player())
			var nearest = INF
			for point in Util.World().respawn_positions.get_children(): nearest = minf(nearest,Util.Player().global_position.distance_to(point.global_position))
			check(nearest < .01,"original clock fall callback returns this player to authored point")

func inventories_match() -> bool:
	for row in reports.values():
		if not check(baseline.has(row.pid) and row.inventory == baseline[row.pid].inventory and row.keys == baseline[row.pid].keys,"personal item names/counts/layout and shared keys preserved "+row.role): return false
	return true

func settled() -> bool:
	return not saves().saving() and not saves().loading() and not saves()._travel_busy() and not saves()._anyone_arriving() and not saves()._inventory_busy() and session().get_node("SharedItems").ready_for_checkpoint()

func cross(source: Node, destination: String, peer: int, action: String = "interact", test_decline: bool = false) -> bool:
	if not check(source != null,"authored route source exists to "+destination): return false
	var path = str(Util.World().get_path_to(source))
	var source_scene: String = Util.World().scene_file_path
	var dest_path: String = str(source.destination_scene_door_path) if source is DoorTeleport else ""
	if source is DoorTeleport:
		if not check(not source.is_locked and not source.is_blocked,"original door qualification is open "+path): return false
	command.rpc("position",path); await delay(.4)
	if not await collect("before_"+destination.get_file().get_basename()): return false
	if not check(await until(settled,15),"departure checkpoint admission idle"): return false
	command.rpc_id(peer,action,path)
	if source is DoorTeleport and not source.confirm_enter_messages.is_empty():
		await delay(.3)
		command.rpc_id(peer,"confirm_door",path)
	if action != "telephone":
		if not check(await until(func():return travel()._phase == "voting",8),"original interaction opens whole-team consent"): return false
		if test_decline:
			command.rpc_id(1,"decline")
			if not check(await until(func():return not travel().is_busy(),5) and Util.World().scene_file_path == source_scene,"declined departure retains source world"): return false
			command.rpc_id(peer,action,path)
			if source is DoorTeleport and not source.confirm_enter_messages.is_empty():
				await delay(.3); command.rpc_id(peer,"confirm_door",path)
			if not check(await until(func():return travel()._phase == "voting",8),"declined route can be requested again"): return false
		var last: int = int(roster.back())
		for member in roster:
			if member != last: command.rpc_id(int(member),"vote")
		await delay(.35)
		if not check(Util.World().scene_file_path == source_scene and travel()._phase == "voting","last unready member prevents departure"): return false
		command.rpc_id(last,"vote")
	if not check(await until(func():return ready(destination),75),"entire party reaches "+destination): return false
	command.rpc("arrival",dest_path)
	await delay(.3)
	if not await collect("arrived_"+destination.get_file().get_basename()): return false
	for row in reports.values():
		if not check(row.ready and not row.frozen and not row.travel_busy,"arrival barrier released with control "+row.role): return false
		if dest_path != "" and not check(row.arrival_distance >= 0 and row.arrival_distance < 8.0,"authored destination door proximity "+row.role): return false
	return inventories_match()

func checkpoint_roundtrip(scene: String) -> bool:
	if not await all_save_ready(): return false
	if not await save_group(1): return false
	if not await restore_group(1,scene): return false
	await delay(.4)
	if not await collect("restored_"+scene.get_file().get_basename()): return false
	return inventories_match()

func all_save_ready() -> bool:
	var stable := 0
	for attempt in range(30):
		if not await collect("save_admission_"+str(attempt)): return false
		var all_ready := true
		for row in reports.values(): all_ready = all_ready and bool(row.save_ready)
		stable = stable+1 if all_ready else 0
		if stable >= 3: return check(true,"every endpoint save gate settled")
		await delay(.2)
	return check(false,"every endpoint save gate settled")

func run() -> void:
	roster = [1]
	for peer in multiplayer.get_peers(): roster.append(peer)
	if not check(case_name in ["forest","highway","clock","flower"],"known bounded route family"): finish(false); return
	if not check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL),"normal tutorial bootstrap"): finish(false); return
	if not check(await until(func():return ready(TUTORIAL),80),"real initial whole-party checkpoint"): finish(false); return
	var start_scene: String = {"forest":FOREST,"highway":HIGHWAY,"clock":CLOCK,"flower":DARK}[case_name]
	_fixture_entry.rpc(start_scene)
	if not check(await until(func():return ready(start_scene),75),"declared source scene ready"): finish(false); return
	give_fixture.rpc("gauze")
	give_fixture.rpc_id(int(roster.back()),"gauze")
	if case_name == "flower": give_fixture.rpc_id(int(roster.back()),"flower_brooch")
	await delay(.7)
	if not await collect("baseline"): finish(false); return
	for row in reports.values(): baseline[row.pid] = row.duplicate(true)
	var destinations: Array = []
	match case_name:
		"forest": destinations = ["res://scenes/community_center/community_center1.tscn","res://scenes/garden/garden3.scn"]
		"highway": destinations = ["res://scenes/slaughterhouse/slaughterhouse3a.scn",DARK]
		"clock":
			command.rpc("clock_fall"); await delay(.3)
			destinations = [DARK,"res://scenes/cave/cave4.scn"]
		"flower":
			if not await checkpoint_roundtrip(DARK): finish(false); return
			var previous_hash = FileAccess.get_sha256(saves().mp_path(1))
			if not await cross(luna_circle(),FLOWER,int(roster.back()),"luna",true): finish(false); return
			var refusal: Array = []
			saves().save(1,func(header,error):refusal.assign([header,error]))
			if not check(await until(func():return not refusal.is_empty(),10) and refusal[1] == "unsupported_scene","author unfinished flower area rejects save explicitly"): finish(false); return
			if not check(FileAccess.get_sha256(saves().mp_path(1)) == previous_hash,"unsupported area did not overwrite earlier valid party checkpoint"): finish(false); return
			if not await cross(luna_circle(),DARK,1,"luna"): finish(false); return
	for destination in destinations:
		if not await cross(door_to(destination),destination,int(roster.back()),"interact",true): finish(false); return
		if not await checkpoint_roundtrip(destination): finish(false); return
		if not await cross(door_to(start_scene),start_scene,1): finish(false); return
	if case_name == "highway":
		if not await cross(door_to(APARTMENT),APARTMENT,int(roster.back())): finish(false); return
		if not await cross(telephone(),HIGHWAY,int(roster.back()),"telephone"): finish(false); return
	if not await checkpoint_roundtrip(start_scene): finish(false); return
	finish(not failed)

@rpc("authority","call_local","reliable")
func _finish(ok: bool) -> void:
	if finished: return
	finished = true
	print("ROUTE_FINAL ",role," ",ok and not failed)
	await delay(.5)
	get_tree().quit(0 if ok and not failed else 2)
