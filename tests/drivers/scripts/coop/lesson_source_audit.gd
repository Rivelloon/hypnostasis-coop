extends Node
## Read exported scene metadata without instantiating gameplay or firing events.
var rows: Array = []
var visited: Dictionary = {}
var paths: Array = []

func _ready() -> void:
	if "--lesson-source-audit" in OS.get_cmdline_user_args(): _audit.call_deferred()

func _scan(state: SceneState, source: String) -> void:
	if state == null: return
	for i in range(state.get_node_count()):
		var instance := state.get_node_instance(i)
		if instance != null and not visited.has(instance.resource_path):
			visited[instance.resource_path] = true
			_scan(instance.get_state(), instance.resource_path)
		var row := {"scene":source,"node":str(state.get_node_path(i))}
		for j in range(state.get_node_property_count(i)):
			var key := str(state.get_node_property_name(i, j))
			var value = state.get_node_property_value(i, j)
			if key in ["message_code", "messages", "simple_message", "symbol", "subtitle_key"]: row[key] = value
			elif key in ["script", "note_data"] and value is Resource: row[key] = value.resource_path
			elif key in ["choice_events", "event_message_end", "auto_trigger_event"]: row[key] = str(value)
		if row.has("message_code") or row.has("messages") or row.has("symbol") or row.has("note_data"): rows.append(row)

func _collect(directory: String) -> void:
	for name in DirAccess.get_files_at(directory):
		var path := directory.path_join(name.trim_suffix(".remap"))
		if path.ends_with(".scn") or path.ends_with(".tscn"):
			if path not in paths: paths.append(path)
	for name in DirAccess.get_directories_at(directory): _collect(directory.path_join(name))

func _audit() -> void:
	_collect("res://scenes"); _collect("res://entities/notes")
	paths.sort()
	var failed: Array = []
	for path in paths:
		var scene = ResourceLoader.load(path, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE_DEEP)
		if scene == null: failed.append(path); continue
		_scan(scene.get_state(), path)
		scene = null
		await get_tree().process_frame
		print("LESSON_AUDIT_SCENE ", path)
	var file := FileAccess.open("user://lesson_sources.json", FileAccess.WRITE)
	file.store_string(JSON.stringify({"paths":paths, "rows":rows, "failed":failed}, "  "))
	print("LESSON_AUDIT_FINAL ", paths.size(), " scenes; ", rows.size(), " entries; failures=", failed)
	get_tree().quit(0 if failed.is_empty() else 2)
