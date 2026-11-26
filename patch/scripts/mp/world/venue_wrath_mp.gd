extends "res://scripts/mp/npc/masked_wrath_mp.gd"
## Hotel and library TriggerAreas call emit directly, outside NetWorldState's Event hooks.
const Readiness = preload("res://scripts/coop/world_readiness.gd")
var _venue_pending := false
var _venue_failed := false
var _venue_nonce := ""
var _venue_seen := {}
var _venue_next_spawn := 0
var _venue_spawned := false
var _venue_deadline := 0
var _venue_was_online := false
var _venue_world: Node
func _ready():
	super()
	_venue_nonce = str(Time.get_ticks_usec()) + str(randi())
	_venue_was_online = net != null and net.online()
	_venue_world = get_parent()
	while _venue_world != null and not _venue_world is Scene: _venue_world = _venue_world.get_parent()
	add_to_group("CoopInventoryTransactions")
func is_busy() -> bool: return _venue_pending or _venue_failed
func requires_checkpoint() -> bool: return _venue_failed
func has_active_transactions() -> bool: return _venue_pending and not _venue_failed
func can_restore_checkpoint() -> bool: return _venue_failed or not _venue_pending
func _uses_spawn_trigger() -> bool:
	var world = Util.World()
	return world != null and world.scene_file_path.get_file().get_basename() in ["venue1_hotel", "venue1_hotel2", "venue1_library"]
func emit(command: String) -> void:
	if _venue_was_online and (net == null or not net.online() or bool(net.session().get("_host_lost"))): return
	if command != "spawn" or net == null or not net.online() or not _uses_spawn_trigger():
		super(command)
		return
	if _venue_pending or _venue_failed: return
	_venue_pending = true
	_venue_deadline = Time.get_ticks_msec() + 10000
	_venue_retry()
func _venue_retry() -> void:
	if not _venue_pending or _venue_failed: return
	if Time.get_ticks_msec() > _venue_deadline or not net.online():
		_venue_failed = true
		return
	var session = net.session()
	var world = Util.World()
	if Readiness.ready(session, world):
		var barrier = session.get_node("SceneBarrier")
		var epoch = barrier._epoch if net.is_host() else barrier._completed_epoch
		if net.is_host(): _venue_host_spawn(1, _venue_nonce, epoch, barrier._context)
		else: session.host_rpc(self, "_venue_request", [_venue_nonce, epoch, barrier._context])
	if _venue_pending: Util.timer(self, 0.5, _venue_retry)
@rpc("any_peer", "call_remote", "reliable")
func _venue_request(nonce: String, epoch: int, context: String) -> void:
	if net.is_host(): _venue_host_spawn(multiplayer.get_remote_sender_id(), nonce, epoch, context)
func _venue_host_spawn(peer: int, nonce: String, epoch: int, context: String) -> void:
	var session = net.session()
	var world = Util.World()
	if not _uses_spawn_trigger() or world != _venue_world or not world.is_ancestor_of(self) or not Readiness.ready(session, world): return
	var barrier = session.get_node("SceneBarrier")
	if epoch != barrier._epoch or context != barrier._context: return
	if peer != 1 and peer not in session.peers_in_scene(): return
	var receipt = str(peer) + "|" + nonce
	if not _venue_seen.has(receipt):
		var p = Util.Player() if peer == 1 else session.get_remote_players().get(peer)
		var trigger = world.get_node_or_null("NPCs/Normal/TriggerArea")
		if p == null or trigger == null or trigger.target != self or trigger.emit_output_entered != "spawn": return
		# Remote avatars live under MPSession. Their scene was checked above.
		if peer == 1 and (not world.is_ancestor_of(p) or p._dead): return
		if peer != 1 and (not p.is_inside_tree() or p.is_dead()): return
		var nearby := false
		for child in trigger.get_children():
			if child is CollisionShape3D and child.shape is BoxShape3D:
				var offset = child.to_local(p.global_position).abs()
				var half = child.shape.size * 0.5 + Vector3(3, 3, 3)
				if offset.x <= half.x and offset.y <= half.y and offset.z <= half.z: nearby = true
		if not nearby: return
		_venue_seen[receipt] = true
		var allowed = not _venue_spawned if trigger.oneshot else Time.get_ticks_msec() >= _venue_next_spawn
		if allowed:
			_venue_spawned = true
			_venue_next_spawn = Time.get_ticks_msec() + int(trigger.cooldown * 1000)
			# The original MP teleport chooses the engaged player's nearest mirror.
			if net.target == null:
				net.target = p
				net.target_peer = peer
			super.emit("spawn")
	if peer == 1: _venue_applied(nonce)
	else: session.scene_rpc_to(peer, self, "_venue_applied", [nonce])
@rpc("authority", "call_remote", "reliable")
func _venue_applied(nonce: String) -> void:
	if nonce == _venue_nonce:
		_venue_pending = false
		_venue_nonce = str(Time.get_ticks_usec()) + str(randi())
