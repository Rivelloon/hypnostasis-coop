extends Node
## Private independent map fixtures. These never produce campaign checkpoints.
var _enabled := false
var _scene := ""
var _started := false
var _finished := false
var _born := 0
var _rows: Dictionary = {}
var _count := 2

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--batch-map-wiring="):
			_enabled = true
			_scene = arg.trim_prefix("--batch-map-wiring=")
		if arg.begins_with("--coop-clients="):
			_count = int(arg.get_slice("=", 1)) + 1
	_born = Time.get_ticks_msec()
	set_process(_enabled)

func _process(_delta: float) -> void:
	if _finished: return
	if Time.get_ticks_msec() - _born > 180000:
		print("BATCH_MAP_RESULT FAIL timeout scene=", _scene)
		get_tree().quit(3)
		_finished = true
		return
	var session = get_node_or_null("/root/MPSession")
	if _started or session == null or not session.is_online() or not multiplayer.is_server(): return
	var world = Util.World()
	var barrier = session.get_node_or_null("SceneBarrier")
	if world == null or world.scene_file_path != _scene or get_tree().paused or barrier == null or barrier.is_waiting(): return
	if multiplayer.get_peers().size() != _count - 1: return
	_started = true
	_run.call_deferred()

func _run() -> void:
	print("BATCH_MAP_SCOPE independent fresh map entry; original engine and live networking; no route/quest/completion claim: ", _scene)
	await get_tree().create_timer(2.0, true).timeout
	_probe.rpc()
	var end = Time.get_ticks_msec() + 20000
	while _rows.size() < _count and Time.get_ticks_msec() < end:
		await get_tree().create_timer(0.1, true).timeout
	var ok = _rows.size() == _count
	var canonical: Dictionary = {}
	for peer in _rows:
		var row: Dictionary = _rows[peer]
		ok = ok and row.scene == _scene and row.player and row.locale == "zh_CN" and not row.paused and not row.barrier_waiting
		ok = ok and row.required_failures.is_empty()
		if canonical.is_empty(): canonical = row.exact
		else: ok = ok and canonical == row.exact
	var file = FileAccess.open("user://BATCH_MAP_AGGREGATE.json", FileAccess.WRITE)
	file.store_string(JSON.stringify({"scene": _scene, "members": _rows, "pass": ok}, "  "))
	_finish.rpc(ok)

@rpc("authority", "call_local", "reliable")
func _probe() -> void:
	var world = Util.World()
	var session = get_node_or_null("/root/MPSession")
	var player = Util.Player()
	var row: Dictionary = {"scene": world.scene_file_path if world != null else "", "player": player != null,
		"locale": TranslationServer.get_locale(), "paused": get_tree().paused,
		"barrier_waiting": session.get_node("SceneBarrier").is_waiting(), "exact": {}, "adapters": {}, "required_failures": []}
	if world != null:
		for node in world.find_children("*", "", true, false):
			var script: Script = node.get_script()
			if script != null and (script.resource_path.begins_with("res://scripts/mp/") or script.resource_path.begins_with("res://scripts/coop/")):
				row.adapters[str(world.get_path_to(node))] = script.resource_path
		var file = FileAccess.open("res://coop_batch_map_cases.json", FileAccess.READ)
		var cases = JSON.parse_string(file.get_as_text())
		var spec: Dictionary = cases.get(_scene, {})
		for path in spec.get("exact", {}):
			var node = world.get_node_or_null(path)
			var actual: String = node.get_script().resource_path if node != null and node.get_script() != null else "MISSING"
			row.exact[path] = actual
			if actual != spec.exact[path]: row.required_failures.append({"path": path, "expected": spec.exact[path], "actual": actual})
		for required in spec.get("required_adapters", []):
			if not required in row.adapters.values(): row.required_failures.append({"missing_adapter": required})
		if player != null:
			row.health = player.get_health()
			row.alive = player.alive()
			row.frozen = player.is_frozen()
			row.position = player.global_position
	var out = FileAccess.open("user://BATCH_MAP_LOCAL.json", FileAccess.WRITE)
	out.store_string(JSON.stringify(row, "  "))
	print("BATCH_MAP_SAMPLE ", JSON.stringify(row))
	if multiplayer.is_server(): _rows[1] = row
	else: _report.rpc_id(1, row)

@rpc("any_peer", "call_remote", "reliable")
func _report(row: Dictionary) -> void:
	if multiplayer.is_server() and multiplayer.get_remote_sender_id() in multiplayer.get_peers():
		_rows[multiplayer.get_remote_sender_id()] = row

@rpc("authority", "call_local", "reliable")
func _finish(ok: bool) -> void:
	_finished = true
	print("BATCH_MAP_RESULT ", "PASS" if ok else "FAIL", " scene=", _scene)
	await get_tree().create_timer(1.0, true).timeout
	get_tree().quit(0 if ok else 2)
