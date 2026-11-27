extends "res://scripts/coop/party_risk_case.gd"
## Private bounded combat observations. Native actor callbacks and damage stay active.
var destination := ""
var source_scene := ""
var jobs := PackedStringArray()
var observed: Node3D
var label := ""
var last_state: Array = []
var next_tick := 0
var helper
var pending_reply := false
var peer_alive := true
var staged_checkpoint := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	born = Time.get_ticks_msec()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--contact-map="): destination = arg.get_slice("=",1)
		elif arg.begins_with("--contact-source="): source_scene = arg.get_slice("=",1)
		elif arg.begins_with("--contact-slot="): slot = int(arg.get_slice("=",1))
		elif arg.begins_with("--contact-jobs="): jobs = arg.get_slice("=",1).split(";")
	if destination.ends_with("abyss4.tscn") or destination.ends_with("sulfur_pit2.tscn"):
		helper = preload("res://scripts/coop/abyss_campaign_case.gd").new()
		helper.name = "Encounter"
		add_child(helper)
		helper.set_process(false)
	set_process(not destination.is_empty())

func _process(delta: float) -> void:
	if began: born=Time.get_ticks_msec()
	super(delta)
	if label=="" or not is_instance_valid(observed) or not is_instance_valid(Util.Player()): return
	var p=Util.Player()
	var machine=observed.get("state_machine")
	var net=observed.get_node_or_null("NpcNet")
	var pose=str(machine.get_current_node()) if machine!=null else ""
	var target_id=int(net.target_peer) if net!=null else 0
	var state=[pose,target_id,p.get_health(),p.alive(),p.is_frozen(),p.get("_is_mutilated"),p.get("_is_poisoned"),p.get("_is_bleeding"),p.get("_sanity")]
	var now=Time.get_ticks_msec()
	if state==last_state and now<next_tick:return
	last_state=state
	next_tick=now+125
	var remote=session().get_remote_players().values()
	var other_distance=-1.0
	if remote.size()==1 and is_instance_valid(remote[0]): other_distance=remote[0].global_position.distance_to(observed.global_position)
	print("CONTACT_SAMPLE ",JSON.stringify([label,Time.get_unix_time_from_system(),state,p.global_position.distance_to(observed.global_position),other_distance,observed.global_rotation.y]))

@rpc("authority","call_local","reliable")
func open_observation(key: String,path: String) -> void:
	label=key
	observed=Util.World().get_node_or_null(NodePath(path))
	last_state=[]
	print("CONTACT_OPEN ",JSON.stringify([key,Time.get_unix_time_from_system(),path,multiplayer.get_unique_id(),is_instance_valid(observed)]))

@rpc("authority","call_local","reliable")
func close_observation() -> void:
	print("CONTACT_CLOSE ",JSON.stringify([label,Time.get_unix_time_from_system()]))
	label=""
	observed=null

@rpc("authority","call_remote","reliable")
func member_check() -> void:
	var p=Util.Player()
	answer_check.rpc_id(1,is_instance_valid(p) and p.alive())

@rpc("any_peer","call_remote","reliable")
func answer_check(alive_: bool) -> void:
	if multiplayer.get_remote_sender_id()==guest:
		peer_alive=alive_
		pending_reply=false

@rpc("authority","call_local","reliable")
func branch_health() -> void:
	var p=Util.Player()
	if is_instance_valid(p) and p.alive():p.set_health(p.MAX_HEALTH)

@rpc("authority","call_local","reliable")
func fixture_map(path: String) -> void:
	if "--contact-hard-map" in OS.get_cmdline_user_args():Util.set_difficulty(G.Difficulty.HARD)
	Util.change_to_scene(path,"",true)

func restore_branch() -> bool:
	var old=weakref(Util.World()) if Util.World()!=null else null
	if not saves().load_slot(slot):return false
	if not await until(func():return ready(source_scene) and not saves().loading() and (old==null or old.get_ref()!=Util.World()),50):return false
	if destination!=source_scene:
		if destination.ends_with("gehenna1.tscn"):
			get_node("/root/FullCampaignGehennaFixture").trigger_trip.rpc_id(guest)
		else:fixture_map.rpc(destination)
		if not await until(func():return ready(destination),45):return false
	await delay(.4)
	if helper!=null:
		helper.guest=guest
		helper.roster=roster
		if destination.ends_with("abyss4.tscn"):
			helper.configure.rpc(guest)
			if not await helper.press_switch(helper.VIEW+"abyss_button") or not await helper.judge_action("arena") or not await helper.together("arena_active"):return false
		else:
			helper.enter_arena.rpc()
			await delay(3)
	if not staged_checkpoint and destination!=source_scene:
		staged_checkpoint=true
		await until(func():return not saves()._anyone_arriving() and not saves()._travel_busy() and saves()._join_wait_peers.is_empty(),12)
		print("CONTACT_BRANCH_SAVE ",destination," ",await save_slot(4))
	var trigger=""
	if destination.ends_with("parking_lot3.scn"): trigger="TriggerAreaBossFight"
	elif destination.ends_with("arena_surgery_room.tscn") and "--encounter-mechanisms" not in OS.get_cmdline_user_args(): trigger="TriggerArea"
	elif destination.ends_with("arena_guilt.tscn"): trigger="ViewportContainer/Viewport/NavigationRegion3D/TriggerArea"
	if trigger!="":
		var area=Util.World().get_node_or_null(trigger)
		if area!=null:
			var shape=area.find_child("CollisionShape3D",true,false)
			var place=shape.global_position if shape!=null else area.global_position
			var ground=floor_sample(place+Vector3.UP*.2,9.0)
			if ground.get("hit",false):
				var xyz=ground.position
				place=Vector3(xyz[0],xyz[1]+.05,xyz[2])
			stand.rpc(place)
			await delay(5)
			if destination.ends_with("arena_guilt.tscn") and not Util.World().rabbit.can_process():
				print("CONTACT_SETUP original arena begin event fixture")
				scene_event.rpc("begin")
				await delay(4.5)
	return true

func actors_for(id: String) -> Array:
	var found=[]
	if id=="corvian_male" or id=="corvid_male":id="corvian_male"
	for n in Util.World().find_children("*","Node3D",true,false):
		var s=n.get_script()
		if s==null:continue
		var file=n.scene_file_path.get_file().get_basename()
		var script_name=s.resource_path.get_file().get_basename().trim_suffix("_mp")
		if file==id or script_name==id or (id=="butcher_bear" and n.name=="bear" and script_name=="butcher"):
			found.append(n)
	return found

func point_for(n: Node3D,dist: float) -> Variant:
	var direction=Util.get_forward(n)
	if n.get("angle_radius_flip")!=true:direction=-direction
	for angle in [0,20,-20,45,-45,90,-90,145,180]:
		var offset=direction.rotated(Vector3.UP,deg_to_rad(angle))*dist
		var ground=floor_sample(n.global_position+offset+Vector3.UP*1.8,6.5)
		if ground.get("standing_clear",false) and ground.normal[1]>.65:
			var a=ground.position
			return Vector3(a[0],a[1]+.06,a[2])
	return null

func target_for(id: String):
	var matches=actors_for(id)
	for n in matches:
		if (n.can_process() and n.is_visible_in_tree() or id in ["dolores_haunt","anima","visage","madness","masked_jester"]) and (not n.has_method("dead") or not n.dead()):
			return n
	print("CONTACT_BLOCK ",JSON.stringify([id,"no active visible living instance",matches.size()]))
	return null

func run() -> void:
	guest=multiplayer.get_peers()[0]
	roster=[1,guest]
	var usable=await restore_branch()
	for raw in jobs:
		var parts=raw.split(":")
		var id=parts[0]
		if not usable:
			print("CONTACT_BLOCK ",JSON.stringify([id,"checkpoint / scene entry unavailable"]))
			continue
		var moves=parts[1].split(",")
		for move in moves:
			pending_reply=true
			member_check.rpc_id(guest)
			if not await until(func():return not pending_reply,3):break
			if not peer_alive or Util.Player()==null or not Util.Player().alive() or not ready(destination):
				usable=await restore_branch()
				if not usable:
					print("CONTACT_BLOCK ",JSON.stringify([id,"could not reset after previous encounter"]))
					break
			var n=target_for(id)
			if n==null and move=="@both" and id in ["trauma","froggy"]:
				usable=await restore_branch()
				if usable:n=target_for(id)
			if n==null and id=="amalgam":
				spawn_amalgam.rpc(Util.Player().global_position+Vector3(2,0,1))
				await delay(.6)
				n=target_for(id)
			if n==null:break
			await sample_attack(n,id,move)
	print("CONTACT_BATCH_END ",destination)
	completed.rpc()

@rpc("authority","call_local","reliable")
func completed() -> void:
	finished=true
	print("CONTACT_COLLECTION_FINISHED")
	await delay(.3)
	get_tree().quit()

@rpc("authority","call_local","reliable")
func look_at_actor(path: String,away: bool) -> void:
	var n=Util.World().get_node_or_null(path)
	var p=Util.Player()
	if n==null or p==null:return
	var d=n.global_position-p.global_position
	if Vector2(d.x,d.z).length()>.01:p.rotation.y=atan2(-d.x,-d.z)+(PI if away else 0.0)

func sample_attack(n: Node3D,id: String,move: String) -> void:
	var key=id+":"+move
	if id=="masked_wrath" and n.get("_is_stage_two")==true:key+=":stage2"
	if id=="dark_beast" and "--contact-boss-start" in OS.get_cmdline_user_args() and n.get("_fight_started")!=true:
		print("CONTACT_SETUP original Dark Beast start event")
		n.emit("start")
		await until(func():return n.get("_fight_started")==true and not n._invulnerable,15)
	var near=point_for(n,1.25)
	var far=point_for(n,7)
	if far==null:far=point_for(n,5)
	if far==null:far=point_for(n,9)
	var special=move.begins_with("@")
	var ranged=move.contains("spit") or move.contains("throw") or move.contains("alchemy") or move.contains("ranged") or move.begins_with("spew_") or move in ["vomit","attack_laser","attack_sorcery","@ranged"]
	if ranged:near=point_for(n,4)
	if (near==null or far==null) and id in ["visage","madness","dolores_haunt","anima","corvian_male","reflection","masked_jester","mannequin7","cradle"]:
		var host_start=Util.Player().global_position
		var remote_start=session().get_remote_players().get(guest)
		if remote_start!=null:
			near=remote_start.global_position
			far=host_start
			print("CONTACT_SETUP retain actual world positions; actor center unreachable ",id)
	if near==null or far==null:
		print("CONTACT_BLOCK ",JSON.stringify([key,"missing clear floor",near!=null,far!=null]))
		return
	var machine=n.get("state_machine")
	var tree=n.get("anim_tree")
	if not special and (machine==null or tree==null or not tree.tree_root.has_method("has_node") or not tree.tree_root.has_node(move)):
		print("CONTACT_BLOCK ",JSON.stringify([key,"animation absent from this actor's state graph"]))
		return
	branch_health.rpc()
	var path=str(Util.World().get_path_to(n))
	open_observation.rpc(key,path)
	stand(far)
	stand.rpc_id(guest,near)
	look_at_actor.rpc_id(guest,path,false)
	look_at_actor(path,true)
	await delay(.45)
	if not is_instance_valid(n): close_observation.rpc();return
	var net=n.get_node_or_null("NpcNet")
	if not special:
		# Exercise the authored animation's event on the authority. No damage is injected.
		if "--contact-intercept" in OS.get_cmdline_user_args():machine.start(move,true)
		else:machine.travel(move)
		print("CONTACT_SELECTED ",JSON.stringify([key,Time.get_unix_time_from_system(),net.target_peer if net!=null else 0]))
	elif move=="@escape" and net!=null:
		if await until(func():return net._attack_target_peer==guest and net._attack_target_remaining>.15,3):
			stand.rpc_id(guest,far)
			stand(near)
			print("CONTACT_ESCAPE ",JSON.stringify([key,Time.get_unix_time_from_system(),net.target_peer,net._attack_target_remaining]))
	elif move=="@flame_exit":
		if machine!=null:machine.start("attack_weapon",true)
		await delay(1.4)
		stand.rpc_id(guest,far)
	elif move=="@low_sanity":
		row_event.rpc_id(guest,path,"low_sanity")
	elif move=="@provoke_guest":
		row_event.rpc_id(guest,path,"provoke")
	elif id=="stasis_trap" and move=="@fire":
		scene_actor_event.rpc(path,"fire")
	elif id=="madness" and move=="@light":
		scene_actor_event.rpc(path,"light")
	elif id=="dolores_haunt" and move=="@haunt":
		scene_actor_event.rpc(path,"activate")
	elif id=="mannequin7" and move=="@released":
		scene_event.rpc("release_mannequins")
	elif move=="@gamble":
		row_event.rpc_id(guest,path,"gamble_rock")
	elif move=="@retaliate":
		row_event.rpc_id(guest,path,"hit_actor")
	elif move=="@provoke":
		if n.has_method("take_damage"):
			print("CONTACT_STIMULUS host hits actor once ",key)
			n.take_damage(1)
	elif move=="@hurt_event" and n.has_method("emit"):
		row_event.rpc_id(guest,path,"hurt")
	elif move=="@phase2" and id=="masked_wrath" and n.has_method("take_damage") and n.get("_is_stage_two")==false:
		print("CONTACT_STIMULUS phase transition only")
		n.take_damage(n.get_max_health()+1.0)
		await until(func():return n.get("_is_stage_two")==true and not n._in_transform,12)
	elif move=="@both":
		var middle=point_for(n,1.9)
		if middle!=null:stand(middle)
	if not special and id!="masked_wrath" and not ranged and net!=null:
		var locked=await until(func():return is_instance_valid(n) and net._attack_target_peer==guest and net._attack_target_remaining>.10,1)
		if locked:
			var closer=point_for(n,.60)
			if closer!=null:
				print("CONTACT_CROSS ",JSON.stringify([key,Time.get_unix_time_from_system(),net.target_peer,n.global_position.distance_to(Util.Player().global_position),n.global_position.distance_to(closer),n.global_position.distance_to(net.target.global_position)]))
				stand(closer)
	if ranged and not "--contact-intercept" in OS.get_cmdline_user_args():
		await delay(.3)
		if is_instance_valid(n):
			var middle=point_for(n,2)
			if middle!=null: stand(middle)
	var duration=3.4 if special or ranged else 1.8
	if move in ["@light","@haunt","@released","@low_sanity"]:duration=7.0
	if move in ["attack_multiple","attack_excalibur","attack_ground","attack_summon","jump_attack"]:duration=4.0
	await delay(duration)
	close_observation.rpc()
	await delay(.16)

@rpc("authority","call_remote","reliable")
func row_event(path: String,action: String) -> void:
	var n=Util.World().get_node_or_null(path)
	if n==null:return
	print("CONTACT_LOCAL_EVENT ",JSON.stringify([label,Time.get_unix_time_from_system(),action]))
	if action=="low_sanity":Util.Player().set_sanity(0)
	elif action=="provoke" and n.has_method("take_damage"):n.take_damage(50)
	elif action=="hit_actor" and n.has_method("take_damage"): n.take_damage(1)
	elif n.has_method("emit"): n.emit(action)

@rpc("authority","call_local","reliable")
func spawn_amalgam(point: Vector3) -> void:
	if Util.World().get_node_or_null("FixtureAmalgam")!=null:return
	var n=load("res://entities/npc/amalgam.tscn").instantiate()
	n.name="FixtureAmalgam"
	Util.World().add_child(n)
	n.global_position=point
	print("CONTACT_FIXTURE Amalgam original entity; natural spawn unverified")

@rpc("authority","call_local","reliable")
func scene_actor_event(path: String,event: String) -> void:
	var n=Util.World().get_node_or_null(path)
	if n!=null and n.has_method("emit"):n.emit(event)

@rpc("authority","call_local","reliable")
func scene_event(event: String) -> void:
	if event=="release_mannequins":Util.World()._release_mannequins()
	else:Util.World().emit(event)
