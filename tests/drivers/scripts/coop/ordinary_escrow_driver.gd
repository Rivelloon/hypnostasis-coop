extends "res://scripts/coop/camera_opening_driver.gd"
## PRIVATE isolated ordinary-inventory protocol cases; explicit item/position
## fixtures. No production completion, invulnerability, health or AI mutation.
const GREEN_SCENE := "res://scenes/sewer/sewer1.tscn"
const OFFER_SCENE := "res://scenes/cave/arena_descension.tscn"
const AFFLICTED := "NPCs/afflicted"
const ALTAR := "ViewportContainer/Viewport/NavigationRegion3D/altar"
const SLOTS := ["altar1/StaticBody3D", "altar2/StaticBody3D2", "altar3/StaticBody3D3"]
const GOODS := ["elixir_green", "homunculus1", "homunculus2", "homunculus3"]
var _case := ""
var _enabled := false
var _guest := 0
var _serial := 0
var _commands := {}
var _rows := {}
var _watch_world: Node
var _world_number := 0
var _trace: Array = []
var _signature := ""
var _presentation_start := 0
var _presentation_end := 0
var _offering_defer_restore := false

func _ready() -> void:
	super()
	for arg in OS.get_cmdline_user_args():
		if arg == "--escrow-offering-defer-restore": _offering_defer_restore = true
		if arg.begins_with("--escrow-case="):
			_case = arg.get_slice("=", 1)
			_enabled = true
	if not _enabled: set_process(false)

func _defend() -> void: pass
func _destination() -> String: return GREEN_SCENE if _case == "green" else OFFER_SCENE

func _process(_delta: float) -> void:
	if not _enabled or _finished: return
	if Time.get_ticks_msec()-_born > 420000:
		print("ESCROW_TEST_TIMEOUT"); _finished = true; get_tree().quit(3); return
	if not _started and _session() != null and _session().is_online() and multiplayer.is_server() and Util.is_in_main_menu():
		if multiplayer.get_peers().size() == 1 and _saves()._peer_ids.size() == 1 and not _session().get_node("CampaignAdmission").connection_pending():
			_started = true
			_run_case.call_deferred()
	var world = Util.World()
	if world == null or world.scene_file_path != _destination() or Util.Player() == null: return
	var source = world.get_node_or_null(AFFLICTED if _case == "green" else ALTAR)
	if source == null or not source.is_node_ready() or not source.has_method("mp_syncs_itself"): return
	var row := _state()
	var signature := str([row.phase,row.busy,row.failed,row.reading,row.alive,row.items,row.world_state])
	if signature == _signature: return
	_signature = signature
	_trace.append(row)
	print("ESCROW_TRACE ",JSON.stringify(row))

func _state() -> Dictionary:
	var p = Util.Player(); var world = Util.World()
	# RPC snapshots can observe a completed original callback before this
	# autoload's next _process. Timestamp from the state being sampled itself.
	if not is_instance_valid(_watch_world) or world != _watch_world:
		_watch_world = world; _world_number += 1
		_trace.clear(); _signature = ""; _presentation_start = 0; _presentation_end = 0
	var source = world.get_node(AFFLICTED if _case == "green" else ALTAR)
	var items := {}
	for name in GOODS: items[name] = _count(name)
	var state := {}
	var phase := ""
	var busy := false
	var failed := false
	if _case == "green":
		phase = source._coop_phase; busy = source.is_busy(); failed = source._coop_failed
		state = {"unlocked":source._is_unlocked,"npc_visible":source.visible,"wall_visible":source.hidden_wall.visible,"npc_mode":source.process_mode,"wall_mode":source.hidden_wall.process_mode,"receipts":source._coop_receipts.duplicate(true)}
	else:
		phase = source._sequence; busy = source.is_busy(); failed = source._failed
		state = {"placed":source._placed.duplicate(),"receipts":source._receipts.duplicate(true),"done":source._done,"seed_visible":source.seed.visible if is_instance_valid(source.seed) else false,"statue_visible":source.statue_god.visible if is_instance_valid(source.statue_god) else false}
	var services := {}
	for name in (["CoopAfflictedElixir"] if _case == "green" else ["CoopOfferingSlot1","CoopOfferingSlot2","CoopOfferingSlot3"]):
		var service = get_node_or_null("/root/"+name)
		services[name] = {"exists":service!=null,"busy":service.is_busy() if service!=null else true,"recovery":service.requires_checkpoint() if service!=null else true,"generation":service._generation if service!=null else "","held":service._held.size() if service!=null else -1}
	var now := Time.get_ticks_msec()
	var presenting: bool = phase == "wall" if _case == "green" else phase != ""
	if presenting and _presentation_start == 0:
		_presentation_start = now; _capture.call_deferred("presentation_start")
	if _presentation_start > 0 and not busy and _presentation_end == 0:
		_presentation_end = now; _capture.call_deferred("presentation_complete")
	return {"ms":now,"peer":multiplayer.get_unique_id(),"world":_world_number,"scene":_scene(),"alive":p.alive(),"health":p.get_health(),"reading":p.is_reading_messages(),"frozen":p.is_frozen(),"player_camera":p.cam.current,"paused":get_tree().paused,"phase":phase,"busy":busy,"failed":failed,"items":items,"world_state":state,"services":services,"presentation_start":_presentation_start,"presentation_end":_presentation_end,"duration_ms":_presentation_end-_presentation_start if _presentation_end>0 else 0}

func _run_case() -> void:
	print("ESCROW_SCOPE ISOLATED_PROTOCOL_ITEM_AND_POSITION_FIXTURE no_natural_campaign_claim=true original_resources_only=true no_HP_AI_terminal_mutation=true")
	if not _check(_case in ["green","offering"],"recognized ordinary escrow case"): _finish.rpc(false); return
	if "--offering-cold-load" in OS.get_cmdline_user_args():
		_guest = multiplayer.get_peers()[0]
		for slot in [1, 2, 4]:
			if not await _reload(slot,"cold_offering_"+str(slot)):
				_finish.rpc(false)
				return
			var placed: Array = {1:[1,-1,-1],2:[1,0,-1],4:[1,0,2]}[slot]
			for row in _rows.values():
				var state: Dictionary = row.world_state
				_check(state.placed == placed and state.done == (slot == 4) and state.seed_visible == (slot == 4) and not row.failed and not row.busy and row.presentation_start == 0, "disk checkpoint restores slots and seed without replay peer="+str(row.peer))
			for i in range(3):
				_check(_party_count(GOODS[i+1]) == (0 if i in placed else 1),"disk checkpoint matches spent item "+str(i))
		_finish.rpc(not _failed)
		return
	if not _check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL),"normal original tutorial bootstrap accepted"): _finish.rpc(false); return
	if not _check(await _await_scene_ready(TUTORIAL),"actual tutorial loaded"): _finish.rpc(false); return
	if not _check(await _until(func():return not get_node("/root/CoopBootstrap")._need_initial_checkpoint and not _saves().saving(),80),"real tutorial initial whole checkpoint completed"): _finish.rpc(false); return
	_fixture_entry.rpc(_destination())
	if not _check(await _await_scene_ready(_destination()),"both new canonical players loaded original map"): _finish.rpc(false); return
	_guest = multiplayer.get_peers()[0]
	if not _check(await _until(_services_registered,20),"actual escrow hello/ACK cohort registered"): _finish.rpc(false); return
	await _sample_party("before_fixtures")
	if _failed: _finish.rpc(false); return
	if _case == "green": await _green()
	else: await _offering()
	_finish.rpc(not _failed)

@rpc("authority","call_local","reliable")
func _fixture_entry(destination: String) -> void:
	print("ESCROW_DECLARED_SCENE_FIXTURE tutorial real initial checkpoint -> ",destination," skip_scene_save=true; no natural campaign edge claim")
	Util.change_to_scene(destination,"",true)

func _services_registered() -> bool:
	for name in (["CoopAfflictedElixir"] if _case == "green" else ["CoopOfferingSlot1","CoopOfferingSlot2","CoopOfferingSlot3"]):
		var service = get_node_or_null("/root/"+name)
		if service == null or service._generation == "" or not service._ready_peers.has(_guest): return false
	return true

func _green() -> void:
	if not await _command(_guest,"item_fixture","elixir_green"): return
	if not await _command(_guest,"approach",AFFLICTED+"/StaticBody3D"): return
	await _sample_party("green_fixture")
	if _failed: return
	_check(_rows[1].items.elixir_green == 0 and _rows[_guest].items.elixir_green == 1,"one explicit potion, only real consenting guest holds it")
	if not await _save_whole(0,"isolated green-potion prerequisite and original living afflicted, before payment"): return
	if not await _command(_guest,"green_choose",AFFLICTED+"/StaticBody3D"): return
	if not _check(await _until(func():return Util.World().get_node(AFFLICTED)._coop_phase == "reading",12),"committed medicine reached original personal thank-you reading"): return
	await _sample_party("green_reading")
	if _failed: return
	for row in _rows.values():
		_check(row.items.elixir_green == 0 and row.world_state.unlocked and row.world_state.npc_visible and row.world_state.wall_visible and row.busy,"paid once but original wall still closed during reading peer="+str(row.peer))
	_check(_rows[_guest].reading and not _rows[1].reading,"only consenting guest gets original messages_elixir")
	if _failed or not await _reject_partial_save(1,"green personal reading"): return
	if not await _command(_guest,"finish_reading",""): return
	if not _check(await _until(func():return not Util.World().get_node(AFFLICTED).is_busy() and not Util.World().get_node(AFFLICTED).hidden_wall.visible,15),"all original two-second wall callbacks settled"): return
	await _sample_party("green_completed")
	if _failed: return
	for row in _rows.values():
		_check(row.items.elixir_green == 0 and row.world_state.unlocked and not row.world_state.wall_visible and not row.world_state.npc_visible and row.world_state.wall_mode == Node.PROCESS_MODE_DISABLED and row.world_state.npc_mode == Node.PROCESS_MODE_DISABLED and not row.busy and not row.failed,"actual double-disabled endpoint and unique debit peer="+str(row.peer))
		_check(row.duration_ms >= 1800 and row.duration_ms <= 6500,"observed original two-second phase peer="+str(row.peer))
	if _failed or not await _save_whole(2,"isolated green real reading plus original wall callback completed"): return
	if not await _reload(2,"green_completed_reload"): return
	for row in _rows.values():
		_check(row.items.elixir_green == 0 and row.world_state.unlocked and not row.world_state.wall_visible and not row.world_state.npc_visible and row.presentation_start == 0 and not row.busy and not row.failed,"full green restore stable without replay/refund peer="+str(row.peer))

func _offering() -> void:
	if not await _command(1,"item_fixture","homunculus1"): return
	if not await _command(_guest,"item_fixture","homunculus2"): return
	if not await _command(_guest,"item_fixture","homunculus3"): return
	await _sample_party("offering_fixtures")
	if _failed: return
	if not _check(_party_count("homunculus1")==1 and _party_count("homunculus2")==1 and _party_count("homunculus3")==1,"three explicitly documented distinct original resources"): return
	if not await _offer(_guest,0): return
	await _sample_party("offering_partial")
	if _failed: return
	for row in _rows.values(): _check(row.world_state.placed == [1,-1,-1] and not row.world_state.done,"requesting guest's homunculus2 occupied only slot1 peer="+str(row.peer))
	_check(_party_count("homunculus1")==1 and _party_count("homunculus2")==0 and _party_count("homunculus3")==1,"first offering consumes exactly one real guest item")
	if _failed or not await _save_whole(1,"isolated one-slot offering and both remaining real inventories"): return
	_diagnose_offering_save(1)
	if not _offering_defer_restore:
		if not await _reload(1,"offering_partial_reload"): return
		for row in _rows.values(): _check(row.world_state.placed == [1,-1,-1] and not row.world_state.done and not row.busy,"partial offering survives complete reload peer="+str(row.peer))
		_check(_party_count("homunculus1")==1 and _party_count("homunculus2")==0 and _party_count("homunculus3")==1,"partial full restore retains exact aggregate item budget")
	else:
		print("ESCROW_DECLARED_TEST_VARIANT partial slot1 saved but reload deferred; known partial restore product defect retained, no partial restore pass claim; testing remaining live slots first")
	if _failed: return
	# Duplicate original interaction with already filled slot must not spend again.
	if not await _command(1,"approach_use",ALTAR+"/"+SLOTS[0]): return
	await _delay(.8); await _sample_party("offering_repeat_filled")
	if _failed: return
	_check(_party_count("homunculus1")==1 and _party_count("homunculus3")==1,"filled slot repeat cannot consume another resource")
	if _failed or not await _offer(1,1): return
	if "--escrow-validate-two-slots" in OS.get_cmdline_user_args():
		if not await _save_whole(2,"two occupied slots and one remaining item"): return
		if not await _reload(2,"offering_two_slots_reload"): return
		for row in _rows.values():
			if not _check(row.world_state.placed == [1,0,-1] and not row.world_state.done and not row.busy,"two exact offering slots restored peer="+str(row.peer)): return
		if not _check(_party_count("homunculus1")==0 and _party_count("homunculus2")==0 and _party_count("homunculus3")==1,"two-slot restore keeps exact inventory budget"): return
		var probe = load("res://scripts/mp/world/prop_offering_altar_mp.gd").new()
		for invalid in [[0.5,-1,-1],[3,-1,-1],[-2,-1,-1],["0",-1,-1],[true,-1,-1],[0,0.0,-1]]:
			probe._failed = false
			probe.load_vars({"_coop_offering_placed":invalid})
			_check(probe.requires_checkpoint() and probe._placed == [-1,-1,-1],"invalid slot values rejected atomically "+str(invalid))
		probe.free()
		if _failed: return
	if not await _command(1,"approach_use",ALTAR+"/"+SLOTS[2]): return
	if not _check(await _until(func():return Util.World().get_node(ALTAR)._sequence != "",12),"third real commit begins author's defeat sequence"): return
	if not await _reject_partial_save(3,"offering original final callback pending"): return
	if not _check(await _until(func():return Util.World().get_node(ALTAR)._done and not Util.World().get_node(ALTAR).is_busy(),15),"actual author break and cry completion ACK settled"): return
	await _sample_party("offering_completed")
	if _failed: return
	for row in _rows.values():
		_check(row.world_state.placed == [1,0,2] and row.world_state.done and not row.world_state.statue_visible and row.world_state.seed_visible and not row.busy and not row.failed,"three unique actual offerings and completed geometry peer="+str(row.peer))
		_check(row.duration_ms >= 3800 and row.duration_ms <= 6500,"observed author two-plus-two-second completion peer="+str(row.peer))
	_check(_party_count("homunculus1")==0 and _party_count("homunculus2")==0 and _party_count("homunculus3")==0,"exactly three total real resources consumed")
	if _failed or not await _save_whole(4,"isolated three-slot unique payment and actual final callback completed"): return
	_diagnose_offering_save(4)
	if not await _reload(4,"offering_completed_reload"):
		if _offering_defer_restore and _rows.values().any(func(row):return row.failed and row.world_state.placed==[-1,-1,-1]):
			print("KNOWN_PRODUCT_FAILURE offering completed restore returned failed empty altar; strict int guard versus JSON number types; live assertions above remain separate evidence; case stays FAIL")
		return
	for row in _rows.values(): _check(row.world_state.done and row.world_state.placed == [1,0,2] and row.world_state.seed_visible and not row.world_state.statue_visible and row.presentation_start == 0 and not row.failed and not row.busy,"complete offering reload without reward/sequence replay peer="+str(row.peer))
	_check(_party_count("homunculus1")==0 and _party_count("homunculus2")==0 and _party_count("homunculus3")==0,"complete reload retains exact spent budget")

func _diagnose_offering_save(slot: int) -> void:
	# Read only: expose the exact Godot JSON types delivered by the original FS
	# format. Never normalize or reapply these values in the private driver.
	var body: Dictionary = _saves()._read_body(slot)
	var lines: PackedStringArray = str(body.get("host",{}).get("data","")).split("\n")
	if lines.size()<4: print("ESCROW_SAVE_TYPE_DIAGNOSTIC missing host data lines"); return
	var parsed = JSON.parse_string(lines[3])
	if not parsed is Dictionary: print("ESCROW_SAVE_TYPE_DIAGNOSTIC invalid original world JSON"); return
	for row in parsed.get("arena_descension",{}).get("state",[]):
		if row.get("path","")!="/root/World/"+ALTAR: continue
		var types: Array = []
		for value in row.get("_coop_offering_placed",[]): types.append({"value":value,"typeof":typeof(value),"is_int":value is int,"is_float":value is float})
		print("ESCROW_SAVE_TYPE_DIAGNOSTIC slot=",slot," placed=",JSON.stringify(types)," receipts=",JSON.stringify(row.get("_coop_offering_receipts",[]))," no_saved_or_product_mutation=true")

func _offer(peer: int, slot: int) -> bool:
	if not await _command(peer,"approach_use",ALTAR+"/"+SLOTS[slot]): return false
	var settled := await _until(func():return Util.World().get_node(ALTAR)._placed[slot]>=0 and not get_node("/root/CoopOfferingSlot"+str(slot+1)).is_busy(),12)
	_diagnose("host_slot_settled="+str(settled),slot)
	return _check(settled,"original offering slot settled "+str(slot+1))

func _save_whole(slot: int, reason: String) -> bool:
	if not _check(await _until(func():return _session().get_node("SharedItems").ready_for_checkpoint(),20),"inventory handshake ready before full save"): return false
	return await _save(slot,reason)

func _reload(slot: int, label: String) -> bool:
	if not _check(_saves().load_slot(slot),"full checkpoint accepted "+label): return false
	if not _check(await _await_scene_ready(_destination()),"whole player/world checkpoint released "+label): return false
	if not _check(await _until(_services_registered,20),"post-restore source generation acknowledged"): return false
	await _delay(4.5); await _sample_party(label)
	return not _failed

func _reject_partial_save(slot: int, label: String) -> bool:
	if not _check(not get_node("/root/CoopBootstrap")._need_initial_checkpoint and not _saves().saving() and not _saves().loading(),"busy-save probe is not an unfinished-bootstrap/load rejection"): return false
	var result: Array = []
	_saves().save(slot,func(header,error): result.assign([header,error]))
	if not _check(await _until(func():return not result.is_empty(),8),"busy save callback returns "+label): return false
	return _check(not str(result[1]).is_empty(),"actual save API rejects partial world/inventory "+label+" result="+str(result))

func _count(name: String) -> int:
	var count := 0
	for item in Util.Player().inventory_data.item_datas.values():
		if item.unique_name == name: count += int(item.quantity)
	return count
func _party_count(name: String) -> int:
	var count := 0
	for row in _rows.values(): count += int(row.items.get(name,0))
	return count

func _sample_party(label: String) -> void:
	_serial += 1; _rows.clear(); _sample_escrow.rpc(_serial,label)
	_check(await _until(func():return _rows.size()==2,6),"both escrow samples "+label)
	for row in _rows.values(): _check(row.alive and not row.failed,"live original player and no recovery failure peer="+str(row.peer))

@rpc("authority","call_local","reliable")
func _sample_escrow(serial: int,label: String) -> void:
	var row := _state()
	var file = FileAccess.open("user://ESCROW_"+label+".json",FileAccess.WRITE)
	file.store_string(JSON.stringify({"state":row,"trace":_trace.duplicate(true),"case":_case,"scope":"ISOLATED_PROTOCOL_ITEM_AND_POSITION_FIXTURE"},"  "))
	_capture.call_deferred(label)
	if multiplayer.is_server(): _rows[1]=row
	else: _escrow_sample_reply.rpc_id(1,serial,row)
@rpc("any_peer","call_remote","reliable")
func _escrow_sample_reply(serial: int,row: Dictionary) -> void:
	if multiplayer.is_server() and serial==_serial: _rows[multiplayer.get_remote_sender_id()]=row

func _command(peer: int,command: String,value: String) -> bool:
	# A declared local position fixture is not an acknowledged network move.
	# Let the real host replica reach the author's interaction before asking it
	# to authorize a transaction; do not enlarge production proximity limits.
	if command == "approach_use":
		if not await _command(peer,"approach",value): return false
		if not _check(await _until(func():return _host_actor_near(peer,value),8),"host observed fixture actor at original interaction "+value): return false
		command = "public_interact"
	_serial+=1; var serial:=_serial
	if peer==1: _command_local(serial,command,value)
	else: _command_local.rpc_id(peer,serial,command,value)
	if not _check(await _until(func():return _commands.has(serial),25),"escrow private command returned "+command): return false
	return _check(bool(_commands[serial]),"original/declared fixture operation "+command+" "+value)
@rpc("authority","call_remote","reliable")
func _command_local(serial: int,command: String,value: String) -> void:
	var ok:=false
	match command:
		"item_fixture":
			if value in GOODS and _count(value)==0:
				var item = load("res://resources/items/"+value+".tres").duplicate(true)
				ok = Util.Player().inventory_data.pick_up_item_data(item)
				print("ESCROW_DECLARED_ITEM_FIXTURE actor=",multiplayer.get_unique_id()," original_resource=res://resources/items/",value,".tres count_before=0 count_after=",_count(value)," ordinary_category=",item.item_category," natural_acquisition_claim=false")
				ok = ok and _count(value)==1
		"approach": ok = await _approach(value)
		"approach_use":
			if await _approach(value): ok = await _original_use(value)
		"public_interact": ok = await _original_use(value)
		"green_choose":
			ok = await _original_use(value)
			if ok:
				var source = Util.World().get_node(AFFLICTED)
				ok = await _until(func():return Util.Player().is_reading_messages() and Util.HUD()._choice_events.has(source.event_save),8)
				print("ESCROW_GREEN_ORIGINAL_CHOICE visible=",ok," selected=",Util.HUD()._message_choice_idx," events=",Util.HUD()._choice_events.size())
				ok = ok and Util.HUD()._message_choice_idx == 0
			if ok:
				for index in range(20):
					if Util.World().get_node(AFFLICTED)._is_unlocked: break
					if Util.Player().is_reading_messages(): await _press_use()
					await _delay(.25)
				ok = Util.World().get_node(AFFLICTED)._is_unlocked
		"finish_reading":
			for index in range(20):
				if not Util.Player().is_reading_messages(): break
				await _press_use(); await _delay(.25)
			ok = not Util.Player().is_reading_messages()
	if multiplayer.is_server(): _commands[serial]=ok
	else: _escrow_command_reply.rpc_id(1,serial,ok)
@rpc("any_peer","call_remote","reliable")
func _escrow_command_reply(serial: int,ok: bool) -> void:
	if multiplayer.is_server(): _commands[serial]=ok

func _host_actor_near(peer: int,path: String) -> bool:
	var actor = Util.Player() if peer == 1 else _session().get_remote_players().get(peer)
	var target = Util.World().get_node_or_null(path)
	if not is_instance_valid(actor) or not is_instance_valid(target): return false
	return actor.global_position.distance_to(target.global_position) < 2.15

func _approach(path: String) -> bool:
	var p=Util.Player(); var target=Util.World().get_node_or_null(path)
	if target==null or not p.alive() or p.is_frozen(): return false
	for distance in [1.25,1.6,1.9]:
		for angle in [0,45,90,135,180,225,270,315]:
			var point: Vector3=target.global_position+Vector3.FORWARD.rotated(Vector3.UP,deg_to_rad(float(angle)))*distance
			var ray=PhysicsRayQueryParameters3D.create(point+Vector3.UP*1.5,point-Vector3.UP*4,32771); ray.exclude=[p.get_rid()]
			var hit=p.get_world_3d().direct_space_state.intersect_ray(ray)
			if hit.is_empty() or hit.normal.y<.65: continue
			point.y=hit.position.y+.04
			if point.distance_to(target.global_position) >= 2.1: continue
			var shape=PhysicsShapeQueryParameters3D.new(); shape.shape=p.collision_standing.shape; shape.transform=p.collision_standing.global_transform
			shape.transform.origin+=point-p.global_position; shape.collision_mask=32771; shape.exclude=[p.get_rid()]; shape.margin=.001
			if not p.get_world_3d().direct_space_state.intersect_shape(shape,8).is_empty(): continue
			print("ESCROW_DECLARED_POSITION_FIXTURE original_target=",path," from=",p.global_position," to=",point," no_route_claim=true")
			p.global_position=point; p.velocity=Vector3.ZERO
			await get_tree().physics_frame; await get_tree().physics_frame
			return true
	return false

func _original_use(path: String) -> bool:
	var p=Util.Player(); var node=Util.World().get_node_or_null(path)
	var world = Util.World()
	if not node is TriggerButton or not node.can_process() or not node.is_visible_in_tree() or not p.alive() or p.is_frozen() or p.is_reading_messages(): return false
	if not world.is_ancestor_of(node) or not world.is_ancestor_of(p) or p.global_position.distance_to(node.global_position) >= 2.15: return false
	var expected = world.get_node(AFFLICTED if _case == "green" else ALTAR)
	var slot := SLOTS.find(path.trim_prefix(ALTAR+"/"))
	var command := "interact" if _case == "green" else "altar"+str(slot+1)
	if node.target != expected or node.emit_output != command or (_case == "offering" and slot < 0): return false
	print("ESCROW_DECLARED_ORIGINAL_BUTTON_API_FIXTURE path=",path," method=TriggerButton.interact target=",node.target.get_path()," output=",node.emit_output," distance=",p.global_position.distance_to(node.global_position)," no_aim_or_Input_validation_claim=true")
	_diagnose("before_original_interact",slot)
	node.interact()
	await _delay(.3)
	_diagnose("after_original_interact",slot)
	return true

func _diagnose(label: String,slot: int) -> void:
	var service = get_node("/root/CoopAfflictedElixir" if _case == "green" else "/root/CoopOfferingSlot"+str(slot+1))
	var blockers: Array = []
	for group in ["CoopNarrativeSequences","CoopInventoryTransactions"]:
		for other in get_tree().get_nodes_in_group(group):
			if other != service and other.has_method("is_busy") and other.is_busy(): blockers.append(str(other.get_path()))
	print("ESCROW_INTERACTION_DIAGNOSTIC ",JSON.stringify({"label":label,"peer":multiplayer.get_unique_id(),"service":str(service.get_path()),"generation":service._generation,"ready":service._ready_for_network(),"blocked":service._blocked(),"near_local":service._near(multiplayer.get_unique_id()),"ticket":service._ticket,"tx":service._tx,"queue":service._queue,"held":service._held.size(),"recovery":service.requires_checkpoint(),"blockers":blockers,"reading":Util.Player().is_reading_messages(),"hud_message":Util.HUD().simple_message.text,"choice_index":Util.HUD()._message_choice_idx}))

func _press_use() -> void:
	var event=InputEventAction.new(); event.action="use"; event.pressed=true
	Input.parse_input_event(event); await _delay(.1)
	event=InputEventAction.new(); event.action="use"; event.pressed=false; Input.parse_input_event(event)

func _capture(label: String) -> void:
	if DisplayServer.get_name()=="headless": return
	await RenderingServer.frame_post_draw
	if Util.Player()!=null: Util.Player().get_viewport().get_texture().get_image().save_png("user://ESCROW_"+str(_world_number)+"_"+label+".png")
