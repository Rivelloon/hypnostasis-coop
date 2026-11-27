extends "res://scripts/coop/monster_gap_case.gd"
## Directional and invalid-target follow-ups. Keep each prerequisite observable before acting.
var crossing_role := 0
var sight_path := ""
var face_haunt := 0

func _physics_process(delta: float) -> void:
	super(delta)
	if face_haunt!=0 and Util.World() and Util.Player():
		var a=Util.World().get_node_or_null(sight_path)
		if a:
			var d=a.global_position-Util.Player().global_position
			Util.Player().eye.global_rotation.y=atan2(-d.x,-d.z)+(PI if face_haunt<0 else 0.0)

@rpc("authority","call_local","reliable")
func view_haunt(path: String,face: int) -> void:
	sight_path=path
	face_haunt=face

@rpc("authority","call_local","reliable")
func cross_on_spawn(peer: int) -> void:
	crossing_role=peer

func on_entity_added(node: Node) -> void:
	super(node)
	if crossing_role!=multiplayer.get_unique_id() or not is_instance_valid(observed) or not node is Node3D:return
	if not node.scene_file_path.contains("/projectile/"):return
	var muzzle=observed.get("range_attack_entity_start_node")
	if not muzzle:return
	var point=muzzle.global_position+Util.get_forward(observed)*2.0-Vector3.UP*.8
	position_at(point)
	note("crossed on spawn",[node.scene_file_path,str(point)])
	crossing_role=0

func trigger(job: String) -> void:
	var id=job.get_slice(":",0)
	var clip=job.get_slice(":",1)
	var lead=1 if "--gap-host" in OS.get_cmdline_user_args() else guest
	var other=guest if lead==1 else 1
	var key=job+(":host" if lead==1 else ":guest")
	if not await restore_branch():block(key,"restore");return
	var a=target_for(id)
	if id=="dolores_haunt" or id=="stasis_trap":
		for n in actors_for(id):
			if id=="dolores_haunt" and n.get("passive")==true:continue
			a=n;break
	if not a:block(key,"original actor unavailable");return
	var path=str(Util.World().get_path_to(a))
	branch_health.rpc()
	open_observation.rpc(key,path)
	note("roles",[lead,other,path])
	if id=="stasis_trap":
		var muzzle=a.get("range_attack_entity_start_node")
		if muzzle:
			var base=muzzle.global_position-Vector3.UP*.8
			var dir=Util.get_forward(a)
			place(lead,base+dir*4)
			place(other,base+dir*2+Vector3.RIGHT*3)
			await delay(.5)
			cross_on_spawn.rpc(other)
			scene_actor_event.rpc(path,"fire")
			note("native fixed ray",[str(base),str(dir)])
		else:block(key,"no authored muzzle")
	elif id=="dolores_haunt":
		view_haunt.rpc(path,-1)
		peer_event(lead,path,"danger")
		await delay(.3)
		if lead==1:view_haunt(path,1)
		else:view_haunt.rpc_id(lead,path,1)
		note("entered gaze window",a.get("_harmless_window"))
	else:
		var net=a.get_node_or_null("NpcNet")
		var near=point_for(a,3.5 if id=="dysmorphia" else 1.4)
		var far=point_for(a,8.0)
		if net==null or near==null or far==null:block(key,"no selector or clear stations");close_observation.rpc();return
		place(other,far+Vector3.UP*24)
		place(lead,near)
		await delay(.55)
		net.notice(lead)
		if not await until(func():return is_instance_valid(a) and net.target_peer==lead,4):
			block(key,"initial target not acquired");close_observation.rpc();return
		if not a.anim_tree.tree_root.has_node(clip):block(key,"authored animation unavailable");close_observation.rpc();return
		a.state_machine.start(clip,true)
		if not await until(func():return str(a.state_machine.get_current_node())==clip and net.target_peer==lead,1):
			block(key,"no matching windup and target");close_observation.rpc();return
		note("original guest windup",clip)
		place(other,near+Vector3.RIGHT*.7)
		depart.rpc_id(guest)
		await until(func():return not multiplayer.get_peers().has(guest),3)
		leaving=not multiplayer.get_peers().has(guest)
	await delay(6)
	if leaving:close_observation()
	else:close_observation.rpc()

func run() -> void:
	guest=multiplayer.get_peers()[0]
	roster=[1,guest]
	for job in jobs:await trigger(job)
	if leaving:completed()
	else:completed.rpc()

