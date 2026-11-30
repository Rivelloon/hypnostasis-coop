extends "res://scripts/coop/quest_consumption.gd"
## One root-persistent escrow owner per authored well; never rebind one well's
## uncertain consumption to another installation.
const Readiness = preload("res://scripts/coop/world_readiness.gd")
const MAP := "res://scenes/garden/garden1.scn"
const ADAPTER := "res://scripts/mp/world/rope_access_descent_mp.gd"
const WELLS := {"WellInteract1": "CoopRopeWell1", "WellInteract2": "CoopRopeWell2"}
var _well_path := ""

static func install_for_well(session: Node, source: Node) -> Node:
	var world = source.get_parent()
	while world != null and not world is Scene: world = world.get_parent()
	if world == null or world.scene_file_path != MAP: return null
	var path = str(world.get_path_to(source))
	if not WELLS.has(path): return null
	var root = session.get_tree().root
	var existing = root.get_node_or_null(WELLS[path])
	if existing != null:
		existing._session_ref = weakref(session)
		return existing
	var service = load("res://scripts/coop/rope_consumption.gd").new()
	service.name = WELLS[path]
	service._well_path = path
	service._session_ref = weakref(session)
	root.add_child(service)
	return service

func _item_names() -> Array: return ["tool_rope"]
func _capacity() -> int: return 1
func _committed_count() -> int: return 1 if _generator()._equipped_rope else 0
func _presentation_ms(_count: int) -> int: return 0
func _accepts_source(source: Node) -> bool:
	if not preload("res://scripts/coop/source_identity.gd").has(source, ADAPTER): return false
	var world = source.get_parent()
	while world != null and not world is Scene: world = world.get_parent()
	return world != null and world.scene_file_path == MAP and str(world.get_path_to(source)) == _well_path

func _ready_for_network() -> bool:
	var world = _world_ref.get_ref() if _world_ref != null else null
	return super() and Readiness.ready(_session(), world)

func _near(peer: int) -> bool:
	var source = _generator()
	if not is_instance_valid(source): return false
	# Both authored wells are native StaticBody3D with a Node-derived script.
	# Do not assume the script's declared base exports global_position.
	var anchor: Node3D = source if source is Node3D else source.rope
	var actor = Util.Player() if peer == multiplayer.get_unique_id() else _session().get_remote_players().get(peer)
	if not is_instance_valid(anchor) or not is_instance_valid(actor): return false
	if (peer == multiplayer.get_unique_id() and not actor.alive()) or (peer != multiplayer.get_unique_id() and actor.is_dead()): return false
	return actor.global_position.distance_to(anchor.global_position) < 6.0

func _notice(reason: String) -> void:
	var player = Util.Player()
	if player == null: return
	if reason == "missing":
		Util.simple_message(L10n.tr_prop("prop_rope_access_need_rope")); return
	if reason == "full":
		Util.simple_message(L10n.tr_prop("prop_rope_access_tied")); return
	var zh := {"busy": "请等待队友载入或当前物品操作结束。", "changed": "队伍状态变化，系绳已取消。", "cancelled": "已取消系绳。", "timeout": "系绳请求超时，未提交新的安装。", "refund_full": "原绳索保留待退回，请腾出2×2背包空间。", "refunded": "已退回原绳索。", "checkpoint": "系绳结果尚未确认，请全队读取合作检查点。"}
	var en := {"busy": "Wait for the party or current inventory operation.", "changed": "Party changed. Rope installation cancelled.", "cancelled": "Rope installation cancelled.", "timeout": "Rope installation timed out; no new installation was committed.", "refund_full": "Original rope held for refund. Make a 2x2 bag space.", "refunded": "Your original rope was returned.", "checkpoint": "Rope installation is unresolved. Reload a group checkpoint."}
	Util.simple_message(str((zh if TranslationServer.get_locale().begins_with("zh") else en).get(reason, reason)))
