extends "res://scripts/coop/full_campaign_material_fixture.gd"
## Private: existing original unlock case, then actual second door use and return.
var trip_started := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	started = Time.get_ticks_msec()
	if not OS.get_cmdline_user_args().has("--owl-roundtrip"):
		set_process(false)
		return
	case_name = "owl"
	print("OWL_TRIP_SCOPE original unlock + second-use travel + absent-room original phase + actual return; initial map/item/approach fixtures, not natural token earning or abnormal Owl qualification")

func finish(ok: bool) -> void:
	if ok and not trip_started:
		trip_started = true
		trip.call_deferred()
		return
	super.finish(ok)

@rpc("authority", "call_local", "reliable")
func trip_sample(id: int, label: String) -> void:
	var w = Util.World()
	var p = Util.Player()
	var phase = w.get_node_or_null("CoopOwlPhase")
	var row = {"role":role,"scene":w.scene_file_path,"operation_error":operation_error,
		"dead":not p.alive(),"frozen":p.is_frozen(),"ready":Ready.ready(session(),w),
		"reading":p.is_reading_messages(),"player_camera":p.get_viewport().get_camera_3d()==p.cam,
		"return_scene":Util.door_owl_return_scene_path,"return_door":Util.door_owl_return_door_path,
		"token_count":int(session().get_node("SharedProgress")._read_keychain(p).get("token_owl",0)),
		"phase":"" if phase==null else phase._mode,"settled":false if phase==null else phase._settled,
		"phase_busy":false if phase==null else phase.is_busy(),"position":[p.global_position.x,p.global_position.y,p.global_position.z]}
	var file=FileAccess.open("user://OWL_TRIP_"+label+".json",FileAccess.WRITE)
	file.store_string(JSON.stringify(row));file.close()
	if multiplayer.is_server():reports[1]=row
	else:report.rpc_id(1,id,row)

func trip_collect(label: String) -> bool:
	sample_id+=1;reports.clear();trip_sample.rpc(sample_id,label)
	if not check(await until(func():return reports.size()==players,8),"OWL_TRIP complete roster "+label):return false
	print("OWL_TRIP_SNAPSHOT ",label," ",JSON.stringify(reports))
	for row in reports.values():
		if not check(row.operation_error=="" and not row.dead and row.ready,"OWL_TRIP healthy ready "+str(row.role)):return false
	return true

@rpc("authority", "call_local", "reliable")
func original_return_door() -> void:
	var w=Util.World()
	if w.scene_file_path!=OWL:operation_error="return outside original Owl scene";return
	var door=w.get_node_or_null("ViewportContainer/Viewport/NavigationRegion3D/Door")
	if door==null or door.is_locked:operation_error="original return door missing or locked";return
	if Util.Player().global_position.distance_to(door.global_position)>3.0:
		if not floor_near(door):return
	if Util.Player().is_reading_messages():operation_error="original return while reader active";return
	print("OWL_TRIP_ORIGINAL_RETURN ",role," distance=",Util.Player().global_position.distance_to(door.global_position))
	door.interact()

func trip() -> void:
	if not check(ready(DARK),"OWL_TRIP starts at restored genuine unlock state"):finish(false);return
	near_target.rpc();await delay(0.5)
	if not await collect("owl_trip_before_second_use"):finish(false);return
	enable_vote.rpc()
	# One original second interaction. Other members respond through real travel voting.
	owl_door().interact()
	if not check(await until(func():return ready(OWL),75),"OWL_TRIP second original use arrives as whole party"):finish(false);return
	if not check(await until(func():return Util.World().get_node("CoopOwlPhase")._settled,30),"OWL_TRIP original visit policy settled"):finish(false);return
	await delay(0.8)
	if not await trip_collect("arrival"):finish(false);return
	for row in reports.values():
		if not check(row.scene==OWL and row.phase=="absent" and row.settled and not row.phase_busy and row.return_scene==DARK and str(row.return_door).ends_with("DoorOwl") and row.token_count==0,"OWL_TRIP absent original phase and canonical return binding"):finish(false);return
	clear_dialogue.rpc();await delay(0.3)
	if not await save_group(2):finish(false);return
	if not await restore_group(2,OWL):finish(false);return
	if not check(await until(func():return Util.World().get_node("CoopOwlPhase")._settled,30),"OWL_TRIP restored visit settled"):finish(false);return
	await delay(0.8);clear_dialogue.rpc();await delay(0.3)
	if not await trip_collect("room_whole_restore"):finish(false);return
	for row in reports.values():
		if not check(row.return_scene==DARK and str(row.return_door).ends_with("DoorOwl") and row.token_count==0,"OWL_TRIP room restore retains original return and spent token"):finish(false);return
	# Guest initiates the original flip door to verify its binding, not just the host's.
	original_return_door.rpc_id(int(roster[1]))
	if not check(await until(func():return ready(DARK),75),"OWL_TRIP guest original return arrives at dark_room"):finish(false);return
	if not await trip_collect("returned"):finish(false);return
	for row in reports.values():
		if not check(row.scene==DARK and row.token_count==0 and not row.frozen and row.player_camera,"OWL_TRIP returned control and no duplicate token"):finish(false);return
	if not await save_group(3):finish(false);return
	if not await restore_group(3,DARK):finish(false);return
	if not await trip_collect("return_whole_restore"):finish(false);return
	print("OWL_TRIP_PASS original roundtrip and two whole restores")
	finish(not failed)
