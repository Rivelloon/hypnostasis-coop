extends "res://scripts/props/prop_contraption_occult_spin.gd"
const Readiness = preload("res://scripts/coop/world_readiness.gd")
## Original ring input and solution; host owns the shared working angles.
var _session: Node
var _world: Node
var _epoch := ""
var _nonce := ""
var _serial := 0
var _ack := 0
var _revision := 0
var _last := {}
var _ready_peers := {}
var _waiting: Array = []
var _failed := false
var _lost := false
var _hello_at := 0
var _pending_at := 0
var _settling := false
var _lease_holder := 0
var _lease_generation := 0
var _hello_nonces := {}
var _lease_confirmed := false

func _ready() -> void:
	super()
	_session = get_node_or_null("/root/MPSession")
	_world = get_parent()
	while _world != null and not _world is Scene: _world = _world.get_parent()
	_nonce = str(Time.get_ticks_usec()) + str(randi())
	_epoch = _nonce if _online() and multiplayer.is_server() else ""
	add_to_group("CoopInventoryTransactions")
	multiplayer.server_disconnected.connect(func(): _lost = true; _failed = true)
	multiplayer.peer_disconnected.connect(_left)
	set_process(true)

func _online() -> bool: return is_instance_valid(_session) and _session.is_online()
func mp_syncs_itself() -> bool: return true
func is_busy() -> bool: return _failed or _settling or _serial > _ack or (_online() and not _session.get_node("FocusLocks")._locks.get(str(get_path()), 0) == 0)
func requires_checkpoint() -> bool: return _failed
func has_active_transactions() -> bool: return is_busy() and not _failed
func can_restore_checkpoint() -> bool: return _failed or not is_busy()
func _ready_world() -> bool:
	if not _online() or _lost or _failed or _world != Util.World() or Util.Player() == null: return false
	return Readiness.ready(_session, _world)
func coop_can_spin() -> bool:
	if not _online(): return not _lost
	var p = Util.Player()
	return _ready_world() and not Readiness.blocked_by_other(_world, self) and not _session.is_travel_busy() and _epoch != "" and not _solved and _lease_confirmed and p != null and p._focus_object == self and _lease_holder == multiplayer.get_unique_id() and _session.get_node("FocusLocks")._locks.get(str(get_path()), 0) == multiplayer.get_unique_id()
func _angles() -> Vector3: return Vector3(spin_inner.rotation.y, spin_middle.rotation.y, spin_outer.rotation.y)
func _party_ready() -> bool:
	for peer in _session.peers_in_scene():
		if not _ready_peers.has(peer): return false
	return true
func _apply_angles(value: Vector3) -> void:
	spin_inner.rotation.y = value.x
	spin_middle.rotation.y = value.y
	spin_outer.rotation.y = value.z

func emit(s: String) -> void:
	if not _online():
		if not _lost: super(s)
		return
	if s != "rotated":
		if _ready_world() and _epoch != "": super(s)
		return
	if not coop_can_spin(): return
	_serial += 1
	_pending_at = Time.get_ticks_msec()
	if multiplayer.is_server(): _host_pose(1, _nonce, _epoch, _lease_generation, _serial, _angles())
	else: _session.host_rpc(self, "_pose", [_nonce, _epoch, _lease_generation, _serial, _angles()])

@rpc("any_peer", "call_remote", "reliable")
func _pose(nonce: String, epoch: String, generation: int, serial: int, angles: Vector3) -> void:
	if multiplayer.is_server(): _host_pose(multiplayer.get_remote_sender_id(), nonce, epoch, generation, serial, angles)
func _host_pose(peer: int, nonce: String, epoch: String, generation: int, serial: int, angles: Vector3) -> void:
	if not _ready_world() or epoch != _epoch or _solved or not angles.is_finite(): return
	if not _party_ready() or not _lease_confirmed: return
	if generation != _lease_generation or peer != _lease_holder: return
	if peer != 1 and _ready_peers.get(peer, "") != nonce: return
	if _session.get_node("FocusLocks")._locks.get(str(get_path()), 0) != peer or serial <= int(_last.get(peer, 0)): return
	_last[peer] = serial
	_apply_angles(angles)
	var solved = author_solution_matches()
	_revision += 1
	if solved:
		_waiting = _session.peers_in_scene().duplicate()
		_waiting.append(1)
	_publish("_state", [_epoch, _revision, peer, serial, angles, solved])

@rpc("authority", "call_remote", "reliable")
func _state(epoch: String, revision: int, actor: int, serial: int, angles: Vector3, solved: bool) -> void:
	if epoch != _epoch or revision < _revision or _failed: return
	_revision = revision
	var mine = actor == multiplayer.get_unique_id()
	if mine: _ack = maxi(_ack, serial)
	if solved or not mine or serial >= _serial: _apply_angles(angles)
	if solved and not _solved:
		_serial = _ack
		_settling = true
		var p = Util.Player()
		# A delayed result must not dismiss a newer personal interaction.
		var personal = mine and p != null and not p._dead and p._focus_object == self
		author_finish_solution(personal, multiplayer.is_server())

func author_solution_finished() -> void:
	if not _online() or not _settling: return
	if multiplayer.is_server(): _host_done(1, _epoch)
	else: _session.host_rpc(self, "_done", [_epoch])
@rpc("any_peer", "call_remote", "reliable")
func _done(epoch: String) -> void:
	if multiplayer.is_server(): _host_done(multiplayer.get_remote_sender_id(), epoch)
func _host_done(peer: int, epoch: String) -> void:
	if epoch != _epoch: return
	_waiting.erase(peer)
	if _waiting.is_empty(): _publish("_settled", [_epoch])
@rpc("authority", "call_remote", "reliable")
func _settled(epoch: String) -> void:
	if epoch == _epoch: _settling = false

func _process(_delta: float) -> void:
	if not _ready_world(): return
	if multiplayer.is_server():
		if _epoch == "": _epoch = _nonce
		var holder = int(_session.get_node("FocusLocks")._locks.get(str(get_path()), 0))
		if holder != _lease_holder and _party_ready() and (holder in [0, 1] or _ready_peers.has(holder)):
			_publish("_lease", [_epoch, _lease_generation + 1, holder, _revision, _angles()])
	if _epoch == "" and not multiplayer.is_server() and Time.get_ticks_msec() > _hello_at:
		_hello_at = Time.get_ticks_msec() + 500
		_session.host_rpc(self, "_hello", [_nonce])
	if _serial > _ack and Time.get_ticks_msec() - _pending_at > 10000: _failed = true
@rpc("any_peer", "call_remote", "reliable")
func _hello(nonce: String) -> void:
	if not multiplayer.is_server() or not _ready_world() or _settling: return
	var peer = multiplayer.get_remote_sender_id()
	if peer not in _session.peers_in_scene(): return
	_hello_nonces[peer] = nonce
	_session.scene_rpc_to(peer, self, "_welcome", [nonce, _epoch, _revision, _angles(), _solved])
@rpc("authority", "call_remote", "reliable")
func _welcome(nonce: String, epoch: String, revision: int, angles: Vector3, solved: bool) -> void:
	if nonce != _nonce or _epoch != "" or not _ready_world(): return
	_epoch = epoch
	_revision = revision
	_apply_angles(angles)
	_solved = solved
	_session.host_rpc(self, "_hello_ack", [_nonce, _epoch])
@rpc("any_peer", "call_remote", "reliable")
func _hello_ack(nonce: String, epoch: String) -> void:
	if not multiplayer.is_server() or epoch != _epoch: return
	var peer = multiplayer.get_remote_sender_id()
	if _hello_nonces.get(peer, "") == nonce: _ready_peers[peer] = nonce
@rpc("authority", "call_remote", "reliable")
func _lease(epoch: String, generation: int, holder: int, revision: int, angles: Vector3) -> void:
	if epoch != _epoch or generation <= _lease_generation: return
	_lease_generation = generation
	_lease_holder = holder
	_lease_confirmed = false
	_revision = revision
	_apply_angles(angles)
	if holder == multiplayer.get_unique_id():
		if multiplayer.is_server(): _host_lease_ack(1, epoch, generation)
		else: _session.host_rpc(self, "_lease_ack", [epoch, generation])
@rpc("any_peer", "call_remote", "reliable")
func _lease_ack(epoch: String, generation: int) -> void:
	if multiplayer.is_server(): _host_lease_ack(multiplayer.get_remote_sender_id(), epoch, generation)
func _host_lease_ack(peer: int, epoch: String, generation: int) -> void:
	if epoch == _epoch and generation == _lease_generation and peer == _lease_holder: _publish("_lease_grant", [epoch, generation])
@rpc("authority", "call_remote", "reliable")
func _lease_grant(epoch: String, generation: int) -> void:
	if epoch == _epoch and generation == _lease_generation: _lease_confirmed = true
func _publish(method: String, args: Array) -> void:
	_session.scene_rpc(self, method, args)
	callv(method, args)
func _left(peer: int) -> void:
	_ready_peers.erase(peer)
	if peer in _waiting: _failed = true
