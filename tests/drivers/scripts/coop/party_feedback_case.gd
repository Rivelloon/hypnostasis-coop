extends "res://scripts/coop/full_campaign_material_fixture.gd"
## PRIVATE: original engine/world/scripts with declared death, placement and
## inventory stimuli; common-camera fixture is not a full cinematic playthrough.
var rows: Dictionary = {}
var view: Camera3D
var watched := ""

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	started = Time.get_ticks_msec()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--feedback-case="): case_name = arg.get_slice("=",1)
		if arg.begins_with("--feedback-players="): players = int(arg.get_slice("=",1))
	if case_name.is_empty(): set_process(false); return
	TranslationServer.set_locale("zh_CN")
	print("FEEDBACK_SCOPE actual tutorial/door/save/rescue, declared placement/death/items and common EventCamera/symbol fixtures; spectator target switching excluded")

func lesson() -> Node: return session().get_node("TutorialPresenter")
func life() -> Node: return session().get_node("PartyLife")

@rpc("authority","call_local","reliable")
func act(action: String, data: Variant=null) -> void:
	var p = Util.Player()
	match action:
		"die": p.die()
		"revive": session()._revive_local(p)
		"gauze": p.give_item("gauze")
		"place": p.global_position = data; p.velocity = Vector3.ZERO
		"rescue": session().request_revive(int(data))
		"camera":
			if not is_instance_valid(view):
				view = Camera3D.new(); Util.World().add_child(view); view.global_transform=p.cam.global_transform
			var event = EventCamera.new(); event.persist=false; event.cam=view
			Util.World().add_child(event);event.camera_type=int(data);event.activate();event.queue_free()
		"lesson": Util.World().get_node(str(data)).activate()
		"read": Util.multiple_messages(["PRIVATE_NOTE_FIXTURE"])
		"close": clear_dialogue()
		"symbol_setup":
			var note = load("res://scripts/notes/note_symbol.gd").new()
			note.name="FeedbackSymbol";note.symbol=TransformationCircle.Symbol.VERDIGRIS
			Util.World().add_child(note)
		"symbol": Util.World().get_node("FeedbackSymbol").interact()
		"door_open": Util.World().get_node("TriggerAreaDoorOpen")._on_body_entered(p)
		"near": check(floor_near(Util.World().get_node(str(data))),"position on original floor near source")
		"door": Util.World().get_node(str(data)).interact()
		"key":
			var e = InputEventKey.new();e.keycode=int(data);e.pressed=true;Input.parse_input_event(e)
			await delay(.05);e=InputEventKey.new();e.keycode=int(data);e.pressed=false;Input.parse_input_event(e)
		"menu":
			finished=true
			FS.game_options["ui_scale"]=1.5
			FS.SaveGameOptions()
			Util.change_to_scene("res://scenes/root.tscn")
			check(await until(func():return Util.is_in_main_menu(),30),"client exit reaches main menu")
			await delay(1)
			var root=get_tree().current_scene
			check(root.get_node("Control").scale.is_equal_approx(Vector2(1.5,1.5)),"returned menu reapplies scale even unchanged resolution")
			check(root.get_node("Control/MarginContainer/VBoxContainer").has_node("CoopButton"),"returned menu retains lobby entry")
			print("MATERIAL_FINAL ",role," ",not failed)
			get_tree().quit(2 if failed else 0)

func send(peer: int, action: String, data: Variant=null) -> void:
	if peer==1: act(action,data)
	else: act.rpc_id(peer,action,data)

@rpc("authority","call_local","reliable")
func observe(label: String) -> void:
	var p=Util.Player()
	var sp=p.get_node_or_null("CoopSpectator")
	var door=Util.World().get_node_or_null("doorhandle")
	var row={"dead":p._dead,"hp":p.get_health(),"up":p.cam.global_basis.y.normalized().dot(Vector3.UP),"blur":p.cam.attributes.dof_blur_amount,"camera":is_instance_valid(view) and view.current,"spectator":sp!=null and sp.current,"deathscreen":p.hud.screen_die.visible,"active":lesson()._active,"messages":p.hud.messages.duplicate(),"seen":lesson().seen.duplicate(),"symbols":p.alchemy_symbols.duplicate(),"pos":p.global_position,"scene":Util.World().scene_file_path,"left":float(life().states.get(life().pid(multiplayer.get_unique_id()),{}).get("left",-1)),"final":life().is_dead(multiplayer.get_unique_id()),"door_angle":door.rotation_degrees.y if door!=null else -999,"voted":session().get_node("TravelCoordinator")._local_voted,"phase":session().get_node("TravelCoordinator")._phase}
	print("FEEDBACK_SAMPLE ",label," ",JSON.stringify(row))
	if multiplayer.is_server(): rows[1]=row
	else: reply.rpc_id(1,label,row)

@rpc("any_peer","call_remote","reliable")
func reply(label: String,row: Dictionary) -> void:
	if multiplayer.is_server() and label==watched: rows[multiplayer.get_remote_sender_id()]=row

func snap(label: String) -> Dictionary:
	watched=label;rows.clear();observe.rpc(label)
	check(await until(func():return rows.size()==players,7),"all endpoints sampled "+label)
	return rows.duplicate(true)

func run() -> void:
	roster=[1];for peer in multiplayer.get_peers(): roster.append(peer)
	if not check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL),"start real tutorial"): finish(false);return
	if not check(await until(func():return ready(TUTORIAL),75),"complete initial checkpoint"):finish(false);return
	clear_dialogue.rpc();await delay(.3)
	match case_name:
		"camera": await cameras()
		"checkpoint": await checkpoints()
		"travel": await travel()
		_: check(false,"known feedback case")
	finish(not failed)

func cameras() -> void:
	var guest=int(roster[1])
	send(guest,"die");await delay(3.5)
	act.rpc("camera",0);await delay(4.2)
	var data=await snap("dead_shared_camera")
	for row in data.values():check(row.camera and not row.deathscreen,"shared camera owns live/dead viewport without death cover")
	act.rpc("camera",1);await delay(.5)
	data=await snap("return_spectator")
	check(data[guest].spectator,"cinematic return restores dead spectator")
	# One teammate is deliberately reading a private note when another triggers a lesson.
	act("read");send(guest,"lesson","EventMessagePainkiller");await delay(.7)
	data=await snap("tutorial_queued")
	check(data[1].messages==["PRIVATE_NOTE_FIXTURE"] and data[guest].active=="message:tutorial_painkiller","private reading preserved; dead teammate sees shared lesson")
	act("close");await delay(.7)
	data=await snap("tutorial_everyone")
	for row in data.values():check(row.active=="message:tutorial_painkiller" and row.messages.size()==3,"painkiller lesson reaches every eligible member")
	act.rpc("close");await delay(.5)
	# Use real rescue with one gauze, not the deprecated free-revive RPC.
	act("gauze");send(guest,"place",Util.Player().global_position+Vector3(.6,0,0));await delay(.5)
	act("rescue",guest)
	check(await until(func():return not session().get_remote_players()[guest].is_dead() and not session().get_node("RescueCoordinator").is_busy(),12),"actual paid rescue completes")
	await delay(1)
	data=await snap("rescue_camera")
	check(not data[guest].dead and data[guest].up>.999 and data[guest].blur<.01,"actual death animation and spectator rescue return upright")
	# Early revive exercises pending death animation timers (controlled boundary).
	send(guest,"die");await delay(.65);send(guest,"revive");await delay(7.2)
	data=await snap("early_revive_timers")
	check(not data[guest].dead and data[guest].up>.999 and data[guest].blur<.01 and not data[guest].deathscreen,"early revival cannot be rolled/covered by stale death callbacks")
	act.rpc("symbol_setup");await delay(.2);send(guest,"symbol")
	await delay(6)
	data=await snap("symbol_all")
	for row in data.values():check(row.symbols.has(TransformationCircle.Symbol.VERDIGRIS) and row.active=="symbol:1","rune discovery presentation and knowledge on every member")
	act.rpc("close");await delay(.5)
	if not await save_group(2) or not await restore_group(2,TUTORIAL):return
	data=await snap("lessons_restored")
	for row in data.values():check(row.seen.has("message:tutorial_painkiller") and row.seen.has("symbol:1") and row.active=="","lesson receipts survive full checkpoint")
	send(guest,"lesson","EventMessagePainkiller");await delay(.3)
	data=await snap("lesson_dedup")
	for row in data.values():check(row.active=="","repeat lesson does not duplicate")
	send(guest,"menu");await delay(4)
	# This client finishes independently after disconnect; remaining peers use RPC.

func checkpoints() -> void:
	act("door_open");await delay(.1)
	if not await save_group(2):return
	var old=Util.World().get_instance_id()
	act.rpc("die")
	check(await until(func():return Util.World()!=null and Util.World().get_instance_id()!=old and ready(TUTORIAL),75),"whole-party wipe reloads checkpoint")
	var data=await snap("wipe_open_door")
	for row in data.values():check(not row.dead and absf(row.door_angle-60)<.01,"consumed tutorial trigger restores open exit")
	# Repeat load cannot apply +60 degrees twice.
	if not await restore_group(2,TUTORIAL):return
	data=await snap("repeat_door_load")
	for row in data.values():check(absf(row.door_angle-60)<.01,"door transform load is idempotent")
	# Exact legacy entry: no new pose key, consumed old trigger.
	var event=Util.World().get_node("TriggerAreaDoorOpen/EventTransform")
	event.target.rotation_degrees=Vector3.ZERO;event._coop_loaded_pose=false
	event.load_vars({"_disabled":false,"_activate_counter":0});event.scene_loaded()
	check(absf(event.target.rotation_degrees.y-60)<.01,"legacy consumed tutorial door repaired without replay")

func travel() -> void:
	_fixture_entry.rpc(DARK)
	if not check(await until(func():return ready(DARK),65),"declared dark-room world ready"):return
	var guest=int(roster[1])
	send(guest,"near",OWL_DOOR);give_fixture.rpc("token_owl");await delay(.6)
	send(guest,"door",OWL_DOOR)
	if not check(await until(func():return not owl_door().is_locked and not owl_door().is_busy(),20),"actual owl token unlock"):return
	clear_dialogue.rpc();await delay(.3)
	act("die")
	if players>2:send(int(roster[2]),"die")
	await delay(7.3)
	var before=await snap("down_before_vote")
	send(guest,"door",OWL_DOOR)
	if not check(await until(func():return session().get_node("TravelCoordinator")._phase=="voting",8),"living guest opens vote with downed host"):return
	await delay(.3)
	var data=await snap("down_vote_waits")
	check(not data[1].voted,"downed host must explicitly vote")
	act.rpc("key",KEY_F6)
	if not check(await until(func():return ready(OWL),70),"downed party travels via accepted original door"):return
	data=await snap("down_arrival")
	for peer in roster:
		if before[peer].dead:
			check(data[peer].dead and not data[peer].final and data[peer].hp==0,"downed arrival never revives "+str(peer))
			check(data[peer].left>0 and data[peer].left<=before[peer].left,"down clock preserved, not reset "+str(peer))
			check(data[peer].pos.distance_to(data[guest].pos)<8,"downed teammate placed near entrance "+str(peer))
