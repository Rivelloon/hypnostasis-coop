extends "res://scripts/mp/npc/masked_jester_mp.gd"

# The inherited multiplayer controller polls sanity and mirrors the haunt in
# physics, including when NPCBase skips movement because its player is far away.
func _schedule_wake_check() -> void:
	if _online():
		set_physics_process(true)
	else:
		super()
