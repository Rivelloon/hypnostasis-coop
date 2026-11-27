




















extends Node

signal changed


const PROTOCOL: = 2 # Original lobby protocol retained inside the new compatibility gate.
const ModVersion = preload("res://scripts/coop/mod_version.gd")
const AUTH_TIMEOUT := 8.0
const AUTH_MAX_BYTES := 2048
const RECONNECT_POLICY := "Campaign in progress. Returning players wait for the host to reload a whole-team checkpoint; unsaved progress is not merged."

const LOBBY_TYPE_FRIENDS_ONLY: = 1
const RESULT_OK: = 1
const CHAT_ROOM_ENTER_RESPONSE_SUCCESS: = 1
const FRIEND_FLAG_IMMEDIATE: = 4
const CHAT_MEMBER_LEFT_MASK: = 2 | 4 | 8 | 16
const AVATAR_MEDIUM: = 2
const VIRTUAL_PORT: = 0


static var launch_args_used: = false

var lobby_id: = 0
var status: = ""

var _steam: Object
var _host_id: = 0
var _creating: = false
var _joining: = 0
var _avatars: Dictionary = {}
var _avatar_asked: Dictionary = {}
var _auth_api: SceneMultiplayer
var _host_admission_checked := false

func _campaign_admission() -> Node: return _session().get_node("CampaignAdmission")
var _previous_auth_timeout := 3.0
var _active_peer: MultiplayerPeer
var _admitted: Dictionary = {}
var _member_check_elapsed := 0.0
var _campaign_advertised := ""
var _join_campaign := false
var _connection_error := ""
var _rejection_tokens: Dictionary = {}
var _rejection_sequence := 0

static func available() -> bool:
	return Steamworks.is_steam_enabled() and ClassDB.class_exists("SteamMultiplayerPeer")

func _ready() -> void :
	process_mode = Node.PROCESS_MODE_ALWAYS
	if not available():
		status = "Steam isn't running."
		return
	_steam = Steamworks._steam
	_steam.lobby_created.connect(_on_lobby_created)
	_steam.lobby_joined.connect(_on_lobby_joined)
	_steam.lobby_chat_update.connect(_on_lobby_chat_update)
	_steam.join_requested.connect(_on_join_requested)
	_steam.join_game_requested.connect(_on_join_game_requested)
	_steam.persona_state_change.connect(_on_persona_state_change)
	_steam.avatar_loaded.connect(_on_avatar_loaded)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_connection_failed)


	_join_from_launch_args()

func _exit_tree() -> void :
	_release_auth_gate()
	if _steam != null and lobby_id != 0:
		print("SteamLobby: leaving lobby %d" % lobby_id)
		_steam.leaveLobby(lobby_id)
		lobby_id = 0
	if _steam != null and _creating:



		var steam: = _steam
		var ok: = RESULT_OK
		steam.lobby_created.connect( func(result: int, lobby: int):
			if result == ok:
				print("SteamLobby: leaving lobby %d, created after the session ended" % lobby)
				steam.leaveLobby(lobby)
		, CONNECT_ONE_SHOT)
		_creating = false

func _process(_delta: float) -> void :
	if _auth_api != null and multiplayer.multiplayer_peer != _active_peer:
		_release_auth_gate()
	if _auth_api != null:
		_member_check_elapsed += _delta
		if _member_check_elapsed >= 1.0:
			_member_check_elapsed = 0.0
			_revalidate_members()
			_publish_campaign_state()
	if _steam != null and get_tree().paused:
		_steam.run_callbacks()

func _session() -> Node:
	return get_parent()

func _version() -> String:
	return "%s/%d/%s" % [G.VERSION, PROTOCOL, ModVersion.fingerprint(ModVersion.local_description())]

func _set_status(text: String) -> void :
	status = text
	print("SteamLobby: ", text)
	changed.emit()



func in_lobby() -> bool:
	return lobby_id != 0

func busy() -> bool:
	return _creating or _joining != 0

func my_id() -> int:
	return _steam.getSteamID() if _steam != null else 0

func is_host() -> bool:
	return lobby_id != 0 and _host_id == my_id()

func apply_player_limit(value: int) -> String:
	if value not in [2, 3, 4] or not is_host() or _steam == null:
		return "只有房主可以设置 2、3 或 4 人上限。"
	if int(_steam.getNumLobbyMembers(lobby_id)) > value:
		return "当前 Steam 房间人数超过所选上限，请先让队员离开。"
	if not _steam.has_method("setLobbyMemberLimit") or not _steam.setLobbyMemberLimit(lobby_id, value):
		return "Steam 未能修改人数上限，请稍后重试。"
	if not _steam.setLobbyData(lobby_id, "coop_max_players", str(value)):
		if not _steam.setLobbyMemberLimit(lobby_id, _session().player_limit()):
			leave("人数设置失败，请重新创建房间。")
		return "Steam 未能更新房间信息，人数设置未生效。"
	changed.emit()
	return ""

func advertised_player_limit() -> int:
	if _steam == null or lobby_id == 0: return 0
	var value: String = str(_steam.getLobbyData(lobby_id, "coop_max_players"))
	return int(value) if value in ["2", "3", "4"] else 0


func members() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if _steam == null or lobby_id == 0:
		return out
	for i in _steam.getNumLobbyMembers(lobby_id):
		var id: int = _steam.getLobbyMemberByIndex(lobby_id, i)
		out.append({"id": id, "name": _steam.getFriendPersonaName(id), "host": id == _host_id, "me": id == my_id()})
	out.sort_custom( func(a, b): return a.host and not b.host)
	return out


func friends_in_lobbies() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if _steam == null:
		return out
	for i in _steam.getFriendCount(FRIEND_FLAG_IMMEDIATE):
		var id: int = _steam.getFriendByIndex(i, FRIEND_FLAG_IMMEDIATE)
		var game: Dictionary = _steam.getFriendGamePlayed(id)
		if game.is_empty() or int(game.get("id", 0)) != Steamworks.APP_ID:
			continue
		var lobby: = int(game.get("lobby", 0))
		if lobby == 0 or lobby == lobby_id:
			continue
		out.append({"id": id, "name": _steam.getFriendPersonaName(id), "lobby": lobby})
	return out


func avatar(steam_id: int) -> Texture2D:
	if _avatars.has(steam_id):
		return _avatars[steam_id]
	if _steam != null and not _avatar_asked.has(steam_id):
		_avatar_asked[steam_id] = true
		_steam.getPlayerAvatar(AVATAR_MEDIUM, steam_id)
	return null



func host() -> void :
	if _steam == null or lobby_id != 0 or busy():
		return
	if _session().is_online():
		_set_status("Already connected; leave first.")
		return
	var version_error := ModVersion.manifest_error(ModVersion.read_manifest())
	if not version_error.is_empty():
		_set_status(version_error)
		return
	_creating = true
	_set_status("Creating a lobby...")
	_steam.createLobby(LOBBY_TYPE_FRIENDS_ONLY, _session().player_limit())

func join(lobby: int) -> void :
	if _steam == null or lobby == 0 or lobby == lobby_id or busy():
		return



	if not _session().can_connect_here():
		print("SteamLobby: join refused: not in the main menu")
		_set_status("Join from the main menu.")
		var chat: = _session().get_node_or_null("Chat")
		if chat != null:
			chat.notice("Can't join another game from here: leave this one first.")
		return
	if lobby_id != 0 or _session().is_online():
		leave()
	var version_error := ModVersion.manifest_error(ModVersion.read_manifest())
	if not version_error.is_empty():
		_set_status(version_error)
		return
	_joining = lobby
	_set_status("Joining...")
	_steam.joinLobby(lobby)

func invite() -> void :
	if _steam != null and lobby_id != 0:

		_steam.activateGameOverlayInviteDialog(lobby_id)

func leave(reason: String = "Left the lobby.") -> void :
	if _steam != null and lobby_id != 0:
		_steam.leaveLobby(lobby_id)
	lobby_id = 0
	_host_id = 0
	_joining = 0
	_creating = false
	_session()._close_peer()
	_release_auth_gate()
	_set_status(reason)



func _on_lobby_created(result: int, lobby: int) -> void :
	if not _creating:


		if result == RESULT_OK:
			print("SteamLobby: leaving lobby %d, created after we stopped hosting" % lobby)
			_steam.leaveLobby(lobby)
		return
	_creating = false
	if result != RESULT_OK:
		_set_status("Couldn't create a lobby (Steam result %d)." % result)
		return
	lobby_id = lobby
	_host_id = my_id()
	_steam.setLobbyData(lobby, "version", _version())

	_steam.setLobbyData(lobby, "host", str(_host_id))
	_steam.setLobbyData(lobby, "coop_protocol", str(ModVersion.NETWORK_PROTOCOL))
	_steam.setLobbyData(lobby, "coop_fingerprint", ModVersion.fingerprint(ModVersion.local_description()))
	_steam.setLobbyData(lobby, "coop_max_players", str(_session().player_limit()))
	_publish_campaign_state()
	_steam.setLobbyJoinable(lobby, true)
	var peer: = _new_peer()
	var err: int = peer.call("create_host", VIRTUAL_PORT)
	if err != OK:
		leave("Couldn't host (%s)." % error_string(err))
		return
	if not _install_auth_gate(peer):
		peer.close()
		leave("Couldn't install Steam membership and version authentication.")
		return
	_session().use_peer(peer, "host (Steam)")
	_set_status("Hosting. Invite friends, then start.")

func _on_lobby_joined(lobby: int, _permissions: int, _locked: bool, response: int) -> void :

	if lobby != _joining:
		return
	_joining = 0
	if response != CHAT_ROOM_ENTER_RESPONSE_SUCCESS:
		_set_status(_enter_error(response))
		return
	lobby_id = lobby
	var version: String = _steam.getLobbyData(lobby, "version")
	if version != _version():
		leave("The host has a different game or co-op mod build. Rebuild both copies from the same game and mod files.")
		return


	var host_data: String = _steam.getLobbyData(lobby, "host")
	_host_id = host_data.to_int() if host_data.is_valid_int() else 0
	var owner: int = _steam.getLobbyOwner(lobby)
	if _host_id == 0 or _host_id != owner or not _is_member(_host_id):
		leave("Lobby host identity is invalid. Reopen the lobby with the host.")
		return
	var limit := advertised_player_limit()
	if limit == 0:
		leave("Lobby player limit is incompatible.")
		return
	_session()._room_player_limit = limit
	if int(_steam.getNumLobbyMembers(lobby)) > limit:
		leave("That lobby is full.")
		return
	_join_campaign = _steam.getLobbyData(lobby, "coop_campaign") == "active"
	if _join_campaign:
		_policy_notice()
	var peer: = _new_peer()
	var err: int = peer.call("create_client", _host_id, VIRTUAL_PORT)
	if err != OK:
		leave("Couldn't connect (%s)." % error_string(err))
		return
	if not _install_auth_gate(peer):
		peer.close()
		leave("Couldn't install Steam membership and version authentication.")
		return
	_session().use_peer(peer, "connecting via Steam")
	_set_status((RECONNECT_POLICY + " ") if _join_campaign else ("Connecting to %s..." % _steam.getFriendPersonaName(_host_id)))

func _enter_error(response: int) -> String:
	match response:
		2: return "That lobby no longer exists."
		3: return "Not allowed to join that lobby."
		4: return "That lobby is full."
		5: return "Couldn't join (Steam error)."
		6: return "Couldn't join: you're banned from that lobby."
		7: return "Couldn't join: limited Steam account."
		8: return "Couldn't join: the lobby is locked."
		9: return "Couldn't join: community ban."
		10: return "Couldn't join: a member has blocked you."
		11: return "Couldn't join: you have blocked a member."
	return "Couldn't join (response %d)." % response





func _new_peer() -> MultiplayerPeer:
	var peer: MultiplayerPeer = ClassDB.instantiate("SteamMultiplayerPeer")
	peer.set("server_relay", true)
	return peer

func _on_lobby_chat_update(lobby: int, changed_id: int, _making_change_id: int, chat_state: int) -> void :
	if lobby != lobby_id:
		return
	if changed_id == _host_id and changed_id != my_id() and (chat_state & CHAT_MEMBER_LEFT_MASK) != 0:
		_session().host_lost("The host left the game.")
		return
	_revalidate_members()
	changed.emit()

func _on_join_requested(lobby: int, friend_id: int) -> void :
	print("SteamLobby: join requested through %s" % _steam.getFriendPersonaName(friend_id))
	join(lobby)


func _on_join_game_requested(_user: int, connect_string: String) -> void :
	var lobby: = _lobby_from_args(connect_string.split(" ", false))
	if lobby != 0:
		join(lobby)

func _join_from_launch_args() -> void :


	if launch_args_used:
		return
	launch_args_used = true
	var args: PackedStringArray = OS.get_cmdline_args()
	args.append_array(String(_steam.getLaunchCommandLine()).split(" ", false))
	var lobby: = _lobby_from_args(args)
	if lobby != 0:
		print("SteamLobby: started from an invite to lobby %d" % lobby)
		join(lobby)

func _lobby_from_args(args: PackedStringArray) -> int:
	var i: = args.find("+connect_lobby")
	if i >= 0 and i + 1 < args.size() and args[i + 1].is_valid_int():
		return args[i + 1].to_int()
	return 0

func _on_persona_state_change(_steam_id: int, _flags: int) -> void :
	changed.emit()

func _on_avatar_loaded(steam_id: int, _size: int, data: PackedByteArray) -> void :
	if not _avatar_asked.has(steam_id) or data.is_empty():
		return
	var side: = int(sqrt(float(data.size()) / 4.0))
	var img: = Image.create_from_data(side, side, false, Image.FORMAT_RGBA8, data)
	_avatars[steam_id] = ImageTexture.create_from_image(img)
	changed.emit()



func _on_connected() -> void :
	if lobby_id != 0:
		_set_status(RECONNECT_POLICY if _join_campaign else "Connected. The host starts the game.")

func _on_connection_failed() -> void :
	if lobby_id != 0:
		leave(_connection_error if not _connection_error.is_empty() else "Couldn't reach or authenticate with the host. Check the lobby, game and mod builds.")


# This gate runs before SceneMultiplayer emits peer_connected or accepts game RPCs.
# Steam's transport identity is the source of truth; a client's claimed ID is never used.
func _install_auth_gate(peer: MultiplayerPeer) -> bool:
	var api := multiplayer as SceneMultiplayer
	if api == null or not peer.has_method("get_steam_id_for_peer_id"):
		return false
	if api.auth_callback.is_valid():
		# Do not silently replace an existing authentication policy.
		return false
	_auth_api = api
	_active_peer = peer
	_host_admission_checked = false
	_campaign_admission().transport_started()
	_previous_auth_timeout = api.auth_timeout
	api.auth_timeout = AUTH_TIMEOUT
	api.auth_callback = _receive_auth
	api.peer_authenticating.connect(_peer_authenticating)
	api.peer_authentication_failed.connect(_peer_auth_failed)
	api.peer_disconnected.connect(_peer_disconnected)
	_admitted.clear()
	_rejection_tokens.clear()
	_connection_error = ""
	return true

func _release_auth_gate() -> void:
	if _auth_api == null:
		return
	var admission: Node = _session().get_node_or_null("CampaignAdmission")
	if admission != null: admission.transport_ended()
	if _auth_api.auth_callback == Callable(self, "_receive_auth"):
		_auth_api.auth_callback = Callable()
		_auth_api.auth_timeout = _previous_auth_timeout
	for binding in [[_auth_api.peer_authenticating, _peer_authenticating],
		[_auth_api.peer_authentication_failed, _peer_auth_failed],
		[_auth_api.peer_disconnected, _peer_disconnected]]:
		if binding[0].is_connected(binding[1]):
			binding[0].disconnect(binding[1])
	_auth_api = null
	_active_peer = null
	_admitted.clear()
	_rejection_tokens.clear()
	_campaign_advertised = ""
	_join_campaign = false

func _is_member(steam_id: int) -> bool:
	if _steam == null or lobby_id == 0 or steam_id <= 0:
		return false
	for i in int(_steam.getNumLobbyMembers(lobby_id)):
		if int(_steam.getLobbyMemberByIndex(lobby_id, i)) == steam_id:
			return true
	return false

func _transport_id(peer_id: int) -> int:
	if _active_peer == null or not _active_peer.has_method("get_steam_id_for_peer_id"):
		return 0
	return int(_active_peer.call("get_steam_id_for_peer_id", peer_id))

func _admission_error(peer_id: int, steam_id: int) -> String:
	if lobby_id == 0 or _steam == null or int(_steam.getLobbyOwner(lobby_id)) != _host_id:
		return "The lobby owner changed. Host migration is unavailable."
	if not _is_member(my_id()) or not _is_member(steam_id):
		return "Connection rejected: the Steam account is not a member of this lobby."
	if int(_steam.getNumLobbyMembers(lobby_id)) > _session().player_limit():
		return "Connection rejected: the lobby exceeds the player limit."
	if is_host():
		if steam_id == _host_id:
			return "Connection rejected: duplicate host identity."
		for admitted_peer in _admitted:
			if admitted_peer != peer_id and int(_admitted[admitted_peer]) == steam_id:
				return "Connection rejected: duplicate Steam identity."
		if not _admitted.has(peer_id) and _admitted.size() >= _session().player_limit() - 1:
			return "Connection rejected: the team is full."
	elif peer_id == 1 and steam_id != _host_id:
		return "Connection rejected: the server is not the lobby owner."
	return ""

func _peer_authenticating(peer_id: int) -> void:
	if _auth_api == null:
		return
	var reason := _admission_error(peer_id, _transport_id(peer_id))
	if not reason.is_empty():
		_reject_peer(peer_id, reason)
		return
	var description := ModVersion.local_description()
	if description.is_empty():
		_reject_peer(peer_id, "Local co-op build manifest is unavailable.")
		return
	var packet := {"kind": "hello", "lobby": str(lobby_id), "version": description}
	packet.merge(_campaign_admission().hello())
	if _auth_api.send_auth(peer_id, JSON.stringify(packet).to_utf8_buffer()) != OK:
		_reject_peer(peer_id, "Couldn't send co-op authentication.")

func _receive_auth(peer_id: int, bytes: PackedByteArray) -> void:
	if _auth_api == null or _rejection_tokens.has(peer_id):
		return
	if bytes.is_empty() or bytes.size() > AUTH_MAX_BYTES:
		_reject_peer(peer_id, "Invalid co-op authentication packet.")
		return
	var parsed := JSON.new()
	if parsed.parse(bytes.get_string_from_utf8()) != OK or not parsed.data is Dictionary:
		_reject_peer(peer_id, "Invalid co-op authentication packet.")
		return
	var data: Dictionary = parsed.data
	var kind: Variant = data.get("kind")
	if not kind is String:
		_reject_peer(peer_id, "Invalid co-op authentication message type.")
		return
	if kind == "admit":
		if is_host() or peer_id != 1 or not _host_admission_checked or not data.get("ticket") is Dictionary or not _campaign_admission().accept_ticket(data.ticket):
			_reject_peer(peer_id, "Invalid host arrival permit.")
			return
		_admitted[peer_id] = _transport_id(peer_id)
		if _auth_api.complete_auth(peer_id) != OK: _reject_peer(peer_id, "Could not finish host admission.")
		return
	if kind == "reject":
		var reason := "Co-op connection rejected: " + str(data.get("reason", "authentication failed")).left(256)
		if peer_id == 1 and not is_host():
			_connection_error = reason
		_set_status(reason)
		_rejection_sequence += 1
		_rejection_tokens[peer_id] = _rejection_sequence
		_disconnect_rejected(peer_id)
		return
	var packet_lobby: Variant = data.get("lobby")
	if kind != "hello" or not packet_lobby is String or packet_lobby != str(lobby_id) or data.get("admission") != 2 or not data.get("version") is Dictionary:
		_reject_peer(peer_id, "Co-op authentication belongs to another lobby.")
		return
	var reason := ModVersion.mismatch(ModVersion.local_description(), data.version)
	if reason.is_empty():
		reason = _admission_error(peer_id, _transport_id(peer_id))
	if not reason.is_empty():
		_reject_peer(peer_id, reason)
		return
	if not is_host() and peer_id == 1:
		_host_admission_checked = true
		return
	if is_host():
		if not data.get("join_nonce") is String:
			_reject_peer(peer_id, "Missing join nonce.")
			return
		var decision: Dictionary = _campaign_admission().reserve(peer_id, "steam:%d" % _transport_id(peer_id), data.join_nonce)
		if decision.has("error"):
			_reject_peer(peer_id, str(decision.error))
			return
		if _auth_api.send_auth(peer_id, JSON.stringify({"kind": "admit", "ticket": decision.ticket}).to_utf8_buffer()) != OK:
			_reject_peer(peer_id, "Could not send the arrival permit.")
			return
	_admitted[peer_id] = _transport_id(peer_id)
	if _auth_api.complete_auth(peer_id) != OK:
		_reject_peer(peer_id, "Couldn't finish co-op authentication.")

func _reject_peer(peer_id: int, reason: String) -> void:
	if _auth_api == null or _rejection_tokens.has(peer_id):
		return
	_campaign_admission().forget(peer_id)
	_admitted.erase(peer_id)
	_set_status(reason)
	if not is_host() and peer_id == 1:
		_connection_error = reason
	if _auth_api.get_authenticating_peers().has(peer_id):
		# Allow one poll cycle for a useful remote rejection message. No game RPCs
		# are possible because this peer has never completed authentication.
		_rejection_sequence += 1
		var token := _rejection_sequence
		_rejection_tokens[peer_id] = token
		_auth_api.send_auth(peer_id, JSON.stringify({"kind": "reject", "reason": reason.left(256)}).to_utf8_buffer())
		get_tree().create_timer(0.15, true).timeout.connect(func():
			if _auth_api != null and _rejection_tokens.get(peer_id, -1) == token:
				_disconnect_rejected(peer_id)
		)
	else:
		_disconnect_rejected(peer_id)

func _disconnect_rejected(peer_id: int) -> void:
	var rejected_server := not is_host() and peer_id == 1
	if _auth_api != null:
		if _auth_api.get_peers().has(peer_id) and _active_peer != null:
			# SceneMultiplayer.disconnect_peer intentionally suppresses its local
			# peer_disconnected signal. Use the transport for admitted peers so
			# MPSession, MPSaves and the remaining clients remove their state.
			_active_peer.disconnect_peer(peer_id)
		else:
			_auth_api.disconnect_peer(peer_id)
	_admitted.erase(peer_id)
	_rejection_tokens.erase(peer_id)
	# Explicit disconnect_peer does not consistently emit a local failure signal.
	# Always release the failed client's lobby and auth gate so it can retry/LAN.
	if rejected_server:
		leave.call_deferred(_connection_error)

func _peer_auth_failed(peer_id: int) -> void:
	_campaign_admission().forget(peer_id)
	_admitted.erase(peer_id)
	var locally_rejected := _rejection_tokens.has(peer_id)
	_rejection_tokens.erase(peer_id)
	if not is_host() and peer_id == 1:
		if _connection_error.is_empty():
			_connection_error = "Co-op authentication timed out or was rejected. Check lobby membership and matching game/mod builds."
		leave.call_deferred(_connection_error)
	elif not locally_rejected:
		_set_status("A peer failed co-op authentication or timed out; the lobby remains open.")

func _peer_disconnected(peer_id: int) -> void:
	_admitted.erase(peer_id)
	_rejection_tokens.erase(peer_id)

func _revalidate_members() -> void:
	if _auth_api == null:
		return
	if int(_steam.getLobbyOwner(lobby_id)) != _host_id or not _is_member(my_id()):
		leave.call_deferred("Lobby membership changed. Rejoin through the host's lobby.")
		return
	for peer_id in _admitted.keys():
		var reason := _admission_error(peer_id, _transport_id(peer_id))
		if not reason.is_empty():
			_reject_peer(peer_id, reason)

func _publish_campaign_state() -> void:
	if not is_host():
		return
	var value := "menu" if Util.is_in_main_menu() else "active"
	if value == _campaign_advertised:
		return
	_campaign_advertised = value
	_steam.setLobbyData(lobby_id, "coop_campaign", value)
	_steam.setLobbyData(lobby_id, "coop_reconnect", "whole-team-checkpoint-v1")

func _policy_notice() -> void:
	var chat := _session().get_node_or_null("Chat")
	if chat != null:
		chat.notice(RECONNECT_POLICY)
