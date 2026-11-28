













extends Node

signal rows_changed

const PanelScript: = preload("res://scripts/mp/ui/scoreboard_panel.gd")
const PING_INTERVAL: = 1.0
const SEND_INTERVAL: = 1.0
const NAME_MAX: = 32



var rows: Dictionary = {}
var _dirty: = false
var _ping_accum: = 0.0
var _send_accum: = 0.0
var _was_dead: = false
var _hello_sent: = false
var _sent_name := ""
var _name_accum := 0.0
var _log: = (OS.get_cmdline_user_args() + OS.get_cmdline_args()).has("--mp-test-scoreboard")
var _logged: = ""

func _ready() -> void :
	process_mode = Node.PROCESS_MODE_ALWAYS
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	if _log:
		rows_changed.connect(_log_rows)
	var panel: = CanvasLayer.new()
	panel.set_script(PanelScript)
	panel.name = "Panel"
	add_child(panel)

func _session() -> Node:
	return get_parent()

func _online() -> bool:
	var s: = _session()
	return s != null and s.is_online()

func _is_host() -> bool:
	return _online() and multiplayer.is_server()

func my_id() -> int:
	return multiplayer.get_unique_id() if _online() else 0

func _process(delta: float) -> void :
	if not _online():
		if not rows.is_empty() or _hello_sent:
			rows.clear()
			_hello_sent = false
			_was_dead = false
			rows_changed.emit()
		return
	if not multiplayer.is_server() and 1 not in multiplayer.get_peers():
		return
	_name_accum += delta
	var name_now := _sent_name
	var retry := _name_accum >= 2.0 and not rows.has(my_id())
	if not _hello_sent or _name_accum >= 2.0:
		_name_accum = 0.0
		name_now = _my_name()
	if not _hello_sent or retry or (not name_now.is_empty() and name_now != _sent_name):
		_sent_name = name_now
		_hello_sent = true
		if multiplayer.is_server():
			_register(1, name_now)
		else:
			_net_hello.rpc_id(1, name_now)
	_watch_local_down()
	if not multiplayer.is_server():
		return
	_refresh_live_flags()
	_ping_accum += delta
	if _ping_accum >= PING_INTERVAL:
		_ping_accum = 0.0
		var now: = Time.get_ticks_usec()
		for id in multiplayer.get_peers():
			_net_ping.rpc_id(id, now)
	_send_accum += delta
	if _dirty or _send_accum >= SEND_INTERVAL:
		_send_accum = 0.0
		_dirty = false
		_net_rows.rpc(rows)
		rows_changed.emit()

func _my_name() -> String:
	var l: = _session().get_node_or_null("SteamLobby")
	if l != null and l._steam != null:
		var n: String = l._steam.getPersonaName()
		if n.strip_edges() != "":
			return n
	if Steamworks._steam != null:
		return str(Steamworks._steam.getPersonaName()).strip_edges()
	return ""



func display_name(id: int) -> String:
	var row: Dictionary = rows.get(id, {})
	if not str(row.get("name", "")).is_empty():
		return row.name
	if id == my_id():
		var local_name := _my_name()
		if not local_name.is_empty(): return local_name
	var peer := multiplayer.multiplayer_peer
	if peer != null and id in multiplayer.get_peers() and peer.has_method("get_steam_id_for_peer_id") and Steamworks._steam != null:
		var steam_id: int = peer.get_steam_id_for_peer_id(id)
		if steam_id != 0:
			var persona: String = Steamworks._steam.getFriendPersonaName(steam_id)
			if not persona.strip_edges().is_empty(): return persona
	return tr("队友") if TranslationServer.get_locale().begins_with("zh") else "Teammate"

func _register(id: int, player_name: String) -> void :
	player_name = player_name.replace("\n", " ").replace("\r", " ").replace("\t", " ").strip_edges().left(NAME_MAX)
	if player_name == "":
		if rows.has(id):
			player_name = rows[id].name
		else:
			var used: Array = []
			for row in rows.values():
				used.append(row.name)
			var slot := 1
			while used.has("Teammate %d" % slot):
				slot += 1
			player_name = "Teammate %d" % slot
	if rows.has(id):
		rows[id].name = player_name
	else:
		rows[id] = {"name": player_name, "kills": 0, "downs": 0, "revives": 0, "ping": 0, "dead": false, "loading": false}
	_dirty = true

func _bump(id: int, key: String) -> void :
	if rows.has(id):
		rows[id][key] += 1
		_dirty = true

@rpc("any_peer", "call_remote", "reliable")
func _net_hello(player_name: String) -> void :
	if _is_host():
		_register(multiplayer.get_remote_sender_id(), player_name)

func _on_peer_disconnected(id: int) -> void :
	if rows.erase(id):
		_dirty = true
		rows_changed.emit()



func _refresh_live_flags() -> void :
	var s: = _session()
	var remotes: Dictionary = s.get_remote_players()
	for id in rows:
		var dead: = false
		var loading: = false
		if id == multiplayer.get_unique_id():
			var p: = Util.Player()
			dead = p != null and p._dead
			loading = s._my_scene == ""
		else:
			var r: Node = remotes.get(id)
			dead = r != null and r.is_dead()
			loading = s._peer_scene.get(id, "") == ""
		if rows[id].dead != dead or rows[id].loading != loading:
			rows[id].dead = dead
			rows[id].loading = loading
			_dirty = true



func credit_kill(peer_id: int) -> void :
	if _is_host():
		_bump(peer_id, "kills")



func _watch_local_down() -> void :
	var p: = Util.Player()
	var dead: = p != null and p._dead
	if dead and not _was_dead:
		if multiplayer.is_server():
			_bump(1, "downs")
		else:
			_net_down.rpc_id(1)
	_was_dead = dead

@rpc("any_peer", "call_remote", "reliable")
func _net_down() -> void :
	if _is_host():
		_bump(multiplayer.get_remote_sender_id(), "downs")



func note_revived_by(reviver: int) -> void :
	if not _online():
		return
	if multiplayer.is_server():
		_bump(reviver, "revives")
	else:
		_net_revive_credit.rpc_id(1, reviver)

@rpc("any_peer", "call_remote", "reliable")
func _net_revive_credit(reviver: int) -> void :
	if _is_host() and reviver != multiplayer.get_remote_sender_id():
		_bump(reviver, "revives")



@rpc("authority", "call_remote", "unreliable")
func _net_ping(sent_usec: int) -> void :
	_net_pong.rpc_id(1, sent_usec)

@rpc("any_peer", "call_remote", "unreliable")
func _net_pong(sent_usec: int) -> void :
	var id: = multiplayer.get_remote_sender_id()
	if not _is_host() or not rows.has(id):
		return
	var rtt: = roundi((Time.get_ticks_usec() - sent_usec) / 1000.0)
	var old: int = rows[id].ping

	var ping: = rtt if old == 0 else roundi(lerpf(old, rtt, 0.35))
	if ping != old:
		rows[id].ping = ping



@rpc("authority", "call_remote", "reliable")
func _net_rows(table: Dictionary) -> void :
	rows = table
	rows_changed.emit()

func _log_rows() -> void :
	var text: = JSON.stringify(rows)
	if text != _logged:
		_logged = text
		print("Scoreboard: ", text)
