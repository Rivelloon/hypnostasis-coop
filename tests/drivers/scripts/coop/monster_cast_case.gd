extends "res://scripts/coop/monster_window_case.gd"
## Measure native objects at birth and during flight against both distinct player bodies.
func on_entity_added(n: Node) -> void:
	super(n)
	if label=="" or not n is Node3D or n.scene_file_path=="":return
	var asset=n.scene_file_path
	if asset.contains("/projectile/") or asset.contains("tentacle") or asset.ends_with("/mishap.tscn"):
		cast_track.call_deferred(weakref(n),label)

func cast_track(ref: WeakRef,key: String) -> void:
	var n=ref.get_ref()
	if not is_instance_valid(n) or not is_instance_valid(observed):return
	var source=n.get("npc_owner")
	var owner="unknown" if not is_instance_valid(source) else ("specimen" if source==observed or observed.is_ancestor_of(source) else "other")
	var asset=n.scene_file_path.get_file()
	var ident=str(n.get_meta("mp_id",n.name))
	var prev=n.global_position
	for i in 10:
		await get_tree().physics_frame
		n=ref.get_ref()
		if label!=key or not is_instance_valid(n) or not is_instance_valid(observed):return
		var motion=prev.direction_to(n.global_position)
		var other_players=session().get_remote_players().values()
		if other_players.size()!=1 or not is_instance_valid(other_players[0]):return
		var local=Util.Player()
		var host=local if multiplayer.is_server() else other_players[0]
		var client=other_players[0] if multiplayer.is_server() else local
		var h=prev.direction_to(host.global_position+Vector3.UP)
		var g=prev.direction_to(client.global_position+Vector3.UP)
		if i in [0,4,9]:
			var net=observed.get_node_or_null("NpcNet")
			print("CAST_GEOMETRY ",JSON.stringify([key,Time.get_unix_time_from_system(),asset,ident,owner,i,str(n.global_position),str(motion),motion.dot(h),motion.dot(g),prev.distance_to(host.global_position),prev.distance_to(client.global_position),net.target_peer if net else 0]))
		prev=n.global_position

func cast_pair(a: Node3D) -> Array:
	for radius in [4,3,2]:
		for i in 12:
			var axis=Vector3.RIGHT.rotated(Vector3.UP,i*PI/12.0)
			var pair=[]
			for sign_ in [-1,1]:
				var g=floor_sample(a.global_position+axis*radius*sign_+Vector3.UP*2.1,5)
				if not g.get("standing_clear",false):break
				var point=Vector3(g.position[0],g.position[1]+.05,g.position[2])
				var ray=PhysicsRayQueryParameters3D.create(a.global_position+Vector3.UP,point+Vector3.UP,1)
				if not a.get_world_3d().direct_space_state.intersect_ray(ray).is_empty():break
				pair.append(point)
			if pair.size()==2:return pair
	return []

func geometry_trial(job: String) -> void:
	var f=job.split(":")
	var id=f[0].get_slice("~",0)
	var lead=1 if "--gap-host" in OS.get_cmdline_user_args() else guest
	var other=guest if lead==1 else 1
	var key=job+(":host" if lead==1 else ":guest")
	position_at.rpc(null)
	if not await restore_branch():block(key,"restore");return
	var a=null
	if "--cast-floor" in OS.get_cmdline_user_args():
		var floor_point=find_stage()
		if floor_point==null:block(key,"floor");return
		stage_actor.rpc(f[0],floor_point,id in ["negative","rupture"])
		await delay(.3)
		a=staged_actor
	else:a=target_for(id)
	if not is_instance_valid(a):block(key,"authored actor unavailable");return
	var path=str(Util.World().get_path_to(a))
	shield_others.rpc(path)
	var pair=cast_pair(a)
	if pair.size()!=2:block(key,"clear opposed stations unavailable");return
	open_observation.rpc(key,path)
	var net=a.get_node_or_null("NpcNet")
	if net==null:block(key,"no actor selector");close_observation.rpc();return
	var start=pair[0] if lead==1 else pair[1]
	var across=pair[1] if lead==1 else pair[0]
	place(lead,start);place(other,across+Vector3.UP*16)
	await delay(.45)
	net.notice(lead)
	if not await until(func():return net.target_peer==lead,3):
		block(key,"initial lock unavailable");close_observation.rpc();return
	var clip=f[1]
	if not a.anim_tree.tree_root.has_node(clip):
		block(key,"animation absent");close_observation.rpc();return
	var natural="--cast-native" in OS.get_cmdline_user_args()
	if not natural:a.state_machine.start(clip,true)
	if not await until(func():return is_instance_valid(a) and str(a.state_machine.get_current_node())==clip,10 if natural else 1):
		block(key,"windup not entered");close_observation.rpc();return
	note("acquired windup",[clip,lead,start.distance_to(across)])
	place(other,across)
	await delay(.34)
	place(lead,across);place(other,start)
	note("cross after windup",[clip,str(start),str(across)])
	await delay(11.0 if natural else 5.5)
	close_observation.rpc()

func run() -> void:
	guest=multiplayer.get_peers()[0]
	roster=[1,guest]
	for job in jobs:await geometry_trial(job)
	completed.rpc()

