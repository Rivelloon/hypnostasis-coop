extends "res://scripts/coop/encounter_controls.gd"

# Every observation starts with a restored team slot. Monitors only read engine state.
var audit_tick := 0
var audit_nodes := []
var audit_phase := ""

@rpc("authority", "call_local", "reliable")
func phase(value: String) -> void:
	audit_phase = value
	stamp("phase", value)

func on_entity_added(node: Node) -> void:
	super(node)
	if label.is_empty() or not node is Node3D: return
	var script = node.get_script()
	var script_path = script.resource_path if script else ""
	if script_path.ends_with("dark_beast_shockwave.gd") or node.scene_file_path.get_file().get_basename() in ["tentacle", "tentacles_ring", "projectile_hollow_orb", "projectile_negative_poison_sphere", "cultist_blood_eye", "mishap", "projectile_cultist_ground_flame"]:
		audit_nodes.append(weakref(node))

func _physics_process(delta: float) -> void:
	super(delta)
	if label.is_empty() or not is_instance_valid(observed) or Time.get_ticks_msec() < audit_tick: return
	audit_tick = Time.get_ticks_msec() + 100
	var p = Util.Player()
	var a = observed
	var mobile = []
	for ref in audit_nodes.duplicate():
		var n = ref.get_ref()
		if not is_instance_valid(n):
			audit_nodes.erase(ref)
			continue
		var net = n.get_node_or_null("NpcNet")
		mobile.append([n.scene_file_path.get_file(), n.get_meta("mp_id", ""), n.name, str(n.global_position), n.get("_current_radius"), n.get("_latched"), n.get_meta("mp_target_peer",0), net.target_peer if net else 0])
	var machine = a.get("state_machine")
	var net = a.get_node_or_null("NpcNet")
	var hand = a.get("_pooled_projectile")
	stamp("mechanism", [audit_phase, str(a.global_position), a.rotation.y, str(p.global_position), p.get_health(), p.alive(), str(machine.get_current_node()) if machine else "", net.target_peer if net else 0, a.get("_attack_gen"), str(hand.global_position) if is_instance_valid(hand) else "", mobile, a.can_process(), a.get("_woke"), a.get("_invulnerable")])

func floor_near(pos: Vector3) -> Variant:
	var ground = floor_sample(pos + Vector3.UP * 2, 6)
	if not ground.get("standing_clear", false): return null
	var v = ground.position
	return Vector3(v[0],v[1]+.05,v[2])

func front_of(a: Node3D, distance: float) -> Vector3:
	var dir = Util.get_forward(a).normalized()
	if not a.angle_radius_flip: dir = -dir
	return a.global_position + dir * distance

func real_loss(peer: int) -> void:
	if peer == 1: death()
	else: death.rpc_id(peer)

func trial(raw: String) -> void:
	var kind = raw.get_slice(":",0)
	var lead = 1 if "--gap-host" in OS.get_cmdline_user_args() else guest
	var other = guest if lead == 1 else 1
	var key = raw + (":host" if lead == 1 else ":guest")
	if not await restore_branch():
		block(key,"starting checkpoint failed")
		return
	var a = original_instance(kind)
	if "--review-floor" in OS.get_cmdline_user_args():
		var point = find_stage()
		if point != null:
			stage_actor.rpc(kind,point,false)
			await delay(.5)
			a = staged_actor
	if not is_instance_valid(a):
		block(key,"original actor absent")
		return
	var path = str(Util.World().get_path_to(a))
	branch_health.rpc()
	begin_window.rpc(key,path)
	phase.rpc("baseline")
	if kind not in ["mishap","rupture"]: shield_others.rpc(path)
	var near = point_for(a,2.0)
	if near == null: near = a.global_position + Vector3.RIGHT * 1.5
	var away = different_side(a,near)
	if away.distance_to(near)<1: away = near + Vector3.RIGHT * 3
	stamp("stations",[lead,other,str(near),str(away),path])
	if "--audit-hazard-contact" in OS.get_cmdline_user_args():
		await isolated_hazards(a,kind,lead,other,near,path)
		close_or_depart()
		return
	match kind:
		"dark_beast":
			if not a._fight_started: a.emit("start")
			if await until(func():return a._fight_started and not a._invulnerable,15):
				var axis = a.global_position.direction_to(near)
				place(lead,a.global_position + axis * 6)
				place(other,a.global_position + axis * 46)
				a.net.notice(lead)
				await delay(.5)
				phase.rpc("native ring animation")
				await start_clip(a,"attack_shockwave")
				await delay(7)
			else: block(key,"introduction did not end")
		"anemone":
			var pair = hand_sites(a)
			if pair.size()==2:
				place(lead,pair[0]);place(other,pair[1]+Vector3.UP*15)
				a.net.notice(lead)
				await until(func():return a.net.target_peer==lead,4)
				await delay(.5)
				var gen = a._attack_gen
				await start_clip(a,"attack")
				await until(func():return a._attack_gen>gen,4)
				await delay(2.2)
				place(other,pair[1]);real_loss(lead)
				a.net.notice(other)
				await until(func():return a.net.target_peer==other,4)
				var before = a._attack_gen
				phase.rpc("second cast after cooldown")
				await until(func():return a._minimum_attack_interval<=0,7)
				if a._attack_gen==before: await start_clip(a,"attack")
				await until(func():return a._attack_gen>before and is_instance_valid(a._pooled_projectile) and a._pooled_projectile.global_position.distance_to(pair[1])<1.0,13)
				await delay(3.2)
				stamp("hand result",[gen,before,a._attack_gen,str(pair),str(a._pooled_projectile.global_position)])
			else: block(key,"two clear grounded stations absent")
		"folded":
			place(other,near+Vector3.UP*24)
			for i in 32:
				place(lead,front_of(a,1))
				await delay(.22)
				if a.net.target_peer==lead: break
			if a.net.target_peer==lead:
				phase.rpc("natural survivor")
				real_loss(lead)
				for i in 18:
					place(other,front_of(a,1.05))
					await delay(.22)
					stamp("natural sense",eligible(a,other))
			else: block(key,"first player outside native detection")
		"creation":
			place(other,near+Vector3.UP*22);place(lead,near)
			a.net.notice(lead)
			await until(func():return a.net.target_peer==lead,4)
			real_loss(lead)
			place(other,a.global_position+Util.get_forward(a).normalized()*.45)
			a.net.notice(other)
			if await until(func():return a.net.target_peer==other,4):
				phase.rpc("survivor double")
				await until(func():return a._minimum_attack_interval<=0,4)
				await start_clip(a,"abnormal_attack2")
				for i in 14:
					place(other,a.global_position+Util.get_forward(a).normalized()*.45)
					await delay(.12)
			else: block(key,"survivor lock not acquired")
		"surgeon":
			var trigger=Util.World().get_node_or_null("TriggerArea")
			if trigger and a.in_boss_arena:
				var shape=trigger.find_child("CollisionShape3D",true,false)
				stamp("before wake",[a._woke,a.can_process(),a.is_visible_in_tree()])
				place(other,shape.global_position+Vector3.UP*18)
				place(lead,shape.global_position)
				phase.rpc("surgery entry")
				await delay(9)
				stamp("after wake",[a._woke,a.can_process(),a._invulnerable])
			else: block(key,"surgery entry trigger absent")
		"hanged":
			var group=a.get_parent()
			var sensor=null
			for n in group.find_children("*","CollisionShape3D",true,false):
				if not a.is_ancestor_of(n) and n.get_parent() is Area3D and not n.disabled: sensor=n;break
			if sensor and a.drop_reference:
				place(other,sensor.global_position+Vector3.UP*24)
				place(lead,sensor.global_position+Vector3.UP*9)
				await delay(.5)
				phase.rpc("enter sensor")
				place(lead,sensor.global_position)
				await delay(3)
				stamp("drop location",[str(a.global_position),str(a.drop_reference.global_position),str(sensor.get_path())])
			else: block(key,"drop sensor absent")
		"cultist":
			var eye_name="LifetimeEye"
			var at=a.global_position+Vector3.UP
			a._mp_spawn_blood_eye(eye_name,at,lead)
			session().scene_rpc(a,"_net_blood_eye",[eye_name,at,lead])
			await delay(.5)
			remove_caster.rpc(path)
			var eye=Util.World().get_node_or_null(eye_name)
			if eye:
				phase.rpc("caster removed")
				eye_state.rpc(eye_name)
				if lead==guest:
					depart.rpc_id(lead)
					await until(func():return multiplayer.get_peers().is_empty(),3)
					leaving=multiplayer.get_peers().is_empty()
				else: real_loss(lead)
				await delay(19)
		"froggy":
			serial+=1
			paired_ready.clear()
			ready_for_action.rpc(serial)
			await until(func():return paired_ready.size()>=2,10)
			stamp("shooter controls",paired_ready)
			var at = blast_station(a)
			if at!=null:
				place(lead,at);place(other,at+Vector3.UP*12)
				await delay(.5)
				phase.rpc("gun and blast line open")
				if lead==1: await equip_and_fire(path)
				else: equip_and_fire.rpc_id(lead,path)
				await delay(4)
			else: block(key,"no original gun station with open reverse blast ray")
		"mishap","rupture":
			await brood(a,kind,lead,other,near)
		"abomination":
			phase.rpc("native rush")
			await test_action(a,kind,lead,other,near,path)
			await delay(5)
			phase.rpc("ring control")
			stamp("tentacle gates",[a.dead(),a._in_flinch(),a.net.target_peer,is_instance_valid(a.net.target)])
			a._spawn_tentacle()
			await delay(.7)
			a._spawn_tentacle_ring()
			await delay(2)
		"hollow","negative":
			await orb_case(a,kind,lead,other,near)
		"vicar":
			await clergy(a,lead,other,near,away)
	close_or_depart()

@rpc("authority","call_local","reliable")
func eye_state(eye_name:String) -> void:
	var world=Util.World()
	for i in 21:
		var eye=world.get_node_or_null(eye_name)
		var target=eye._mp_target() if eye else null
		stamp("eye lifetime",[i,eye!=null,eye.get_meta("mp_target_peer",0) if eye else 0,target==Util.Player(),target.get("peer_id") if target else null])
		if not eye:return
		await delay(.95)

func blast_station(a: Node3D) -> Variant:
	var origin=a.global_position
	for radius in [1.6,2.3,3.3]:
		for i in 24:
			var at=floor_near(origin+Vector3.FORWARD.rotated(Vector3.UP,i*TAU/24)*radius)
			if at==null:continue
			var delta=at+Vector3.UP-origin
			if Util.trace_line(origin,delta.normalized(),a.get_world_3d().direct_space_state,delta.length(),1).hit:continue
			var eye=at+Vector3.UP*1.45
			for shape in a.find_children("*","CollisionShape3D",true,false):
				if shape.disabled or not shape.get_parent() is StaticBody3D:continue
				var dest=shape.global_position-eye
				var sight=Util.trace_line(eye,dest.normalized(),a.get_world_3d().direct_space_state,dest.length()+.3,4101)
				if sight.hit and a.is_ancestor_of(sight.collider):return at
	return null

func brood(a:Node,kind:String,lead:int,other:int,near:Vector3) -> void:
	var group=[]
	if kind=="rupture":
		place(lead,near);place(other,near+Vector3.UP*16)
		a.net.notice(lead)
		await delay(.6)
		await start_clip(a,"attack_laser")
		await until(func():return children_seen.get("mishap",0)>0,7)
		await until(func():return children_seen.get("mishap",0)>=2,7)
		real_loss(lead)
		await delay(.6)
	for n in actors_for("mishap"):
		if is_instance_valid(n) and n.can_process() and n.is_visible_in_tree() and not n.dead() and (kind=="mishap" or n.is_spawned_from_rupture):group.append(n)
	stamp("living brood",group.size())
	if group.is_empty():return
	phase.rpc("settled brood")
	if kind=="mishap" and group.size()>=2:
		var ground = floor_sample(group[0].global_position+Vector3.UP,4)
		if ground.has("position"):
			var pos=Vector3(ground.position[0],ground.position[1],ground.position[2])
			var direction=front_of(group[0],1)-group[0].global_position
			place(lead,pos+direction)
			place(other,pos+Vector3.UP*18)
			for i in 2:
				var n=group[i]
				var site=pos+Vector3.RIGHT*(i*1.35)
				var trace=floor_sample(site+Vector3.UP*1.5,4)
				if not trace.has("position"):continue
				n.global_position=Vector3(site.x,trace.position[1]+.025,site.z)
				var toward=(pos+direction)-n.global_position
				n.rotation.y=atan2(toward.x,toward.z)+(0.0 if n.angle_radius_flip else PI)
			for tick in 32:
				var pair=[]
				for n in group.slice(0,2):
					if not is_instance_valid(n):continue
					var hit=floor_sample(n.global_position+Vector3.UP,4)
					pair.append([str(n.name),n.net.target_peer,n.global_position.y-float(hit.position[1]) if hit.has("position") else null])
				stamp("paired landing",pair)
				await delay(.08)
	for n in group.slice(0,4):
		if not is_instance_valid(n):continue
		var who=other if kind=="rupture" else lead
		if kind=="mishap":place(other,n.global_position+Vector3.UP*16)
		place(who,front_of(n,.9))
		await delay(.8)
		if is_instance_valid(n):
			var ground=floor_sample(n.global_position+Vector3.UP,6)
			stamp("brood target",[n.name,str(n.global_position),ground.get("position",[]),n.net.target_peer,who,eligible(n,who)])

func orb_case(a:Node,kind:String,lead:int,other:int,near:Vector3) -> void:
	var net=a.net
	var base=a.global_position+Vector3.UP*(10 if kind=="hollow" else 2)
	var axis=Vector3.RIGHT
	place(lead,base+axis*(17 if kind=="hollow" else 6));place(other,base+Vector3.FORWARD*5)
	net.notice(lead)
	await until(func():return net.target_peer==lead,4)
	var dst=base+axis*(17 if kind=="hollow" else 6)+Vector3.UP
	var start=base+axis*1.4+Vector3.UP
	var asset="res://entities/npc/projectile/projectile_"+("hollow_orb" if kind=="hollow" else "negative_poison_sphere")+".tscn"
	phase.rpc("single numbered orb")
	var id="auditOrb"
	var dir=start.direction_to(dst)
	if kind=="negative":halt_brain.rpc(str(Util.World().get_path_to(a)))
	var prior=a.range_attack_entity
	a.range_attack_entity=load(asset)
	net.spawn_projectile(start,dst,dir,0,NPCBase.RangeAttackAimMode.LOOK_AT_PLAYER,id,lead)
	session().scene_rpc(net,"_net_projectile",[start,dst,dir,0,NPCBase.RangeAttackAimMode.LOOK_AT_PLAYER,asset,id,lead])
	a.range_attack_entity=prior
	await delay(.65 if kind=="hollow" else .28)
	if kind=="hollow":
		place(lead,base+Vector3.FORWARD*7)
		await delay(.18)
		real_loss(lead)
		phase.rpc("original target down")
	else:
		halt_brain.rpc(str(Util.World().get_path_to(a)))
		# Apply the same physical overlap a chasing sphere reaches in a narrow hall.
		for ref in audit_nodes:
			var n=ref.get_ref()
			if is_instance_valid(n) and n.get_meta("mp_id","")==id:
				place(lead,n.global_position-Vector3.UP*.8);break
	await delay(5)

func clergy(a:Node,lead:int,other:int,near:Vector3,away:Vector3) -> void:
	place(lead,near);place(other,away)
	a.net.notice(lead)
	await delay(.7)
	stamp("clergy setup",[a.afflicted!=null,a._health,a.max_health])
	a._health=a.max_health*.45
	stamp("isolated threshold",[a._health,a.max_health])
	a._scream_attack_cooldown=0
	a._minimum_attack_interval=0
	phase.rpc("low health alchemy")
	await start_clip(a,"attack_alchemy")
	await delay(6.6)
	place(lead,near+Vector3.UP*22)
	await delay(6)
	if is_instance_valid(a):stamp("scream cooldown",a._scream_attack_cooldown)

func hand_sites(a:Node) -> Array:
	var points=[]
	for radius in [1.4,2.4,3.4,4.5]:
		for i in 12:
			var q=a.global_position+Vector3.RIGHT.rotated(Vector3.UP,i*TAU/12)*radius
			var trace=Util.trace_line(q+Vector3.UP*1.5,Vector3.DOWN,a.get_world_3d().direct_space_state)
			if not trace.hit or abs(trace.position.y-a.global_position.y)>1.5:continue
			var at=trace.position+Vector3.UP*.05
			if points.is_empty(): points.append(at)
			elif points[0].distance_to(at)>2.1:return [points[0],at]
	return []

# Keep original area damage active. Record each endpoint's local body overlap
# so a burn tick cannot be confused with a second hit from a ground effect.
@rpc("authority","call_local","reliable")
func watch_zone(asset: String, duration: float) -> void:
	var deadline = Time.get_ticks_msec() + duration * 1000
	while Time.get_ticks_msec() < deadline and not label.is_empty():
		var contacts = []
		var world = Util.World()
		if not is_instance_valid(world): return
		for area in world.find_children("*", "Area3D", true, false):
			if area.get("damage") == null: continue
			var parent = area
			while parent != null and parent != world and not parent.scene_file_path.ends_with(asset):
				parent = parent.get_parent()
			if parent == null or parent == world: continue
			var shape = area.find_child("*",true,false)
			contacts.append([str(area.name), area.damage, area.get("damage_type"), area.monitoring and area.get_overlapping_bodies().has(Util.Player()),str(area.global_position),str(shape.global_position) if shape is Node3D else ""])
		stamp("area contacts",[asset, contacts])
		await delay(.25)

@rpc("authority","call_local","reliable")
func original_floor_flame(at: Vector3) -> void:
	var hazard = preload("res://entities/npc/projectile/projectile_cultist_ground_flame.tscn").instantiate()
	Util.World().add_child(hazard)
	hazard.global_position = at

func isolated_hazards(a: Node,kind:String,lead:int,other:int,near:Vector3,path:String) -> void:
	var spot = floor_near(near)
	if spot == null: spot=near
	var far = spot + Vector3.UP * 16
	place(lead,spot)
	place(other,far)
	a.net.notice(lead)
	if not await until(func():return a.net.target_peer==lead,5):block(label,"no initial target");return
	halt_brain.rpc(path)
	if kind=="vicar":
		for cast in [[a._spell_swarm,0,0,NPCBase.RangeAttackAimMode.CUSTOM],[a._spell_flame,300,1,0],[a._spell_spiral,100,0,0]]:
			branch_health.rpc()
			a.range_attack_entity=cast[0]
			phase.rpc("original range cast "+a.range_attack_entity.resource_path.get_file())
			a.range_attack(2,cast[1],cast[2],cast[3])
			await delay(3.6)
		branch_health.rpc()
		phase.rpc("ground contact")
		watch_zone.rpc("projectile_cultist_ground_flame.tscn",5.5)
		original_floor_flame.rpc(spot)
		await delay(1.4)
		phase.rpc("ground exit")
		place(lead,far+Vector3.RIGHT*2)
		await delay(3.6)
	else:
		phase.rpc("isolated spike")
		watch_zone.rpc("tentacle.tscn",3.2)
		a._spawn_tentacle()
		await delay(3.3)
		branch_health.rpc()
		phase.rpc("isolated ring")
		watch_zone.rpc("abomination_tentacle_ring_attack.scn",5)
		a._spawn_tentacle_ring()
		await delay(.55)
		for node in Util.World().get_children():
			if not node.scene_file_path.ends_with("abomination_tentacle_ring_attack.scn"):continue
			for area in node.find_children("*","Area3D",true,false):
				if area.get("damage")==null:continue
				var shapes=area.find_children("*","CollisionShape3D",true,false)
				if not shapes.is_empty():
					place(lead,shapes[0].global_position-Vector3.UP*.5)
					break
		await delay(4)
