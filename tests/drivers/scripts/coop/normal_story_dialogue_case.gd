extends "res://scripts/coop/normal_beast_case.gd"
## Private four-player normal campaign. Stage map entry and the unlocked ladder;
## the Beast's death, persisted predicate, votes and HUD callbacks are real.
const ABYSS := "res://scenes/abyss/abyss4.tscn"

var ladder_world_id := 0

func _ready() -> void:
	if "--normal-story-four" not in OS.get_cmdline_user_args():
		set_process(false)
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	started = Time.get_ticks_msec()
	players = 4
	TranslationServer.set_locale("zh_CN")

func judge() -> Node:
	return get_node_or_null("/root/CoopJudgementSequence")

@rpc("authority", "call_local", "reliable")
func stage_ladder() -> void:
	var world = Util.World()
	ladder_world_id = world.get_instance_id()
	world._coop_branch = "ladder_drop"
	world._coop_gate_open = true
	world._coop_restore_geometry()
	var player = Util.Player()
	clear_dialogue()
	player.global_position = judge()._anchor("ascend").global_position + Vector3(0, 0.5, 1)
	player.set_physics_process(false)

@rpc("authority", "call_local", "reliable")
func open_ladder() -> void:
	judge()._anchor("ascend").interact()

@rpc("authority", "call_local", "reliable")
func vote_ladder() -> void:
	var key = InputEventKey.new()
	key.keycode = KEY_F6
	key.pressed = true
	judge()._input(key)

@rpc("authority", "call_local", "reliable")
func sample(id: int, label: String) -> void:
	var reader = get_node("/root/VenueStoryFixture")
	var h = Util.HUD()
	var p = Util.Player()
	var row := {"ok": false, "normal": Util.difficulty() == G.Difficulty.NORMAL}
	match label:
		"visage":
			for actor in get_tree().get_nodes_in_group("Persist"):
				if not actor.has_method("_build_talk_messages"): continue
				clear_dialogue()
				for choice in [0, 1, 2]:
					actor.emit("interact")
					await delay(0.2)
					if not await reader.advance_to_choice() or h._choice_events.size() != 3: break
					var reply = h._choice_events[choice]
					if choice < 2 and (not reply is EventMessage or reply.messages.is_empty()): break
					if not await reader.choose_original(choice): break
					if choice < 2 and (not p.is_reading_messages() or not await reader.finish_messages()): break
					row.ok = choice == 2
				break
		"alive", "dead":
			var dead := label == "dead"
			if await until(func(): return judge()._mode == "exit_reading" and p.is_reading_messages(), 8):
				row["messages"] = str(h.messages)
				row["branch"] = judge()._hard_policy
				row.ok = (row.branch == (1 if dead else 2)
					and h._use_choice == (not dead) and h.messages.size() == (4 if dead else 3))
		"cancelled":
			row.ok = await until(func(): return judge()._mode.is_empty() and not judge().requires_checkpoint() and not p.is_reading_messages() and not p.is_frozen() and Util.World().get_instance_id() == ladder_world_id, 5)
		"arrived":
			row.ok = get_tree().current_scene.scene_file_path == ENDING
	print("STORY_ENDPOINT ", label, " ", JSON.stringify(row))
	if multiplayer.is_server(): reports[1] = row
	else: report.rpc_id(1, id, row)

func all_checked(label: String) -> bool:
	var rows = await snap(label)
	return check(rows.size() == players and rows.values().all(func(row): return row.ok and row.normal), "four normal endpoints " + label)

@rpc("authority", "call_local", "reliable")
func answer_ladder(accept: bool) -> void:
	var reader = get_node("/root/VenueStoryFixture")
	if Util.HUD()._use_choice:
		check(await reader.advance_to_choice() and await reader.choose_original(0 if accept else 1), "answered ladder choice")
	else:
		check(accept and await reader.finish_messages(), "read farewell")

func begin_reading(dead: bool) -> bool:
	open_ladder.rpc_id(int(roster[2]))
	if not check(await until(func(): return judge()._mode == "voting", 15), "guest opened ladder and party received vote"): return false
	await delay(.3)
	vote_ladder.rpc()
	return await all_checked("dead" if dead else "alive")

func climb(dead: bool) -> bool:
	if not await enter(ABYSS): return false
	stage_ladder.rpc()
	await delay(1)
	var j = judge()
	if not check(await until(func(): return not j._blocked() and roster.all(func(peer): return j._near(peer, "ascend")), 15), "four members gathered at original ladder"): return false
	if not check(Util.has_defeated_dark_beast() == dead, "saved Beast state at ladder"): return false
	if not check(await until(func(): return saves()._shared().ready_for_checkpoint(), 15), "equipment delivery finished before ladder backup"): return false
	if not await save_group(3 if dead else 1): return false
	if not await begin_reading(dead): return false
	if not dead:
		for refusing_peer in [int(roster[1]), 1]:
			# One has accepted, two are still reading when the fourth declines.
			answer_ladder.rpc_id(int(roster[2]), true)
			if not check(await until(func(): return j._acks.size() == 1, 5), "first reader accepted"): return false
			answer_ladder.rpc_id(refusing_peer, false)
			if not await all_checked("cancelled") or not await begin_reading(false): return false
	for peer in roster.slice(0, 3):
		answer_ladder.rpc_id(int(peer), true)
	if not check(await until(func(): return j._acks.size() == 3, 5), "three completed; fourth reader pending"): return false
	await delay(2)
	if not check(j._mode == "exit_reading" and Util.World().scene_file_path == ABYSS, "party waits at ladder for last reader"): return false
	answer_ladder.rpc_id(int(roster[3]), true)
	if not check(await until(func(): return ready(ENDING), 60), "ending 3 after all four completed dialogue"): return false
	return await all_checked("arrived")

func run() -> void:
	roster = [1] + Array(multiplayer.get_peers())
	if not get_node("/root/CoopBootstrap").start_campaign(TUTORIAL) or not await until(func(): return ready(TUTORIAL), 80):
		finish(false); return
	stimulus.rpc("freeze")
	if not await enter(SULFUR) or not await all_checked("visage") or not await climb(false):
		finish(false); return
	# Restore the pre-ladder backup before diverging to defeat the Beast.
	if not await restore_group(1, ABYSS) or not await enter(HIGHWAY):
		finish(false); return
	beast_action.rpc("setup")
	await delay(.5)
	var beast = Util.World().get_node(BEAST)
	Util.World().get_node("NPCs/StaticBody3D2/EventProperties").activate()
	if not check(await until(func(): return beast._fight_started and not beast.sleep and not beast._invulnerable, 20), "Beast vulnerable after original fight start"):
		finish(false); return
	beast.take_damage(999999)
	if not check(await until(func(): return beast.dead(), 5), "Beast died through original damage handler"):
		finish(false); return
	await delay(3)
	beast_action.rpc("clean")
	await delay(.5)
	if not await save_group(2): finish(false); return
	var ok := await climb(true)
	finish(ok and not failed)
