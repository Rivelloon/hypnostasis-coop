extends "res://scripts/coop/target_field_gaps.gd"
## Follow-ups with an observable original trigger. No world progress flags are changed.
var start_world := ""
var event_watch := ""
var last_local := []
var next_local := 0

func _physics_process(delta: float) -> void:
	super(delta)
	if event_watch=="" or Util.World()==null or Util.Player()==null:return
	var p=Util.Player()
	var a=Util.World().get_node_or_null(event_watch)
	var net=a.get_node_or_null("NpcNet") if a else null
	var row=[Util.World().scene_file_path,p.alive(),p.get_health(),p.get("_psychosis_level"),p.get("_is_poisoned"),p.is_frozen(),a.get("_hit_count") if a else null,a.get("friendly") if a else null,net.target_peer if net else null,a.get("_has_dropped") if a else null,a.get("_has_landed") if a else null]
	if row!=last_local or Time.get_ticks_msec()>=next_local:
		event("local_event",[multiplayer.get_unique_id(),Time.get_unix_time_from_system(),row,str(p.global_position),str(a.global_position) if a else ""])
		last_local=row
		next_local=Time.get_ticks_msec()+480

@rpc("authority","call_local","reliable")
func watch_original(path: String) -> void:
	event_watch=path
	start_world=Util.World().scene_file_path

@rpc("authority","call_local","reliable")
func native_hit(path: String,dmg: float) -> void:
	var a=Util.World().get_node_or_null(path)
	if a and a.has_method("take_damage"):
		event("native_received",[multiplayer.get_unique_id(),dmg,Util.Player().get_health(),a.get("_hit_count")])
		a.take_damage(dmg,1,true)

@rpc("authority","call_local","reliable")
func original_descent(path: String) -> void:
	var anim=Util.World().get_node_or_null(path)
	if anim:
		anim.stop()
		anim.play("descent")

func hit_from(peer: int,path: String,dmg: float) -> void:
	if peer==1:native_hit(path,dmg)
	else:native_hit.rpc_id(peer,path,dmg)

func trial() -> void:
	var lead=1 if "--gap-host" in OS.get_cmdline_user_args() else guest
	var other=guest if lead==1 else 1
	var id=suite.get_slice("-",0)
	if id=="madness":
		var candidates=actors_for("madness")
		for a in candidates:
			if a.get("directional_light")==null:continue
			watch_original.rpc(path_of(a))
			if a.mode==2:
				var animator=a.get_node_or_null("AnimationPlayer")
				if not animator or not animator.has_animation("descent"):return
				original_descent.rpc(path_of(animator))
				for i in 19:
					await delay(4)
					await both("descent_"+str(i),a)
			else:
				madness_local.rpc(path_of(a),false)
				await delay(1.5)
				madness_local.rpc(path_of(a),true)
				for i in 5:
					await delay(1.7)
					await both("threshold_"+str(i),a)
			return
		event("missing",id);return
	if id=="rotten":
		for area in actors_for("rotten_trigger"):
			var a=area.find_child("rotten",true,false)
			if not a or a.get("_has_dropped")!=false or not a.hanging:continue
			var shapes=area.find_children("*","CollisionShape3D",true,false).filter(func(n):return n.get_parent() is Area3D and not a.is_ancestor_of(n) and not n.disabled)
			if shapes.is_empty():continue
			var center=floor_at(shapes[0].global_position)
			if center==null:center=shapes[0].global_position
			watch_original.rpc(path_of(a))
			await both("before_trigger",a)
			if suite.ends_with("together"):station_peer(other,center+Vector3.RIGHT*.28)
			station_peer(lead,center)
			await until(func():return a._has_dropped and a._has_landed,6)
			await delay(.8)
			await both("after_trigger",a)
			return
		event("missing","unused rotten area");return
	var matches=actors_for(id)
	if matches.is_empty():event("missing",id);return
	var a=matches[0]
	var path=path_of(a)
	watch_original.rpc(path)
	await delay(.5)
	if id=="giant":
		var start=Vector3(91.13336,1.0601,-275.0201)
		var unreachable=Vector3(57.00003,1.0601,-274.9535)
		a.global_position=start
		var open=NavigationServer3D.map_get_closest_point(a.get_world_3d().navigation_map,start+Vector3(8,0,2))
		for index in 2:
			station_peer(lead,open if index==0 else unreachable)
			station_peer(other,unreachable if index==0 else open)
			for i in 8:
				await delay(.35)
				var goal=peer_body(lead)
				var path_to=map_path(a,a.global_position,goal.global_position)
				event("moving_giant",[index,i,a.is_physics_processing(),str(a.global_position),role_id(a.get_node("NpcNet").target_peer),null if path_to.is_empty() else path_to[-1].distance_to(goal.global_position)])
	elif id=="anima":
		for damage in [1,1,150]:
			hit_from(lead,path,damage)
			await delay(.7)
		await delay(7)
	elif id=="psilocybin":
		var near=point_for(a,2)
		var far=point_for(a,6)
		if near==null or far==null:event("missing","clear stations");return
		station_peer(lead,near)
		station_peer(other,far)
		hit_from(lead,path,50)
		await delay(3)
		await both("after_provoke",a)
	elif id in ["visage","corvian_male","masked"]:
		var action={"visage":"hit_actor","corvian_male":"hurt","masked":"gamble_rock"}[id]
		if lead==1:row_event(path,action)
		else:row_event.rpc_id(lead,path,action)
		await delay(.02)
		if other==1:row_event(path,action)
		else:row_event.rpc_id(other,path,action)
		await delay(5)

func run() -> void:
	assign_roster()
	if await restore_branch():await trial()
	else:event("event_block","restore")
	completed.rpc()

