































extends Node

const MPSession: = preload("res://scripts/mp/session/mp_session.gd")
const MPScripts: = preload("res://scripts/mp/session/mp_scripts.gd")
const EventSpawnStock: = preload("res://scripts/events/event_spawn.gd")
const EventSpawnMP: = preload("res://scripts/mp/world/event_spawn_mp.gd")
const CHECK_INTERVAL: = 0.25
const NOISY_AFTER: = 8
const SAME_EVENT_WINDOW_MS: = 2000

var _world: Node
var _session: Node
var _ready_done: = false
var _nodes: Array[Node] = []
var _node_set: Dictionary = {}
var _hooked: Array[Event] = []
var _free_watch: Dictionary = {}
var _everywhere: Dictionary = {}
var _last: Dictionary = {}
var _base: Dictionary = {}
var _flush_queued: = false
var _streak: Dictionary = {}
var _noisy: Dictionary = {}
var _accum: = 0.0
var _cursor: = -1
var _applying: = false
var _replaying: = false
var _local_fired_at: Dictionary = {}
var _replayed_at: Dictionary = {}
var _replay_from: Dictionary = {}
var _replay_queue: Array[String] = []


var _test_lag_ms: = 0
var _lag_from: = -1

func _lagged(f: Callable) -> bool:
	if _test_lag_ms <= 0 or _lag_from >= 0:
		return false
	var from: = multiplayer.get_remote_sender_id()
	get_tree().create_timer(_test_lag_ms / 1000.0, true).timeout.connect( func():
		_lag_from = from
		f.call()
		_lag_from = -1
	)
	return true

func _sender() -> int:
	return _lag_from if _lag_from >= 0 else multiplayer.get_remote_sender_id()
var _movers: Dictionary = {}
var _still: Dictionary = {}


const MOTION_KEYS: = ["pos_x", "pos_y", "pos_z", "rot_x", "rot_y", "rot_z"]
const STILL_MS: = 200

func _ready() -> void :
	process_mode = Node.PROCESS_MODE_ALWAYS
	for x in OS.get_cmdline_user_args() + OS.get_cmdline_args():
		if x.begins_with("--mp-test-lag="):
			_test_lag_ms = int(x.get_slice("=", 1))
	_world = get_parent()
	_session = MPSession.get_session(get_tree())
	_session.peer_entered_scene.connect(_on_peer_entered_scene)
	if _world.is_node_ready():
		_on_world_ready.call_deferred()
	else:
		_world.ready.connect(_on_world_ready, CONNECT_ONE_SHOT)


func _on_world_ready() -> void :

	for n in _world.find_children("*", "", true, false):
		if n.has_method("update_shop") and not _read_shop(n).is_empty():
			_shops.append(n)
			_shop_last[n] = _read_shop(n)
	for n in get_tree().get_nodes_in_group("Persist"):
		if _syncable(n):
			_nodes.append(n)
			_node_set[n] = true
			_set_synced(n, _read_state(n))
			n.tree_exiting.connect(_on_tracked_exiting.bind(n))
			_free_watch[n] = true



			if n is TriggerArea and n.oneshot:
				n.body_entered.connect(_on_oneshot_trigger_entered, CONNECT_DEFERRED)


	for n in _world.find_children("*", "NPCBase", true, false):

		if not n.has_node("NpcNet") and not _free_watch.has(n) and not _script_named(n, ["dolores", "dolores_haunt", "masked_jester"]):
			n.tree_exiting.connect(_on_tracked_exiting.bind(n))
			_free_watch[n] = true
	var events: = 0
	for ev in _world.find_children("*", "Event", true, false):
		if ev is EventSpawn and ev.get_script() == EventSpawnStock:
			MPScripts.swap_script(ev, EventSpawnMP)
		if _hook_event(ev):
			events += 1
		if ev is EventTransform and is_instance_valid(ev.target):
			if not _movers.has(ev.target):
				_movers[ev.target] = []
			_movers[ev.target].append(ev)



	for n in _world.find_children("*", "NPCBase", true, false):
		if n.has_node("NpcNet"):
			_mark_runs_everywhere(n.event_death)
	for n in _world.find_children("*", "BreakableStatic", true, false):
		_mark_runs_everywhere(n.event_break)
	_ready_done = true
	print("NetWorldState: tracking %d stateful nodes, %d events, %d shops" % [_nodes.size(), events, _shops.size()])

func _syncable(n: Node) -> bool:
	if not _world.is_ancestor_of(n) and n != _world:
		return false
	if "stateless" in n and n.stateless:
		return false
	if n.has_method("mp_syncs_itself"):
		return false
	if n is NPCBase and not n.has_node("NpcNet") and _script_named(n, STATE_SYNCED_NPCS):
		return true
	if n is Player or n is NPCBase or n is PickUp or n is ThrowableBase\
	or n is Breakable or n is BreakableStatic or n is TransformationCircle\
	or n is AudioStreamPlayer or n is AudioStreamPlayer3D or n is CanvasItem:
		return false
	var a: = n.get_parent()
	while a and a != _world:
		if a is NPCBase or a is Player or a is CanvasLayer:
			return false
		a = a.get_parent()


	return true

func _path(n: Node) -> String:
	return String(_world.get_path_to(n))



func _read_state(n: Node) -> Dictionary:
	var data: = {}
	if n.has_method("save_vars"):


		var dismissed = n.get("_parking_lot3_dismissed")
		n.save_vars(data)
		if dismissed != null:
			n.set("_parking_lot3_dismissed", dismissed)
			data["_parking_lot3_dismissed"] = dismissed
	FS.save_default(n, data)
	if _shops.has(n):


		data.erase("_shop_limits")
		data.erase("_shop_items")
	if n is RigidBody3D or n is CharacterBody3D:
		for k in ["pos_x", "pos_y", "pos_z", "rot_x", "rot_y", "rot_z"]:
			data.erase(k)


	if n is EventTransform and n.coop_transform_in_motion():
		data.erase("coop_target_pose")
	if n.has_method("mp_local_state_keys"):
		for k in n.mp_local_state_keys():
			data.erase(k)
	return data

func _state_hash(n: Node) -> int:
	return _read_state(n).hash()








func _in_motion(n: Node, data: Dictionary) -> bool:
	var tweening: = false
	for ev in _movers.get(n, []):
		if is_instance_valid(ev) and ev._tween and ev._tween.is_valid() and ev._tween.is_running():
			tweening = true
	var vals: = _motion_vals(data)
	var now: = Time.get_ticks_msec()
	var s: Array = _still.get(n, [])
	if s.is_empty() or s[0] != vals:

		_still[n] = [vals, now if not s.is_empty() or tweening else now - STILL_MS]
		return tweening or not s.is_empty()
	return tweening or now - int(s[1]) < STILL_MS

func _motion_vals(data: Dictionary) -> Array:
	var vals: = []
	for k in MOTION_KEYS:
		vals.append(data.get(k))
	return vals


func _mark_still(n: Node, data: Dictionary) -> void :
	_still[n] = [_motion_vals(data), Time.get_ticks_msec() - STILL_MS]



func _settled_state(n: Node) -> Dictionary:
	var data: = _read_state(n)
	var wallet = _session.get_node_or_null("PurchaseCoordinator")
	if wallet != null:
		for key in wallet.protected_state_keys(n): data.erase(key)
	if _script_named(n,["masked_servant"]): data.erase("_num_drinks_given")
	if _in_motion(n, data):
		_keep_base_motion(n, data)
	return data

func _keep_base_motion(n: Node, data: Dictionary) -> void :
	var base: Dictionary = _base.get(n, {})
	for k in MOTION_KEYS:
		if base.has(k):
			data[k] = base[k]
		else:
			data.erase(k)

func _process(delta: float) -> void :
	if not _ready_done:
		return
	_run_replays()
	var online: bool = _session.is_online()


	if not _nodes.is_empty():
		var count: = mini(_nodes.size(), ceili(_nodes.size() * delta / CHECK_INTERVAL))
		for k in count:
			_cursor = (_cursor + 1) % _nodes.size()
			_check_node(_nodes[_cursor], online)
	_accum += delta
	if _accum < CHECK_INTERVAL:
		return
	_accum = 0.0
	_rehook_events()
	_check_shops(online)


func _flush(online: bool) -> void :
	for n in _nodes:
		_check_node(n, online)

func _on_oneshot_trigger_entered(body: Node3D) -> void :
	if body is Player:
		_queue_flush()




func _queue_flush() -> void :
	if _flush_queued:
		return
	_flush_queued = true
	( func():
		_flush_queued = false





		if _ready_done and is_inside_tree():
			_flush(_session.is_online())
	).call_deferred()



func _check_node(n, online: bool) -> void :
	if not is_instance_valid(n):
		return





	if n.has_method("toggle_with_flicker_sound") and n.get("flicker") == true:
		return
	var data: = _settled_state(n)
	var h: = data.hash()
	if h == _last.get(n, 0):
		_streak[n] = 0
		if _noisy.has(n):
			_noisy.erase(n)
			if online:
				print("NetWorldState: %s settled, sharing" % _path(n))
				_send_state(n, data)
		return
	_last[n] = h
	_streak[n] = _streak.get(n, 0) + 1
	if _streak[n] >= NOISY_AFTER:
		if not _noisy.has(n):
			_noisy[n] = true
			print("NetWorldState: %s keeps changing; sharing it once it settles" % _path(n))
		return
	if online:
		print("NetWorldState: %s changed, sharing" % _path(n))
		_send_state(n, data)



func _send_state(n: Node, data: Dictionary) -> void :
	var base: Dictionary = _base.get(n, {})
	var delta: = {}
	for k in data:
		if not base.has(k) or _differs(base[k], data[k]):
			delta[k] = data[k]
	_base[n] = data
	# NPC deaths / host-authoritative breaks already execute this exact chain
	# once per endpoint. Client playback is not a new progress write.
	if not multiplayer.is_server(): delta = _without_client_event_progress(n, delta)
	if delta.is_empty() or not is_inside_tree():
		return
	if multiplayer.is_server():
		_session.scene_rpc(self, "_net_state", [_path(n), delta])
	else:
		_session.host_rpc(self, "_net_state_req", [_path(n), delta])


func _without_client_event_progress(n: Node, delta: Dictionary) -> Dictionary:
	if not n is Event or not _everywhere.has(n): return delta
	var allowed = delta.duplicate()
	allowed.erase("_activate_counter")
	allowed.erase("_disabled")
	return allowed


static func _differs(a: Variant, b: Variant) -> bool:
	return typeof(a) != typeof(b) or a != b

func _tracked(path: String) -> Node:
	var n: = _world.get_node_or_null(NodePath(path))
	return n if n != null and _node_set.has(n) else null




@rpc("any_peer", "call_remote", "reliable")
func _net_state_req(path: String, delta: Dictionary) -> void :
	if not multiplayer.is_server() or _lagged(_net_state_req.bind(path, delta)):
		return




	if _ready_done:
		_run_replays()
	var n: = _tracked(path)
	if n == null:
		return
	# Reject even already-in-flight legacy echoes of these two host-owned
	# Event fields. Keep every unrelated node/field on its existing path.
	delta = _without_client_event_progress(n, delta)
	if delta.is_empty(): return
	var wallet: Node = _session.get_node_or_null("PurchaseCoordinator")
	if wallet != null:
		delta = delta.duplicate()
		for key in wallet.protected_state_keys(n): delta.erase(key)
	_check_node(n, true)
	var used: = _merge_in(n, delta, "peer %d" % _sender())
	var now: = _settled_state(n)
	var result: = {}



	for k in used:
		if now.has(k):
			result[k] = now[k]
	_session.scene_rpc(self, "_net_state", [path, result])

@rpc("authority", "call_remote", "reliable")
func _net_state(path: String, delta: Dictionary) -> void :
	if _lagged(_net_state.bind(path, delta)):
		return
	if _ready_done:
		_run_replays()
	var n: = _tracked(path)
	if n == null:
		return


	_check_node(n, _session.is_online())
	_merge_in(n, delta, "the host")


func _merge_in(n: Node, delta: Dictionary, who: String) -> Dictionary:
	var data: = _read_state(n)
	if _in_motion(n, data):


		delta = delta.duplicate()
		for k in MOTION_KEYS:
			delta.erase(k)
	var changed: = false
	for k in delta:
		if not data.has(k) or _differs(data[k], delta[k]):
			changed = true
		data[k] = delta[k]
	if not changed:
		_set_synced(n, data)
		return delta
	print("NetWorldState: %s set by %s %s" % [_path(n), who, delta.keys()])
	var moved: = false
	for k in MOTION_KEYS:
		moved = moved or delta.has(k)
	_apply_state(n, data, moved)
	return delta

func _set_synced(n: Node, data: Dictionary) -> void :
	if _in_motion(n, data):
		data = data.duplicate()
		_keep_base_motion(n, data)
	_last[n] = data.hash()
	_base[n] = data


func _apply_state(n: Node, data: Dictionary, moved: = true) -> void :
	# The current Owl visit owns only this exact door's lock after its commit.
	# Generic late snapshots must neither unlock it early nor relock its exit.
	if _world != null and _world == Util.World() and _world.scene_file_path == "res://scenes/owl_room/owl_room.tscn":
		var phase: Node = _world.get_node_or_null("CoopOwlPhase")
		if phase != null and phase.has_method("managed_lock"):
			var locked = phase.managed_lock(n)
			if locked is bool:
				data = data.duplicate()
				data["is_locked"] = locked
	# The confirmed community visit owns only its two authored return doors.
	if _world != null and _world == Util.World() and _world.scene_file_path == "res://scenes/community_center/community_center1.tscn":
		var phase: Node = _world.get_node_or_null("CoopCommunityPhase")
		if phase != null and phase.has_method("managed_door_state"):
			var managed: Dictionary = phase.managed_door_state(n)
			if not managed.is_empty():
				data = data.duplicate()
				for key in managed: data[key] = managed[key]
	var was_open = n.is_toggled() if n is DoorTransform else null
	_applying = true
	FS.load_default(n, _with_defaults(n, data))
	if n.has_method("load_vars"):
		n.load_vars(data)


	if n.has_method("scene_loaded") and not n is Event:
		n.scene_loaded()
	if _world != null and _world == Util.World() and _world.scene_file_path == "res://scenes/community_center/community_center1.tscn":
		var phase: Node = _world.get_node_or_null("CoopCommunityPhase")
		if phase != null and phase.has_method("restore_managed_light"): phase.restore_managed_light(n)
	_applying = false
	var after: = _read_state(n)
	if moved:
		_mark_still(n, after)
	_set_synced(n, after)

	if n is DoorTransform and was_open != null and was_open != n.is_toggled():
		var s: AudioStream = n.sound_start_transform if n.is_toggled() else n.sound_reverse_transform
		if s:
			Util.play_sound(s, n.global_position)



func _with_defaults(n: Node, data: Dictionary) -> Dictionary:
	var d: = data.duplicate()
	if not d.has("visible") and "visible" in n:
		d["visible"] = n.visible
	if not d.has("playing") and (n is AudioStreamPlayer or n is AudioStreamPlayer3D):
		d["playing"] = n.playing
	return d

func _on_peer_entered_scene(id: int) -> void :
	if not multiplayer.is_server() or not _ready_done:
		return
	var all: = []
	for n in _nodes:
		if is_instance_valid(n):
			all.append([_path(n), _settled_state(n)])
	_net_full_state.rpc_id(id, all)
	for o in _shops:
		if is_instance_valid(o):
			var stock: = _read_shop(o)
			for item in stock:
				_net_shop_set.rpc_id(id, _path(o), item, stock[item])

@rpc("authority", "call_remote", "reliable")
func _net_full_state(all: Array) -> void :
	var changed: = 0
	for e in all:
		var n: = _world.get_node_or_null(NodePath(e[0]))
		if n == null or not _node_set.has(n):
			continue
		if _read_state(n).hash() != (e[1] as Dictionary).hash():
			_apply_state(n, e[1])
			changed += 1
		else:
			_set_synced(n, e[1])
	print("NetWorldState: host's level state applied (%d of %d differed)" % [changed, all.size()])



func _on_tracked_exiting(n: Node) -> void :
	if n.has_meta("mp_freed_by_teammate") or not n.is_queued_for_deletion():
		return
	if _world.is_queued_for_deletion() or not _world.is_inside_tree() or not _session.is_online():
		return
	print("NetWorldState: %s removed here, removing it for the others" % _path(n))
	_session.scene_rpc(self, "_net_freed", [_path(n)])

@rpc("any_peer", "call_remote", "reliable")
func _net_freed(path: String) -> void :
	var n: = _world.get_node_or_null(NodePath(path))
	if n == null or not _free_watch.has(n) or n.is_queued_for_deletion():
		return
	print("NetWorldState: %s removed by a teammate" % path)
	n.set_meta("mp_freed_by_teammate", true)
	n.queue_free()








var _shops: Array[Node] = []
var _shop_last: Dictionary = {}

func _read_shop(o: Node) -> Dictionary:
	var out: = {}
	for prop in ["_shop_items", "_shop_items_receptionist"]:
		var d = o.get(prop)
		if d is Dictionary:
			for item in d:
				if item == "backpack_expansion": continue
				if d[item] is Dictionary and d[item].has("limit"):
					out[item] = int(d[item]["limit"])
	return out

func _check_shops(online: bool) -> void :
	for o in _shops:
		_check_shop(o, online)

func _check_shop(o, online: bool) -> void :
	if not is_instance_valid(o):
		return
	var stock: = _read_shop(o)
	var wallet: Node = _session.get_node_or_null("PurchaseCoordinator")
	if wallet != null and wallet.manages_shop(o):
		_shop_last[o] = stock
		return
	var before: Dictionary = _shop_last.get(o, {})
	for item in stock:
		var d: int = stock[item] - int(before.get(item, stock[item]))
		if d != 0 and online:
			print("NetWorldState: shop %s: %s %+d (now %d), sharing" % [_path(o), item, d, stock[item]])
			_session.scene_rpc(self, "_net_shop", [_path(o), item, d])
	_shop_last[o] = stock


@rpc("any_peer", "call_remote", "reliable")
func _net_shop(path: String, item: String, d: int) -> void :
	var o: = _world.get_node_or_null(NodePath(path))
	var wallet: Node = _session.get_node_or_null("PurchaseCoordinator")
	if item == "backpack_expansion" or (wallet != null and wallet.manages_shop(o)): return
	if o == null or not _shops.has(o):
		return
	_check_shop(o, _session.is_online())
	var stock: = _read_shop(o)
	if not stock.has(item):
		return
	var limit: = maxi(0, int(stock[item]) + d)
	print("NetWorldState: shop %s: %s %+d (a teammate), now %d" % [path, item, d, limit])
	_set_shop(o, item, limit)


@rpc("authority", "call_remote", "reliable")
func _net_shop_set(path: String, item: String, limit: int) -> void :
	if item == "backpack_expansion": return
	var o: = _world.get_node_or_null(NodePath(path))
	var wallet := _session.get_node_or_null("PurchaseCoordinator")
	if wallet != null and wallet.manages_shop(o): return
	if o == null or not _shops.has(o) or _read_shop(o).get(item, limit) == limit:
		return
	print("NetWorldState: shop %s: %s now %d (host)" % [path, item, limit])
	_set_shop(o, item, limit)

func _set_shop(o: Node, item: String, limit: int) -> void :
	o.update_shop(item, limit)
	_shop_last[o] = _read_shop(o)
	var hud = Util.HUD()
	if hud and hud.is_shop_open() and hud._shop_owner == o:
		hud.toggle_shop()
		hud.toggle_shop()










const SHARED_EMIT_SCRIPTS: = [
	"animation_player_dynamic", "apartment_lights_control", "audio_dynamic", "audio_dynamic_3d", 
	"clock", "light_basic", "light_dynamic", "prop_abyss_gate", "prop_bhop_rock", "prop_car", 
	"prop_fallen_bear_head", "prop_parking_spikes", "prop_seesaw", "prop_swing", 
	"prop_transport_trute", "prop_vertical_platform", "scene_arena_guilt", "scene_b3", 
	"scene_boss_arena", "scene_parking_lot1a", "scene_sewer", "scene_slaughterhouse3a", 
	"scene_sulfur_pit", "sequence_altar_hint", "sequence_helix_guide", "surgeon_control", 


	"prop_fountain", 

	"butcher_anim", "girl", "hanged", "rotten", "eye_of_abyss", "cultist", "vicar", "stasis", 
]


const SHARED_EMIT_ONLY: = {
	"owlman": ["play_walk", "play_idle", "play_crouch"], 



	"afflicted": ["open_wall"], 
	"cultist_acolyte": ["raise_gates", "fade_and_teleport"], 
	"masked_sorrow": ["leave"], 
	"masked_fear": ["teleport_wrath"], 
	"masked_joy": ["begin_trial", "begin_sentence"], 
}


const NPC_LOCAL_EMITS: = {
	"surgeon": ["loot"], 
	"abomination": ["loot"], 
	"psilocybin": ["interact"], 
}

func _emit_listed(ev: EventEmit, table: Dictionary) -> bool:
	var s: Script = ev.target.get_script()
	while s:
		var n: = s.resource_path.get_file().get_basename()
		if table.has(n):
			return ev.emit_string in table[n]
		s = s.get_base_script()
	return false



const STATE_SYNCED_NPCS: = ["anima", "corvid_male", "afflicted", "cultist_acolyte"]


func _local_only(ev: Event) -> bool:
	# The original upgrade prompt owns a runtime Event callback. Replaying it
	# would upgrade/freeze another player without their choice or qualification.
	if ev.get_parent() is TriggerInteractSymbolUpgrade:
		return true





	var a: = ev.get_parent()
	while a and a != _world:
		if a is Viewport:
			break
		if a is CanvasItem or a is CanvasLayer:
			return true
		a = a.get_parent()



	if ev is EventVFX or ev is EventTrauma or ev is EventFlashlight:
		return true
	if ev is EventTeleport:
		return ev.target == null or ev.target is Player
	if ev is EventEmit:
		if _player_side(ev.target):
			return true



		if ev.target is NPCBase and ev.target.has_node("NpcNet"):
			return _emit_listed(ev, NPC_LOCAL_EMITS)
		return not _shared_emit(ev)
	if ev is EventVisibility or ev is EventProperties or ev is EventProcess or ev is EventTransform:
		return _player_side(ev.target)
	return ev is EventDoorTeleport or ev is EventFocus or ev is EventItem or ev is EventLoot\
	or ev is EventAilment or ev is EventMessage or ev is EventSceneChange or ev is EventShop\
	or ev is EventInteract or ev.get_script().resource_path.ends_with("event_callback.gd")

func _player_side(t: Node) -> bool:
	if not is_instance_valid(t) or t is CanvasItem:
		return true
	var a: = t
	while a:
		if a is Player or a is CanvasLayer:
			return true
		a = a.get_parent()
	return false

func _shared_emit(ev: EventEmit) -> bool:
	var s: Script = ev.target.get_script()
	while s:
		var n: = s.resource_path.get_file().get_basename()
		if n in SHARED_EMIT_SCRIPTS:
			return true
		if SHARED_EMIT_ONLY.has(n):
			return ev.emit_string in SHARED_EMIT_ONLY[n]
		s = s.get_base_script()
	return false

func _script_named(n: Node, names: Array) -> bool:
	var s: Script = n.get_script()
	while s:
		if s.resource_path.get_file().get_basename() in names:
			return true
		s = s.get_base_script()
	return false






func _hook_event(ev: Event) -> bool:
	if ev.has_meta("mp_hook"):
		return false
	_hooked.append(ev)
	_wrap_callback(ev)
	return true

func _wrap_callback(ev: Event) -> void :
	var old: Callable = ev._callback
	var wrapper: = func():
		_on_event_fired(ev)
		if old.is_valid():
			old.call()
	ev._callback = wrapper
	ev.set_meta("mp_hook", wrapper)

func _rehook_events() -> void :
	for ev in _hooked:
		if is_instance_valid(ev) and ev._callback != ev.get_meta("mp_hook"):
			_wrap_callback(ev)

func _on_event_fired(ev: Event) -> void :
	if _applying or not is_instance_valid(ev):
		return
	var path: = _path(ev)
	var now: = Time.get_ticks_msec()
	if _replaying:
		_replayed_at[path] = now
		return
	if not _session.is_online() or _everywhere.has(ev):
		return


	if now - int(_replayed_at.get(path, - SAME_EVENT_WINDOW_MS * 2)) < SAME_EVENT_WINDOW_MS:
		return


	_local_fired_at[path] = now
	_queue_flush()
	if _local_only(ev):
		return
	print("NetWorldState: event %s fired here, replaying for the others" % path)
	_session.scene_rpc(self, "_net_event", [path])

@rpc("any_peer", "call_remote", "reliable")
func _net_event(path: String) -> void :
	if _lagged(_net_event.bind(path)):
		return
	var ev: = _world.get_node_or_null(NodePath(path)) as Event
	if ev == null:
		return
	var now: = Time.get_ticks_msec()


	if now - int(_local_fired_at.get(path, - SAME_EVENT_WINDOW_MS * 2)) < SAME_EVENT_WINDOW_MS:
		return


	var from: = _sender()
	var last: Array = _replay_from.get(path, [])
	if not last.is_empty() and last[0] != from and now - int(last[1]) < SAME_EVENT_WINDOW_MS:
		return
	_replay_from[path] = [from, now]
	_replayed_at[path] = now
	_replay_queue.append(path)



func _run_replays() -> void :
	if _replay_queue.is_empty():
		return


	_flush(_session.is_online())
	var queue: = _replay_queue.duplicate()
	_replay_queue.clear()
	for path in queue:
		var ev: = _world.get_node_or_null(NodePath(path)) as Event
		if ev == null:
			continue
		print("NetWorldState: replaying event %s from a teammate" % path)



		_replaying = true
		ev.custom_activate()
		_replaying = false



		if ev.one_shot:
			ev._disabled = true


	for n in _nodes:
		if is_instance_valid(n):
			_set_synced(n, _read_state(n))

func _mark_runs_everywhere(ev: Event) -> void :

	MPScripts.host_only_chain_loot(ev)
	while ev != null and not _everywhere.has(ev):
		_everywhere[ev] = true
		ev = ev.next_event



func _enter_tree() -> void :
	var args: = OS.get_cmdline_user_args() + OS.get_cmdline_args()
	if args.has("--mp-test-perf"):

		get_tree().create_timer(3.0).timeout.connect( func():
			var t0: = Time.get_ticks_usec()
			for i in 50:
				for n in _nodes:
					if is_instance_valid(n):
						_read_state(n).hash()
			var us: = float(Time.get_ticks_usec() - t0) / (50.0 * maxi(_nodes.size(), 1))
			var kinds: = {}
			for n in _nodes:
				var s: Script = n.get_script()
				var k: = s.resource_path.get_file() if s else n.get_class()
				kinds[k] = kinds.get(k, 0) + 1
			print("NetWorldState: perf: %d nodes, %.1f us per state read; kinds %s" % [_nodes.size(), us, kinds])
		)
	if args.has("--mp-test-world"):
		multiplayer.connected_to_server.connect( func():
			get_tree().create_timer(2.0).timeout.connect( func():

				_world.get_node("EventHide").set_callback( func(): print("NetWorldState: test callback ran"))
			)
			get_tree().create_timer(3.0).timeout.connect( func():
				print("NetWorldState: test opening SlideDoor, unlocking LockedDoor, firing EventHide + EventSay")
				_world.get_node("SlideDoor").interact()
				_world.get_node("LockedDoor").unlock()
				_world.get_node("EventHide").activate()
				_world.get_node("EventSay").activate()
				var keeper: = _world.get_node("ShopKeeper")
				var stock: = _read_shop(keeper)
				var item: String = stock.keys()[0]
				print("NetWorldState: test buying one %s (stock %d)" % [item, stock[item]])
				keeper.update_shop(item, stock[item] - 1)
				print("NetWorldState: test firing EventLightOff, EventLowSan, EventProps")
				_world.get_node("EventLightOff").activate()
				_world.get_node("EventLowSan").activate()
				_world.get_node("EventProps").activate()
				print("NetWorldState: test firing EventSpawnTest")
				_world.get_node("EventSpawnTest").activate()
			)
			get_tree().create_timer(6.0).timeout.connect( func():
				print("NetWorldState: test report (client): LateHideMe visible=%s, own sanity=%s" % [
					_world.get_node("LateHideMe").visible, Util.Player().get_sanity()])
				_test_report_spawns("client")
			)
		)
	if args.has("--mp-test-world-report"):

		get_parent().ready.connect( func():
			print("NetWorldState: test firing EventLateHide + EventSpawnTest before the client joins")
			_world.get_node("EventLateHide").activate()
			_world.get_node("EventSpawnTest").activate()
		, CONNECT_ONE_SHOT | CONNECT_DEFERRED)
		multiplayer.peer_connected.connect( func(_id):
			get_tree().create_timer(6.0).timeout.connect( func():
				print("NetWorldState: test report: shop %s" % _read_shop(_world.get_node("ShopKeeper")))
				print("NetWorldState: test report: SlideDoor open=%s, LockedDoor locked=%s, HideMe visible=%s, EventHide disabled=%s" % [
					_world.get_node("SlideDoor").is_toggled(), _world.get_node("LockedDoor").is_locked, 
					_world.get_node("HideMe").visible, _world.get_node("EventHide").is_disabled()])
				print("NetWorldState: test report: EmitLight on=%s, PropsMe visible=%s mode=%d, own sanity=%s" % [
					_world.get_node("EmitLight/Light").visible, _world.get_node("PropsMe").visible, 
					_world.get_node("PropsMe").process_mode, Util.Player().get_sanity()])
				_test_report_spawns("host")
			)
		)

func _test_report_spawns(who: String) -> void :
	var gauze: = 0
	var spawned: = []
	for c in _world.get_children():
		if c is PickUp and c.scene_file_path.ends_with("gauze.tscn") and not c.is_queued_for_deletion():
			gauze += 1
		if String(c.name).begins_with("MPSpawn_"):
			spawned.append("%s net=%s pos=%s" % [c.name, c.has_node("NpcNet"), c.global_position.snapped(Vector3.ONE * 0.1)])
	print("NetWorldState: test report (%s): gauze pickups=%d, spawned NPCs=%s" % [who, gauze, spawned])
