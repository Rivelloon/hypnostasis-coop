extends "res://scripts/triggers/trigger_area.gd"

func mp_syncs_itself() -> void: pass

func _trigger_entered() -> void:
	var coop = get_node_or_null("/root/CoopAbyssTruth")
	if coop != null and coop.online(): coop.request(self)

