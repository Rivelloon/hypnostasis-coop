extends "res://scripts/coop/targeting_natural_case.gd"
## Field follow-ups; collect the observed geometry and state even on a failed precondition.
var field_reports := {}
var ticket := 0
var after_choice := false

func event(tag: String, data: Variant) -> void:
	print("FIELD_GAP ", JSON.stringify([tag, data]))

@rpc("authority","call_local","reliable")
func station_at(point: Vector3) -> void:
	home_world = Util.World()
	hold(point - ORIGIN)

func station_peer(peer: int, point: Vector3) -> void:
	if peer == 1: station_at(point)
	else: station_at.rpc_id(peer, point)

func path_of(node: Node) -> String:
	return str(Util.World().get_path_to(node))

func peer_body(peer: int) -> Node3D:
	return Util.Player() if peer == 1 else session().get_remote_players().get(peer)

@rpc("authority","call_local","reliable")
func observe(id: int, path: String, tag: String) -> void:
	var world = Util.World()
	var player = Util.Player()
	var row = {"scene":world.scene_file_path if world else "", "alive":player.alive() if player else false}
	if world and player:
		row["frozen"] = player.is_frozen()
		row["psychosis"] = player.has_status_effect(G.StatusEffect.PSYCHOSIS)
		row["psychosis_level"] = player.get("_psychosis_level")
		var a = world.get_node_or_null(path)
		if a:
			var net = a.get_node_or_null("NpcNet")
			row["target"] = net.target_peer if net else null
			row["path"] = path
			row["hp"] = a.get("_health")
			row["sleep"] = a.get("sleep")
			for key in ["_has_dropped","_has_landed","_is_stage_two","_in_transform","_haunted","_gehenna_choice_pending","_gehenna_committed","_is_in_special_area","_defeated","mode"]:
				if a.get(key) != null: row[key] = a.get(key)
			if a.get("head_left") != null: row["head_left"] = a.head_left.visible
			if a.get("directional_light") != null:
				row["energy"] = a.directional_light.light_energy
				row["height"] = a.global_position.y
				row["ray_player"] = a.raycast_detector != null and a.raycast_detector.get_collider() == player
			if a.has_meta("mp_target_peer"):
				row["cast_target"] = a.get_meta("mp_target_peer")
				row["tracking_self"] = a._mp_target() == player if a.has_method("_mp_target") else null
	print("FIELD_LOCAL ",JSON.stringify([tag,row]))
	if multiplayer.is_server(): field_reports[1] = row
	else: return_observation.rpc_id(1,id,row)

@rpc("any_peer","call_remote","reliable")
func return_observation(id: int, row: Dictionary) -> void:
	if id == ticket: field_reports[multiplayer.get_remote_sender_id()] = row

func both(tag: String, a: Node) -> Dictionary:
	ticket += 1
	field_reports.clear()
	var p := path_of(a)
	observe.rpc(ticket,p,tag)
	await until(func(): return field_reports.size()==roster.size(), 2)
	var rows := {}
	for peer in roster:
		if not field_reports.has(peer): continue
		var row: Dictionary = field_reports[peer].duplicate(true)
		for key in ["target","_haunted","cast_target"]:
			if row.get(key) != null: row[key] = role_id(row[key])
		rows[role_id(peer)] = row
	event(tag,rows)
	return rows

func floor_at(point: Vector3, height: float = 2.0) -> Variant:
	var result = floor_sample(point+Vector3.UP*height, height+3.5)
	if result.get("standing_clear",false) and result.normal[1] > .65:
		var v = result.position
		return Vector3(v[0],v[1]+.06,v[2])
	return null

func map_path(a: Node3D, start: Vector3, end: Vector3) -> PackedVector3Array:
	return NavigationServer3D.map_get_path(a.get_world_3d().navigation_map,start,end,true,a.nav_agent.navigation_layers)

func sight(a: Vector3, b: Vector3) -> Dictionary:
	var delta = b+Vector3.UP-a-Vector3.UP*1.5
	return Util.trace_line(a+Vector3.UP*1.5,delta.normalized(),Util.World().get_world_3d().direct_space_state,delta.length(),1)

func door_pair() -> Array:
	for door in Util.World().find_children("*","Node3D",true,false):
		if suite.begins_with("keydoor") and door.get("is_locked")!=true: continue
		if door.get("is_locked")!=true and door.get("is_blocked")!=true: continue
		for dir in [door.global_basis.z.normalized(),door.global_basis.x.normalized()]:
			for offset in [1.8,2.8,4.2]:
				var front = floor_at(door.global_position+dir*offset)
				var back = floor_at(door.global_position-dir*offset)
				if front==null or back==null or absf(front.y-back.y)>1: continue
				var hit = sight(front,back)
				if not hit.hit: continue
				var collider = hit.collider
				if collider==door or door.is_ancestor_of(collider):
					return [door,front,back,str(collider.get_path())]
	return []

@rpc("authority","call_local","reliable")
func spawn_door_control(at: Vector3) -> void:
	var ghoul=preload("res://entities/npc/ghoul.tscn").instantiate()
	ghoul.name="FieldDoorGhoul"
	ghoul.position=at
	Util.World().add_child(ghoul)

func original_door() -> void:
	var found := door_pair()
	if found.is_empty():
		event("door_block","no locked original door with two standing surfaces and verified door collider")
		return
	var a = target_for("ghoul")
	if suite.begins_with("keydoor"):
		a=null
		for candidate in actors_for("ghoul"):
			if candidate.can_process() and candidate.is_visible_in_tree() and not candidate.sleep and candidate.alive():
				a=candidate
				break
		if not a:
			spawn_door_control.rpc(found[1])
			await delay(.5)
			a=Util.World().get_node("FieldDoorGhoul")
			event("door_actor_fixture","original Ghoul resource beside the original locked door")
	if not a:
		event("door_block","no original Ghoul")
		return
	event("door_fixture",[path_of(found[0]),str(found[1]),str(found[2]),found[3],found[0].get("is_locked"),found[0].get("is_blocked")])
	for victim in roster:
		var other = guest if victim==1 else 1
		station_peer(other,found[1]+Vector3(60,0,60))
		a.global_position = found[1]
		station_peer(victim,found[1]+(found[1]-found[2]).normalized()*2)
		await delay(.45)
		# Start with awareness of the near player, then let the original memory clock run.
		var net=a.get_node("NpcNet")
		net.notice(victim)
		await until(func():return net.target_peer==victim,2)
		await both("door_before_"+str(role_id(victim)),a)
		station_peer(victim,found[2])
		for seconds in [.45,3.0,2.0]:
			await delay(seconds)
			var body=peer_body(victim)
			var path=map_path(a,a.global_position,body.global_position)
			event("door_geometry",[role_id(victim),seconds,sight(a.global_position,body.global_position).hit,net.has_los(),role_id(net.target_peer),str(a.global_position),str(body.global_position),null if path.is_empty() else path[-1].distance_to(body.global_position)])
		await both("door_after_"+str(role_id(victim)),a)

func giant_paths() -> void:
	var a=target_for("giant")
	if not a:
		event("giant_block","no original Giant")
		return
	var map=a.get_world_3d().navigation_map
	var seeds := []
	var regions=Util.World().find_children("*","NavigationRegion3D",true,false)
	for region in regions:
		var mesh: NavigationMesh = region.navigation_mesh
		if not mesh or not region.enabled: continue
		var verts = mesh.get_vertices()
		var count = mesh.get_polygon_count()
		for i in range(0,count,maxi(1,ceili(float(count)/1200))):
			var poly = mesh.get_polygon(i)
			var center=Vector3.ZERO
			for idx in poly: center+=verts[idx]
			if not poly.is_empty(): seeds.append(region.to_global(center/poly.size()))
	var pair := []
	var queries := 0
	for from in [a.global_position]+seeds.slice(0,180):
		for to in seeds:
			var d=from.distance_to(to)
			if d<3 or d>a.detection_range-1 or absf(from.y-to.y)>8: continue
			queries+=1
			var path=map_path(a,from,to)
			if (path.is_empty() or path[-1].distance_to(to)>2) and floor_at(from)!=null and floor_at(to)!=null:
				pair=[floor_at(from),floor_at(to)]
				break
			if queries >= 2200: break
		if not pair.is_empty() or queries >= 2200: break
	event("giant_nav_inventory",[seeds.size(),regions.size(),queries,pair.map(func(v):return str(v))])
	if pair.is_empty(): return
	var near = NavigationServer3D.map_get_closest_point(map,pair[0]+Vector3(3,0,0))
	var control=map_path(a,pair[0],near)
	if control.is_empty() or control[-1].distance_to(near)>1: return
	a.global_position=pair[0]
	var net=a.get_node("NpcNet")
	a.set_physics_process(false)
	var correct := 0
	for victim in roster:
		var other=guest if victim==1 else 1
		station_peer(victim,pair[1])
		station_peer(other,near)
		await delay(1.3)
		var body=peer_body(victim)
		var path=map_path(a,a.global_position,body.global_position)
		event("giant_candidates",[role_id(victim),net._can_detect(body,1,victim,.016),net._can_detect(peer_body(other),1,other,.016),null if path.is_empty() else path[-1].distance_to(body.global_position),role_id(net.target_peer)])
		await both("giant_view_"+str(role_id(victim)),a)
		for previous_goal in [near,pair[1]]:
			a.nav_agent.target_position=previous_goal
			await get_tree().physics_frame
			a.nav_agent.get_next_path_position()
			var blocked_path=map_path(a,a.global_position,body.global_position)
			var open_body=peer_body(other)
			var open_path=map_path(a,a.global_position,open_body.global_position)
			event("giant_probe",[role_id(victim),previous_goal==near,a.nav_agent.is_target_reachable(),net._can_detect(body,1.0,victim,.016),net._can_detect(open_body,1.0,other,.016),null if blocked_path.is_empty() else blocked_path[-1].distance_to(body.global_position),null if open_path.is_empty() else open_path[-1].distance_to(open_body.global_position),a.global_position.distance_to(body.global_position),a.global_position.distance_to(open_body.global_position)])

			if suite=="giant-fix":
				# Reset perception between independent trials, leaving the agent's path intact.
				net._aware.clear()
				net._attack_target_remaining=0
				net.target_peer=0
				net._pick_target(.016)
				net._update_detected(0)
				net._host_sync(.2)
				await delay(.28)
				var rows=await both("giant_selected_%s_%s"%[role_id(other),previous_goal==near],a)
				var expected=role_id(other)
				if not net._can_detect(body,1,victim,.016) and net._can_detect(open_body,1,other,.016) and rows.size()==2 and rows[1].target==expected and rows[2].target==expected:
					correct+=1
	if suite=="giant-fix" and correct==4: fix_pass.rpc("Giant")

@rpc("authority","call_local","reliable")
func fix_pass(kind: String) -> void:
	print("TARGET_FIX_VERIFIED ",kind)

func rotten_entry() -> void:
	var triggers=actors_for("rotten_trigger")
	for area in triggers:
		var a=area.find_child("rotten",true,false)
		if not a or a.get("_has_dropped")!=false or not a.hanging: continue
		var shape=area.find_children("*","CollisionShape3D",true,false).filter(func(n):return n.get_parent() is Area3D and not a.is_ancestor_of(n) and not n.disabled)
		if shape.is_empty(): continue
		var center:Vector3=shape[0].global_position
		var floor_point=floor_at(center)
		if floor_point==null: floor_point=center
		await both("rotten_before",a)
		station_peer(guest,floor_point)
		await delay(.25)
		event("rotten_sensor",[path_of(area),path_of(shape[0]),str(floor_point),str(Util.Player().global_position),a._has_dropped])
		await until(func():return a._has_dropped and a._has_landed,6)
		await delay(.5)
		await both("rotten_after",a)
		return
	event("rotten_block",["no unused authored ambush with trigger shape",triggers.size()])

func run() -> void:
	assign_roster()
	if not await restore_branch():
		event("setup_failed",[suite,"restore"])
	else:
		home_world=Util.World()
		match suite:
			"sewer":
				await rotten_entry()
				await original_door()
			"giant","giant-fix": await giant_paths()
			"sword-fix": await arena_swords()
			"keydoor-sewer","keydoor-apartment": await original_door()
			_: await special()
	release_positions.rpc()
	event("done",suite)
	completed.rpc()

func expose(a: Node3D, victim: int) -> void:
	var near = point_for(a,4)
	if near==null: near=a.global_position+Vector3(0,0,3)
	var direction: Vector3 = a.global_position.direction_to(near)
	var other=guest if victim==1 else 1
	station_peer(victim,near)
	station_peer(other,a.global_position-direction*44)
	await delay(.45)

func phases(id: String) -> void:
	var a=target_for(id)
	if not a:
		event("phase_block",[id,"original actor unavailable"])
		return
	var net=a.get_node("NpcNet")
	await expose(a,guest)
	net.notice(guest)
	await until(func():return net.target_peer==guest,3)
	await both("phase_before",a)
	if id=="masked_wrath":
		a.take_damage(ceili(a._health)+1,1,true)
		await until(func():return not is_instance_valid(a) or a._is_stage_two,14)
	else:
		a.take_damage(ceili(a._head_left_health)+1,3,true)
		await delay(.8)
	if not is_instance_valid(a):
		event("phase_block",[id,"actor removed"])
		return
	await both("phase_changed",a)
	for peer in roster:
		await expose(a,peer)
		await until(func():return net.target_peer==peer,4)
		await both("phase_reselect_"+str(role_id(peer)),a)

func children_trials() -> void:
	build_stage.rpc()
	if await fresh("despair"):
		natural_burn_clock.rpc()
		var parent=specimen
		for victim in roster:
			var other=guest if victim==1 else 1
			station_peer(victim,ORIGIN+Vector3(0,0,4))
			station_peer(other,ORIGIN+Vector3(32,0,-30))
			await delay(.45)
			var net=parent.get_node("NpcNet")
			net.notice(victim)
			net._pick_target(2)
			net._host_sync(.2)
			if parent._active_shadows.is_empty():
				parent._spawn_shadow_figure()
			await delay(.6)
			var shadow:Node3D=null
			for child in parent._active_shadows:
				if is_instance_valid(child): shadow=child; break
			if not shadow: event("shadow_block","original spawn did not create a shadow");break
			await both("shadow_parent_"+str(role_id(victim)),parent)
			await both("shadow_child_"+str(role_id(victim)),shadow)
			station_peer(victim,ORIGIN+Vector3(32,0,-30))
			station_peer(other,shadow.global_position+Vector3(0,0,2))
			await delay(1.8)
			await both("shadow_cross_"+str(role_id(victim)),shadow)
	if await fresh("cultist"):
		natural_burn_clock.rpc()
		for victim in roster:
			var net=specimen.get_node("NpcNet")
			var other=guest if victim==1 else 1
			station_peer(victim,ORIGIN+Vector3(0,0,3))
			station_peer(other,ORIGIN+Vector3(32,0,-30))
			await delay(.4)
			net.notice(victim)
			net._pick_target(2)
			net._host_sync(.2)
			var eye_name="FieldBloodEye"+str(role_id(victim))
			var cast_peer:int=specimen._mp_target_peer()
			var pos=ORIGIN+Vector3(0,2,1)
			specimen._mp_spawn_blood_eye(eye_name,pos,cast_peer)
			session().scene_rpc(specimen,"_net_blood_eye",[eye_name,pos,cast_peer])
			await delay(.45)
			var eye=Util.World().get_node_or_null(eye_name)
			if not eye: event("eye_block","original eye missing");continue
			await both("eye_cast_"+str(role_id(victim)),eye)
			station_peer(other,ORIGIN+Vector3(0,0,1))
			station_peer(victim,ORIGIN+Vector3(12,0,6))
			await delay(.5)
			net._pick_target(2)
			net._host_sync(.2)
			await delay(.25)
			await both("eye_caster_after_"+str(role_id(victim)),specimen)
			await both("eye_after_"+str(role_id(victim)),eye)

@rpc("authority","call_local","reliable")
func madness_local(path: String, lit: bool) -> void:
	var a=Util.World().get_node(path)
	var p=Util.Player()
	p.set_status_effect(G.StatusEffect.PSYCHOSIS,false)
	if a.mode==2: return
	a.emit("light" if lit else "nolight")
	if not lit: return
	# Find an unobstructed station inside the original detector's ray length.
	var ray:RayCast3D=a.raycast_detector
	var best=null
	if a.mode==1:
		for rad in [0,2,5,9,15,23,35]:
			for i in 12:
				var xy=Vector3(sin(i*PI/6),0,cos(i*PI/6))*rad
				var probe=Vector3(p.global_position.x+xy.x,a._raycast_start_position.y,p.global_position.z+xy.z)
				var ground=floor_at(probe-Vector3.UP*1.8,2.5)
				if ground!=null and probe.y-ground.y>1 and probe.y-ground.y<ray.target_position.length()-1:
					best=ground;break
			if best!=null:break
		if best==null:
			# An open air station tests the original ray without moving the light or bypassing collision.
			best=Vector3(p.global_position.x,a._raycast_start_position.y-2.4,p.global_position.z)
	else:
		best=a.global_position+Vector3(2.2,0,0)
	station_at(best)
	event("madness_station",[a.mode,str(best),str(ray.target_position),ray.collision_mask])

func madness_trials() -> void:
	var a=null
	for candidate in actors_for("madness"):
		if candidate.get("directional_light")!=null: a=candidate;break
	if not a:
		event("madness_block","original light actor not found");return
	if a.mode==2:
		await both("arena_light_before",a)
		for animator in Util.World().find_children("*","AnimationPlayer",true,false):
			var root=animator.get_node_or_null(animator.root_node)
			if not root: continue
			for clip in animator.get_animation_list():
				if clip=="RESET": continue
				var anim=animator.get_animation(clip)
				var relevant=false
				for i in anim.get_track_count():
					var track=anim.track_get_path(i)
					var resolved=root.get_node_or_null(NodePath(track.get_concatenated_names()))
					if resolved==a or resolved==a.directional_light or (resolved and a.is_ancestor_of(resolved)):
						relevant=true
						event("arena_track",[path_of(animator),clip,str(track),anim.length])
				if not relevant: continue
				for tick in range(1,51):
					var at=anim.length*tick/51.0
					animator.play(clip)
					animator.seek(at,true)
					if a.global_position.y<30 and a.directional_light.light_energy>=1:
						arena_play.rpc(path_of(animator),clip,at)
						await delay(2)
						await both("arena_light_late",a)
						return
		event("arena_block","no eligible authored animation interval")
		return
	if suite=="madness-zone":
		await cave_zone(a)
		return
	for peer in roster:
		madness_local.rpc(path_of(a),false)
		await delay(1.5)
		if peer==1: madness_local(path_of(a),true)
		else: madness_local.rpc_id(peer,path_of(a),true)
		for i in 3:
			await delay(2.8)
			await both("madness_"+str(role_id(peer))+"_"+str(i),a)

@rpc("authority","call_local","reliable")
func jester_contact(path: String) -> void:
	var a=Util.World().get_node(path)
	var p=Util.Player()
	while is_instance_valid(a) and p.alive() and not a._gehenna_choice_pending and not after_choice:
		station_at(a.global_position+Vector3(0,0,.18))
		await delay(.12)

@rpc("authority","call_local","reliable")
func choose_jester(path: String) -> void:
	var a=Util.World().get_node_or_null(path)
	if not a: return
	var pending=await until(func():return is_instance_valid(a) and a._gehenna_choice_pending and not a._peace_choice_events.is_empty(),10)
	after_choice=true
	if not pending: return
	var answer="No" if suite.begins_with("decline") else "Yes"
	var i=a._gehenna_choice_labels.find(answer)
	if i<0 or i>=a._peace_choice_events.size():return
	event("jester_choice",[str(a._gehenna_choice_labels),i,Util.Player().is_reading_messages(),answer])
	a._peace_choice_events[i].activate()
	if answer=="No":
		station_at(a.global_position+Vector3(10,0,6))
		sanity(100)
	else:
		release_positions()
	await delay(2)
	event("jester_destination",[Util.World().scene_file_path,Util.Player().alive(),Util.Player().is_frozen()])

func jester_trials() -> void:
	var victim=1 if suite.ends_with("-host") else guest
	var a=target_for("masked_jester")
	if not a: event("jester_block","missing actor");return
	sanity.rpc(100)
	if victim==1: sanity(0)
	else: sanity.rpc_id(guest,0)
	await until(func():return a._haunted==victim,8)
	await both("jester_selected",a)
	if victim==1: jester_contact(path_of(a))
	else: jester_contact.rpc_id(guest,path_of(a))
	await delay(8.0)
	await both("jester_contact",a)
	if victim==1: choose_jester(path_of(a))
	else: choose_jester.rpc_id(guest,path_of(a))
	await delay(6)
	var result=await both("jester_after",a)
	if suite.begins_with("decline"):
		var alternate=guest if victim==1 else 1
		if alternate==1: sanity(0)
		else: sanity.rpc_id(alternate,0)
		await until(func():return a._haunted==alternate,8)
		await both("jester_after_decline_swap",a)
	if result.get(role_id(victim),{}).get("alive",true)==false:
		var helper_peer=guest if victim==1 else 1
		release_positions.rpc()
		var body=peer_body(victim)
		if is_instance_valid(body):
			station_peer(helper_peer,body.global_position+Vector3(.55,0,0))
			await delay(.5)
			if helper_peer==1: rescue_other(victim)
			else: rescue_other.rpc_id(helper_peer,victim)
			await delay(5)
			await both("jester_recovery",a)

func late_join() -> void:
	var a=target_for("ghoul")
	if not a: event("late_block","original Ghoul missing");return
	await expose(a,guest)
	await both("late_before",a)
	var end_time=Time.get_ticks_msec()+68000
	var last_active=[]
	while session().peers_in_scene().size()<2 and Time.get_ticks_msec()<end_time:
		# This branch tests admission under pursuit. Preserve living participants across the join delay.
		branch_health.rpc()
		var receiver=peer_body(guest)
		last_active=[Time.get_ticks_msec(),role_id(a.get_node("NpcNet").target_peer),Util.Player().alive(),is_instance_valid(receiver) and not receiver.is_dead()]
		await delay(.3)
	var admitted=session().peers_in_scene().size()>=2
	event("late_last_pair",last_active)
	for resource in ["res://entities/npc/amalgam.tscn","res://scripts/npc/amalgam.gd","res://scripts/npc/devourer.gd"]:
		var uid=ResourceLoader.get_resource_uid(resource)
		event("asset_uid",[resource,ResourceUID.id_to_text(uid) if uid>=0 else "unresolved"])
	event("late_arrival",[admitted,session().peers_in_scene().size(),saves()._anyone_arriving(),saves()._travel_busy()])
	if admitted:
		assign_roster()
		await until(func():return not saves()._anyone_arriving() and not saves()._travel_busy() and saves()._join_wait_peers.is_empty(),15)
		var first_time=Time.get_ticks_msec()
		await both("late_snapshot",a)
		for sample_id in 4:
			await delay(.18)
			branch_health.rpc()
			var rows=await both("late_settle_"+str(sample_id),a)
			var consistent=rows.size()==3 and rows[1].target==2 and rows[2].target==2 and rows[3].target==2
			event("late_convergence",[sample_id,Time.get_ticks_msec()-first_time,consistent])
			if consistent: break
		var net=a.get_node("NpcNet")
		var third_pos=point_for(a,3)
		if third_pos==null: return
		station_peer(roster[2],third_pos)
		station_peer(guest,a.global_position+Vector3(25,0,18))
		station_peer(1,a.global_position+Vector3(-25,0,18))
		await until(func():return net.target_peer==roster[2],5)
		await both("late_third_close",a)
		if net.target_peer!=roster[2]:
			var third_node=peer_body(roster[2])
			event("late_candidate",[str(third_node.global_position),str(a.global_position),str(net._senses(third_node)),saves()._travel_busy(),a.dead(),a.is_physics_processing()])
			await stimulus(roster[2],"hit")
			await until(func():return net.target_peer==roster[2],4)
			await both("late_third_hit",a)

var sword_reports := {}

@rpc("any_peer","call_remote","reliable")
func record_sword(tag: String, key: String, row: Array) -> void:
	if multiplayer.is_server():
		sword_reports[[tag,multiplayer.get_remote_sender_id(),key]]=row

func measure_sword(ref: WeakRef, tag: String) -> void:
	var n=ref.get_ref()
	var key=String(n.name)
	event("sword_spawn",[tag,key,str(n.global_position)])
	var prev: Vector3=n.global_position
	var deadline=Time.get_ticks_msec()+12000
	while Time.get_ticks_msec()<deadline:
		await get_tree().process_frame
		n=ref.get_ref()
		if not is_instance_valid(n): return
		if n.get("_launched") and prev.distance_to(n.global_position)>.005:
			var travel=prev.direction_to(n.global_position)
			var target=int(n.get_meta("mp_target_peer",0))
			var body: Node3D=n.caster.net.players().get(target) if target and n.get("caster") else null
			var aim_dot: float=travel.dot(prev.direction_to(body.global_position+Vector3.UP)) if body else -1.0
			var row=[target,n._direction,travel,aim_dot]
			event("sword_motion",[tag,key,1 if target==1 else (2 if target else 0),str(n._direction),str(travel),aim_dot])
			if multiplayer.is_server(): sword_reports[[tag,1,key]]=row
			else: record_sword.rpc_id(1,tag,key,row)
			return
		prev=n.global_position

@rpc("authority","call_local","reliable")
func sword_fixture_health() -> void:
	# Keep both candidates alive through the whole volley on this disposable branch.
	Util.FL_GODMODE=true
	branch_health()

func arena_stations(a: Node3D) -> Array:
	var space=a.get_world_3d().direct_space_state
	for origin in [a.global_position,Util.Player().global_position]:
		for radius in [6,10,3,0]:
			for radial in [Vector3.RIGHT,Vector3.LEFT,Vector3.FORWARD,Vector3.BACK]:
				var center=floor_at(origin+radial*radius,6)
				if center==null: continue
				for axis in [Vector3.RIGHT,Vector3.FORWARD,Vector3(.707,0,.707)]:
					var sides=[floor_at(center+axis*8,3),floor_at(center-axis*8,3)]
					if sides.has(null): continue
					var clear=true
					for side in sides:
						for offset in [-1.5,0.0,1.5]:
							var start: Vector3=center+axis.cross(Vector3.UP)*offset+Vector3.UP*1.5
							var ray=PhysicsRayQueryParameters3D.create(start,side+Vector3.UP,1)
							if not space.intersect_ray(ray).is_empty(): clear=false
					if clear: return [center,sides[0],sides[1]]
	return []

func arena_swords() -> void:
	sword_fixture_health.rpc()
	var a=target_for("masked_wrath")
	if not a: return
	var net=a.get_node("NpcNet")
	await delay(2.0)
	var stations=arena_stations(a)
	event("arena_positions",stations.map(func(x):return str(x)))
	if stations.size()!=3: return
	a.set_physics_process(false)
	a.global_position=stations[0]
	var correct:=0
	for victim in roster:
		var other=guest if victim==1 else 1
		branch_health.rpc()
		var first=stations[1] if victim==1 else stations[2]
		var second=stations[2] if victim==1 else stations[1]
		station_peer(victim,first)
		# Separate acquisition from the later crossing. Equal-distance players
		# deliberately keep the previous target under the normal hysteresis rule.
		station_peer(other,stations[0]+Vector3.RIGHT*65)
		await delay(.7)
		net._aware.clear()
		net.notice(victim)
		net._pick_target(5)
		net._host_sync(.2)
		await delay(.25)
		var tag="arena_sword_"+str(role_id(victim))
		var locks=await both(tag+"_lock",a)
		if locks.size()!=2 or not locks[1].alive or not locks[2].alive or locks[1].target!=role_id(victim) or locks[2].target!=role_id(victim): continue
		station_peer(other,second)
		watch_flights.rpc(tag)
		await delay(.35)
		a.state_machine.start("attack_summon",true)
		mirror_animation(net)
		await delay(1.85)
		# Exchange sides after all three swords appear, while they can still turn.
		station_peer(victim,second)
		station_peer(other,first)
		await delay(4)
		watch_flights.rpc("")
		var host_keys=[]
		var guest_keys=[]
		for key in sword_reports:
			if key[0]==tag:
				if key[1]==1: host_keys.append(key[2])
				elif key[1]==guest: guest_keys.append(key[2])
		host_keys.sort()
		guest_keys.sort()
		event("sword_ids",[tag,host_keys,guest_keys])
		if host_keys.size()!=3 or host_keys!=guest_keys: continue
		for key in host_keys:
			var h=sword_reports[[tag,1,key]]
			var g=sword_reports[[tag,guest,key]]
			if h[0]==victim and g[0]==victim and h[1].distance_to(g[1])<.0001 and h[2].dot(g[2])>.9999 and h[1].dot(h[2])>.9999 and minf(h[3],g[3])>.98:
				correct+=1
	if correct==6: fix_pass.rpc("Wrath")

func special() -> void:
	match suite:
		"wrath": await phases("masked_wrath")
		"abomination": await phases("abomination")
		"children": await children_trials()
		"swords","flame","missiles": await missiles()
		"madness","arena","madness-zone": await madness_trials()
		"jester-host","jester-guest","decline-host","decline-guest": await jester_trials()
		"late": await late_join()

@rpc("authority","call_local","reliable")
func arena_play(path: String,clip: String,t: float) -> void:
	var animator=Util.World().get_node(path)
	animator.play(clip)
	animator.seek(t,true)

var flight_tag := ""
var flight_serial := 0

@rpc("authority","call_local","reliable")
func watch_flights(tag: String) -> void:
	flight_tag=tag
	flight_serial=0
	if not get_tree().node_added.is_connected(flight_added):
		get_tree().node_added.connect(flight_added)

func flight_added(n: Node) -> void:
	if flight_tag=="" or not n.scene_file_path.get_file().get_basename() in ["projectile_holy_sword","projectile_cultist_flame"]: return
	flight_serial+=1
	if flight_tag.begins_with("arena_sword_"):
		measure_sword.call_deferred(weakref(n),flight_tag)
	else:
		trace_flight.call_deferred(weakref(n),flight_tag,flight_serial)

func trace_flight(ref: WeakRef, tag: String, serial: int) -> void:
	for dt in [.08,.5,.85,.8,.9,.5]:
		await delay(dt)
		var n=ref.get_ref()
		if not is_instance_valid(n):return
		var p=Util.Player()
		var remote=session().get_remote_players().values()
		if remote.is_empty():return
		var host_body=p if multiplayer.is_server() else remote[0]
		var guest_body=remote[0] if multiplayer.is_server() else p
		var forward:Vector3=-n.global_basis.z.normalized()
		var axes=[]
		for body in [host_body,guest_body]:
			axes.append(snappedf(forward.dot(n.global_position.direction_to(body.global_position+Vector3.UP)),.001))
		var target_id=int(n.get_meta("mp_target_peer",0))
		event("flight",[tag,serial,n.scene_file_path.get_file(),Time.get_ticks_msec(),n.get("_launched"),str(n.get("_direction")),str(n.global_position),axes,0 if target_id==0 else (1 if target_id==1 else 2)])

func missiles() -> void:
	build_stage.rpc()
	var ids=["masked_wrath","cultist"] if suite=="missiles" else (["masked_wrath"] if suite=="swords" else ["cultist"])
	for id in ids:
		if not await fresh(id): event("missile_block",id);continue
		natural_burn_clock.rpc()
		enable_replica.rpc_id(guest)
		for victim in roster:
			branch_health.rpc()
			var stations=[Vector3(0,0,9),Vector3(14,0,-8)]
			if victim!=1:stations.reverse()
			await set_positions(stations)
			var net=specimen.get_node("NpcNet")
			net.notice(victim)
			net._pick_target(5)
			net._host_sync(.2)
			await delay(.25)
			await both("missile_lock_"+id+"_"+str(role_id(victim)),specimen)
			watch_flights.rpc(id+"_"+str(role_id(victim)))
			await delay(.12)
			if id=="masked_wrath":
				specimen.state_machine.start("attack_summon",true)
				mirror_animation(net)
			else:
				specimen.range_attack_entity=load("res://entities/npc/projectile/projectile_cultist_flame.tscn")
				net.range_attack(.22,500,1.25,0,func():pass)
			await delay(1.8 if id=="masked_wrath" else .6)
			stations.reverse()
			await set_positions(stations)
			await delay(3.7 if id=="masked_wrath" else .8)
			watch_flights.rpc("")


@rpc("authority","call_remote","reliable")
func enable_replica() -> void:
	specimen.set_physics_process(true)

func mirror_animation(net: Node) -> void:
	for i in 33:
		if not is_instance_valid(net): return
		net._host_sync(.15)
		await delay(.12)

func cave_zone(a: Node) -> void:
	var path=path_of(a)
	# Only choose original triggers that route area_special_enter/exit to this actor.
	var zones := []
	for trigger in Util.World().find_children("*","Area3D",true,false):
		for prop in trigger.get_property_list():
			var key=String(prop.name)
			if not ("emit" in key or "output" in key): continue
			var value=trigger.get(key)
			if "area_special_enter" in str(value) or "area_special_exit" in str(value):
				if trigger not in zones: zones.append(trigger)
	for zone in zones:
		event("original_zone",[path_of(zone),zone.global_position])
	if zones.is_empty():
		event("zone_block","no authored trigger resolved")
		return
	var zone=zones.front()
	var shapes=zone.find_children("*","CollisionShape3D",true,false)
	if shapes.is_empty():return
	var shape=shapes.front()
	var center=shape.global_position
	var displacement=maxf(7,shape.shape.get_debug_mesh().get_aabb().size.length()+3)
	for peer in roster:
		var other=guest if peer==1 else 1
		station_peer(other,center+Vector3.RIGHT*displacement)
		station_peer(peer,center)
		await delay(.6)
		await both("zone_entry_"+str(role_id(peer)),a)
		station_peer(peer,center+Vector3.RIGHT*displacement)
		await delay(.5)
		await both("zone_exit_"+str(role_id(peer)),a)
