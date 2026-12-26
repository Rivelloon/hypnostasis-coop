extends Node
## Private real lobby/ENet tests; never enters or edits a campaign.
const Lobby = preload("res://scripts/mp/ui/lobby_panel.gd")
var cap := 0
var steam_case := false
var reject_case := false
var failed := false
var replies: Dictionary = {}

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capacity="): cap = int(arg.get_slice("=", 1))
		if arg == "--capacity-steam": steam_case = true
		if arg == "--capacity-reject": reject_case = true
	if cap > 0: run.call_deferred()

func s() -> Node: return get_tree().root.get_node_or_null("MPSession")
func delay(seconds: float) -> void: await get_tree().create_timer(seconds, true).timeout
func check(ok: bool, label: String) -> bool:
	print("CAPACITY_CHECK ", "PASS " if ok else "FAIL ", label)
	failed = failed or not ok
	return ok
func until(predicate: Callable, seconds: float = 30) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000)
	while Time.get_ticks_msec() < end:
		if predicate.call(): return true
		await delay(.1)
	return false
func finish() -> void:
	print("CAPACITY_FINAL ", "FAIL" if failed else "PASS")
	get_tree().quit(2 if failed else 0)

@rpc("any_peer", "call_remote", "reliable")
func report(stage: String, ok: bool) -> void:
	if multiplayer.is_server(): replies[str(multiplayer.get_remote_sender_id()) + stage] = ok

@rpc("authority", "call_remote", "reliable")
func observe(expected: int, stage: String) -> void:
	check(s().player_limit() == expected, "guest adopts host limit " + str(expected))
	check(not s().set_player_limit(2).is_empty(), "guest cannot change room capacity")
	await occupied_ui(expected)
	report.rpc_id(1, stage, not failed)

func occupied_ui(expected: int) -> void:
	# Headless has no display-derived desktop resolution; set supported sizes.
	get_window().size = Vector2i(1280,720)
	Lobby.open(get_tree())
	await delay(.2)
	var panel = get_tree().root.get_node(Lobby.NODE_NAME)
	panel._lan_mode = true
	panel._refresh(true)
	if "--check-lobby-language" in OS.get_cmdline_user_args():
		await check_language(panel, expected)
	for bounds in [Vector2i(1280,720), Vector2i(1920,1080), Vector2i(1024,768)]:
		get_window().size = bounds
		panel._rescale(panel._scaling())
		await delay(.2)
		check(panel._capacity.disabled == (not multiplayer.is_server()), "occupied lobby selector permission")
		check(panel._capacity.get_selected_id() == expected, "occupied lobby selector reflects host")
		check(panel.get_viewport().get_visible_rect().encloses(panel._window.get_global_rect()), "occupied lobby fits " + str(bounds) + " rect=" + str(panel._window.get_global_rect()) + " viewport=" + str(panel.get_viewport().get_visible_rect()))
		check(panel._capacity_count.text == "%d / %d" % [multiplayer.get_peers().size() + 1, expected], "occupied lobby counter")
	panel._close()
	await delay(.1)

func verify_guests(expected: int, stage: String) -> void:
	await occupied_ui(expected)
	observe.rpc(expected, stage)
	check(await until(func():
		for id in multiplayer.get_peers():
			if not replies.has(str(id) + stage): return false
		return true), "all guests replied " + stage)
	for id in multiplayer.get_peers():
		check(replies.get(str(id) + stage, false), "guest checks " + stage)

@rpc("authority", "call_remote", "reliable")
func finish_guest() -> void:
	finish()

func run() -> void:
	check(await until(func(): return s() != null and s().can_connect_here()), "main menu ready")
	if steam_case:
		await steam_suite()
		finish()
		return
	if "--host" not in OS.get_cmdline_user_args():
		if reject_case:
			check(await until(func():return "full" in s().get_role(), 35), "over-capacity client receives full-room rejection")
			check(not s().is_online(), "rejected client never admitted")
			finish()
		else:
			await delay(100)
			check(false, "host did not finish")
			finish()
		return
	check(await until(func(): return s().is_online()), "host listening")
	check(s().player_limit() == 4, "default room capacity four")
	check(not s().set_player_limit(1).is_empty() and not s().set_player_limit(5).is_empty(), "invalid capacities rejected")
	Lobby.open(get_tree())
	await delay(.1)
	var panel = get_tree().root.get_node(Lobby.NODE_NAME)
	panel._capacity.item_selected.emit(cap - 2)
	check(s().player_limit() == cap, "actual lobby selector sets capacity " + str(cap))
	for bounds in [Vector2i(1280,720), Vector2i(1920,1080), Vector2i(1024,768)]:
		get_window().size = bounds
		panel._rescale(panel._scaling())
		await delay(.15)
		panel._window.position = Vector2(-3000,3000)
		panel._clamp_window()
		check(panel.get_viewport().get_visible_rect().encloses(panel._window.get_global_rect()), "lobby bounds " + str(bounds))
		check(panel._capacity.get_selected_id() == cap, "capacity survives UI rebuild")
	panel._close()
	check(await until(func(): return multiplayer.get_peers().size() == cap - 1 and s().player_limit_error().is_empty()), "selected number of guests admitted and bound")
	await verify_guests(cap, "initial")
	# Extra process starts at 10 s; keep this room full until rejection finishes.
	await delay(14)
	check(multiplayer.get_peers().size() == cap - 1, "extra client did not exceed room capacity")
	if cap > 2:
		check(not s().set_player_limit(cap - 1).is_empty(), "cannot shrink below current occupants")
	check(s().set_player_limit(4).is_empty(), "host increases limit in existing room")
	await verify_guests(4, "expanded")
	check(s().set_player_limit(cap).is_empty(), "host restores limit without kicking")
	await verify_guests(cap, "restored")
	finish_guest.rpc()
	await delay(.6)
	finish()

func steam_suite() -> void:
	var lobby = s().get_node("SteamLobby")
	if not check(await until(func():return lobby._steam != null, 15), "real Steam available"): return
	check(s().set_player_limit(2).is_empty(), "select two before creating Steam room")
	lobby.host()
	if not check(await until(func():return lobby.in_lobby() and s().is_online(), 30), "real Steam room created"): return
	check(lobby._steam.getLobbyMemberLimit(lobby.lobby_id) == 2, "Steam creates physical limit two")
	check(lobby.advertised_player_limit() == 2, "Steam advertises limit two")
	for value in [3, 4, 2]:
		check(s().set_player_limit(value).is_empty(), "real Steam change " + str(value))
		check(lobby._steam.getLobbyMemberLimit(lobby.lobby_id) == value, "Steam physical capacity updated")
		check(lobby.advertised_player_limit() == value and s().player_limit() == value, "Steam metadata and session agree")
	lobby.leave()
	check(not lobby.in_lobby() and not s().is_online(), "test Steam room left cleanly")

func check_language(panel: Node, expected: int) -> void:
	var was_host := multiplayer.is_server()
	var old_peers := multiplayer.get_peers()
	var original_locale := TranslationServer.get_locale()
	var friendly: bool = s().friendly_fire
	var was_choosing: bool = panel._choosing
	panel._address_input.text = "192.168.1.55"
	panel._address_input.text_changed.emit(panel._address_input.text)
	if was_host: panel._start()
	for index in [0, 1]:
		panel._language_picker.item_selected.emit(index)
		await delay(0.15)
		for pair in Lobby.Admission.ADMISSION_REASONS.values():
			for incoming in pair:
				for prefix in ["", "LAN connection rejected: ", "host · LAN connection rejected: ", "Co-op connection rejected: "]:
					check(panel._localized(prefix + incoming).ends_with(pair[index]), "admission reason uses lobby language")
		check(panel._localized("LAN connection rejected: The co-op team is full (4 players maximum).") == ("局域网连接被拒绝。队伍已满。" if index == 0 else "LAN connection rejected: The co-op team is full (4 players maximum)."), "LAN rejection localized")
		check(panel._language_picker.selected == index, "picker reflects local choice")
		check(panel._team_rule.text == ("多人设置 · 友军伤害" if index == 0 else "Multiplayer settings · Friendly fire"), "friendly fire text localized")
		check(panel._connection_mode.get_item_text(1) == ("局域网 / IP 直连" if index == 0 else "LAN / direct IP"), "connection mode localized")
		check(panel._address_input.text == "192.168.1.55", "address retained")
		check(s().player_limit() == expected and s().friendly_fire == friendly and multiplayer.get_peers() == old_peers, "session and rules retained")
		if was_host:
			check(panel._choosing and panel._friends_header.text == ("选择战役" if index == 0 else "Choose a game"), "campaign choice stays open")
			check(panel._friends.get_child(0).text == ("新游戏" if index == 0 else "New game"), "campaign action translated")
		else:
			check(panel._capacity.tooltip_text == ("只有房主可以设置人数上限；连接期间请稍候。" if index == 0 else "Only the host can set the player limit. Wait until connected."), "guest permission explanation localized")
		check(panel._save_title("Tutorial|00:30|2026|0").ends_with("[普通]" if index == 0 else "[Normal]"), "local save difficulty label")
		check(panel._save_title("[Tutorial] 00:30 [Hard]").ends_with("[困难]" if index == 0 else "[Hard]"), "legacy save difficulty label")
		check(TranslationServer.get_locale() == original_locale, "base game locale unaffected")
	if was_host and not was_choosing: panel._back()
	var sample = panel._person_row(0, "房主", "(host)")
	panel._localize_controls(sample)
	check(sample.get_child(1).text == "房主" and sample.get_child(2).text == "(host)", "literal nickname preserved")
	sample.free()
	var reopened := Lobby.new()
	reopened._load_language()
	check(reopened._language == "en", "new panel reads saved local language")
	reopened.free()
