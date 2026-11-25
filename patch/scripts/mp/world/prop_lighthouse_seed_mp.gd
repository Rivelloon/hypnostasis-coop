extends "res://scripts/props/prop_lighthouse_seed.gd"
const Readiness = preload("res://scripts/coop/world_readiness.gd")
## The seed is an existing shared keychain item. Only the host removes its
## copy; SharedProgress propagates that one removal before the state commit.
## Ordinary checkpoint restore keeps the author's planted => grown rule.
var _session: Node
var _epoch := ""
var _nonce := ""
var _nonces: Dictionary = {}
var _welcomed: Dictionary = {}
var _world: Node
var _joined := false
var _failed := false
var _busy := false
var _waiting: Array = []
var _revision := 0
var _poll := 0
var _expected_seed := -1
var _ack_pending := false
var _ack_deadline := 0

func _ready() -> void:
	super()
	_session = get_node_or_null("/root/MPSession")
	if _session == null or not _session.is_online(): return
	_world = get_parent()
	while _world != null and not _world is Scene: _world = _world.get_parent()
	add_to_group("CoopInventoryTransactions")
	_nonce = "%d-%08x" % [Time.get_ticks_usec(), randi()]
	_epoch = _nonce if multiplayer.is_server() else ""
	multiplayer.peer_disconnected.connect(_left)
	multiplayer.server_disconnected.connect(func(): _failed = true)
	_bind.call_deferred()

func _online() -> bool: return _session != null and _session.is_online()
func mp_syncs_itself() -> bool: return true
func is_busy() -> bool: return _online() and (_busy or _failed or not _joined)
func requires_checkpoint() -> bool: return _failed
func has_active_transactions() -> bool: return _busy and not _failed
func can_restore_checkpoint() -> bool: return true

func _bind() -> void:
	if _online() and multiplayer.is_server() and Readiness.ready(_session, _world): _joined = true

func _process(_delta: float) -> void:
	if _online() and _ack_pending and not _failed:
		_try_ack()
	# Our own keycount ACK is not the cohort completion boundary. A connected
	# member can fail to ACK; keep the host deadline alive after _ack_pending
	# becomes false and before the ordinary joined early return.
	if _online() and not _failed and multiplayer.is_server() and _busy and Time.get_ticks_msec() > _ack_deadline:
		_recover.rpc(_epoch)
		_recover(_epoch)
		return
	if not _online() or _failed or _joined or Time.get_ticks_msec() < _poll: return
	_poll = Time.get_ticks_msec() + 500
	if not Readiness.ready(_session, _world): return
	if multiplayer.is_server(): _bind()
	else: _hello.rpc_id(1, _nonce)

@rpc("any_peer", "call_remote", "reliable")
func _hello(nonce: String) -> void:
	if not multiplayer.is_server() or not _joined or _busy or nonce.is_empty() or nonce.length() > 100: return
	if not Readiness.ready(_session, _world): return
	var peer = multiplayer.get_remote_sender_id()
	if peer not in _session.peers_in_scene(): return
	if _nonces.get(peer, "") != nonce: _welcomed.erase(peer)
	_nonces[peer] = nonce
	_welcome.rpc_id(peer, nonce, _epoch, _seed_planted, tree.visible, _revision)

@rpc("authority", "call_remote", "reliable")
func _welcome(nonce: String, epoch: String, planted: bool, grown: bool, revision: int) -> void:
	if nonce != _nonce or _joined: return
	if not Readiness.ready(_session, _world): return
	_epoch = epoch
	_revision = revision
	_joined = true
	_apply_pose(planted, grown)
	_welcome_ack.rpc_id(1, _nonce, _epoch)

@rpc("any_peer", "call_remote", "reliable")
func _welcome_ack(nonce: String, epoch: String) -> void:
	var peer = multiplayer.get_remote_sender_id()
	if multiplayer.is_server() and epoch == _epoch and _world == Util.World() and _nonces.get(peer, "") == nonce:
		_welcomed[peer] = true

func emit(value: String) -> void:
	if _failed or (_session != null and bool(_session.get("_host_lost"))): return
	if not _online(): super(value); return
	if not _joined or _failed or _busy or value not in ["plant_seed", "grow_tree"]: return
	if not Readiness.ready(_session, _world) or Readiness.blocked_by_other(_world, self) or _session.is_travel_busy(): return
	if value == "plant_seed" and not _seed_planted and not Util.Player().has_item("unsettling_seed"):
		Util.multiple_messages([L10n.tr_prop("prop_lighthouse_dirt_patch_0"), L10n.tr_prop("prop_lighthouse_dirt_patch_1")])
		return
	if multiplayer.is_server(): _host_emit(1, _nonce, _epoch, value)
	else: _request.rpc_id(1, _nonce, _epoch, value)

@rpc("any_peer", "call_remote", "reliable")
func _request(nonce: String, epoch: String, value: String) -> void:
	if multiplayer.is_server(): _host_emit(multiplayer.get_remote_sender_id(), nonce, epoch, value)

func _host_emit(peer: int, nonce: String, epoch: String, value: String) -> void:
	if not _joined or _busy or _failed or epoch != _epoch: return
	if not Readiness.ready(_session, _world) or Readiness.blocked_by_other(_world, self) or _session.is_travel_busy(): return
	if peer != 1 and (peer not in _session.peers_in_scene() or _nonces.get(peer, "") != nonce or not _welcomed.has(peer)): return
	if value not in ["plant_seed", "grow_tree"]: return
	var saves = _session.get_node("MPSaves")
	var shared = _session.get_node("SharedProgress")
	if saves.saving() or saves.loading() or shared._restore_blocked(): return
	var actor = Util.Player() if peer == 1 else _session.get_remote_players().get(peer)
	if actor == null or (peer == 1 and not actor.alive()) or (peer != 1 and actor.is_dead()): return
	if value == "plant_seed":
		if (actor.global_position + Vector3.UP).distance_to(get_node("Node3D").global_position) > 4.0: return
		if _seed_planted:
			_message_to(peer, "prop_lighthouse_seed_planted")
			return
		if not Util.Player().has_item("unsettling_seed"): return
	else:
		var area = get_node("TriggerArea/CollisionShape3D")
		if not area.shape is BoxShape3D: return
		var local: Vector3 = area.to_local(actor.global_position + Vector3.UP)
		var half: Vector3 = area.shape.size * 0.5 + Vector3.ONE
		if abs(local.x) > half.x or abs(local.y) > half.y or abs(local.z) > half.z: return
		if not _seed_planted or tree.visible: return
	for member in _session.peers_in_scene():
		if not _welcomed.has(member): return
	_busy = true
	_waiting = _session.peers_in_scene().duplicate()
	_waiting.append(1)
	_revision += 1
	if value == "plant_seed":
		shared._flush_local(Util.Player())
		Util.Player().remove_item("unsettling_seed")
		shared._flush_local(Util.Player())
		_seed_planted = true
		_message_to(peer, "prop_lighthouse_you_planted")
	var remaining: int = int(shared._read_keychain(Util.Player()).get("unsettling_seed", 0))
	_commit.rpc(_epoch, _revision, _seed_planted, value == "grow_tree", value, remaining)
	_commit(_epoch, _revision, _seed_planted, value == "grow_tree", value, remaining)

func _message_to(peer: int, key: String) -> void:
	if peer == 1: _message(_epoch, key)
	else: _message.rpc_id(peer, _epoch, key)

@rpc("authority", "call_remote", "reliable")
func _message(epoch: String, key: String) -> void:
	if epoch == _epoch and key in ["prop_lighthouse_seed_planted", "prop_lighthouse_you_planted"]: Util.multiple_messages([L10n.tr_prop(key)])

func _apply_pose(planted: bool, grown: bool) -> void:
	_seed_planted = planted
	seed.visible = planted
	if grown: Util.enable(tree)
	else: Util.disable(tree)

@rpc("authority", "call_remote", "reliable")
func _commit(epoch: String, revision: int, planted: bool, grown: bool, operation: String, remaining: int) -> void:
	if epoch != _epoch or not _joined or (not multiplayer.is_server() and revision <= _revision): return
	_revision = revision
	_busy = true
	_apply_pose(planted, grown)
	if operation == "grow_tree": $AudioStreamPlayer3D.play()
	_expected_seed = remaining
	_ack_pending = true
	_ack_deadline = Time.get_ticks_msec() + 10000
	_try_ack()

func _try_ack() -> void:
	var shared = _session.get_node("SharedProgress")
	if shared._restore_blocked(): return
	if int(shared._read_keychain(Util.Player()).get("unsettling_seed", 0)) != _expected_seed:
		if Time.get_ticks_msec() > _ack_deadline:
			_failed = true
			if multiplayer.is_server(): _recover.rpc(_epoch)
			else: _failure.rpc_id(1, _epoch, _revision)
		return
	_ack_pending = false
	if multiplayer.is_server(): _host_ack(1, _epoch, _revision)
	else: _ack.rpc_id(1, _epoch, _revision)

@rpc("any_peer", "call_remote", "reliable")
func _failure(epoch: String, revision: int) -> void:
	if multiplayer.is_server() and epoch == _epoch and revision == _revision and multiplayer.get_remote_sender_id() in _waiting:
		_recover.rpc(_epoch)
		_recover(_epoch)

@rpc("any_peer", "call_remote", "reliable")
func _ack(epoch: String, revision: int) -> void:
	if multiplayer.is_server(): _host_ack(multiplayer.get_remote_sender_id(), epoch, revision)

func _host_ack(peer: int, epoch: String, revision: int) -> void:
	if epoch != _epoch or revision != _revision or peer not in _waiting: return
	_waiting.erase(peer)
	if _waiting.is_empty():
		_settled.rpc(epoch, revision)
		_settled(epoch, revision)

@rpc("authority", "call_remote", "reliable")
func _settled(epoch: String, revision: int) -> void:
	if epoch == _epoch and revision == _revision: _busy = false

func _left(peer: int) -> void:
	_nonces.erase(peer)
	_welcomed.erase(peer)
	if _busy and multiplayer.is_server():
		_recover.rpc(_epoch)
		_recover(_epoch)

@rpc("authority", "call_remote", "reliable")
func _recover(epoch: String) -> void:
	if epoch == _epoch: _failed = true
