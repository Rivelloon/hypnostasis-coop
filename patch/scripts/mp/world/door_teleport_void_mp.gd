extends "res://scripts/door_teleport_void.gd"
const TravelConfirm = preload("res://scripts/mp/world/travel_confirm.gd")
const NetSounds = preload("res://scripts/mp/world/net_sounds.gd")
const Readiness = preload("res://scripts/coop/world_readiness.gd")
## The authored token door uses shared keychain token_owl. Unlocking consumes
## once on the host; a second original interaction still initiates travel.
var _mp_travel_ok := false
var _session: Node
var _world: Node
var _was_online := false
var _epoch := ""
var _nonce := ""
var _nonces: Dictionary = {}
var _welcomed: Dictionary = {}
var _joined := false
var _failed := false
var _busy := false
var _waiting: Array = []
var _revision := 0
var _poll := 0
var _expected_token := -1
var _ack_pending := false
var _ack_deadline := 0

func _ready() -> void:
	super()
	_session = get_node_or_null("/root/MPSession")
	if not _online(): return
	_was_online = true
	_world = get_parent()
	while _world != null and not _world is Scene: _world = _world.get_parent()
	add_to_group("CoopInventoryTransactions")
	_nonce = "%d-%08x" % [Time.get_ticks_usec(), randi()]
	_epoch = _nonce if multiplayer.is_server() else ""
	multiplayer.peer_disconnected.connect(_left)
	multiplayer.server_disconnected.connect(func(): _failed = true)

func _online() -> bool: return is_instance_valid(_session) and _session.is_online()
func mp_syncs_itself() -> bool: return true
func is_busy() -> bool: return _online() and (_busy or _failed or not _joined)
func requires_checkpoint() -> bool: return _failed
func has_active_transactions() -> bool: return _busy and not _failed
func can_restore_checkpoint() -> bool: return true

func _blocked() -> bool:
	return _failed or (_was_online and not _online()) or (is_instance_valid(_session) and bool(_session.get("_host_lost")))

func _process(_delta: float) -> void:
	if _blocked() or not _online(): return
	if _ack_pending: _try_ack()
	if _failed: return
	if multiplayer.is_server() and _busy and Time.get_ticks_msec() > _ack_deadline:
		_recover.rpc(_epoch)
		_recover(_epoch)
		return
	if _joined or Time.get_ticks_msec() < _poll: return
	_poll = Time.get_ticks_msec() + 500
	if not Readiness.ready(_session, _world): return
	if multiplayer.is_server(): _joined = true
	else: _hello.rpc_id(1, _nonce)

@rpc("any_peer", "call_remote", "reliable")
func _hello(nonce: String) -> void:
	if not multiplayer.is_server() or not _joined or _busy or _failed or nonce.is_empty() or nonce.length() > 100: return
	if not Readiness.ready(_session, _world): return
	var peer = multiplayer.get_remote_sender_id()
	if peer not in _session.peers_in_scene(): return
	if _nonces.get(peer, "") != nonce: _welcomed.erase(peer)
	_nonces[peer] = nonce
	var state: Dictionary = {}
	save_vars(state)
	_welcome.rpc_id(peer, nonce, _epoch, state, _revision)

@rpc("authority", "call_remote", "reliable")
func _welcome(nonce: String, epoch: String, state: Dictionary, revision: int) -> void:
	if nonce != _nonce or _joined or _blocked() or not Readiness.ready(_session, _world): return
	_epoch = epoch
	_revision = revision
	load_vars(state)
	_joined = true
	_welcome_ack.rpc_id(1, _nonce, _epoch)

@rpc("any_peer", "call_remote", "reliable")
func _welcome_ack(nonce: String, epoch: String) -> void:
	var peer = multiplayer.get_remote_sender_id()
	if multiplayer.is_server() and epoch == _epoch and _world == Util.World() and _nonces.get(peer, "") == nonce and peer in _session.peers_in_scene():
		_welcomed[peer] = true

func _remember_owl() -> void:
	if token_item != "token_owl": return
	destination_scene = "res://scenes/owl_room/owl_room.tscn"
	destination_scene_door_path = "ViewportContainer/Viewport/NavigationRegion3D/Door"
	Util.door_owl_return_scene_path = Util.World().get_scene_file_path()
	Util.door_owl_return_door_path = get_path()

func interact() -> void:
	if _blocked(): return
	if not _online():
		NetSounds.share_played(self, [&"locked_sound"], _mp_stock_interact)
		return
	if not _joined or _busy or not Readiness.ready(_session, _world): return
	if Readiness.blocked_by_other(_world, self) or _session.is_travel_busy(): return
	_remember_owl()
	if not is_locked:
		NetSounds.share_played(self, [&"locked_sound"], _mp_stock_interact)
		return
	# All authored uses of this specialized script currently use token_owl.
	# Unknown future token types must not fall back to a local shared spend.
	if token_item != "token_owl": return
	if not Util.Player().has_item(token_item):
		NetSounds.share_played(self, [&"locked_sound"], _mp_stock_interact)
		return
	if multiplayer.is_server(): _host_unlock(1, _nonce, _epoch)
	else: _request.rpc_id(1, _nonce, _epoch)

func _mp_stock_interact() -> void:
	super.interact()

func handle_teleport(angle: float):
	if _blocked(): return
	if _online() and (not _joined or _busy or not Readiness.ready(_session, _world)): return
	if _mp_travel_ok or not TravelConfirm.door_needs(self):
		_mp_travel_ok = false
		super(angle)
		return
	TravelConfirm.ask(self, func():
		if _blocked(): return
		_mp_travel_ok = true
		handle_teleport(angle)
	)

@rpc("any_peer", "call_remote", "reliable")
func _request(nonce: String, epoch: String) -> void:
	if multiplayer.is_server(): _host_unlock(multiplayer.get_remote_sender_id(), nonce, epoch)

func _host_unlock(peer: int, nonce: String, epoch: String) -> void:
	if _blocked() or not _joined or _busy or epoch != _epoch or not is_locked or token_item != "token_owl": return
	if not Readiness.ready(_session, _world) or Readiness.blocked_by_other(_world, self) or _session.is_travel_busy(): return
	if peer != 1 and (peer not in _session.peers_in_scene() or _nonces.get(peer, "") != nonce or not _welcomed.has(peer)): return
	var shared = _session.get_node("SharedProgress")
	if shared._restore_blocked(): return
	var actor = Util.Player() if peer == 1 else _session.get_remote_players().get(peer)
	if actor == null or (peer == 1 and not actor.alive()) or (peer != 1 and actor.is_dead()): return
	if (actor.global_position + Vector3.UP).distance_to(global_position + Vector3.UP) > 4.5: return
	for member in _session.peers_in_scene():
		if not _welcomed.has(member): return
	shared._flush_local(Util.Player())
	if not Util.Player().has_item(token_item): return
	_busy = true
	_waiting = _session.peers_in_scene().duplicate()
	_waiting.append(1)
	_revision += 1
	Util.Player().remove_item(token_item)
	shared._flush_local(Util.Player())
	var remaining: int = int(shared._read_keychain(Util.Player()).get(token_item, 0))
	_commit.rpc(_epoch, _revision, remaining, peer)
	_commit(_epoch, _revision, remaining, peer)
	# The actual DoorOwl has no unlock_event. Preserve the base door contract if
	# an author later wires one: only the host runs its shared original chain.
	if unlock_event: unlock_event.activate()

func _apply_unlocked() -> void:
	is_locked = false
	lock = null
	token_insert.hide()
	decal.show()

func load_vars(node_data):
	super(node_data)
	if is_instance_valid(token_insert): token_insert.visible = is_locked
	if is_instance_valid(decal): decal.visible = not is_locked

@rpc("authority", "call_remote", "reliable")
func _commit(epoch: String, revision: int, remaining: int, actor: int) -> void:
	if _blocked() or epoch != _epoch or not _joined or (not multiplayer.is_server() and revision <= _revision): return
	_revision = revision
	_busy = true
	_apply_unlocked()
	if multiplayer.get_unique_id() == actor:
		Util.play_sound(_audio_unlocked)
		Util.simple_message(L10n.tr_prop(unlock_message))
	_expected_token = remaining
	_ack_pending = true
	_ack_deadline = Time.get_ticks_msec() + 10000
	_try_ack()

func _try_ack() -> void:
	if not Readiness.ready(_session, _world): return
	var shared = _session.get_node("SharedProgress")
	if shared._restore_blocked(): return
	if int(shared._read_keychain(Util.Player()).get(token_item, 0)) != _expected_token:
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
	if _failed or epoch != _epoch or revision != _revision or peer not in _waiting: return
	_waiting.erase(peer)
	if _waiting.is_empty():
		_settled.rpc(epoch, revision)
		_settled(epoch, revision)

@rpc("authority", "call_remote", "reliable")
func _settled(epoch: String, revision: int) -> void:
	if epoch == _epoch and revision == _revision and not _failed: _busy = false

func _left(peer: int) -> void:
	_nonces.erase(peer)
	_welcomed.erase(peer)
	if _busy and multiplayer.is_server():
		_recover.rpc(_epoch)
		_recover(_epoch)

@rpc("authority", "call_remote", "reliable")
func _recover(epoch: String) -> void:
	if epoch == _epoch: _failed = true
