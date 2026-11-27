extends Node
## Private opt-in first step of the consolidated batch. No scene progression,
## inventory manipulation, or production entry-point behavior.
func _ready() -> void:
	if "--coop-source-audit" in OS.get_cmdline_user_args():
		_audit.call_deferred()

func _audit() -> void:
	var input := FileAccess.open("res://coop_source_audit_paths.json", FileAccess.READ)
	if input == null:
		push_error("COOP_SOURCE_AUDIT missing frozen path manifest")
		get_tree().quit(2)
		return
	var paths = JSON.parse_string(input.get_as_text())
	if not paths is Array:
		push_error("COOP_SOURCE_AUDIT malformed frozen path manifest")
		get_tree().quit(2)
		return
	var accepted := 0
	var rejected: Array = []
	for path in paths:
		if not path is String or not path.ends_with(".gd") or not (path.begins_with("res://scripts/") or path == "res://addons/proton_scatter/src/common/scatter_util.gd"):
			rejected.append(str(path))
			continue
		# Loading compiles each override and its referenced scripts, without
		# instantiating every NPC/prop outside its authored scene.
		var script = ResourceLoader.load(path, "GDScript")
		if script == null or not script is GDScript or not script.can_instantiate():
			rejected.append(path)
			print("COOP_SOURCE_AUDIT REJECT ", path)
		else:
			accepted += 1
	print("COOP_SOURCE_AUDIT RESULT ", JSON.stringify({"accepted": accepted, "rejected": rejected}))
	# Caller must additionally inspect the engine log for Script/Parse errors;
	# this is load acceptance only, never gameplay or network acceptance.
	get_tree().quit(0 if rejected.is_empty() else 2)
