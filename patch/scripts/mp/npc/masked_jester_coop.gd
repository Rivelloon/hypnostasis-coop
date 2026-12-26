extends "res://scripts/mp/npc/masked_jester_mp.gd"

# The inherited multiplayer controller polls sanity and mirrors the haunt in
# physics, including when NPCBase skips movement because its player is far away.
func _schedule_wake_check() -> void:
	if _online():
		set_physics_process(true)
	else:
		super()

func _ready() -> void:
	super()
	add_to_group(&"coop_masked_jesters")

# The original sends an RPC directly to the joining player's temporary NPC.
# Wait for their first report in this world before sending the current target.
func _on_peer_entered_scene(id: int) -> void:
	if multiplayer.is_server():
		_reports.erase(id)
