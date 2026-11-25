extends "res://scripts/coop/camera_opening_driver.gd"
## PRIVATE protocol fixtures only. No product flags, AI, HP or escrow writes.
const MAP := "res://scenes/garden/garden1.scn"
const WELLS := ["WellInteract1", "WellInteract2"]
var _enabled := false
var _guest := 0
var _serial := 0
var _answers := {}
var _rows := {}
var _trace: Array = []
var _signature := ""
var _last_world: Node

func _ready() -> void:
	super()
	_enabled = "--rope-case=two-wells" in OS.get_cmdline_user_args()
	if not _enabled: set_process(false)

func _defend() -> void: pass

func _process(_delta: float) -> void:
	if not _enabled or _finished: return
	if Time.get_ticks_msec()-_born > 420000:
		print("ROPE_TEST_TIMEOUT"); _finished = true; get_tree().quit(3); return
	if not _started and _session()!=null and _session().is_online() and multiplayer.is_server() and Util.is_in_main_menu():
		if multiplayer.get_peers().size()==1 and _saves()._peer_ids.size()==1 and not _session().get_node("CampaignAdmission").connection_pending():
			_started = true; _run_rope.call_deferred()
	var world = Util.World()
	if world==null or world.scene_file_path!=MAP or Util.Player()==null: return
	for path in WELLS:
		var well = world.get_node_or_null(path)
		if well==null or not well.is_node_ready() or well.get_script().resource_path!="res://scripts/mp/world/rope_access_descent_mp.gd" or well._consumption==null: return
	if not is_instance_valid(_last_world) or _last_world!=world:
		_last_world=world; _trace.clear(); _signature=""
	var row := _rope_state()
	var signature := str([row.ropes,row.wells,row.reading,row.frozen,row.alive,row.services])
	if signature!=_signature:
		_signature=signature; _trace.append(row); print("ROPE_TRACE ",JSON.stringify(row))

func _rope_count() -> int:
	var count := 0
	for item in Util.Player().inventory_data.item_datas.values():
		if item.unique_name=="tool_rope": count+=int(item.quantity)
	return count

func _rope_state() -> Dictionary:
	var p = Util.Player()
	var wells: Array = []
	var services: Array = []
	for path in WELLS:
		var well = Util.World().get_node(path); var service = well._consumption
		wells.append({"equipped":well._equipped_rope,"visible":well.rope.visible,"receipts":well._coop_receipts.duplicate(true)})
		services.append({"name":str(service.name),"generation":service._generation,"busy":service.is_busy(),"recovery":service.requires_checkpoint(),"held":service._held.size(),"ticket":service._ticket,"phase":str(service._tx.get("phase",""))})
	return {"ms":Time.get_ticks_msec(),"peer":multiplayer.get_unique_id(),"scene":_scene(),"alive":p.alive(),"health":p.get_health(),"position":p.global_position,"ropes":_rope_count(),"wells":wells,"services":services,"reading":p.is_reading_messages(),"frozen":p.is_frozen(),"hud":Util.HUD().simple_message.text,"choice":Util.HUD()._message_choice_idx}

func _services_ready() -> bool:
	if Util.World()==null or Util.World().scene_file_path!=MAP: return false
	for path in WELLS:
		var well = Util.World().get_node_or_null(path)
		if well==null or not well.has_method("mp_syncs_itself") or well._consumption==null: return false
		var service = well._consumption
		if service._generation=="" or not service._ready_peers.has(_guest) or service.is_busy(): return false
	return true

func _run_rope() -> void:
	print("ROPE_SCOPE ISOLATED_PROTOCOL_ITEM_POSITION_FIXTURE no_natural_route_or_item_acquisition_claim=true no_HP_AI_terminal_mutation=true original_interact_HUD_teleport=true")
	_guest=multiplayer.get_peers()[0]
	if not _check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL),"rope real tutorial bootstrap accepted"): _finish.rpc(false); return
	if not _check(await _await_scene_ready(TUTORIAL),"rope original tutorial loaded"): _finish.rpc(false); return
	if not _check(await _until(func():return not get_node("/root/CoopBootstrap")._need_initial_checkpoint and not _saves().saving(),80),"rope actual initial whole checkpoint completed"): _finish.rpc(false); return
	_rope_entry.rpc()
	if not _check(await _await_scene_ready(MAP) and await _until(_services_ready,20),"both original wells and escrow cohort ready"): _finish.rpc(false); return
	await _rope_sample("before_fixture")
	if _failed: _finish.rpc(false); return
	if not await _rope_command(_guest,"items",0): _finish.rpc(false); return
	await _rope_sample("two_original_ropes")
	_budget([false,false],0,2)
	if _failed or not await _rope_save(0,"two declared ordinary ropes, no installed well"): _finish.rpc(false); return
	# Host has no rope: requester and real donor must remain distinct.
	if not await _install_well(1,0): _finish.rpc(false); return
	await _rope_sample("first_installed")
	_budget([true,false],0,1)
	for row in _rows.values():
		var receipts: Dictionary = row.wells[0].receipts
		_check(receipts.size()==1 and str(receipts.values()[0].donor)==str(_saves().player_id_for_peer(_guest)),"one remote guest donor receipt, well1 peer="+str(row.peer))
	if _failed or not await _rope_save(1,"only well1 installed and one real guest rope remains"): _finish.rpc(false); return
	if not await _rope_reload(1,"partial_restore"): _finish.rpc(false); return
	_budget([true,false],0,1)
	# Original personal No choice must neither move the reader nor spend again.
	if _failed or not await _personal_choice(_guest,0,false): _finish.rpc(false); return
	if not await _install_well(_guest,1): _finish.rpc(false); return
	await _rope_sample("both_installed")
	_budget([true,true],0,0)
	if _failed or not await _rope_save(2,"two shared installations, exactly two total ropes consumed"): _finish.rpc(false); return
	if not await _rope_reload(2,"complete_restore"): _finish.rpc(false); return
	_budget([true,true],0,0)
	# Exercise each author's original personal descent and ascent, one reader.
	if _failed or not await _personal_choice(_guest,0,true): _finish.rpc(false); return
	if not await _personal_choice(1,1,true): _finish.rpc(false); return
	await _rope_sample("personal_travel_complete")
	_budget([true,true],0,0)
	_finish.rpc(not _failed)

@rpc("authority","call_local","reliable")
func _rope_entry() -> void:
	print("ROPE_DECLARED_SCENE_FIXTURE tutorial initial checkpoint -> ",MAP," no_campaign_edge_claim=true")
	Util.change_to_scene(MAP,"",true)

func _budget(installed: Array,host_count: int,guest_count: int) -> void:
	if not _check(_rows.has(1) and _rows.has(_guest),"both rope budget observations exist"): return
	_check(_rows[1].ropes==host_count and _rows[_guest].ropes==guest_count,"actual ordinary inventory counts host="+str(host_count)+" guest="+str(guest_count))
	for row in _rows.values():
		for index in range(2):
			_check(row.wells[index].equipped==installed[index] and row.wells[index].visible==installed[index] and row.wells[index].receipts.size()==(1 if installed[index] else 0),"shared well pose and unique receipt peer="+str(row.peer)+" well="+str(index+1))
			_check(not row.services[index].busy and not row.services[index].recovery and row.services[index].held==0,"escrow settled peer="+str(row.peer)+" well="+str(index+1))

func _install_well(peer: int,index: int) -> bool:
	if not await _near_well(peer,index): return false
	if not await _rope_command(peer,"interact",index): return false
	if not _check(await _until(func():return Util.World().get_node(WELLS[index])._equipped_rope and not Util.World().get_node(WELLS[index])._consumption.is_busy(),15),"original rope commit settled well="+str(index+1)): return false
	await _rope_sample("tie_message_"+str(index+1))
	if _failed: return false
	_check(_rows[peer].reading and not _rows[_guest if peer==1 else 1].reading,"only requesting player receives author's tied message")
	return not _failed and await _rope_command(peer,"close_tied",index)

func _personal_choice(peer: int,index: int,descend: bool) -> bool:
	if not await _near_well(peer,index): return false
	await _rope_sample("before_personal_"+str(index+1)+"_"+str(descend))
	if _failed: return false
	var other: int = _guest if peer==1 else 1
	var other_position: Vector3 = _rows[other].position
	var actor_position: Vector3 = _rows[peer].position
	if not await _rope_command(peer,"interact",index): return false
	await _rope_sample("personal_prompt_"+str(index+1))
	if _failed: return false
	_check(_rows[peer].reading and not _rows[other].reading,"original descent choice stays personal")
	if _failed or not await _rope_command(peer,"yes" if descend else "no",index): return false
	await _rope_sample("personal_outcome_"+str(index+1)+"_"+str(descend))
	if _failed: return false
	_check(_rows[other].position.distance_to(other_position)<.75 and not _rows[other].reading and not _rows[other].frozen,"other player remains free at previous position")
	if not descend:
		_check(_rows[peer].position.distance_to(actor_position)<.75,"original No cancels without personal teleport")
		_budget([true,false],0,1)
	else:
		var destination: Vector3 = Util.World().get_node(WELLS[index]+"/TeleportBottom").global_position
		_check(_rows[peer].position.distance_to(destination)<1.5,"original EventTeleportBottom moved only consenting player")
		if not _failed and not await _rope_command(peer,"climb_up",index): return false
	return not _failed

func _near_well(peer: int,index: int) -> bool:
	if not await _rope_command(peer,"approach",index): return false
	return _check(await _until(func():return Util.World().get_node(WELLS[index])._consumption._near(peer),8),"host observed real actor within well authorization range")

func _rope_save(slot: int,reason: String) -> bool:
	if not _check(await _until(func():return _session().get_node("SharedItems").ready_for_checkpoint(),20),"rope full-save inventory handshake ready"): return false
	return await _save(slot,reason)

func _rope_reload(slot: int,label: String) -> bool:
	var before: Dictionary = _rows.duplicate(true)
	if not _check(_saves().load_slot(slot),"rope complete checkpoint accepted "+label): return false
	if not _check(await _await_scene_ready(MAP) and await _until(_services_ready,20),"rope full world/inventory restore ready "+label): return false
	await _delay(1); await _rope_sample(label)
	if _failed: return false
	for peer in _rows:
		var row: Dictionary = _rows[peer]
		_check(not row.reading and not row.frozen,"restore does not replay tied message or descent")
		_check(row.ropes==before[peer].ropes and _same_wells(row.wells,before[peer].wells),"whole restore preserves exact well receipts and real inventory peer="+str(peer))
	return not _failed

func _same_wells(actual: Array,expected: Array) -> bool:
	if actual.size()!=2 or expected.size()!=2: return false
	for index in range(2):
		if actual[index].equipped!=expected[index].equipped or actual[index].visible!=expected[index].visible: return false
		var left: Dictionary=actual[index].receipts
		var right: Dictionary=expected[index].receipts
		if left.size()!=right.size(): return false
		for token in right:
			if not left.has(token) or not left[token] is Dictionary or not right[token] is Dictionary: return false
			if left[token].size()!=2 or right[token].size()!=2: return false
			if left[token].get("donor")!=right[token].get("donor") or not left[token].get("donor") is String: return false
			var a=left[token].get("count"); var b=right[token].get("count")
			# JSON turns saved integers into floats. Observe numeric meaning only;
			# do not mutate receipts or accept strings, fractions, NaN or other counts.
			if not (a is int or a is float) or not (b is int or b is float): return false
			if not is_finite(float(a)) or not is_finite(float(b)) or float(a)!=1.0 or float(b)!=1.0: return false
	return true

func _rope_command(peer: int,command: String,index: int) -> bool:
	_serial+=1; var serial:=_serial
	if peer==1: _rope_command_local(serial,command,index)
	else: _rope_command_local.rpc_id(peer,serial,command,index)
	if not _check(await _until(func():return _answers.has(serial),20),"rope private command returned "+command): return false
	return _check(bool(_answers[serial]),"rope original/declared operation "+command+" well="+str(index+1))

@rpc("authority","call_remote","reliable")
func _rope_command_local(serial: int,command: String,index: int) -> void:
	var ok:=false
	var p=Util.Player(); var well=Util.World().get_node(WELLS[index]); var hud=Util.HUD()
	match command:
		"items":
			ok=_rope_count()==0
			for item_index in range(2):
				if not ok: break
				var item=load("res://resources/items/tool_rope.tres").duplicate(true)
				ok=p.inventory_data.pick_up_item_data(item) and _rope_count()==item_index+1
				print("ROPE_DECLARED_ITEM_FIXTURE resource=res://resources/items/tool_rope.tres category=",item.item_category," distinct_instance=",item.get_instance_id()," total=",_rope_count()," natural_pickup_claim=false")
		"approach": ok=await _place_at_well(well)
		"interact":
			ok=p.alive() and not p.is_frozen() and not p.is_reading_messages() and well.can_process() and Util.World().is_ancestor_of(p) and p.global_position.distance_to(well.global_position)<2.15
			if ok:
				print("ROPE_ORIGINAL_API_FIXTURE method=RopeAccessDescent.interact well=",WELLS[index]," equipped=",well._equipped_rope," distance=",p.global_position.distance_to(well.global_position)," no_aim_claim=true blocked=",well._consumption._blocked())
				well.interact(); await _delay(.3)
		"close_tied":
			ok=p.is_reading_messages() and not hud._use_choice
			if ok:
				for step in range(6):
					if not p.is_reading_messages(): break
					hud.next_message(); await _delay(.15)
				ok=not p.is_reading_messages()
		"yes", "no":
			ok=await _choose_original(well.teleport_down,command=="yes")
			if ok:
				await _delay(.8)
				ok=p.alive() and not p.is_reading_messages() and not p.is_frozen()
		"climb_up":
			var bottom=well.get_node("StaticBody3D")
			ok=p.alive() and not p.is_frozen() and not p.is_reading_messages() and p.global_position.distance_to(bottom.global_position)<2.15
			if ok:
				print("ROPE_ORIGINAL_API_FIXTURE method=TriggerInteract.interact bottom=",bottom.get_path()," no_position_fixture_for_return=true")
				bottom.interact(); await _delay(.2)
				ok=await _choose_original(well.get_node("EventTeleportTop"),true)
				if ok:
					ok=await _until(func():return not p.is_frozen() and p.global_position.distance_to(well.get_node("TeleportTop").global_position)<1.5,5)
	print("ROPE_OPERATION_RESULT ",command," ok=",ok," state=",JSON.stringify(_rope_state()))
	if multiplayer.is_server(): _answers[serial]=ok
	else: _rope_answer.rpc_id(1,serial,ok)

func _choose_original(event: Event,yes: bool) -> bool:
	var hud=Util.HUD()
	if not await _until(func():return Util.Player().is_reading_messages() and hud._use_choice and hud._choice_events.has(event),5): return false
	var desired:=0 if yes else 1
	for step in range(4):
		if hud._message_choice_idx==desired: break
		hud.next_choice(true); await _delay(.1)
	if hud._message_choice_idx!=desired: return false
	print("ROPE_ORIGINAL_HUD_CHOICE index=",desired," translated_label=",hud.message_choices_text[desired].text," event=",event.get_path()," no_direct_event_activation=true")
	hud.confirm_choice()
	return true

@rpc("any_peer","call_remote","reliable")
func _rope_answer(serial: int,ok: bool) -> void:
	if multiplayer.is_server(): _answers[serial]=ok

func _place_at_well(well: Node3D) -> bool:
	var p=Util.Player()
	if not p.alive() or p.is_frozen() or p.is_reading_messages(): return false
	for distance in [1.25,1.6,1.9]:
		for angle in [0,45,90,135,180,225,270,315]:
			var point: Vector3=well.global_position+Vector3.FORWARD.rotated(Vector3.UP,deg_to_rad(float(angle)))*distance
			var ray=PhysicsRayQueryParameters3D.create(point+Vector3.UP*1.5,point-Vector3.UP*3,32771); ray.exclude=[p.get_rid()]
			var hit=p.get_world_3d().direct_space_state.intersect_ray(ray)
			if hit.is_empty() or hit.normal.y<.65: continue
			point.y=hit.position.y+.04
			if point.distance_to(well.global_position)>=2.1: continue
			var shape=PhysicsShapeQueryParameters3D.new(); shape.shape=p.collision_standing.shape; shape.transform=p.collision_standing.global_transform
			shape.transform.origin+=point-p.global_position; shape.collision_mask=32771; shape.exclude=[p.get_rid()]; shape.margin=.001
			if not p.get_world_3d().direct_space_state.intersect_shape(shape,8).is_empty(): continue
			print("ROPE_DECLARED_POSITION_FIXTURE anchor=",well.get_path()," from=",p.global_position," to=",point," floor_and_capsule_checked=true no_route_claim=true")
			p.global_position=point; p.velocity=Vector3.ZERO
			await get_tree().physics_frame; await get_tree().physics_frame
			return true
	return false

func _rope_sample(label: String) -> void:
	_serial+=1; _rows.clear(); _rope_sample_local.rpc(_serial,label)
	_check(await _until(func():return _rows.size()==2,6),"both rope observations "+label)
	for row in _rows.values(): _check(row.alive,"original player survived rope observation peer="+str(row.peer))

@rpc("authority","call_local","reliable")
func _rope_sample_local(serial: int,label: String) -> void:
	var row:=_rope_state()
	var file=FileAccess.open("user://ROPE_"+label+".json",FileAccess.WRITE)
	file.store_string(JSON.stringify({"state":row,"trace":_trace,"scope":"ISOLATED_PROTOCOL_ITEM_POSITION_FIXTURE"},"  "))
	if multiplayer.is_server(): _rows[1]=row
	else: _rope_sample_reply.rpc_id(1,serial,row)
	if DisplayServer.get_name()!="headless":
		await RenderingServer.frame_post_draw
		if Util.Player()!=null: Util.Player().get_viewport().get_texture().get_image().save_png("user://ROPE_"+label+".png")

@rpc("any_peer","call_remote","reliable")
func _rope_sample_reply(serial: int,row: Dictionary) -> void:
	if multiplayer.is_server() and serial==_serial: _rows[multiplayer.get_remote_sender_id()]=row
