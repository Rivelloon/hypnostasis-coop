extends Node
## Compatibility admission, before SceneMultiplayer allows ordinary RPCs.
## LAN persistent identity remains MPSaves' responsibility after admission.
const ModVersion = preload("res://scripts/coop/mod_version.gd")
const WIRE_PROTOCOL := 2
const AUTH_TIMEOUT := 8.0
const MAX_PACKET_BYTES := 2048
const EXTRA_AUTH_SLOTS := 1
var _api: SceneMultiplayer
var _peer: MultiplayerPeer
var _server := false
var _max_clients := 3
var _previous_timeout := 3.0
var _version: Dictionary = {}
var _admitted: Dictionary = {}
var _rejecting: Dictionary = {}
var _token := 0
var _error := ""
var _host_was_admitted := false
var _host_version_checked := false

func _admission() -> Node: return get_parent().get_node("CampaignAdmission")

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

func _process(_delta: float) -> void:
	if _api != null and multiplayer.multiplayer_peer != _peer: release()

func _exit_tree() -> void:
	release()

func install(peer: ENetMultiplayerPeer, server: bool, max_clients: int) -> String:
	if _api != null: return "LAN connection already in progress. Disconnect before retrying."
	var description := ModVersion.local_description()
	if description.is_empty(): return ModVersion.manifest_error(ModVersion.read_manifest())
	var api := multiplayer as SceneMultiplayer
	if api == null or api.auth_callback.is_valid(): return "Another connection is still active. Disconnect before using LAN."
	_api = api
	_peer = peer
	_server = server
	_max_clients = max_clients
	_version = description
	_error = ""
	_host_was_admitted = false
	_host_version_checked = false
	_admission().transport_started()
	_admitted.clear()
	_rejecting.clear()
	_previous_timeout = api.auth_timeout
	api.auth_timeout = AUTH_TIMEOUT
	api.auth_callback = _receive
	api.peer_authenticating.connect(_authenticating)
	api.peer_authentication_failed.connect(_authentication_failed)
	api.peer_connected.connect(_connected)
	api.peer_disconnected.connect(_disconnected)
	return ""

func release() -> void:
	if _api == null: return
	var admission: Node = get_parent().get_node_or_null("CampaignAdmission")
	if admission != null: admission.transport_ended()
	if _api.auth_callback == Callable(self, "_receive"):
		_api.auth_callback = Callable()
		_api.auth_timeout = _previous_timeout
	for binding in [[_api.peer_authenticating, _authenticating], [_api.peer_authentication_failed, _authentication_failed],
		[_api.peer_connected, _connected], [_api.peer_disconnected, _disconnected]]:
		if binding[0].is_connected(binding[1]): binding[0].disconnect(binding[1])
	_api = null
	_peer = null
	_admitted.clear()
	_rejecting.clear()
	_token += 1

func handles(peer: MultiplayerPeer) -> bool:
	return _api != null and peer == _peer

func set_player_limit(total: int) -> void:
	if _server and total in [2, 3, 4]:
		_max_clients = total - 1
		if _api != null: _set_status("host · %d/%d players" % [_api.get_peers().size() + 1, total])

func host_admitted() -> bool:
	return _api != null and _api.get_peers().has(1)

func host_was_admitted() -> bool:
	return _host_was_admitted

func failure_reason() -> String:
	return _error if not _error.is_empty() else "LAN connection failed or version check timed out. Check the address, player limit and matching game/mod build."

func _set_status(message: String) -> void:
	get_parent()._role = message
	get_parent()._update_status()
	print("LANAuth: ", message)

func _authenticating(id: int) -> void:
	if _api == null: return
	if _server and _admitted.size() >= _max_clients:
		_reject(id, "The co-op team is full (%d players maximum)." % (_max_clients + 1))
		return
	var packet := {"kind": "hello", "transport": "lan", "auth_protocol": WIRE_PROTOCOL,
		"max_players": _max_clients + 1, "version": _version}
	packet.merge(_admission().hello())
	if _api.send_auth(id, JSON.stringify(packet).to_utf8_buffer()) != OK:
		_reject(id, "Could not send the LAN version check.")
	elif not _server and id == 1:
		_set_status("Checking the host's game and mod build...")

func _receive(id: int, bytes: PackedByteArray) -> void:
	if _api == null or _rejecting.has(id) or not id in _api.get_authenticating_peers(): return
	if bytes.is_empty() or bytes.size() > MAX_PACKET_BYTES:
		_reject(id, "Invalid LAN version-check packet.")
		return
	var parsed := JSON.new()
	if parsed.parse(bytes.get_string_from_utf8()) != OK or not parsed.data is Dictionary:
		_reject(id, "Invalid LAN version-check packet.")
		return
	var packet: Dictionary = parsed.data
	if packet.get("kind") == "admit":
		if _server or id != 1 or not _host_version_checked or not packet.get("ticket") is Dictionary or not _admission().accept_ticket(packet.ticket):
			_reject(id, "Invalid host arrival permit.")
			return
		_admitted[id] = true
		if _api.complete_auth(id) != OK: _reject(id, "Could not finish host admission.")
		return
	if packet.get("kind") == "reject":
		var message := "LAN connection rejected: " + str(packet.get("reason", "incompatible build")).left(256)
		if not _server and id == 1: _error = message
		_set_status(("host · " if _server else "") + message)
		_disconnect(id)
		return
	if packet.get("kind") != "hello" or packet.get("transport") != "lan" or packet.get("auth_protocol") != WIRE_PROTOCOL or packet.get("admission") != 2 or not packet.get("version") is Dictionary:
		_reject(id, "Unsupported LAN handshake. Both players must use the same current co-op mod.")
		return
	var reason := ModVersion.mismatch(_version, packet.version)
	# JSON numbers are floats; Array.has compares Variant types strictly.
	if reason.is_empty() and packet.get("max_players") != 2 and packet.get("max_players") != 3 and packet.get("max_players") != 4:
		reason = "Invalid room capacity. Expected 2, 3 or 4 players."
	# Reserve capacity before complete_auth: several clients can finish in one poll.
	if reason.is_empty() and _server and not _admitted.has(id) and _admitted.size() >= _max_clients:
		reason = "The co-op team is full (%d players maximum)." % (_max_clients + 1)
	if not reason.is_empty():
		_reject(id, reason)
		return
	if not _server and id == 1:
		_max_clients = int(packet.max_players) - 1
		get_parent()._room_player_limit = int(packet.max_players)
		_host_version_checked = true
		return
	if _server:
		if not packet.get("player_id") is String or not packet.get("join_nonce") is String:
			_reject(id, "Missing persistent identity or join nonce.")
			return
		var decision: Dictionary = _admission().reserve(id, packet.player_id, packet.join_nonce)
		if decision.has("error"):
			_reject(id, str(decision.error))
			return
		if _api.send_auth(id, JSON.stringify({"kind": "admit", "ticket": decision.ticket}).to_utf8_buffer()) != OK:
			_reject(id, "Could not send the arrival permit.")
			return
	_admitted[id] = true
	if _api.complete_auth(id) != OK:
		_admitted.erase(id)
		_reject(id, "Could not complete the LAN version check.")

func _reject(id: int, reason: String) -> void:
	if _api == null or _rejecting.has(id): return
	_admission().forget(id)
	_admitted.erase(id)
	if not _server and id == 1: _error = reason
	_set_status(("host · " if _server else "") + reason)
	_token += 1
	var token := _token
	_rejecting[id] = token
	_api.send_auth(id, JSON.stringify({"kind": "reject", "reason": reason.left(256)}).to_utf8_buffer())
	# Give the reliable auth packet one poll before disconnecting. Still no game RPCs.
	get_tree().create_timer(0.15, true).timeout.connect(func():
		if _api != null and _rejecting.get(id, -1) == token: _disconnect(id)
	)

func _disconnect(id: int) -> void:
	if _api == null: return
	_admission().forget(id)
	var peer := _peer
	var fail_client := not _server and id == 1
	_api.disconnect_peer(id)
	_admitted.erase(id)
	_rejecting.erase(id)
	if fail_client: get_parent()._lan_connection_failed.call_deferred(failure_reason(), peer)

func _authentication_failed(id: int) -> void:
	if _api == null: return
	_admission().forget(id)
	_admitted.erase(id)
	var rejected := _rejecting.has(id)
	_rejecting.erase(id)
	if not _server and id == 1:
		get_parent()._lan_connection_failed.call_deferred(failure_reason(), _peer)
	elif not rejected:
		_set_status("host · A player did not complete the LAN version check. Use the same game and co-op mod build.")

func _connected(id: int) -> void:
	if _api == null: return
	if not _server and id == 1: _host_was_admitted = true
	print("LANAuth: admitted ", id)
	if _server: _set_status("host · %d/%d players" % [_api.get_peers().size() + 1, _max_clients + 1])
	elif id == 1: _set_status("client · game and mod build verified")

func _disconnected(id: int) -> void:
	_admission().forget(id)
	_admitted.erase(id)
	_rejecting.erase(id)
	if _api != null and _server:
		_set_status("host · %d/%d players" % [_api.get_peers().size() + 1, _max_clients + 1])
