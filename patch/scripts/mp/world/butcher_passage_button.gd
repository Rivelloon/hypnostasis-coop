extends "res://scripts/mp/world/trigger_button_mp.gd"

# Keep the original doorway collider available after the guard steps away.
# His visible/disabled state already travels in world snapshots and old saves.
func _ready() -> void:
	super()
	_restore_interaction()

func load_vars(data) -> void:
	super(data)
	_restore_interaction()

func _restore_interaction() -> void:
	var session := MPSession.current()
	if session != null and session.is_online():
		process_mode = Node.PROCESS_MODE_PAUSABLE

func interact() -> void:
	var session := MPSession.current()
	if session != null and session.is_online() and is_instance_valid(target) and not target.visible and target.process_mode == Node.PROCESS_MODE_DISABLED:
		var player := Util.Player()
		if player != null and player.alive() and not player.is_frozen() and not player.is_reading_messages():
			target.emit("teleport")
		return
	super()
