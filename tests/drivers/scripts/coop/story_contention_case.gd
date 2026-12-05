extends "res://scripts/coop/normal_story_dialogue_case.gd"
## Four isolated LAN peers. Only map entry, ladder eligibility and placement
## are staged. Input, talk arbitration, transport, admission and saves are real.
const FACE := "NPCs/visage/StaticBody3D"
var reconnect_at := 0
var use_at := 0.0
var ordinal := 0
var mid_read_peer := 0

func _ready() -> void:
	if "--story-contention" not in OS.get_cmdline_user_args():
		set_process(false)
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	started = Time.get_ticks_msec()
	players = 4
	TranslationServer.set_locale("zh_CN")

func _process(delta: float) -> void:
	if reconnect_at > 0 and Time.get_ticks_msec() >= reconnect_at and Util.is_in_main_menu() and session().can_connect_here():
		reconnect_at = 0
		session().join("127.0.0.1")
	super(delta)

func press(key: Key) -> void:
	var input := InputEventKey.new()
	input.keycode = key
	input.physical_keycode = key
	input.pressed = true
	Input.parse_input_event(input)
	await delay(.10)
	var release := input.duplicate() as InputEventKey
	release.pressed = false
	Input.parse_input_event(release)

func aim(angle_offset: float) -> bool:
	var player = Util.Player()
	var button = Util.World().get_node(FACE)
	var center: Vector3 = button.find_children("*","CollisionShape3D",true,false)[0].global_position
	var direction := Vector3.FORWARD.rotated(Vector3.UP, ordinal * PI / 2 + angle_offset)
	player.global_position += center + direction * 1.15 - player.cam.global_position
	player.velocity = Vector3.ZERO
	player.cam.look_at(center)
	player.shapecast_interact.force_shapecast_update()
	player.shapecast_item.force_shapecast_update()
	return player._find_interact_target() == button

@rpc("authority","call_local","reliable")
func use_face(at: float, peers: Array) -> void:
	ordinal = peers.find(multiplayer.get_unique_id())
	# Let the physics server settle placement before the common input frame.
	# Choose another nearby angle if the geometry blocks this starting side.
	var player = Util.Player()
	var button = Util.World().get_node(FACE)
	var offset := 0.0
	while Time.get_unix_time_from_system() < at:
		if not aim(offset):
			offset += PI / 6
		await get_tree().physics_frame
	var target_ok: bool = aim(offset) and player._find_interact_target() == button
	if check(target_ok, "physical E targets Visage"):
		use_at = Time.get_unix_time_from_system()
		print("FACE_E ", role, " time=", use_at)
		await press(KEY_E)

@rpc("authority","call_local","reliable")
func end_face() -> void:
	var reader = get_node("/root/VenueStoryFixture")
	check(await reader.advance_to_choice() and await reader.choose_original(2), "leave Visage via Done")

@rpc("authority","call_local","reliable")
func sample(id: int, label: String) -> void:
	if label not in ["face","restored"]:
		await super.sample(id,label)
		return
	var p = Util.Player()
	var row := {"identity": saves().player_id, "normal": Util.difficulty() == G.Difficulty.NORMAL}
	if label == "face":
		var actor = Util.World().get_node(FACE).get_parent()
		row["count"] = actor._talked_to_times
		row["reader"] = p.is_reading_messages() and Util.HUD()._use_choice and Util.HUD()._choice_events.size() == 3
		row["use_at"] = use_at
	else:
		row["ok"] = Util.World().scene_file_path == ABYSS and Util.World()._coop_branch == "ladder_drop" and not judge().requires_checkpoint() and not p.is_frozen() and not p.is_reading_messages()
	print("STORY_EDGE ",label," ",JSON.stringify(row))
	if multiplayer.is_server(): reports[1] = row
	else: report.rpc_id(1,id,row)

func contest() -> bool:
	clear_dialogue.rpc()
	var before = await snap("face")
	use_face.rpc(Time.get_unix_time_from_system()+1.0,roster)
	await delay(1.7)
	var rows = await snap("face")
	var readers = rows.keys().filter(func(peer): return rows[peer].reader)
	if not check(readers.size() == 1, "one dialogue owner after simultaneous E"): return false
	var times = rows.values().map(func(row): return row.use_at)
	if not check(times.min() > 0 and times.max()-times.min() < .15, "four physical inputs within 150 ms"): return false
	var winner = readers[0]
	var locks = session().get_node("TalkLocks")
	for peer in roster:
		if not check(rows[peer].count == before[peer].count + (1 if peer == winner else 0), "only owner advances own dialogue"): return false
	end_face.rpc_id(winner)
	if not check(await until(func():return locks._locks.is_empty(),5),"conversation released"): return false
	for peer in roster:
		if peer == winner: continue
		use_face.rpc_id(peer,Time.get_unix_time_from_system()+.15,roster)
		await delay(.75)
		rows = await snap("face")
		if not check(rows[peer].reader and rows[peer].count == before[peer].count+1, "previously busy player retries and reads"): return false
		end_face.rpc_id(peer)
		if not check(await until(func():return locks._locks.is_empty(),5),"next player released"): return false
	return true

@rpc("authority","call_remote","reliable")
func prepare_disconnect() -> void:
	var hud = Util.HUD()
	for i in 4:
		if hud.messages.size() == 2: break
		hud.next_message()
		await delay(.12)
	if not check(Util.Player().is_reading_messages() and hud.messages.size()==2 and judge()._mode=="exit_reading","guest partway through three-line warning"): return
	reconnect_at = Time.get_ticks_msec()+26000
	midpoint.rpc_id(1)

@rpc("any_peer","call_remote","reliable")
func midpoint() -> void:
	if multiplayer.is_server(): mid_read_peer = multiplayer.get_remote_sender_id()

func ladder_reconnect() -> bool:
	if not await enter(ABYSS): return false
	stage_ladder.rpc()
	var j = judge()
	if not check(await until(func():return not j._blocked() and saves()._shared().ready_for_checkpoint() and roster.all(func(peer):return j._near(peer,"ascend")),18),"everyone at unlocked ladder"): return false
	if not await save_group(1) or not await begin_reading(false): return false
	var old_peer: int = roster.back()
	var identity: String = saves().player_id_for_peer(old_peer)
	var digest := FileAccess.get_sha256(saves().mp_path(1))
	prepare_disconnect.rpc_id(old_peer)
	if not check(await until(func():return mid_read_peer==old_peer,6),"guest reached middle of ladder dialogue"): return false
	multiplayer.multiplayer_peer.disconnect_peer(old_peer,false)
	if not check(await until(func():return multiplayer.get_peers().size()==2 and j.requires_checkpoint() and get_tree().paused,10),"remaining party enters recovery"): return false
	players=3
	roster.erase(old_peer)
	var world_id = Util.World().get_instance_id()
	await press(KEY_F10)
	if not check(session().get_node("RecoveryPanel")._armed,"host armed checkpoint recovery"): return false
	await press(KEY_F6)
	if not check(await until(func():return ready(ABYSS) and not saves().loading() and Util.World().get_instance_id()!=world_id,55),"host and two guests restored while fourth offline"): return false
	if not await all_checked("restored"): return false
	if not check(saves().missing_members().has(identity),"saved fourth identity retained"): return false
	players=4
	if not check(await until(func():return multiplayer.get_peers().size()==3 and saves()._join_wait_peers.size()==1 and session().get_node("CampaignAdmission").can_restore_checkpoint(),65),"returning guest admitted for shared restore"): return false
	var new_peer: int = saves()._join_wait_peers.keys()[0]
	if not check(new_peer != old_peer and saves().player_id_for_peer(new_peer)==identity,"new connection retains original player identity"): return false
	roster.append(new_peer)
	if not await restore_group(1,ABYSS) or not await all_checked("restored"): return false
	if not check(saves().missing_members().is_empty() and FileAccess.get_sha256(saves().mp_path(1))==digest,"four members restored with backup intact"): return false
	if not check(await until(func():return not j._blocked() and saves()._shared().ready_for_checkpoint() and roster.all(func(peer):return j._near(peer,"ascend")),15),"all four restored near ladder"): return false
	if not await begin_reading(false): return false
	answer_ladder.rpc(true)
	if not check(await until(func():return ready(ENDING),60),"reconnected four enter ending 3 together"): return false
	return await all_checked("arrived")

func run() -> void:
	roster = [1]+Array(multiplayer.get_peers())
	if not get_node("/root/CoopBootstrap").start_campaign(TUTORIAL) or not await until(func():return ready(TUTORIAL),80):
		finish(false); return
	stimulus.rpc("freeze")
	if not await enter(SULFUR): finish(false); return
	var face_ok := await contest()
	var ladder_ok := await ladder_reconnect()
	finish(face_ok and ladder_ok and not failed)
