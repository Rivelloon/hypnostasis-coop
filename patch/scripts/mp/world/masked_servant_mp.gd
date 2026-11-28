extends "res://scripts/coop/personal_servant.gd"
## Preserve each visitor's original invitation/contraband check and direction.
## Only bind the half-second gate callback to its original World and Player.
var _crossing := false
func _ready() -> void:
	super()
	add_to_group("CoopInventoryTransactions")
func is_busy() -> bool: return _crossing
func has_active_transactions() -> bool: return _crossing
func can_restore_checkpoint() -> bool: return not _crossing
func emit(command: String) -> void:
	if command == "talk" and str(get_path()) == G.venue_entrance_servant_path and Util.World().scene_file_path == "res://scenes/venue/venue1.scn":
		Util.Player().coop_asked_venue_doorman = true
	if command != "enter_main_gate":
		super(command)
		return
	if _crossing: return
	var player = Util.Player()
	var world = Util.World()
	if player == null or player._dead: return
	_crossing = true
	var owns_freeze = not player.is_frozen()
	Util.screen_fade_in_out()
	if owns_freeze: player.freeze()
	Util.timer(self, 0.5, func():
		if world != Util.World() or not is_instance_valid(player) or player != Util.Player(): return
		_crossing = false
		if player._dead: return
		_has_properly_talked_to_player = true
		if global_rotation_degrees == rotation_exit:
			player.global_position = door_man_position_enter_ref.global_position
			global_rotation_degrees = rotation_enter
			if player._owl_abnormal_state == 0 and not Util.has_completed_effigy_quests(): player._owl_abnormal_state = 1
		else:
			player.global_position = door_man_position_exit_ref.global_position
			global_rotation_degrees = rotation_exit
		if owns_freeze: player.unfreeze())
