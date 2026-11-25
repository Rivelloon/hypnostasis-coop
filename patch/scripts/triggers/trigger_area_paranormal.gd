class_name TriggerAreaParanormal
extends TriggerArea

@export var event: Event

const NIGHTMARE_SCENE := "res://scenes/community_center/community_center1_alt.scn"
const NIGHTMARE_OUTPUTS := {
	"TriggerAreaParanormal1": "community_center1_alt_pos1",
	"TriggerAreaParanormal2": "community_center1_alt_pos2",
	"TriggerAreaParanormal3": "community_center1_alt_pos3",
}
const MPSession := preload("res://scripts/mp/session/mp_session.gd")
var _coop_pending := false
var _coop_context := ""
var _coop_retry := 0.0
var _coop_reserved := false
var _coop_uncertain := false
var _coop_query := false
var _coop_elapsed := 0.0
var _coop_waiters: Dictionary = {}

func _ready() -> void:
	super()
	add_to_group("CoopInventoryTransactions")

func is_busy() -> bool:
	if _coop_uncertain:
		return true
	if not _coop_pending or _disabled or not _coop_scope():
		return false
	if _party_down() or _other_recovery():
		_coop_reserved = false
		return false
	if _coop_reserved:
		return true
	if _coop_query:
		return false
	_coop_query = true
	var waiting := _other_action_busy()
	_coop_query = false
	if not waiting:
		_coop_reserved = true
	return _coop_reserved

func has_active_transactions() -> bool:
	return not _coop_uncertain and is_busy()

func requires_checkpoint() -> bool:
	return _coop_uncertain

func can_restore_checkpoint() -> bool:
	# No personal resource was changed: a complete world replacement is safe.
	# These transient nodes are discarded, not replayed into the restored world.
	return true

func _other_action_busy() -> bool:
	for group in ["CoopInventoryTransactions", "CoopNarrativeSequences"]:
		for other in get_tree().get_nodes_in_group(group):
			if other == self or other is TriggerAreaParanormal:
				continue
			if other.has_method("is_busy") and other.is_busy():
				return true
	return false

func _party_down() -> bool:
	var player = Util.Player()
	if player == null or not player.alive():
		return true
	var session := MPSession.current()
	if session != null:
		for remote in session.get_remote_players().values():
			if is_instance_valid(remote) and remote.visible and remote.is_dead():
				return true
	return false

func _other_recovery() -> bool:
	for other in get_tree().get_nodes_in_group("CoopInventoryTransactions"):
		if other != self and other.has_method("requires_checkpoint") and other.requires_checkpoint():
			return true
	return false

func _on_body_entered(body: Node3D):
	if not (body is Player) or _disabled:
		return
	if _coop_scope():
		_coop_pending = true
		_coop_retry = 0.0
		return
	super(body)
	if _cooldown <= 0 and event:
		event.activate()
		_cooldown = max(1, cooldown)
		Util.Player().set_sanity(Util.Player().get_sanity() - sanity_cost)

func _on_body_exited(body: Node3D):
	# The original base also disables a oneshot on exit. Until the host has
	# dispatched this encounter, exiting must not consume the shared trigger.
	if _coop_scope():
		return
	super(body)

func _process(delta: float) -> void:
	super(delta)
	if not _coop_pending:
		return
	if _disabled:
		_coop_pending = false
		_coop_reserved = false
		return
	if _coop_uncertain or not is_busy():
		return
	var context := _current_context()
	if context.is_empty():
		return
	if not _coop_context.is_empty() and context != _coop_context:
		_coop_pending = false
		return
	_coop_context = context
	_coop_elapsed += delta
	_coop_retry -= delta
	if _coop_retry > 0:
		return
	_coop_retry = 0.2
	if multiplayer.is_server():
		_coop_accept(1, context)
		if _coop_elapsed >= 8.0 and not _disabled:
			_coop_mark_uncertain(context)
	else:
		_coop_request.rpc_id(1, context)
		if _coop_elapsed >= 8.0:
			_coop_timeout.rpc_id(1, context)

func _coop_scope() -> bool:
	var session := MPSession.current()
	var world = Util.World()
	if session == null or not session.is_online() or world == null or not is_inside_tree():
		return false
	if world.scene_file_path != NIGHTMARE_SCENE or get_parent() != world:
		return false
	if not NIGHTMARE_OUTPUTS.has(String(name)) or emit_output_entered != NIGHTMARE_OUTPUTS[String(name)]:
		return false
	# These three authored nodes have no local presentation/sanity event.
	# Preserve the original branch for every other paranormal configuration.
	return target == world.get_node_or_null("NPCs/surgeon") and oneshot and persist and emit_output_exited.is_empty() \
		and event == null and event_entered == null and event_exited == null \
		and sanity_cost == 0 and trigger_delay_entered == 0 and not use_cooldown

func _current_context() -> String:
	if not _coop_scope() or get_tree().paused or _other_recovery():
		return ""
	var session := MPSession.current()
	var saves = session.get_node_or_null("MPSaves")
	var barrier = session.get_node_or_null("SceneBarrier")
	if saves == null or saves.loading() or saves.saving() or saves.part_pending() or saves.requires_checkpoint():
		return ""
	if barrier == null or barrier.is_waiting() or barrier._scene != NIGHTMARE_SCENE or session._my_scene != NIGHTMARE_SCENE:
		return ""
	if barrier._late_world == null or barrier._late_world.get_ref() != Util.World():
		return ""
	var epoch: int = barrier._epoch if multiplayer.is_server() else barrier._completed_epoch
	if epoch <= 0 or (multiplayer.is_server() and not barrier._released):
		return ""
	return "%s|%s|%d" % [barrier._scene, barrier._context, epoch]

@rpc("any_peer", "call_remote", "reliable")
func _coop_request(context: String) -> void:
	if multiplayer.is_server():
		_coop_accept(multiplayer.get_remote_sender_id(), context)

func _coop_accept(peer: int, context: String) -> void:
	if not multiplayer.is_server() or _coop_uncertain or context.is_empty() or context != _current_context():
		return
	var session := MPSession.current()
	var actor
	var pid: String = session.get_node("MPSaves").player_id_for_peer(peer)
	if peer == 1:
		actor = Util.Player()
		if actor == null or not actor.alive():
			return
	else:
		if peer not in session.peers_in_scene() or pid.is_empty():
			return
		var grant: Dictionary = session.get_node("CampaignAdmission")._grants.get(peer, {})
		if not grant.is_empty() and bool(grant.pending) and not bool(grant.arrived):
			return
		actor = session.get_remote_players().get(peer)
		if actor == null:
			return
	# Receipt registration is independent of pose freshness. A stale/missed
	# pose may request a common rewind after timeout, never a remote emit.
	if not _coop_waiters.has(peer) or _coop_waiters[peer].pid != pid:
		_coop_waiters[peer] = {"at": Time.get_ticks_msec(), "pid": pid}
	if peer != 1 and (not actor.visible or actor.is_dead() or actor._last_state_ms < 0 or Time.get_ticks_msec() - actor._last_state_ms > 1500):
		return
	if _party_down() or _other_action_busy():
		return
	if not _disabled:
		if not _actor_near_trigger(actor):
			return
		# Host invokes the same authored TriggerArea dispatch exactly once.
		# NPC snapshots carry the resulting position; never replay emit on clients.
		_trigger_entered()
		_coop_waiters.clear()
		var world_state = Util.World().get_node_or_null("NetWorldState")
		if world_state != null:
			world_state._queue_flush()
		print("COOP_NIGHTMARE_TRIGGER: ", name, " actor=", peer, " context=", context)
	if peer == 1:
		_coop_pending = false
	else:
		_coop_confirmed.rpc_id(peer, context)

@rpc("any_peer", "call_remote", "reliable")
func _coop_timeout(context: String) -> void:
	if not multiplayer.is_server() or context.is_empty() or context != _current_context():
		return
	var peer := multiplayer.get_remote_sender_id()
	if peer not in MPSession.current().peers_in_scene():
		return
	if _disabled:
		_coop_confirmed.rpc_id(peer, context)
	elif _coop_waiters.has(peer) and _coop_waiters[peer].pid == MPSession.current().get_node("MPSaves").player_id_for_peer(peer) \
		and Time.get_ticks_msec() - int(_coop_waiters[peer].at) >= 7500 and not _party_down() and not _other_action_busy():
		_coop_mark_uncertain(context)

func _coop_mark_uncertain(context: String) -> void:
	if not multiplayer.is_server() or _disabled or context != _current_context():
		return
	_coop_uncertain = true
	MPSession.current().scene_rpc(self, "_coop_recover", [context])
	print("COOP_NIGHTMARE_RECOVERY: ", name, " restore the common checkpoint")

@rpc("authority", "call_remote", "reliable")
func _coop_recover(context: String) -> void:
	if not context.is_empty() and context == _current_context() and not _disabled:
		_coop_uncertain = true

func _actor_near_trigger(actor: Node3D) -> bool:
	var collision = get_node_or_null("CollisionShape3D")
	if not collision is CollisionShape3D or not collision.shape is BoxShape3D:
		return false
	var feet: Vector3 = actor.global_position if actor is Player else actor._last_state_feet
	var local: Vector3 = collision.global_transform.affine_inverse() * feet
	var half: Vector3 = collision.shape.size * 0.5
	var height: float = actor.collision_standing.shape.height if actor is Player else actor.capsule_height()
	# Remote poses arrive separately from reliable trigger requests. Allow the
	# actual capsule plus a bounded movement margin, not arbitrary scene range.
	return absf(local.x) <= half.x + 1.15 and absf(local.z) <= half.z + 1.15 \
		and local.y <= half.y + 0.25 and local.y + height >= -half.y - 0.25

@rpc("authority", "call_remote", "reliable")
func _coop_confirmed(context: String) -> void:
	if context.is_empty() or context != _current_context():
		return
	_disabled = true
	_coop_pending = false
