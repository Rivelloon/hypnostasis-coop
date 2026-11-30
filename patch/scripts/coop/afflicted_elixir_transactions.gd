extends "res://scripts/coop/quest_consumption.gd"
const Readiness = preload("res://scripts/coop/world_readiness.gd")
const NPC_SCRIPT := "res://scripts/mp/world/afflicted_mp.gd"
const WALL := "ViewportContainer/Viewport/NavigationRegion3D/Map/sewer_straight6/hidden2"

static func install_afflicted(session: Node) -> Node:
	var root = session.get_tree().root
	var service = root.get_node_or_null("CoopAfflictedElixir")
	if service == null:
		service = load("res://scripts/coop/afflicted_elixir_transactions.gd").new()
		service.name = "CoopAfflictedElixir"
		service._session_ref = weakref(session)
		root.add_child(service)
	else:
		service._session_ref = weakref(session)
	return service

func _accepts_source(source: Node) -> bool:
	if not preload("res://scripts/coop/source_identity.gd").has(source, NPC_SCRIPT) or source.pose == "dead" or source.disable_interact or not is_instance_valid(source.hidden_wall): return false
	var world = source.get_parent()
	while world != null and not world is Scene: world = world.get_parent()
	return world != null and world.scene_file_path in ["res://scenes/sewer/sewer1.tscn", "res://scenes/sewer/sewer1.scn"] and str(world.get_path_to(source)) == "NPCs/afflicted" and source.hidden_wall == world.get_node_or_null(WALL)

func _item_names() -> Array: return ["elixir_green"]
func _capacity() -> int: return 1
func _committed_count() -> int: return int(_generator()._is_unlocked)
func _presentation_ms(_count: int) -> int: return 0
func _ready_for_network() -> bool:
	var source = _generator()
	return is_instance_valid(source) and source.is_node_ready() and not source.is_busy() and Readiness.ready(_session(), source._coop_world)
func _near(peer: int) -> bool: return _generator().coop_near(peer)

func _offer_reply(peer: int, token: String, available: bool) -> void:
	# Consent belongs to the player choosing Give, not an automatic teammate.
	super(peer, token, available and peer == int(_tx.get("requester", 0)))

func _apply_commit(token: String, _count: int, donor: String, requester: int, item_name: String) -> void:
	if item_name == "elixir_green": _generator().coop_commit(token, donor, requester)

@rpc("authority", "call_remote", "reliable")
func _released(token: String) -> void:
	super(token)
	if is_instance_valid(_generator()): _generator().coop_released(token)

func has_active_transactions() -> bool:
	var source = _generator()
	return super() or (is_instance_valid(source) and source.has_active_transactions())

func _process(delta: float) -> void:
	super(delta)
	# The original callback disables the NPC itself. Its persistent root service
	# must observe that real endpoint even after the NPC stops processing.
	if is_instance_valid(_generator()): _generator().coop_poll()

func _need_checkpoint() -> void:
	# Base commit/abort timeout can request recovery before the NPC watchdog.
	# Retire its active marker too, otherwise it would block the full restore.
	if is_instance_valid(_generator()): _generator()._coop_failed = true
	super()

func on_checkpoint_restored() -> void:
	if is_instance_valid(_generator()): _generator().coop_reset_volatile()
	super()

func _notice(reason: String) -> void:
	if Util.Player() == null: return
	var lines := {"busy":"请等队友载入或当前交互结束。", "full":"他已经收到绿药，无需再次交付。", "missing":"你没有可交付的绿药，或仍在整理背包。", "changed":"交付条件变化，已取消。", "cancelled":"已取消交付。", "timeout":"交付请求超时，请重试。", "refund_full":"原绿药保留待退回，请在背包腾出空间。", "refunded":"已退回你的原绿药。", "checkpoint":"绿药或开墙进度尚未确认，请全队读取合作检查点。"}
	Util.simple_message(str(lines.get(reason, reason)))
