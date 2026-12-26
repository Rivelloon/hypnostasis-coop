extends Node

const TUTORIAL := "res://scenes/transition/tutorial.tscn"
const ROOM := "res://scenes/room.scn"
const APARTMENT := "res://scenes/apartment/apartment1.scn"
var _started := false
var _finished := false
var _failed := false
var _born := 0
var _pulse := 0.0
var _samples: Dictionary = {}
var _sample_id := 0
var _last_scene := ""
var _resume_slot := -1
var _defense_enabled := false
var _defense_target := ""
const BASEMENT := "res://scenes/apartment/apartment1_basement.tscn"
const GARDEN := "res://scenes/garden/garden1.scn"
const BASEMENT_DOOR := "ViewportContainer/Viewport/NavigationRegion3D/doorBasement"
const FOUNTAINS := "ViewportContainer/Viewport/NavigationRegion3D/Map/FountainsControl"
const PARKING0 := "res://scenes/parking_lot/parking_lot0_normal.tscn"
const STAIRS := "res://scenes/parking_lot/parking_lot1a.scn"
const B1 := "res://scenes/parking_lot/parking_lot1.scn"

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_born = Time.get_ticks_msec()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--opening-resume="): _resume_slot=int(arg.get_slice("=",1))

func _session(): return get_node_or_null("/root/MPSession")
func _saves(): return _session().get_node("MPSaves")
func _travel(): return _session().get_node("TravelCoordinator")
func _scene() -> String:
	var w = Util.World()
	if w != null: return w.scene_file_path
	var current = get_tree().current_scene
	return current.scene_file_path if current != null else ""

func _process(delta: float) -> void:
	_defend()
	_pulse += delta
	if _pulse >= 10:
		_pulse = 0
		print("OPENING_PULSE scene=", _scene(), " paused=", get_tree().paused, " elapsed=", Time.get_ticks_msec()-_born)
		if _scene()=="res://scenes/transition/transition2.tscn":_transition_probe()
	if _scene() != _last_scene:
		_last_scene = _scene()
		print("OPENING_SCENE ", _last_scene, " elapsed=", Time.get_ticks_msec()-_born)
	if _finished: return
	if Time.get_ticks_msec()-_born > 540000:
		print("OPENING_ROUTE_TIMEOUT")
		get_tree().quit(3)
		_finished = true
		return
	if _started or _session() == null or not _session().is_online() or not multiplayer.is_server(): return
	if _resume_slot >= 0:
		if multiplayer.get_peers().size()!=1 or _saves()._peer_ids.size()!=1 or not Util.is_in_main_menu(): return
		if _session().get_node("CampaignAdmission").connection_pending(): return
		_started=true
		_resume.call_deferred()
		return
	if _scene() != TUTORIAL or get_tree().paused or get_node("/root/CoopBootstrap")._need_initial_checkpoint: return
	_started = true
	_run.call_deferred()

func _delay(t: float) -> void: await get_tree().create_timer(t, true).timeout
func _check(ok: bool, message: String) -> bool:
	print("OPENING_CHECK ", "PASS " if ok else "FAIL ", message)
	if not ok: _failed = true
	return ok
func _until(test: Callable, seconds := 60.0) -> bool:
	var end := Time.get_ticks_msec()+int(seconds*1000)
	while Time.get_ticks_msec() < end:
		if test.call(): return true
		await _delay(0.1)
	return false

func _await_scene_ready(destination: String, seconds := 180.0) -> bool:
	var deadline := Time.get_ticks_msec()+int(seconds*1000)
	var stable_since := 0
	while Time.get_ticks_msec()<deadline:
		var barrier = _session().get_node_or_null("SceneBarrier") if _session()!=null else null
		var ready: bool = _scene()==destination and _session()!=null and _session()._my_scene==destination and not get_tree().paused and not _saves().loading() and barrier!=null and not barrier.is_waiting()
		if ready:
			if stable_since==0:stable_since=Time.get_ticks_msec()
			if Time.get_ticks_msec()-stable_since>=750:return true
		else:stable_since=0
		await _delay(.1)
	return false

func _run() -> void:
	print("OPENING_ROUTE_BEGIN no-items/no-flags fixture; default natural intro; two canonical new identities")
	if not _check(multiplayer.get_peers().size() == 1, "both original party members connected"): _finish.rpc(false); return
	await _delay(2)
	await _collect("tutorial initial")
	var initial_position: Vector3 = _samples[1].position
	_action("pickup", "flashlight")
	_action.rpc_id(multiplayer.get_peers()[0], "pickup", "w_knife")
	await _delay(3)
	await _collect("tutorial earned equipment")
	for id in _samples:
		_check(int(_samples[id].items.get("utility_flashlight",0)) == 1 and int(_samples[id].items.get("weapon_knife",0)) == 1, "earned original equipment once per participant "+str(id))
	if _failed: _finish.rpc(false); return
	_stand.rpc(initial_position)
	await _delay(1)
	if not await _save(0, "tutorial after real equipment pickups"): _finish.rpc(false); return
	if not await _door("door_exit", ROOM): _finish.rpc(false); return
	await _delay(12)
	await _collect("room after original tutorial exit")
	for id in _samples:
		_check(int(_samples[id].items.get("utility_flashlight",0)) == 0 and int(_samples[id].items.get("weapon_knife",0)) == 0, "author tutorial equipment cleared on participant "+str(id))
	if _failed:
		print("OPENING_BLOCKER tutorial boundary; slot0 is common earned tutorial checkpoint; room observation not promoted to route")
		_finish.rpc(false); return
	if not await _save(1, "room initial presentation completed"): _finish.rpc(false); return
	if not await _door("ViewportContainer/Viewport/Door_Chained", APARTMENT): _finish.rpc(false); return
	await _delay(3)
	await _collect("apartment real first entry")
	if not await _save(2, "apartment first entry continuous opening"): _finish.rpc(false); return
	_finish.rpc(not _failed)

func _resume() -> void:
	print("OPENING_ROUTE_RESUME slot=",_resume_slot," same canonical players, complete shared checkpoint only")
	if "--route-segment=transition" in OS.get_cmdline_user_args() or "--route-segment=transition-checks" in OS.get_cmdline_user_args():
		await _resume_transition()
		return
	await _delay(1)
	if not _check(_saves().load_slot(_resume_slot),"actual common checkpoint load accepted"): _finish.rpc(false);return
	if not _check(await _until(func(): return _scene()==APARTMENT and not _saves().loading() and not get_tree().paused,180),"both-part checkpoint restored into apartment"): _finish.rpc(false);return
	await _delay(3)
	await _collect("apartment resumed same timeline")
	if "--opening-equip-check" in OS.get_cmdline_user_args():
		_action("pickup","PickUps/flashlight")
		await _delay(3)
		await _collect("real apartment flashlight after original tutorial reset")
		for id in _samples:
			_check(int(_samples[id].items.get("utility_flashlight",0))==1,"actual main-campaign flashlight awarded once to each participant "+str(id))
		_finish.rpc(not _failed)
		return
	if _resume_slot==4:
		await _garden_segment()
		return
	await _apartment_puzzle()

func _apartment_puzzle() -> void:
	_action("gather",BASEMENT_DOOR)
	_action("door",BASEMENT_DOOR)
	await _delay(0.3)
	var door=Util.World().get_node(BASEMENT_DOOR)
	var lock=door.get_node("padlock")
	_check(door.is_locked,"original basement door initially locked")
	print("OPENING_PUZZLE_ANSWER_FIXTURE author code [4,3,2,4], original interact wheel and tween only")
	for i in 4:
		for turn in [4,3,2,4][i]:
			lock.interact(i)
			await _delay(0.35)
	if not _check(not door.is_locked,"original combination interaction unlocked basement"): _finish.rpc(false);return
	if not await _door(BASEMENT_DOOR,BASEMENT): _finish.rpc(false);return
	if not await _save(3,"basement entry before original machine choice"): _finish.rpc(false);return
	_action.rpc("gather","washing_machine/StaticBody3D")
	_action("machine","washing_machine/StaticBody3D")
	await _delay(1)
	if not _check(Util.Player().is_reading_messages() and Util.HUD().messages.size()==2,"original washing machine two-page HUD opened"): _finish.rpc(false);return
	for click in 4:
		if Util.HUD().messages.size()<=1:break
		Util.HUD().next_message();await _delay(0.3)
	_check(Util.HUD().messages.size()==1,"original choice page reached by next_message")
	Util.HUD().confirm_choice()
	await _delay(1)
	var key=Util.World().get_node_or_null("PickUps/key8")
	if not _check(key!=null and key.visible and key.process_mode!=Node.PROCESS_MODE_DISABLED,"original machine events revealed enabled garden key"): _finish.rpc(false);return
	await _collect("machine revealed original key")
	_action("pickup","PickUps/key8")
	await _delay(2)
	await _collect("real garden key pickup and original power/NPC events")
	for id in _samples:
		_check("garden_key" in _samples[id].keys,"shared garden key from actual world pickup "+str(id))
		_check(_samples[id].alive,"player survived original key event "+str(id))
	if _failed: _finish.rpc(false);return
	if not await _door(BASEMENT_DOOR,APARTMENT): _finish.rpc(false);return
	if not await _save(4,"returned with actual earned garden key"): _finish.rpc(false);return
	var garden_door := "ViewportContainer/Viewport/NavigationRegion3D/door1"
	_action.rpc("gather",garden_door)
	_action("door",garden_door)
	await _delay(0.6)
	if not _check(not Util.World().get_node(garden_door).is_locked,"original outward garden lock accepted earned key"): _finish.rpc(false);return
	if not await _door(garden_door,GARDEN): _finish.rpc(false);return
	if not await _save(0,"actual first garden entry via earned basement key"): _finish.rpc(false);return
	_finish.rpc(not _failed)

func _resume_transition() -> void:
	_check(not _session()._coop_is_subtitle_scene(get_tree().current_scene),"original main menu is not subtitle presence")
	if "--route-segment=transition-checks" in OS.get_cmdline_user_args():
		for basename in ["transition1", "transition1_hard", "transition2", "transition3", "transition4", "transition_defeated_madness", "transition_defeated_surgeon", "transition_defeated_trio", "loading"]:
			var sample = load("res://scenes/transition/"+basename+".tscn").instantiate()
			_check(_session()._coop_is_subtitle_scene(sample)==(basename!="loading"),"original subtitle presence classification "+basename)
			sample.free()
	if not _check(_saves().load_slot(_resume_slot),"actual entire original parking0 checkpoint accepted"):_finish.rpc(false);return
	if not _check(await _until(func():return _scene()==PARKING0 and not _saves().loading() and not get_tree().paused,180),"whole original parking0 checkpoint restored"):_finish.rpc(false);return
	await _delay(3)
	if not await _door("ViewportContainer/Viewport/Map/door_parking_entrance_first_time","res://scenes/transition/transition2.tscn"):_finish.rpc(false);return
	if not _check(await _until(func():return _scene()==STAIRS and not get_tree().paused,65),"original subtitle duration naturally completes into parking stairs"):_finish.rpc(false);return
	await _delay(3)
	if not await _door("ViewportContainer/Viewport/NavigationRegion3D/room_stairs1/door_b1",B1):_finish.rpc(false);return
	if not await _save(3,"first B1 via actual original subtitle sequence from complete earned route"):_finish.rpc(false);return
	_finish.rpc(not _failed)

func _transition_probe() -> void:
	var current=get_tree().current_scene
	if current==null or _session()==null:return
	var labels: Array=[]
	for node in current.find_children("*","Label",true,false):
		labels.append({"path":str(current.get_path_to(node)),"ratio":node.visible_ratio,"length":node.text.length(),"script":node.get_script().resource_path if node.get_script()!=null else "","mode":node.process_mode,"processing":node.can_process()})
	print("OPENING_TRANSITION_PROBE ",JSON.stringify({"labels":labels,"local_scene":_session()._my_scene,"peers":_session()._peer_scene,"recognized":_session()._coop_is_subtitle_scene(current),"gate":_travel().gate.snapshot(),"block_reason":_travel().transition_block_reason(true,true),"phase":_travel()._phase,"elapsed":Time.get_ticks_msec()-_born}))

func _garden_segment() -> void:
	var garden_door := "ViewportContainer/Viewport/NavigationRegion3D/door1"
	_action.rpc("gather",garden_door)
	_action("door",garden_door)
	await _delay(0.6)
	if not _check(not Util.World().get_node(garden_door).is_locked,"outward garden lock accepted restored earned key"): _finish.rpc(false);return
	if not await _door(garden_door,GARDEN): _finish.rpc(false);return
	if not await _save(0,"first garden entry; rotation slots0-4 only; previous slots archived"): _finish.rpc(false);return
	await _garden_puzzle()

func _garden_puzzle() -> void:
	_action("pickup","Pickups/w_glock")
	_action.rpc_id(multiplayer.get_peers()[0],"pickup","Pickups/ammo_9mm")
	await _delay(3)
	await _collect("original first garden firearm and personal ammunition")
	for id in _samples: _check(int(_samples[id].items.get("weapon_g17",0))==1,"actual original garden firearm once per participant "+str(id))
	_check(int(_samples[1].items.get("ammo_9mm",0))==0 and int(_samples[multiplayer.get_peers()[0]].items.get("ammo_9mm",0))>0,"actual ammunition remains with its original collector")
	if _failed: _finish.rpc(false);return
	_action.rpc("guard_knife","")
	var community_path := "ViewportContainer/Viewport/NavigationRegion3D/garden_floor/DoorCommunityCenterEntrance"
	var community=Util.World().get_node(community_path)
	_check(community.is_locked and community.lock.locked,"community first entrance correctly still requires real security card")
	print("OPENING_PUZZLE_ANSWER_FIXTURE fountain cardinal target from author code, original HUD turns only")
	for spec in [["fountain_komodo_dragon/founntain_komodo_dragon",2],["fountain_tiger/fountain_tiger",1],["founntain_crane/fountain_crane",3],["founntain_tortoise/founntain_tortoise",0]]:
		var fountain=Util.World().get_node(FOUNTAINS+"/"+str(spec[0]))
		var iterations := 0
		while fountain.cardinal != int(spec[1]) and iterations < 4:
			iterations+=1
			_action.rpc("gather",FOUNTAINS+"/"+str(spec[0])+"/StaticBody3D")
			_action("machine",FOUNTAINS+"/"+str(spec[0])+"/StaticBody3D")
			await _delay(0.3)
			for click in 5:
				if Util.HUD().messages.size()<=1:break
				Util.HUD().next_message();await _delay(0.15)
			Util.HUD().confirm_choice()
			await _delay(1.2)
			print("OPENING_FOUNTAIN_ORIGINAL_TURN ",spec[0]," cardinal=",fountain.cardinal)
		if not _check(fountain.cardinal==int(spec[1]),"author fountain reaches target "+str(spec[0])): _finish.rpc(false);return
	await _delay(2)
	await _collect("original fountain puzzle solved")
	for id in _samples:
		_check(_samples[id].fountains_solved,"both original fountain controllers solved "+str(id))
		_check(float(_samples[id].fence_y)<-1.9,"both key fences lowered by original sequence "+str(id))
	if _failed: _finish.rpc(false);return
	_action.rpc("close_messages","")
	await _delay(0.5)
	_action.rpc("gather",FOUNTAINS+"/founntain5/fountain2/key1")
	_action("pickup",FOUNTAINS+"/founntain5/fountain2/key1")
	await _delay(2)
	await _collect("original parking entrance key earned")
	for id in _samples: _check("parking_entrance_key" in _samples[id].keys,"earned original parking key shared "+str(id))
	if _failed: _finish.rpc(false);return
	if not await _save(1,"garden fountain solved and original parking key claimed"): _finish.rpc(false);return
	await _parking_gate()

func _parking_gate() -> void:
	var entrance := "ViewportContainer/Viewport/NavigationRegion3D/Map/doubledoor1"
	_action.rpc("gather",entrance);_action("door",entrance);await _delay(0.6)
	if not _check(not Util.World().get_node(entrance).is_locked,"original parking door accepts earned fountain key"): _finish.rpc(false);return
	if not await _door(entrance,PARKING0): _finish.rpc(false);return
	if not await _save(2,"actual parking0 before original first-time transition"): _finish.rpc(false);return
	if not await _door("ViewportContainer/Viewport/Map/door_parking_entrance_first_time","res://scenes/transition/transition2.tscn"): _finish.rpc(false);return
	if not _check(await _until(func(): return _scene()==STAIRS and not get_tree().paused,180),"original transition2 natural duration reaches parking stairs"): _finish.rpc(false);return
	await _delay(3)
	if not await _door("ViewportContainer/Viewport/NavigationRegion3D/room_stairs1/door_b1",B1): _finish.rpc(false);return
	if not await _save(3,"real first B1 from opening continuous route"): _finish.rpc(false);return
	_finish.rpc(not _failed)

func _door(path: String, destination: String) -> bool:
	_action.rpc("gather", path)
	await _delay(0.4)
	await _collect("both supported before original door "+path)
	if _failed:return false
	_action("door",path)
	if not _check(await _until(func(): return _travel()._phase == "voting", 8), "original door requested party travel "+path): return false
	_action.rpc("f6", "")
	if not _check(await _await_scene_ready(destination), "host arrived through real door "+destination): return false
	await _delay(3)
	await _collect("door arrival "+path)
	for id in _samples:
		if not _check(_samples[id].scene == destination and not _samples[id].paused, "peer arrived and released "+str(id)): return false
	return true

func _save(slot: int, reason: String) -> bool:
	if _failed:return false
	var result: Array = []
	_saves().save(slot, func(header,error): result.assign([header,error]))
	await _until(func(): return not result.is_empty(), 30)
	var ok := not result.is_empty() and str(result[1]).is_empty()
	_check(ok, "common checkpoint slot="+str(slot)+" reason="+reason+" result="+str(result))
	if ok:
		var body: Dictionary = _saves()._read_body(slot)
		_check(body.players.size()==2, "checkpoint contains exactly both canonical player states")
		print("OPENING_CHECKPOINT slot=",slot," snapshot=",body.get("snapshot_id")," players=",body.players.keys())
	return ok

@rpc("authority", "call_local", "reliable")
func _action(kind: String,path: String) -> void:
	var p=Util.Player()
	var node=Util.World().get_node_or_null(NodePath(path)) if not path.is_empty() else null
	if kind in ["gather","door","pickup","machine"] and (p==null or node==null):
		print("OPENING_ACTION_MISSING ",kind," ",path);return
	if kind=="gather":
		var can_circle: bool = not node is DoorTeleport or (not node.is_locked and not node.is_blocked)
		_floor_place(node,can_circle)
	elif kind=="pickup":
		if not _floor_place(node,true):return
		# Our floor placement can move farther than the host's pickup radius in one
		# frame. Let the actual position packet arrive before the interaction RPC.
		if not multiplayer.is_server() and get_node("/root/MPSession/CampaignItems").eligible_pickup(node):
			await _delay(.45)
			if not is_instance_valid(node): return
		print("OPENING_ORIGINAL_PICKUP ",path," visible=",node.visible," process=",node.process_mode)
		node.interact()
	elif kind=="door":
		print("OPENING_ORIGINAL_DOOR ",path," locked=",node.is_locked," blocked=",node.is_blocked," destination=",node.destination_scene)
		node.interact()
	elif kind=="machine":
		print("OPENING_ORIGINAL_INTERACT ",path," process=",node.process_mode)
		node.interact()
	elif kind=="close_messages":
		for click in 8:
			if not p.is_reading_messages():break
			Util.HUD().next_message();await _delay(0.15)
	elif kind=="f6":
		var event:=InputEventKey.new();event.keycode=KEY_F6;event.pressed=true
		Input.parse_input_event(event)
		await _delay(0.08)
		event=InputEventKey.new();event.keycode=KEY_F6;event.pressed=false
		Input.parse_input_event(event)
	elif kind=="guard_knife":
		for item in p.inventory_data.item_datas.values():
			if item.unique_name=="weapon_knife":
				p.equip_weapon(1,item,true)
				_defense_enabled=true
				print("OPENING_DEFENSE_FIXTURE real earned knife equipped; real Input fire1 only")
				break

func _defend() -> void:
	var p=Util.Player()
	if not _defense_enabled or p==null or Util.World()==null or get_tree().paused or not p.alive() or p.is_frozen() or p.is_reading_messages():
		Input.action_release("fire1")
		return
	var closest: Node3D=null
	var distance := 2.1
	for node in get_tree().get_nodes_in_group("Persist"):
		if not node is NPCBase or not Util.World().is_ancestor_of(node) or not node.alive() or not node.can_process():continue
		var d: float=p.global_position.distance_to(node.global_position)
		if d<distance:closest=node;distance=d
	if closest==null:
		Input.action_release("fire1")
		_defense_target=""
		return
	var target: Vector3=closest.head_hitbox.global_position if is_instance_valid(closest.head_hitbox) else closest.global_position+Vector3.UP
	var direction: Vector3=target-p.cam.global_position
	p.eye.global_rotation.y=atan2(-direction.x,-direction.z)
	p.cam.rotation.x=atan2(direction.y,Vector2(direction.x,direction.z).length())
	if _defense_target!=str(closest.get_path()):
		_defense_target=str(closest.get_path())
		print("OPENING_DEFENSE_REAL_INPUT target=",_defense_target," distance=",distance)
	Input.action_press("fire1")

func _floor_place(node: Node3D, radial: bool) -> bool:
	var p=Util.Player()
	if p==null or not p.alive():return _check(false,"navigation fixture requires live original player")
	var anchor: Vector3=node.global_position
	var forward: Vector3=Util.get_forward(node);forward.y=0
	if forward.length_squared()<0.1:forward=Vector3.FORWARD
	forward=forward.normalized()
	if node is DoorTeleport and (p.global_position-anchor).dot(forward)<0:forward=-forward
	var directions: Array[Vector3]=[forward]
	if radial:
		for angle in ([-60,-30,30,60] if node is DoorTeleport else [45,90,135,180,225,270,315]):directions.append(forward.rotated(Vector3.UP,deg_to_rad(float(angle))))
	var space=p.get_world_3d().direct_space_state
	for direction in directions:
		var side=Vector3(direction.z,0,-direction.x)
		for distance in [1.3,1.8,2.4,0.9]:
			var at: Vector3=anchor+direction*float(distance)+side*(-0.4 if multiplayer.is_server() else 0.4)
			var ray=PhysicsRayQueryParameters3D.create(at+Vector3.UP*0.9,at-Vector3.UP*3.2,32771)
			ray.exclude=[p.get_rid()]
			var hit: Dictionary=space.intersect_ray(ray)
			if hit.is_empty() or hit.normal.y<0.7:continue
			var position: Vector3=hit.position+Vector3.UP*0.035
			var supported:=true
			for offset in [Vector3(.35,0,0),Vector3(-.35,0,0),Vector3(0,0,.35),Vector3(0,0,-.35)]:
				ray.from=position+offset+Vector3.UP*.2;ray.to=position+offset-Vector3.UP*.3
				var support: Dictionary=space.intersect_ray(ray)
				if support.is_empty() or support.normal.y<.7 or absf(support.position.y-hit.position.y)>.15:supported=false;break
			if not supported:continue
			var shape=PhysicsShapeQueryParameters3D.new()
			shape.shape=p.collision_standing.shape
			shape.transform=p.collision_standing.global_transform
			shape.transform.origin+=position-p.global_position
			shape.collision_mask=32771;shape.exclude=[p.get_rid()];shape.margin=.001
			if not space.intersect_shape(shape,1).is_empty():continue
			p.global_position=position;p.velocity=Vector3.ZERO
			print("OPENING_SUPPORTED_NAVIGATION_FIXTURE ",node.get_path()," position=",position," floor=",hit.collider.get_path()," radial=",radial)
			return true
	return _check(false,"no supported capsule-safe original floor near "+str(node.get_path()))

@rpc("authority", "call_local", "reliable")
func _stand(position: Vector3) -> void:
	Util.Player().global_position=position+Vector3(0.6 if multiplayer.is_server() else -0.6,0,0)
	Util.Player().velocity=Vector3.ZERO
	print("OPENING_NAVIGATION_FIXTURE validated tutorial entrance checkpoint=",Util.Player().global_position)

func _collect(label: String) -> void:
	_sample_id+=1;_samples.clear()
	_sample.rpc(_sample_id,label)
	await _until(func(): return _samples.size()==2, 8)
	_check(_samples.size()==2,"both participant samples "+label)
	for data in _samples.values():
		if data.get("fixture_failed",false):_check(false,"remote navigation or interaction fixture failed "+label)

@rpc("authority", "call_local", "reliable")
func _sample(id: int,label: String) -> void:
	var p=Util.Player()
	var data: Dictionary={"scene":_scene(),"paused":get_tree().paused,"items":{},"keys":[],"position":Vector3.ZERO,"fixture_failed":_failed}
	if p!=null:
		data.position=p.global_position
		data.frozen=p.is_frozen();data.reading=p.is_reading_messages();data.alive=p.alive()
		for item in p.inventory_data.item_datas.values():
			data.items[item.unique_name]=int(data.items.get(item.unique_name,0))+int(item.quantity)
		for item in p.inventory_data.keychain_item_datas: data.keys.append(item.unique_name)
		data.ledger=_session().get_node("SharedItems").serialize_ledger()
		var shared=_session().get_node("SharedItems")
		data.receipts=shared.export_player_receipts()
		data.delivery_token=shared._token
		data.ready_nonce=shared._ready_nonce if "_ready_nonce" in shared else ""
		data.delivery_context=shared._delivery_context() if shared.has_method("_delivery_context") else ""
		data.health=p.get_health()
		if _scene()==BASEMENT:
			var key=Util.World().get_node_or_null("PickUps/key8")
			data.garden_key_world={"exists":key!=null,"visible":key.visible if key!=null else false,"process":key.process_mode if key!=null else -1}
			var npcs=Util.World().get_node_or_null("ViewportContainer/Viewport/NPCS")
			data.basement_npcs={"process":npcs.process_mode if npcs!=null else -1,"visible":npcs.visible if npcs!=null else false}
		if _scene()==GARDEN:
			var fountains=Util.World().get_node(FOUNTAINS)
			data.fountains_solved=fountains._solved
			data.fence_y=fountains.fountain_key_fences.position.y
			data.cardinals=[fountains.fountain_dragon.cardinal,fountains.fountain_tiger.cardinal,fountains.fountain_crane.cardinal,fountains.fountain_tortoise.cardinal]
	print("OPENING_SAMPLE ",label," ",JSON.stringify(data))
	if multiplayer.is_server(): _samples[1]=data
	else: _sample_result.rpc_id(1,id,data)

@rpc("any_peer", "call_remote", "reliable")
func _sample_result(id: int,data: Dictionary) -> void:
	if multiplayer.is_server() and id==_sample_id: _samples[multiplayer.get_remote_sender_id()]=data

@rpc("authority", "call_local", "reliable")
func _finish(ok: bool) -> void:
	if _finished:return
	_finished=true
	print("OPENING_ROUTE_SEGMENT_", "PASS" if ok else "FAIL")
	await _delay(1)
	get_tree().quit(0 if ok else 2)
