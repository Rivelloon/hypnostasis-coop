extends Node
## PRIVATE original-geometry/author-chain fixture. No NPC or completion writes.
const Ready = preload("res://scripts/coop/world_readiness.gd")
const TUTORIAL := "res://scenes/transition/tutorial.tscn"
const MAP := "res://scenes/abyss/abyss2.tscn"
const AREA := "ViewportContainer/Viewport/TriggerArea"
const BUTTON := "ViewportContainer/Viewport/NavigationRegion3D/Map/abyss2/abyss_button_"
var enabled := false
var players := 2
var role := ""
var started := 0
var began := false
var finished := false
var failed := false
var operation_error := ""
var roster: Array = []
var reports: Dictionary = {}
var sample_id := 0
var observations: Dictionary = {}
var placement: Dictionary = {}

func _ready() -> void:
	process_mode=Node.PROCESS_MODE_ALWAYS
	for arg in OS.get_cmdline_user_args():
		if arg=="--late-case=abyss2": enabled=true
		elif arg.begins_with("--late-players="): players=int(arg.get_slice("=",1))
	if not enabled: set_process(false); return
	started=Time.get_ticks_msec()
	print("ABYSS2_SCOPE ISOLATED_ORIGINAL_MECHANISM fixture map/floor placement; actual body entry and original button.interact; no AI/HP/death/disabled/counter assignment")
func session() -> Node: return get_node_or_null("/root/MPSession")
func saves() -> Node: return session().get_node("MPSaves")
func area(side: String) -> Node: return Util.World().get_node(AREA+side.capitalize())
func button(side: String) -> Node: return Util.World().get_node(BUTTON+side)
func delay(seconds: float) -> void: await get_tree().create_timer(seconds,true).timeout
func check(ok: bool,label: String) -> bool:
	print("ABYSS2_CHECK ","PASS " if ok else "FAIL ",role," ",label)
	failed=failed or not ok
	return ok
func until(predicate: Callable, seconds: float=20.0) -> bool:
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
	if Time.get_ticks_msec()-started>240000: finish(false); return
	var s=session()
	if s==null or not s.is_node_ready() or not s.is_online(): return
	if role=="": role="host" if multiplayer.is_server() else "guest-"+str(multiplayer.get_unique_id())
	if not began and multiplayer.is_server() and multiplayer.get_peers().size()==players-1 and not s.get_node("CampaignAdmission").connection_pending(): began=true; run.call_deferred()

@rpc("authority","call_local","reliable")
func fixture_scene() -> void:
	print("ABYSS2_SCENE_FIXTURE after real tutorial initial checkpoint; bypass route only")
	Util.change_to_scene(MAP,"",true)

func floor_at(point: Vector3) -> bool:
	var player=Util.Player()
	var query=PhysicsRayQueryParameters3D.create(point+Vector3.UP*3,point-Vector3.UP*8,32769)
	query.exclude=[player.get_rid()]
	var hit=player.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty() or hit.normal.y<.7:
		operation_error="no genuine safe floor: "+str(point)
		return false
	player.global_position=hit.position+Vector3.UP*.04
	player.velocity=Vector3.ZERO
	player._peak_fall_velocity_y=0.0; player._airborne_velocity_y=0.0; player._is_airborne=false
	print("ABYSS2_POSITION_FIXTURE ",role," floor=",hit.position," collider=",hit.collider.get_path())
	return true

func floor_near_button(source: Node3D) -> bool:
	var p = Util.Player()
	var collider = p.get_node_or_null("CollisionShape3D") as CollisionShape3D
	if collider == null or not (collider.shape is CapsuleShape3D):
		operation_error = "actual Player standing capsule unavailable"
		return false
	var space = p.get_world_3d().direct_space_state
	var local_shape = p.global_transform.affine_inverse() * collider.global_transform
	var ids: Array = [1]
	for peer in multiplayer.get_peers(): ids.append(peer)
	ids.sort()
	var offset = maxi(0,ids.find(multiplayer.get_unique_id())) * 4
	var rejected: Dictionary = {"floor":0,"height":0,"capsule":0,"sight":0}
	# Sample only a small ring around the actual, currently placed NPC/door.
	# Abyss buttons are high on walls; admit original actor+UP interaction range.
	for radius in [0.8,1.2,1.8,2.4,3.0]:
		for step in range(16):
			var angle = TAU * float((step+offset)%16) / 16.0
			var point = source.global_position + source.global_basis.orthonormalized() * Vector3(cos(angle)*radius,0,sin(angle)*radius)
			var q = PhysicsRayQueryParameters3D.create(point+Vector3.UP*1.5,point-Vector3.UP*4.0,32769)
			q.exclude = [p.get_rid()]
			var hit = space.intersect_ray(q)
			if hit.is_empty() or hit.normal.y < 0.7:
				rejected.floor += 1; continue
			var foot = hit.position + Vector3.UP*0.06
			if absf(foot.y-source.global_position.y)>3.6 or (foot+Vector3.UP).distance_to(source.global_position)>4.2:
				rejected.height += 1; continue
			var shape_query = PhysicsShapeQueryParameters3D.new()
			shape_query.shape = collider.shape
			shape_query.transform = Transform3D(p.global_basis,foot) * local_shape
			shape_query.collision_mask = p.collision_mask
			shape_query.exclude = [p.get_rid()]
			shape_query.margin = 0.01
			if not space.intersect_shape(shape_query,8).is_empty():
				rejected.capsule += 1; continue
			var sight = PhysicsRayQueryParameters3D.create(foot+Vector3.UP,source.global_position,32769)
			sight.exclude = [p.get_rid()]
			if source is CollisionObject3D: sight.exclude = [p.get_rid(),source.get_rid()]
			var sight_hit=space.intersect_ray(sight)
			# The original button has a layer-1 solid child under its layer-8
			# interactive root. Hitting that visible button surface is success,
			# not an occluding wall. Other geometry still rejects the candidate.
			if not sight_hit.is_empty() and sight_hit.collider!=source and not source.is_ancestor_of(sight_hit.collider):
				print("ABYSS2_PLACEMENT_OCCLUDER ",sight_hit.collider.get_path()," candidate=",foot)
				rejected.sight += 1; continue
			if not sight_hit.is_empty(): print("ABYSS2_SIGHT_TARGET_SURFACE ",sight_hit.collider.get_path())
			p.global_position = foot
			p.velocity = Vector3.ZERO
			p._peak_fall_velocity_y=0.0; p._airborne_velocity_y=0.0; p._is_airborne=false
			print("ABYSS2_POSITION_FIXTURE ",role," target=",source.get_path()," floor=",hit.position," collider=",hit.collider.get_path()," capsule_clear=true rejected=",rejected)
			return true
	# Individual rejected probes are expected, not a permanent operation failure.
	# Exhausting the entire bounded search is a failure and cannot be erased later.
	operation_error = "no floor + clear actual capsule + sight within target ring " + str(source.get_path()) + " rejected=" + str(rejected)
	return false

@rpc("authority","call_local","reliable")
func at_area(side: String) -> void:
	var shape=area(side).get_node("CollisionShape3D")
	var ok=floor_at(shape.global_position)
	placement={"kind":"area","side":side,"ok":ok}
	print("ABYSS2_PLACEMENT_ACK ",role," ",placement," error=",operation_error)
@rpc("authority","call_local","reliable")
func at_button(side: String) -> void:
	var control=button(side)
	var ok=floor_near_button(control)
	placement={"kind":"button","side":side,"ok":ok,"distance":(Util.Player().global_position+Vector3.UP).distance_to(control.global_position)}
	print("ABYSS2_PLACEMENT_ACK ",role," ",placement," error=",operation_error)
@rpc("authority","call_local","reliable")
func press(side: String) -> void:
	if operation_error!="" or not placement.get("ok",false) or placement.get("side","")!=side or placement.get("kind","")!="button":
		print("ABYSS2_FIXTURE_REJECT_PRESS ",role," placement=",placement," error=",operation_error); return
	print("ABYSS2_ORIGINAL_BUTTON ",role," ",side," distance=",(Util.Player().global_position+Vector3.UP).distance_to(button(side).global_position)," time=",Time.get_ticks_usec())
	button(side).interact()

func observe_event(side: String, kind: String, original: Callable) -> void:
	observations[side][kind]+=1
	observations[side].events.append({"kind":kind,"time":Time.get_ticks_usec()})
	if original.is_valid(): original.call()
func body_seen(body: Node3D, side: String) -> void:
	if body==Util.Player(): observations[side].bodies+=1
func animation_seen(animation: String, side: String) -> void:
	var a=area(side).get_node("AnimtionPlayer")
	observations[side].animations.append({"name":animation,"speed":a.get_playing_speed(),"time":Time.get_ticks_usec()})
@rpc("authority","call_local","reliable")
func observe() -> void:
	observations.clear()
	for side in ["left","right"]:
		observations[side]={"enter":0,"release":0,"bodies":0,"events":[],"animations":[]}
		var a=area(side)
		var enter=a.event_entered
		var release=button(side).get_node("EventEmit/EventGatesDown")
		enter.set_callback(observe_event.bind(side,"enter",enter._callback))
		release.set_callback(observe_event.bind(side,"release",release._callback))
		a.body_entered.connect(body_seen.bind(side))
		a.get_node("AnimtionPlayer").animation_started.connect(animation_seen.bind(side))

func side_state(side: String) -> Dictionary:
	var a=area(side)
	var actor_states: Dictionary={}
	for actor in Util.World().get_node("NPCs/Ambush"+side.capitalize()).get_children():
		if actor is NPCBase: actor_states[actor.name]={"dead":actor.dead(),"state":actor._npc_state,"health":actor._health}
	var gates: Dictionary={}
	for child in a.get_children():
		if child.name.begins_with("abyss_gate_"): gates[child.name]=[child.position.x,child.position.y,child.position.z]
	return {"disabled":a._disabled,"epoch":a._epoch,"block_process":a.get_node("Block").process_mode,"block_physics":a.get_node("Block").physics_interpolation_mode,"release_once":button(side).get_node("EventEmit/EventGatesDown")._disabled,"gates":gates,"actors":actor_states,"observed":observations.get(side,{})}
@rpc("authority","call_local","reliable")
func sample(id: int,label: String) -> void:
	var row={"role":role,"scene":Util.World().scene_file_path,"health":Util.Player().get_health(),"dead":not Util.Player().alive(),"operation_error":operation_error,"placement":placement.duplicate(true),"left":side_state("left"),"right":side_state("right")}
	var file=FileAccess.open("user://abyss2_"+label+".json",FileAccess.WRITE)
	file.store_string(JSON.stringify(row)); file.close()
	if multiplayer.is_server(): reports[1]=row
	else: report.rpc_id(1,id,row)
@rpc("any_peer","call_remote","reliable")
func report(id: int,row: Dictionary) -> void:
	if multiplayer.is_server() and id==sample_id and multiplayer.get_remote_sender_id() in roster: reports[multiplayer.get_remote_sender_id()]=row
func collect(label: String) -> bool:
	sample_id+=1; reports.clear(); sample.rpc(sample_id,label)
	if not check(await until(func():return reports.size()==players,5),"all reports "+label): return false
	print("ABYSS2_SNAPSHOT ",label," ",JSON.stringify(reports))
	for row in reports.values():
		if not check(row.operation_error=="" and not row.dead,"actual fixture floor/body alive "+row.role): return false
	return true

func check_released(side: String) -> bool:
	for row in reports.values():
		var state=row[side]
		if not check(state.disabled and state.block_process==Node.PROCESS_MODE_DISABLED and state.release_once,"released original area/block/one-shot on "+row.role): return false
		for actor in state.actors.values():
			if not check(actor.dead,"original release NPCSched.DEAD applied (not driver kill)"): return false
	return true

func run() -> void:
	roster=[1]
	for peer in multiplayer.get_peers(): roster.append(peer)
	if not check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL),"normal tutorial bootstrap"): finish(false); return
	if not check(await until(func():return ready(TUTORIAL),80),"real initial whole checkpoint"): finish(false); return
	fixture_scene.rpc()
	if not check(await until(func():return ready(MAP),80),"all real abyss2 worlds ready"): finish(false); return
	if not check(await until(func():return area("left")._nonces.size()==players-1 and area("right")._nonces.size()==players-1,15),"both area nonces bound"): finish(false); return
	observe.rpc(); await delay(.2)
	if not await collect("initial"): finish(false); return
	for row in reports.values():
		if not check(not row.left.disabled and not row.right.disabled,"fresh original one-shot state"): finish(false); return
	# Real overlapping player bodies enter the same left Area. Its author event
	# must execute once on host, while NWS replays consequences on other peers.
	at_area.rpc("left")
	if not check(await until(func():return int(observations.left.enter)==1,10),"one authoritative original entry chain"): finish(false); return
	at_button.rpc("left"); await delay(.1)
	if not await collect("left_button_placement"): finish(false); return
	for row in reports.values():
		if not check(row.placement.get("ok",false) and row.placement.get("kind","")=="button" and row.placement.get("side","")=="left" and float(row.placement.get("distance",999))<=4.2,"fixture left button placement ACK before original interaction"): finish(false); return
	press.rpc("left")
	if not check(await until(func():return button("left").get_node("EventEmit/EventGatesDown")._disabled and not area("left").get_node("AnimtionPlayer").is_playing(),12),"original reverse animation finishes"): finish(false); return
	await delay(.4)
	if not await collect("left_enter_then_release") or not check_released("left"): finish(false); return
	if not check(reports[1].left.observed.enter==1 and reports[1].left.observed.release==1,"one host entry and one one-shot release despite simultaneous requests"): finish(false); return
	# Put host beside right release button first, then race the already prepared
	# original button interaction against guest real body entry. Order may differ
	# by network delivery; final released state cannot be re-raised afterwards.
	at_button("right")
	if not check(operation_error=="" and placement.get("ok",false),"fixture host right button placement before race"): finish(false); return
	await delay(.1)
	for peer in multiplayer.get_peers(): at_area.rpc_id(peer,"right")
	press("right")
	if not check(await until(func():return button("right").get_node("EventEmit/EventGatesDown")._disabled and not area("right").get_node("AnimtionPlayer").is_playing(),12),"right competing original release completes"): finish(false); return
	# Move out and physically re-enter after release, including host, to detect
	# stale entered requests. This cannot write the original trigger flag.
	at_button.rpc("right"); await delay(.1)
	if not await collect("right_reentry_start_placement"): finish(false); return
	at_area.rpc("right"); await delay(1.0)
	if not await collect("right_release_vs_enter") or not check_released("right"): finish(false); return
	if not check(int(reports[1].right.observed.enter)<=1 and reports[1].right.observed.release==1,"race has at most one entry and exactly one authoritative release"): finish(false); return
	for row in reports.values():
		if not check(row.right.observed.bodies>0,"actual body-entered signal observed after release on "+row.role): finish(false); return
	var before=reports.duplicate(true)
	var result: Array=[]
	saves().save(1,func(header,error):result.assign([header,error]))
	if not check(await until(func():return not result.is_empty(),30) and str(result[1])=="","whole checkpoint saved after both author chains"): finish(false); return
	var old=weakref(Util.World())
	if not check(saves().load_slot(1),"whole checkpoint load accepted"): finish(false); return
	if not check(await until(func():return ready(MAP) and Util.World()!=old.get_ref(),75),"fresh original World whole restoration"): finish(false); return
	await delay(.8)
	if not await collect("restored") or not check_released("left") or not check_released("right"): finish(false); return
	for peer in roster:
		for side in ["left","right"]:
			if not check(reports[peer][side].gates==before[peer][side].gates,"original released gate poses survive full checkpoint"): finish(false); return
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
	print("ABYSS2_FINAL ",role," ",ok and not failed)
	await delay(.5); get_tree().quit(0 if ok and not failed else 2)
