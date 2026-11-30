extends "res://scripts/coop/quest_consumption.gd"
const Readiness = preload("res://scripts/coop/world_readiness.gd")
const NPC_SCRIPT := "res://scripts/mp/world/cultist_acolyte_mp.gd"

static func install_acolyte(session: Node) -> Node:
	var root = session.get_tree().root
	var service = root.get_node_or_null("CoopAcolyteRedElixir")
	if service == null:
		service = load("res://scripts/coop/acolyte_red_elixir_transactions.gd").new()
		service.name = "CoopAcolyteRedElixir"
		root.add_child(service)
	service._session_ref = weakref(session)
	return service

func _accepts_source(source: Node) -> bool:
	if not preload("res://scripts/coop/source_identity.gd").has(source, NPC_SCRIPT): return false
	var world: Node = source
	while world != null and not world is Scene: world = world.get_parent()
	if world == null: return false
	var expected = {"res://scenes/sewer/sewer2.tscn":"NPC/cultist", "res://scenes/sulfur_pit/sulfur_pit3.tscn":"NPCs/cultist"}
	return str(world.get_path_to(source)) == str(expected.get(world.scene_file_path, ""))
func _item_names() -> Array: return ["elixir_red"]
func _capacity() -> int: return 1
func _committed_count() -> int: return int(_generator()._has_consumed_red_elixir)
func _presentation_ms(_count: int) -> int: return 0
func _ready_for_network() -> bool:
	var source = _generator()
	return is_instance_valid(source) and source.is_node_ready() and Readiness.ready(_session(), source._coop_world)
func _near(peer: int) -> bool:
	return _generator().coop_can_give() and _generator().coop_near(peer)

# Original red-elixir choice spends the consenting player's item. Other peers
# still participate in readiness/terminal ACK, but never become automatic donors.
func _offer_reply(peer: int, token: String, available: bool) -> void:
	super(peer, token, available and peer == int(_tx.get("requester", 0)))

func _apply_commit(token: String, _count: int, donor: String, requester: int, item_name: String) -> void:
	if item_name != "elixir_red": return
	_generator().coop_red_commit(token, donor, requester)

# A detached NPC can remain alive in the world cache during a scene change.
func _current_acolyte() -> Node:
	var npc := _generator()
	if not is_instance_valid(npc) or not npc.is_inside_tree(): return null
	var world: Node = npc._coop_world
	if not is_instance_valid(world) or not world.is_inside_tree() or world != Util.World() or not world.is_ancestor_of(npc): return null
	return npc

@rpc("authority", "call_remote", "reliable")
func _released(token: String) -> void:
	super(token)
	var npc := _current_acolyte()
	if npc != null: npc.coop_red_released(token)

func _process(delta: float) -> void:
	super(delta)
	var npc := _current_acolyte()
	if npc != null: npc.coop_poll()

func _notice(reason: String) -> void:
	if Util.Player() == null: return
	var lines = {"busy":"请等队友载入或当前交互结束。", "full":"他已经收到红药，无需再次交付。", "missing":"你没有可交付的红药，或仍在整理背包。", "changed":"交付条件变化，已取消。", "cancelled":"已取消交付。", "timeout":"交付请求超时，请重试。", "refund_full":"原红药保留待退回，请在背包腾出空间。", "refunded":"已退回你的原红药。", "checkpoint":"红药交付结果尚未确认，请全队读取合作检查点。"}
	Util.simple_message(str(lines.get(reason, reason)))
