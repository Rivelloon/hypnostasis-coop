extends "res://scripts/coop/full_campaign_material_fixture.gd"
## PRIVATE physical trigger / real reader / authored camera-chain fixture.
const CAVE := "res://scenes/cave/cave1.tscn"
var start_count := 0
var end_count := 0
var chain_started := 0
var chain_ended := 0
var body_entries := 0
var home := Vector3.ZERO
func _ready() -> void:
	process_mode=Node.PROCESS_MODE_ALWAYS
	started=Time.get_ticks_msec()
	var enabled=false
	for arg in OS.get_cmdline_user_args():
		if arg=="--late-case=cave_intro":enabled=true
		elif arg.begins_with("--late-players="):players=int(arg.get_slice("=",1))
	if not enabled:set_process(false);return
	TranslationServer.set_locale("zh_CN")
	case_name="cave_intro"
	print("CAVE_INTRO_SCOPE ISOLATED_ORIGINAL_CHAIN real tutorial checkpoint; explicit cave and safe position fixtures; original reader API; no completion/AI/HP changes")
func intro() -> Node:return Util.World().get_node("NPCs/TriggerArea")
func check(ok: bool,label: String) -> bool:
	print("CAVE_INTRO_CHECK ","PASS " if ok else "FAIL ",role," ",label)
	failed=failed or not ok
	return ok
func save_open() -> bool:
	return not saves().saving() and not saves().loading() and not saves()._travel_busy() and not saves()._anyone_arriving() and not saves()._inventory_busy() and session().get_node("SharedItems").ready_for_checkpoint()
func inside(point: Vector3) -> bool:
	var shape=intro().get_node("CollisionShape3D")
	var local=shape.to_local(point+Vector3.UP)
	var half=shape.shape.size*.5
	return abs(local.x)<half.x and abs(local.y)<half.y and abs(local.z)<half.z
@rpc("authority","call_local","reliable")
func install_observers() -> void:
	home=Util.Player().global_position
	if inside(home):operation_error="fresh authored spawn already inside intro; cannot independently arrange reader first";return
	var n=intro()
	n.body_entered.connect(func(body):
		if body==Util.Player():body_entries+=1
	)
	var first=n._chain[0]
	var last=n._chain[-1]
	var before:Callable=first._callback
	var after:Callable=last._callback
	first.set_callback(func():
		if before.is_valid():before.call()
		start_count+=1;chain_started=Time.get_ticks_msec()
	)
	last.set_callback(func():
		if after.is_valid():after.call()
		end_count+=1;chain_ended=Time.get_ticks_msec()
	)
@rpc("authority","call_local","reliable")
func reader(open: bool) -> void:
	if open:Util.multiple_messages(["联机测试：保留当前阅读窗口，等待洞穴开场准备。"])
	else:clear_dialogue()
@rpc("authority","call_local","reliable")
func place_inside() -> void:
	var p=Util.Player()
	var c=p.get_node("CollisionShape3D") as CollisionShape3D
	var s=intro().get_node("CollisionShape3D") as CollisionShape3D
	if c==null or not c.shape is CapsuleShape3D or not s.shape is BoxShape3D:operation_error="original capsule/area shape missing";return
	var space=p.get_world_3d().direct_space_state
	var local_shape=p.global_transform.affine_inverse()*c.global_transform
	var rejects={"floor":0,"inside":0,"capsule":0}
	# Original trigger is a wide but thin rotated box; sample its actual plane.
	# No callback invocation, disable flag write, or synthetic body_entered.
	for x in [0.0,-.2,.2,-.4,.4,-.6,.6,-.8,.8]:
		for z in [0.0,-.25,.25]:
			var point=s.to_global(Vector3(x*s.shape.size.x*.5,0,z*s.shape.size.z))
			var ray=PhysicsRayQueryParameters3D.create(point+Vector3.UP*1.0,point-Vector3.UP*6.0,32769)
			ray.exclude=[p.get_rid()]
			var hit=space.intersect_ray(ray)
			if hit.is_empty() or hit.normal.y<.7:rejects.floor+=1;continue
			var foot=hit.position+Vector3.UP*.06
			if not inside(foot):rejects.inside+=1;continue
			var q=PhysicsShapeQueryParameters3D.new()
			q.shape=c.shape;q.transform=Transform3D(p.global_basis,foot)*local_shape
			q.collision_mask=p.collision_mask;q.exclude=[p.get_rid()];q.margin=.01
			if not space.intersect_shape(q,8).is_empty():rejects.capsule+=1;continue
			p.global_position=foot;p.velocity=Vector3.ZERO
			p._peak_fall_velocity_y=0.0;p._airborne_velocity_y=0.0;p._is_airborne=false
			print("CAVE_INTRO_POSITION_FIXTURE ",role," floor=",hit.position," collider=",hit.collider.get_path()," rejected=",rejects)
			return
	operation_error="no real floor and capsule inside authored thin Area "+str(rejects)
@rpc("authority","call_local","reliable")
func leave_area() -> void:
	var p=Util.Player()
	p.global_position=home;p.velocity=Vector3.ZERO
	p._peak_fall_velocity_y=0.0;p._airborne_velocity_y=0.0;p._is_airborne=false
	print("CAVE_INTRO_POSITION_FIXTURE return to actual original spawn ",home)
@rpc("authority","call_local","reliable")
func sample(id: int,label: String) -> void:
	var n=intro()
	var p=Util.Player()
	var row={"role":role,"operation_error":operation_error,"dead":not p.alive(),"phase":n._phase,"disabled":n._disabled,"played_here":n._played_here,"fall_played":n._fall._has_played,"busy":n.is_busy(),"failed":n.requires_checkpoint(),"reading":p.is_reading_messages(),"frozen":p.is_frozen(),"camera_player":p.get_viewport().get_camera_3d()==p.cam,"camera_intro":p.get_viewport().get_camera_3d()==n._camera,"dolores":n._dolores.visible,"squad":n._squad.visible,"crane":n._crane.visible,"starts":start_count,"ends":end_count,"duration":float(chain_ended-chain_started)/1000.0,"body_entries":body_entries}
	print("CAVE_INTRO_SAMPLE ",label," ",JSON.stringify(row))
	var file=FileAccess.open("user://cave_intro_"+label+".json",FileAccess.WRITE);file.store_string(JSON.stringify(row));file.close()
	if multiplayer.is_server():reports[1]=row
	else:report.rpc_id(1,id,row)
func run() -> void:
	roster=[1]
	for peer in multiplayer.get_peers():roster.append(peer)
	if not check(players in [2,3,4],"bounded team size"):finish(false);return
	if not check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL),"normal bootstrap"):finish(false);return
	if not check(await until(func():return ready(TUTORIAL),80),"real tutorial initial checkpoint"):finish(false);return
	_fixture_entry.rpc(CAVE)
	if not check(await until(func():return ready(CAVE) and intro()._wired and intro()._ready_peers.size()==players-1,80),"all actual cave intro handshakes"):finish(false);return
	if not check(await until(save_open,20),"baseline save admission settled"):finish(false);return
	clear_dialogue.rpc();install_observers.rpc();await delay(.2)
	if not await collect("fresh"):finish(false);return
	for row in reports.values():
		if not check(not row.disabled and not row.played_here and row.starts==0,"original unconsumed fresh intro"):finish(false);return
	var slow=int(roster[-1])
	reader.rpc_id(slow,true);await delay(.5)
	if not await collect("reader_open"):finish(false);return
	if not check(reports[slow].reading,"actual original reader UI opened before physical trigger"):finish(false);return
	place_inside();await delay(.2)
	if not await collect("entry_placement"):finish(false);return
	if not check(await until(func():return intro()._phase=="wait",8),"real body entry requests readiness"):finish(false);return
	await delay(1.0)
	if not await collect("reader_blocks"):finish(false);return
	for row in reports.values():
		if not check(row.phase=="wait" and row.starts==0 and not row.disabled and row.camera_player and not row.frozen,"reader wait preserves author camera and one-shot"):finish(false);return
	if not check(reports[slow].reading,"other player still owns the reader"):finish(false);return
	leave_area()
	if not check(await until(func():return intro()._phase=="" and not intro()._local_inside,5),"real body exit cancels before original play"):finish(false);return
	if not await collect("cancelled"):finish(false);return
	for row in reports.values():
		if not check(not row.busy and not row.disabled and row.starts==0 and not row.frozen,"canceled request consumed no cutscene or control lock"):finish(false);return
	place_inside();await delay(.2)
	if not await collect("retry_placement"):finish(false);return
	if not check(await until(func():return intro()._phase=="wait",8),"same original trigger remains usable after exit"):finish(false);return
	reader.rpc_id(slow,false)
	if not check(await until(func():return intro()._phase=="play",8),"reader personally finishes; original chain starts"):finish(false);return
	await delay(.25)
	if not await collect("playing"):finish(false);return
	for row in reports.values():
		if not check(row.starts==1 and row.camera_intro and row.fall_played and not row.disabled,"one actual original fall/camera chain on every endpoint"):finish(false);return
	if not await save_group(1,true):finish(false);return
	if not check(await until(func():return intro()._disabled and not intro().is_busy(),30),"all author terminal callbacks and completion ACKs settle"):finish(false);return
	if not await collect("completed"):finish(false);return
	for row in reports.values():
		if not check(row.starts==1 and row.ends==1 and row.duration>=11.8 and row.disabled and row.crane and not row.dolores and not row.squad and row.camera_player and not row.frozen,"original 2 + .5 + 9.5 seconds complete with stable world and player camera"):finish(false);return
	if not check(await until(save_open,20),"stable full checkpoint admitted"):finish(false);return
	if not await save_group(1):finish(false);return
	if not await restore_group(1,CAVE):finish(false);return
	if not check(await until(func():return intro()._ready_peers.size()==players-1,15),"restored actual intro handshake"):finish(false);return
	await delay(.5)
	if not await collect("restored"):finish(false);return
	for row in reports.values():
		if not check(row.disabled and not row.played_here and row.fall_played and row.crane and not row.dolores and not row.squad and row.camera_player and not row.busy and not row.failed,"whole checkpoint restored terminal without replay"):finish(false);return
	finish(not failed)
@rpc("authority","call_local","reliable")
func _finish(ok: bool) -> void:
	if finished:return
	finished=true
	print("CAVE_INTRO_FINAL ",role," ",ok and not failed)
	await delay(.5)
	get_tree().quit(0 if ok and not failed else 2)
