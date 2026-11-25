extends "res://scripts/triggers/trigger_interact.gd"
## Only the three original garden corpse readers feeding the shared ten-person
## reward. Keep their personal messages; commit each original one-shot chain once.
const Ready = preload("res://scripts/coop/world_readiness.gd")
var _session: Node
var _world: Node
var _nonce := ""
var _epoch := ""
var _peers := {}
var _offered := {}
var _requested := false
var _local_sent := false
var _queued := false
var _waiting: Array = []
var _failed := false
var _hello_at := 0

func _ready() -> void:
	super()
	_session = get_node_or_null("/root/MPSession")
	_world = get_parent()
	while _world != null and not _world is Scene: _world = _world.get_parent()
	_nonce = str(Time.get_ticks_usec()) + str(randi())
	_epoch = _nonce if _online() and multiplayer.is_server() else ""
	_world.get_node("NetWorldState")._mark_runs_everywhere(auto_trigger_event)
	add_to_group("CoopInventoryTransactions")
	multiplayer.server_disconnected.connect(func(): _failed = true)
	multiplayer.peer_disconnected.connect(func(peer):
		_peers.erase(peer)
		if _queued or peer in _waiting: _failed = true
	)

func _online() -> bool: return is_instance_valid(_session) and _session.is_online()
func is_busy() -> bool: return _failed or _requested or _queued or not _waiting.is_empty()
func requires_checkpoint() -> bool: return _failed
func can_restore_checkpoint() -> bool: return _failed or not is_busy()
func has_active_transactions() -> bool: return is_busy() and not _failed

func interact():
	if not _online():
		if not _failed: super()
		return
	if _failed: return
	# Original TriggerInteract still renders exactly the actor's own text.
	var original = auto_trigger_event
	auto_trigger_event = null
	super()
	auto_trigger_event = original
	if not original._disabled and not _requested:
		_requested = true
		_local_sent = false

func _process(_delta: float) -> void:
	if not _online() or _failed or not Ready.ready(_session, _world): return
	if multiplayer.is_server():
		if _epoch == "": _epoch = _nonce
		if _requested and not _local_sent:
			_queued = true
			_local_sent = true
		if not _queued or not _waiting.is_empty(): return
		for peer in _session.peers_in_scene():
			if not _peers.has(peer): return
		_queued = false
		_waiting = _session.peers_in_scene().duplicate()
		_waiting.append(1)
		for peer in _waiting.duplicate():
			_send(peer, "_commit", [_nonce if peer == 1 else _peers[peer], _epoch])
	elif _epoch == "" and Time.get_ticks_msec() >= _hello_at:
		_hello_at = Time.get_ticks_msec() + 500
		_session.host_rpc(self, "_hello", [_nonce])
	elif _requested and not _local_sent:
		_local_sent = true
		_session.host_rpc(self, "_request", [_nonce, _epoch])
		# Keep busy until the original chain and everyone's ACK finish.
		set_process(false)

@rpc("any_peer", "call_remote", "reliable")
func _hello(nonce: String) -> void:
	if not multiplayer.is_server() or not Ready.ready(_session, _world): return
	var peer = multiplayer.get_remote_sender_id()
	if peer not in _session.peers_in_scene(): return
	_offered[peer] = nonce
	_send(peer, "_welcome", [nonce, _epoch])
@rpc("authority", "call_remote", "reliable")
func _welcome(nonce: String, epoch: String) -> void:
	if nonce != _nonce or _epoch != "": return
	_epoch = epoch
	_session.host_rpc(self, "_hello_ack", [_nonce, _epoch])
@rpc("any_peer", "call_remote", "reliable")
func _hello_ack(nonce: String, epoch: String) -> void:
	if not multiplayer.is_server() or _failed or epoch != _epoch: return
	var peer = multiplayer.get_remote_sender_id()
	if peer in _session.peers_in_scene() and _offered.get(peer, "") == nonce:
		_peers[peer] = nonce
		_offered.erase(peer)
@rpc("any_peer", "call_remote", "reliable")
func _request(nonce: String, epoch: String) -> void:
	if not multiplayer.is_server() or _failed or epoch != _epoch: return
	var peer = multiplayer.get_remote_sender_id()
	if peer in _session.peers_in_scene() and _peers.get(peer, "") == nonce: _queued = true
@rpc("authority", "call_remote", "reliable")
func _commit(nonce: String, epoch: String) -> void:
	if nonce != _nonce or epoch != _epoch or _failed: return
	_requested = true
	_local_sent = true
	# Author one_shot handles repeat requests without another contribution.
	auto_trigger_event.activate()
	if multiplayer.is_server(): _ack_local(1, epoch)
	else: _session.host_rpc(self, "_ack", [epoch])
@rpc("any_peer", "call_remote", "reliable")
func _ack(epoch: String) -> void:
	if multiplayer.is_server(): _ack_local(multiplayer.get_remote_sender_id(), epoch)
func _ack_local(peer: int, epoch: String) -> void:
	if epoch != _epoch or peer not in _waiting: return
	_waiting.erase(peer)
	if _waiting.is_empty():
		for member in _session.peers_in_scene(): _send(member, "_settled", [_peers[member], epoch])
		_settled(_nonce, epoch)
@rpc("authority", "call_remote", "reliable")
func _settled(nonce: String, epoch: String) -> void:
	if nonce == _nonce and epoch == _epoch:
		_requested = false
		_local_sent = false
		set_process(true)
func _send(peer: int, method: StringName, args: Array) -> void:
	if peer == multiplayer.get_unique_id(): callv(method, args)
	else: _session.scene_rpc_to(peer, self, method, args)
