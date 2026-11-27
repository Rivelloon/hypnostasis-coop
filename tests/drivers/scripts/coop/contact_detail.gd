extends "res://scripts/coop/contact_isolation.gd"
## Private paired measurements. Movement and input are staged, damage uses game callbacks.
var first_loss = false
var last_hp = -1.0
var next_detail = 0
var previous_detail = []
var pinned_actor: Node3D
var paired_ready = {}
var original_center := Vector3.ZERO
var serial = 0

@rpc("authority","call_local","reliable")
func open_observation(key: String,path: String) -> void:
	last_hp=-1
	previous_detail=[]
	super(key,path)
	Util.Player().set_meta("contact_measure", key)
	if is_instance_valid(observed):original_center=observed.global_position

@rpc("authority","call_local","reliable")
func close_observation() -> void:
	var p=Util.Player()
	if is_instance_valid(p):
		p.remove_meta("contact_measure")
		var w=p.get_active_weapon()
		print("DETAIL_END ",JSON.stringify([label,Time.get_unix_time_from_system(),p.get_health(),p.alive(),p.is_frozen(),p.is_invincible(),p.global_position.distance_to(original_center),is_instance_valid(observed),str(w.name) if w!=null else "",w.clip1() if w!=null else -1,Util.World().scene_file_path]))
	super()

func _process(delta: float) -> void:
	super(delta)
	if label.is_empty() or Util.Player()==null: return
	var p=Util.Player()
	var hp=p.get_health()
	if last_hp>=0 and hp<last_hp and not multiplayer.is_server():
		first_drop.rpc_id(1,label,hp)
	last_hp=hp
	if not is_instance_valid(observed):return
	var a=observed
	var fields={}
	for k in ["mode","_is_in_special_area","_madness_level_cooldown","_can_see_player","_was_seeing_player","_caught","_held","_dead","_look_timer","_danger_timer","_harmless_window","_hit_count","_gehenna_choice_pending","_is_stage_two","_head_health","_is_headless","variant","_destroyed","_detected","_last_interval"]:
		var v=a.get(k)
		if typeof(v) in [TYPE_BOOL,TYPE_INT,TYPE_FLOAT]:fields[k]=snappedf(float(v),.1) if typeof(v)==TYPE_FLOAT else v
	if label.begins_with("froggy:"):
		var space=a.get_world_3d().direct_space_state
		var direction=p.global_position+Vector3.UP-a.global_position
		fields.blast_clear=not Util.trace_line(a.global_position,direction.normalized(),space,direction.length(),1).hit
		fields.in_sphere=p in Util.get_entities_in_sphere(a.global_position,4.25,space,null)
	if a.get("head_meshes")!=null:
		fields.heads=[]
		for mesh in a.head_meshes:fields.heads.append(mesh.visible)
	if a.get("directional_light")!=null:fields.energy=snappedf(a.directional_light.light_energy,.1)
	for k in ["raycast_detector","vis_raycast"]:
		var ray=a.get(k)
		if ray!=null:fields[k]=ray.get_collider()==p
	if a.has_method("_is_player_looking_at_self"):fields.looking=a._is_player_looking_at_self()
	if a.has_method("_can_catch_player"):fields.catchable=a._can_catch_player()
	var state=[hp,p.alive(),p.is_frozen(),p.is_invincible(),p.is_reading_messages(),fields]
	if state!=previous_detail or Time.get_ticks_msec()>=next_detail:
		previous_detail=state
		next_detail=Time.get_ticks_msec()+330
		print("DETAIL_STATE ",JSON.stringify([label,Time.get_unix_time_from_system(),state,snappedf(a.global_position.distance_to(p.global_position),.01)]))

@rpc("any_peer","call_remote","reliable")
func first_drop(key: String,_hp: float) -> void:
	if multiplayer.get_remote_sender_id()==guest and key==label:first_loss=true

@rpc("authority","call_local","reliable")
func ready_for_action(ticket: int) -> void:
	var p=Util.Player()
	for i in 32:
		if p==null or not is_instance_valid(p):break
		if p.is_reading_messages():Util.next_message()
		if p.alive() and not p.is_frozen() and not p.is_reading_messages() and not p.is_invincible():break
		await delay(.25)
	var ok=is_instance_valid(p) and p.alive() and not p.is_frozen() and not p.is_reading_messages() and not p.is_invincible()
	print("DETAIL_READY ",JSON.stringify([ticket,ok,str(Util.World().scene_file_path)]))
	if multiplayer.is_server():paired_ready[1]=ok
	else:reply_ready.rpc_id(1,ticket,ok)

@rpc("any_peer","call_remote","reliable")
func reply_ready(ticket: int,ok: bool) -> void:
	if multiplayer.get_remote_sender_id()==guest and ticket==serial:paired_ready[guest]=ok

func on_entity_added(n: Node) -> void:
	super(n)
	if label.is_empty() or not n is Node3D or n.scene_file_path.is_empty():return
	if n.scene_file_path.contains("tentacle") or n.scene_file_path.contains("/props/loot") or n.scene_file_path.contains("/npc/") or n.scene_file_path.contains("/items/") or n.scene_file_path.contains("/projectile/"):
		if n.scene_file_path.contains("/projectile/"):
			print("DETAIL_PROJECTILE_RULE ",JSON.stringify([label,n.get_meta("mp_id",""),n.scene_file_path,n.get("remove_on_hit"),n.get("remove_on_hit_delay"),n.get("damage"),n.get("damage_type"),str(n.get_script().resource_path) if n.get_script()!=null else ""]))
		print("DETAIL_BORN ",JSON.stringify([label,Time.get_unix_time_from_system(),n.scene_file_path,n.get_meta("mp_id",""),str(n.get_path())]))
		n.tree_exiting.connect(detail_exit.bind(n,label),CONNECT_ONE_SHOT)
		if n.has_signal("body_entered"):n.body_entered.connect(detail_contact.bind(n))

func detail_contact(body: Node,n: Node) -> void:
	if not label.is_empty():
		print("DETAIL_CONTACT ",JSON.stringify([label,Time.get_unix_time_from_system(),n.scene_file_path,n.get_meta("mp_id",""),str(body.get_path())]))

func detail_exit(n: Node,key: String) -> void:
	if key==label:print("DETAIL_EXIT ",JSON.stringify([label,Time.get_unix_time_from_system(),n.scene_file_path,n.get_meta("mp_id","")]))

@rpc("authority","call_local","reliable")
func detail_event(path: String,action: String) -> void:
	var a=Util.World().get_node_or_null(path)
	if a==null:return
	var p=Util.Player()
	if action=="weapon":
		var w=p.get_active_weapon()
		if w==null:
			p._switch_to_any_weapon()
			await delay(1)
			w=p.get_active_weapon()
		if w!=null:
			await until(func():return not p.animation.is_playing(),2)
		if w==null or p.is_frozen() or p.is_reading_messages():
			print("DETAIL_BLOCK ",label," no usable equipped weapon");return
		print("DETAIL_ARMED ",JSON.stringify([label,w.name,w.clip1(),p.cam.current,p.is_frozen(),p.is_invincible()]))
		var candidates=[a.global_position+Vector3.UP*.10,a.global_position+Vector3.UP*.35]
		for col in a.find_children("*","CollisionShape3D",true,false):
			if not col.disabled and col.shape!=null and col.get_parent() is StaticBody3D:
				candidates.push_front(col.global_position)
				var geometry=col.shape.get_debug_mesh()
				if geometry!=null:candidates.push_front(col.to_global(geometry.get_aabb().get_center()))
		for target in candidates:
			var delta=target-p.raycast.global_position
			var sight=Util.trace_line(p.raycast.global_position,delta.normalized(),p.get_world_3d().direct_space_state,delta.length()+.2,4101)
			print("DETAIL_AIM ",JSON.stringify([label,str(sight.collider.get_path()) if sight.hit else "",str(target),str(a.global_position)]))
			var direction=delta.normalized()
			p.eye.global_rotation.y=atan2(-direction.x,-direction.z)
			p.cam.rotation.x=asin(clampf(direction.y,-1,1))
			p.eye.force_update_transform()
			p.cam.force_update_transform()
			p.raycast.force_update_transform()
			await get_tree().physics_frame
			p.raycast.force_raycast_update()
			var dir=(p.raycast.get_collision_point()-p.raycast.global_position).normalized()
			var result=Util.trace_line(p.raycast.global_position,dir,p.get_world_3d().direct_space_state,1000,4101)
			var hit=result.collider if result.hit else null
			if hit==null or (hit!=a and not a.is_ancestor_of(hit)):
				if sight.hit and (sight.collider==a or a.is_ancestor_of(sight.collider)):
					print("DETAIL_AIM_ONLY ",label," camera alignment approximate, execute normal shot")
				else:
					print("DETAIL_RAY ",JSON.stringify([label,str(hit.get_path()) if hit!=null else "miss"]))
					continue
			if not is_instance_valid(a):return
			print("DETAIL_WEAPON ",JSON.stringify([label,Time.get_unix_time_from_system(),w.name,str(hit.get_path()),p.is_invincible(),p.global_position.distance_to(a.global_position)]))
			Input.action_press("fire1")
			await get_tree().physics_frame
			await get_tree().physics_frame
			Input.action_release("fire1")
			return
		print("DETAIL_BLOCK ",label," weapon ray missed authored collider")
	elif action=="release":Util.World()._release_mannequins()
	elif action=="danger":
		a.activate()
		a._open_danger_window()
	elif action=="turn":
		var d=a.global_position-p.global_position
		p.eye.global_rotation.y=atan2(-d.x,-d.z)
	elif action=="choice":
		for i in 12:
			if not is_instance_valid(a) or not p.is_reading_messages():break
			Util.next_message()
			Util.confirm_choice()
			await delay(.18)
	elif action=="sanity":p.set_sanity(0)
	elif action=="repeat":
		for i in 3:
			a.take_damage(1,1,true)
			await delay(.45)
	elif action=="cut":
		a.disable_head(0)
	elif action in ["tentacle","ring"]:
		if action=="tentacle":a._spawn_tentacle()
		else:a._spawn_tentacle_ring()
	elif action=="head":
		if a.has_method("take_damage"):
			print("DETAIL_HEAD ",JSON.stringify([label,a.get("_head_health")]))
			a.take_damage(15,HitBox.HitGroup.HEAD,true)
	elif action=="fire" or action=="destroy" or action in ["area_special_enter","light"]:a.emit(action)

func run() -> void:
	guest=multiplayer.get_peers()[0]
	roster=[1,guest]
	for raw in jobs:
		var fields=raw.split(":")
		var full_id=fields[0]
		var id=full_id.get_slice("~",0)
		var action=fields[1]
		if not await restore_branch():
			print("DETAIL_BLOCK ",raw," restore");continue
		serial+=1
		paired_ready.clear()
		ready_for_action.rpc(serial)
		await until(func():return paired_ready.size()==2,10)
		if paired_ready.size()!=2 or not (paired_ready.get(1,false) and paired_ready.get(guest,false)):
			print("DETAIL_BLOCK ",raw," players not actionable ",paired_ready);continue
		var n
		if "--contact-isolated" in OS.get_cmdline_user_args():
			var pos=find_stage()
			if pos==null:print("DETAIL_BLOCK ",raw," no clear stage");continue
			if id=="froggy" and "--contact-elevated" in OS.get_cmdline_user_args():pos+=Vector3.UP*.68
			stage_actor.rpc(full_id,pos,id in ["negative","negative2","rupture","infested","paranoia","despair_shadow"])
			await delay(.40)
			n=staged_actor
		else:
			var matches=actors_for(id)
			for candidate in matches:
				if not candidate.is_inside_tree():continue
				if id=="dolores_haunt" and candidate.get("passive")==true:continue
				if id=="madness" and action=="light" and candidate.get("directional_light")==null:continue
				n=candidate;break
		if not is_instance_valid(n):
			print("DETAIL_BLOCK ",raw," actor missing");continue
		var path=str(Util.World().get_path_to(n))
		var near=point_for(n,3.0 if action.begins_with("weapon") else (3.5 if action in ["range","range-reverse","sight"] else .82))
		var far=point_for(n,7.2)
		if action.begins_with("weapon") or action=="contact":
			for dist in [2.7,3.4,2.0,1.3,.75]:
				if near!=null:break
				near=point_for(n,dist)
			for dist in [8.2,5.4,6.1,10.0]:
				if far!=null:break
				far=point_for(n,dist)
		if action in ["eye","light","repeat","danger"] and (near==null or far==null):
			near=session().get_remote_players()[guest].global_position
			far=Util.Player().global_position
		if action.begins_with("weapon") and "--contact-ray-stations" in OS.get_cmdline_user_args():
			var station=gun_station(n)
			if station==null:
				print("DETAIL_BLOCK ",raw," no line to original gun collider from sampled stations")
				continue
			near=station
		if action=="cover":
			var covered=find_cover(n)
			if covered!=null:far=covered
			else:print("DETAIL_BLOCK ",raw," no verified occluding wall");continue
		if near==null or far==null:
			print("DETAIL_BLOCK ",raw," no measured floor");continue
		if id=="dark_beast":
			n.emit("start")
			await until(func():return n.get("_fight_started")==true and not n._invulnerable,14)
		branch_health.rpc()
		last_hp=-1
		first_loss=false
		interceptor=action in ["range","range-reverse"]
		intercepted_key=""
		open_observation.rpc(raw,path)
		if action=="reverse":
			stand(near)
			stand.rpc_id(guest,far)
			look_at_actor(path,true)
			look_at_actor.rpc_id(guest,path,false)
		else:
			stand(far)
			stand.rpc_id(guest,near)
			look_at_actor.rpc_id(guest,path,false)
		if action.begins_with("weapon") and action.ends_with("-host") or action=="range-reverse":
			stand(near)
			stand.rpc_id(guest,far)
			look_at_actor(path,false)
		if action.begins_with("weapon-both"):
			var offset=gun_station(n,near) if "--contact-ray-stations" in OS.get_cmdline_user_args() else point_for(n,3.65)
			if offset!=null:
				if action.ends_with("-host"):stand.rpc_id(guest,offset)
				else:stand(offset)
		await delay(.25)
		if not is_instance_valid(n):
			print("DETAIL_BLOCK ",raw," disappeared before stimulus");close_observation.rpc();continue
		if action.begins_with("weapon"):
			if action.ends_with("-host"):detail_event(path,"weapon")
			else:detail_event.rpc_id(guest,path,"weapon")
		elif action=="contact":
			stand.rpc_id(guest,n.global_position+Vector3.UP*.10)
		elif action=="reverse":detail_event.rpc(path,"release")
		elif action=="danger":
			detail_event.rpc(path,"danger")
			await delay(.12)
			detail_event.rpc_id(guest,path,"turn")
		elif action=="choice":
			detail_event.rpc_id(guest,path,"sanity")
			await delay(1.2)
			stand.rpc_id(guest,near)
			await delay(1)
			detail_event.rpc_id(guest,path,"choice")
		elif action=="repeat":detail_event.rpc_id(guest,path,"repeat")
		elif action in ["head","cut","tentacle","ring"]:detail_event(path,action)
		elif action=="light":
			detail_event.rpc_id(guest,path,"light")
			if n.get("area_special_ref")!=null:detail_event.rpc_id(guest,path,"area_special_enter")
		elif action in ["fire","destroy"]:detail_event.rpc_id(guest,path,action)
		if fields.size()>2 and is_instance_valid(n):
			var m=fields[2]
			if n.get("anim_tree")!=null and n.anim_tree.tree_root.has_node(m):
				n.state_machine.start(m,true)
				print("DETAIL_REQUEST ",JSON.stringify([raw,Time.get_unix_time_from_system(),m]))
		if action in ["chain","exit","area"]:
			var got=await until(func():return first_loss or not is_instance_valid(n),4)
			if got and first_loss and is_instance_valid(n):
				print("DETAIL_SWAP ",JSON.stringify([raw,Time.get_unix_time_from_system(),str(n.state_machine.get_current_node()) if n.get("state_machine")!=null else ""]))
				stand.rpc_id(guest,far)
				stand(near)
		await delay(18 if action=="light" else (10 if action in ["light","choice","reverse","sight","cover" ,"danger"] else 4.2))
		close_observation.rpc()
	completed.rpc()


func find_cover(n: Node3D) -> Variant:
	var source=n.global_position+Vector3.UP
	if n.get("vis_raycast")!=null:source=n.vis_raycast.global_position
	for dist in [5,9,13,17]:
		for i in 16:
			var around=n.global_position+Vector3.FORWARD.rotated(Vector3.UP,i*TAU/16.0)*dist
			var g=floor_sample(around+Vector3.UP*1.8,5)
			if not g.get("standing_clear",false):continue
			var q=g.position
			var point=Vector3(q[0],q[1]+.06,q[2])
			var delta=point+Vector3.UP-source
			if not Util.trace_line(source,delta.normalized(),n.get_world_3d().direct_space_state,delta.length(),1).hit:continue
			print("DETAIL_COVER ",JSON.stringify([label,source.distance_to(point),str(point)]))
			return point
	return null

func gun_station(a: Node3D,avoid: Variant=null) -> Variant:
	var points=[]
	for col in a.find_children("*","CollisionShape3D",true,false):
		if col.disabled or col.shape==null or not col.get_parent() is StaticBody3D:continue
		var geometry=col.shape.get_debug_mesh()
		points.append(col.to_global(geometry.get_aabb().get_center()) if geometry!=null else col.global_position)
	for dist in [2.2,3.4,1.45,2.8]:
		for i in 18:
			var pos=a.global_position+Vector3.FORWARD.rotated(Vector3.UP,i*TAU/18.0)*dist
			var g=floor_sample(pos+Vector3.UP*1.5,4.5)
			if not g.get("standing_clear",false):continue
			var coord=g.position
			var feet=Vector3(coord[0],coord[1]+.05,coord[2])
			if avoid!=null and feet.distance_to(avoid)<1.5:continue
			var p=Util.Player()
			var eye=feet+Vector3.UP*(p.raycast.global_position.y-p.global_position.y)
			for target in points:
				var delta=target-eye
				var ray=Util.trace_line(eye,delta.normalized(),a.get_world_3d().direct_space_state,delta.length()+.18,4101)
				if ray.hit and a.is_ancestor_of(ray.collider):
					print("DETAIL_STATION ",JSON.stringify([str(feet),str(ray.collider.get_path()),feet.distance_to(a.global_position)]))
					return feet
	return null
