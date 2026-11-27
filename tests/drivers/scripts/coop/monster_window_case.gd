extends "res://scripts/coop/monster_gap_case.gd"
## Isolate the original damage callbacks on a copied checkpoint. Original geometry for Negative 2.
var arm_follow := -1
var arm_path := ""
var last_effect := []
var last_time := 0

func _physics_process(delta: float) -> void:
	if arm_follow>=0 and Util.World() and Util.Player():
		var boss=Util.World().get_node_or_null(arm_path)
		if boss:
			var area=boss.attack2_damage_areas[arm_follow]
			held_position=area.global_position-Vector3.UP*.7
	super(delta)
	if label=="" or not is_instance_valid(observed):return
	var a=observed
	var hurt=a.get("hurt_flamethrower")
	var hand=a.get("_pooled_projectile")
	var row=[hurt.can_process() if hurt else null,hurt.is_visible_in_tree() if hurt else null,a.get("_rot_when_firing"),a.get("_flinch_serial"),a.get("_attack_gen"),str(hand.global_position) if hand is Node3D else null,hand.get_instance_id() if hand is Node else null]
	if row!=last_effect and Time.get_ticks_msec()>=last_time:
		last_effect=row
		last_time=Time.get_ticks_msec()+80
		print("WINDOW_EFFECT ",JSON.stringify([label,Time.get_unix_time_from_system(),row]))

@rpc("authority","call_local","reliable")
func shield_others(path: String) -> void:
	var chosen=Util.World().get_node(path)
	for a in Util.World().find_children("*","Node3D",true,false):
		if a!=chosen and a is NPCBase:a.process_mode=Node.PROCESS_MODE_DISABLED

@rpc("authority","call_local","reliable")
func follow_arm(path: String,index: int) -> void:
	arm_path=path
	arm_follow=index

@rpc("authority","call_local","reliable")
func arm_callback(path: String) -> void:
	var boss=Util.World().get_node(path)
	boss._register_attack2_hit()
	print("WINDOW_ARM ",JSON.stringify([label,Time.get_unix_time_from_system(),arm_follow]))

@rpc("authority","call_local","reliable")
func halt_brain(path: String) -> void:
	Util.World().get_node(path).set_physics_process(false)

func window_trial(job: String) -> void:
	var fields=job.split(":")
	var id=fields[0].get_slice("~",0)
	var act=fields[1]
	var lead=1 if "--gap-host" in OS.get_cmdline_user_args() else guest
	var other=guest if lead==1 else 1
	var key=job+(":host" if lead==1 else ":guest")
	arm_follow=-1
	position_at.rpc(null)
	if not await restore_branch():block(key,"restore");return
	var a=null
	if id in ["negative2","froggy","rupture","butcher_rabbit"]:
		a=target_for(id)
		if a==null:block(key,"authored hard instance missing");return
	else:
		var floor_point=find_stage()
		if floor_point==null:block(key,"no test floor");return
		stage_actor.rpc(fields[0],floor_point,id in ["negative","rupture","paranoia","infested"])
		await delay(.3)
		a=staged_actor
		if not is_instance_valid(a):block(key,"entity unavailable");return
	var path=str(Util.World().get_path_to(a))
	shield_others.rpc(path)
	serial+=1
	paired_ready.clear()
	ready_for_action.rpc(serial)
	await until(func():return paired_ready.size()==2,10)
	if not paired_ready.get(1,false) or not paired_ready.get(guest,false):
		block(key,"player input or damage protection");return
	branch_health.rpc()
	open_observation.rpc(key,path)
	note("roles",[lead,other,path])
	if id=="froggy":
		var at=gun_station(a)
		var flank=point_for(a,2)
		if at==null or flank==null:
			block(key,"no verified firing station")
		else:
			place(lead,at)
			place(other,flank)
			await delay(.5)
			note("proximity alone",[is_instance_valid(a),str(at),str(flank)])
			if is_instance_valid(a):peer_event(lead,path,"weapon")
			await delay(5)
		close_observation.rpc()
		return
	if act=="natural-loss":
		var net=a.get_node_or_null("NpcNet")
		var lead_point=point_for(a,1.4 if id=="butcher_rabbit" else 4.0)
		var spare=point_for(a,8)
		if net==null or lead_point==null or spare==null:
			block(key,"no selector or stations");close_observation.rpc();return
		place(lead,lead_point)
		place(other,spare)
		await delay(.5)
		net.notice(lead)
		var fired=await until(func():return is_instance_valid(a) and net.target_peer==lead and str(a.state_machine.get_current_node()).contains("chainsaw" if id=="butcher_rabbit" else "laser"),7)
		if not fired:block(key,"native attack and initial target not observed");close_observation.rpc();return
		note("natural attack",str(a.state_machine.get_current_node()))
		depart.rpc_id(guest)
		await until(func():return not multiplayer.get_peers().has(guest),4)
		leaving=not multiplayer.get_peers().has(guest)
		place(other,lead_point)
		note("intervention",[act,str(lead_point),str(spare)])
		await delay(5)
		close_observation()
		return
	if id=="negative2":
		halt_brain.rpc(path)
		var near_arm=0 if act=="right" else 1
		var far=a.global_position+Vector3.RIGHT*10
		place(other,far)
		if lead==1:follow_arm(path,near_arm)
		else:follow_arm.rpc_id(lead,path,near_arm)
		await delay(.35)
		arm_callback.rpc(path)
		await delay(1.4)
		follow_arm.rpc(path,-1)
		close_observation.rpc()
		return
	var net=a.get_node_or_null("NpcNet")
	if net==null:block(key,"entity lacks network selector");close_observation.rpc();return
	var near=point_for(a,3.0 if act in ["cast","mist","hand","flame"] else 1.5)
	var far=point_for(a,7.0)
	if near==null or far==null:block(key,"no clear stations");close_observation.rpc();return
	place(other,far+Vector3.UP*18)
	place(lead,near)
	await delay(.4)
	net.notice(lead)
	await until(func():return is_instance_valid(a) and net.target_peer==lead,3)
	if not is_instance_valid(a) or net.target_peer!=lead:block(key,"could not acquire initial target");close_observation.rpc();return
	var clip=fields[2]
	if not a.anim_tree.tree_root.has_node(clip):block(key,"authored animation unavailable");close_observation.rpc();return
	a.state_machine.start(clip,true)
	await until(func():return not is_instance_valid(a) or str(a.state_machine.get_current_node())==clip,1)
	if not is_instance_valid(a) or str(a.state_machine.get_current_node())!=clip:block(key,"animation did not start");close_observation.rpc();return
	note("authored animation entered",clip)
	if act=="flame":
		var active=await until(func():return is_instance_valid(a) and a.hurt_flamethrower.can_process() and a.hurt_flamethrower.is_visible_in_tree(),4)
		note("flame confirmed",active)
		if active:a.custom_on_flinch()
	elif act=="mist":
		await delay(2.5)
	else:await delay(.25)
	if not is_instance_valid(a):close_observation.rpc();return
	if act=="down":
		if lead==1:death()
		else:death.rpc_id(lead)
	else:place(lead,far)
	place(other,near)
	note("intervention",[act,str(near),str(far)])
	if act=="hand":
		await delay(6)
		if is_instance_valid(a):
			net.notice(other)
			a.state_machine.start(clip,true)
			note("second cast",net.target_peer)
	await delay(18 if act=="mist" else 5)
	close_observation.rpc()

func run() -> void:
	guest=multiplayer.get_peers()[0]
	roster=[1,guest]
	for job in jobs:await window_trial(job)
	if leaving:completed()
	else:completed.rpc()

