extends RefCounted
## Source-only batch helper. Readiness of this exact loaded World, not just
## its scene path. Does not freeze, alter inventory, or commit story progress.

static func ready(session: Node, world: Node) -> bool:
	if not is_instance_valid(session) or not session.is_online(): return false
	if bool(session.get("_host_lost")): return false
	if not is_instance_valid(world) or not world is Scene or not world.is_inside_tree(): return false
	if not world.is_node_ready() or world != Util.World(): return false
	var player = Util.Player()
	if not is_instance_valid(player) or not world.is_ancestor_of(player): return false
	var saves = session.get_node_or_null("MPSaves")
	var barrier = session.get_node_or_null("SceneBarrier")
	if saves == null or barrier == null: return false
	if saves.saving() or saves.loading() or saves._failed_load: return false
	if not saves._local_load_ready or saves._notified_player != player: return false
	if barrier.is_waiting() or barrier._late_world == null: return false
	return barrier._late_world.get_ref() == world

static func blocked_by_other(world: Node, owner: Node) -> bool:
	if not is_instance_valid(world) or not world.is_inside_tree(): return true
	for group in ["CoopInventoryTransactions", "CoopNarrativeSequences"]:
		for service in world.get_tree().get_nodes_in_group(group):
			if service != owner and service.has_method("is_busy") and service.is_busy(): return true
	return false
