extends "res://scripts/coop/monster_cast_case.gd"
## One independent encounter per restored save. Collect both player and child states.
var children_seen := {}
var active_hazards := {}
var last_frame_state := []
var clock_next := 0

func stamp(tag: String, data: Variant) -> void:
	print("RECHECK ",JSON.stringify([label,Time.get_unix_time_from_system(),tag,data]))

func _physics_process(delta: float) -> void:
	super(delta)
	if label.is_empty() or not is_instance_valid(Util.Player()):
		return
	var p=Util.Player()
	var a=observed
	var net=a.get_node_or_null("NpcNet") if is_instance_valid(a) else null
	var state=[p.alive(),p.get_health(),p.get("_is_poisoned"),p.get("_psychosis_level"),p.is_reading_messages()]
	if is_instance_valid(a):
		var attack=a.get("state_machine")
		state.append_array([net.target_peer if net else null,str(attack.get_current_node()) if attack else "",a.get("_has_burst"),a.get("_exploding"),a.get("_has_landed"),a.get("_flinch_serial"),a.get("_has_dropped"),a.get("_is_stage_two")])
	if state!=last_frame_state or Time.get_ticks_msec()>=clock_next:
		stamp("frame",[multiplayer.get_unique_id(),state,str(p.global_position),str(a.global_position) if is_instance_valid(a) else ""])
		last_frame_state=state
		clock_next=Time.get_ticks_msec()+450

@rpc("authority","call_local","reliable")
func begin_window(key: String,path: String) -> void:
	children_seen.clear()
	active_hazards.clear()
	last_frame_state=[]
	open_observation(key,path)

func on_entity_added(node: Node) -> void:
	super(node)
	if label.is_empty() or not node is Node3D or node.scene_file_path.is_empty():
		return
	var asset=node.scene_file_path.get_file().get_basename()
	if not (node.scene_file_path.contains("/projectile/") or asset in ["mishap","tentacle","tentacles_ring"]):
		return
	children_seen[asset]=int(children_seen.get(asset,0))+1
	trace_child.call_deferred(weakref(node),label,asset,int(children_seen[asset]))

func trace_child(ref: WeakRef,key: String,asset: String,ordinal: int) -> void:
	var n=ref.get_ref()
	if not is_instance_valid(n) or key!=label:return
	var id=[asset,ordinal,str(n.get_meta("mp_id",""))]
	var mist=asset.contains("mist") or asset.contains("ground_poison")
	if mist:active_hazards[n.get_instance_id()]=n
	stamp("spawn",[id,str(n.global_position)])
	n.tree_exiting.connect(child_left.bind(key,id,n.get_instance_id()),CONNECT_ONE_SHOT)
	if n.has_signal("body_entered"):
		n.body_entered.connect(func(body):
			if key==label:stamp("collision",[id,str(body.name),body==Util.Player()]))
	for tick in [0,1,2,3,4,5,6,7,8,9,10,11]:
		await delay(.15)
		n=ref.get_ref()
		if label!=key or not is_instance_valid(n):return
		var net=n.get_node_or_null("NpcNet")
		var target=n.get_meta("mp_target_peer",0)
		if net:target=net.target_peer
		stamp("child",[id,tick,target,str(n.global_position),str(n.get("direction")),n.get("_launched"),n.is_visible_in_tree()])

func child_left(key: String,id: Array,instance: int) -> void:
	active_hazards.erase(instance)
	if key==label:stamp("exit",id)

@rpc("authority","call_local","reliable")
func enter_patch(at: Vector3) -> void:
	position_at(at+Vector3.UP*.05)
	stamp("enter patch",[str(at),active_hazards.size()])

@rpc("authority","call_local","reliable")
func eye_contact(path: String) -> void:
	var a=Util.World().get_node_or_null(path)
	if not a:return
	var p=Util.Player()
	var d=a.global_position+Vector3.UP-p.eye.global_position
	p.eye.global_rotation.y=atan2(-d.x,-d.z)
	await get_tree().physics_frame
	Input.action_press("use")
	await get_tree().physics_frame
	Input.action_release("use")
	stamp("talk input",[p.is_reading_messages(),str(p.raycast.get_collider()) if p.get("raycast") else ""])

func eligible(a: Node,peer: int) -> Array:
	var net=a.get_node_or_null("NpcNet")
	if not net:return []
	var body=net.players().get(peer)
	if not is_instance_valid(body):return [peer,false]
	var senses=net._senses(body)
	return [peer,true,net._can_detect(body,senses.x,peer,0.0),str(body.global_position),net.target_peer,net._attack_target_peer]

func different_side(a: Node3D, near: Vector3) -> Vector3:
	var v=a.global_position-(near-a.global_position)
	var g=floor_sample(v+Vector3.UP*1.8,5)
	if g.get("standing_clear",false):return Vector3(g.position[0],g.position[1]+.05,g.position[2])
	return near+Vector3.RIGHT*2

func approach(a: Node,lead: int,other: int,near: Vector3) -> bool:
	place(other,near+Vector3.UP*22)
	place(lead,near)
	await delay(.5)
	if not is_instance_valid(a):return false
	var net=a.get_node_or_null("NpcNet")
	if not net:return false
	net.notice(lead)
	return await until(func():return is_instance_valid(a) and net.target_peer==lead,4)

func start_clip(a: Node,clip: String) -> bool:
	if not a.anim_tree or not a.anim_tree.tree_root.has_node(clip):return false
	a.state_machine.start(clip,true)
	return await until(func():return is_instance_valid(a) and str(a.state_machine.get_current_node())==clip,1)

func close_or_depart() -> void:
	if multiplayer.get_peers().is_empty():
		leaving=true
		close_observation()
	else:close_observation.rpc()

func lost_target(a: Node,id: String,clip: String,lead: int,other: int,near: Vector3) -> void:
	var net=a.get_node("NpcNet")
	if not await approach(a,lead,other,near):
		block(label,"no eligible opening target");return
	if not await start_clip(a,clip):
		block(label,"specified windup not entered");return
	place(other,different_side(a,near))
	await delay(.23)
	if not is_instance_valid(a):return
	stamp("windup before loss",[str(a.state_machine.get_current_node()),net.target_peer,lead])
	if net.target_peer!=lead:
		block(label,"target changed before loss");return
	if id=="cure" and lead==guest:
		depart.rpc_id(guest)
		await until(func():return not multiplayer.get_peers().has(guest),3)
		leaving=multiplayer.get_peers().is_empty()
	else:
		if lead==1:death()
		else:death.rpc_id(lead)
	for i in 12:
		if not is_instance_valid(a):return
		if i==3:
			place(other,point_for(a,1.0) if point_for(a,1.0)!=null else near)
			net.notice(other)
		stamp("survivor candidate",[i,eligible(a,other),str(a.state_machine.get_current_node()),str(Util.get_forward(a))])
		await delay(.4)

func shooting(a: Node,id: String,clip: String,lead: int,other: int,near: Vector3) -> void:
	var side=different_side(a,near)
	if id=="dysmorphia":
		place(lead,near+Vector3.UP*20);place(other,side+Vector3.UP*20)
		await delay(.6)
		stamp("pre exposure",a.net.target_peer)
		place(lead,near);place(other,side)
		await delay(.6)
	else:
		if not await approach(a,lead,other,near):block(label,"opening target unavailable");return
		place(other,side)
	var repeats=3 if id=="vicar" else 1
	for i in repeats:
		if not is_instance_valid(a):return
		if not await start_clip(a,clip):block(label,"authored cast did not start");return
		stamp("cast",[i,clip,a.net.target_peer,str(a.global_position)])
		if id in ["hollow","duality","rupture"]:
			var created=await until(func():return children_seen.size()>0,4.5)
			if not created:block(label,"no live projectile before target change");return
		else:await delay(.4)
		if id=="hollow":
			if lead==1:death()
			else:death.rpc_id(lead)
		elif id=="rupture" and lead==guest:
			depart.rpc_id(guest)
			await until(func():return not multiplayer.get_peers().has(guest),3)
			leaving=multiplayer.get_peers().is_empty()
		else:place(lead,side)
		place(other,near)
		stamp("cross or loss",[lead,other,children_seen.duplicate()])
		await delay(5)

func danger_zone(a: Node,id: String,lead: int,other: int,near: Vector3) -> void:
	if not await approach(a,lead,other,near):block(label,"initial detection failed");return
	var clip="attack_spit" if id=="butcher_frog" else "spew_long"
	if not await start_clip(a,clip):block(label,"no original cast");return
	if not await until(func():return not active_hazards.is_empty(),6):
		block(label,"no authored poison area");return
	var hazard=active_hazards.values()[0]
	if not is_instance_valid(hazard):block(label,"area expired before entry");return
	var point=hazard.global_position
	var far=point+Vector3.RIGHT*12
	if id=="slug":
		# Prevent new emissions while leaving existing mist and player status clocks running.
		halt_brain.rpc(str(Util.World().get_path_to(a)))
		a.state_machine.start("idle",true)
	place(other,far)
	if lead==1:enter_patch(point)
	else:enter_patch.rpc_id(lead,point)
	await delay(2.2)
	place(lead,far+Vector3.RIGHT)
	stamp("left field",[children_seen.duplicate(),active_hazards.size()])
	if id=="slug":
		var expired=await until(func():return active_hazards.is_empty(),15)
		stamp("last area gone",expired)
		await delay(24)
	else:await delay(3)

func repeated_hand(a: Node,lead: int,other: int,near: Vector3) -> void:
	if not await approach(a,lead,other,near):block(label,"first hand target");return
	if not await start_clip(a,"attack"):block(label,"first hand windup");return
	await delay(2)
	place(lead,near+Vector3.UP*20)
	place(other,near)
	await delay(.55)
	a.net.notice(other)
	if not await until(func():return a.net.target_peer==other,6):block(label,"second hand lock failed");return
	var first=a._pooled_projectile.get_instance_id()
	await delay(4)
	if a.net.target_peer!=other:block(label,"lost second target before recast");return
	await start_clip(a,"attack")
	stamp("recast locked",[other,a.net.target_peer,first,a._pooled_projectile.get_instance_id()])
	await delay(4)

func arm_probe(a: Node,path: String,lead: int,other: int) -> void:
	var index=1 if lead==1 else 0
	halt_brain.rpc(path)
	place(other,a.global_position+Vector3.RIGHT*10)
	if lead==1:follow_arm(path,index)
	else:follow_arm.rpc_id(lead,path,index)
	await delay(.55)
	branch_health.rpc()
	stamp("single arm start",[lead,index])
	arm_callback.rpc(path)
	await delay(1.5)
	follow_arm.rpc(path,-1)


func special_case(a: Node,id: String,lead: int,other: int,near: Vector3,path: String) -> void:
	var far=different_side(a,near)
	match id:
		"negative2":await arm_probe(a,path,lead,other)
		"torcher":
			if not await approach(a,lead,other,near):block(label,"no target for flamethrower");return
			await start_clip(a,"attack_weapon")
			if not await until(func():return a.hurt_flamethrower.can_process() and a.hurt_flamethrower.is_visible_in_tree(),5):
				block(label,"flame never active");return
			var before=a._flinch_serial
			a.take_damage(25,HitBox.HitGroup.HEAD,true)
			stamp("damaging hit",[before,a._flinch_serial,a.hurt_flamethrower.can_process(),a.alive()])
			place(other,near)
			await delay(5)
		"cradle","trauma":
			place(other,far+Vector3.UP*22)
			place(lead,near)
			var prop="_has_burst" if id=="cradle" else "_exploding"
			if not await until(func():return is_instance_valid(a) and a.get(prop)==true,7):
				block(label,"natural trigger missing "+prop);return
			stamp("trigger frame",[a.net.target_peer,lead,prop,str(a.global_position)])
			if id=="trauma":
				if a.net.target_peer!=lead:block(label,"wrong initial explosion target");return
				if lead==1:death()
				else:death.rpc_id(lead)
			else:place(lead,far)
			place(other,near)
			await delay(4)
		"stasis_trap":
			var muzzle=a.get("range_attack_entity_start_node")
			if not muzzle:block(label,"muzzle missing");return
			var d=Util.get_forward(a)
			var base=muzzle.global_position-Vector3.UP*.85
			place(lead,base+d*4);place(other,base+d*1.8)
			await delay(.5)
			stamp("single emission",children_seen.duplicate())
			scene_actor_event.rpc(path,"fire")
			await delay(3)
		"reflection":
			var cover=find_cover(a)
			if cover==null:block(label,"original cover absent");return
			place(lead,near);place(other,cover)
			await delay(1.1)
			place(lead,cover);place(other,near)
			stamp("visibility reversed",[str(cover),str(near),a.get("mode")])
			await delay(8)
		"masked":
			place(lead,near);place(other,near+Vector3.RIGHT*.45)
			await delay(.4)
			if lead==1:eye_contact(path)
			else:eye_contact.rpc_id(lead,path)
			await delay(.3)
			if other==1:eye_contact(path)
			else:eye_contact.rpc_id(other,path)
			await delay(3)
		"surgeon":
			stamp("community form",[path,a.can_process(),a.is_visible_in_tree(),a.get("sleep")])
			place(lead,near);place(other,far)
			await delay(6)
		"paranoia":
			if not await approach(a,lead,other,near):block(label,"headless target precondition");return
			a.take_damage(45,HitBox.HitGroup.HEAD,true)
			stamp("head damage",a.get("_head_health"))
			place(lead,far);place(other,near)
			await delay(6)
		"dark_beast":
			if not a._fight_started:a.emit("start")
			if not await until(func():return a._fight_started and not a._invulnerable,15):
				block(label,"boss not vulnerable");return
			place(lead,near);place(other,far)
			await start_clip(a,"attack_shockwave")
			stamp("wave only",[a.get("_roar_pending"),a.net.target_peer])
			await delay(5)
		"abomination":
			if not await approach(a,lead,other,near):block(label,"initial charge target");return
			place(lead,far);place(other,near)
			for i in 20:
				stamp("turn sample",[str(a.state_machine.get_current_node()),str(a.global_position),a.rotation.y,a.net.target_peer])
				await delay(.15)
		"mishap":
			var partner=null
			for n in actors_for(id):
				if n!=a and n.can_process() and n.is_visible_in_tree() and n.alive():partner=n;break
			if not partner:block(label,"no second living mishap");return
			var point=point_for(partner,1.5)
			if point==null:block(label,"second grounded station unavailable");return
			place(lead,near);place(other,point)
			await delay(.5)
			for i in 8:
				stamp("pair",[a.is_on_floor(),partner.is_on_floor(),eligible(a,lead),eligible(partner,other)])
				await delay(.3)
		"rotten":
			for area in actors_for("rotten_trigger"):
				if not area.is_ancestor_of(a):continue
				var shapes=area.find_children("*","CollisionShape3D",true,false).filter(func(n):return n.get_parent() is Area3D and not a.is_ancestor_of(n) and not n.disabled)
				if shapes.is_empty():break
				var center=shapes[0].global_position
				position_at.rpc(center)
				stamp("both enter trigger",[path,str(center),a.get("_has_dropped")])
				await delay(5)
				return
			block(label,"no unused original ambush sensor")
		"cultist":
			if not await approach(a,lead,other,near):block(label,"original eye target");return
			var key="RecheckEye"
			var pos=a.global_position+Vector3.UP
			a._mp_spawn_blood_eye(key,pos,lead)
			session().scene_rpc(a,"_net_blood_eye",[key,pos,lead])
			await delay(.5)
			var eye=Util.World().get_node_or_null(key)
			if not eye:block(label,"eye not spawned");return
			place(other,eye.global_position)
			if lead==guest:
				depart.rpc_id(guest)
				await until(func():return not multiplayer.get_peers().has(guest),3)
				leaving=multiplayer.get_peers().is_empty()
			else:
				a.take_damage(10000,1,true)
			for i in 10:
				if not is_instance_valid(eye):stamp("eye removed",i);return
				stamp("eye after loss",[i,eye.get_meta("mp_target_peer",0),eye._mp_target()==Util.Player() if eye.has_method("_mp_target") else null,is_instance_valid(a) and a.alive()])
				await delay(.35)
		"anemone":await repeated_hand(a,lead,other,near)

func trial(raw: String) -> void:
	var fields=raw.split(":")
	var id=fields[0].get_slice("~",0)
	var action=fields[1]
	var clip=fields[2] if fields.size()>2 else ""
	var lead=1 if "--gap-host" in OS.get_cmdline_user_args() else guest
	var other=guest if lead==1 else 1
	var key=raw+(":host" if lead==1 else ":guest")
	position_at.rpc(null)
	if not await restore_branch():block(key,"checkpoint / map restore");return
	var a=null
	if "--review-floor" in OS.get_cmdline_user_args():
		var floor_point=find_stage()
		if floor_point==null:block(key,"test floor unavailable");return
		stage_actor.rpc(fields[0],floor_point,id in ["infested","cultist","paranoia"])
		await delay(.4)
		a=staged_actor
	else:
		a=target_for(id)
		if id in ["surgeon","reflection","masked","stasis_trap","rotten","alcoholic"]:
			for n in actors_for(id):
				if id=="rotten" and (n.get("_has_dropped")!=false or not n.hanging):continue
				if id=="reflection" and n.get("mode")!=1:continue
				if id=="alcoholic" and fields[0].ends_with("~brick") and int(n.weapon_type)!=1:continue
				a=n;break
	if not is_instance_valid(a):block(key,"requested original instance unavailable");return
	var path=str(Util.World().get_path_to(a))
	if id!="mishap":shield_others.rpc(path)
	var near=point_for(a,3 if action in ["cast","zone"] else 1.45)
	if near==null:
		if id in ["negative2","masked","reflection","stasis_trap","rotten","surgeon"]:near=a.global_position+Vector3.RIGHT*1.4
		else:block(key,"no clear station at original actor");return
	branch_health.rpc()
	begin_window.rpc(key,path)
	stamp("roles",[lead,other,path,a.get("variant"),a.get("weapon_type")])
	match action:
		"loss":await lost_target(a,id,clip,lead,other,near)
		"cast":await shooting(a,id,clip,lead,other,near)
		"zone":await danger_zone(a,id,lead,other,near)
		_:await special_case(a,id,lead,other,near,path)
	close_or_depart()

func run() -> void:
	guest=multiplayer.get_peers()[0]
	roster=[1,guest]
	for raw in jobs:
		await trial(raw)
		if leaving:break
	if leaving:completed()
	else:completed.rpc()

