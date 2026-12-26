extends "res://scripts/coop/personal_servant.gd"
## The original dialogue reads the doorman's rotation. A different visitor
## or a restored scene may leave him facing the wrong way. Use the visitor's
## side of the authored doorway and keep the original admission checks.
var _crossing := false
func _ready() -> void:
	super()
	add_to_group("CoopInventoryTransactions")
func is_busy() -> bool: return _crossing
func has_active_transactions() -> bool: return _crossing
func can_restore_checkpoint() -> bool: return not _crossing
func _entering(player: Node3D) -> bool:
	var session := get_node_or_null("/root/MPSession")
	if session != null and session.is_online() and is_instance_valid(door_man_position_enter_ref) and is_instance_valid(door_man_position_exit_ref):
		var inside := door_man_position_enter_ref.global_position
		var outside := door_man_position_exit_ref.global_position
		var axis := outside - inside
		axis.y = 0.0
		var side := (player.global_position - (inside + outside) * 0.5).dot(axis)
		if not is_zero_approx(side): return side > 0.0
	return global_rotation_degrees == rotation_exit

func emit(command: String) -> void:
	if command == "talk" and servant_type in ["doorman","doorman2"]:
		if _crossing or Util.Player() == null: return
		global_rotation_degrees = rotation_exit if _entering(Util.Player()) else rotation_enter
	if command == "talk" and str(get_path()) == G.venue_entrance_servant_path and Util.World().scene_file_path == "res://scenes/venue/venue1.scn":
		Util.Player().coop_asked_venue_doorman = true
	if command != "enter_main_gate":
		super(command)
		return
	if _crossing: return
	var player = Util.Player()
	var world = Util.World()
	if player == null or player._dead: return
	var entering := _entering(player)
	_crossing = true
	var owns_freeze = not player.is_frozen()
	Util.screen_fade_in_out()
	if owns_freeze: player.freeze()
	Util.timer(self, 0.5, func():
		_crossing = false
		if world != Util.World() or not is_instance_valid(player) or player != Util.Player(): return
		if player._dead: return
		_has_properly_talked_to_player = true
		if entering:
			player.global_position = door_man_position_enter_ref.global_position
			global_rotation_degrees = rotation_enter
			if player._owl_abnormal_state == 0 and not Util.has_completed_effigy_quests(): player._owl_abnormal_state = 1
		else:
			player.global_position = door_man_position_exit_ref.global_position
			global_rotation_degrees = rotation_exit
		if owns_freeze: player.unfreeze())
