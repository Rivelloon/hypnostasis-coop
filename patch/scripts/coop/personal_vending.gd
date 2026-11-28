extends "res://scripts/props/prop_vending_machine.gd"

func _ready() -> void:
	super()
	if not inactive and event_loot!=null:
		var session=get_node_or_null("/root/MPSession")
		if session!=null and session.is_online():
			event_loot.set_script(preload("res://scripts/coop/personal_vending_loot.gd"))

func mp_syncs_itself() -> bool: return true
