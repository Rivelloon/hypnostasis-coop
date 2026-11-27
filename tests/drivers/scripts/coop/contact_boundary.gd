extends "res://scripts/coop/contact_matrix.gd"
## One bounded native callback or trigger with before/after peer inspection.
var actor_path := ""
var boundary_aim := ""
var replies := {}
var ticket := 0

@rpc("authority","call_local","reliable")
func examine(serial: int,path: String,step: String) -> void:
	var n=Util.World().get_node_or_null(path)
	var p=Util.Player()
	var row={"exists":is_instance_valid(n),"hp":p.get_health(),"alive":p.alive(),"frozen":p.is_frozen(),"sanity":p.get_sanity(),"reading":p.is_reading_messages()}
	if n!=null:
		row.distance=p.global_position.distance_to(n.global_position)
		row.pose=str(n.state_machine.get_current_node()) if n.get("state_machine")!=null else ""
		for k in ["_exploded","_caught","_destroyed","_active","_contact_pass_used","_provoked","_pause_timer","never_spawn","_enable_light","mode","_defeated","_is_in_special_area","_harmless_window"]:
			if n.get(k)!=null:row[k]=n.get(k)
		if n.get("raycast_detector")!=null:row.ray_hits_self=n.raycast_detector.get_collider()==p
		if n.get("directional_light")!=null:row.energy=n.directional_light.light_energy
		if n.has_method("_can_catch"):row.catch_geometry=n._can_catch(p,p.cam)
		if n.has_method("_is_touching_player"):row.touching=n._is_touching_player(p)
	if multiplayer.is_server():replies[1]=row
	else:send_exam.rpc_id(1,serial,row)
	print("CONTACT_BOUNDARY ",JSON.stringify([step,Time.get_unix_time_from_system(),row]))

@rpc("any_peer","call_remote","reliable")
func send_exam(serial: int,row: Dictionary) -> void:
	if multiplayer.is_server() and serial==ticket and multiplayer.get_remote_sender_id()==guest:replies[guest]=row

func measure(step: String) -> void:
	ticket+=1
	replies.clear()
	examine.rpc(ticket,actor_path,step)
	await until(func():return replies.size()==2,3)

@rpc("authority","call_local","reliable")
func position_local(path: String,which: String,id: String) -> void:
	var n=Util.World().get_node_or_null(path)
	if n==null:return
	var near=which=="inside"
	var point=point_for(n,.70 if near else 6.5)
	if point!=null:stand(point)
	look_at_actor(path,id=="mannequin7" if near else id!="mannequin7")

@rpc("authority","call_local","reliable")
func original_action(path: String,id: String,act: String) -> void:
	var n=Util.World().get_node_or_null(path)
	if n==null:return
	print("CONTACT_ORIGINAL_EVENT ",JSON.stringify([id,act,Time.get_unix_time_from_system(),str(n.get_script().resource_path)]))
	if id=="froggy":n.take_damage(1,1,true)
	elif id=="stasis_trap":n.emit(act)
	elif id=="masked_jester":Util.Player().set_sanity(0)
	elif id=="mannequin7":Util.World()._release_mannequins()
	elif id=="madness":n.emit(act)
	elif id=="dolores_haunt":
		if act=="harmless":n.prepare_harmless_haunt()
		else:
			n.activate()
			n._open_danger_window()

func run() -> void:
	guest=multiplayer.get_peers()[0]
	roster=[1,guest]
	for raw in jobs:
		var id=raw.get_slice(":",0)
		var act=raw.get_slice(":",1)
		if not await restore_branch():
			print("CONTACT_BLOCK ",JSON.stringify([raw,"native entry not ready"]))
			continue
		var matches=actors_for(id)
		if matches.is_empty():
			print("CONTACT_BLOCK ",JSON.stringify([raw,"no original node in scene"]))
			continue
		var n=matches[0]
		if id=="dolores_haunt":
			for candidate in matches:
				if candidate.get("passive")==false:n=candidate;break
		actor_path=str(Util.World().get_path_to(n))
		branch_health.rpc()
		open_observation.rpc(raw,actor_path)
		position_local.rpc_id(guest,actor_path,"inside",id)
		position_local(actor_path,"inside" if act=="both" else "outside",id)
		await delay(.45)
		await measure(raw+"/before")
		if id in ["mannequin7","madness","dolores_haunt"]:original_action.rpc(actor_path,id,act)
		else:original_action.rpc_id(guest,actor_path,id,act)
		await delay(.4)
		await measure(raw+"/after")
		if id=="masked_jester":
			await delay(1)
			position_local.rpc_id(guest,actor_path,"inside",id)
		for seconds in [1.0,2.2,3.8]:
			await delay(seconds)
			await measure(raw+"/"+str(seconds))
		if id=="mannequin7":
			await delay(2)
			await measure(raw+"/after_death_delay")
		close_observation.rpc()
	completed.rpc()
