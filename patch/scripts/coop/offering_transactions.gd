extends "res://scripts/coop/quest_consumption.gd"
## The same escrow protocol as batteries/ropes, one fixed service per altar slot.
const MAP := "res://scenes/cave/arena_descension.tscn"
const ALTAR := "ViewportContainer/Viewport/NavigationRegion3D/altar"
const Readiness = preload("res://scripts/coop/world_readiness.gd")

static func install_slot(session: Node, index: int) -> Node:
	var root := session.get_tree().root
	var service_name := "CoopOfferingSlot%d" % (index + 1)
	var service := root.get_node_or_null(service_name)
	if service == null:
		service = load("res://scripts/coop/offering_transactions.gd").new()
		service.name = service_name
		root.add_child(service)
	service._session_ref = weakref(session)
	return service

func _accepts_source(source: Node) -> bool:
	if not preload("res://scripts/coop/source_identity.gd").has(source, "res://scripts/coop/offering_slot.gd"): return false
	var world: Node = source
	while world != null and not world is Scene: world = world.get_parent()
	return world != null and world.scene_file_path == MAP and str(world.get_path_to(source.altar)) == ALTAR and name == "CoopOfferingSlot%d" % (source.slot + 1)

func _item_names() -> Array:
	var source := _generator()
	return source.altar.available_items() if source != null else []

func _capacity() -> int: return 1
func _committed_count() -> int: return 1 if _generator().altar.has_offering[_generator().slot] else 0
func _presentation_ms(_count: int) -> int: return 0

func _ready_for_network() -> bool:
	var source := _generator()
	return source != null and source.is_node_ready() and Readiness.ready(_session(), source.altar._world)

func _apply_commit(token: String, count: int, donor: String, requester: int, item_name: String) -> void:
	_generator().altar.apply_offering(_generator().slot, item_name, token, donor)

func _near(peer: int) -> bool:
	var actor = Util.Player() if peer == multiplayer.get_unique_id() else _session().get_remote_players().get(peer)
	if not is_instance_valid(actor) or not is_instance_valid(_generator()): return false
	if (peer == multiplayer.get_unique_id() and not actor.alive()) or (peer != multiplayer.get_unique_id() and actor.is_dead()): return false
	return actor.global_position.distance_to(_generator().global_position) < 4.0

func _notice(reason: String) -> void:
	if Util.Player() == null: return
	if reason == "full": Util.simple_message(L10n.tr_prop("prop_offering_in_place")); return
	if reason == "missing": Util.simple_message(L10n.tr_prop("prop_offering_required")); return
	var messages := {
		"busy": "请等待队友载入或当前交互结束。",
		"changed": "队伍状态变化，献祭已取消。",
		"cancelled": "已取消献祭。",
		"timeout": "献祭请求超时，请稍后重试。",
		"refund_full": "原物品保留待退回，请在背包中腾出空间。",
		"refunded": "已退回原献祭物品。",
		"checkpoint": "献祭结果尚未确认，请全队读取合作检查点。"
	}
	Util.simple_message(str(messages.get(reason, reason)))
