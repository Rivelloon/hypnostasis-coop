extends "res://scripts/mp/npc/surgeon_mp.gd"
## The first player through the arena trigger can be a guest. The stock
## wake-up RPC animates the boss, while the scene's start event also enables
## its processing, closes the door and starts music on the entering client.

func boss_wakeup() -> void:
	if not _woke:
		super()

@rpc("authority", "call_remote", "reliable")
func _net_wakeup() -> void:
	if _woke: return
	var needs_arena_start := process_mode == Node.PROCESS_MODE_DISABLED
	super()
	if needs_arena_start and not dead():
		get_parent().emit("start")

