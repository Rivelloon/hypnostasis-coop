extends "res://scripts/mp/world/trigger_button_mp.gd"

# Keep the original doorway collider available after the guard steps away.
# His visible/disabled state already travels in world snapshots and old saves.
var _visitor: WeakRef

func _ready() -> void:
	super()
	add_to_group("CoopInventoryTransactions")
	_restore_interaction()

func load_vars(data) -> void:
	super(data)
	_restore_interaction()

func _restore_interaction() -> void:
	var session := MPSession.current()
	if session != null and session.is_online():
		process_mode = Node.PROCESS_MODE_PAUSABLE

# The stock guard freezes the visitor, moves them after the fade, and
# unfreezes them later. Do not checkpoint or travel halfway through it.
func is_busy() -> bool:
	var player = _visitor.get_ref() if _visitor != null else null
	if player != null and player == Util.Player() and player.alive() and (player.is_reading_messages() or player.is_frozen()):
		return true
	_visitor = null
	return false

func _process(delta) -> void:
	super(delta)
	if _visitor != null: is_busy()

func _admitted() -> bool:
	return is_instance_valid(target) and not target.visible and target.process_mode == Node.PROCESS_MODE_DISABLED

func _can_use() -> bool:
	var player := Util.Player()
	return is_inside_tree() and can_process() and is_instance_valid(target) and player != null and player.alive() and not player.is_frozen() and not player.is_reading_messages()

func _follow() -> void:
	_visitor = weakref(Util.Player())
	target.emit("teleport")

func interact() -> void:
	var session := MPSession.current()
	if session == null or not session.is_online():
		super()
		return
	if not _can_use(): return
	if _admitted():
		_follow()
		return
	var locks := session.get_node_or_null("TalkLocks")
	if locks != null and locks._pending.has(str(target.get_path())): return
	super()

# A client can receive the conversation grant after the previous visitor
# has opened the passage. Resolve it against the current guard state.
func _mp_stock_interact() -> void:
	if not _can_use(): return
	if _admitted():
		_follow()
		return
	_visitor = weakref(Util.Player())
	super()
