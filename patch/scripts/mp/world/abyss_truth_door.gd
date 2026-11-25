extends "res://scripts/mp/world/door_teleport_mp.gd"

func mp_syncs_itself() -> void: pass

func interact() -> void:
	var coop = get_node_or_null("/root/CoopAbyssTruth")
	if coop != null and coop.online(): coop.request(self)
	else: Util.simple_message("Co-op sequence is unavailable. Restore the party checkpoint.")

