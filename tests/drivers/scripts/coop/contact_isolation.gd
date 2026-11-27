extends "res://scripts/coop/contact_matrix.gd"
## Restore the immutable team checkpoint between species. Spawn only packaged actors.
var staged_id := ""
var staged_actor: Node3D
var specimen_variant := ""
var interceptor := false
var intercepted_key := ""

func _ready() -> void:
	super()
	get_tree().node_added.connect(on_entity_added)

func on_entity_added(n: Node) -> void:
	if label.is_empty() or not n is Node3D:return
	if not n.scene_file_path.contains("/projectile/"):return
	if interceptor and multiplayer.is_server() and intercepted_key!=label:
		intercept.call_deferred(weakref(n),label)
	print("CONTACT_ENTITY ",JSON.stringify([label,Time.get_unix_time_from_system(),n.scene_file_path,n.get_meta("mp_id","")]))
	if n.has_signal("body_entered"):
		n.body_entered.connect(on_contact.bind(n.scene_file_path))

func on_contact(body: Node,path: String) -> void:
	if label!="" and is_instance_valid(body):
		print("CONTACT_COLLISION ",JSON.stringify([label,Time.get_unix_time_from_system(),path,str(body.get_path())]))

@rpc("authority","call_local","reliable")
func stage_actor(id: String,point: Vector3,hard: bool) -> void:
	var fields=id.split("~")
	id=fields[0]
	var variant=fields[1] if fields.size()>1 else ""
	var leaf="projectile/"+id if id=="cultist_blood_eye" else id
	var path="res://entities/npc/"+leaf+".tscn"
	if not ResourceLoader.exists(path):
		print("CONTACT_BLOCK ",JSON.stringify([id,"no authored scene at "+path]))
		return
	if hard: Util.set_difficulty(G.Difficulty.HARD)
	staged_actor=load(path).instantiate()
	if variant=="brick":staged_actor.weapon_type=1
	if variant in ["blood","fire"]:staged_actor.spell_type=2 if variant=="blood" else 1
	if variant=="vomit" and staged_actor.get("mode")!=null:staged_actor.mode=1
	staged_actor.name="ContactSpecimen"
	staged_actor.position=point
	Util.World().add_child(staged_actor)
	print("CONTACT_SPECIMEN ",JSON.stringify([id,path,str(staged_actor.get_script().resource_path) if staged_actor.get_script()!=null else "",hard,staged_actor.can_process(),staged_actor.is_visible_in_tree()]))

func find_stage() -> Variant:
	var origin=Util.Player().global_position
	for dist in [5,8,3,11]:
		for i in 12:
			var point=origin+Vector3.FORWARD.rotated(Vector3.UP,i*PI/6)*dist
			var ground=floor_sample(point+Vector3.UP*1.5,4.5)
			if ground.get("standing_clear",false) and ground.normal[1]>.90:
				var a=ground.position
				return Vector3(a[0],a[1]+.04,a[2])
	return null

func native_moves(n: Node,id: String,requested: PackedStringArray) -> Array:
	var output=[]
	var graph=n.get("anim_tree")
	var available=[]
	if graph!=null and graph.tree_root!=null:
		for prop in graph.tree_root.get_property_list():
			var k=String(prop.name)
			if k.begins_with("states/") and k.ends_with("/node"):
				available.append(k.get_slice("/",1))
	print("CONTACT_MOVES ",JSON.stringify([id,available]))
	for wish in requested:
		if wish.begins_with("@") or available.has(wish):
			if not output.has(wish):output.append(wish)
			continue
		var matches=[]
		for candidate in available:
			if candidate.begins_with(wish):matches.append(candidate)
		matches.sort()
		if not matches.is_empty():
			if not output.has(matches[0]):output.append(matches[0])
			if matches.size()>1 and not output.has(matches.back()):output.append(matches.back())
		else:print("CONTACT_BLOCK ",JSON.stringify([id+":"+wish,"no matching authored attack in active graph"]))
	if output.is_empty():output.append("@outside")
	return output

func run() -> void:
	guest=multiplayer.get_peers()[0]
	roster=[1,guest]
	for raw in jobs:
		var pair=raw.split(":")
		var full_id=pair[0]
		var id=full_id.get_slice("~",0)
		specimen_variant=full_id
		interceptor="--contact-intercept" in OS.get_cmdline_user_args()
		if not await restore_branch():
			print("CONTACT_BLOCK ",JSON.stringify([id,"isolated checkpoint did not load"]))
			continue
		var pos=find_stage()
		if pos==null:
			print("CONTACT_BLOCK ",JSON.stringify([id,"no checked floor for actor"]))
			continue
		var hard=id in ["negative","negative2","rupture","mishap","infested","paranoia","despair_shadow"]
		stage_actor.rpc(full_id,pos,hard)
		await delay(.65)
		if not is_instance_valid(staged_actor) or ((not staged_actor.can_process() or not staged_actor.is_visible_in_tree()) and id!="masked_jester"):
			print("CONTACT_BLOCK ",JSON.stringify([id,"authored specimen absent or dormant"]))
			continue
		var moves=native_moves(staged_actor,id,pair[1].split(","))
		for move in moves:
			if not is_instance_valid(staged_actor) or (staged_actor.has_method("dead") and staged_actor.dead()):
				print("CONTACT_BLOCK ",JSON.stringify([id+":"+move,"original actor removed or dead"]))
				break
			pending_reply=true
			member_check.rpc_id(guest)
			if not await until(func():return not pending_reply,3) or not peer_alive or not Util.Player().alive():
				print("CONTACT_BLOCK ",JSON.stringify([id+":"+move,"participant down before next move"]))
				break
			await sample_attack(staged_actor,id,move)
	completed.rpc()


func intercept(projectile: WeakRef,key: String) -> void:
	var body=projectile.get_ref()
	if not is_instance_valid(body) or key!=label or intercepted_key==key or not is_instance_valid(staged_actor):return
	var net=body.get_meta("mp_net",null)
	var reverse := key.contains(":range-reverse:")
	var target_id := 1 if reverse else guest
	if net==null or net.npc!=staged_actor or body.get_meta("mp_target_peer",0)!=target_id:return
	var others=session().get_remote_players()
	if not others.has(guest):return
	var dest=Util.Player().global_position if reverse else others[guest].global_position
	var pos=body.global_position.lerp(dest,.5)
	var floor_hit=floor_sample(pos+Vector3.UP*1.4,5)
	if not floor_hit.get("standing_clear",false):return
	intercepted_key=key
	var xyz=floor_hit.position
	var point=Vector3(xyz[0],xyz[1]+.05,xyz[2])
	print("CONTACT_INTERCEPT ",JSON.stringify([key,Time.get_unix_time_from_system(),body.scene_file_path,body.get_meta("mp_id",""),Util.Player().global_position.distance_to(point),body.global_position.distance_to(point),dest.distance_to(point)]))
	if reverse:stand.rpc_id(guest,point)
	else:stand(point)
