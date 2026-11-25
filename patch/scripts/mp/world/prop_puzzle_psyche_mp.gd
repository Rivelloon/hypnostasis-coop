extends "res://scripts/props/prop_puzzle_psyche.gd"
const Readiness = preload("res://scripts/coop/world_readiness.gd")
var _session: Node
var _world: Node
var _epoch := ""
var _nonce := ""
var _hello_at := 0
var _revision := 0
var _serial := 0
var _pending := 0
var _deadline := 0
var _last := {}
var _ready_peers := {}
var _hello_nonces := {}
var _waiting: Array = []
var _failed := false
var _lost := false
var _caption := ""
func _ready() -> void:
	super()
	_session = get_node_or_null("/root/MPSession")
	_world = get_parent()
	while _world != null and not _world is Scene: _world = _world.get_parent()
	_nonce = str(Time.get_ticks_usec()) + str(randi())
	_epoch = _nonce if _online() and multiplayer.is_server() else ""
	add_to_group("CoopInventoryTransactions")
	multiplayer.server_disconnected.connect(func(): _lost = true; _failed = true)
	multiplayer.peer_disconnected.connect(func(peer):
		_ready_peers.erase(peer)
		if peer in _waiting: _failed = true)
func _online() -> bool: return is_instance_valid(_session) and _session.is_online()
func mp_syncs_itself() -> bool: return true
func is_busy() -> bool: return _failed or _pending != 0 or not _waiting.is_empty()
func requires_checkpoint() -> bool: return _failed
func has_active_transactions() -> bool: return not _failed and is_busy()
func can_restore_checkpoint() -> bool: return _failed or not is_busy()
func _ready_world() -> bool: return not _lost and not _failed and Readiness.ready(_session, _world)
func emit(element: String) -> void:
	if not _online():
		if not _lost: super(element)
		return
	if _solved:
		super(element)
		return
	if element not in correct_order or _pending != 0 or _epoch == "" or not _ready_world() or Readiness.blocked_by_other(_world, self) or _session.is_travel_busy(): return
	var p = Util.Player()
	if p == null or p._dead or p.is_frozen() or p.is_reading_messages() or p.in_focus() or p.in_inspection() or p._is_inventory_open(): return
	_serial += 1
	_pending = _serial
	_deadline = Time.get_ticks_msec() + 10000
	if multiplayer.is_server(): _host_press(1, _nonce, _epoch, _serial, element)
	else: _session.host_rpc(self, "_press", [_nonce, _epoch, _serial, element])
@rpc("any_peer", "call_remote", "reliable")
func _press(nonce: String, epoch: String, serial: int, element: String) -> void:
	if multiplayer.is_server(): _host_press(multiplayer.get_remote_sender_id(), nonce, epoch, serial, element)
func _host_press(peer: int, nonce: String, epoch: String, serial: int, element: String) -> void:
	if epoch != _epoch or element not in correct_order or serial <= int(_last.get(peer, 0)): return
	var ready = _ready_world() and not Readiness.blocked_by_other(_world, self) and not _session.is_travel_busy()
	ready = ready and (nonce == _nonce if peer == 1 else _ready_peers.get(peer, "") == nonce)
	for member in _session.peers_in_scene():
		if not _ready_peers.has(member): ready = false
	if not ready:
		_decline(peer, nonce, epoch, serial)
		return
	var p = Util.Player() if peer == 1 else _session.get_remote_players().get(peer)
	if p == null or p.global_position.distance_to(get_button(element).global_position) > 5.0:
		_decline(peer, nonce, epoch, serial)
		return
	if (peer == 1 and p._dead) or (peer != 1 and p.is_dead()):
		_decline(peer, nonce, epoch, serial)
		return
	_last[peer] = serial
	_caption = ""
	if not _solved: super.press(element)
	else:
		_caption = "prop_puzzle_psyche_inactive"
		element = ""
	_revision += 1
	_waiting = _session.peers_in_scene().duplicate()
	_waiting.append(1)
	_deadline = Time.get_ticks_msec() + 10000
	_publish("_commit", [_epoch, _revision, peer, serial, element, interaction_order.duplicate(), _solved, _caption])
func author_puzzle_message(key: String) -> void:
	if _online(): _caption = key
	else: super(key)
@rpc("authority", "call_remote", "reliable")
func _commit(epoch: String, revision: int, actor: int, serial: int, element: String, order: Array, solved: bool, caption: String) -> void:
	if epoch != _epoch or revision < _revision or _failed: return
	_revision = revision
	if not multiplayer.is_server():
		if element != "": animate_button(get_button(element))
		interaction_order.assign(order)
		_solved = solved
		scene_loaded()
	if actor == multiplayer.get_unique_id():
		if serial == _pending: _pending = 0
		if caption != "" and Util.Player() != null and not Util.Player()._dead: super.author_puzzle_message(caption)
	if multiplayer.is_server(): _host_ack(1, epoch, revision)
	else: _session.host_rpc(self, "_ack", [epoch, revision])
@rpc("any_peer", "call_remote", "reliable")
func _ack(epoch: String, revision: int) -> void:
	if multiplayer.is_server(): _host_ack(multiplayer.get_remote_sender_id(), epoch, revision)
func _host_ack(peer: int, epoch: String, revision: int) -> void:
	if epoch == _epoch and revision == _revision: _waiting.erase(peer)
func _publish(method: String, args: Array) -> void:
	_session.scene_rpc(self, method, args)
	callv(method, args)
func _decline(peer: int, nonce: String, epoch: String, serial: int) -> void:
	if peer == 1: _declined(nonce, epoch, serial)
	else: _session.scene_rpc_to(peer, self, "_declined", [nonce, epoch, serial])
@rpc("authority", "call_remote", "reliable")
func _declined(nonce: String, epoch: String, serial: int) -> void:
	if nonce == _nonce and epoch == _epoch and serial == _pending:
		_pending = 0
		var p = Util.Player()
		if p != null and not p._dead and not p.is_reading_messages(): Util.simple_message("请稍候再试。" if TranslationServer.get_locale().begins_with("zh") else "Please try again shortly.")
func _process(_delta: float) -> void:
	if not _ready_world(): return
	if is_busy() and Time.get_ticks_msec() > _deadline: _failed = true
	if _epoch == "" and not multiplayer.is_server() and Time.get_ticks_msec() > _hello_at:
		_hello_at = Time.get_ticks_msec() + 500
		_session.host_rpc(self, "_hello", [_nonce])
@rpc("any_peer", "call_remote", "reliable")
func _hello(nonce: String) -> void:
	if not multiplayer.is_server() or not _ready_world() or is_busy(): return
	var peer = multiplayer.get_remote_sender_id()
	if peer not in _session.peers_in_scene(): return
	_hello_nonces[peer] = nonce
	_session.scene_rpc_to(peer, self, "_welcome", [nonce, _epoch, _revision, interaction_order, _solved])
@rpc("authority", "call_remote", "reliable")
func _welcome(nonce: String, epoch: String, revision: int, order: Array, solved: bool) -> void:
	if nonce != _nonce or _epoch != "" or not _ready_world(): return
	_epoch = epoch
	_revision = revision
	interaction_order.assign(order)
	_solved = solved
	scene_loaded()
	_session.host_rpc(self, "_hello_ack", [_nonce, _epoch])
@rpc("any_peer", "call_remote", "reliable")
func _hello_ack(nonce: String, epoch: String) -> void:
	if not multiplayer.is_server() or epoch != _epoch: return
	var peer = multiplayer.get_remote_sender_id()
	if peer in _session.peers_in_scene() and _hello_nonces.get(peer, "") == nonce: _ready_peers[peer] = nonce
