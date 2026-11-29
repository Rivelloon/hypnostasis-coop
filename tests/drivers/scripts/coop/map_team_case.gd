extends "res://scripts/coop/full_campaign_material_fixture.gd"
# Isolated real ENet + original map UI. Positions/names/life flags are controlled
# fixtures; this does not claim a natural campaign or cross-PC visual acceptance.
const GARDEN := "res://scenes/garden/garden1.scn"
var marker: MapPlayerMarker
var answers: Dictionary = {}
var previous_positions: Dictionary = {}

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	started = Time.get_ticks_msec()
	if "--map-team-case" not in OS.get_cmdline_user_args(): set_process(false); return
	case_name = "map-team"
	players = 4

@rpc("any_peer", "call_remote", "reliable")
func ack(stage: String, ok: bool) -> void:
	if multiplayer.is_server(): answers[str(multiplayer.get_remote_sender_id()) + stage] = ok
func acknowledge(stage: String) -> void:
	if multiplayer.is_server(): answers["1" + stage] = not failed
	else: ack.rpc_id(1, stage, not failed)
func wait_all(stage: String) -> bool:
	var got := await until(func():
		for id in roster:
			if not answers.has(str(id) + stage): return false
		return true, 20)
	if not check(got, "all endpoints " + stage): return false
	for id in roster: check(answers[str(id) + stage], "endpoint " + str(id) + " " + stage)
	return not failed

@rpc("authority", "call_local", "reliable")
func open_map() -> void:
	var p := Util.Player()
	p.set_physics_process(false)
	var note: NoteData = load("res://resources/notes/note_garden_map.tres")
	p.add_note(note)
	p.inspect(note)
	await delay(0.4)
	var markers := p.hud.inspection.find_children("*", "MapPlayerMarker", true, false)
	check(markers.size() == 1, "original inspection attaches one map marker")
	if markers.size() == 1:
		marker = markers[0]
		print("MAP_TEAM_UI original size=", marker.size, " parent=", marker.get_parent().size, " viewport=", get_viewport().size, " display=", DisplayServer.get_name())
		if DisplayServer.get_name() == "headless" and (marker.size.x <= 0 or marker.size.y <= 0):
			# Dummy rendering may leave TextureRect/AspectRatioContainer unlaid-out.
			# Declared UI geometry fixture, not proof of rendered pixel placement.
			marker.get_parent().size = Vector2(960, 556)
			marker.size = Vector2(960, 556)
			print("MAP_TEAM_UI headless geometry fixture 960x556")
	acknowledge("open")

@rpc("authority", "call_local", "reliable")
func verify(stage: String) -> void:
	if marker == null: check(false,"missing original overlay"); acknowledge(stage); return
	marker._refresh_team()
	var entries := marker.team_entries()
	check(entries.size() == 4, "four live map entries " + stage)
	check(marker._labels.size() == 4, "four name labels " + stage)
	var ids: Array = []
	for row in entries:
		ids.append(row.id)
		check(not str(row.name).is_empty(), "nonempty roster name")
		if marker._labels.has(row.id): check(marker._labels[row.id].text.begins_with(str(row.name)), "literal Chinese/name text")
		if stage == "move" and previous_positions.has(row.id):
			check(row.position.distance_to(previous_positions[row.id]) > 1.0, "live position refresh")
		previous_positions[row.id] = row.position
	check(ids.has(multiplayer.get_unique_id()), "self included on host and clients")
	for i in marker._markers.size():
		var rect: Rect2 = marker._markers[i].rect
		check(Rect2(Vector2.ZERO, marker.size).encloses(rect), "name inside map")
		for j in range(i): check(not rect.intersects(marker._markers[j].rect), "nearby names do not overlap")
	print("MAP_TEAM_ROWS ",stage," ",JSON.stringify(entries))
	acknowledge(stage)

@rpc("authority", "call_local", "reliable")
func move_team() -> void:
	Util.Player().global_position += Vector3(3,0,1)

@rpc("authority", "call_local", "reliable")
func edge_checks() -> void:
	var s := session()
	var id: int = s.get_remote_players().keys()[0]
	var remote = s.get_remote_players()[id]
	var region: String = remote.get_meta("coop_map_region", "")
	remote.set_meta("coop_map_region", "other_map_sheet")
	check(marker.team_entries().size() == 3, "other sheet excluded, not projected onto wrong map")
	remote.set_meta("coop_map_region", region)
	var stamp: int = remote._last_state_ms
	remote._last_state_ms = Time.get_ticks_msec() - 4000
	check(marker.team_entries().size() == 3, "stale pose hidden")
	remote._last_state_ms = stamp
	var was: bool = remote.is_dead()
	remote.set_dead(true)
	marker._refresh_team()
	check(marker.team_entries().size() == 4 and "倒地" in marker._labels[id].text, "downed teammate retained and labelled")
	remote.set_dead(was)
	var scene: String = remote.get_meta("coop_map_scene", "")
	remote.set_meta("coop_map_scene", "")
	marker._refresh_team()
	check(not marker._labels.has(id), "transition clears stale name and marker")
	remote.set_meta("coop_map_scene", scene)
	var diff = Util._difficulty
	Util._difficulty = G.Difficulty.HARD
	marker._refresh_team()
	check(marker._markers.is_empty(), "hard difficulty retains no-location rule")
	Util._difficulty = diff
	marker._refresh_team()
	# Explicit edge/crowding geometry independent of world positions.
	var placed: Array[Rect2] = []
	for i in 4:
		var rect := marker._label_rect(marker.size - Vector2.ONE, Vector2(220,30), 25, placed)
		for other in placed: check(not rect.intersects(other), "four corner labels avoid overlap")
		placed.append(rect)
	acknowledge("edges")

func run() -> void:
	roster = [1]
	roster.append_array(multiplayer.get_peers())
	roster.sort()
	if not check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL), "tutorial boot"): finish(false); return
	if not check(await until(func():return ready(TUTORIAL),80), "initial checkpoint ready"): finish(false); return
	_fixture_entry.rpc(GARDEN)
	if not check(await until(func():return ready(GARDEN),90), "four original-map endpoints ready"): finish(false); return
	var board := session().get_node("Scoreboard")
	for i in roster.size(): board._register(roster[i], ["地图房主", "小伙伴甲", "小伙伴乙", "[测试]中文长名字"][i])
	await delay(2)
	open_map.rpc()
	if not await wait_all("open"): finish(false); return
	verify.rpc("initial")
	if not await wait_all("initial"): finish(false); return
	move_team.rpc()
	await delay(1)
	verify.rpc("move")
	if not await wait_all("move"): finish(false); return
	edge_checks.rpc()
	if not await wait_all("edges"): finish(false); return
	finish(not failed)
