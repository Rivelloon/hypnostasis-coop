extends "res://scripts/coop/party_feedback_case.gd"
## Isolated original-engine regression. Declared deaths/positions and callbacks;
## real input dispatch, original note UI, live packets and rendered images.
var ended_messages := 0
var captures: Dictionary = {}

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	started = Time.get_ticks_msec()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--spectator-case="): case_name = arg.get_slice("=", 1)
		if arg.begins_with("--spectator-players="): players = int(arg.get_slice("=", 1))
	if case_name.is_empty(): set_process(false); return
	TranslationServer.set_locale("zh_CN")
	print("SPECTATOR_SCOPE declared death/focus stimuli; actual input, original inspection, camera, save/load and read-only rendered relay")

func feed() -> Node: return session().get_node("SpectatorFeed")

@rpc("authority", "call_local", "reliable")
func operation(action: String, data: Variant = null) -> void:
	var p = Util.Player()
	match action:
		"physical":
			var e := InputEventKey.new(); e.physical_keycode = int(data); e.pressed = true
			Input.parse_input_event(e)
			await delay(.05); e = InputEventKey.new(); e.physical_keycode = int(data); Input.parse_input_event(e)
		"orbit":
			var motion := InputEventMouseMotion.new()
			motion.relative = Vector2(80, -30)
			Input.parse_input_event(motion)
		"click":
			var click := InputEventMouseButton.new()
			click.button_index = int(data)
			click.pressed = true
			Input.parse_input_event(click)
			await delay(.05)
			click = click.duplicate()
			click.pressed = false
			Input.parse_input_event(click)
		"inspect": p.inspect(load("res://resources/notes/note_tutorial.tres"))
		"uninspect": p.uninspect()
		"message":
			var end := Event.new(); end.persist = false; Util.World().add_child(end)
			end.set_callback(func(): ended_messages += 1)
			Util.multiple_messages(["旁观同步第一段：只有阅读者可以继续。", "旁观同步第二段：不得重复执行结束事件。"], false, [], [], end)
		"next": p.hud.simple_message.visible_ratio = 1.0; p.hud.next_message()
		"focus":
			# Real room laptop's authored camera. No power/quest/reward flags changed.
			var laptop = Util.World().get_node("ViewportContainer/Viewport/Map/laptop1")
			p.focus(laptop.focus)
		"unfocus": p.unfocus()
		"despair": p.set_health(0); p.die_despair()
		"grant_luna": p.add_symbol(TransformationCircle.Symbol.LUNA)
		"view_fixture": p.cam.make_current()
		"image":
			if DisplayServer.get_name() != "headless":
				await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_png("user://spectator_" + str(data) + ".png")
				if feed()._image != null: feed()._image.get_image().save_png("user://spectator_received_"+str(data)+".png")
			if multiplayer.is_server(): captures[1] = str(data)
			else: captured.rpc_id(1, str(data))
		"local_read": Util.multiple_messages(["自己的阅读优先，旁观画面应让出。"])

func op(peer: int, action: String, data: Variant = null) -> void:
	if peer == 1: operation(action, data)
	else: operation.rpc_id(peer, action, data)

@rpc("any_peer", "call_remote", "reliable")
func captured(label: String) -> void:
	if multiplayer.is_server(): captures[multiplayer.get_remote_sender_id()] = label

func capture_group(label: String) -> void:
	captures.clear(); operation.rpc("image", label)
	check(await until(func(): return captures.size() == players, 10), "render capture finished before changing view " + label)

@rpc("authority", "call_local", "reliable")
func probe(label: String) -> void:
	var p = Util.Player()
	var sp = p.get_node_or_null("CoopSpectator")
	var row := {"target":sp.target_id if sp != null else 0, "ids":sp._eligible() if sp != null else [], "current":sp != null and sp.current,
		"yaw":sp.orbit_yaw if sp != null else 0.0, "distance":sp.orbit_distance if sp != null else 0.0, "basis":sp.global_basis.z if sp != null else Vector3.ZERO,
		"feed":feed()._target, "active":not feed().interaction_view(feed()._target).is_empty(), "image":feed()._picture.visible, "frames":feed().frames_received, "frame_bytes":feed().last_frame_bytes,
		"text":str(feed()._view.get("text", "")), "source_text":p.hud.simple_message.text, "inspection":p.in_inspection(), "focus":p.in_focus(), "dead":p._dead,
		"reading":p._reading_messages, "frozen":p._frozen, "processing":p.is_processing(), "ended":ended_messages, "blur":p.cam.attributes.dof_blur_amount,
		"up":p.cam.global_basis.y.normalized().dot(Vector3.UP), "symbols":p.alchemy_symbols.duplicate(), "scene":Util.World().scene_file_path, "lesson":lesson()._active, "seen":lesson().seen.duplicate()}
	print("SPECTATOR_SAMPLE ", label, " ", JSON.stringify(row))
	if multiplayer.is_server(): rows[1] = row
	else: reply.rpc_id(1, label, row)

func sample_view(label: String) -> Dictionary:
	watched = label; rows.clear(); probe.rpc(label)
	check(await until(func(): return rows.size() == players, 6), "all views sampled " + label)
	return rows.duplicate(true)

func choose(observer: int, desired: int) -> void:
	for attempt in range(4):
		var data = await sample_view("choose_" + str(attempt))
		if data[observer].target == desired: return
		op(observer, "physical", KEY_BRACKETRIGHT); await delay(.25)
	check(false, "can choose requested survivor")

func run() -> void:
	roster = [1]; for peer in multiplayer.get_peers(): roster.append(peer)
	if not check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL), "tutorial boot"): finish(false); return
	if not check(await until(func(): return ready(TUTORIAL), 80), "team ready"): finish(false); return
	clear_dialogue.rpc(); await delay(.3)
	var observer: int = roster[1]
	send(observer, "die"); await delay(3.7)
	var data = await sample_view("initial")
	check(data[observer].current and data[observer].ids.size() == players - 1, "dead player sees all living peers")
	if players == 4:
		var ids: Array = data[observer].ids
		var before: Dictionary = data[observer]
		op(observer, "orbit"); op(observer, "click", MOUSE_BUTTON_WHEEL_DOWN); await delay(.4)
		data = await sample_view("orbit_zoom")
		check(data[observer].target == before.target and data[observer].distance > before.distance and before.basis.distance_to(data[observer].basis) > .1, "mouse orbits and zooms same survivor")
		op(observer, "click", MOUSE_BUTTON_LEFT); await delay(.3)
		data = await sample_view("click_next"); check(data[observer].target == ids[1], "mouse selects another client")
		op(observer, "click", MOUSE_BUTTON_RIGHT); await delay(.3)
		data = await sample_view("click_previous"); check(data[observer].target == ids[0], "mouse cycles back")
		op(observer, "physical", KEY_BRACKETRIGHT); await delay(.3)
		data = await sample_view("physical_next"); check(data[observer].target == ids[1], "physical bracket reaches root despite player SubViewport")
		op(observer, "physical", KEY_PAGEDOWN); await delay(.3)
		data = await sample_view("page_next"); check(data[observer].target == ids[2], "PageDown switches to third survivor")
		op(observer, "physical", KEY_BRACKETLEFT); await delay(.3)
		data = await sample_view("physical_previous"); check(data[observer].target == ids[1], "physical previous switches back")
		send(int(ids[1]), "die"); await delay(.6)
		data = await sample_view("target_dies"); check(data[observer].target != ids[1] and data[observer].ids.size() == 2, "dead target automatically replaced")
		send(int(ids[1]), "revive"); await delay(.3)
	await choose(observer, 1)
	op(1, "inspect"); await delay(2)
	data = await sample_view("note")
	check(data[1].inspection and data[observer].active and not data[observer].inspection, "original note view relayed without opening spectator inventory/inspection")
	if DisplayServer.get_name() != "headless": check(data[observer].frames > 0 and data[observer].image, "GPU frame decoded and displayed on observer")
	await capture_group("note")
	op(observer, "local_read"); await delay(.5)
	data = await sample_view("local_priority"); check(not data[observer].image and data[observer].feed == 0, "own reading yields spectator overlay")
	send(observer, "close"); await delay(.7)
	op(1, "uninspect"); await delay(.5)
	data = await sample_view("note_closed"); check(not data[observer].active and not data[observer].image and data[observer].current, "closing note returns third person")
	op(1, "message"); await delay(1)
	data = await sample_view("text_first"); check(data[observer].text == data[1].source_text, "same actual translated HUD text")
	op(1, "next"); await delay(.5)
	data = await sample_view("text_second"); check(data[observer].text == data[1].source_text and data[1].ended == 0, "observer follows page without advancing callbacks")
	op(1, "next"); await delay(.5)
	data = await sample_view("text_done"); check(data[1].ended == 1 and data[observer].ended == 0 and not data[observer].active, "one reader callback, none on observer")
	send(observer, "revive"); await delay(.3)
	op(observer, "inspect"); await delay(.3); send(observer, "die"); await delay(.7)
	data = await sample_view("death_inspection"); check(data[observer].dead and not data[observer].inspection, "death closes original inspection")
	send(observer, "revive"); await delay(.3)
	op(observer, "inspect"); await delay(.2); op(observer, "despair"); await delay(.7); send(observer, "revive"); await delay(2.1)
	data = await sample_view("despair_revive"); check(not data[observer].dead and not data[observer].inspection and not data[observer].frozen and data[observer].blur < .01 and data[observer].up > .999, "special death and pending blur cannot break revived player")
	clear_dialogue.rpc()
	# Same Player.add_symbol entry used by the committed Anima purchase. This
	# fixture validates discovery fan-out, not purchase debit/quest completion.
	op(1, "grant_luna"); await delay(6)
	data = await sample_view("non_note_rune")
	for row in data.values(): check(row.lesson == "symbol:"+str(TransformationCircle.Symbol.LUNA) and row.symbols.has(TransformationCircle.Symbol.LUNA), "later non-note rune discovery gets individual presentation")
	clear_dialogue.rpc(); await delay(.4)
	if not await save_group(3) or not await restore_group(3, TUTORIAL): finish(false); return
	data = await sample_view("reload_clears_view"); for row in data.values(): check(row.feed == 0 and not row.active and not row.image, "load clears old spectator feed")
	for row in data.values(): check(row.seen.has("symbol:"+str(TransformationCircle.Symbol.LUNA)) and row.lesson == "", "non-note rune receipt survives reload")
	# Use an authored later-game focus anchor without advancing its quest.
	_fixture_entry.rpc("res://scenes/room.scn")
	if not check(await until(func(): return ready("res://scenes/room.scn"), 60), "declared room entry ready"): finish(false); return
	# Room normally owns its entry camera; explicitly select the Player view
	# for this isolated focus test. Do not claim the authored entry was played.
	clear_dialogue.rpc(); operation.rpc("view_fixture"); send(observer, "die"); await delay(3.7)
	await choose(observer, 1); op(1, "focus"); await delay(2)
	data = await sample_view("machine_focus"); check(data[1].focus and data[observer].active, "later laptop authored focus relayed")
	await capture_group("machine")
	op(1, "unfocus"); await delay(.5)
	data = await sample_view("machine_exit"); check(not data[observer].active and not data[observer].image, "machine exit restores third person")
	for source in ["Pickups/EventMessage", "Pickups/EventMessage2"]:
		var code: String = Util.World().get_node(source).message_code
		send(1, "lesson", source); await delay(.6)
		data = await sample_view("later_"+code)
		for row in data.values(): check(row.lesson == "message:"+code, "later original lesson appears independently on live/dead members " + code)
		clear_dialogue.rpc(); await delay(.4)
	send(observer, "revive"); await delay(.4)
	if not await save_group(4) or not await restore_group(4, "res://scenes/room.scn"): finish(false); return
	data = await sample_view("later_receipts")
	for row in data.values(): check(row.seen.has("message:room_crimson_hint") and row.seen.has("message:laptop_magnum_hint") and row.lesson == "", "later lesson receipts survive same-scene load")
	send(observer, "die"); await delay(3.7); operation.rpc("view_fixture"); await delay(.3)
	if players == 4:
		var leaving: int = roster[3]
		await choose(observer, leaving)
		send(leaving, "menu")
		check(await until(func(): return leaving not in multiplayer.get_peers(), 15), "watched player disconnects")
		players -= 1; roster.erase(leaving); await delay(.4)
		data = await sample_view("target_left"); check(data[observer].target != leaving and data[observer].ids.size() == 2, "disconnect releases target and stale frame")
	finish(not failed)
