extends RefCounted

const MPSession := preload("res://scripts/mp/session/mp_session.gd")

static func needed() -> bool:
	var session: Node = MPSession.current()
	# Keep the gate with one connected player too: saving/downed checks still
	# apply, and a disconnected friend must never silently authorize a door.
	return session != null and session.is_online()

static func door_needs(door: Node) -> bool:
	# Original story confirmation is handled before handle_teleport(). It is
	# not the other players' consent, so do not exempt those special doors.
	return needed() and not door.destination_scene.is_empty() \
		and ResourceLoader.exists(door.destination_scene)

static func ask(asker: Node, on_yes: Callable, destination_hint: String = "") -> void:
	var session: Node = MPSession.current()
	if session == null or not session.is_online():
		if on_yes.is_valid():
			on_yes.call()
		return
	var coordinator: Node = session.get_node_or_null("TravelCoordinator")
	if coordinator == null:
		# Fail closed; the old implementation only asked the initiating player.
		Util.simple_message("Co-op travel is unavailable. Return to the lobby and reconnect.")
		return
	if destination_hint == "" and "destination_scene" in asker:
		destination_hint = str(asker.get("destination_scene"))
	coordinator.request(asker, on_yes, destination_hint)
