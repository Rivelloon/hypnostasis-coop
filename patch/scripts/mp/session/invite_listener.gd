extends Node

const MPSession: = preload("res://scripts/mp/session/mp_session.gd")
const SteamLobbyScript: = preload("res://scripts/mp/session/steam_lobby.gd")
const LobbyPanel: = preload("res://scripts/mp/ui/lobby_panel.gd")

const PENDING_TIMEOUT_MS: = 10000

var _steam: Object
var _pending_lobby: = 0
var _pending_since: = 0
var _launch_lobby: = 0

func _ready() -> void :
	process_mode = Node.PROCESS_MODE_ALWAYS
	if not MPSession.feature_enabled() or not SteamLobbyScript.available():
		set_process(false)
		return
	_steam = Steamworks._steam
	_steam.join_requested.connect(_on_join_requested)
	_steam.join_game_requested.connect(_on_join_game_requested)
	var args: PackedStringArray = OS.get_cmdline_args()
	args.append_array(String(_steam.getLaunchCommandLine()).split(" ", false))
	_launch_lobby = _lobby_from_args(args)
	if _launch_lobby != 0:
		print("MPInvites: started from an invite to lobby %d, waiting for the main menu" % _launch_lobby)

func _process(_delta: float) -> void :
	var updater = get_node_or_null("/root/SteamAutoUpdate")
	if updater != null and updater.waiting: return
	if _launch_lobby != 0 and Util.is_in_main_menu():
		var lobby: = _launch_lobby
		_launch_lobby = 0
		if not SteamLobbyScript.launch_args_used:
			SteamLobbyScript.launch_args_used = true
			_request(lobby)
	if _pending_lobby == 0:
		return
	var s: = MPSession.current()
	var sl: Node = s.get_node_or_null("SteamLobby") if s != null else null
	if sl != null and sl.is_node_ready():
		print("MPInvites: joining lobby %d" % _pending_lobby)
		sl.join(_pending_lobby)
		_pending_lobby = 0
	elif Time.get_ticks_msec() - _pending_since > PENDING_TIMEOUT_MS:
		print("MPInvites: gave up on lobby %d: the session didn't start" % _pending_lobby)
		_pending_lobby = 0

func _on_join_requested(lobby: int, friend_id: int) -> void :
	print("MPInvites: join requested through %s" % _steam.getFriendPersonaName(friend_id))
	_request(lobby)

func _on_join_game_requested(_user: int, connect_string: String) -> void :
	_request(_lobby_from_args(connect_string.split(" ", false)))

func _request(lobby: int) -> void :
	var updater = get_node_or_null("/root/SteamAutoUpdate")
	if updater != null and updater.waiting:
		_launch_lobby = lobby
		return
	if lobby == 0:
		return
	var s: = MPSession.current()
	if s != null and not s.is_queued_for_deletion():
		return
	if not Util.is_in_main_menu():
		print("MPInvites: join refused: not in the main menu")
		if Util.Player() != null and not get_tree().paused:
			Util.simple_message("Return to the main menu to join a co-op game.")
		return
	print("MPInvites: ", LobbyPanel.open(get_tree()))
	_pending_lobby = lobby
	_pending_since = Time.get_ticks_msec()

func _lobby_from_args(args: PackedStringArray) -> int:
	var i: = args.find("+connect_lobby")
	if i >= 0 and i + 1 < args.size() and args[i + 1].is_valid_int():
		return args[i + 1].to_int()
	return 0
