extends "res://scripts/props/prop_puzzle_stele.gd"
## Keep the author's touch/Yes/No menu. Only its confirmed toggle is shared.
func _ready() -> void:
	super()
	# Persist the author's existing _activated field alongside symbol_state.
	# Adding the group is idempotent; no replacement save schema is needed.
	add_to_group("Persist")

func mp_syncs_itself() -> bool: return true

func emit(input: String) -> void:
	if control != null and control.has_method("coop_enabled") and control.coop_enabled():
		if input == "activate":
			control.coop_toggle(self)
			return
		if input == "touch" and not control.coop_can_touch(): return
	super(input)
