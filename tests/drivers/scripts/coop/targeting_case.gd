extends "res://scripts/coop/contact_isolation.gd"
## Private targeting trials on original actors, with real network player bodies.
## Selector trials hold the specimen stationary and advance the product selector
## by the stated delta. Field trials leave the original physics brain running.
const ORIGIN := Vector3(0, 110, 0)
var specimen: Node3D
var second: Node3D
var station: Variant
var sight_wall: StaticBody3D
var suite := ""
var connected_count := 2
var case_serial := 0
var number_by_id := {}
var chosen_id := ""
var remote_reply := {}
var home_world: Node
var forced_sense := -1.0

func _ready() -> void:
	super()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--target-suite="):suite=arg.get_slice("=",1)
		if arg.begins_with("--target-count="):connected_count=int(arg.get_slice("=",1))

func _physics_process(_delta: float) -> void:
	if connected_count>2 and is_instance_valid(Util.World()) and is_instance_valid(Util.Player()) and Util.World().scene_file_path.ends_with("/owl_room.tscn") and not Util.World().has_node("TargetLabFloor"):
		build_stage()
	if station!=null and Util.World()==home_world and is_instance_valid(Util.Player()) and Util.Player().alive():
		stand(station)
		if forced_sense>=0:Util.Player()._stealth_factor=forced_sense

@rpc("authority","call_local","reliable")
func build_stage() -> void:
	home_world=Util.World()
	if home_world.has_node("TargetLabFloor"):return
	var floor_body=StaticBody3D.new()
	floor_body.name="TargetLabFloor"
	home_world.add_child(floor_body)
	floor_body.global_position=ORIGIN-Vector3.UP*.5
	add_box(floor_body,Vector3(150,1,150))
	sight_wall=StaticBody3D.new()
	sight_wall.name="TargetLabWall"
	home_world.add_child(sight_wall)
	sight_wall.global_position=ORIGIN+Vector3(0,2,70)
	add_box(sight_wall,Vector3(1.4,5,.35))
	var haven=Area3D.new()
	haven.name="TargetLabHaven"
	haven.collision_layer=0
	haven.collision_mask=0xffffffff
	home_world.add_child(haven)
	haven.global_position=ORIGIN+Vector3(4,1,4)
	add_box(haven,Vector3(1.6,4,1.6))
	haven.add_to_group("SanityHaven")

func add_box(body: Node3D,size: Vector3) -> void:
	var shape=CollisionShape3D.new()
	var box=BoxShape3D.new()
	box.size=size
	shape.shape=box
	body.add_child(shape)

@rpc("authority","call_local","reliable")
func hold(point: Vector3) -> void:
	station=ORIGIN+point+Vector3.UP*.05
	stand(station)

@rpc("authority","call_local","reliable")
func place_wall(point: Vector3) -> void:
	if is_instance_valid(sight_wall):sight_wall.global_position=ORIGIN+point

@rpc("authority","call_local","reliable")
func mark_senses(value: float,door: bool) -> void:
	forced_sense=value
	if door:Util.Player().start_door_arrival_grace()

@rpc("authority","call_local","reliable")
func make_actor(id: String,name_: String,offset: Vector3) -> void:
	var path="res://entities/npc/"+id+".tscn"
	if not ResourceLoader.exists(path):return
	var a=load(path).instantiate()
	a.name=name_
	a.position=ORIGIN+offset
	Util.World().add_child(a)
	if a.get("angle_radius_flip")!=null:
		var forward=Util.get_forward(a) if a.angle_radius_flip else -Util.get_forward(a)
		if forward.z<0:a.rotation.y+=PI
	a.set_physics_process(false)
	if name_=="TargetSubject":specimen=a
	else:second=a

@rpc("authority","call_local","reliable")
func freeze_actor(label: String) -> void:
	var a=Util.World().get_node_or_null(label)
	if a==null:return
	a.disable_mode=CollisionObject3D.DISABLE_MODE_KEEP_ACTIVE
	a.process_mode=Node.PROCESS_MODE_DISABLED
	a.set_physics_process(false)
	a.rotation=Vector3.ZERO
	if not a.angle_radius_flip:a.rotation.y=PI
	var net=a.get_node_or_null("NpcNet")
	if net!=null:
		var old_target=net.target_peer
		net._aware.clear()
		net.target=null
		net.target_peer=0
		net._target_held=0
		net._attack_target_remaining=0
		net._attack_target_peer=0
		net._update_detected(old_target)
	a._force_chase_duration=0

@rpc("authority","call_local","reliable")
func remove_subjects() -> void:
	for a in [specimen,second]:
		if is_instance_valid(a):
			var p=Util.Player()
			if a is NPCBase and p!=null:p.remove_detected_enemy(a)
			a.queue_free()
	specimen=null
	second=null

@rpc("authority","call_local","reliable")
func release_positions() -> void:
	station=null
	forced_sense=-1

@rpc("authority","call_local","reliable")
func gear_sample(item: String) -> void:
	var p=Util.Player()
	var ok=false
	if item=="luna":
		p.last_drawn_symbol=TransformationCircle.Symbol.LUNA
		p._symbol_levels[TransformationCircle.Symbol.LUNA]=p.LUNA_DETECTION_UPGRADE_LEVEL
		ok=true
	elif Items.item_table.has(item):
		var copy=Items.item_table[item].duplicate()
		if p.inventory_data.pick_up_item_data(copy):ok=p.equip_equipment(copy)
	print("TARGET_GEAR ",JSON.stringify([item,ok,p.get_stealth_factor()]))

@rpc("authority","call_local","reliable")
func rescue_other(peer: int) -> void:
	if add_gauze():session().get_node("RescueCoordinator").request(peer)

func set_positions(points: Array,wait_time: float=.34) -> void:
	for i in mini(roster.size(),points.size()):
		if roster[i]==1:hold(points[i])
		else:hold.rpc_id(roster[i],points[i])
	await delay(wait_time)

func fresh(id: String="ghoul") -> bool:
	remove_subjects.rpc()
	await delay(.08)
	await set_positions([Vector3(-16,0,-45),Vector3(16,0,-45)])
	place_wall.rpc(Vector3(0,2,70))
	make_actor.rpc(id,"TargetSubject",Vector3.ZERO)
	await delay(.24)
	if not is_instance_valid(specimen) or specimen.get_node_or_null("NpcNet")==null:
		print("TARGET_BLOCK ",JSON.stringify([suite,id,"no live original NpcNet"]))
		return false
	freeze_actor.rpc("TargetSubject")
	await delay(.15)
	chosen_id=id
	return true

func role_id(peer: int) -> int:
	return int(number_by_id.get(peer,-1)) if peer!=0 else 0

func assign_roster() -> void:
	roster=[1]
	roster.append_array(multiplayer.get_peers())
	var known=["migration-guest","inventory-new-third","targeting-fourth"]
	roster.sort_custom(func(a,b):return (-2 if a==1 else known.find(saves().player_id_for_peer(a)))<(-2 if b==1 else known.find(saves().player_id_for_peer(b))))
	number_by_id.clear()
	for i in roster.size():number_by_id[roster[i]]=i+1
	guest=roster[1] if roster.size()>1 else 0

@rpc("authority","call_local","reliable")
func read_at(key: String,path: String,serial: int) -> void:
	var a=Util.World().get_node_or_null(path) if Util.World()!=null else null
	var net=a.get_node_or_null("NpcNet") if a!=null else null
	var p=Util.Player()
	var row=[net.target_peer if net!=null else -1,is_instance_valid(net.target) if net!=null else false,p._detected_enemies.has(a.get_instance_id()) if p!=null and a!=null else false,p.alive() if p!=null else false]
	print("TARGET_LOCAL ",JSON.stringify([key,serial,multiplayer.get_unique_id(),row]))
	if multiplayer.is_server():remote_reply[1]=row
	else:receive_read.rpc_id(1,serial,row)

@rpc("any_peer","call_remote","reliable")
func receive_read(serial: int,row: Array) -> void:
	if serial==case_serial:remote_reply[multiplayer.get_remote_sender_id()]=row

func record(key: String,a: Node3D,expected: int=-1) -> void:
	var net=a.get_node_or_null("NpcNet")
	if net==null:return
	var rows=[]
	for peer in roster:
		var body=Util.Player() if peer==1 else session().get_remote_players().get(peer)
		if not is_instance_valid(body):continue
		var displacement=body.global_position-a.global_position
		var eye=a.global_position+Vector3.UP*1.5
		var ray=body.global_position+Vector3.UP-eye
		var blocked=Util.trace_line(eye,ray.normalized(),a.get_world_3d().direct_space_state,ray.length(),1).hit if ray.length()>.01 else false
		var sense=net._senses(body)
		rows.append([role_id(peer),snappedf(displacement.length(),.01),blocked,[sense.x,sense.y,sense.z],net._aware.get(peer,-1),body.alive() if peer==1 else not body.is_dead(),body.visible,net._can_detect(body,sense.x,peer,0) if chosen_id=="ghoul" else null])
	case_serial+=1
	remote_reply.clear()
	var scene_peers=session().peers_in_scene()
	var path=str(Util.World().get_path_to(a))
	read_at(key,path,case_serial)
	for peer in scene_peers:read_at.rpc_id(peer,key,path,case_serial)
	await until(func():return remote_reply.size()==scene_peers.size()+1,1.8)
	var endpoint=[]
	for peer in remote_reply:
		var value=remote_reply[peer]
		endpoint.append([role_id(peer),role_id(value[0]) if value[0]>=0 else -1,value[1],value[2],value[3]])
	print("TARGET_TRIAL ",JSON.stringify({"key":key,"actor":a.name,"id":chosen_id,"expected":expected,"target":role_id(net.target_peer),"lock":role_id(net._attack_target_peer),"held":snappedf(net._target_held,.001),"force":snappedf(a._force_chase_duration,.01),"memory_cap":a.los_lost_duration_cap,"forward":str(Util.get_forward(a) if a.angle_radius_flip else -Util.get_forward(a)),"range":a.detection_range,"positions":rows,"endpoints":endpoint,"scene_members":scene_peers.size()+1}))

func step(key: String,dt: float,expected: int=-1,actor: Node3D=null) -> void:
	var a=specimen if actor==null else actor
	var net=a.get_node("NpcNet")
	var previous=net.target_peer
	net._pick_target(dt)
	net._update_detected(previous)
	net._host_sync(.1)
	await delay(.14)
	await record(key,a,expected)

@rpc("authority","call_local","reliable")
func stimulate(path: String,action: String) -> void:
	var a=Util.World().get_node_or_null(path)
	if a==null:return
	if action=="hear":a.chase_from_noise()
	elif action=="noise_area":Util.Player()._on_body_entered_noisearea(a)
	elif action=="hit":a.take_damage(1,1,true)
	elif action=="dot":
		a._is_dealing_damage_tick=true
		a.take_damage(1,1,false)
		a._is_dealing_damage_tick=false
	elif action=="provoke":a.take_damage(50,1,true)

func stimulus(peer: int,action: String) -> void:
	var path=str(Util.World().get_path_to(specimen))
	if peer==1:stimulate(path,action)
	else:stimulate.rpc_id(peer,path,action)
	await delay(.25)

func senses_trials() -> void:
	for i in 2:
		if not await fresh():return
		await set_positions([Vector3(-1,0,5),Vector3(1,0,-5)] if i==0 else [Vector3(-1,0,-5),Vector3(1,0,5)])
		await step("first_front_"+str(i),.1,i+1)
	if not await fresh():return
	await set_positions([Vector3(-2,0,5),Vector3(2,0,5)])
	await step("equal_distance",.1)
	await set_positions([Vector3(-2,0,5.1),Vector3(2,0,5)])
	await step("small_cross",.8)
	await fresh()
	await set_positions([Vector3(0,0,6),Vector3(0,0,-8)])
	await step("lock_host_visible",.02,1)
	await set_positions([Vector3(0,0,6),Vector3(0,0,3)])
	await step("hold_before_06",.50,1)
	await step("hold_after_06",.12,2)
	await set_positions([Vector3(0,0,2.6),Vector3(0,0,3)])
	await step("ratio_not_enough",.8,2)
	await set_positions([Vector3(0,0,2.3),Vector3(0,0,3)])
	await step("ratio_and_margin",.8,1)
	await set_positions([Vector3(-.4,0,1.25),Vector3(.4,0,.9)])
	await step("absolute_margin_not_enough",.8,1)
	await fresh()
	var base=float(specimen.detection_range)
	await set_positions([Vector3(0,0,-5),Vector3(0,0,base+1)])
	await step("distance_out",.1,0)
	await set_positions([Vector3(0,0,-5),Vector3(0,0,base-.5)])
	await step("distance_in",.1,2)
	await fresh()
	await set_positions([Vector3(0,0,-3),Vector3(0,12,3)])
	await step("vertical_separation",.1,0)
	await set_positions([Vector3(0,0,-3),Vector3(5,0,.4)])
	await step("cone_out",.1,0)
	await set_positions([Vector3(0,0,-3),Vector3(5,0,1.4)])
	await step("cone_in",.1,2)

func memory_trials() -> void:
	if not await fresh():return
	await set_positions([Vector3(0,0,3),Vector3(3,0,-5)])
	await step("visible_near",.7,1)
	place_wall.rpc(Vector3(0,2,1.5))
	await set_positions([Vector3(0,0,3),Vector3(4,0,6)])
	await step("hidden_near_visible_far",.15)
	await step("still_hidden",.3)
	await step("expire_hidden",specimen.los_lost_duration_cap+.1,2)
	await set_positions([Vector3(0,0,3),Vector3(0,0,6)])
	await step("both_hidden_memory",.1)
	await step("both_hidden_expired",specimen.los_lost_duration_cap+.15,0)
	place_wall.rpc(Vector3(0,2,70))
	await delay(.2)
	await step("reacquire",.2,1)
	await set_positions([Vector3(0,0,60),Vector3(4,0,-60)])
	var net=specimen.get_node("NpcNet")
	net._host_think(.12)
	net._host_sync(.1)
	await delay(.15)
	await record("far_idle_clears",specimen,0)
	await set_positions([Vector3(0,0,-5),Vector3(0,0,5)])
	await step("return_after_far_idle",.1,2)

func alert_trials() -> void:
	for side in 2:
		if not await fresh():return
		await set_positions([Vector3(-2,0,-5),Vector3(2,0,-5)])
		await step("unseen_"+str(side),1,0)
		await stimulus(roster[side],"noise_area")
		await step("noise_area_"+str(side),.1)
		await stimulus(roster[1-side],"hear")
		await step("other_noise_"+str(side),.7)
		await fresh()
		await set_positions([Vector3(-2,0,-5),Vector3(2,0,-5)])
		await stimulus(roster[side],"hit")
		await step("damage_notice_"+str(side),.1)
		await fresh()
		await set_positions([Vector3(-2,0,-5),Vector3(2,0,-5)])
		await stimulus(roster[side],"dot")
		await step("dot_only_"+str(side),.2)
	await fresh()
	await set_positions([Vector3(0,0,3),Vector3(3,0,-4)])
	await step("before_rear_hit",.8,1)
	await stimulus(guest,"hit")
	await step("noticed_vs_selected",.7)

func protection_trials() -> void:
	if not await fresh():return
	var distance=float(specimen.detection_range)*.82
	await set_positions([Vector3(-4,0,-5),Vector3(0,0,distance)])
	mark_senses.rpc_id(guest,.5,false)
	await delay(.35)
	await step("remote_stealth",.2,0)
	mark_senses.rpc_id(guest,1.0,false)
	await delay(.35)
	await step("remote_stealth_restored",.2,2)
	await fresh()
	await set_positions([Vector3(-4,0,-5),Vector3(0,0,5)])
	mark_senses.rpc_id(guest,1,true)
	await delay(.12)
	await step("arrival_grace_unaware",.1,0)
	await delay(.6)
	await step("arrival_expires",.1,2)
	await set_positions([Vector3(-1,0,5),Vector3(4,0,4)])
	await step("real_haven_removes_guest",.2,1)
	await set_positions([Vector3(4,0,4),Vector3(1,0,4)])
	await step("real_haven_removes_host",.2,2)
	await set_positions([Vector3(4,0,4),Vector3(4.4,0,4)])
	specimen._force_chase_duration=2
	await step("forced_both_protected",.15,0)
	await set_positions([Vector3(4,0,4),Vector3(0,0,-5)])
	await step("forced_one_eligible",.15,2)
	await step("forced_expires",2.2,0)

func lock_trials() -> void:
	if not await fresh():return
	await set_positions([Vector3(-2,0,5),Vector3(0,0,3)])
	await step("windup_guest",.8,2)
	var net=specimen.get_node("NpcNet")
	net.melee_attack(1.2,5,1.0,G.DamageType.BLUNT,0,-1,func():pass)
	await set_positions([Vector3(0,0,1),Vector3(0,0,3)])
	await step("mid_windup_keep_guest",.45,2)
	await step("recovery_allows_host",1.3,1)
	net.melee_attack(1.0,5,1.0,G.DamageType.BLUNT,0,-1,func():pass)
	specimen._flinch_serial+=1
	await set_positions([Vector3(0,0,5),Vector3(0,0,2)])
	await step("interrupted_epoch",.8,2)
	net.melee_attack(1.5,5,1.0,G.DamageType.BLUNT,0,-1,func():pass)
	await set_positions([Vector3(0,0,5),Vector3(4,0,4)])
	await step("haven_breaks_lock",.15,1)

@rpc("authority","call_local","reliable")
func move_and_listen(mode: String) -> void:
	station=null
	var p=Util.Player()
	p.rotation.y=0
	Input.action_press("right")
	if mode!="walk":Input.action_press(mode)
	var max_radius=0.0
	var max_speed=0.0
	var touched=false
	for frame in 24:
		await get_tree().physics_frame
		max_radius=maxf(max_radius,p.noise_area_collider.shape.radius)
		max_speed=maxf(max_speed,p.velocity.length())
		touched=touched or p.noise_area.get_overlapping_bodies().has(specimen)
	Input.action_release("right")
	if mode!="walk":Input.action_release(mode)
	print("TARGET_MOTION ",JSON.stringify([mode,max_radius,max_speed,touched]))

func state_trials() -> void:
	for who in 2:
		for mode in ["crouch","walk","sprint"]:
			if not await fresh():return
			var places=[Vector3(-12,0,-12),Vector3(12,0,-12)]
			places[who]=Vector3(-.7,0,-2.1)
			await set_positions(places)
			if who==0:move_and_listen(mode)
			else:move_and_listen.rpc_id(guest,mode)
			await delay(.62)
			await step("input_noise_"+mode+"_"+str(who+1),.1)
	if not await fresh():return
	await set_positions([Vector3(0,0,6),Vector3(0,0,-3)])
	await step("seen_before_occlusion",.1,1)
	place_wall.rpc(Vector3(0,2,3))
	await set_positions([Vector3(0,0,6),Vector3(2.5,0,2)])
	await step("visible_candidate_closer_no_wait",.1,2)
	var net=specimen.get_node("NpcNet")
	specimen.sleep=true
	await set_positions([Vector3(0,0,4),Vector3(4,0,4)])
	net.physics(.1)
	await record("sleep_during_chase",specimen)
	specimen.sleep=false
	place_wall.rpc(Vector3(0,2,70))
	await delay(.1)
	net.physics(.1)
	await delay(.18)
	await record("awake_resumes_selection",specimen)
	specimen.friendly=true
	net.physics(.1)
	await record("friendly_during_chase",specimen)

func focused_trials() -> void:
	for id in ["dysmorphia","bound"]:
		for side in 2:
			if not await fresh(id):continue
			var active=Vector3(0,0,2.5)
			if id=="bound":
				active=specimen.attack_start_pos.global_position-ORIGIN-Vector3.UP+Vector3(0,0,.25)
			var positions=[Vector3(-30,0,-10),Vector3(30,0,-10)]
			positions[side]=active
			await set_positions(positions,.55)
			await step(id+"/isolated_"+str(side+1),.1,side+1)
			if id=="dysmorphia":
				await stimulus(roster[side],"hit")
				await step(id+"/provoked_"+str(side+1),.1)
	if not await fresh():return
	await set_positions([Vector3(-2,0,-5),Vector3(2,0,-5)])
	# Two callbacks received before the selector advances.
	await stimulus(guest,"hear")
	await stimulus(1,"hear")
	await step("both_noises_before_select",.08)
	await set_positions([Vector3(0,0,-4),Vector3(0,0,5)])
	await step("visible_closer_than_remembered",.8)
	# Deliberately restore an unaware, neutral ghoul before testing the other order.
	if not await fresh():return
	await set_positions([Vector3(-2,0,-5),Vector3(2,0,-5)])
	await stimulus(1,"hear")
	await stimulus(guest,"hear")
	await step("both_noises_reverse",.08)

func species_trials() -> void:
	for id in jobs:
		if not await fresh(id):continue
		await set_positions([Vector3(-3,0,-6),Vector3(1,0,4)])
		await step(id+"/guest_only",.8)
		place_wall.rpc(Vector3(.4,2,1.6))
		await set_positions([Vector3(-3,0,4),Vector3(1,0,4)])
		await step(id+"/host_visible_guest_blocked",.8)
		await step(id+"/memory_end",specimen.los_lost_duration_cap+.2)
		if id=="psilocybin":
			await stimulus(guest,"provoke")
			await step(id+"/provoked",.15)
		print("TARGET_SPECIES ",JSON.stringify([id,specimen.has_method("mp_can_detect"),specimen.get("mp_custom_detect"),specimen.friendly,specimen.sleep]))

func roster_trials() -> void:
	if not await fresh():return
	await set_positions([Vector3(-2,0,5),Vector3(0,0,3)])
	await step("before_join",.8,2)
	if connected_count>2:
		var old_peers=roster.duplicate()
		var arrived=await until(func():return session().peers_in_scene().size()>=connected_count-1,65)
		print("TARGET_ADMIT ",JSON.stringify([connected_count,arrived,multiplayer.get_peers().size(),session().peers_in_scene().size()]))
		if not arrived:return
		assign_roster()
		for peer in roster:
			if peer not in old_peers:
				build_stage.rpc_id(peer)
				make_actor.rpc_id(peer,"ghoul","TargetSubject",Vector3.ZERO)
		await delay(.45)
		for peer in roster:
			if peer not in old_peers:freeze_actor.rpc_id(peer,"TargetSubject")
		await step("late_view",.2)
		for peer in roster:
			if peer!=1:ready_competitor.rpc_id(peer)
		await delay(.5)
		for chosen in roster.size():
			var placements=[]
			for i in roster.size():placements.append(Vector3(-2+i,0,5) if chosen==i else Vector3(-3+i*2,0,-6))
			await set_positions(placements)
			await step("candidate_"+str(chosen+1),specimen.los_lost_duration_cap+.2,chosen+1)
		make_actor.rpc("ghoul","SecondSubject",Vector3(0,0,12))
		await delay(.25)
		freeze_actor.rpc("SecondSubject")
		var positions=[Vector3(-1,0,3),Vector3(0,0,15),Vector3(4,0,-5),Vector3(-4,0,-5)]
		await set_positions(positions)
		await step("first_of_two",8,1)
		await step("second_of_two",8,2,second)
	var last=roster.back()
	await set_positions([Vector3(-1,0,6),Vector3(1,0,5),Vector3(2,0,3),Vector3(1,0,2)])
	await step("before_down",2)
	death.rpc_id(last)
	await delay(1.1)
	await step("down_removed",.15)
	if connected_count==2:
		hold(Vector3(1.2,0,5))
		var rescue_service=session().get_node("RescueCoordinator")
		if add_gauze():
			await delay(.4)
			rescue_service.request(last)
			await delay(5)
			await step("after_real_rescue",.8)
	else:
		await stimulus(roster[1],"hear")
		await step("other_noise_while_down",.2)

func session_trials() -> void:
	if not await fresh():return
	await set_positions([Vector3(0,0,6),Vector3(0,0,3)])
	await step("before_disconnect",.8,2)
	arm_rejoin.rpc_id(guest)
	var old=guest
	await delay(.2)
	multiplayer.multiplayer_peer.disconnect_peer(guest,false)
	await until(func():return not session().get_remote_players().has(old),8)
	await step("disconnected_removed",.1,1)
	var joined=await until(func():return multiplayer.get_peers().size()==1 and multiplayer.get_peers()[0]!=old and session().get_node("CampaignAdmission").can_restore_checkpoint(),55)
	print("TARGET_REJOIN ",JSON.stringify([joined]))
	if not joined:return
	assign_roster()
	release_positions.rpc()
	if not await restore_branch():return
	build_stage.rpc()
	if not await fresh():return
	await set_positions([Vector3(0,0,-5),Vector3(0,0,4)])
	await step("restored_member_new_transport",.2,2)
	var before=weakref(Util.World())
	release_positions.rpc()
	death.rpc()
	var restored=await until(func():return before.get_ref()!=Util.World() and ready(source_scene) and not saves().loading(),45)
	print("TARGET_WIPE ",JSON.stringify([restored]))
	if restored:
		build_stage.rpc()
		if await fresh():
			await set_positions([Vector3(0,0,4),Vector3(0,0,-5)])
			await step("fresh_after_wipe",.2,1)

@rpc("authority","call_remote","reliable")
func ready_competitor() -> void:
	var p=Util.Player()
	if not p.alive():return
	p.set_health(p.max_health if p.get("max_health")!=null else 100)
	hold(Vector3(-3,0,-5))

func edge_trials() -> void:
	if not await fresh():return
	await set_positions([Vector3(-3,0,-6),Vector3(0,0,12.5)])
	await step("gear_baseline",.2,2)
	for item in ["head_beret","body_jacket","luna"]:
		gear_sample.rpc_id(guest,item)
		await delay(.45)
		await step("worn_"+item,4)
	await fresh()
	await set_positions([Vector3(0,0,3),Vector3(1,0,5)])
	await step("host_before_downed",.8,1)
	var net=specimen.get_node("NpcNet")
	net.melee_attack(1.3,2,1.0,G.DamageType.BLUNT,0,-1,func():pass)
	death()
	await delay(.75)
	await step("down_host_releases_attack",.1,2)
	hold.rpc_id(guest,Vector3(.5,0,3))
	await delay(.4)
	rescue_other.rpc_id(guest,1)
	await delay(5.8)
	await set_positions([Vector3(0,0,2),Vector3(0,0,8)])
	await step("recovered_host_eligible",1)
	await set_positions([Vector3(-2,0,-7),Vector3(0,0,3)])
	await step("guest_before_departure",4,2)
	depart_and_observe.rpc_id(guest)
	var left=await until(func():return not guest in session().peers_in_scene(),9)
	print("TARGET_DEPART ",JSON.stringify([left]))
	await step("departed_map_removed",.1)
	await delay(3)

@rpc("authority","call_local","reliable")
func close_passage(point: Vector3) -> void:
	var body=StaticBody3D.new()
	Util.World().add_child(body)
	body.global_position=point+Vector3.UP*1.7
	for axis in [Vector3.RIGHT,Vector3.LEFT,Vector3.FORWARD,Vector3.BACK]:
		var shape=CollisionShape3D.new()
		var box=BoxShape3D.new()
		box.size=Vector3(.18,4,2.7) if absf(axis.x)>0 else Vector3(2.7,4,.18)
		shape.shape=box
		body.add_child(shape)
		shape.position=axis*1.25
	sight_wall=body

@rpc("authority","call_remote","reliable")
func depart_and_observe() -> void:
	fixture_map("res://scenes/owl_room/owl_room.tscn")
	var arrived=await until(func():return is_instance_valid(Util.World()) and Util.World().scene_file_path.ends_with("/owl_room.tscn"),15)
	print("TARGET_LOCAL_DEPART ",JSON.stringify([arrived,Util.World().scene_file_path if is_instance_valid(Util.World()) else ""]))
	completed()

@rpc("authority","call_local","reliable")
func checkpoint_position(tag: String) -> void:
	var player=Util.Player()
	print("TARGET_SAVE_ROLE ",JSON.stringify([tag,Util.World().scene_file_path,str(player.global_position),player.alive()]))

func four_checkpoint() -> void:
	var admitted=await until(func():return session().peers_in_scene().size()==3,60)
	if not admitted:
		print("TARGET_BLOCK ",JSON.stringify([suite,"four members in the OWL room required"]))
		return
	assign_roster()
	await delay(1.5)
	checkpoint_position.rpc("before")
	await until(func():return not saves()._anyone_arriving() and not saves()._travel_busy() and saves()._join_wait_peers.is_empty(),12)
	var saved=await save_slot(4)
	print("TARGET_SAVE ",JSON.stringify(["four-member OWL",4,saved]))
	if not saved:return
	var old=weakref(Util.World())
	var loaded=saves().load_slot(4)
	if loaded:loaded=await until(func():return old.get_ref()!=Util.World() and is_instance_valid(Util.World()) and Util.World().scene_file_path==source_scene and Ready.ready(session(),Util.World()) and not get_tree().paused and not saves().loading() and session().peers_in_scene().size()==3,45)
	print("TARGET_SAVE_RELOAD ",JSON.stringify([4,loaded]))
	if loaded:
		checkpoint_position.rpc("reloaded")
		await delay(.5)

func late_original() -> void:
	var a=target_for("ghoul")
	if not is_instance_valid(a):
		print("TARGET_BLOCK ",JSON.stringify([suite,"original actor unavailable"]))
		return
	chosen_id="ghoul"
	var point=point_for(a,6)
	if point==null:return
	hold(point-ORIGIN)
	var point2=point_for(a,9)
	if point2!=null:hold.rpc_id(guest,point2-ORIGIN)
	await delay(.6)
	await record("original_before_join",a)
	var arrived=await until(func():return session().peers_in_scene().size()>=2,55)
	print("TARGET_ADMIT ",JSON.stringify([3,arrived]))
	if not arrived:return
	assign_roster()
	await delay(.6)
	await record("original_after_join",a)
	var third_point=point_for(a,3)
	if third_point!=null:hold.rpc_id(roster[2],third_point-ORIGIN)
	await delay(1.3)
	await record("original_after_third_approach",a)

func navigation_trials() -> void:
	var a=target_for("ghoul")
	if not is_instance_valid(a):a=target_for("trauma")
	if not is_instance_valid(a):
		print("TARGET_BLOCK ",JSON.stringify([suite,"native actor unavailable"]))
		return
	chosen_id=a.scene_file_path.get_file().get_basename()
	var net=a.get_node_or_null("NpcNet")
	if net==null:return
	var map=a.get_world_3d().navigation_map
	var start=a.global_position
	var safe=point_for(a,6)
	if safe==null:
		print("TARGET_BLOCK ",JSON.stringify([suite,"no walkable station"]))
		return
	var obstacle: Variant=null
	# Look for an actual obstruction, higher floor or disconnected navmesh near this actor.
	for radius in [2.5,4.0,6.0,9.0]:
		for j in 16:
			var probe=start+Vector3(sin(j*PI/8.0),0,cos(j*PI/8.0))*radius
			var floor_hit=floor_sample(probe+Vector3.UP*4.5,8)
			if not floor_hit.get("standing_clear",false):continue
			var xyz=floor_hit.position
			var candidate=Vector3(xyz[0],xyz[1]+.05,xyz[2])
			var path=NavigationServer3D.map_get_path(map,start,candidate,true)
			var diff=candidate-start
			var ray=Util.trace_line(start+Vector3.UP*1.2,diff.normalized(),a.get_world_3d().direct_space_state,diff.length(),1)
			if path.is_empty() or path[-1].distance_to(candidate)>1.4 or ray.hit:
				obstacle=candidate
				break
		if obstacle!=null:break
	if obstacle==null:
		print("TARGET_BLOCK ",JSON.stringify([suite,"no obstructed ground within 9m"]))
		obstacle=point_for(a,3)
	if obstacle==null:return
	hold(safe-ORIGIN)
	hold.rpc_id(guest,obstacle-ORIGIN)
	var previous=a.global_position
	for i in 8:
		await delay(.5)
		if not is_instance_valid(a):break
		var target_pos=net.target.global_position if is_instance_valid(net.target) else a.global_position
		var nav=NavigationServer3D.map_get_path(map,a.global_position,target_pos,true)
		print("TARGET_NAV ",JSON.stringify([i,role_id(net.target_peer),a.global_position.distance_to(previous),nav.size(),nav[-1].distance_to(target_pos) if not nav.is_empty() else -1,str(a.global_position),str(safe),str(obstacle)]))
		previous=a.global_position
		if i in [0,3,7]:await record("native_corridor_"+str(i),a)
		if i==0 and suite=="barrier":
			close_passage.rpc(safe)
		if i==3 and suite=="barrier":
			place_wall.rpc(Vector3(0,2,70))
		if i==3:
			hold(obstacle-ORIGIN)
			hold.rpc_id(guest,safe-ORIGIN)

func run() -> void:
	assign_roster()
	if not await restore_branch():
		print("TARGET_BLOCK ",JSON.stringify([suite,"restore"]))
		completed.rpc()
		return
	build_stage.rpc()
	await delay(.3)
	match suite:
		"states":await state_trials()
		"focused":await focused_trials()
		"checkpoint":await four_checkpoint()
		"field-late":await late_original()
		"edges":await edge_trials()
		"navigation","barrier":await navigation_trials()
		"senses":await senses_trials()
		"memory":await memory_trials()
		"alerts":await alert_trials()
		"protection":await protection_trials()
		"locks":await lock_trials()
		"roster":await roster_trials()
		"session":await session_trials()
		_:await species_trials()
	release_positions.rpc()
	completed.rpc()
