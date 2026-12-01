extends Node
## One per real World. Saved by original FS and initialized inside SceneBarrier.
const Rules = preload("res://scripts/coop/enemy_pressure_rules.gd")
var members := 0
var initialized := false
var entries: Dictionary = {}
var decisions: Dictionary = {}
var factors: Dictionary = {}
var _saved := false
# Revision 1 stores original persistent body health in already-scaled units.
# Other NPC/body/head restoration policies remain owned by the author.
var _health_revision := 0
var _restored_bodies: Dictionary = {}
var _token := ""
var _packet: Dictionary = {}
var _acks: Dictionary = {}
var _late: Dictionary = {}
var _running := false
var _failed := false
var _retry := 0.0
var _deadline := 0
var _open_centers: Array[Vector3] = []

func session() -> Node: return get_node("/root/CoopBootstrap").session
func world() -> Node: return get_parent()
func mp_syncs_itself() -> bool: return true
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("Persist")
	multiplayer.peer_disconnected.connect(func(peer): _late.erase(peer);_acks.erase(peer))

func enabled() -> bool:
	return session().is_online() and session().world_difficulty()==G.Difficulty.NORMAL and not world().scene_file_path.contains("/transition/")

func _process(delta: float) -> void:
	if not _running or _failed or not session().is_online() or not multiplayer.is_server(): return
	if Time.get_ticks_msec()>_deadline:
		fail("敌人配置同步超时，请返回菜单后整队读档。")
		return
	_retry-=delta
	if _retry>0 or _packet.is_empty(): return
	_retry=2.0
	for peer in multiplayer.get_peers():
		if not _acks.has(peer): _receive.rpc_id(peer,_token,_packet)
	_complete()

func fail(message: String) -> void:
	_failed=true
	push_error("COOP_PRESSURE_FAILED: "+message)
	Util.simple_message(message)

func prepare(epoch: int, context: String) -> bool:
	if not enabled(): return true
	if _failed: return false
	if initialized: return true
	if not _running:
		_running=true
		_token="%s|%d|%s" % [world().scene_file_path,epoch,context]
		_deadline=Time.get_ticks_msec()+45000
		_build.call_deferred()
	return false

func _build() -> void:
	_index_restored_bodies()
	if members==0: members=clampi(1+multiplayer.get_peers().size(),2,4)
	if not _saved:
		_plan_additions()
	for id in entries:
		if not bool(entries[id].get("dead",false)): _spawn(id,entries[id])
	if not await _wait_nets(): return
	for id in entries:
		var n=world().get_node_or_null("CoopExtra_"+id)
		if n!=null:
			_strip(n)
			if entries[id].has("state"): n.load_vars(entries[id].state)
			ensure(n,true)
			if entries[id].has("health"): n._health=clampf(float(entries[id].health),0,float(n.max_health))
			if entries[id].has("head_health"): n._head_health=float(entries[id].head_health)
	for n in _npcs(): ensure(n,true)
	_packet=snapshot()
	_acks={1:true}
	for peer in multiplayer.get_peers(): _receive.rpc_id(peer,_token,_packet)
	_complete()

func _npcs() -> Array:
	return world().find_children("*","NPCBase",true,false)

func _wait_nets() -> bool:
	for attempt in range(180):
		if not is_inside_tree(): return false
		var ready_all:=true
		for id in entries:
			var n=world().get_node_or_null("CoopExtra_"+id)
			if n!=null and not n.has_node("NpcNet"): ready_all=false
		if ready_all: return true
		await get_tree().physics_frame
	fail("新增敌人未完成初始化。")
	return false

func _complete() -> void:
	if initialized or _packet.is_empty() or _failed: return
	for peer in multiplayer.get_peers():
		if not _acks.has(peer): return
	initialized=true;_running=false
	print("COOP_PRESSURE_READY: ",world().scene_file_path," players=",members," extras=",entries.size()," decisions=",JSON.stringify(decisions))
	session().get_node("SceneBarrier")._maybe_release()

@rpc("authority","call_remote","reliable")
func _receive(token: String, packet: Dictionary) -> void:
	var barrier=session().get_node("SceneBarrier")
	if not barrier.is_waiting() or token!="%s|%d|%s" % [world().scene_file_path,barrier._pending_epoch,barrier._pending_context]: return
	if initialized and token==_token: _ack.rpc_id(1,token);return
	if _running: return
	if not valid(packet): fail("敌人配置存档无效。");return
	_running=true;_token=token;members=int(packet.members);entries=packet.entries.duplicate(true);decisions=packet.decisions.duplicate(true);factors=packet.factors.duplicate(true)
	_health_revision=int(packet.get("health_revision",0))
	for id in entries:
		if not bool(entries[id].get("dead",false)): _spawn(id,entries[id])
	if not await _wait_nets(): return
	for id in entries:
		var n=world().get_node_or_null("CoopExtra_"+id)
		if n!=null:
			_strip(n)
			if entries[id].has("state"): n.load_vars(entries[id].state)
	for path in packet.stats:
		var n=world().get_node_or_null(path)
		if n==null or not n.has_node("NpcNet"): continue
		_apply_stats(n,packet.stats[path])
	initialized=true;_running=false
	_ack.rpc_id(1,token)

@rpc("any_peer","call_remote","reliable")
func _ack(token: String) -> void:
	if not multiplayer.is_server(): return
	var peer:=multiplayer.get_remote_sender_id()
	if peer not in multiplayer.get_peers(): return
	if _late.has(peer) and token==_late[peer].token:
		var ticket:Dictionary=_late[peer].ticket
		_late[peer].ready=true
		_sync_extra_snapshot(peer)
		session().get_node("SceneBarrier").finish_pressure_arrival(peer,ticket)
		return
	if token!=_token: return
	_acks[peer]=true;_sync_extra_snapshot(peer);_complete()

func can_sync(peer: int,n: Node) -> bool:
	var id:=str(n.name).trim_prefix("CoopExtra_")
	var packet:Dictionary=_packet
	if _late.has(peer):
		if not _late[peer].ready:return false
		packet=_late[peer].packet
	elif not _acks.has(peer):return false
	return packet.get("entries",{}).has(id) and not bool(packet.entries[id].get("dead",false))

func _sync_extra_snapshot(peer: int) -> void:
	for id in entries:
		var n=world().get_node_or_null("CoopExtra_"+id)
		if n!=null and n.has_node("NpcNet") and can_sync(peer,n):n.get_node("NpcNet")._on_peer_entered_scene(peer)

func prepare_late(peer: int,ticket: Dictionary) -> bool:
	if not enabled():return true
	if not initialized or _failed:return false
	if not _late.has(peer) or _late[peer].ticket!=ticket:
		_late[peer]={"ticket":ticket.duplicate(true),"token":"%s|%d|%s" % [world().scene_file_path,int(ticket.epoch),str(ticket.context)],"ready":false,"packet":snapshot()}
	if _late[peer].ready:return true
	_receive.rpc_id(peer,_late[peer].token,_late[peer].packet)
	return false

func _plan_additions() -> void:
	var used: Array[Vector3]=[]
	for spec in Rules.ENCOUNTERS.get(world().scene_file_path,[]):
		var anchor=world().get_node_or_null(spec[1])
		decisions[spec[0]]={"anchor":spec[1],"added":0,"reason":"ineligible"}
		if not anchor is NPCBase or anchor.dead() or not anchor.is_visible_in_tree() or anchor.process_mode==Node.PROCESS_MODE_DISABLED or anchor.hard_mode_only: continue
		if Rules.kind(anchor)!=spec[2]: continue
		var count:=0
		var wanted:=members-2
		for offset in [Vector3(3,0,0),Vector3(-3,0,0),Vector3(0,0,3),Vector3(0,0,-3),Vector3(2.5,0,2.5),Vector3(-2.5,0,-2.5)]:
			if count>=wanted: break
			var point=_safe_point(anchor,anchor.global_position+offset,used)
			if point==null: continue
			var id:String=spec[0]+"_"+str(count)
			entries[id]={"resource":"res://entities/npc/"+spec[2]+".tscn","pos":[point.x,point.y,point.z],"yaw":anchor.global_rotation.y,"dead":false}
			used.append(point);count+=1
		decisions[spec[0]]={"anchor":spec[1],"added":count,"reason":"planned" if count>0 else ("two_players" if wanted==0 else "no_safe_position")}
		if count>0: _open_centers.append(anchor.global_position)

func _safe_point(anchor: Node3D, candidate: Vector3, used: Array[Vector3]) -> Variant:
	var space=world().get_world_3d().direct_space_state
	var ray=PhysicsRayQueryParameters3D.create(candidate+Vector3.UP*1.0,candidate-Vector3.UP*1.2,1)
	var hit=space.intersect_ray(ray)
	if hit.is_empty() or hit.normal.y<0.9 or absf(hit.position.y-anchor.global_position.y)>.55: return null
	var p:Vector3=hit.position+Vector3.UP*.06
	# A walkable point is insufficient: reject ledges and narrow strips as well.
	for o in [Vector3(1.25,0,0),Vector3(-1.25,0,0),Vector3(0,0,1.25),Vector3(0,0,-1.25)]:
		var edge=space.intersect_ray(PhysicsRayQueryParameters3D.create(p+o+Vector3.UP*.5,p+o-Vector3.UP*.6,1))
		if edge.is_empty() or edge.normal.y<.9 or absf(edge.position.y-p.y)>.35: return null
	var shape:=CapsuleShape3D.new();shape.radius=.65;shape.height=2.3
	var query:=PhysicsShapeQueryParameters3D.new();query.shape=shape;query.transform=Transform3D(Basis.IDENTITY,p+Vector3.UP*1.2);query.collision_mask=1
	if not space.intersect_shape(query,1).is_empty(): return null
	var map:RID=anchor.get_world_3d().navigation_map
	var near:Vector3=NavigationServer3D.map_get_closest_point(map,p)
	if near.distance_to(p)>.6: return null
	var route:PackedVector3Array=NavigationServer3D.map_get_path(map,anchor.global_position,p,true)
	if route.is_empty() or route[-1].distance_to(p)>.7: return null
	var length:=0.0
	for i in range(1,route.size()): length+=route[i-1].distance_to(route[i])
	if length>7.0: return null
	var nearby:=0
	for n in _npcs():
		if not n.dead() and n.is_visible_in_tree() and n.global_position.distance_to(p)<9: nearby+=1
		if n.global_position.distance_to(p)<1.5: return null
	if nearby>=5: return null
	var extras_near:=0
	for point in used:
		if point.distance_to(p)<2.0:return null
		if point.distance_to(p)<12:extras_near+=1
	if extras_near>=2: return null
	for n in world().find_children("*","Node3D",true,false):
		if (n is Player or n.name.to_lower().contains("door") or n.name.to_lower().contains("ladder") or n.name.to_lower().contains("elevator")) and n.global_position.distance_to(p)<3.5: return null
	return p

func _spawn(id: String, data: Dictionary) -> void:
	if world().has_node("CoopExtra_"+id): return
	var n=load(data.resource).instantiate()
	n.name="CoopExtra_"+id
	n.set_meta("coop_pressure_extra",true)
	n.position=Vector3(data.pos[0],data.pos[1],data.pos[2]);n.rotation.y=float(data.yaw)
	world().add_child(n)
	_strip(n)

func _strip(n: Node) -> void:
	n.remove_from_group("Persist");n.remove_from_group("PersistLocation");n.remove_from_group("PersistRotation")
	n.has_loot=false;n._looted_times_remaining=0;n._has_looted=true;n.event_death=null
	if is_instance_valid(n._loot_hitbox) and not n.dead(): Util.disable(n._loot_hitbox)

func _index_restored_bodies() -> void:
	_restored_bodies.clear()
	if not _saved: return
	var scene:Dictionary=FS.world_state.get(Util.get_simple_filename(world()),{})
	for row in scene.get("state",[]):
		if not row is Dictionary or not row.has("_health") or bool(row.get("deleted",false)): continue
		var full_path:String=str(row.get("path",""))
		if full_path.is_empty() and row.has("parent") and row.has("name"):
			full_path=str(row.parent)+"/"+str(row.name)
		var prefix:String=str(world().get_path())+"/"
		if not full_path.begins_with(prefix): continue
		var path:String=full_path.trim_prefix(prefix)
		# A recorded factor proves the saved body already passed this mod's
		# scaling. Original single-player / pre-pressure saves have no factor.
		if not factors.has(path): continue
		var n=world().get_node_or_null(path)
		if not n is NPCBase or not n.has_node("NpcNet") or n.has_meta("coop_pressure_extra") or n.dead(): continue
		_restored_bodies[path]=true

func ensure(n: Node, force: bool = false) -> void:
	if not enabled() or not multiplayer.is_server() or (not initialized and not force) or not n.has_node("NpcNet") or n.dead() or n.friendly or bool(n.get("animation_only")): return
	var net=n.get_node("NpcNet")
	if net._pressure_applied and not net._pressure_body_reset and int(net._pressure_max)==int(n.max_health): return
	var open:=n.has_meta("coop_pressure_extra")
	for spec in Rules.ENCOUNTERS.get(world().scene_file_path,[]):
		if int(decisions.get(spec[0],{}).get("added",0))>0:
			var anchor=world().get_node_or_null(spec[1])
			if anchor!=null and anchor.global_position.distance_to(n.global_position)<9.0: open=true
	var path:=str(world().get_path_to(n))
	var mult:float=float(factors.get(path,Rules.multiplier(Rules.kind(n),members,open)))
	factors[path]=mult
	var old_max:float=n.max_health
	if old_max<=0: return
	var restored:bool= not net._pressure_applied and not net._pressure_body_reset and _restored_bodies.has(path)
	var current_health:float=n._health
	if mult>1.0:
		n.max_health=roundi(old_max*mult)
		if not restored: n._health=current_health*float(n.max_health)/old_max
		# Mild separate head durability; preserve weakpoint efficiency and author
		# hard-coded flinch thresholds/cooldowns. No speed/damage/AI modifications.
		if not net._pressure_applied:
			var head_mult:=sqrt(mult)
			n.max_head_health=roundi(float(n.max_head_health)*head_mult)
			n._head_health=float(n._head_health)*head_mult
			if Rules.kind(n)=="abomination":
				n._head_left_health*=head_mult;n._head_right_health*=head_mult
	if restored:
		# Never scale a restored current HP a second time, even when it is below
		# maximum. Old oversized living values are bounded once on world load;
		# we cannot reconstruct historical damage from legacy final HP alone.
		n._health=current_health
		if _health_revision==0 and current_health>float(n.max_health):
			n._health=float(n.max_health)
			print("COOP_HEALTH_LEGACY_BOUNDED: ",world().scene_file_path," ",path," ",current_health," -> ",n._health)
	_restored_bodies.erase(path)
	net._pressure_max=int(n.max_health)
	net._pressure_factor=mult
	net._pressure_applied=true
	net._pressure_body_reset=false

func _stats(n: Node) -> Dictionary:
	return {"max":int(n.max_health),"health":float(n._health),"head_max":int(n.max_head_health),"head_health":float(n._head_health)}
func _apply_stats(n: Node, row: Dictionary) -> void:
	n.max_health=int(row.max);n._health=float(row.health);n.max_head_health=int(row.head_max);n._head_health=float(row.head_health)

func snapshot() -> Dictionary:
	var extra:=entries.duplicate(true)
	for id in extra:
		var n=world().get_node_or_null("CoopExtra_"+id)
		if n==null: continue
		var state:Dictionary={};n.save_vars(state)
		extra[id].merge({"dead":n.dead(),"state":state,"pos":[n.position.x,n.position.y,n.position.z],"yaw":n.rotation.y,"health":float(n._health),"head_health":float(n._head_health)},true)
	var stats:Dictionary={}
	for n in _npcs():
		if n.has_node("NpcNet"):stats[str(world().get_path_to(n))]=_stats(n)
	return {"version":Rules.VERSION,"members":members,"entries":extra,"decisions":decisions.duplicate(true),"stats":stats,"factors":factors.duplicate(true),"health_revision":1}

func save_vars(data: Dictionary) -> void:
	if enabled() and (initialized or _saved):
		var row:=snapshot();row.erase("stats")
		data["coop_pressure"]=row
func load_vars(data: Dictionary) -> void:
	if not data.has("coop_pressure"): return
	var row:Dictionary=data.coop_pressure.duplicate(true);row["stats"]={}
	if not valid(row): fail("敌人配置存档损坏。");return
	members=int(row.members);entries=row.entries;decisions=row.decisions;factors=row.factors;_saved=true
	_health_revision=int(row.get("health_revision",0))

static func valid(data: Dictionary) -> bool:
	var version=data.get("version",0)
	var count=data.get("members",0)
	var revision=data.get("health_revision",0)
	if not (revision is int or revision is float) or (revision!=0 and revision!=1): return false
	if not (version is int or version is float) or version!=Rules.VERSION:return false
	if not (count is int or count is float) or not is_finite(float(count)) or float(count)!=floorf(float(count)) or int(count)<2 or int(count)>4:return false
	if not data.get("entries") is Dictionary or not data.get("decisions") is Dictionary or not data.get("stats") is Dictionary:return false
	if data.entries.size()>32 or data.stats.size()>1024 or not data.get("factors") is Dictionary:return false
	for path in data.factors:
		var v=data.factors[path]
		if not path is String or path.contains("..") or not (v is int or v is float) or not is_finite(float(v)) or float(v)<1.0 or float(v)>3.0:return false
	for id in data.entries:
		var row=data.entries[id]
		if not id is String or not id.is_valid_identifier() or not row is Dictionary or row.get("resource","") not in Rules.ADD_RESOURCES:return false
		if not row.get("pos") is Array or row.pos.size()!=3:return false
		for v in row.pos:
			if not (v is int or v is float) or not is_finite(float(v)) or absf(float(v))>10000:return false
		if not (row.get("yaw") is int or row.get("yaw") is float) or not is_finite(float(row.yaw)):return false
		if not row.get("dead",false) is bool or not row.get("state",{}) is Dictionary:return false
		for key in ["health","head_health"]:
			if row.has(key) and (not (row[key] is int or row[key] is float) or not is_finite(float(row[key]))):return false
	for path in data.stats:
		var row=data.stats[path]
		if not path is String or path.contains("..") or path.begins_with("/") or not row is Dictionary:return false
		for key in ["max","health","head_max","head_health"]:
			if not (row.get(key) is int or row.get(key) is float) or not is_finite(float(row[key])):return false
	return true
