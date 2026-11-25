extends Node
## Temporary ENet tolerance during blocking imports/shader warmup. Restore
## ordinary timeouts only after all participants report this load as ready.
const LOAD_MS: int = 180000
var _active: bool = false
var _target: String = ""
var _epoch: int = 0
var _started: int = 0
var _local_ready: String = ""
var _ready_peers: Dictionary = {}
var _applied: Dictionary = {}
var _last_report: int = 0
var _release_epoch: int = 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	multiplayer.peer_connected.connect(_peer_connected)
	multiplayer.peer_disconnected.connect(_peer_disconnected)

func _session() -> Node:
	return get_parent()

func is_loading() -> bool:
	return _active

func host_silence_limit() -> float:
	return 180.0 if _active else 30.0

func transport_started() -> void:
	_active = false
	_epoch = 0
	_ready_peers.clear()
	begin("")
	_apply_transport()

func begin(destination: String, already_here: bool = false) -> void:
	if _active and _target == destination:
		_apply_transport()
		return
	_active = true
	_target = destination
	_started = Time.get_ticks_msec()
	_local_ready = ""
	_ready_peers.clear()
	_release_epoch = 0
	_applied.clear()
	_apply_transport()
	if _session().is_online() and multiplayer.is_server():
		_epoch += 1
		_window.rpc(_epoch, destination, already_here)
	if already_here:
		world_ready(Util.World())
	print("COOP_CONNECTION_LOADING: ", destination, " timeout_ms=", LOAD_MS)

@rpc("authority", "call_remote", "reliable")
func _window(epoch: int, destination: String, already_here: bool = false) -> void:
	if epoch < _epoch:
		return
	var ready_before: String = _local_ready if _active and _target == destination else ""
	if not _active or _target != destination:
		begin(destination)
	_epoch = epoch
	_local_ready = ready_before
	if already_here:
		world_ready(Util.World())
	_report_ready()

func world_ready(world: Node) -> void:
	if not _active or world == null or world.scene_file_path != _target:
		return
	_local_ready = world.scene_file_path
	_report_ready()

func _barrier_ready() -> bool:
	var barrier: Node = _session().get_node_or_null("SceneBarrier")
	return barrier == null or not barrier.is_waiting()

func _report_ready() -> void:
	if not _active or _target == "" or _local_ready != _target or not _session().is_online() or not _barrier_ready():
		return
	_last_report = Time.get_ticks_msec()
	if multiplayer.is_server():
		_ready_peers[1] = true
		_maybe_release()
	elif _epoch > 0:
		_loaded.rpc_id(1, _epoch, _target)
		if _release_epoch == _epoch:
			_restore()

@rpc("any_peer", "call_remote", "reliable")
func _loaded(epoch: int, scene: String) -> void:
	if not multiplayer.is_server() or not _active or epoch != _epoch or scene != _target:
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if sender not in multiplayer.get_peers():
		return
	_ready_peers[sender] = true
	_maybe_release()

func _maybe_release() -> void:
	if not _active or not multiplayer.is_server() or _target == "" or _local_ready != _target or not _barrier_ready():
		return
	for peer in multiplayer.get_peers():
		if not _ready_peers.has(peer):
			return
	_normal.rpc(_epoch, _target)
	_restore()

@rpc("authority", "call_remote", "reliable")
func _normal(epoch: int, scene: String) -> void:
	if epoch != _epoch or scene != _target:
		return
	_release_epoch = epoch
	if _local_ready == _target and _barrier_ready():
		_restore()

func _restore() -> void:
	_active = false
	_applied.clear()
	_apply_transport()
	# The authority's readiness message is also a fresh liveness proof.
	if _session().is_online() and not multiplayer.is_server():
		_session().set("_host_heard_at", Time.get_ticks_msec() / 1000.0)
	print("COOP_CONNECTION_NORMAL: ", _target, " timeout=ENet defaults, heartbeat=30s")

func _apply_transport() -> void:
	var transport: MultiplayerPeer = multiplayer.multiplayer_peer
	if not transport is ENetMultiplayerPeer or transport.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED:
		return
	var ids: Array[int] = []
	if multiplayer.is_server():
		for id in multiplayer.get_peers():
			ids.append(id)
	elif transport.get_connection_status() != MultiplayerPeer.CONNECTION_DISCONNECTED:
		# ENet clients have only the direct server socket, not relay peers.
		ids.append(1)
	for id in ids:
		if _applied.has(id) and bool(_applied[id]) == _active:
			continue
		var packet: ENetPacketPeer = transport.get_peer(id)
		if packet == null or not packet.is_active():
			continue
		if _active:
			packet.set_timeout(32, LOAD_MS, LOAD_MS)
		else:
			# ENet treats zero values as its defaults: 32 / 5000 / 30000.
			packet.set_timeout(0, 0, 0)
		_applied[id] = _active

func _peer_connected(peer: int) -> void:
	_applied.erase(peer)
	if not _active:
		begin(str(_session().get("_my_scene")), true)
	_apply_transport()
	if _session().is_online() and multiplayer.is_server():
		_window.rpc_id(peer, _epoch, _target)

func _peer_disconnected(peer: int) -> void:
	_applied.erase(peer)
	_ready_peers.erase(peer)
	if _session().is_online() and multiplayer.is_server():
		_maybe_release()

func _process(_delta: float) -> void:
	_apply_transport()
	if not _active:
		return
	if Time.get_ticks_msec() - _started >= LOAD_MS:
		print("COOP_CONNECTION_LOADING_EXPIRED: ", _target)
		_restore()
	elif Time.get_ticks_msec() - _last_report >= 1000:
		_report_ready()
