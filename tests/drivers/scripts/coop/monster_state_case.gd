extends "res://scripts/coop/monster_gap_case.gd"
## Exercise the individual form, status, stance or range specified by the checklist.
var state_ticket := 0
var endpoint_state := {}
var next_native := 0

@rpc("authority","call_local","reliable")
func sample_person(ticket: int) -> void:
	var p=Util.Player()
	var row=[p.alive(),p._is_crouched,p.get("_is_poisoned"),p.get("_is_bleeding"),p.get("_psychosis_level"),p.get_health(),p.is_frozen()]
	if multiplayer.is_server():endpoint_state[1]=row
	else:return_person.rpc_id(1,ticket,row)

@rpc("any_peer","call_remote","reliable")
func return_person(ticket: int,value: Array) -> void:
	if ticket==state_ticket:endpoint_state[multiplayer.get_remote_sender_id()]=value

func state_sample(tag: String,a: Node) -> void:
	state_ticket+=1
	endpoint_state.clear()
	sample_person.rpc(state_ticket)
	await until(func():return endpoint_state.size()==2,1.0)
	var net=a.get_node_or_null("NpcNet") if is_instance_valid(a) else null
	var shape=[]
	if is_instance_valid(a):
		for field in ["variant","_head_health","_is_headless","_is_twisted","_exploded","_has_dropped","_flinch_serial"]:
			if a.get(field)!=null:shape.append([field,a.get(field)])
		if a.get("heads")!=null:
			for h in a.heads:
				if is_instance_valid(h):shape.append([str(h.name),h.visible])
		if a.get("head_meshes")!=null:
			for h in a.head_meshes:shape.append([str(h.name),h.visible])
	note("state "+tag,[endpoint_state.get(1,[]),endpoint_state.get(guest,[]),net.target_peer if net else 0,shape])

@rpc("authority","call_local","reliable")
func crouch_input(on: bool) -> void:
	if on:Input.action_press("crouch")
	else:Input.action_release("crouch")

func crouch(peer: int,on: bool) -> void:
	if peer==1:crouch_input(on)
	else:crouch_input.rpc_id(peer,on)

@rpc("authority","call_local","reliable")
func quiet_scene(path: String) -> void:
	var chosen=Util.World().get_node_or_null(path)
	for b in Util.World().find_children("*","Node3D",true,false):
		if b is NPCBase and b!=chosen:b.process_mode=Node.PROCESS_MODE_DISABLED

func elevation(a: Node3D,near: Vector3) -> Variant:
	for radius in [2,3.5,5,7,9]:
		for i in 16:
			var probe=a.global_position+Vector3(sin(i*PI/8),0,cos(i*PI/8))*radius
			var g=floor_sample(probe+Vector3.UP*3.5,7)
			if not g.get("standing_clear",false):continue
			var pos=Vector3(g.position[0],g.position[1]+.06,g.position[2])
			if absf(pos.y-near.y)>.75 and absf(pos.y-near.y)<3:return pos
	return null

func state_trial(job: String) -> void:
	var f=job.split(":")
	var id=f[0]
	var lead=1 if "--gap-host" in OS.get_cmdline_user_args() else guest
	var other=guest if lead==1 else 1
	var key=job+(":host" if lead==1 else ":guest")
	position_at.rpc(null)
	if not await restore_branch():block(key,"restore");return
	var a=target_for(id)
	if a==null:block(key,"original actor unavailable");return
	var path=str(Util.World().get_path_to(a))
	quiet_scene.rpc(path)
	var near=point_for(a,1.45)
	var far=point_for(a,7)
	if near==null or far==null:block(key,"no clear stations");return
	if id=="leech":
		var ledge=elevation(a,near)
		if ledge==null:block(key,"no authored floor-height pair within 9m");return
		far=ledge
	branch_health.rpc()
	open_observation.rpc(key,path)
	var net=a.get_node_or_null("NpcNet")
	note("roles",[lead,other,path])
	if id=="bound":
		place(lead,far+Vector3.UP*24)
		place(other,far+Vector3.UP*24)
		await until(func():return net.target_peer==0,5)
		await state_sample("outside",a)
		if net.target_peer!=0:block(key,"still had a target before entry");close_observation.rpc();return
		place(lead,near)
		place(other,near+Vector3.RIGHT*.3)
	else:
		place(other,far)
		place(lead,near)
		await delay(.55)
		if net:net.notice(lead)
	await state_sample("initial",a)
	if not is_instance_valid(a):close_observation.rpc();return
	match id:
		"teddy":
			place(other,near+Vector3.RIGHT*.5)
			crouch(lead,true)
			await delay(.5)
			await state_sample("crouch",a)
			crouch(lead,false)
			await delay(.5)
			await state_sample("stand",a)
		"addiction","butcher":
			var status=2 if id=="addiction" else 3
			var clip="attack1" if id=="addiction" else "attack_weapon3"
			if a.anim_tree.tree_root.has_node(clip):a.state_machine.start(clip,true)
			for i in 6:
				await delay(.4)
				await state_sample("status",a)
				if endpoint_state.get(lead,[]).size()>status and endpoint_state[lead][status]:break
			if not endpoint_state.get(lead,[]).size()>status or not endpoint_state[lead][status]:
				block(key,"original attack did not establish the required status");close_observation.rpc();return
			place(lead,far)
			place(other,near)
		"schizo","paranoia":
			if id=="schizo" and a.has_method("disable_head"):a.disable_head(0)
			elif a.has_method("take_damage"):a.take_damage(45,HitBox.HitGroup.HEAD,true)
			await state_sample("head change",a)
			place(lead,far)
			place(other,near)
		"brute":
			for clip in ["attack1","attack_weapon2"]:
				if not a.anim_tree.tree_root.has_node(clip):continue
				var distance=a.melee_attack_range
				var inner=point_for(a,maxf(1.0,distance-.2))
				var outer=point_for(a,distance+.2)
				if inner==null or outer==null:continue
				place(lead,inner);place(other,outer)
				a.state_machine.start(clip,true)
				await delay(.35)
				place(other,inner);place(lead,outer)
				note("range crossing",[clip,distance,str(inner),str(outer)])
				await delay(1)
				await state_sample(clip,a)
		"victim","cradle":
			var cover=find_cover(a)
			if cover==null:block(key,"no original occluder");close_observation.rpc();return
			place(lead,cover);place(other,near)
		"leech":
			note("height pair",[str(near),str(far)])
			place(lead,far);place(other,near)
	for i in 5:
		await delay(.5)
		await state_sample("after "+str(i),a)
	close_observation.rpc()

func run() -> void:
	guest=multiplayer.get_peers()[0]
	roster=[1,guest]
	for job in jobs:await state_trial(job)
	completed.rpc()

