
















extends Node

signal peer_entered_scene(id: int)
signal host_entered_my_scene

# Personal recipe buttons and rewards belong to the mixing player. All other
# focus targets keep the stock lock table, notifications and disconnect logic.
class CampaignFocusLocks:
	extends "res://scripts/mp/session/focus_locks.gd"

	func _grant(key: String, peer: int) -> bool:
		for target in get_tree().get_nodes_in_group("CoopPersonalRecipeFocus"):
			if str(target.get_path()) == key:
				return true
		return super._grant(key, peer)

const PORT: = 7777



static func port() -> int:
	for a in OS.get_cmdline_user_args() + OS.get_cmdline_args():
		if a.begins_with("--mp-port="):
			return a.get_slice("=", 1).to_int()
	return PORT
const MAX_CLIENTS: = 3
const SEND_INTERVAL: = 1.0 / 20.0
const MAIN_MENU: = "res://scenes/root.tscn"
const RemotePlayerScript: = preload("res://scripts/mp/session/remote_player.gd")

static var _instance: Node




const ENABLED: = true

static func feature_enabled() -> bool:
	return ENABLED

static func get_session(tree: SceneTree) -> Node:
	if is_instance_valid(_instance) and not _instance.is_queued_for_deletion():
		return _instance
	var s: Node = (load("res://scripts/mp/session/mp_session.gd") as GDScript).new()
	s.name = "MPSession"
	_instance = s

	tree.root.add_child.call_deferred(s)
	return s






static func current() -> Node:
	return _instance if is_instance_valid(_instance) else null


static func client_online() -> bool:
	var s: = current()
	return s != null and s.is_online() and not s.multiplayer.is_server()

var _remotes: Dictionary = {}
var _peer_scene: Dictionary = {}
var _peer_door: Dictionary = {}
var _my_scene: = ""
var _arrival_door: = ""
var _world: Node
var _net_transition: = ""
var _send_accum: = 0.0
var _status: Label
var _role: = "offline"
var _base_title: = ""
var _broken: Dictionary = {}


var friendly_fire := false
var _friendly_fire_revision := 0

# The transport keeps its hard four-player ceiling plus one rejection slot.
# Room capacity is host policy, not a client build-compatibility constant.
var _host_player_limit := 4
var _room_player_limit := 4

func player_limit() -> int:
	return _room_player_limit if is_online() and not multiplayer.is_server() else _host_player_limit

func player_limit_error() -> String:
	if not can_connect_here(): return "请回到合作大厅设置人数上限。"
	if not multiplayer.multiplayer_peer is OfflineMultiplayerPeer and (not is_online() or not multiplayer.is_server()):
		return "只有房主可以设置人数上限；连接期间请稍候。"
	var lobby = get_node_or_null("SteamLobby")
	if lobby != null and (lobby.busy() or (lobby.in_lobby() and not lobby.is_host())):
		return "房间正在连接，或你不是房主，请稍候。"
	var admission = get_node_or_null("CampaignAdmission")
	if admission != null and admission.connection_pending(): return "有队员正在加入，请等连接完成后修改。"
	return ""

func set_player_limit(value: int) -> String:
	if value not in [2, 3, 4]: return "人数上限只能选择 2、3 或 4 人（含房主）。"
	var reason = player_limit_error()
	if not reason.is_empty(): return reason
	if is_online() and multiplayer.get_peers().size() + 1 > value:
		return "当前房间人数超过所选上限，请先让队员离开。"
	var lobby = get_node_or_null("SteamLobby")
	if lobby != null and lobby.in_lobby():
		reason = lobby.apply_player_limit(value)
		if not reason.is_empty(): return reason
	_host_player_limit = value
	_room_player_limit = value
	var lan = get_node_or_null("LANAuth")
	if lan != null: lan.set_player_limit(value)
	if is_online(): _sync_player_limit.rpc(value)
	_update_status()
	return ""

@rpc("authority", "call_remote", "reliable")
func _sync_player_limit(value: int) -> void:
	if value in [2, 3, 4]: _room_player_limit = value

func set_friendly_fire(enabled: bool) -> void:
	if is_online() and multiplayer.is_server() and friendly_fire != enabled:
		_sync_friendly_fire.rpc(enabled, _friendly_fire_revision + 1)

@rpc("authority", "call_local", "reliable")
func _sync_friendly_fire(enabled: bool, revision: int) -> void:
	friendly_fire = enabled
	_friendly_fire_revision = revision
	for remote in _remotes.values():
		remote._update_collision()

func team_weapon_hit(victim: int, amount: float) -> void:
	if not is_online() or not friendly_fire or throwable_effect_depth > 0:
		return
	if multiplayer.is_server():
		_apply_team_hit(1, victim, amount)
	else:
		_request_team_hit.rpc_id(1, victim, amount, _friendly_fire_revision)

@rpc("any_peer", "call_remote", "reliable")
func _request_team_hit(victim: int, amount: float, revision: int) -> void:
	if multiplayer.is_server() and revision == _friendly_fire_revision:
		_apply_team_hit(multiplayer.get_remote_sender_id(), victim, amount)

func _apply_team_hit(shooter: int, victim: int, amount: float) -> void:
	if not friendly_fire or shooter == victim or not is_finite(amount) or amount <= 0:
		return
	if _my_scene == "" or not _team_member_live(shooter) or not _team_member_live(victim):
		return
	player_call(victim, "take_damage", [amount, 1, G.DamageType.NONE, G.DamageSource.OTHER])

func _team_member_live(peer: int) -> bool:
	if peer == 1:
		return Util.Player() != null and Util.Player().alive()
	var other = _remotes.get(peer)
	return is_instance_valid(other) and other.visible and not other.is_dead() and _peer_scene.get(peer, "") == _my_scene

var throwable_effect_depth: = 0


var host_break_depth: = 0

var _args: PackedStringArray = OS.get_cmdline_user_args() + OS.get_cmdline_args()
var _test_kill_ghoul: = false
var _test_break: = false
var _test_transition: = false
var _test_transition_back: = false
var _spawn_offset: = Vector3.ZERO






var host_difficulty: = -1
var _sent_difficulty: = -1


var host_seed: = 0
var _host_seed_heard: = false
var _sent_seed: = 0



var _was_in_menu: = false
var _coop_leaving_menu: = false

func _ready() -> void :
	process_mode = Node.PROCESS_MODE_ALWAYS
	var loading_guard: Node = preload("res://scripts/coop/loading_connection_guard.gd").new()
	loading_guard.name = "LoadingConnectionGuard"
	add_child(loading_guard)
	add_to_group("mp_session")
	_base_title = get_window().title
	_build_status_ui()


	for a in _args:
		if a.begins_with("--mp-test-difficulty="):
			var names: = a.get_slice("=", 1).to_upper().split(",")
			Util.set_difficulty(G.Difficulty[names[0]])
			print("MPSession: test difficulty %s" % names[0])
			if names.size() > 1:
				get_tree().create_timer(12.0, true, false, true).timeout.connect( func():
					Util.set_difficulty(G.Difficulty[names[1]])
					print("MPSession: test difficulty now %s" % names[1]))
	var shared: Node = (load("res://scripts/mp/session/shared_progress.gd") as GDScript).new()
	shared.name = "SharedProgress"
	add_child(shared)
	var injector: Node = (load("res://scripts/mp/session/level_injector.gd") as GDScript).new()
	injector.name = "LevelInjector"
	add_child(injector)
	var arms: Node = (load("res://scripts/mp/session/viewmodel_arms.gd") as GDScript).new()
	arms.name = "ViewmodelArms"
	add_child(arms)
	var saves: Node = (load("res://scripts/mp/session/mp_saves.gd") as GDScript).new()
	saves.name = "MPSaves"
	add_child(saves)
	var admission: Node = load("res://scripts/coop/campaign_admission.gd").new()
	admission.name = "CampaignAdmission"
	add_child(admission)
	var steam_lobby: Node = (load("res://scripts/mp/session/steam_lobby.gd") as GDScript).new()
	steam_lobby.name = "SteamLobby"
	add_child(steam_lobby)
	var shared_items: Node = (load("res://scripts/mp/session/shared_items.gd") as GDScript).new()
	shared_items.name = "SharedItems"
	add_child(shared_items)
	var campaign_items = preload("res://scripts/coop/campaign_items.gd").new()
	campaign_items.name = "CampaignItems"
	add_child(campaign_items)
	var item_gifts: Node = (load("res://scripts/mp/session/item_gifts.gd") as GDScript).new()
	item_gifts.name = "ItemGifts"
	add_child(item_gifts)
	var talk_locks: Node = (load("res://scripts/mp/session/talk_locks.gd") as GDScript).new()
	talk_locks.name = "TalkLocks"
	add_child(talk_locks)
	var focus_locks: Node = CampaignFocusLocks.new()
	focus_locks.name = "FocusLocks"
	add_child(focus_locks)
	var scoreboard: Node = (load("res://scripts/mp/session/scoreboard.gd") as GDScript).new()
	scoreboard.name = "Scoreboard"
	add_child(scoreboard)
	var chat: Node = (load("res://scripts/coop/team_chat.gd") as GDScript).new()
	chat.name = "Chat"
	add_child(chat)
	var death_feed: Node = (load("res://scripts/mp/session/death_feed.gd") as GDScript).new()
	death_feed.name = "DeathFeed"
	add_child(death_feed)
	var moderation: Node = (load("res://scripts/mp/session/moderation.gd") as GDScript).new()
	moderation.name = "Moderation"
	add_child(moderation)
	var starter_kit: Node = (load("res://scripts/mp/session/starter_kit.gd") as GDScript).new()
	starter_kit.name = "StarterKit"
	add_child(starter_kit)
	if _args.has("--mp-test-gift"):
		var gt: Node = (load("res://scripts/mp/test/gift_test_driver.gd") as GDScript).new()
		gt.name = "GiftTest"
		add_child(gt)
	for a in _args:
		if a.begins_with("--mp-test-npcs="):
			var nt: Node = (load("res://scripts/mp/test/npc_test_driver.gd") as GDScript).new()
			nt.name = "NpcTest"
			add_child(nt)
			break
	if _args.has("--mp-test-talk"):
		var tk: Node = (load("res://scripts/mp/test/talk_test_driver.gd") as GDScript).new()
		tk.name = "TalkTest"
		add_child(tk)
	if _args.has("--mp-test-npc-late"):
		var lt: Node = (load("res://scripts/mp/test/late_npc_test_driver.gd") as GDScript).new()
		lt.name = "LateNpcTest"
		add_child(lt)
	if _args.has("--mp-test-travel"):
		var tt: Node = (load("res://scripts/mp/test/travel_test_driver.gd") as GDScript).new()
		tt.name = "TravelTest"
		add_child(tt)
	if _args.has("--mp-test-door-sound"):
		var ds: Node = (load("res://scripts/mp/test/door_sound_test_driver.gd") as GDScript).new()
		ds.name = "DoorSoundTest"
		add_child(ds)
	if _args.has("--mp-test-conflict"):
		var ct: Node = (load("res://scripts/mp/test/conflict_test_driver.gd") as GDScript).new()
		ct.name = "ConflictTest"
		add_child(ct)
	if _args.has("--mp-test-save") or _args.has("--mp-test-race") or _args.has("--mp-test-late-join"):
		var t: Node = (load("res://scripts/mp/test/session_test_driver.gd") as GDScript).new()
		t.name = "SessionTest"
		add_child(t)
	# Publish fixed RPC paths before host()/join() can establish a peer.
	load("res://scripts/coop/valve_transactions.gd").install(self)
	load("res://scripts/coop/dark_altar_transactions.gd").install(self)
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)

	for a in _args:
		if a == "--host":
			host()
		elif a.begins_with("--join"):
			var ip: = a.get_slice("=", 1) if "=" in a else "127.0.0.1"
			var delay: = 0.0
			for x in _args:
				if x.begins_with("--mp-test-join-delay="):
					delay = float(x.get_slice("=", 1))
			if delay > 0.0:
				get_tree().create_timer(delay).timeout.connect(join.bind(ip))
			else:
				join(ip)
		elif a.begins_with("--spawn-offset="):
			var xz: = a.get_slice("=", 1).split(",")
			_spawn_offset = Vector3(float(xz[0]), 0.0, float(xz[1]))
		elif a == "--mp-test-kill-ghoul":
			_test_kill_ghoul = true
		elif a == "--mp-test-break":
			_test_break = true
		elif a == "--mp-test-break-host":
			get_tree().create_timer(1.0).timeout.connect( func(): _test_hit("Box2"))
		elif a == "--mp-test-transition":
			_test_transition = true
		elif a == "--mp-test-transition-back":
			_test_transition_back = true
	_update_status()

func _exit_tree() -> void :
	_close_peer()
	get_window().title = _base_title





func _close_peer() -> void :
	if not is_inside_tree():
		return
	var lan_gate := get_node_or_null("LANAuth")
	if lan_gate != null: lan_gate.release()
	var peer: = multiplayer.multiplayer_peer
	if peer != null and not peer is OfflineMultiplayerPeer:
		peer.close()
		_go_offline()
		_forget_peers()
		_clear_remotes()
		_host_heard_at = -1.0
		_heartbeat_accum = 0.0
		_role = "offline"
		_update_status()



func _go_offline() -> void :
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()

func is_online() -> bool:

	if not is_inside_tree():
		return false
	var peer: = multiplayer.multiplayer_peer
	if peer == null or peer is OfflineMultiplayerPeer or peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED: return false
	var lan_gate := get_node_or_null("LANAuth")
	if lan_gate != null and lan_gate.handles(peer) and not multiplayer.is_server(): return lan_gate.host_admitted()
	return true



func use_peer(peer: MultiplayerPeer, role: String) -> void :
	_host_lost = false
	multiplayer.multiplayer_peer = peer
	_coop_loading_guard().transport_started()
	_role = role
	print("MPSession: ", role)
	_update_status()

func get_role() -> String:
	return _role




func can_connect_here() -> bool:
	if Util.is_in_main_menu():
		return true
	var cs: = get_tree().current_scene
	return cs != null and cs.scene_file_path.begins_with("res://scenes/mp/")

func host() -> void :
	_host_lost = false
	if not can_connect_here():
		print("MPSession: refused to host: only from the main menu")
		return
	if not multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		_role = "Already connecting or connected. Disconnect before hosting."
		_update_status()
		return
	var peer: = ENetMultiplayerPeer.new()
	# The extra transport slot can only receive a readable 'team full' rejection.
	# SceneMultiplayer never admits it as a fourth client.
	var err: = peer.create_server(port(), MAX_CLIENTS + 1)
	if err != OK:
		_role = "host failed (%s)" % error_string(err)
		print("MPSession: ", _role)
		_update_status()
		return
	if not _install_lan_auth(peer, true): return
	multiplayer.multiplayer_peer = peer
	_coop_loading_guard().transport_started()
	_role = "host"
	print("MPSession: hosting on port %d" % port())
	_update_status()

func join(ip: String) -> void :
	_host_lost = false
	if not can_connect_here():
		print("MPSession: refused to join: only from the main menu")
		return
	if not multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		print("MPSession: refused to join: already connected")
		return
	var peer: = ENetMultiplayerPeer.new()
	var err: = peer.create_client(ip, port())
	if err != OK:
		_role = "join failed (%s)" % error_string(err)
		print("MPSession: ", _role)
		_update_status()
		return
	if not _install_lan_auth(peer, false): return
	multiplayer.multiplayer_peer = peer
	_coop_loading_guard().transport_started()
	_role = "connecting to %s" % ip
	print("MPSession: connecting to %s:%d" % [ip, port()])
	_update_status()

func _install_lan_auth(peer: ENetMultiplayerPeer, server: bool) -> bool:
	var gate := get_node_or_null("LANAuth")
	if gate == null:
		gate = load("res://scripts/coop/lan_auth.gd").new()
		gate.name = "LANAuth"
		add_child(gate)
	var reason: String = gate.install(peer, server, player_limit() - 1 if server else MAX_CLIENTS)
	if reason.is_empty(): return true
	peer.close()
	_role = reason
	print("MPSession: LAN refused: ", reason)
	_update_status()
	return false

func _lan_connection_failed(reason: String, expected_peer: MultiplayerPeer) -> void:
	# Ignore a delayed rejection/timeout from an already-closed transport.
	if multiplayer.multiplayer_peer != expected_peer: return
	_close_peer()
	_role = reason
	print("MPSession: ", reason)
	_update_status()

func _input(event: InputEvent) -> void :
	if not (event is InputEventKey and event.pressed and not event.echo) or is_online():
		return
	if event.keycode == KEY_F9:
		host()
	elif event.keycode == KEY_F10:
		join("127.0.0.1")



func _process(delta: float) -> void :
	_coop_flush_rpcs()
	if _watch_menu_exit():
		return
	var w: = get_tree().current_scene
	if w != _world and (w is Scene or _coop_is_subtitle_scene(w)):
		_on_world_entered(w)
	_keep_world_running()
	_track_local_death()
	_check_all_down()
	_send_player_state(delta)
	_check_host_alive(delta)
	_sync_difficulty()







const HEARTBEAT_INTERVAL: = 1.0
const HOST_SILENCE_LIMIT: = 30.0
const HOST_LOST_MENU_DELAY: = 3.0
var _heartbeat_accum: = 0.0
var _host_heard_at: = -1.0
var _host_lost: = false

func _check_host_alive(delta: float) -> void :
	if not is_online():
		return
	if multiplayer.is_server():
		_heartbeat_accum += delta
		if _heartbeat_accum >= HEARTBEAT_INTERVAL:
			_heartbeat_accum = 0.0
			_heartbeat.rpc()
		return
	var now: = Time.get_ticks_msec() / 1000.0
	if _host_heard_at < 0.0:
		_host_heard_at = now
	elif now - _host_heard_at > _coop_host_silence_limit():
		host_lost("Lost the connection to the host.")

@rpc("authority", "call_remote", "unreliable")
func _heartbeat() -> void :
	_host_heard_at = Time.get_ticks_msec() / 1000.0

func host_lost(reason: String) -> void :
	if _host_lost:
		return
	_host_lost = true
	print("MPSession: host lost: ", reason)
	_forget_peers()
	_close_peer()
	_clear_remotes()
	_host_heard_at = -1.0
	_role = reason
	_update_status()
	var lobby: = get_node_or_null("SteamLobby")
	if lobby != null and lobby.in_lobby():
		lobby.leave(reason)
	if Util.is_in_main_menu():
		_host_lost = false
		return
	Util.simple_message("%s Returning to the main menu." % reason)
	get_tree().create_timer(HOST_LOST_MENU_DELAY, true).timeout.connect(_return_to_menu)



func _return_to_menu() -> void :
	if Util.is_in_main_menu():
		return
	# Host loss must not wait forever for a save/barrier-owned pause.
	get_tree().paused = false
	print("MPSession: back to the main menu")
	Cursor.set_mode(Cursor.MODE_VISIBLE)
	Util.change_to_scene(MAIN_MENU, "", true)








const REVIVE_HEALTH: = 10
const DEATH_PROMPT_AT: = 7.0
var _alive_collision: = Vector2i(-1, -1)
var _local_died_at: = -1.0
var _clean_death_until: = -1.0

func _track_local_death() -> void :
	var p: = Util.Player()
	if p == null or not p.is_inside_tree() or Util.World() != get_tree().current_scene:
		return
	var now: = Time.get_ticks_msec() / 1000.0
	if not p._dead:
		if p.collision_layer != 0:
			_alive_collision = Vector2i(p.collision_layer, p.collision_mask)
		if _clean_death_until > now:
			_dismiss_death_leftovers(p)
		_local_died_at = -1.0
	else:
		if _local_died_at < 0.0:
			_local_died_at = now
			print("MPSession: I died; waiting for a revive")
		var view = p.get_viewport().get_camera_3d()
		var cinematic: bool = view != null and view != p.cam and view != p.get_node_or_null("CoopSpectator")
		var tutorials = get_node_or_null("TutorialPresenter")
		if cinematic or preload("res://scripts/coop/presentation_view.gd").active(p) or (tutorials != null and tutorials.is_presenting()):
			if Util.World() == null or not Util.World().is_ending: p.hud.screen_die.hide()
			if preload("res://scripts/coop/presentation_view.gd").active(p):
				preload("res://scripts/coop/presentation_view.gd").adjust_dead(p)
				p.cam.attributes.dof_blur_amount = 0.0
			if _is_downed_message(p.hud): p.hud.end_multiple_messages()
		else:
			_replace_death_prompt(p)
		if is_online() and not _group_reloading and not is_travel_busy() and now - _local_died_at > 3.0 and not p.has_node("CoopSpectator"):
			var camera = preload("res://scripts/coop/spectator_camera.gd").new()
			camera.name = "CoopSpectator"
			camera.session = self
			camera.player = p
			p.add_child(camera)

func request_revive(peer_id: int) -> void :
	var rescue = get_node_or_null("RescueCoordinator")
	if rescue:
		rescue.request(peer_id)

@rpc("authority", "call_remote", "reliable")
func _net_revive() -> void :
	# Retained only to invalidate the original free-revive RPC endpoint.
	return

func _revive_local(p: Node) -> void :
	var screen_was_up: bool = p.hud.screen_die.visible
	p.cancel_death_presentation()
	p._dead = false # Releasing spectator must not bring the death cover back.
	var spectator = p.get_node_or_null("CoopSpectator")
	if spectator != null:
		spectator.release_view()
		spectator.queue_free()
	get_node("PartyLife")._travel_downed = false
	p._trauma = 0
	if not preload("res://scripts/coop/presentation_view.gd").active(p): p._frozen = false
	p.velocity = Vector3.ZERO
	p.animation.stop()
	if _alive_collision.x >= 0:
		p.collision_layer = _alive_collision.x
		p.collision_mask = _alive_collision.y
	p.collision_standing.disabled = false
	p.collision_standing.process_mode = Node.PROCESS_MODE_INHERIT
	p.cam.attributes.dof_blur_amount = 0.0
	var yaw: float = p.eye.rotation.y
	p.eye.position = Vector3(0, p.STANDING_EYE_HEIGHT, 0)
	p.eye.rotation = Vector3(0, yaw, 0)
	p.rotation.x = 0.0
	p.rotation.z = 0.0
	p.screen_shake_layer.rotation_degrees = p._screen_shake_start_rotation
	p.cam.rotation = Vector3.ZERO
	p._cam_rotation_before_focus = p.cam.global_rotation
	p._mouse_input = Vector2.ZERO
	if screen_was_up:
		p.hud.animation.play_backwards("die_fade_in")



		p.hud.animation.animation_finished.connect( func(_anim: StringName):
			if is_instance_valid(p) and not p._dead:
				p.hud.screen_die.hide()
		, CONNECT_ONE_SHOT)
	preload("res://scripts/coop/player_effect_state.gd").cleanse_revived(p)
	p.set_health(REVIVE_HEALTH)
	p.set_process(true)
	_dismiss_death_leftovers(p)
	var died: = _local_died_at if _local_died_at >= 0.0 else Time.get_ticks_msec() / 1000.0
	_clean_death_until = died + DEATH_PROMPT_AT + 2.0






const ALL_DOWN_RELOAD_AFTER: = 5.0
var _all_down_since: = -1.0
var _group_reloading: = false

func _check_all_down() -> void :
	if _group_reloading or _my_scene == "" or not is_online() or not multiplayer.is_server():
		_all_down_since = -1.0
		return
	var p: = Util.Player()
	var down: = p != null and p._dead
	if down:
		for id in multiplayer.get_peers():
			var r: Node = _remotes.get(id)
			if _peer_scene.get(id, "") != _my_scene or r == null or not r.is_dead():
				down = false
				break
	if not down:
		_all_down_since = -1.0
		return
	var now: = Time.get_ticks_msec() / 1000.0
	if _all_down_since < 0.0:
		_all_down_since = now
		print("MPSession: everyone is down")
	elif now - _all_down_since >= ALL_DOWN_RELOAD_AFTER:
		_all_down_since = -1.0
		var saves: Node = get_node("MPSaves")
		print("MPSession: everyone is down, restoring the latest campaign checkpoint")
		if saves.load_latest_checkpoint():
			return
		# Never turn a team wipe into free healing with retained progress.
		_all_down_since = now + 25.0
		Util.simple_message("暂时无法恢复队伍检查点。可按 F10 重试；若没有有效档，请按 Esc 返回菜单重新开始。不会免费原地复活。" if TranslationServer.get_locale().begins_with("zh") else "No co-op checkpoint can be restored now. F10 retries; if none is valid, Esc opens the menu to restart.")

@rpc("authority", "call_remote", "reliable")
func _net_revive_in_place() -> void :
	return




func begin_group_load(near_host: bool = false) -> void :
	_group_reloading = true
	_local_died_at = -1.0
	_clean_death_until = -1.0
	if multiplayer.is_server():
		_broken.clear()
	else:
		_force_follow = true
		_place_after_load = near_host
	get_node("SharedProgress").resync_after_reload()

func cancel_group_load() -> void :
	_group_reloading = false
	_place_after_load = false



func join_host_keeping_state() -> void :
	_force_follow = true
	_follow_host_if_split.call_deferred()






const DOWNED_TEXT: = "You are down. Wait for a teammate to revive you."

func _downed_text() -> String:
	return "你已倒地。请留意救援倒计时；超时后需等待队友在铜绿法阵存档归队。" if TranslationServer.get_locale().begins_with("zh") else DOWNED_TEXT

func _is_death_prompt(choice_names: Array) -> bool:
	return choice_names.has(tr("Main Menu")) and choice_names.has(tr("Load Game"))

func _replace_death_prompt(p: Node) -> void :
	if not is_online():
		return
	var hud: Node = p.hud
	for m in hud.message_queue:
		if _is_death_prompt(m.choice_names):
			_make_downed_message(m)

	if hud.message_container.visible:
		var shown: Array = []
		for t in hud.message_choices_text:
			shown.push_back(t.text)
		if _is_death_prompt(shown):
			hud.end_multiple_messages()
			Util.multiple_messages([_downed_text()], true, [], [])
			print("MPSession: death prompt replaced")

func _make_downed_message(m) -> void :
	var text: Array[String] = [_downed_text()]
	var no_names: Array[String] = []
	var no_events: Array[Event] = []
	m.message = text
	m.choice_names = no_names
	m.choice_events = no_events
	m.use_choice = true
	print("MPSession: death prompt replaced")

func _is_downed_message(hud: Node) -> bool:
	return hud.messages.size() == 1 and hud.messages[0] in [DOWNED_TEXT, _downed_text()]

func _dismiss_death_leftovers(p: Node) -> void :
	p.cam.attributes.dof_blur_amount = 0.0
	if p.hud.screen_die.visible and not p.hud.animation.is_playing():
		p.hud.screen_die.hide()
	var hud: Node = p.hud

	for i in range(hud.message_queue.size() - 1, -1, -1):
		var m = hud.message_queue[i]
		if m.message.size() == 1 and m.message[0] in [DOWNED_TEXT, _downed_text()] and m.choice_names.is_empty():
			hud.message_queue.remove_at(i)
	if _is_downed_message(hud):
		print("MPSession: dismissed the downed message")
		hud.end_multiple_messages()
		Cursor.set_mode(Cursor.MODE_CAPTURED)

	if hud.message_container.visible:
		for t in hud.message_choices_text:
			if t.text == tr("Main Menu"):
				print("MPSession: dismissed the death prompt")
				hud.end_multiple_messages()
				Cursor.set_mode(Cursor.MODE_CAPTURED)
				break












var _menu_held_player: Node
var _menu_held_mode: = Node.PROCESS_MODE_INHERIT

func _keep_world_running() -> void :
	if Util.Player() != null and (not Util.Player().is_inside_tree() or Util.World() != get_tree().current_scene): return
	var coop_saves = get_node_or_null("MPSaves")
	var barrier = get_node_or_null("SceneBarrier")
	var recovery = get_node_or_null("RecoveryPanel")
	if (coop_saves and (coop_saves.saving() or coop_saves.loading())) or (barrier and barrier.is_waiting()) or (recovery and recovery.is_waiting()):
		return
	var p: = Util.Player()



	if p != null and is_online() and p._aether_time_stopped:
		# Defensive cleanup if entering a session from an active offline effect.
		p._end_aether_time_stop()
		p._aether_time_stop_ready_at_msec = 0
	if not is_instance_valid(_menu_held_player):
		_menu_held_player = null
	var menu_visible: bool = p != null and p.hud != null and p.hud.esc_menu.visible
	var menu_open: bool = menu_visible and is_online()
	if menu_visible and not is_online() and _menu_held_player == p and p != null:


		print("MPSession: offline with the menu open, pausing again")
		get_tree().paused = true
		p.process_mode = _menu_held_mode
		_menu_held_player = null
		return
	if menu_open:
		if get_tree().paused:
			get_tree().paused = false
		if _menu_held_player != p:
			print("MPSession: menu open, world keeps running")
			_menu_held_player = p


			if p.process_mode != Node.PROCESS_MODE_DISABLED:
				_menu_held_mode = p.process_mode
			p.process_mode = Node.PROCESS_MODE_DISABLED
	elif _menu_held_player != null and _menu_held_player.process_mode == Node.PROCESS_MODE_DISABLED:
		var held: = _menu_held_player
		_menu_held_player = null
		_release_player.call_deferred(held, _menu_held_mode)

func _release_player(p: Node, mode: int) -> void :
	while Input.is_action_pressed("esc") or Input.is_action_pressed("console") or Input.is_action_pressed("ui_cancel"):
		await get_tree().process_frame
	await get_tree().physics_frame
	await get_tree().physics_frame
	if is_instance_valid(p) and p.hud.esc_menu.visible:
		return
	if is_instance_valid(p) and p.process_mode == Node.PROCESS_MODE_DISABLED:
		p.process_mode = mode
		print("MPSession: menu closed, player released")

func _on_world_entered(w: Node) -> void :
	_coop_scene_ready.call_deferred(w)
	_world = w
	_my_scene = w.scene_file_path
	if _net_transition == _my_scene:
		_net_transition = ""
	_group_reloading = false
	_place_near_host = _place_after_load
	_place_after_load = false
	w.tree_exiting.connect(_on_world_exiting.bind(w))
	print("MPSession: entered ", _my_scene.get_file())
	if _args.has("--mp-test-surgeon-only"):
		for nm in ["Ghoul", "Alcoholic", "Schizo", "GhoulFemale"]:
			var e: = w.get_node_or_null("ViewportContainer/Viewport/" + nm)
			if e:
				e.queue_free()
	if _spawn_offset != Vector3.ZERO:
		_apply_spawn_offset.call_deferred(_spawn_offset)
		_spawn_offset = Vector3.ZERO
	_refresh_remote_presence()
	if is_online():
		_scene_entered.rpc(_my_scene, _arrival_door)
		_on_my_scene_ready.call_deferred()
		_check_host_presence.call_deferred()
		_follow_host_if_split.call_deferred()
	if _args.has("--mp-test-chaos-log"):
		var swaps: Array = []
		for sw in get_tree().current_scene.get("chaos_swaps") if get_tree().current_scene.get("chaos_swaps") != null else []:
			swaps.append("%s->%s" % [sw.path, String(sw.to).get_file().get_basename()])
		swaps.sort()
		print("MPSession: chaos swaps in %s (seed %d): %s" % [_my_scene.get_file(), Util.Seed(), ", ".join(swaps)])
	if _test_transition_back and multiplayer.is_server() and _my_scene.ends_with("mp_lobby2.tscn"):
		_test_transition_back = false
		get_tree().create_timer(4.0).timeout.connect( func():
			print("MPSession: test transition back to mp_lobby")
			Util.change_to_scene("res://scenes/mp/mp_lobby.tscn", "DoorToLobby2")
		)




func _watch_menu_exit() -> bool:
	var cs: = get_tree().current_scene
	if cs == null:
		return false
	var in_menu: bool = Util.is_in_main_menu()
	var left: bool = _was_in_menu and not in_menu
	_was_in_menu = in_menu
	if not left:
		return false
	if _coop_leaving_menu or _group_reloading:
		_coop_leaving_menu = false
		return false
	print("MPSession: left the main menu for a single-player game (%s); leaving the session" % cs.scene_file_path.get_file())
	var l: = get_node_or_null("SteamLobby")
	if l != null and l.has_method("leave"):
		l.leave("Left for a single-player game.")
	_close_peer()
	_clear_remotes()
	queue_free()
	return true


func _on_my_scene_ready() -> void :
	if not multiplayer.is_server():
		return
	for id in _peer_scene:
		if _peer_scene[id] == _my_scene:
			_emit_peer_entered(id)

func _on_world_exiting(w: Node) -> void :
	if w != _world:
		return










	if is_online():
		var tree: = get_tree()
		tree.multiplayer_poll = false
		var resume: = tree.set_multiplayer_poll_enabled.bind(true)
		if not tree.process_frame.is_connected(resume):
			tree.process_frame.connect(resume, CONNECT_ONE_SHOT)
	_world = null
	_my_scene = ""
	_host_was_here = false
	_host_moved = false
	_place_near_host = false
	_refresh_remote_presence()
	var dest: = Util.next_scene_path
	var door: String = Util.get_spawn_door_path()
	_arrival_door = door
	if is_online():
		_scene_entered.rpc("", "")
	if _group_reloading:


		print("MPSession: reloading for the group")
		_arrival_door = ""
		_net_transition = ""
		return


	if dest == "" or dest == MAIN_MENU or (Util.World() == null and not _coop_is_subtitle_scene(w)):

		print("MPSession: leaving session")
		_close_peer()
		_clear_remotes()
		queue_free()
		return
	if _net_transition == dest:
		_net_transition = ""
		return


	# Group travel is prepared before saving in Util. Never trust a bare
	# destination announced after the initiating world has already exited.
	if is_online():
		print("MPSession: local scene exit without a group transition envelope: ", dest)

@rpc("any_peer", "call_remote", "reliable")
func _scene_entered(scene: String, door: String) -> void :
	var id: = multiplayer.get_remote_sender_id()
	if is_instance_valid(_remotes.get(id)):
		_remotes[id].set_meta("coop_map_scene", "")
	_peer_scene[id] = scene
	_peer_door[id] = door
	if id == 1 and scene != "":
		_host_moved = true
	_refresh_remote_presence()
	if multiplayer.is_server() and scene != "" and scene == _my_scene:
		_emit_peer_entered(id)
	_check_host_presence.call_deferred()
	_follow_host_if_split.call_deferred()









var _host_moved: = false
var _force_follow: = false
var _place_after_load: = false
var _place_near_host: = false

func _follow_host_if_split() -> void :
	if not is_online() or multiplayer.is_server():
		return
	if _my_scene == "" and Util.is_in_main_menu():
		_follow_host_from_menu()
		return
	if _my_scene == "":
		return
	var host_scene: String = _peer_scene.get(1, "")
	if host_scene == "":
		return
	if host_scene == _my_scene:
		_force_follow = false
		return
	if not (_host_moved or _force_follow):
		return
	_force_follow = false
	var door: String = _peer_door.get(1, "")
	print("MPSession: the host is in %s, not here; following (%s)" % [host_scene.get_file(), door if door != "" else "next to the host"])
	_place_after_load = door == ""
	_go(host_scene, door)




func _follow_host_from_menu() -> void :
	var host_scene: String = _peer_scene.get(1, "")
	if host_scene == "":
		return
	if get_tree().paused and not get_node("CampaignAdmission").can_follow_paused_menu(host_scene):
		return
	if _group_reloading:
		return
	var door: String = _peer_door.get(1, "")
	print("MPSession: joining the host in %s from the menu (%s)" % [host_scene.get_file(), door if door != "" else "next to the host"])
	_force_follow = false
	_place_after_load = door == ""
	get_node("CampaignAdmission").prepare_fresh_follow(host_scene)
	FS.reset_game_state()
	_new_coop_world()
	_coop_leaving_menu = true
	var gate: Node = _coop_transition_gate()
	if gate != null:
		gate.follow_host(host_scene, door)



func start_from_menu(scene: String) -> void :
	print("MPSession: starting %s from the menu" % scene.get_file())
	FS.reset_game_state()
	_new_coop_world()
	_coop_leaving_menu = true
	Util.change_to_scene(scene)







func _new_coop_world() -> void :
	var d: = G.Difficulty.NORMAL
	if is_online() and not multiplayer.is_server():
		if host_difficulty >= 0:
			d = host_difficulty as G.Difficulty
		if _host_seed_heard:
			Util.LoadSeed(host_seed)
	else:
		Util.LoadSeed(randi())
	Util.set_difficulty(d)
	print("MPSession: new co-op game, difficulty %s, seed %d" % [G.Difficulty.keys()[d], Util.Seed()])

func _emit_peer_entered(id: int) -> void :
	print("MPSession: peer %d is in my scene" % id)
	var lst: Array = _broken.get(_my_scene, [])
	if not lst.is_empty():
		_net_remove_broken.rpc_id(id, lst)
	peer_entered_scene.emit(id)

func host_in_my_scene() -> bool:
	return is_online() and _my_scene != "" and _peer_scene.get(1, "") == _my_scene

var _host_was_here: = false
func _check_host_presence() -> void :
	if multiplayer.is_server():
		return
	var here: = host_in_my_scene()
	if here and not _host_was_here:
		print("MPSession: host is in my scene")
		_host_was_here = true
		host_entered_my_scene.emit()
	elif not here:
		_host_was_here = false

func peers_in_scene() -> Array[int]:
	var out: Array[int] = []
	if _my_scene == "" or not is_online():
		return out
	for id in multiplayer.get_peers():
		if _peer_scene.get(id, "") == _my_scene:
			out.append(id)
	return out


func scene_rpc(node: Node, method: StringName, args: Array = []) -> void :
	if _coop_defer_rpc("scene", 0, node, method, args):
		return
	for id in peers_in_scene():
		_send_scene_call(id, node, method, args)


func scene_rpc_to(id: int, node: Node, method: StringName, args: Array = []) -> void :
	if _coop_defer_rpc("to", id, node, method, args):
		return
	if peers_in_scene().has(id):
		_send_scene_call(id, node, method, args)


func host_rpc(node: Node, method: StringName, args: Array = []) -> void :
	if _coop_defer_rpc("host", 1, node, method, args):
		return
	if is_online() and _my_scene != "" and _peer_scene.get(1, "") == _my_scene:
		_send_scene_call(1, node, method, args)



# A packet addressed to the NPC itself is resolved by Godot before any
# GDScript guard runs. Route the four jester messages via the session so
# in-flight packets cannot resolve a freed NPC or reach a subsequent visit.
func _send_scene_call(id: int, node: Node, method: StringName, args: Array) -> void:
	if not node.is_in_group(&"coop_masked_jesters"):
		node.callv("rpc_id", [id, method] + args)
		return
	var epoch := _jester_epoch()
	if epoch <= 0 or not _world.is_ancestor_of(node):
		return
	var path := _world.get_path_to(node)
	match method:
		&"_net_report": _jester_report.rpc_id(id, _my_scene, epoch, path, args[0], args[1], args[2])
		&"_net_haunted": _jester_target.rpc_id(id, _my_scene, epoch, path, args[0])
		&"_net_jester": _jester_state.rpc_id(id, _my_scene, epoch, path, args[0], args[1], args[2], args[3], args[4])
		&"_net_hit": _jester_hit.rpc_id(id, _my_scene, epoch, path, args[0], args[1])
		_: node.callv("rpc_id", [id, method] + args)

func _jester_epoch() -> int:
	var barrier := get_node_or_null("SceneBarrier")
	if barrier == null or barrier.is_waiting() or not is_instance_valid(_world) or _world != Util.World():
		return 0
	if barrier._scene != _my_scene or barrier._late_world == null or barrier._late_world.get_ref() != _world:
		return 0
	return barrier._epoch if multiplayer.is_server() else barrier._completed_epoch

func _current_jester(sender: int, scene: String, epoch: int, path: NodePath) -> Node:
	if not is_online() or scene.is_empty() or scene != _my_scene or _peer_scene.get(sender, "") != scene:
		return null
	if epoch <= 0 or epoch != _jester_epoch():
		return null
	for npc in get_tree().get_nodes_in_group(&"coop_masked_jesters"):
		if not npc.is_queued_for_deletion() and _world.is_ancestor_of(npc) and _world.get_path_to(npc) == path:
			return npc
	return null

@rpc("any_peer", "call_remote", "unreliable")
func _jester_report(scene: String, epoch: int, path: NodePath, sanity: int, wants: bool, busy: bool) -> void:
	if not multiplayer.is_server(): return
	var sender := multiplayer.get_remote_sender_id()
	var npc := _current_jester(sender, scene, epoch, path)
	if npc == null: return
	if not npc._reports.has(sender):
		_jester_target.rpc_id(sender, scene, epoch, path, npc._haunted)
	npc._net_report(sanity, wants, busy)

@rpc("authority", "call_remote", "reliable")
func _jester_target(scene: String, epoch: int, path: NodePath, target: int) -> void:
	var npc := _current_jester(multiplayer.get_remote_sender_id(), scene, epoch, path)
	if npc != null: npc._net_haunted(target)

@rpc("any_peer", "call_remote", "unreliable_ordered")
func _jester_state(scene: String, epoch: int, path: NodePath, pos: Vector3, yaw: float, anim: String, looks: Array, asleep: bool) -> void:
	var npc := _current_jester(multiplayer.get_remote_sender_id(), scene, epoch, path)
	if npc != null: npc._net_jester(pos, yaw, anim, looks, asleep)

@rpc("any_peer", "call_remote", "reliable")
func _jester_hit(scene: String, epoch: int, path: NodePath, dmg: float, hit_group: int) -> void:
	var npc := _current_jester(multiplayer.get_remote_sender_id(), scene, epoch, path)
	if npc != null: npc._net_hit(dmg, hit_group)


func _coop_is_subtitle_scene(world: Node) -> bool:
	if world == null:
		return false
	var script: Script = world.get_script()
	if script != null and script.resource_path == "res://scripts/scenes/transition.gd":
		return true
	# Later original interludes have a plain Control root; their final Label
	# owns the subtitle transition. They still need normal scene presence.
	if not world is Control or not world.scene_file_path.begins_with("res://scenes/transition/"):
		return false
	for label in world.find_children("*", "Label", true, false):
		script = label.get_script()
		while script != null:
			if script.resource_path == "res://scripts/vgui/subtitle_text.gd" and str(label.get("next_scene")).begins_with("res://scenes/"):
				return true
			script = script.get_base_script()
	return false

func _coop_transition_gate() -> Node:
	var coordinator: Node = get_node_or_null("TravelCoordinator")
	return coordinator.gate if coordinator != null else null

## Called by Util BEFORE any save or scene teardown.
func coop_prepare_transition(destination: String, door: String) -> int:
	var gate: Node = _coop_transition_gate()
	return gate.prepare(destination, door) if gate != null else -1

@rpc("any_peer", "call_remote", "reliable")
func _req_transition(request_id: int, source_scene: String, destination: String, door: String, vote: int, story_source: String) -> void:
	if not multiplayer.is_server():
		return
	var gate: Node = _coop_transition_gate()
	if gate != null:
		gate.host_request(multiplayer.get_remote_sender_id(), request_id, source_scene, destination, door, vote, story_source)

@rpc("authority", "call_remote", "reliable")
func _do_transition(packet: Dictionary) -> void:
	var gate: Node = _coop_transition_gate()
	if gate != null:
		gate.receive_accept(packet)

@rpc("authority", "call_remote", "reliable")
func _transition_denied(request_id: int, reason: String) -> void:
	var gate: Node = _coop_transition_gate()
	if gate != null:
		gate.receive_denial(request_id, reason)

const LEAVING_WINDOW_MS: = 1000
var _go_at_ms: = - LEAVING_WINDOW_MS

func _go(dest: String, door: String, authorized: bool = false) -> void:
	if not authorized:
		var gate: Node = _coop_transition_gate()
		if gate != null:
			gate.follow_host(dest, door)
		return
	if _net_transition == dest and Util.next_scene_path == dest and get_tree().paused:
		return
	print("MPSession: following authorized transition to %s (%s)" % [dest.get_file(), door])
	_net_transition = dest
	_go_at_ms = Time.get_ticks_msec()
	Util.change_to_scene(dest, door)


func _send_player_state(delta: float) -> void :
	if not is_online():
		return
	var p: = Util.Player()
	if p != null and p.is_inside_tree():
		# Restore carried death before the first pose packet in a new world.
		get_node("PartyLife").restore_travel_death()
		_watch_actions(p)
	_send_accum += delta
	if _send_accum < SEND_INTERVAL:
		return
	_send_accum = 0.0
	if p == null or _my_scene == "" or not p.is_inside_tree():
		return
	var cam: Camera3D = p.cam
	var airborne: bool = not (p.is_on_floor() or p._snapped_to_stairs_last_frame or p._in_water or Util.FL_NOCLIP)
	_state.rpc(_my_scene, p.global_position, cam.global_position, cam.global_rotation.y, cam.global_rotation.x, _light_energies(p), _held_weapon(p), bool(p._dead), _gun_lights(p), _senses(p), airborne, _arms(p), MapPlayerMarker.region_for(p))





func _arms(p: Player) -> int:
	var out: = _actions << RemotePlayerScript.ARMS_ACTION_SHIFT
	if _pose_player != p.get_instance_id():
		_pose_player = p.get_instance_id()
		_pose_health = p.get_health()
		_pose_hurt_until = 0
	if p.get_health() < _pose_health:
		_pose_hurt_until = Time.get_ticks_msec() + 350
	_pose_health = p.get_health()
	if Time.get_ticks_msec() < _pose_hurt_until:
		out |= RemotePlayerScript.ARMS_HURT
	if p._is_crouched:
		out |= RemotePlayerScript.ARMS_CROUCH
	var w = p.weapon
	if not is_instance_valid(w) or not w.is_visible_in_tree():
		return out
	if w.is_reloading():
		out |= RemotePlayerScript.ARMS_RELOAD
	if w is WeaponThrowable:
		if w._ready_to_release:
			out |= RemotePlayerScript.ARMS_HOLD
	elif w.has_method("is_sighted") and w.is_sighted():
		out |= RemotePlayerScript.ARMS_AIM
	return out

var _actions: = 0
var _pose_player: int = 0
var _pose_health: float = 0.0
var _pose_hurt_until: int = 0
var _action_anim: = ""
var _action_anim_pos: = 0.0




func _watch_actions(p: Player) -> void :
	var w = p.weapon
	var anim: = ""
	var pos: = 0.0
	var acting: = false
	if is_instance_valid(w) and w.anim:
		anim = w.anim.current_animation
		if anim != "":
			pos = w.anim.current_animation_position
		if w is WeaponThrowable:
			acting = anim.begins_with("throw") and not anim.begins_with("throw_ready")
		elif w.is_melee:
			acting = anim.begins_with("attack")

	if acting and (anim != _action_anim or pos < _action_anim_pos):
		_actions = (_actions + 1) % RemotePlayerScript.ARMS_ACTION_WRAP
	_action_anim = anim
	_action_anim_pos = pos



func _senses(p: Player) -> Vector3:
	return Vector3(p.get_stealth_factor(), 1.0 if p.in_sanity_haven() else 0.0, 1.0 if p.is_unnoticed_after_door() else 0.0)



func _gun_lights(p: Node) -> Vector2:
	var w = p.weapon
	if not is_instance_valid(w) or not w.is_visible_in_tree():
		return Vector2.ZERO
	var out: = Vector2.ZERO
	var tac = w._attachment_tactical_light
	if is_instance_valid(tac) and tac._enabled and tac.light.visible:
		out.x = tac.light.light_energy
	var laser = w._attachment_laser
	if is_instance_valid(laser) and laser._enabled:
		out.y = 1.0
	return out


func _held_weapon(p: Node) -> String:
	var w = p.weapon
	if not is_instance_valid(w) or not w.is_visible_in_tree():
		return ""
	if w is WeaponThrowable:
		return "res://entities/items/%s.tscn" % w.get_current_throwable()
	return w._item_data.pickup_path if w._item_data else ""



func _light_energies(p: Node) -> PackedFloat32Array:
	var out: = PackedFloat32Array()
	for n in RemotePlayerScript.LIGHT_NODES:
		var l: = p.get_node_or_null(RemotePlayerScript.LIGHT_ROOT + "/" + n) as Light3D
		out.append(l.light_energy if l and l.is_visible_in_tree() else 0.0)
	return out


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _state(scene: String, feet: Vector3, eye: Vector3, yaw: float, pitch: float, lights: PackedFloat32Array, held: String, dead: bool, gun_lights: Vector2, senses: Vector3, airborne: bool, arms: int, map_region: String = "") -> void :
	var id: = multiplayer.get_remote_sender_id()


	if _peer_scene.get(id, "") != scene:
		return
	if id == 1 and _place_near_host and scene == _my_scene:
		var p: = Util.Player()
		if p and p.is_inside_tree():
			_place_near_host = false
			p.global_position = feet
			p.velocity = Vector3.ZERO
			print("MPSession: placed next to the host at ", feet)
	var r: Node3D = _remotes.get(id)
	if r == null:
		r = _spawn_remote(id)
	r.set_meta("coop_map_region", map_region.left(128))
	r.set_meta("coop_map_scene", scene)
	r.push_state(feet, eye, yaw, pitch, lights)
	r.set_held("" if dead else held)
	r.set_gun_lights(Vector2.ZERO if dead else gun_lights)
	r.set_dead(dead)
	r.set_arms(arms)
	r.senses = senses
	r.airborne = airborne

func _refresh_remote_presence() -> void :
	for id in _remotes:
		var r: Node3D = _remotes[id]
		if is_instance_valid(r):
			r.set_present(_my_scene != "" and _peer_scene.get(id, "") == _my_scene)


func get_remote_players() -> Dictionary:
	return _remotes

func _spawn_remote(id: int) -> Node3D:
	if _remotes.has(id):
		return _remotes[id]
	var r: = Node3D.new()
	r.set_script(RemotePlayerScript)
	r.setup(id)
	add_child(r)
	_remotes[id] = r
	_refresh_remote_presence()
	_update_status()
	return r

func _despawn_remote(id: int) -> void :
	var r: Node3D = _remotes.get(id)
	if r != null and is_instance_valid(r):
		r.queue_free()
	_remotes.erase(id)
	_peer_scene.erase(id)
	_peer_door.erase(id)
	_update_status()

func _clear_remotes() -> void :
	for id in _remotes.keys():
		_despawn_remote(id)






func damage_player(peer_id: int, dmg: int, slow_multiplier: float, damage_type: int, knockback_dir: Vector3, knockback: float, status_effect: int = -1, difficulty_scaled: bool = false) -> void :
	if peer_id == multiplayer.get_unique_id():
		_apply_player_damage(dmg, slow_multiplier, damage_type, knockback_dir, knockback, status_effect, difficulty_scaled)
	elif is_online() and _remotes.has(peer_id):
		_net_player_damage.rpc_id(peer_id, dmg, slow_multiplier, damage_type, knockback_dir, knockback, status_effect, difficulty_scaled)



const PLAYER_CALLS: = ["set_status_effect", "add_trauma", "add_trauma_ambient", "take_damage", "add_knockback", "heal", "add_sanity", "freeze", "unfreeze", "force_add_psychosis"]

const PLAYER_PROPS: = ["_under_despair_influence"]

func player_set(peer: int, prop: String, value) -> void :
	if peer == multiplayer.get_unique_id() or not is_online():
		_run_player_set(prop, value)
	elif _remotes.has(peer):
		_net_player_set.rpc_id(peer, prop, value)

@rpc("authority", "call_remote", "reliable")
func _net_player_set(prop: String, value) -> void :
	_run_player_set(prop, value)

func _run_player_set(prop: String, value) -> void :
	var p: = Util.Player()
	if p != null and prop in PLAYER_PROPS:
		p.set(prop, value)

func player_call(peer: int, method: String, args: Array) -> void :
	if peer == multiplayer.get_unique_id() or not is_online():
		_run_player_call(method, args)
	elif _remotes.has(peer):
		_net_player_call.rpc_id(peer, method, args)

@rpc("authority", "call_remote", "reliable")
func _net_player_call(method: String, args: Array) -> void :
	_run_player_call(method, args)

func _run_player_call(method: String, args: Array) -> void :
	var p: = Util.Player()
	if p == null or not method in PLAYER_CALLS:
		return
	p.callv(method, args)

@rpc("authority", "call_remote", "reliable")
func _net_player_damage(dmg: int, slow_multiplier: float, damage_type: int, knockback_dir: Vector3, knockback: float, status_effect: int, difficulty_scaled: bool) -> void :
	_apply_player_damage(dmg, slow_multiplier, damage_type, knockback_dir, knockback, status_effect, difficulty_scaled)

func _apply_player_damage(dmg: int, slow_multiplier: float, damage_type: int, knockback_dir: Vector3, knockback: float, status_effect: int = -1, difficulty_scaled: bool = false) -> void :
	var p: = Util.Player()
	if p == null:
		return
	if difficulty_scaled and Util.is_hard_or_harder():
		dmg = roundi(dmg * G.HARD_DAMAGE_MULT)
	print("MPSession: took %d damage from NPC" % dmg)
	p.take_damage(dmg, slow_multiplier, damage_type, G.DamageSource.ENEMY)
	if knockback > 0:
		p.add_knockback(knockback_dir, int(knockback))
	if status_effect >= 0:
		p.set_status_effect(status_effect as G.StatusEffect)



func mark_broken(path: NodePath) -> void :
	if not multiplayer.is_server() or _my_scene == "":
		return
	if not _broken.has(_my_scene):
		_broken[_my_scene] = []
	if not _broken[_my_scene].has(String(path)):
		_broken[_my_scene].append(String(path))



func is_marked_broken(scene: String, path: NodePath) -> bool:
	return _broken.get(scene, []).has(String(path))

@rpc("authority", "call_remote", "reliable")
func _net_remove_broken(paths: Array) -> void :
	for p in paths:
		var n: = get_node_or_null(NodePath(p))
		if n != null:
			print("MPSession: removing already-broken ", n.name)
			n.queue_free()



func _on_peer_connected(id: int) -> void :
	print("MPSession: peer connected ", id)
	_spawn_remote(id)
	if multiplayer.is_server() and _args.has("--mp-test-menu"):
		_run_menu_test()
	if multiplayer.is_server() and _args.has("--mp-test-arm"):
		var gl: = Util.Player().get_node_or_null("Eyes/ScreenShakeLayer/Camera3D/Arms/WeaponHolder/WeaponIdleAnimationLayer/v_glock")
		print("MPSession: test arming host with ", gl.name if gl else null)
		Util.Player().weapon = gl
	if multiplayer.is_server() and _args.has("--mp-test-revive"):

		get_tree().create_timer(11.0).timeout.connect( func():
			var r: Node = _remotes.get(id)
			var t: Node = r.get_node_or_null("ReviveTarget") if r else null
			print("MPSession: test revive: target dead=%s interact layer=%d" % [r.is_dead() if r else null, t.collision_layer if t else -1])
			if t and Util.Player()._is_interactable(t):
				t.interact()
		)



	if multiplayer.is_server():
		_sync_friendly_fire.rpc_id(id, friendly_fire, _friendly_fire_revision)
		_sync_player_limit.rpc_id(id, player_limit())
		_net_host_difficulty.rpc_id(id, int(Util.difficulty()), int(Util.Seed()))
	_scene_entered.rpc_id(id, _my_scene, _arrival_door)

@rpc("authority", "call_remote", "reliable")
func _net_host_difficulty(d: int, game_seed: int) -> void :
	host_difficulty = d
	host_seed = game_seed
	_host_seed_heard = true
	_sync_difficulty()



func _sync_difficulty() -> void :
	if not is_online():
		_sent_difficulty = -1
		_host_seed_heard = false
		return
	var mine: = int(Util.difficulty())
	if multiplayer.is_server() and not Util.has_stored_seed:



		Util.LoadSeed(Util.Seed())
	var my_seed: = int(Util.Seed())
	if multiplayer.is_server():
		if mine != _sent_difficulty or my_seed != _sent_seed:
			_sent_difficulty = mine
			_sent_seed = my_seed
			print("MPSession: difficulty %s, seed %d, sent to everyone" % [G.Difficulty.keys()[mine], my_seed])
			_net_host_difficulty.rpc(mine, my_seed)
		return
	if host_difficulty >= 0 and mine != host_difficulty:
		print("MPSession: difficulty %s -> host's %s" % [G.Difficulty.keys()[mine], G.Difficulty.keys()[host_difficulty]])
		Util.set_difficulty(host_difficulty as G.Difficulty)
	if _host_seed_heard and my_seed != host_seed:
		print("MPSession: seed %d -> host's %d" % [my_seed, host_seed])
		Util.LoadSeed(host_seed)


func world_difficulty() -> int:
	if is_online() and not multiplayer.is_server() and host_difficulty >= 0:
		return host_difficulty
	return int(Util.difficulty())

func _on_peer_disconnected(id: int) -> void :
	print("MPSession: peer disconnected ", id)
	_despawn_remote(id)

func _on_connected_to_server() -> void :
	_role = "client"
	_host_heard_at = Time.get_ticks_msec() / 1000.0
	print("MPSession: connected, my id ", multiplayer.get_unique_id())
	_force_follow = true
	_update_status()
	if _test_break:
		get_tree().create_timer(5.0).timeout.connect( func():
			_test_hit("Box1")
			_test_hit("Plank")
		)
	if _args.has("--mp-test-report-npcs"):
		var t: = Timer.new()
		t.wait_time = 5.0
		t.autostart = true
		t.timeout.connect( func():
			var w: Node = Util.World()
			if w == null or not w.is_node_ready():
				return
			var out: = []
			for e in w.find_children("*", "NPCBase", true, false):
				out.append("%s dead=%s anim=%s col_off=%s" % [e.name, e.dead(), e.state_machine.get_current_node(), e.physics_collider.disabled])
			print("MPSession: test npc report in %s: %s" % [_my_scene.get_file(), out])
		)
		add_child(t)
	if _args.has("--mp-test-kill-all"):
		var kill_delay: = 9.0
		for x in _args:
			if x.begins_with("--mp-test-kill-delay="):
				kill_delay = float(x.get_slice("=", 1))
		get_tree().create_timer(kill_delay).timeout.connect( func():
			for nm in ["Ghoul", "Alcoholic", "Schizo", "GhoulFemale"]:
				var e: = get_tree().current_scene.get_node_or_null("ViewportContainer/Viewport/" + nm)
				if e and not e.dead():
					print("MPSession: test lethal hit on ", nm)
					e.take_damage(1000.0, 1)
		)
	if _args.has("--mp-test-surgeon"):
		var surgeon: = func(): return get_tree().current_scene.get_node_or_null("ViewportContainer/Viewport/Surgeon")
		get_tree().create_timer(3.0).timeout.connect( func():
			print("MPSession: test surgeon wakeup from client")
			surgeon.call().boss_wakeup()
		)
		get_tree().create_timer(12.0).timeout.connect( func():
			for i in 3:
				surgeon.call().take_damage(100.0, 1)
			print("MPSession: test hit surgeon 3x100")
		)
		get_tree().create_timer(14.0).timeout.connect( func():
			var s = surgeon.call()
			print("MPSession: test surgeon on client: health=%.0f bar=%s invulnerable=%s" % [s._health, Util.HUD().is_boss_healthbar_enabled(), s._invulnerable])
		)
	if _test_kill_ghoul:
		get_tree().create_timer(3.0).timeout.connect( func():
			var g: = get_tree().current_scene.get_node_or_null("ViewportContainer/Viewport/Ghoul")
			if g != null:
				print("MPSession: test hit on ghoul")
				g.take_damage(1000.0, 1)
		)
	if _args.has("--mp-test-menu"):
		_run_menu_test()
	if _args.has("--mp-test-esc"):
		_run_esc_key_test()
	if _args.has("--mp-test-die"):
		get_tree().create_timer(2.0).timeout.connect( func():
			print("MPSession: test dying")
			Util.Player().die()
		)
		get_tree().create_timer(10.0).timeout.connect( func():
			var hud: Node = Util.Player().hud
			var names: Array = []
			for t in hud.message_choices_text:
				names.push_back(t.text)
			print("MPSession: test while down: box=%s messages=%s choices=%s" % [hud.message_container.visible, hud.messages, names])
			hud.confirm_choice()
			print("MPSession: test while down after confirm: box=%s" % hud.message_container.visible)
		)
		get_tree().create_timer(13.0).timeout.connect( func():
			var p: = Util.Player()
			print("MPSession: test after revive: dead=%s health=%s process=%s layer=%d prompt_open=%s" % [p._dead, p.get_health(), p.is_processing(), p.collision_layer, p.hud.message_container.visible])
		)
	if _args.has("--mp-test-throw"):
		_run_throw_test()
	if _test_transition:
		var delay: = 6.0
		for x in _args:
			if x.begins_with("--mp-test-transition-delay="):
				delay = float(x.get_slice("=", 1))
		get_tree().create_timer(delay).timeout.connect( func():
			var dest: = ["res://scenes/mp/mp_lobby2.tscn", "DoorBack"]
			for x in _args:
				if x.begins_with("--mp-test-transition-to="):
					dest = x.get_slice("=", 1).split("|")
			print("MPSession: test transition to %s" % dest[0].get_file())
			Util.change_to_scene(dest[0], dest[1])
		)

func _forget_peers() -> void :
	friendly_fire = false
	_friendly_fire_revision = 0
	_peer_scene.clear()
	_peer_door.clear()
	_host_was_here = false
	_host_moved = false
	_force_follow = false
	_place_after_load = false
	_place_near_host = false

func _on_connection_failed() -> void :
	var lan_gate := get_node_or_null("LANAuth")
	if lan_gate != null and lan_gate.handles(multiplayer.multiplayer_peer):
		_lan_connection_failed(lan_gate.failure_reason(), multiplayer.multiplayer_peer)
		return
	_forget_peers()
	_role = "connection failed"
	print("MPSession: ", _role)
	_go_offline()
	_update_status()

func _on_server_disconnected() -> void :
	var lan_gate := get_node_or_null("LANAuth")
	if lan_gate != null and lan_gate.handles(multiplayer.multiplayer_peer) and not lan_gate.host_was_admitted():
		_lan_connection_failed(lan_gate.failure_reason(), multiplayer.multiplayer_peer)
		return
	host_lost("The host left the game.")



func _apply_spawn_offset(offset: Vector3) -> void :
	await get_tree().physics_frame
	var p: = Util.Player()
	if p != null:
		p.global_position += offset
		print("MPSession: spawn offset -> ", p.global_position)



func _run_esc_key_test() -> void :
	var tap: = func():
		var down: = InputEventAction.new()
		down.action = "esc"
		down.pressed = true
		Input.parse_input_event(down)
		await get_tree().create_timer(0.08, true, false, true).timeout
		var up: = InputEventAction.new()
		up.action = "esc"
		up.pressed = false
		Input.parse_input_event(up)
	var menu: = func() -> bool:
		return Util.Player().hud.esc_menu.visible
	get_tree().create_timer(2.0, true, false, true).timeout.connect( func():
		print("MPSession: test Esc #1 (open)")
		tap.call()
	)
	get_tree().create_timer(3.0, true, false, true).timeout.connect( func():
		print("MPSession: test after Esc #1: menu=%s paused=%s" % [menu.call(), get_tree().paused])
		print("MPSession: test Esc #2 (close)")
		tap.call()
	)
	get_tree().create_timer(4.5, true, false, true).timeout.connect( func():
		print("MPSession: test after Esc #2: menu=%s paused=%s player mode=%d" % [menu.call(), get_tree().paused, Util.Player().process_mode])
	)



func _run_menu_test() -> void :
	var ghoul: = func() -> Node3D:
		return get_tree().current_scene.get_node_or_null("ViewportContainer/Viewport/Ghoul")
	var g_pos: = [Vector3.ZERO]
	get_tree().create_timer(2.0).timeout.connect( func():
		print("MPSession: test opening Esc menu")
		get_tree().paused = true
		Util.Player().hud.esc_menu.show()
		g_pos[0] = ghoul.call().global_position
	)
	get_tree().create_timer(3.5, true).timeout.connect( func():
		var moved: float = ghoul.call().global_position.distance_to(g_pos[0])
		print("MPSession: test menu open 1.5s: paused=%s, player mode=%d, ghoul moved %.2f m" % [get_tree().paused, Util.Player().process_mode, moved])
		Util.Player().hud.esc_menu.hide()
	)
	get_tree().create_timer(4.0, true).timeout.connect( func():
		print("MPSession: test menu closed: paused=%s, player mode=%d" % [get_tree().paused, Util.Player().process_mode])
	)



func _run_throw_test() -> void :
	get_tree().create_timer(2.0).timeout.connect( func():
		var p: = Util.Player()
		var fl: = p.get_node_or_null("Eyes/ScreenShakeLayer/Camera3D/Flashlight") as Light3D
		if fl:
			print("MPSession: test flashlight on")
			fl.show()
	)
	var throw: = func(scene: String, offset: Vector3):
		var g: = get_tree().current_scene.get_node_or_null("ViewportContainer/Viewport/Ghoul") as Node3D
		if g == null:
			return
		var t: Node3D = (load(scene) as PackedScene).instantiate()
		Util.World().add_child(t)
		t.global_position = g.global_position + offset
		print("MPSession: test throw ", scene.get_file())
	get_tree().create_timer(3.0).timeout.connect(throw.bind("res://entities/throwables/throwable_molotov.tscn", Vector3(0, 2.5, 0)))
	get_tree().create_timer(5.0).timeout.connect(throw.bind("res://entities/throwables/throwable_nail_bomb.tscn", Vector3(1.5, 1.5, 0)))
	get_tree().create_timer(7.0).timeout.connect(throw.bind("res://entities/throwables/throwable_bottle.tscn", Vector3(0, 2.5, 0)))
	get_tree().create_timer(8.5).timeout.connect(throw.bind("res://entities/throwables/throwable_caustic_vial.tscn", Vector3(0, 2.5, 0)))

func _test_hit(node_name: String) -> void :
	var scene: = get_tree().current_scene
	var n: = scene.get_node_or_null(node_name) if scene else null
	if n != null:
		print("MPSession: test hit on ", node_name)
		n.take_damage(1000)

func _build_status_ui() -> void :
	var layer: = CanvasLayer.new()
	layer.layer = 100
	add_child(layer)
	_status = Label.new()
	_status.visible = _args.has("--coop-debug-overlay")
	_status.position = Vector2(12, 12)
	_status.add_theme_color_override("font_outline_color", Color.BLACK)
	_status.add_theme_constant_override("outline_size", 6)
	layer.add_child(_status)

func _update_status() -> void :
	if _status == null or not is_inside_tree():
		return
	var text: = "MP: %s" % _role
	if is_online():
		text += "   id %d   remotes %d" % [multiplayer.get_unique_id(), _remotes.size()]
	else:
		text += "   [F9 host / F10 join 127.0.0.1]"
	_status.text = text
	get_window().title = "%s  [%s]" % [_base_title, _role]

func _coop_scene_ready(w: Node) -> void:
	if not is_instance_valid(w):
		return
	if not w.is_node_ready():
		await w.ready
	await get_tree().process_frame
	if not is_instance_valid(w) or w != Util.World():
		return
	var barrier = get_node_or_null("SceneBarrier")
	if barrier:
		barrier.world_ready(w)
	var saves = get_node_or_null("MPSaves")
	if saves and saves.has_method("notify_scene_ready"):
		saves.notify_scene_ready()
	_coop_loading_guard().world_ready(w)

func is_travel_busy() -> bool:
	var travel = get_node_or_null("TravelCoordinator")
	var rescue = get_node_or_null("RescueCoordinator")
	return _group_reloading or (travel != null and travel.is_busy()) or (rescue != null and rescue.is_busy())

var _coop_queued_rpcs: Array = []
var _coop_flushing := false

func _coop_defer_rpc(kind: String, peer: int, node: Node, method: StringName, args: Array) -> bool:
	var saves = get_node_or_null("MPSaves")
	if _coop_flushing or saves == null or not saves.saving():
		return false
	_coop_queued_rpcs.append([kind, peer, weakref(node), method, args.duplicate(true), _my_scene])
	return true

func _coop_flush_rpcs() -> void:
	var saves = get_node_or_null("MPSaves")
	if _coop_queued_rpcs.is_empty() or (saves and saves.saving()):
		return
	var pending := _coop_queued_rpcs
	_coop_queued_rpcs = []
	_coop_flushing = true
	for call in pending:
		var n: Node = call[2].get_ref()
		if not is_instance_valid(n) or not n.is_inside_tree() or call[5] != _my_scene:
			continue
		match call[0]:
			"scene": scene_rpc(n, call[3], call[4])
			"to": scene_rpc_to(call[1], n, call[3], call[4])
			"host": host_rpc(n, call[3], call[4])
	_coop_flushing = false

func _coop_loading_guard() -> Node:
	return get_node("LoadingConnectionGuard")

func _coop_host_silence_limit() -> float:
	var guard: Node = get_node_or_null("LoadingConnectionGuard")
	return guard.host_silence_limit() if guard != null else HOST_SILENCE_LIMIT
