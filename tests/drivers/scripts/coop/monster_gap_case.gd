extends "res://scripts/coop/contact_detail.gd"
## Original map actors. Each trial starts from the same copied party checkpoint.
## Actor animations, local damage, peer loss and replica target IDs are observed independently.
var next_sample := 0
var held_position: Variant
var last_row := []
var source_peer := 0
var leaving := false

func _physics_process(_delta: float) -> void:
	var p=Util.Player()
	if held_position!=null and is_instance_valid(p) and p.alive():
		p.global_position=held_position
		p.velocity=Vector3.ZERO
	if label.is_empty() or not is_instance_valid(observed) or not is_instance_valid(p):return
	var a=observed
	var net=a.get_node_or_null("NpcNet")
	var machine=a.get("state_machine")
	var now=Time.get_ticks_msec()
	var arms=[]
	var areas=a.get("attack2_damage_areas")
	if areas!=null:
		for area in areas:
			arms.append([area.monitoring,area.overlaps_body(p),str(area.global_position)])
	var dir=a.global_position.direction_to(p.global_position)
	var forward=Util.get_forward(a)
	var row=[str(machine.get_current_node()) if machine!=null else "",net.target_peer if net!=null else -1,net._attack_target_peer if net!=null else -1,p.get_health(),p.alive(),a.get("_attack2_tracking"),p.get("_is_poisoned"),p.get("_is_bleeding")]
	if row!=last_row or now>=next_sample:
		last_row=row
		next_sample=now+180
		print("GAP_SAMPLE ",JSON.stringify([label,Time.get_unix_time_from_system(),multiplayer.get_unique_id(),row,arms,snappedf(dir.dot(forward),.01),str(a.global_position),str(p.global_position)]))

@rpc("authority","call_local","reliable")
func position_at(value: Variant) -> void:
	held_position=value
	if value!=null:stand(value)

@rpc("authority","call_local","reliable")
func depart() -> void:
	leaving=true
	print("GAP_DEPART ",label)
	print("CONTACT_COLLECTION_FINISHED")
	get_tree().quit()

func place(peer: int,at: Variant) -> void:
	if peer==1:position_at(at)
	else:position_at.rpc_id(peer,at)

func stimulate(peer: int,path: String,act: String) -> void:
	if peer==1:row_event(path,act)
	else:row_event.rpc_id(peer,path,act)

func peer_event(peer: int,path: String,act: String) -> void:
	if peer==1:detail_event(path,act)
	else:detail_event.rpc_id(peer,path,act)

func note(tag: String, value: Variant) -> void:
	print("GAP_EVENT ",JSON.stringify([label,Time.get_unix_time_from_system(),tag,value]))

func block(key: String, reason: String) -> void:
	print("GAP_BLOCK ",JSON.stringify([key,reason]))

func observe_trial(job: String) -> void:
	var fields=job.split(":")
	var id=fields[0]
	var act=fields[1]
	var clip=fields[2] if fields.size()>2 else ""
	var mirror="--gap-host" in OS.get_cmdline_user_args()
	var lead=1 if mirror else guest
	var other=guest if mirror else 1
	var key=job+(":host" if mirror else ":guest")
	position_at.rpc(null)
	if not await restore_branch():
		block(key,"restore");return
	var a=target_for(id)
	if a==null:
		block(key,"active authored actor missing");return
	var path=str(Util.World().get_path_to(a))
	var near=point_for(a,3.3 if act in ["cast","arms","cover"] else 1.45)
	var far=point_for(a,6.0)
	if near==null or far==null or near.distance_to(far)<2:
		block(key,"two distinct clear stations unavailable");return
	var offset=near-a.global_position
	var opposite=a.global_position-offset
	var surface=floor_sample(opposite+Vector3.UP*1.8,5.0)
	if surface.get("standing_clear",false):
		var xyz=surface.position
		opposite=Vector3(xyz[0],xyz[1]+.06,xyz[2])
	else:opposite=far
	serial+=1
	paired_ready.clear()
	ready_for_action.rpc(serial)
	await until(func():return paired_ready.size()==2,10)
	if not paired_ready.get(1,false) or not paired_ready.get(guest,false):
		block(key,"player input or damage protection");return
	branch_health.rpc()
	open_observation.rpc(key,path)
	note("roles",[lead,other,path])
	if act=="together":
		place(other,near+Vector3(.55,0,0))
	else:place(other,far)
	place(lead,near)
	await delay(.55)
	if not is_instance_valid(a):
		note("actor removed before action",id)
		close_observation.rpc();return
	var machine=a.get("state_machine")
	var graph=a.get("anim_tree")
	if clip!="":
		if machine==null or graph==null or not graph.tree_root.has_method("has_node") or not graph.tree_root.has_node(clip):
			block(key,"authored animation unavailable")
			close_observation.rpc();return
		machine.start(clip,true)
		await until(func():return not is_instance_valid(a) or str(machine.get_current_node())==clip,1)
		if not is_instance_valid(a) or str(machine.get_current_node())!=clip:
			block(key,"animation did not start")
			close_observation.rpc();return
		note("authored animation entered",clip)
	await delay(.22)
	if not is_instance_valid(a):
		note("actor removed",id)
		close_observation.rpc();return
	match act:
		"down":
			if lead==1:death()
			else:death.rpc_id(lead)
		"disconnect":
			if lead==guest:
				depart.rpc_id(guest)
				await until(func():return not multiplayer.get_peers().has(guest),4)
				leaving=not multiplayer.get_peers().has(guest)
				place(other,near)
			else:block(key,"host departure ends authoritative session")
		"arms":
			place(other,opposite)
		"cover":
			var cover=find_cover(a)
			if cover!=null:place(lead,cover)
			else:block(key,"no confirmed cover")
			place(other,near)
		"retaliate","gamble","hurt":
			var e={"retaliate":"hit_actor","gamble":"gamble_rock","hurt":"hurt"}[act]
			stimulate(lead,path,e)
			stimulate(other,path,e)
		"danger":
			peer_event(lead,path,"danger")
			look_at_actor.rpc(path,false)
			if lead==1:look_at_actor(path,true)
			else:look_at_actor.rpc_id(lead,path,true)
		"light":
			peer_event(lead,path,"light")
			peer_event(other,path,"light")
		"head":
			detail_event(path,"head")
			place(other,near)
			place(lead,far)
		"fire":
			scene_actor_event.rpc(path,"fire")
			place(other,near)
		"interrupt":
			if a.has_method("take_damage"):a.take_damage(15,HitBox.HitGroup.HEAD,true)
			place(lead,far)
			place(other,near)
		"together":pass
		_:
			place(lead,far)
			place(other,near)
	note("intervention",[act,str(near),str(far),str(opposite)])
	await delay(7 if act in ["arms","light","danger","cast","interrupt","cover"] else 4)
	if leaving:close_observation()
	else:close_observation.rpc()

func run() -> void:
	guest=multiplayer.get_peers()[0]
	roster=[1,guest]
	for job in jobs:
		await observe_trial(job)
		if leaving:break
	if leaving:completed()
	else:completed.rpc()

