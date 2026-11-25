extends "res://scripts/events/event_emit.gd"
## Only the two authored abyss2 release-button EventDisableAmbush roots.
## Wait for host arbitration before ANY following author event is activated.
var _was_online := false

func _ready() -> void:
	var session = get_node_or_null("/root/MPSession")
	_was_online = session != null and session.is_online()
	super()

func activate() -> void:
	var session = get_node_or_null("/root/MPSession")
	if _was_online and (session == null or not session.is_online()): return
	if session != null and bool(session.get("_host_lost")): return
	if session == null or not session.is_online():
		super()
		return
	if is_instance_valid(target) and target.has_method("request_release"):
		target.request_release()

func run_author_chain() -> void:
	if multiplayer.is_server(): super.activate()
