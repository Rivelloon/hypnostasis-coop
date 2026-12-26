extends "res://scripts/coop/camera_opening_driver.gd"
## PRIVATE: frozen product unchanged; real debit, public cancel, real transport.
const MAP := "res://scenes/parking_lot/parking_lot1.scn"
const GEN := "ViewportContainer/Viewport/NavigationRegion3D/Map/room_power/parking_power_generator"
const LIFT := "ViewportContainer/Viewport/NavigationRegion3D/parking_lot1_base/elevator_system"
var _enabled := false
var _guest := 0
var _serial := 0
var _answers := {}
var _rows := {}
var _debit_marker := ""
var _expect_disconnect := false
var _rejoin_attempted := false
var _camera_started := {}
var _camera_finished := {}
var _watch_world: Node

func _ready() -> void:
	super()
	_enabled = "--battery-case=refund-rejoin" in OS.get_cmdline_user_args()
	if not _enabled: set_process(false)

func _defend() -> void: pass
func _generator() -> Node: return Util.World().get_node_or_null(GEN) if Util.World()!=null else null
func _service() -> Node: return get_node_or_null("/root/CoopQuestConsumption")

func _process(_delta: float) -> void:
	if not _enabled or _finished: return
	if Time.get_ticks_msec()-_born>480000:
		get_tree().multiplayer_poll=true
		print("BATTERY_TEST_TIMEOUT"); _finished=true; get_tree().quit(3); return
	if _expect_disconnect and not _rejoin_attempted and Util.is_in_main_menu() and _session()!=null and _session().can_connect_here():
		_rejoin_attempted=true
		print("BATTERY_REAL_REJOIN same canonical private profile; normal LANAuth/Admission")
		_session().join("127.0.0.1")
	if not _started and not _expect_disconnect and _session()!=null and _session().is_online() and multiplayer.is_server() and Util.is_in_main_menu():
		if multiplayer.get_peers().size()==1 and _saves()._peer_ids.size()==1 and not _session().get_node("CampaignAdmission").connection_pending():
			_started=true; _run_battery.call_deferred()
	if _generator()==null or _service()==null or Util.Player()==null or not _generator().is_node_ready() or not _generator().has_method("coop_state"): return
	_observe_cameras()
	if _debit_marker!="" and _service()._held.size()==1:
		# Cross-process observation channel, not a transaction callback override.
		# The marker is a unique path in host's isolated profile, received via RPC.
		var file=FileAccess.open(_debit_marker+".pending",FileAccess.WRITE)
		file.store_string(JSON.stringify(_battery_state())); file.close()
		DirAccess.rename_absolute(_debit_marker+".pending",_debit_marker)
		print("BATTERY_REAL_DEBIT_OBSERVED marker=",_debit_marker," held=1; completion still sent by untouched product")
		_debit_marker=""

func _observe_cameras() -> void:
	if not is_instance_valid(_watch_world) or _watch_world!=Util.World():
		_watch_world=Util.World(); _camera_started.clear(); _camera_finished.clear()
	var g=_generator(); var count: int=g._inserted_batteries
	if count not in [1,3]: return
	var camera: Camera3D=g.camera_warehouse if count==1 else g.camera_elevator
	if camera.current and not _camera_started.has(count):
		_camera_started[count]=Time.get_ticks_msec(); print("BATTERY_ORIGINAL_CAMERA_BEGIN stage=",count)
	if _camera_started.has(count) and not _camera_finished.has(count) and Util.Player().cam.current:
		_camera_finished[count]=Time.get_ticks_msec(); print("BATTERY_ORIGINAL_CAMERA_END stage=",count," duration_ms=",_camera_finished[count]-_camera_started[count])

func _battery_state() -> Dictionary:
	var p=Util.Player(); var g=_generator(); var service=_service()
	var active: Array = []
	for group in ["CoopInventoryTransactions","CoopNarrativeSequences"]:
		for svc in get_tree().get_nodes_in_group(group):
			if svc.has_method("is_busy") and svc.is_busy(): active.append(svc.name)
	print("BATTERY_SYNC sample peer=",multiplayer.get_unique_id()," transactions=",active," saving=",_saves().saving()," load=",_saves().loading()," travel=",_saves()._travel_busy()," inventory=",_saves()._inventory_busy()," shared=",_saves()._shared().ready_for_checkpoint()," dead=",p._dead)
	var inventory := {}; var ids: Array=[]
	for item in p.inventory_data.item_datas.values():
		inventory[item.unique_name]=int(inventory.get(item.unique_name,0))+int(item.quantity)
		if item.unique_name=="generator_battery": ids.append(str(item.get_instance_id()))
	ids.sort()
	var held_ids: Array=[]
	for held in service._held.values(): held_ids.append(str(held.item.get_instance_id()))
	return {"peer":multiplayer.get_unique_id(),"canonical":_saves().player_id,"scene":_scene(),"alive":p.alive(),"hp":p.get_health(),"inventory":inventory,"batteries":int(inventory.get("generator_battery",0)),"resource_ids":ids,"held_ids":held_ids,"count":g._inserted_batteries,"watts":g._watts,"receipts":g._coop_receipts.duplicate(true),"held":service._held.size(),"refunding":service._refunding.size(),"busy":service.is_busy(),"active":service.has_active_transactions(),"recovery":service.requires_checkpoint(),"can_restore":service.can_restore_checkpoint(),"phase":service._tx.get("phase",""),"ticket":service._ticket,"generation":service._generation,"camera_current":p.cam.current,"camera_started":_camera_started.duplicate(),"camera_finished":_camera_finished.duplicate(),"reading":p.is_reading_messages(),"elevator_disabled":Util.World().get_node(LIFT).disabled}

func _ready_world(check_service: bool=true) -> bool:
	if _generator()==null or _service()==null or _scene()!=MAP or get_tree().paused or _saves().loading() or _saves().saving(): return false
	if not _saves()._local_load_ready or _saves()._notified_player!=Util.Player() or _session().get_node("SceneBarrier").is_waiting(): return false
	if _session().peers_in_scene().size()!=1: return false
	return not check_service or (_service()._ready_peers.has(_guest) and not _service().is_busy())

func _run_battery() -> void:
	print("BATTERY_SCOPE DECLARED_ORIGINAL_ITEM_POSITION_SCENE_FIXTURE frozen_product_unchanged=true host_network_poll_delay=true public_cancel=true clean_transport_disconnect_rejoin=true no_unknown_debit_disconnect_claim=true")
	_guest=multiplayer.get_peers()[0]
	if not _check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL),"battery normal tutorial bootstrap"): _finish.rpc(false); return
	if not _check(await _await_scene_ready(TUTORIAL) and await _until(func():return not get_node("/root/CoopBootstrap")._need_initial_checkpoint and not _saves().saving(),80),"host actual initial complete checkpoint"): _finish.rpc(false); return
	_battery_entry.rpc()
	if not _check(await _until(_ready_world,80),"original parking players/escrow generation ready"): _finish.rpc(false); return
	if not await _battery_command(1,"approach","") or not await _battery_command(_guest,"items",""): _finish.rpc(false); return
	await _battery_collect("prerequisite")
	if _failed: _finish.rpc(false); return
	var prior: Dictionary=_rows.duplicate(true)
	_check(_rows[1].batteries==0 and _rows[_guest].batteries==3 and _generator()._inserted_batteries==0,"only real guest owns three declared original batteries")
	if _failed or not await _battery_save(0,"declared original batteries before cancellation"): _finish.rpc(false); return
	var marker:=ProjectSettings.globalize_path("user://BATTERY_actual_debit_"+str(Time.get_ticks_usec())+".json")
	if not await _battery_command(_guest,"observe_debit",marker): _finish.rpc(false); return
	# Suppress only host network polling. Real offer/consume RPC and real guest
	# inventory debit run normally; no product fields or completion calls changed.
	get_tree().multiplayer_poll=false
	_generator().get_node("control").interact()
	var deadline:=Time.get_ticks_msec()+4000
	while Time.get_ticks_msec()<deadline and _service()._tx.get("phase","")!="consume":
		multiplayer.poll(); await _delay(.02)
	var consume: bool=_service()._tx.get("phase","")=="consume"
	var observed: bool=consume and await _until(func():return FileAccess.file_exists(marker),4)
	if not consume or not observed:
		get_tree().multiplayer_poll=true
		_check(false,"private transport window must reach real debit, not fabricate pending state"); _finish.rpc(false); return
	var held=JSON.parse_string(FileAccess.get_file_as_string(marker))
	_check(held is Dictionary and held.held==1 and held.batteries==2 and held.count==0 and held.held_ids.size()==1,"actual guest debit observed before host commit")
	var denied: Array=[]
	_saves().save(1,func(header,error):denied.assign([header,error]))
	_check(not denied.is_empty() and not str(denied[1]).is_empty(),"actual complete-save API rejects in-flight debit")
	_service().cancel_pending()
	get_tree().multiplayer_poll=true
	if _failed or not _check(await _until(func():return not _service().is_busy(),20),"real cancel/abort/refund ACK chain settles"): _finish.rpc(false); return
	await _battery_collect("actual_refund")
	if _failed: _finish.rpc(false); return
	_check(_rows[_guest].batteries==3 and _rows[_guest].resource_ids==prior[_guest].resource_ids,"same exact original battery Resource returned once")
	for row in _rows.values(): _check(row.count==0 and row.receipts.is_empty() and row.held==0 and row.refunding==0 and not row.busy and not row.recovery,"cancel changes no shared stage and leaves no unresolved escrow")
	if _failed: _finish.rpc(false); return
	for count in range(1,4):
		if not await _battery_command(1,"interact",""): _finish.rpc(false); return
		if not _check(await _until(func():return _generator()._inserted_batteries==count and not _service().is_busy(),20),"default battery commit stage "+str(count)): _finish.rpc(false); return
		if not await _battery_command(1,"read",""): _finish.rpc(false); return
		await _battery_collect("commit_"+str(count))
		if _failed: _finish.rpc(false); return
		_check(_rows[1].batteries==0 and _rows[_guest].batteries==3-count,"real remote donor decremented exactly once at stage "+str(count))
		for row in _rows.values():
			_check(row.count==count and row.receipts.size()==count and row.held==0 and not row.busy and not row.recovery,"shared default count and unique receipts converge")
			if count in [1,3]:
				_check(row.camera_started.has(count) and row.camera_finished.has(count) and row.camera_finished.get(count,0)-row.camera_started.get(count,0)>=4800 and row.camera_finished.get(count,0)-row.camera_started.get(count,0)<=7500,"original one-plus-four-second reveal returned actual camera")
		if _failed: _finish.rpc(false); return
	for row in _rows.values(): _check(row.watts==240 and not row.elevator_disabled,"original full-power threshold enabled actual elevator")
	if _failed or not await _battery_save(2,"three real commits and original reveal callbacks complete"): _finish.rpc(false); return
	var completed: Dictionary=_rows.duplicate(true)
	if not _check(_saves().load_slot(2),"ordinary full power checkpoint load accepted"): _finish.rpc(false); return
	if not _check(await _until(_ready_world,80),"ordinary full party checkpoint release and handshake"): _finish.rpc(false); return
	await _battery_collect("full_restore")
	_verify_restored(completed)
	if _failed: _finish.rpc(false); return
	if not await _battery_command(_guest,"expect_disconnect",""): _finish.rpc(false); return
	var old_peer:=_guest
	print("BATTERY_REAL_TRANSPORT_DISCONNECT peer=",old_peer," settled_before_disconnect=true")
	multiplayer.multiplayer_peer.disconnect_peer(old_peer,false)
	if not _check(await _until(func():return old_peer not in multiplayer.get_peers(),15),"real old peer disconnected"): _finish.rpc(false); return
	if not _check(await _until(func():return multiplayer.get_peers().size()==1 and multiplayer.get_peers()[0]!=old_peer and _saves()._join_wait_peers.size()==1 and _session().get_node("CampaignAdmission").can_restore_checkpoint(),70),"same canonical player rejoined via original Admission and awaits whole checkpoint"): _finish.rpc(false); return
	_guest=multiplayer.get_peers()[0]
	if not _check(_saves().load_slot(2),"whole original party checkpoint accepted after real rejoin"): _finish.rpc(false); return
	if not _check(await _until(_ready_world,80),"returning player and full cohort release complete"): _finish.rpc(false); return
	await _battery_collect("rejoin_whole_restore")
	_verify_restored(completed)
	_finish.rpc(not _failed)

func _verify_restored(before: Dictionary) -> void:
	if _failed: return
	for row in _rows.values():
		var original: Dictionary={}
		for prior in before.values():
			if prior.canonical==row.canonical: original=prior
		_check(not original.is_empty() and row.inventory==original.inventory and row.hp==original.hp,"same canonical complete inventory/HP restored without guessed refund")
		_check(row.count==3 and row.watts==240 and _same_battery_receipts(row.receipts,original.get("receipts",{})) and row.batteries==0 and row.held==0 and not row.busy and not row.recovery and not row.elevator_disabled,"default power/receipts/zero battery budget preserved after complete restore")

func _same_battery_receipts(actual: Dictionary,expected: Dictionary) -> bool:
	if actual.size()!=3 or expected.size()!=3: return false
	for token in expected:
		if not actual.has(token) or not actual[token] is Dictionary or not expected[token] is Dictionary: return false
		if actual[token].size()!=2 or expected[token].size()!=2: return false
		if actual[token].get("donor")!=expected[token].get("donor") or not actual[token].get("donor") is String: return false
		var a=actual[token].get("count"); var b=expected[token].get("count")
		if not (a is int or a is float) or not (b is int or b is float): return false
		if not is_finite(float(a)) or not is_finite(float(b)) or float(a)!=float(b): return false
		if float(a)!=floor(float(a)) or float(a)<1.0 or float(a)>3.0: return false
	return true

@rpc("authority","call_local","reliable")
func _battery_entry() -> void:
	print("BATTERY_DECLARED_SCENE_FIXTURE tutorial initial checkpoint -> ",MAP)
	Util.change_to_scene(MAP,"",true)

func _battery_save(slot: int,reason: String) -> bool:
	if not _check(await _until(func():return _session().get_node("SharedItems").ready_for_checkpoint(),20),"battery whole-save inventory handshake ready"): return false
	return await _save(slot,reason)

func _battery_command(peer: int,command: String,value: String) -> bool:
	_serial+=1; var serial:=_serial
	if peer==1: _battery_local(serial,command,value)
	else: _battery_local.rpc_id(peer,serial,command,value)
	if not _check(await _until(func():return _answers.has(serial),15),"battery private command replied "+command): return false
	return _check(bool(_answers[serial]),"battery original/declared operation "+command)

@rpc("authority","call_remote","reliable")
func _battery_local(serial: int,command: String,value: String) -> void:
	var ok:=false; var p=Util.Player(); var g=_generator()
	match command:
		"approach": ok=await _place_near_control(g.get_node("control"))
		"items":
			ok=not p.has_item("generator_battery")
			for index in range(3):
				if not ok: break
				var item=load("res://resources/items/generator_battery.tres").duplicate(true)
				ok=p.inventory_data.pick_up_item_data(item)
				print("BATTERY_DECLARED_ITEM_FIXTURE original=generator_battery.tres resource_id=",item.get_instance_id()," ordinary_category=",item.item_category," no_natural_pickup_claim=true")
		"observe_debit": _debit_marker=value; ok=true
		"expect_disconnect": _expect_disconnect=true; ok=true
		"interact":
			var control=g.get_node("control")
			ok=p.alive() and not p.is_frozen() and not p.is_reading_messages() and p.global_position.distance_to(control.global_position)<2.15
			if ok:
				print("BATTERY_ORIGINAL_BUTTON_API control=",control.get_path()," no_aim_claim=true")
				control.interact()
		"read":
			var presenter = _session().get_node_or_null("TutorialPresenter")
			# Newly restored clients can receive a lesson after the scene is ready.
			var quiet := 0
			for step in range(72):
				if p.is_reading_messages() and not p.hud._use_choice: p.hud.next_message()
				if not p.is_reading_messages() and (presenter==null or (not presenter.is_presenting() and presenter._queue.is_empty())):
					quiet+=1
					if quiet>=9: break
				else: quiet=0
				await _delay(.15)
			ok=not p.is_reading_messages() and (presenter==null or not presenter.is_presenting())
	if multiplayer.is_server(): _answers[serial]=ok
	else: _battery_answer.rpc_id(1,serial,ok)

@rpc("any_peer","call_remote","reliable")
func _battery_answer(serial: int,ok: bool) -> void:
	if multiplayer.is_server(): _answers[serial]=ok

func _place_near_control(control: Node3D) -> bool:
	var p=Util.Player()
	for distance in [1.25,1.6,1.9]:
		for angle in [0,45,90,135,180,225,270,315]:
			var point: Vector3=control.global_position+Vector3.FORWARD.rotated(Vector3.UP,deg_to_rad(float(angle)))*distance
			var ray=PhysicsRayQueryParameters3D.create(point+Vector3.UP*1.5,point-Vector3.UP*3,32771); ray.exclude=[p.get_rid()]
			var hit=p.get_world_3d().direct_space_state.intersect_ray(ray)
			if hit.is_empty() or hit.normal.y<.65: continue
			point.y=hit.position.y+.04
			if point.distance_to(control.global_position)>=2.1: continue
			var shape=PhysicsShapeQueryParameters3D.new(); shape.shape=p.collision_standing.shape; shape.transform=p.collision_standing.global_transform
			shape.transform.origin+=point-p.global_position; shape.collision_mask=32771; shape.exclude=[p.get_rid()]; shape.margin=.001
			if not p.get_world_3d().direct_space_state.intersect_shape(shape,8).is_empty(): continue
			print("BATTERY_DECLARED_POSITION_FIXTURE from=",p.global_position," to=",point," original_anchor=",control.get_path()," floor_capsule_clear=true")
			p.global_position=point; p.velocity=Vector3.ZERO
			await get_tree().physics_frame; await get_tree().physics_frame
			return true
	return false

func _battery_collect(label: String) -> void:
	_serial+=1; _rows.clear(); _battery_sample.rpc(_serial,label)
	_check(await _until(func():return _rows.size()==2,6),"both actual battery observations "+label)
	for row in _rows.values(): _check(row.alive,"original player remains alive peer="+str(row.peer))

@rpc("authority","call_local","reliable")
func _battery_sample(serial: int,label: String) -> void:
	_observe_cameras()
	var row:=_battery_state()
	print("BATTERY_SAMPLE ",label," ",JSON.stringify(row))
	var file=FileAccess.open("user://BATTERY_"+label+".json",FileAccess.WRITE)
	file.store_string(JSON.stringify(row,"  ")); file.close()
	if multiplayer.is_server(): _rows[1]=row
	else: _battery_sample_reply.rpc_id(1,serial,row)
	if DisplayServer.get_name()!="headless":
		await RenderingServer.frame_post_draw
		if Util.Player()!=null: Util.Player().get_viewport().get_texture().get_image().save_png("user://BATTERY_"+label+".png")

@rpc("any_peer","call_remote","reliable")
func _battery_sample_reply(serial: int,row: Dictionary) -> void:
	if multiplayer.is_server() and serial==_serial: _rows[multiplayer.get_remote_sender_id()]=row
