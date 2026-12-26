extends "res://scripts/coop/battery_recovery_driver.gd"
## Private continuation from the original two tutorial profiles.
const NAV = "ViewportContainer/Viewport/NavigationRegion3D/"
const B3 = "res://scenes/parking_lot/parking_lot3.scn"
const LAPTOP_PATH = "ViewportContainer/Viewport/Map/laptop1"
const B2 = "res://scenes/parking_lot/parking_lot2.scn"
const CENTRE = "res://scenes/community_center/community_center1.tscn"
const DREAM = "res://scenes/community_center/community_center1_alt.scn"
const SEWER = "res://scenes/sewer/"
var segment = "tutorial"
var checkpoint_number = 0
var opening_step = ""
var vision_reports = {}
var guard
@onready var reach = get_node("/root/VenueStoryFixture")

func _ready() -> void:
	super()
	_enabled = true
	set_process(true)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--early-start="): segment=arg.get_slice("=",1)
		if arg.begins_with("--early-slot="): _resume_slot=int(arg.get_slice("=",1))
	if "--early-guard" in OS.get_cmdline_user_args():
		guard=preload("res://scripts/coop/qualified_endings_case.gd").new()
		guard.name="PursuerGuard"
		add_child(guard)
		guard.set_process(false)
		guard.set_physics_process(false)

func _physics_process(delta: float) -> void:
	if guard!=null and _started and not _finished and _guest>0 and multiplayer.has_multiplayer_peer() and multiplayer.is_server() and is_instance_valid(Util.Player()) and _scene()!=B3 and not Util.Player().in_focus() and Util.Player().has_item("weapon_g17") and not get_tree().paused:
		guard.guest=_guest
		guard.guard_pursuers(delta)

@rpc("authority","call_local","reliable")
func _restore_health() -> void:
	var p=Util.Player()
	if p!=null and p.alive():
		print("EARLY_HEALTH_BRANCH ",p.get_health()," -> ",p.MAX_HEALTH)
		p.set_health(p.MAX_HEALTH)

var _jester_checked := {}

func _check_jester(session: Node) -> void:
	var world=Util.World()
	if not is_instance_valid(world) or _jester_checked.has(world.get_instance_id()): return
	var epoch: int=session._jester_epoch()
	if epoch<=0: return
	for npc in get_tree().get_nodes_in_group(&"coop_masked_jesters"):
		if not world.is_ancestor_of(npc) or not npc._reports.has(_guest): continue
		var path=world.get_path_to(npc)
		var scene=world.scene_file_path
		if session._current_jester(_guest,scene,epoch,path)!=npc: return
		if session._current_jester(_guest,scene,epoch+1,path)!=null: return
		if session._current_jester(_guest,"old",epoch,path)!=null: return
		_jester_checked[world.get_instance_id()]=true
		print("EARLY_JESTER_REMOTE_REPORT stale_rejected ",scene)

func _process(delta: float) -> void:
	if _finished: return
	var session=_session()
	if _started and _guest>0 and session!=null and session.is_online() and multiplayer.is_server(): _check_jester(session)
	if session!=null and session.is_online() and multiplayer.is_server() and not _started and not _expect_disconnect:
		if multiplayer.get_peers().size()==1 and _saves()._peer_ids.size()==1 and Util.is_in_main_menu() and not session.get_node("CampaignAdmission").connection_pending():
			_started=true
			_begin.call_deferred()
		return
	if _started or _expect_disconnect or (session!=null and session.is_online() and not multiplayer.is_server()):
		super(delta)

@rpc("authority","call_local","reliable")
func _setup_readers() -> void:
	reach.players=2

func _begin() -> void:
	_guest=multiplayer.get_peers()[0]
	_setup_readers.rpc()
	await _until(func():return not _saves()._travel_busy(true) and _saves().player_id_for_peer(_guest)!="",12)
	if segment=="fresh":
		var bootstrap=get_node("/root/CoopBootstrap")
		if Util.IsGameBuildDemo() or not bootstrap.start_campaign() or not await _await_scene_ready(TUTORIAL,130):
			_finish.rpc(false)
			return
		if not await _until(func():return not bootstrap._need_initial_checkpoint and not _saves().saving(),50):
			_finish.rpc(false)
			return
		opening_step="tutorial"
		await _run()
		return
	var body=_saves()._read_body(_resume_slot)
	print("EARLY_LOAD_CHECK slot=",_resume_slot," valid=",not body.is_empty()," busy=",_saves()._travel_busy(true)," peer=",_saves().player_id_for_peer(_guest)," version=",FS.get_version_tag())
	if body.is_empty() or not _saves().load_slot(_resume_slot) or not await _await_scene_ready(body.scene,90):
		_finish.rpc(false)
		return
	print("EARLY_LOADED ",segment," ",body.scene," ",body.players.keys())
	await _delay(1)
	match segment:
		"tutorial":
			if _scene()!=TUTORIAL: _finish.rpc(false); return
			await _collect("earned tutorial gear from original checkpoint")
			for row in _samples.values():
				_check(row.items.get("utility_flashlight",0)==1 and row.items.get("weapon_knife",0)==1,"original tutorial equipment and identities restored")
			if not await _door("door_exit",ROOM): _finish.rpc(false); return
			await _delay(12)
			await _collect("room after tutorial")
			for row in _samples.values():
				_check(not row.items.has("weapon_knife") and not row.items.has("utility_flashlight"),"original tutorial gear retired")
			if not await _save(1,"room") or not await _door("ViewportContainer/Viewport/Door_Chained",APARTMENT) or not await _save(2,"apartment"):
				_finish.rpc(false); return
			await _apartment_start()
		"apartment": await _apartment_start()
		"parking_gate":
			opening_step="garden"
			_restore_health.rpc()
			await _delay(.5)
			await _parking_gate()
		"garden":
			opening_step="garden"
			await _garden_puzzle()
		"parking": _finish.rpc(await _before_battery())
		"entrance":
			_restore_health.rpc()
			await _delay(.4)
			if not await _save(0,"parking_entrance_full_health"): _finish.rpc(false);return
			if not await _door("ViewportContainer/Viewport/Map/door_parking_entrance_first_time","res://scenes/transition/transition2.tscn") or not await _await_scene_ready(STAIRS,80):
				_finish.rpc(false);return
			if not await _door(NAV+"room_stairs1/door_b1",B1) or not await _save(3,"parking_b1"): _finish.rpc(false);return
			_finish.rpc(await _before_battery())
		"refund": _finish.rpc(await _disconnect_debit())
		"power": _finish.rpc(await _powered_route())
		"warehouse": _finish.rpc(await _remaining_batteries())
		"lastcell": _finish.rpc(await _last_battery())
		"lift": _finish.rpc(await _use_elevator())
		"community": _finish.rpc(await _community_route())
		"dream": _finish.rpc(await _dream_return())
		"post": _finish.rpc(await _return_b2())
		"boss": _finish.rpc(await _earn_charger())
		"charger": _finish.rpc(await _bring_charger())
		"computer": _finish.rpc(await _mirror())
		"key": _finish.rpc(await _use_helix())
		"vision": _finish.rpc(await _finish_vision())
		"corridor": _finish.rpc(await _through_lower_b())
		"north": _finish.rpc(await _north_corridor())
		"connector": _finish.rpc(await _connector())
		"heart": _finish.rpc(await _b2_heart())
		"sewer": _finish.rpc(await _sewer_route())
		_: _finish.rpc(false)

func _apartment_start() -> void:
	var torch=Util.World().get_node_or_null("PickUps/flashlight")
	if torch!=null and torch.is_visible_in_tree():
		_action("pickup","PickUps/flashlight")
		await _delay(1)
		await _collect("campaign flashlight")
		for row in _samples.values(): _check(row.items.get("utility_flashlight",0)==1,"persistent campaign flashlight")
	if _failed: _finish.rpc(false); return
	opening_step="apartment"
	await _apartment_puzzle()

@rpc("authority","call_local","reliable")
func _finish(ok: bool) -> void:
	if _finished: return
	if ok and not opening_step.is_empty() and multiplayer.is_server():
		var step=opening_step
		opening_step=""
		_continue_opening.call_deferred(step)
		return
	if not multiplayer.is_server(): return
	_terminate.rpc(ok and not _failed)

func _continue_opening(step: String) -> void:
	if step=="tutorial":
		await _apartment_start()
	elif step=="apartment":
		opening_step="garden"
		await _garden_puzzle()
	elif step=="garden":
		_finish.rpc(await _before_battery())

@rpc("authority","call_local","reliable")
func _terminate(ok: bool) -> void:
	if _finished: return
	_finished=true
	print("EARLY_CAMPAIGN ", "PASS" if ok else "STOP"," ",segment," scene=",_scene())
	await _delay(.5)
	get_tree().quit(0 if ok else 2)

func _save(slot: int, reason: String) -> bool:
	if not await _until(func():return not _saves()._travel_busy() and not _saves()._anyone_arriving() and _saves()._shared().ready_for_checkpoint(),32):
		return _check(false,"shared state not settled before saving "+reason)
	if not await super(slot,reason): return false
	checkpoint_number+=1
	var from=_saves().mp_path(slot)
	var name="user://early_%s_%02d_slot%d.save"%[segment,checkpoint_number,slot]
	if FileAccess.file_exists(name): return _check(false,"checkpoint name already exists "+name)
	var error=DirAccess.copy_absolute(ProjectSettings.globalize_path(from),ProjectSettings.globalize_path(name))
	print("EARLY_CHECKPOINT ",name," ",reason," ",FileAccess.get_sha256(name))
	return _check(error==OK and FileAccess.get_sha256(name)==FileAccess.get_sha256(from),"independent complete party checkpoint "+reason)

func _before_battery() -> bool:
	if _scene()!=B1 or not await _until(_ready_world,20): return false
	_action.rpc_id(_guest,"pickup","PickUps/generator_battery")
	await _delay(1)
	await _battery_collect("natural_first_battery")
	return _check(_rows.size()==2 and _rows[_guest].batteries==1 and _rows[1].batteries==0 and _generator()._inserted_batteries==0,"first real battery belongs only to guest; nothing installed") and await _save(4,"before_battery")

# On a legacy save each endpoint may have its own tutorial waiting.
# Advance the real HUD before opening the transaction or freezing a save.
func _read_battery_messages() -> bool:
	for peer in [1, _guest]:
		if not await _battery_command(peer,"read",""): return false
	await _delay(.3)
	return true

func _approach_control() -> bool:
	var target=_generator().get_node("control")
	reach.expected_scene=B1
	var at_control=await reach.place_near(target,0)
	return _check(at_control and reach.original_reach(target,Util.Player().cam.global_position),"original generator button in reach")

func _disconnect_debit() -> bool:
	if not await _until(_ready_world,25) or not await _approach_control(): return false
	if not await _read_battery_messages(): return false
	await _battery_collect("before_loss")
	var prior=_rows.duplicate(true)
	var checkpoint: Dictionary = _saves()._read_body(4)
	var old=_guest
	var marker=ProjectSettings.globalize_path("user://early_held_%d.json"%Time.get_ticks_usec())
	if not await _battery_command(old,"observe_debit",marker) or not await _battery_command(old,"expect_disconnect",""): return false
	print("EARLY_DEBIT_BEFORE blocked=",_service()._blocked()," near=",_service()._near(1)," ready=",_service()._ready_peers," held=",_service()._held.size()," queued=",_service()._queue.size())
	get_tree().multiplayer_poll=false
	_generator().get_node("control").interact()
	print("EARLY_DEBIT_AFTER phase=",_service()._tx.get("phase","none")," pending=",_service()._ticket!=""," queued=",_service()._queue.size())
	var end=Time.get_ticks_msec()+4000
	while Time.get_ticks_msec()<end and _service()._tx.get("phase","")!="consume":
		multiplayer.poll()
		await _delay(.015)
	var observed=_service()._tx.get("phase","")=="consume" and await _until(func():return FileAccess.file_exists(marker),4)
	if observed:
		var row=JSON.parse_string(FileAccess.get_file_as_string(marker))
		observed=row is Dictionary and row.held==1 and row.batteries==prior[old].batteries-1 and row.count==0 and row.canonical==prior[old].canonical
	if observed:
		var denied=[]
		_saves().save(3,func(header,error):denied.assign([header,error]))
		observed=not denied.is_empty() and not str(denied[1]).is_empty()
	if observed:
		print("EARLY_DROP real debit, no commit, save refused, donor=",prior[old].canonical)
		multiplayer.multiplayer_peer.disconnect_peer(old,false)
	get_tree().multiplayer_poll=true
	if not observed:
		print("EARLY_DEBIT_TRACE phase=",_service()._tx.get("phase","none")," marker=",FileAccess.file_exists(marker)," busy=",_saves()._inventory_busy()," load=",_saves().loading())
		return _check(false,"genuine debit before disconnect")
	if not await _until(func():return old not in multiplayer.get_peers(),15): return false
	if _generator()._inserted_batteries!=0 or not _generator()._coop_receipts.is_empty(): return false
	if not await _until(func():return multiplayer.get_peers().size()==1 and multiplayer.get_peers()[0]!=old and _saves()._join_wait_peers.size()==1 and _session().get_node("CampaignAdmission").can_restore_checkpoint(),75): return false
	_guest=multiplayer.get_peers()[0]
	if not _saves().load_slot(4) or not await _until(_ready_world,80): return false
	await _battery_collect("after_loss_rejoin")
	for pair in [[1,1],[old,_guest]]:
		var before=prior[pair[0]]
		var after=_rows[pair[1]]
		# Bleeding can tick between the checkpoint and the debit. Recovery must
		# restore the saved health, even if it differs from the pre-debit sample.
		var hp = checkpoint.players[before.canonical].player._health
		print("EARLY_REFUND_HP ",before.canonical," saved=",hp," pre_debit=",before.hp," restored=",after.hp)
		if not _check(before.canonical==after.canonical and before.inventory==after.inventory and hp==after.hp and after.count==0 and after.receipts.is_empty() and after.held==0 and not after.recovery,"whole-party rollback conserved donor inventory "+str(after.canonical)): return false
	return await _install(1)

func _install(count: int) -> bool:
	if not await _approach_control() or not await _read_battery_messages(): return false
	_generator().get_node("control").interact()
	if not await _until(func():return _generator()._inserted_batteries==count,12): return false
	await _delay(6 if count!=2 else 1)
	if not await _read_battery_messages(): return false
	await _battery_collect("natural_install_"+str(count))
	for row in _rows.values():
		if not _check(row.count==count and row.receipts.size()==count and row.held==0 and not row.recovery,"same power level and unique receipts "+str(count)):return false
	return not _failed

func _stairs(down: bool) -> bool:
	if down:
		return await _door(NAV+"Doors/door_stair2",STAIRS) and await _door(NAV+"room_stairs2/door_b2_stair2",B2)
	return await _door(NAV+"Map/Doors/DoorEntranceEast",STAIRS) and await _door(NAV+"room_stairs2/door_b1_stair1",B1)

func _powered_route() -> bool:
	if not await _until(_ready_world,30) or not await _install(1): return false
	return await _save(0,"warehouse_power") and await _remaining_batteries()

func _remaining_batteries() -> bool:
	_action("pickup","PickUps/generator_battery2")
	await _delay(1)
	if not await _install(2) or not await _stairs(true): return false
	_action.rpc_id(_guest,"pickup","PickUps/generator_battery")
	await _delay(1)
	return await _save(1,"third_battery_b2") and await _last_battery()

func _last_battery() -> bool:
	if not await _stairs(false) or not await _until(_ready_world,25) or not await _install(3): return false
	for row in _rows.values():
		if not _check(row.watts==240 and not row.elevator_disabled and row.batteries==0,"three natural batteries consumed; powered elevator"):return false
	_action("pickup","PickUps/card1")
	await _delay(1)
	return await _save(2,"full_power") and await _use_elevator()

func _use_elevator() -> bool:
	if not await _ride(LIFT,"g",CENTRE) or not await _save(1,"community_arrival"):return false
	return await _community_route()

func _ride(lift_path: String,floor_name: String,destination: String) -> bool:
	var lift=Util.World().get_node(lift_path)
	_action.rpc("gather",lift_path+"/StaticBody3D")
	await _delay(.5)
	if not lift._is_opened: lift.get_node("StaticBody3D").interact()
	await _delay(2)
	if not lift._is_opened: return _check(false,"powered elevator cabin open")
	var panel=lift.get_node("StaticBody3D2")
	var floor_event
	for event in panel.choice_events:
		if event!=null and event.get("emit_string")==floor_name: floor_event=event
	if floor_event==null or not await _interact_choice(panel,floor_event): return false
	return await _vote_arrive(destination)

func _vote_arrive(destination: String) -> bool:
	if not await _until(func():return _travel()._phase=="voting" or _scene()==destination or _travel()._phase=="departing",16): return false
	if _travel()._phase=="voting": _action.rpc("f6","")
	return await _await_scene_ready(destination,75)

func _interact_choice(source: Node, event: Variant) -> bool:
	reach.expected_scene=_scene()
	if not await reach.place_near(source,0) or not reach.original_reach(source,Util.Player().cam.global_position):return false
	source.interact()
	if event==null:return true
	var hud=Util.HUD()
	var controls=get_node("/root/OrdinaryEscrowCase")
	for step in 32:
		if hud._use_choice and event in hud._choice_events:
			for option in hud._choice_events.size():
				if hud._message_choice_idx==hud._choice_events.find(event):break
				hud.next_choice(true)
			if hud._message_choice_idx!=hud._choice_events.find(event):return false
			await controls._press_use()
			return true
		if Util.Player().is_reading_messages():await controls._press_use()
		await _delay(.15)
	return false

func _community_route() -> bool:
	var w=Util.World()
	if w.scene_file_path!=CENTRE: return false
	var phase=w.get_node("CoopCommunityPhase")
	if not await _until(func():return phase._settled and not phase._post,20):return _check(false,"both acknowledged the pre-nightmare visit")
	var entrance=w.nightmare_entrance
	if not is_instance_valid(entrance):return _check(false,"original pre-nightmare entrance available")
	var source=entrance if entrance.has_method("interact") else null
	if source==null:
		for child in entrance.find_children("*","",true,false):
			if child.has_method("interact"): source=child; break
	if source==null:return _check(false,"authored nightmare entrance interaction")
	var scene_event=source.get_node_or_null("EventSceneChange")
	if not await _interact_choice(source,scene_event if source.has_choice else null): return false
	if not await _vote_arrive(DREAM):return false
	if not await _save(0,"nightmare_before_effigy"):return false
	return await _dream_return()

func _dream_return() -> bool:
	_action.rpc_id(_guest,"pickup","PickUps/effigy_limbs")
	if not await _vote_arrive(CENTRE):return false
	var phase=Util.World().get_node("CoopCommunityPhase")
	if not await _until(func():return phase._settled and phase._post and phase._pending_acks.is_empty() and Util.World().stuff_post_nightmare.is_visible_in_tree(),25):return _check(false,"both acknowledged the post-nightmare visit")
	if not await _save(3,"community_return"):return false
	return await _return_b2()

func _return_b2() -> bool:
	if not await _ride(NAV+"Doors/elevator_system","b3",B3) or not await _save(0,"b3_before_boss"):return false
	return await _earn_charger()

func _connector() -> bool:
	if not await _edge(NAV+"Doors/DoorParking",B1) or not await _stairs(true):return false
	if not await _save(1,"before_parking_heart"):return false
	return await _b2_heart()

func _b2_heart() -> bool:
	var heart=Util.World().get_node(NAV+"Map/heart_lock2")
	if not await _unlock_heart(heart):return false
	if not await _until(func():return not Util.World().get_node(NAV+"Map/heart_lock").can_process(),10):return false
	if not await _save(2,"b2_manhole"):return false
	return await _sewer_route()

func _sewer_route() -> bool:
	if not await _guest_edge(NAV+"Map/Doors/manhole1","res://scenes/transition/transition3.tscn"):return false
	if not await _await_scene_ready(SEWER+"sewer1.tscn",90) or not await _save(1,"sewer_a"):return false
	if not await _edge(NAV+"Doors/DoorSewer2",SEWER+"sewer2.tscn"):return false
	if not await _guest_edge(NAV+"Doors/LadderUpper",SEWER+"sewer2a.tscn"):return false
	return await _save(0,"sewer_b_lower")

func _guest_edge(path: String, destination: String) -> bool:
	_use_floor_door.rpc_id(_guest, path)
	if not await _until(func(): return _travel()._phase == "voting", 24):
		return _check(false, "guest proposed original floor door "+path)
	if not _check(_travel()._proposal.sender == _guest and _travel()._proposal.destination == destination, "guest requested authored destination "+destination):
		return false
	return await _vote_arrive(destination)

@rpc("authority","call_remote","reliable")
func _use_floor_door(path: String) -> void:
	var door = Util.World().get_node(path)
	var player = Util.Player()
	reach.expected_scene = _scene()
	if door.is_locked or door.is_blocked or not door.can_process():
		print("EARLY_DOOR_UNAVAILABLE ",path)
		return
	Input.action_press("crouch")
	player._handle_crouch(.016)
	await _delay(.4)
	var positioned = await reach.place_near(door, 1)
	if not positioned:
		positioned = _floor_place(door, true)
	await _delay(.3)
	var in_reach = positioned and reach.original_reach(door, player.cam.global_position)
	if in_reach:
		door.interact()
	print("EARLY_GUEST_DOOR ",path," positioned=",positioned," reached=",in_reach)
	Input.action_release("crouch")
	if in_reach and not door.confirm_enter_messages.is_empty():
		await guard.original_choice(door._event_enter_confirmed)

func _edge(path: String,destination: String) -> bool:
	var door=Util.World().get_node(path)
	reach.expected_scene=_scene()
	if door.is_locked or door.is_blocked or not door.can_process():return _check(false,"authored door unavailable "+path)
	if not await reach.place_near(door,1):return _check(false,"could not reach door "+path)
	await _delay(.3)
	door.interact()
	if not door.confirm_enter_messages.is_empty() and not await guard.original_choice(door._event_enter_confirmed):return false
	return await _vote_arrive(destination)

func _earn_charger() -> bool:
	var boss=Util.World().get_node("abomination")
	var trigger=Util.World().get_node("TriggerAreaBossFight")
	_action.rpc("gather",str(Util.World().get_path_to(trigger.get_node("CollisionShape3D"))))
	if not await _until(func():return boss.alive() and boss.is_visible_in_tree() and boss.can_process() and (boss.state_machine.get_current_node()=="roar" or boss.get_node("Armature/Skeleton3D/hitbox_head2/GPUParticles3D").emitting),25):
		return _check(false,"B3 original boss trigger and active boss")
	print("EARLY_BOSS_ENGAGED hp=",boss._health," original_wake_animation=",boss.state_machine.get_current_node())
	boss.die()
	var loot=boss.get_node("BossBattleLoot")
	if not await _until(func():return boss.dead() and loot.can_process(),16): return false
	if not await _interact_choice(loot,loot.get_node("EventEmit")):return false
	if not await _until(func():return Util.Player().has_item("laptop_charger"),12):return _check(false,"real original charger in looter's inventory")
	_action.rpc("close_messages","")
	await _delay(2)
	if not await _save(2,"b3_charger"):return false
	return await _bring_charger()

func _bring_charger() -> bool:
	if not await _ride(NAV+"parking_lot3_base/elevator_system","g",CENTRE):return false
	if not await _edge(NAV+"Doors/DoorCommunityCenterEntrance",GARDEN):return false
	if not await _edge(NAV+"Map/Residential/door1",APARTMENT):return false
	if not await _edge(NAV+"Doors_4F/door409",ROOM):return false
	if not await _save(1,"room_before_laptop"):return false
	return await _mirror()

@rpc("authority","call_local","reliable")
func _room_input(action: String) -> void:
	var session=get_node("/root/CoopRoomSequence")
	if action=="vote":
		session.vote(true)
	elif action=="release":
		if Util.Player().in_focus():Util.Player().unfocus()
	elif action=="read":
		var controls=get_node("/root/OrdinaryEscrowCase")
		for i in 8:
			if not Util.Player().is_reading_messages():break
			await controls._press_use()
			await _delay(.15)

func _mirror() -> bool:
	var seq=get_node("/root/CoopRoomSequence")
	var laptop=Util.World().get_node(LAPTOP_PATH)
	_action.rpc("gather",LAPTOP_PATH+"/StaticBody3D")
	await _delay(.7)
	for page in range(1,5):
		_room_input.rpc("read")
		await _delay(.6)
		if seq._mode!="voting":
			if page==1:laptop.get_node("StaticBody3D").interact()
			else:laptop.interact(0)
		if not await _until(func():return seq._mode=="voting",20):return _check(false,"original laptop offered page "+str(page))
		await _delay(.3)
		_room_input.rpc("vote")
		if not await _until(func():return seq._stage==page and seq._mode=="playing",18):return _check(false,"laptop page confirmed by both "+str(page))
	_room_input.rpc("release")
	await _delay(.4)
	if not await guard.acquire(1,"Pickups/red_key","helix_key"):return _check(false,"mirror room original Helix Key pickup")
	if not await _unlock_heart(laptop.heart_lock):return false
	if not seq._environment_restored:
		var area=Util.World().get_node("SequenceBlame/TriggerArea2")
		_floor_place(area.get_node("CollisionShape3D"),true)
		if not await _until(func():return seq._environment_restored,4):
			return _check(false,"original mirror-side trigger restored room")
	var revolver=Util.World().get_node("Pickups/w_revolver")
	if not revolver.can_process() or not revolver.is_visible_in_tree():
		if not await _step_inside_trigger(Util.World().get_node("NPCs/TriggerArea")):return false
	if not await _until(func():return revolver.can_process() and revolver.is_visible_in_tree(),12):
		return _check(false,"original mirror desk trigger revealed revolver")
	if not await _low_pickup(revolver,"weapon_revolver"):return false
	if not await _until(func():return seq._stage==5 and not seq.is_busy(),20):return _check(false,"both returned from the mirror room")
	if not await _save(0,"earned_helix"):return false
	return await _use_helix()

func _step_inside_trigger(area: Area3D) -> bool:
	var p=Util.Player()
	for shape in area.get_children():
		if not shape is CollisionShape3D or shape.disabled:continue
		var center=shape.global_position
		var space=p.get_world_3d().direct_space_state
		for offset in [Vector3.ZERO,Vector3(.4,0,0),Vector3(0,0,.4),Vector3(-.4,0,0)]:
			var ray=PhysicsRayQueryParameters3D.create(center+offset+Vector3.UP*.8,center+offset-Vector3.UP*4,32769)
			ray.exclude=[p.get_rid()]
			var hit=space.intersect_ray(ray)
			if hit.is_empty() or hit.normal.y<.65:continue
			var point=hit.position+Vector3.UP*.04
			var query=PhysicsShapeQueryParameters3D.new()
			query.shape=p.collision_standing.shape
			query.transform=p.collision_standing.global_transform
			query.transform.origin+=point-p.global_position
			query.collision_mask=32769
			query.exclude=[p.get_rid()]
			if not space.intersect_shape(query,1).is_empty():continue
			p.global_position=point
			p.velocity=Vector3.ZERO
			await _delay(.3)
			print("EARLY_ORIGINAL_AREA ",area.get_path()," floor=",point," overlaps=",area.overlaps_body(p))
			return true
	return false

func _low_pickup(item: Node,item_name: String) -> bool:
	var p=Util.Player()
	reach.expected_scene=_scene()
	Input.action_press("crouch")
	p._handle_crouch(.016)
	await _delay(.45)
	var approached=await reach.place_near(item,0)
	var in_range=approached and reach.original_reach(item,p.cam.global_position)
	if not in_range and item.is_visible_in_tree() and item.can_process():
		# The thin revolver lies flush with the desk. Check an unobstructed probe
		# just above its upper surface from an actual supported adjacent position.
		var shape=item.get_node("CollisionShape3D")
		if not shape.disabled and _floor_place(item,true):
			await _delay(.2)
			var top=shape.global_position+Vector3.UP*.075
			var ray=PhysicsRayQueryParameters3D.create(p.cam.global_position,top,p.INTERACT_ASSIST_BLOCK_MASK)
			ray.exclude=[p.get_rid()]
			var first=p.get_world_3d().direct_space_state.intersect_ray(ray)
			in_range=p.cam.global_position.distance_to(top)<=p.INTERACT_RANGE and (first.is_empty() or first.collider==item)
			print("EARLY_DESK_APPROACH distance=",p.cam.global_position.distance_to(top)," first=",first.get("collider")," can_use=",in_range)
	print("EARLY_REVOLVER visible=",item.is_visible_in_tree()," active=",item.can_process()," disabled=",item.get_node("CollisionShape3D").disabled)
	if in_range:item.interact()
	Input.action_release("crouch")
	return _check(in_range and await _until(func():return p.has_item(item_name),5),"authored low pickup "+item_name)

func _unlock_heart(lock: Node) -> bool:
	reach.expected_scene=_scene()
	var button=lock.get_node("StaticBody3D")
	if not Util.Player().has_item("helix_key") or not lock._locked or not button.can_process() or not await reach.place_near(button,0):return false
	button.interact()
	if not await _until(func():return not lock._locked,5):return false
	await _delay(1.4)
	print("EARLY_HEART_OPEN ",lock.get_path())
	return true

@rpc("authority","call_local","reliable")
func _read_vision() -> void:
	var p=Util.Player()
	var controls=get_node("/root/OrdinaryEscrowCase")
	var end=Time.get_ticks_msec()+55000
	var read_message=false
	while Time.get_ticks_msec()<end:
		if p._prophecy_vision_shown and p.is_reading_messages():
			read_message=true
			await controls._press_use()
		elif read_message and p.alive() and p._prophecy_vision_shown and p.cam.current and not p.is_frozen() and not _saves()._travel_busy() and _saves()._shared().ready_for_checkpoint():
			print("EARLY_VISION_RELEASED ",_saves().player_id," hp=",p.get_health()," camera=",p.cam.current)
			if multiplayer.is_server():vision_reports[1]=true
			else:_vision_done.rpc_id(1)
			return
		await _delay(.15)

@rpc("any_peer","call_remote","reliable")
func _vision_done() -> void:
	if multiplayer.is_server() and multiplayer.get_remote_sender_id()==_guest:vision_reports[_guest]=true

func _use_helix() -> bool:
	if not await _edge("ViewportContainer/Viewport/Door_Chained",APARTMENT):return false
	if not await _edge(NAV+"door1",GARDEN):return false
	var path=NAV+"garden_floor/DoorCommunityCenterEntrance"
	var door=Util.World().get_node(path)
	reach.expected_scene=GARDEN
	if door.is_locked:
		if not Util.Player().has_item("security_keycard_lv1") or not await reach.place_near(door,0):return false
		door.interact()
		if not await _until(func():return not door.is_locked,5):return false
	if not await _edge(path,CENTRE):return false
	if not await _save(1,"community_before_heart"):return false
	return await _finish_vision()

func _finish_vision() -> bool:
	if not await _unlock_heart(Util.World().get_node("heart_lock")):return false
	_read_vision.rpc()
	if not await _until(func():return vision_reports.size()==2,60):return _check(false,"original prophecy reading finished")
	return await _save(3,"community_heart")


func _through_lower_b() -> bool:
	# The lower map has a distinct paired ladder to the C corridor.
	_restore_health.rpc()
	await _delay(.5)
	if not await _save(3,"corridor_full_health"):return false
	return await _north_corridor()

var corridor_arrivals := {}
func _north_corridor() -> bool:
	corridor_arrivals.clear()
	_walk_lower.rpc()
	if not await _until(func():return corridor_arrivals.size()==2,150) or false in corridor_arrivals.values():
		return _check(false,"both players traversed lower corridor")
	if not await _save(4,"lower_before_c"):
		return false
	var target=Util.World().get_node(NAV+"Doors/DoorSewerB3")
	if Util.Player().global_position.distance_to(target.global_position)>3.2:
		return false
	_use_nearby_exit.rpc_id(_guest)
	return await _vote_arrive(SEWER+"sewer3.tscn") and await _save(0,"sewer_c_south")

@rpc("authority","call_remote","reliable")
func _use_nearby_exit() -> void:
	var door=Util.World().get_node(NAV+"Doors/DoorSewerB3")
	var p=Util.Player()
	if p.alive() and not p.is_frozen() and not door.is_locked and not door.is_blocked and reach.original_reach(door,p.cam.global_position):
		door.interact()

@rpc("authority","call_local","reliable")
func _walk_lower() -> void:
	var p=Util.Player()
	var ladder=Util.World().get_node(NAV+"Doors/LadderLower2")
	var landing=ladder.destination_door
	reach.expected_scene=_scene()
	Input.action_press("crouch")
	p._handle_crouch(.016)
	await _delay(.35)
	var positioned=await reach.place_near(ladder,1)
	if not positioned:positioned=_floor_place(ladder,true)
	var ok=positioned and not ladder.is_locked and not ladder.is_blocked and reach.original_reach(ladder,p.cam.global_position)
	if ok:
		ladder.interact()
	Input.action_release("crouch")
	if ok:ok=await _until(func():return not p.is_frozen() and p.global_position.distance_to(landing.global_position)<4,9)
	print("CORRIDOR_LADDER ",ok," feet=",p.global_position)
	if ok:
		var path=_walkway_path(p.global_position,Util.World().get_node(NAV+"Doors/DoorSewerB3").global_position - Vector3(0,0,1.45))
		ok=not path.is_empty()
		for point in path:
			if not await _walk_to(point.x,point.z):
				ok=false
				break
	print("CORRIDOR_WALK ",ok," feet=",p.global_position," hp=",p.get_health())
	if multiplayer.is_server():corridor_arrivals[1]=ok
	else:_walk_done.rpc_id(1,ok)

@rpc("any_peer","call_remote","reliable")
func _walk_done(ok: bool) -> void:
	if multiplayer.is_server() and multiplayer.get_remote_sender_id()==_guest:
		corridor_arrivals[_guest]=ok

func _walk_to(x: float,z: float) -> bool:
	var p=Util.Player()
	var until_ms=Time.get_ticks_msec()+16000
	var ok=false
	while p.alive() and Time.get_ticks_msec()<until_ms:
		var diff=Vector2(x-p.global_position.x,z-p.global_position.z)
		if diff.length()<.4:
			ok=true
			break
		if not p.is_frozen() and p.cam.current and not p.is_reading_messages():
			p.eye.global_rotation.y=atan2(-diff.x,-diff.y)
			Input.action_press("forward")
		else:Input.action_release("forward")
		await get_tree().physics_frame
	Input.action_release("forward")
	if not ok:print("CORRIDOR_WALK_STOP target=",Vector2(x,z)," feet=",p.global_position," frozen=",p.is_frozen()," camera=",p.cam.current," reading=",p.is_reading_messages())
	return ok

# Fit a route to the authored elevated walkway instead of a projected map image.
func _walkway_path(start: Vector3,finish: Vector3) -> PackedVector3Array:
	var graph=AStar3D.new()
	var space=Util.Player().get_world_3d().direct_space_state
	var ray=PhysicsRayQueryParameters3D.create(Vector3.ZERO,Vector3.DOWN,32769)
	ray.exclude=[Util.Player().get_rid()]
	var layers={}
	for iz in range(-34,83):
		for ix in range(-23,68):
			var cell=Vector2i(ix,iz)
			var top=-18.0
			var column=[]
			while top > -49.0:
				ray.from=Vector3(ix*.5,top,iz*.5)
				ray.to=Vector3(ix*.5,-49.0,iz*.5)
				var hit=space.intersect_ray(ray)
				if hit.is_empty():break
				if hit.normal.y>.70:
					var id=graph.get_point_count()
					graph.add_point(id,hit.position)
					column.append(id)
				top=hit.position.y-1.85
			if not column.is_empty():layers[cell]=column
	for cell in layers:
		for step in [Vector2i.RIGHT,Vector2i.DOWN,Vector2i(1,1),Vector2i(-1,1)]:
			for other in layers.get(cell+step,[]):
				for id in layers[cell]:
					var at=graph.get_point_position(id)
					var to=graph.get_point_position(other)
					if absf(at.y-to.y)>.51:continue
					ray.from=at+Vector3.UP;ray.to=to+Vector3.UP
					if space.intersect_ray(ray).is_empty():graph.connect_points(id,other)
	if graph.get_point_count()==0:return PackedVector3Array()
	var path=graph.get_point_path(graph.get_closest_point(start),graph.get_closest_point(finish))
	print("CORRIDOR_GEOMETRY nodes=",graph.get_point_count()," waypoints=",path.size()," start=",start," goal=",finish)
	return path
