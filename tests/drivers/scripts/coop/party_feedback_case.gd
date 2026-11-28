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

func floor_near(source: Node3D) -> bool:
	# Door origins can lie inside their opaque frame. This fixture exercises
	# the semantic callback, not aiming: require floor + a clear real capsule,
	# without mistaking the door's own geometry for an inaccessible NPC.
	var p = Util.Player()
	var collider = p.get_node("CollisionShape3D") as CollisionShape3D
	var space = p.get_world_3d().direct_space_state
	var local_shape = p.global_transform.affine_inverse() * collider.global_transform
	for radius in [.55,.85,1.2,1.8,2.4,3.0]:
		for step in range(24):
			var angle = TAU * float(step)/24.0
			var point = source.global_position + Vector3(cos(angle)*radius,0,sin(angle)*radius)
			var ray = PhysicsRayQueryParameters3D.create(point+Vector3.UP*2,point-Vector3.UP*4,32769)
			ray.exclude = [p.get_rid()]
			var hit = space.intersect_ray(ray)
			if hit.is_empty() or hit.normal.y < .7: continue
			var foot: Vector3 = hit.position + Vector3.UP*.06
			if foot.distance_to(source.global_position) > 4.0: continue
			var shape = PhysicsShapeQueryParameters3D.new()
			shape.shape = collider.shape
			shape.transform = Transform3D(p.global_basis,foot) * local_shape
			shape.collision_mask = p.collision_mask
			shape.exclude = [p.get_rid()]
			shape.margin = .01
			if not space.intersect_shape(shape,8).is_empty(): continue
			p.global_position = foot; p.velocity = Vector3.ZERO
			p._peak_fall_velocity_y = 0.0; p._airborne_velocity_y = 0.0; p._is_airborne = false
			print("ROUTE_FLOOR_FIXTURE ",role," ",foot," collider=",hit.collider.get_path())
			return true
	operation_error = "no original floor and clear standing capsule near "+str(source.get_path())
	return false

func lesson() -> Node: return session().get_node("TutorialPresenter")
func life() -> Node: return session().get_node("PartyLife")

@rpc("authority","call_local","reliable")
func act(action: String, data: Variant=null) -> void:
	var p = Util.Player()
	match action:
		"die": p.set_health(0);p.die()
		"revive": session()._revive_local(p)
		"gauze": p.give_item("gauze")
		"place": p.global_position = data; p.velocity = Vector3.ZERO
		"rescue": session().request_revive(int(data))
		"camera":
			if not is_instance_valid(view):
				view = Camera3D.new(); view.top_level=true; p.cam.get_parent().add_child(view); view.global_transform=p.cam.global_transform
			var event = EventCamera.new(); event.persist=false; event.cam=view
			Util.World().add_child(event);event.camera_type=int(data);event.activate();event.queue_free()
		"lesson": Util.World().get_node(str(data)).activate()
		"read": Util.multiple_messages(["PRIVATE_NOTE_FIXTURE"])
		"close": clear_dialogue()
		"down_prompt": Util.multiple_messages([session()._downed_text()],true,[],[])
		"special_request":
			match case_name:
				"room": get_node("/root/CoopRoomSequence").request_begin()
				"truth": get_node("/root/CoopAbyssTruth").request(Util.World().get_node("ViewportContainer/Viewport/NavigationRegion3D/abyss3/TriggerArea"))
				"chapel": Util.World().get_node("SequenceChapel").emit("begin_sentence")
				"judgement": get_node("/root/CoopJudgementSequence").request("judgement")
				"memories": memory()._request_action(int(data))
		"special_vote":
			match case_name:
				"room": get_node("/root/CoopRoomSequence").vote(true)
				"truth": get_node("/root/CoopAbyssTruth").vote(true)
				"chapel": act("key",KEY_F6)
				"judgement":
					var j=get_node("/root/CoopJudgementSequence")
					j._show_choice()
					check(not p.hud.message_queue.is_empty() or p.is_reading_messages(),"original judgement choice shown to alive/dead")
					clear_dialogue();j._choice(j._id,j._kind,true)
				"memories": memory().vote(true)
		"special_setup":
			match case_name:
				"room": if not p._dead: p.give_item("laptop_charger")
				"chapel":
					# Declared pre-sentence fixture, not a claim of earned NPC eligibility.
					var q=Util.World().get_node("SequenceChapel");q._in_trial=true;q._sentenced=false
					p.global_position=q.player_spawn.global_position;p.velocity=Vector3.ZERO
		"room_page": get_node("/root/CoopRoomSequence").request_page()
		"ending_trigger": Util.World().get_node("NPCs/StaticBody3D").interact()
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
			var menu = root.get_node("Control/MarginContainer/VBoxContainer")
			var ref_button = menu.get_child(0)
			var coop_button = menu.get_node("CoopButton")
			check(coop_button.get_theme_font_size("font_size") == ref_button.get_theme_font_size("font_size"),"returned coop button matches new game font size")
			print("MENU_FONT ",ref_button.name," ",ref_button.get_class()," ",ref_button.get_theme_font_size("font_size")," ",ref_button.get_children())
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
	var row={"dead":p._dead,"hp":p.get_health(),"up":p.cam.global_basis.y.normalized().dot(Vector3.UP),"blur":p.cam.attributes.dof_blur_amount,"camera_path":str(p.get_viewport().get_camera_3d().get_path()) if p.get_viewport().get_camera_3d()!=null else "", "camera":is_instance_valid(view) and p.get_viewport().get_camera_3d()==view,"spectator":sp!=null and sp.current,"deathscreen":p.hud.screen_die.visible,"active":lesson()._active,"messages":p.hud.messages.duplicate(),"seen":lesson().seen.duplicate(),"symbols":p.alchemy_symbols.duplicate(),"pos":p.global_position,"scene":Util.World().scene_file_path,"left":float(life().states.get(life().pid(multiplayer.get_unique_id()),{}).get("left",-1)),"final":life().is_dead(multiplayer.get_unique_id()),"door_angle":door.rotation_degrees.y if door!=null else -999,"voted":session().get_node("TravelCoordinator")._local_voted,"phase":session().get_node("TravelCoordinator")._phase}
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
		"cave": await cave()
		"ending": await ending()
		"room", "truth", "chapel", "judgement", "memories": await special()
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
	check(not data[guest].dead and data[guest].up>.999 and data[guest].blur<.01 and not data[guest].deathscreen,"actual death animation and spectator rescue return upright")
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
	transform_regression()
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
	send(guest,"near",OWL_DOOR);give_fixture("token_owl")
	if not check(await until(func():return owl_door()._joined and owl_door()._welcomed.size()==players-1,10),"all original owl door welcome ACKs"):return
	await delay(.6)
	send(guest,"door",OWL_DOOR)
	if not check(await until(func():return not owl_door().is_locked and not owl_door().is_busy(),20),"actual owl token unlock"):return
	clear_dialogue.rpc();await delay(.3)
	act("die")
	if players>2:send(int(roster[2]),"die")
	await delay(7.3)
	act("down_prompt");await delay(.25)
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

func cave() -> void:
	var scene="res://scenes/cave/cave1.tscn"
	_fixture_entry.rpc(scene)
	if not check(await until(func():return ready(scene),70),"real cave world ready"):return
	act("die");await delay(7.2)
	var helper=get_node("/root/FullCampaignCaveIntroFixture")
	helper.place_inside.rpc_id(int(roster[1]))
	var intro=Util.World().get_node("NPCs/TriggerArea")
	if not check(await until(func():return intro._phase=="play",20),"living guest enters real trigger while host dead"):return
	await delay(2.5)
	var data=await snap("cave_real_camera")
	for row in data.values(): check(row.camera_path.ends_with("ViewportContainer/Viewport/Camera3D") and not row.deathscreen,"actual authored cave camera for alive/dead")
	check(await until(func():return intro._disabled and intro._phase=="",35),"original complete cave chain and all receipts")
	await delay(.3)
	data=await snap("cave_dead_after")
	check(data[1].dead and data[1].spectator,"host stays dead and resumes spectator after actual scene")

func ending() -> void:
	var scene="res://scenes/ending/ending1.tscn"
	_fixture_entry.rpc(scene)
	if not check(await until(func():return ready(scene),70),"real ending world ready"):return
	act("die");await delay(7.2)
	send(int(roster[1]),"ending_trigger")
	var seq=get_node("/root/CoopEndingSequence")
	if not check(await until(func():return seq._mode=="voting",12),"living guest requests original ending with dead host"):return
	act.rpc("key",KEY_F6)
	if not check(await until(func():return seq._mode=="playing",12),"all alive/dead viewers prepare ending"):return
	await delay(2)
	var data=await snap("ending_first_person")
	check(data[1].dead and not data[1].spectator and data[1].camera_path.ends_with("Eyes/ScreenShakeLayer/Camera3D"),"dead viewer receives authored first-person movie without revival")
	check(await until(func():return seq._local_finished and seq._finished.size()==players,140),"all Chinese original ending presentations complete")
	data=await snap("ending_finish")
	check(data[1].dead and not data[1].spectator,"ending never changes dead viewer life state")

func memory() -> Node:
	return Util.World().get_node("ViewportContainer/Viewport/NavigationRegion3D/slaughterhouse3/SequenceSlaughterMemories")

func special() -> void:
	var maps={"room":"res://scenes/room.scn", "truth":"res://scenes/abyss/abyss3.tscn", "chapel":"res://scenes/venue/venue1_chapel.scn", "judgement":"res://scenes/abyss/abyss4.tscn", "memories":"res://scenes/slaughterhouse/slaughterhouse3.scn"}
	var scene: String=maps[case_name]
	_fixture_entry.rpc(scene)
	if not check(await until(func():return ready(scene),75),"real special world ready "+case_name):return
	var guest=int(roster[1])
	var source: Node
	match case_name:
		"room": source=Util.World().get_node("ViewportContainer/Viewport/Map/laptop1/StaticBody3D")
		"truth": source=Util.World().get_node("ViewportContainer/Viewport/NavigationRegion3D/abyss3/TriggerArea")
		"chapel": source=Util.World().get_node("SequenceChapel").player_spawn
		"judgement": source=get_node("/root/CoopJudgementSequence")._anchor("judgement")
		"memories": source=memory()
	act.rpc("special_setup")
	if case_name == "memories":
		send(guest,"place",source.to_global(Vector3(.5,0,2.2)))
	else: send(guest,"near",str(Util.World().get_path_to(source)))
	await delay(1.5)
	clear_dialogue.rpc()
	act("die");await delay(7.2)
	var seq: Node
	match case_name:
		"room": seq=get_node("/root/CoopRoomSequence")
		"truth": seq=get_node("/root/CoopAbyssTruth")
		"chapel": seq=Util.World().get_node("SequenceChapel")
		"judgement": seq=get_node("/root/CoopJudgementSequence")
		"memories": seq=memory()
	# Original semantic request; no quest advancement or life-state bypass in product.
	send(guest,"special_request",-1)
	if not check(await until(func():return str(seq.get("_phase")) in ["vote","voting"] or str(seq.get("_mode"))=="voting",15),"living actor offers special scene to dead host"):return
	await delay(.4)
	act.rpc("special_vote")
	if not check(await until(func():return preload("res://scripts/coop/presentation_view.gd").active(Util.Player()),10),"dead host gets special presentation view"):return
	var data=await snap("special_view_"+case_name)
	check(data[1].dead and not data[1].spectator and not data[1].deathscreen,"shared special scene preserves death and removes death cover")
	if case_name == "room":
		if not check(await until(func():return seq._stage==1 and seq._mode=="playing",15),"charger receipt and first page for everyone"):return
		for page in range(2,5):
			clear_dialogue.rpc();await delay(.25)
			send(guest,"room_page")
			if not check(await until(func():return seq._mode=="voting",8),"next real laptop page offered"):return
			act.rpc("special_vote")
			if not check(await until(func():return seq._stage==page and seq._mode=="playing",12),"dead reader receives laptop page "+str(page)):return
		check(Util.Player()._dead and not seq._recovery,"mirror presentation completes without reviving or aborting dead reader")
	elif case_name == "memories":
		check(await until(func():return seq._phase=="",10),"original room closure settles with dead viewer")
		for stage in range(3):
			send(guest,"special_request",stage)
			if not check(await until(func():return seq._phase=="voting",8),"memory stage offered"):return
			act.rpc("special_vote")
			if not check(await until(func():return seq._phase=="reading",8),"original memory text on every endpoint"):return
			await delay(.3);clear_dialogue.rpc()
			if not check(await until(func():return seq._phase=="",15),"memory read and original reveal settle"):return
		check(seq._stable_stage==3 and Util.Player()._dead,"all authored memory stages complete for dead viewer")
	else:
		check(await until(func():return str(seq.get("_phase"))=="" or str(seq.get("_mode"))=="",40),"original special presentation and all ACKs complete")
		check(Util.Player()._dead,"special scene never revives viewer")

func transform_regression() -> void:
	var prop=Node3D.new();Util.World().add_child(prop)
	prop.scale=Vector3(2,3,4)
	var e=EventTransform.new();e.target=prop;e.mode=EventTransform.TransformMode.REPLACE;e.transform_position=Vector3(2,1,3);e.transform_rotation=Vector3(0,45,0)
	Util.World().add_child(e);e.activate()
	var actual: Transform3D=prop.transform
	var saved: Dictionary={};e.save_vars(saved);prop.transform=Transform3D.IDENTITY;e.load_vars(saved)
	check(prop.transform.is_equal_approx(actual),"generic transformed scaled prop restores exactly without reactivation")
	var e2=EventTransform.new();e2.target=prop;e2.duration=5;e2.transform_rotation=Vector3(0,15,0)
	Util.World().add_child(e2);e2.activate()
	var first: Dictionary={};var second: Dictionary={};e.save_vars(first);e2.save_vars(second)
	check(first.coop_target_pose==second.coop_target_pose,"multiple transform writers persist one final tween pose")
	var net=Util.World().get_node("NetWorldState")
	check(not net._read_state(e2).has("coop_target_pose"),"live replication does not publish premature final pose")
	net._apply_state(e2,second)
	check(e2._tween.is_running(),"replicated event flags do not cancel original tween")
	e.load_vars(first);e2.load_vars(second)
	check(absf(prop.rotation_degrees.y-60)<.01 and prop.scale.is_equal_approx(Vector3(2,3,4)),"mid-animation save preserves rotation and nonuniform scale")
	prop.queue_free();e.queue_free();e2.queue_free()
	check(preload("res://scripts/coop/tutorial_presenter.gd").valid_saved(JSON.parse_string(JSON.stringify({"symbol:1":{"symbol":1},"message:tutorial_painkiller":{"code":"tutorial_painkiller","count":3,"simple":false}})),true),"tutorial catalog accepts actual JSON checkpoint round-trip")
	check(not preload("res://scripts/coop/tutorial_presenter.gd").valid_saved({"seen":42},false),"malformed tutorial receipt rejected")
	check(not preload("res://scripts/coop/tutorial_presenter.gd").valid_saved({"symbol:999":{"symbol":999}},true),"invalid saved tutorial symbol rejected")
