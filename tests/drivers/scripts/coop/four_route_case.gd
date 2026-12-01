extends "res://scripts/coop/early_campaign_case.gd"
## PRIVATE four-person continuation. Original checkpoint/doors/rewards/save;
## declared floor placement and frozen non-boss AI, not natural human combat.
var mode := ""
var cohort: Array = []
var pressure_rows: Dictionary = {}

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_born = Time.get_ticks_msec()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--four-route="): mode = arg.get_slice("=",1)
		if arg.begins_with("--four-slot="): _resume_slot = int(arg.get_slice("=",1))
	if mode.is_empty(): set_process(false); return
	if _resume_slot < 0: _resume_slot = 0
	guard = preload("res://scripts/coop/qualified_endings_case.gd").new()
	guard.name = "RouteInteractionHelper"
	add_child(guard)
	guard.set_process(false)
	guard.set_physics_process(false)
	print("FOUR_ROUTE_SCOPE original four-person save copy; floor placement and frozen ordinary AI; no live saves changed")

func _physics_process(_delta: float) -> void: pass

func _process(_delta: float) -> void:
	if mode.is_empty() or _finished: return
	Util.FL_FREEZE_NPC = _scene() != B3
	Util.FL_NPC_IGNORE = _scene() != B3
	if Time.get_ticks_msec()-_born > 1500000:
		_check(false,"four-person route deadline"); _finish(false); return
	var s = _session()
	if s == null or not s.is_online(): return
	if not _started and multiplayer.is_server() and multiplayer.get_peers().size()==3 and _saves()._peer_ids.size()==3 and Util.is_in_main_menu() and not s.get_node("CampaignAdmission").connection_pending():
		_started = true
		_run_four.call_deferred()

@rpc("authority","call_local","reliable")
func _four_setup() -> void:
	reach.players = 4

func _run_four() -> void:
	cohort = [1] + Array(multiplayer.get_peers())
	_guest = int(cohort[1])
	guard.guest = _guest
	_four_setup.rpc()
	var body = _saves()._read_body(_resume_slot)
	if not _check(not body.is_empty() and body.players.size()==4,"original four-person checkpoint valid"): _finish.rpc(false); return
	if not _check(_saves().load_slot(_resume_slot),"original checkpoint load accepted"): _finish.rpc(false); return
	if not await _await_scene_ready(str(body.scene),100): _check(false,"four restored endpoints ready"); _finish.rpc(false); return
	await _collect("original checkpoint restored")
	if _failed: _finish.rpc(false); return
	if mode == "cold":
		_finish.rpc(await _save(4,"four-person cold restore resave")); return
	var ok := false
	if mode == "pressure":
		ok = await _pressure_roundtrip()
	elif _scene() == STAIRS:
		ok = await _withdraw_saved_battery()
		if ok: ok = await _door(NAV+"room_stairs1/door_b1",B1)
		if ok: ok = await _until(_ready_world,25) and await _install(3)
		if ok: ok = await _save(2,"full power using original stored battery") and await _use_elevator()
	elif _scene() == ROOM:
		ok = await _mirror()
	elif _scene() == CENTRE:
		ok = await _finish_vision()
	elif _scene() == SEWER+"sewer2a.tscn":
		ok = await _enter_c()
	else:
		_check(false,"reviewed continuation starting scene "+_scene())
	_finish.rpc(ok and not _failed)

func _withdraw_saved_battery() -> bool:
	var p = Util.Player()
	if p.has_item("generator_battery"): return true
	var circle: Node = null
	for n in get_tree().get_nodes_in_group("TransformationCircle"):
		if Util.World().is_ancestor_of(n) and n.drawn_symbol==TransformationCircle.Symbol.AETHER and n.can_process(): circle=n;break
	if not _check(circle!=null and _floor_place(circle,true),"saved Aether circle approached for personal storage"): return false
	# Original circle touch semantic callback; floor placement declared, no items seeded.
	circle.emit("touch")
	if not await guard.original_choice(circle.event_open_storage): return _check(false,"original storage choice selected")
	var ui = Util.InventoryStorage()
	if not _check(await _until(func():return ui.visible,5),"actual personal storage opened"): return false
	var found := false
	for page in range(p.storage_inventory_pages.size()):
		var data = p.storage_inventory_pages[page]
		for uuid in data.item_datas.keys():
			if data.item_datas[uuid].unique_name!="generator_battery": continue
			found=true;ui._on_tab_pressed(page)
			ui.on_inventory_item_shift_clicked(data,uuid)
			if not p.has_item("generator_battery"):
				for own_uuid in p.inventory_data.item_datas.keys():
					var item = p.inventory_data.item_datas[own_uuid]
					if item.unique_name.begins_with("ammo_") or item.unique_name.begins_with("powder_"):
						print("FOUR_STORAGE_SPACE original deposit ",item.unique_name)
						ui.on_inventory_item_shift_clicked(p.inventory_data,own_uuid)
						ui.on_inventory_item_shift_clicked(data,uuid)
						if p.has_item("generator_battery"):break
			_check(p.has_item("generator_battery") and not data.item_datas.has(uuid),"original stored battery moved once to owner backpack")
			break
		if found:break
	Util.close_external_storage()
	_check(found,"actual saved battery located without seeding")
	await _collect("original stored battery retrieved")
	return not _failed and p.has_item("generator_battery")

func _await_scene_ready(destination: String, seconds := 180.0) -> bool:
	if not await super(destination,seconds): return false
	return await _until(func(): return _session().peers_in_scene().size()==3 and preload("res://scripts/coop/world_readiness.gd").ready(_session(),Util.World()),30)

func _collect(label: String) -> void:
	_sample_id += 1; _samples.clear()
	_sample.rpc(_sample_id,label)
	_check(await _until(func(): return _samples.size()==4,10),"four participant samples "+label)
	for row in _samples.values(): _check(not row.fixture_failed,"endpoint fixture intact")

func _save(slot: int, reason: String) -> bool:
	if _failed: return false
	if not await _until(func():return not _saves()._travel_busy() and not _saves()._anyone_arriving() and _saves()._shared().ready_for_checkpoint(),32):
		return _check(false,"shared state settled before saving "+reason)
	var result: Array = []
	_saves().save(slot,func(header,error): result.assign([header,error]))
	if not _check(await _until(func():return not result.is_empty(),35),"save callback "+reason): return false
	if not _check(str(result[1]).is_empty(),"four checkpoint "+reason+" "+str(result)): return false
	var body = _saves()._read_body(slot)
	_check(body.players.size()==4,"four identities in committed checkpoint")
	for pid in _saves()._campaign_members: _check(body.players.has(pid),"recorded member retained")
	checkpoint_number += 1
	var source = _saves().mp_path(slot)
	var target = "user://four_%s_%02d_slot%d.save" % [mode,checkpoint_number,slot]
	_check(not FileAccess.file_exists(target),"unique milestone filename")
	_check(DirAccess.copy_absolute(ProjectSettings.globalize_path(source),ProjectSettings.globalize_path(target))==OK and FileAccess.get_sha256(source)==FileAccess.get_sha256(target),"independent milestone copy")
	print("FOUR_ROUTE_MILESTONE ",reason," slot=",slot," scene=",_scene()," sha=",FileAccess.get_sha256(target))
	return not _failed

func _ready_world(check_service: bool = true) -> bool:
	if _generator()==null or _service()==null or _scene()!=MAP or get_tree().paused or _saves().loading() or _saves().saving(): return false
	if _session().peers_in_scene().size()!=3 or not _saves()._local_load_ready or _session().get_node("SceneBarrier").is_waiting(): return false
	if not check_service: return true
	for peer in multiplayer.get_peers():
		if not _service()._ready_peers.has(peer): return false
	return not _service().is_busy()

func _battery_collect(label: String) -> void:
	_serial += 1; _rows.clear(); _battery_sample.rpc(_serial,label)
	_check(await _until(func():return _rows.size()==4,10),"four generator observations "+label)

@rpc("any_peer","call_remote","reliable")
func _vision_done() -> void:
	if multiplayer.is_server() and multiplayer.get_remote_sender_id() in multiplayer.get_peers(): vision_reports[multiplayer.get_remote_sender_id()]=true

func _finish_vision() -> bool:
	if not await _unlock_heart(Util.World().get_node("heart_lock")): return false
	vision_reports.clear(); _read_vision.rpc()
	if not _check(await _until(func():return vision_reports.size()==4,65),"all four personal prophecies completed"): return false
	if not await _save(3,"four community heart and individual readings"): return false
	return await _connector()

func _sewer_route() -> bool:
	if not await super(): return false
	return await _enter_c()

func _enter_c() -> bool:
	# Physical walkway is not retested; callback only after reviewed floor placement.
	if not await _guest_edge(NAV+"Doors/DoorSewerB3",SEWER+"sewer3.tscn"): return false
	if not await _save(2,"four sewer C south"): return false
	var previous = weakref(Util.World())
	if not _check(_saves().load_slot(2),"C four-person restore accepted"): return false
	if not await _until(func():return Util.World()!=previous.get_ref(),30) or not await _await_scene_ready(SEWER+"sewer3.tscn",90): return false
	await _collect("C restored four-person states")
	return await _save(4,"four sewer C restored")

func _pressure_snapshot() -> Dictionary:
	var out: Dictionary = {}
	var service = Util.World().get_node("CoopEnemyPressure")
	for n in service._npcs():
		if not n.dead(): out[str(Util.World().get_path_to(n))] = {"health":float(n._health),"max":int(n.max_health),"factor":service.factors.get(str(Util.World().get_path_to(n)),1)}
	return out

@rpc("authority","call_local","reliable")
func _audit_map() -> void:
	print("FOUR_AUDIT_FIXTURE original FS player/world preservation before declared entry; not campaign traversal")
	FS.save_scene_state(Util.get_simple_filename(Util.World()),true)
	FS.save_player_state()
	Util.change_to_scene(APARTMENT,"",true)

func _canonical_items(text: String) -> Array:
	var rows:Array=[]
	for line in text.split("\n",false):
		var row=JSON.parse_string(line)
		if row is Dictionary:
			row.erase("uuid")
			rows.append(JSON.stringify(row))
	rows.sort()
	return rows

func _pressure_roundtrip() -> bool:
	var original:Dictionary=_saves()._read_body(_resume_slot)
	_audit_map.rpc()
	if not await _await_scene_ready(APARTMENT,90): return false
	var before = _pressure_snapshot()
	print("FOUR_PRESSURE_BEFORE ",JSON.stringify(before))
	if not await _save(2,"pressure unchanged world before reload"): return false
	var old = weakref(Util.World())
	if not _saves().load_slot(2) or not await _until(func():return Util.World()!=old.get_ref(),30) or not await _await_scene_ready(APARTMENT,90): return false
	var committed:Dictionary=_saves()._read_body(2)
	for pid in original.players:
		for key in original.players[pid].files:
			_check(_canonical_items(original.players[pid].files[key])==_canonical_items(committed.players[pid].files[key]),"legacy personal file preserved "+key)
	for key in ["reward_ledger","team_wallet","narrative_campaign"]:
		_check(original[key]==committed[key],"legacy campaign field preserved "+key)
	var after = _pressure_snapshot()
	print("FOUR_PRESSURE_AFTER ",JSON.stringify(after))
	var compared := 0
	for path in before:
		if not after.has(path) or float(before[path].factor)<=1.0: continue
		compared += 1
		_check(is_equal_approx(float(before[path].health),float(after[path].health)) and before[path].max==after[path].max,"uninjured enemy health stable across reload "+path)
	_check(compared>0,"actual living scaled enemies compared")
	return not _failed

@rpc("authority","call_local","reliable")
func _finish(ok: bool) -> void:
	if _finished: return
	_finished = true
	print("FOUR_ROUTE_FINAL ",ok and not _failed)
	await _delay(1)
	get_tree().quit(0 if ok and not _failed else 2)
