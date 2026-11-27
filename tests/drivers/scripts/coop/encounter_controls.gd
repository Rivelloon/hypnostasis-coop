extends "res://scripts/coop/encounter_followup.gd"

@rpc("authority","call_local","reliable")
func actor_event(path: String, value: String) -> void:
	var actor=Util.World().get_node_or_null(path)
	if actor:actor.emit(value)

@rpc("authority","call_local","reliable")
func original_door(path: String) -> void:
	var door=Util.World().get_node_or_null(path)
	if door:door.interacted.emit()

@rpc("authority","call_local","reliable")
func timed_choices(path: String) -> void:
	var p=Util.Player()
	var a=Util.World().get_node_or_null(path)
	if not a:return
	for tick in 45:
		if label.is_empty():return
		var hud=p.hud
		var buttons=hud.find_children("*","BaseButton",true,false)
		var choice=null
		for b in buttons:
			if b.is_visible_in_tree() and not b.disabled and str(b.get("text")) in ["Yes","是","好","石头","Rock","同意"]:
				choice=b;break
		if choice:
			stamp("visible choice",[str(choice.name),str(choice.text)])
			choice.pressed.emit()
		elif p.is_reading_messages():Util.next_message()
		stamp("gamble progress",[a._gamble_wins_this_match,a._gamble_losses_this_match,a._gamble_hit_count,p.is_reading_messages()])
		await delay(.16)

func original_instance(id: String):
	var fallback=null
	for n in actors_for(id):
		if fallback==null:fallback=n
		match id:
			"hanged":
				if n.get("drop_reference"):return n
			"masked":
				if str(n.get("dialogue_option"))=="19":return n
			"alcoholic":
				if n.get("weapon_type")==1 and n.is_visible_in_tree() and n.can_process():return n
			"dolores_haunt":
				if not n.passive:return n
			"mannequin7":
				if n.can_process() and n.is_visible_in_tree():return n
			"surgeon":
				if n.get("sleep")==true:return n
			_:
				if n.can_process() and n.is_visible_in_tree():return n
	return fallback

func trial(raw: String) -> void:
	var id=raw.get_slice(":",0)
	var lead=1 if "--gap-host" in OS.get_cmdline_user_args() else guest
	var other=guest if lead==1 else 1
	var key=raw+(":host" if lead==1 else ":guest")
	if not await restore_branch():block(key,"checkpoint restore");return
	var a=original_instance(id)
	if "--review-floor" in OS.get_cmdline_user_args():
		var floor_point=find_stage()
		if floor_point!=null:
			stage_actor.rpc(id,floor_point,id=="vicar")
			await delay(.5)
			a=staged_actor
	if not is_instance_valid(a):
		block(key,"no authored candidate in this map");return
	var path=str(Util.World().get_path_to(a))
	branch_health.rpc()
	begin_window.rpc(key,path)
	stamp("roles",[lead,other,path,a.get("dialogue_option"),a.get("weapon_type")])
	if id!="mannequin7":shield_others.rpc(path)
	var near=point_for(a,2.0)
	if near==null:near=a.global_position+Util.get_forward(a)*1.35
	var far=near+Vector3.RIGHT*9
	match id:
		"dysmorphia":
			halt_brain.rpc(path)
			var muzzle=a.range_attack_entity_start_node
			if muzzle:
				var start=muzzle.global_position
				var dir=Vector3(near.x-start.x,0,near.z-start.z).normalized()
				if dir.length_squared()<.1:dir=Vector3.FORWARD
				start=near+Vector3.UP*1.05
				var front=start+dir*.9-Vector3.UP*.9
				var back=start+dir*2.6-Vector3.UP*.9
				place(lead,front);place(other,back)
				await delay(1.1)
				var net=a.net
				var dest=back+Vector3.UP*.9
				var asset=a.range_attack_entity.resource_path
				stamp("single shot",[lead,str(front),other,str(back),str(start)])
				net.spawn_projectile(start,dest,dir,400,NPCBase.RangeAttackAimMode.LOOK_AT_PLAYER,"frontTest",other)
				session().scene_rpc(net,"_net_projectile",[start,dest,dir,400,NPCBase.RangeAttackAimMode.LOOK_AT_PLAYER,asset,"frontTest",other])
				await delay(2.5)
		"butcher_frog":
			var ground=floor_sample(near+Vector3.UP*1.5,5)
			if ground.has("position"):
				var pts=ground.position
				var at=Vector3(pts[0],pts[1]+.12,pts[2])
				place(lead,far);place(other,far+Vector3.RIGHT)
				var ball=load("res://entities/npc/projectile/projectile_frog_spit_large.tscn").instantiate()
				ball.set_meta("mp_net",a.net)
				ball.set_meta("mp_id","floor-control")
				ball.npc_owner=a
				Util.World().add_child(ball)
				ball.global_position=at
				ball.remove(a)
				stamp("stock ground impact",str(at))
				await delay(.35)
				place(lead,at);await delay(1.6)
				place(lead,far);place(other,at);await delay(1.6)
				place(other,far);await delay(1)
		"anemone":
			if await approach(a,lead,other,near):
				await start_clip(a,"attack");await delay(2)
				place(other,far);place(lead,near+Vector3.UP*20)
				if lead==1:death()
				else:death.rpc_id(lead)
				a.net.notice(other)
				if await until(func():return a.net.target_peer==other,5):
					await delay(.35)
					hand_control.rpc(path)
					await delay(4)
				else:block(label,"second player did not acquire lock")
		"hanged":
			if a.get("drop_reference"):
				var point=a.drop_reference.global_position
				place(lead,point);place(other,far)
				actor_event.rpc(path,"drop")
				stamp("drop target",str(point))
				await delay(2)
				stamp("after drop",[str(a.global_position),a.can_process()])
			else:block(label,"all instances lack drop reference")
		"mannequin7":
			var doors=Util.World().find_children("*","Node3D",true,false)
			var door=null
			for n in doors:
				if n is DoorTransform:door=n;break
			if door:original_door.rpc(str(Util.World().get_path_to(door)))
			for n in actors_for(id):stamp("door release",[str(Util.World().get_path_to(n)),n.process_mode,n.can_process(),n.is_visible_in_tree(),n._inactive_timer])
			place(lead,near);place(other,far);await delay(8.5)
			stamp("after door grace",[a._held,a._inactive_timer,a.can_process(),a._caught])
		"masked":
			if str(a.dialogue_option)!="19":block(label,"no original gambler in this room")
			else:
				place(lead,near);place(other,near+Vector3.RIGHT*.55)
				await delay(.4)
				if lead==1:a.emit("talk")
				else:actor_event.rpc_id(lead,path,"talk")
				await delay(.2)
				if other==1:a.emit("talk")
				else:actor_event.rpc_id(other,path,"talk")
				timed_choices.rpc(path)
				await delay(8)
		"butcher_rabbit","froggy","dolores_haunt":
			serial+=1
			paired_ready.clear()
			ready_for_action.rpc(serial)
			await until(func():return paired_ready.size()>=2,10)
			stamp("both capable",paired_ready.duplicate())
			if not paired_ready.get(1,false) or not paired_ready.get(guest,false):block(label,"unable to move or receive damage after original dialogue")
			elif id=="butcher_rabbit":
				if await approach(a,lead,other,near) and await start_clip(a,"attack_chainsaw1"):
					place(other,near)
					stamp("saw starts",[lead,a.net.target_peer])
					if lead==guest:
						depart.rpc_id(lead)
						await until(func():return not multiplayer.get_peers().has(guest),3)
						leaving=multiplayer.get_peers().is_empty()
					else:death()
					await delay(5)
				else:block(label,"chainsaw with specified target did not start")
			elif id=="froggy":
				var station=gun_station(a)
				if station!=null:
					place(lead,station);place(other,far)
					await delay(.4)
					if lead==1:equip_and_fire(path)
					else:equip_and_fire.rpc_id(lead,path)
					await delay(6)
				else:block(label,"no unobstructed gun station")
			else:
				place(lead,near);place(other,far)
				local_gaze.rpc()
				actor_event.rpc(path,"activate")
				await delay(.6)
				if a.has_method("_open_danger_window"):a._open_danger_window()
				await delay(8)
		"alcoholic":
			var pair=cast_pair(a)
			if a.weapon_type!=1 or pair.size()!=2:block(label,"active brick carrier lacks two clear lines")
			else:
				place(lead,pair[0]);place(other,pair[1]);a.net.notice(lead)
				await delay(.5)
				await start_clip(a,"throw")
				await delay(4)
		"surgeon":
			stamp("native sleep",[a.get("sleep"),a.can_process(),a.is_visible_in_tree()])
			place(lead,near);place(other,far)
			await delay(6)
		"cradle":
			place(other,far);place(lead,near)
			a.net.notice(lead)
			await delay(.4)
			place(other,near);place(lead,far)
			a.take_damage(45,HitBox.HitGroup.HEAD,true)
			stamp("cross during head hit",[a.get("_head_health"),a._has_burst])
			await delay(5)
		"vicar","dark_beast","cure","writhe","folded","creation","hatred","negative","mishap":
			await discriminating(a,id,lead,other,near,far,path)
		"butcher_bear":
			for n in actors_for("butcher"):stamp("butcher identity",[str(Util.World().get_path_to(n)),n.scene_file_path,n==a])
		"stasis_trap":
			var muzzle=a.range_attack_entity_start_node
			if muzzle:
				var start=muzzle.global_position-Vector3.UP*.85
				var dir=Util.get_forward(a)
				place(lead,start+dir*2);place(other,start+dir*4)
				await delay(1.5)
				stamp("single trap start",children_seen.duplicate())
				a.emit("fire")
				await delay(2)
		_:
			await test_action(a,id,lead,other,near,path)
	close_or_depart()

@rpc("authority","call_local","reliable")
func hand_control(path: String) -> void:
	var a=Util.World().get_node_or_null(path)
	if not a:return
	a._minimum_attack_interval=0
	a._on_animation_start("attack")
	for tick in 14:
		var p=a.net.tp()
		stamp("hand ascent",[a._attack_gen,a.net.target_peer,a._pooled_projectile.get_instance_id(),str(a._pooled_projectile.global_position),str(p.global_position)])
		await delay(.22)


@rpc("authority","call_local","reliable")
func equip_and_fire(path: String) -> void:
	var p=Util.Player()
	if not p.get_active_weapon():
		var item=Items.item_table["weapon_g17"].duplicate(true)
		item.clip_size=8
		p.equip_weapon(2,item,false)
		p._switch_weapon(2)
		await until(func():return p.get_active_weapon()!=null and not p.animation.is_playing(),4)
	stamp("gun ready",[p.get_active_weapon()!=null,p.is_frozen(),p.is_reading_messages()])
	await detail_event(path,"weapon")

func discriminating(a: Node,id: String,lead: int,other: int,near: Vector3,far: Vector3,path: String) -> void:
	if id=="mishap":
		var group=actors_for(id)
		for b in group:
			var ground=floor_sample(b.global_position+Vector3.UP,4)
			var gap=null
			if ground.has("position"):gap=b.global_position.y-float(ground.position[1])
			stamp("ground distance",[str(b.name),b.get("is_spawned_from_rupture"),gap,str(b.velocity),b.is_on_floor()])
		await super.special_case(a,id,lead,other,near,path)
		return
	if id=="negative":
		var dir=Vector3.RIGHT
		place(lead,a.global_position+dir*.35);place(other,far)
		a.net.notice(lead)
		await delay(.45)
		a._do_blast()
		stamp("native spear",lead)
		await delay(3.5)
		place(lead,far);place(other,near)
		a.net.notice(other)
		await delay(.6)
		a._do_dark_sphere()
		stamp("native poison",other)
		await delay(4)
		return
	if id=="dark_beast":
		if not a._fight_started:a.emit("start")
		if not await until(func():return a._fight_started and not a._invulnerable,15):block(label,"boss introduction still active");return
		place(lead,a.global_position+Vector3.RIGHT*2.5);place(other,far+Vector3.RIGHT*5)
		await delay(.5)
		a.net.notice(lead)
		var before=a._health
		a.take_damage(before*.53,1,true)
		stamp("native half health",[before,a._health,a.get_max_health(),a.net.target_peer])
		if a._health<=0 or a._health>=a.get_max_health()*.5:block(label,"did not cross chain threshold alive");return
		await delay(1.5)
		halt_brain.rpc(path)
		a._spawn_shockwave()
		stamp("wave without melee",str(a.global_position))
		await delay(3)
		return
	if id=="vicar":
		place(lead,near);place(other,far)
		a.net.notice(lead);a.net._pick_target(3)
		if not await until(func():return a.net.target_peer==lead,4):block(label,"no verified spell target");return
		for i in 5:
			if not is_instance_valid(a) or a.dead():return
			a._minimum_attack_interval=0
			a._on_animation_start("attack_alchemy")
			stamp("warned spell",[i,a.range_attack_entity.resource_path,a.net.target_peer])
			await delay(4.0)
		return
	if id=="writhe":
		place(lead,near);place(other,far)
		a.net.notice(lead)
		await delay(.5)
		await start_clip(a,"leap_start")
		if not await until(func():return str(a.state_machine.get_current_node())=="leaping",3):block(label,"leap did not start");return
		stamp("leap state",[a._grabbed_player,a.net.target_peer])
		place(lead,a.global_position+Util.get_forward(a)*.7)
		await delay(1.5)
		stamp("post contact",[a._grabbed_player,str(a.state_machine.get_current_node())])
		return
	if id=="folded":
		var first=a.global_position+Util.get_forward(a)*.8
		place(lead,first);place(other,far+Vector3.UP*18)
		await delay(.5)
		if not await until(func():return a.net.target_peer==lead,4):block(label,"no first natural detection");return
		if lead==1:death()
		else:death.rpc_id(lead)
		place(other,a.global_position+Util.get_forward(a)*.75)
		for tick in 10:
			stamp("natural survivor",eligible(a,other));await delay(.35)
		return
	place(lead,near);place(other,far+Vector3.UP*20)
	a.net.notice(lead)
	if not await until(func():return a.net.target_peer==lead,4):block(label,"native attack target absent");return
	var clip={"creation":"abnormal_attack2","cure":"attack_multiple","hatred":"attack_wide"}[id]
	place(lead,a.global_position+Util.get_forward(a)*.9)
	a._minimum_attack_interval=0
	await start_clip(a,clip)
	stamp("timed move",[clip,lead,other])
	await delay(1.10 if id=="cure" else .25)
	place(other,a.global_position+Util.get_forward(a)*.85)
	if id=="cure":
		if lead==guest:
			depart.rpc_id(guest)
			await until(func():return not multiplayer.get_peers().has(guest),3)
			leaving=multiplayer.get_peers().is_empty()
		else:death()
	else:place(lead,near_opposite(a,near))
	await delay(5.5)

