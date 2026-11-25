extends "res://scripts/npc/masked_sorrow.gd"
## NWS already shares the original Persist question/leave flags. Only protect
## the personal completion reading and fade from save/travel cutting its callback.
var _completion_pending := false
var _leave_running := false
func _ready() -> void:
	super()
	add_to_group("CoopInventoryTransactions")
func is_busy() -> bool:
	# The author's completion flag is already committed before these final lines.
	# A reader who dies need not resume a discarded HUD queue after rescue.
	if _completion_pending and _reader_lost(): _completion_pending = false
	return _completion_pending or _leave_running
func _reader_lost() -> bool:
	var player = Util.Player()
	return player == null or player._dead
func has_active_transactions() -> bool: return is_busy() and not _reader_lost()
func can_restore_checkpoint() -> bool: return not is_busy() or _reader_lost()
func _handle_completion() -> void:
	_completion_pending = true
	super()
func emit(command: String) -> void:
	if command != "leave":
		super(command)
		return
	if _leave_running: return
	_leave_running = true
	var player = Util.Player()
	var world = Util.World()
	var owns_freeze = player != null and not player._dead and not player.is_frozen()
	if owns_freeze:
		player.freeze()
		Util.HUD().screen_fade_in_out()
	Util.timer(self, 0.5, func():
		if world != Util.World(): return
		Util.disable(self)
		if owns_freeze and is_instance_valid(player) and player == Util.Player() and not player._dead: player.unfreeze()
		_leave_running = false
		_completion_pending = false)
