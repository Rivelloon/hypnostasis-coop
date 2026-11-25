extends Node

const GLOBAL_DATA_PATH = "user://global.save"
const OPTIONS_DATA_PATH = "user://options.save"

var world_state: Dictionary[String, Dictionary] = {}
var player_state: Dictionary = {}
var player_inventory: InventoryData
var player_notes: Dictionary[String, NoteData]
var player_alchemy_symbols: Dictionary[TransformationCircle.Symbol, bool] = {}
var player_weapon_clip_sizes: Dictionary[String, int]
var player_weapon_attachments: Dictionary[String, Array]
var player_weapon_firemodes: Dictionary[String, Array]
var storage_inventory_pages: Array[InventoryData] = []



const STORAGE_PAGE_SAVE_FILES = 5

const default_game_options: Dictionary[String, Variant] = {
	"resolution": Vector2(1920, 1080), 
	"display_mode": G.DisplayMode.WIDE, 
	"window_mode": G.WindowMode.FULLSCREEN, 
	"enable_vsync": false, 

	"brightness": 0.6, 
	"mouse_sensitivity": 0.004, 
	"invert_mouse_x": false, 
	"invert_mouse_y": false, 
	"master_volume": 0.0, 
	"weapon_volume": 0.0, 
	"ui_scale": 1.0, 
	"cursor_scale": 1.0, 
	"text_speed": 1.0, 





	"toggle_aim": true, 
	"toggle_sprint": false, 
	"controller_sensitivity": 3.0, 
	"controller_invert_y": false, 
	"controller_vibration": true, 
	"controller_deadzone": 0.15, 
	"controller_look_curve": 1.5, 
	"controller_aim_assist": 1.0, 



	"controller_toggle_crouch": false, 

	"key_forward": {"type": "key", "value": KEY_W}, 
	"key_backward": {"type": "key", "value": KEY_S}, 
	"key_left": {"type": "key", "value": KEY_A}, 
	"key_right": {"type": "key", "value": KEY_D}, 
	"key_sprint": {"type": "key", "value": KEY_SHIFT}, 
	"key_crouch": {"type": "key", "value": KEY_CTRL}, 
	"key_jump": {"type": "key", "value": KEY_SPACE}, 
	"key_fire1": {"type": "mouse_button", "value": MOUSE_BUTTON_LEFT}, 
	"key_fire2": {"type": "mouse_button", "value": MOUSE_BUTTON_RIGHT}, 
	"key_use": {"type": "key", "value": KEY_E}, 
	"key_inventory": {"type": "key", "value": KEY_TAB}, 
	"key_console": {"type": "key", "value": KEY_QUOTELEFT}, 
	"key_prev_weapon": {"type": "mouse_button", "value": MOUSE_BUTTON_WHEEL_UP}, 
	"key_next_weapon": {"type": "mouse_button", "value": MOUSE_BUTTON_WHEEL_DOWN}, 
	"key_quick_switch": {"type": "key", "value": KEY_Q}, 
	"key_reload": {"type": "key", "value": KEY_R}, 
	"key_utility": {"type": "key", "value": KEY_F}, 
	"key_map": {"type": "key", "value": KEY_M}, 

	"joy_jump": {"type": "joy_button", "value": JOY_BUTTON_A}, 
	"joy_crouch": {"type": "joy_button", "value": JOY_BUTTON_B}, 
	"joy_sprint": {"type": "joy_button", "value": JOY_BUTTON_LEFT_SHOULDER}, 
	"joy_fire1": {"type": "joy_axis", "value": JOY_AXIS_TRIGGER_RIGHT}, 
	"joy_fire2": {"type": "joy_axis", "value": JOY_AXIS_TRIGGER_LEFT}, 
	"joy_use": {"type": "joy_button", "value": JOY_BUTTON_X}, 
	"joy_inventory": {"type": "joy_button", "value": JOY_BUTTON_Y}, 
	"joy_crouch_jump": {"type": "joy_button", "value": JOY_BUTTON_LEFT_STICK}, 
	"joy_reload": {"type": "joy_button", "value": JOY_BUTTON_RIGHT_SHOULDER}, 
	"joy_utility": {"type": "joy_button", "value": JOY_BUTTON_RIGHT_STICK}, 
	"joy_map": {"type": "joy_button", "value": JOY_BUTTON_BACK}, 
	"disable_render_warning_checkbox": false, 

	"shadows_quality": G.ShadowsQuality.DEFAULT, 


	"faster_level_loading": false, 



	"threaded_level_loading": false, 
}
var game_options: Dictionary[String, Variant] = default_game_options.duplicate()
var in_map_stateless_storage: Dictionary[int, Dictionary]


var pending_external_storage_transfers: Array = []
var should_transfer_player_item_data: bool
var pending_player_item_data_transfer: Dictionary[int, InventoryItemData]
var should_transfer_player_keychain_item_data: bool
var pending_player_keychain_item_data_transfer: Array[InventoryItemData]
var should_transfer_player_notes: bool
var pending_player_notes_transfer: Array[NoteData]
var pending_player_alchemy_symbols: Dictionary[TransformationCircle.Symbol, bool]


var global_node_data_cache: Dictionary = {}
var endings: Array[bool] = [false, false, false]
var crafting_unlock_notified: bool = false

var playtime: float = 0.0
var timer_active: bool = false
var best_times: Dictionary = {}
var console_history: Array[String] = [""]
var enemies_killed: int = 0
var shots_fired: int = 0
var shots_hit: int = 0
var console_warned: bool = false
var toilets_flushed: int = 0

var current_save_slot: int = -1

func _ready() -> void :
	process_mode = Node.PROCESS_MODE_ALWAYS
	load_global_data()

func _process(delta: float) -> void :
	if timer_active and not get_tree().paused and not _is_loading_screen():


		playtime = minf(playtime + minf(delta, MAX_TIMER_FRAME_DELTA), MAX_COMPLETION_TIME)

func _is_loading_screen() -> bool:
	var scene: = get_tree().current_scene
	return scene != null and scene.scene_file_path == Util.loading_screen.resource_path

func format_playtime(seconds: float) -> String:
	var cs: = int(fmod(seconds, 1.0) * 100)
	var s: = int(seconds) % 60
	var m: = (int(seconds) / 60) % 60
	var h: = int(seconds) / 3600
	if h > 0:
		return "%d:%02d:%02d.%02d" % [h, m, s, cs]
	return "%d:%02d.%02d" % [m, s, cs]

func save_global_data():
	var file = FileAccess.open(GLOBAL_DATA_PATH, FileAccess.WRITE)
	if file == null:
		print("[FS] Error opening global data file for write")
		return

	var data = {
		"endings": endings, 
		"best_times": best_times, 
		"console_warned": console_warned, 
		"crafting_unlock_notified": crafting_unlock_notified, 
		"toilets_flushed": toilets_flushed, 
	}
	file.store_string(JSON.stringify(data))

func load_global_data():
	if not FileAccess.file_exists(GLOBAL_DATA_PATH):





		save_global_data()
		return

	var file = FileAccess.open(GLOBAL_DATA_PATH, FileAccess.READ)
	var content = file.get_as_text()
	var data = parse_to_json(content)

	if data and data is Dictionary:
		if data.has("endings"):


			var loaded_endings: Array = data["endings"]

			if loaded_endings.size() != endings.size():
				print("[FS] Warning: Global save ending count mismatch")





			endings.assign(loaded_endings)
		if data.has("console_warned"):
			console_warned = bool(data["console_warned"])
		if data.has("crafting_unlock_notified"):
			crafting_unlock_notified = bool(data["crafting_unlock_notified"])
		if data.has("toilets_flushed"):
			toilets_flushed = int(data["toilets_flushed"])
		if data.has("best_times") and data["best_times"] is Dictionary:
			best_times.assign(data["best_times"])
			for k in best_times.keys():
				var v = best_times[k]
				if v is Array and v.size() > 0:
					best_times[k] = {"time": v[0] * 1.0, "version": "legacy"}
				elif not (v is Dictionary):
					best_times[k] = {"time": v * 1.0, "version": "legacy"}
			for k in best_times.keys():
				var v = best_times[k]
				if not (v is Dictionary):
					continue
				var stored_hash: String = v.get("hash", "")
				if stored_hash.is_empty():
					continue
				var t: float = v.get("time", 0.0) * 1.0
				var ver: String = v.get("version", "")
				if stored_hash != _hash_time_entry(k, t, ver):
					print("[FS] best_times[%s] hash mismatch — discarding" % k)
					best_times.erase(k)


func unlock_ending(index: int):
	timer_active = false
	if index >= 0 and index < endings.size():
		if endings[index] == false:
			endings[index] = true
			save_global_data()
			print("[FS] Ending ", index + 1, " unlocked and saved globally.")

const MIN_COMPLETION_TIME: = 60.0
const MAX_COMPLETION_TIME: = 359999.0
const MAX_TIMER_FRAME_DELTA: = 0.25
const _TIME_SALT: = "h7f2k9x1m4p8q3n6w5r0"

func _hash_time_entry(key: String, time: float, version: String) -> String:
	var ctx: = HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(("%s|%s|%.6f|%s" % [_TIME_SALT, key, time, version]).to_utf8_buffer())
	return ctx.finish().hex_encode()

func record_best_time(ending_num: int, difficulty: G.Difficulty, time: float, true_ending: bool = false) -> void :
	if time < MIN_COMPLETION_TIME or time > MAX_COMPLETION_TIME:
		print("[FS] record_best_time: rejected time=%.2f for ending=%d" % [time, ending_num])
		return
	var diff_str: String
	match difficulty:
		G.Difficulty.HARD: diff_str = "hard"
		G.Difficulty.CHAOS: diff_str = "chaos"
		_: diff_str = "normal"
	var key: = "e%d_%s" % [ending_num, diff_str]
	if true_ending:
		key += "_true"
	var existing: = get_best_time(key)
	if existing <= 0.0 or time < existing:
		var version: = G.VERSION
		best_times[key] = {
			"time": time, "version": version, "hash": _hash_time_entry(key, time, version), 
			"kills": enemies_killed, "shots_fired": shots_fired, "shots_hit": shots_hit, 
		}
		save_global_data()

func get_best_time(key: String) -> float:
	if not best_times.has(key):
		return 0.0
	var entry = best_times[key]
	if entry is Dictionary:
		return entry.get("time", 0.0) * 1.0
	if entry is Array:
		return entry[0] * 1.0 if entry.size() > 0 else 0.0
	return entry * 1.0

func save_default(node, data):
	if in_map_stateless_storage.has(node.get_instance_id()):

		return




	if "position" in node and !(node.position is Vector2) and node.is_in_group("PersistLocation") and node.position.is_finite():
		data["pos_x"] = node.position.x
		data["pos_y"] = node.position.y
		data["pos_z"] = node.position.z
	if "rotation" in node and !(node.rotation is Vector2) and node.is_in_group("PersistRotation") and node.rotation.is_finite():
		data["rot_x"] = node.rotation.x
		data["rot_y"] = node.rotation.y
		data["rot_z"] = node.rotation.z
	if "visible" in node:
		data["visible"] = node.visible
	data["process_mode"] = node.process_mode
	data["physics_interpolation_mode"] = node.physics_interpolation_mode
	if node is AudioStreamPlayer3D or node is AudioStreamPlayer:
		data["playing"] = node.playing
	if "stateless" in node and node.stateless:
		data["stateless"] = true
		data["filename"] = node.get_scene_file_path()
		data["parent"] = node.get_parent().get_path()
		data["name"] = node.name
	else:
		data["path"] = node.get_path()
		data["stateless"] = false

func load_default(node, data):
	if !is_instance_valid(node):
		print("[FS] Loading invalid node!: ", node)
		return
	if "position" in node and node.is_in_group("PersistLocation") and data.has("pos_x"):
		node.position = Vector3(data["pos_x"], data["pos_y"], data["pos_z"])
	if "rotation" in node and node.is_in_group("PersistRotation") and data.has("rot_x"):
		node.rotation.x = data["rot_x"]
		node.rotation.y = data["rot_y"]
		node.rotation.z = data["rot_z"]
	if "visible" in node:
		node.visible = data["visible"]
	if node is AudioStreamPlayer3D or node is AudioStreamPlayer:
		node.playing = data["playing"]
	if "process_mode" in node:
		node.process_mode = data["process_mode"]
	if "physics_interpolation_mode" in node:
		node.physics_interpolation_mode = data["physics_interpolation_mode"]

func parse_to_json(json_string: String):
	var json: = JSON.new()
	var error: = json.parse(json_string)


	if error != OK:
		print("[FS] JSON Parse Error: ", json.get_error_message(), " in ", json_string, " at line ", json.get_error_line())
		return null


	return json.data




func set_global_node_cache_data(scene_name: String, data: Dictionary):
	if data.has("path"):
		var path: String = data["path"]
		if !global_node_data_cache.has(scene_name):
			global_node_data_cache[scene_name] = {}
		global_node_data_cache[scene_name][path] = data

func is_path_equal(path1, path2):
	var n1: NodePath
	if path1 is String:
		n1 = NodePath(path1)
	else:
		n1 = path1
	var n2: NodePath
	if path2 is String:
		n2 = NodePath(path2)
	else:
		n2 = path2
	return n1 == n2



func get_global_node_cache_data(scene_name: String, path: String) -> Dictionary:

	if global_node_data_cache.has(scene_name) and global_node_data_cache[scene_name].has(path):
		return global_node_data_cache[scene_name][path]
	if !world_state.has(scene_name):
		return {}

	var scene_state: = world_state[scene_name]
	for data in scene_state["state"]:
		if not data.has("path"):
			continue
		if is_path_equal(data["path"], path):
			if !global_node_data_cache.has(scene_name):
				global_node_data_cache[scene_name] = {}
			global_node_data_cache[scene_name][path] = data
			return data
	return {}

func save_player_state():
	_batch_native_diag("player_save_begin")
	player_state = {}
	player_state["difficulty"] = Util.difficulty()
	_batch_native_diag("player_save_vars_before", Util.Player())
	Util.Player().save_vars(player_state)
	_batch_native_diag("player_save_vars_after", Util.Player())
	player_inventory = Util.Player().inventory_data
	player_notes = Util.Player().notes
	player_alchemy_symbols = Util.Player().alchemy_symbols
	storage_inventory_pages = Util.Player().storage_inventory_pages.duplicate()

	for uuid in Util.Player().inventory_data.item_datas.keys():
		var item_data: = Util.Player().inventory_data.item_datas[uuid]
		if item_data is InventoryItemDataWeapon:
			player_weapon_clip_sizes[item_data.unique_name] = Util.Player().get_weapon_clip_size(item_data.unique_name)
			player_weapon_attachments[item_data.unique_name] = item_data.attachments
			player_weapon_firemodes[item_data.unique_name] = [item_data.firemode_burst_enabled, item_data.firemode_precision_enabled, item_data.firemode_double_shot_enabled]

	_batch_native_diag("player_save_done")

func load_player_state():
	if !player_state:
		return
	if player_state.has("difficulty"):
		Util.set_difficulty(player_state["difficulty"] as G.Difficulty)
	Util.Player().inventory_data = player_inventory
	for page in mini(storage_inventory_pages.size(), Util.Player().storage_inventory_pages.size()):
		if storage_inventory_pages[page]:
			Util.Player().storage_inventory_pages[page] = storage_inventory_pages[page]
	Util.Player().notes = player_notes
	Util.Player().alchemy_symbols = player_alchemy_symbols
	for weapon in player_weapon_clip_sizes:
		for uuid in Util.Player().inventory_data.item_datas.keys():
			var item_data: = Util.Player().inventory_data.item_datas[uuid]
			if item_data is InventoryItemDataWeapon and item_data.unique_name == weapon:
				item_data.clip_size = player_weapon_clip_sizes[item_data.unique_name]
				item_data.load_attachments(player_weapon_attachments[item_data.unique_name])
				if player_weapon_firemodes.has(item_data.unique_name):
					var modes: Array = player_weapon_firemodes[item_data.unique_name]
					item_data.firemode_burst_enabled = modes[0]
					item_data.firemode_precision_enabled = modes[1]
					item_data.firemode_double_shot_enabled = modes[2]
	Util.Player().load_vars(player_state)


func load_scene_state(scene_name: String):
	var save_nodes: Array[Node]
	if !world_state or !world_state.has(scene_name):
		print("FS: No scene state found for ", scene_name)

		save_nodes = get_tree().get_nodes_in_group("Persist")
		for i in save_nodes:
			if i.has_method("scene_loaded"):
				i.scene_loaded()
		return
	print("[FS] Loading scene state: ", scene_name)
	var scene_state: = world_state[scene_name]



	save_nodes = get_tree().get_nodes_in_group("Persist")
	for node in save_nodes:

		if "stateless" in node and node.stateless and !FS.in_map_stateless_storage.has(node.get_instance_id()):

			print("[FS] Freeing ", node)
			FS.safe_free(node)

	for data in scene_state["state"]:
		print("[FS] item: ", data.get("path", data.get("filename", "?")))
		var node: Node

		if "stateless" in data and data["stateless"]:
			if "deleted" in data:

				if Util.World().has_node(data["path"]):
					node = Util.World().get_node(data["path"])

					if node != null and "stateless" in node and node.stateless:
						FS.safe_free(node)
					else:
						print("[FS] Attempting to delete non-existent / non-stateless node at ", data["path"])
				continue
			else:

				if "pos_y" in data and ( not is_finite(float(data["pos_y"])) or data["pos_y"] < -10000.0 or data["pos_y"] > 10000.0):
					print("[FS] Skipping out-of-bounds stateless item '" + data.get("filename", "?").get_file() + "' at y=", data["pos_y"])
					continue

				if not ResourceLoader.exists(data["filename"]):
					print("[FS] Skipping stateless item with missing resource: ", data["filename"])
					continue
				node = load(data["filename"]).instantiate()
				Util.World().get_node(data["parent"]).add_child(node)
				if "name" in data:
					node.name = data["name"]

		else:
			if not ("path" in data):
				continue

			if Util.World().has_node(data["path"]):
				node = Util.World().get_node(data["path"])
		if node == null:
			print("[FS] Node no longer exist: ", data.path)
			continue
		if !node.is_in_group("Persist"):
			print("[FS] Node is no longer persisted: ", node)
			continue
		load_default(node, data)
		print("[FS] load_default done: ", node.name)
		if node.has_method("load_vars"):
			print("[FS] load_vars: ", node.name)
			node.load_vars(data)
		if node.has_method("scene_loaded"):
			print("[FS] scene_loaded: ", node.name)
			node.scene_loaded()
	get_tree().paused = false

func save_scene_state(scene_name: String, skip_player: bool = false):
	_batch_native_diag("scene_save_begin:" + scene_name)
	if Util.World().in_development:

		print("[FS] The scene is still in development, skipping state save.")
		return
	var scene_data = {
		"state": [], 
	}
	for node_id in FS.in_map_stateless_storage.keys():
		var node_data: = FS.in_map_stateless_storage[node_id]
		if not Util.is_valid(node_data["node"]):

			var tombstone_data: Dictionary[String, Variant] = {
				"stateless": true, 
				"path": node_data["path"], 
				"deleted": true
			}
			scene_data.state.push_back(tombstone_data)
	var save_nodes = get_tree().get_nodes_in_group("Persist")
	for node in save_nodes:
		_batch_native_diag("persist_begin", node)
		if node.get_instance_id() in FS.in_map_stateless_storage.keys():

			_batch_native_diag("persist_skip", node)
			continue

		if "stateless" in node and node.stateless and node.scene_file_path.is_empty():
			print("[FS] persistent node '%s' is marked stateless but is not an instanced scene, skipped" % node.name)
			_batch_native_diag("persist_skip", node)
			continue


		if "stateless" in node and node.stateless and ( not node.position.is_finite() or node.position.y < -10000.0 or node.position.y > 10000.0):
			print("[FS] Skipping out-of-bounds stateless item '%s' at y=%s" % [node.name, node.position.y])
			_batch_native_diag("persist_skip", node)
			continue

		if node is Player:
			if skip_player:
				_batch_native_diag("persist_skip_player", node)
				continue
			print("saving player")

		var data: Dictionary = {}
		if node.has_method("save_vars"):
			_batch_native_diag("save_vars_before", node)
			node.call("save_vars", data)
			_batch_native_diag("save_vars_after", node)
		else:
			print("[FS] persistent node '%s' is missing a save_vars() function" % node.name)
		_batch_native_diag("save_default_before", node)
		save_default(node, data)
		_batch_native_diag("save_default_after", node)

		if node.is_in_group("StoreInGlobalCache"):
			set_global_node_cache_data(scene_name, data)
		scene_data.state.push_back(data)
		_batch_native_diag("persist_done", node)
	world_state[scene_name] = scene_data
	global_node_data_cache.erase(scene_name)
	_batch_native_diag("scene_save_done:" + scene_name)

func reset_game_state():
	world_state = {}
	player_state = {}
	global_node_data_cache = {}

	pending_player_item_data_transfer = {}
	pending_player_keychain_item_data_transfer = []
	pending_player_notes_transfer = []
	pending_external_storage_transfers = []
	pending_player_alchemy_symbols = {}
	should_transfer_player_item_data = false
	should_transfer_player_keychain_item_data = false
	should_transfer_player_notes = false

	player_inventory = null
	player_notes = {}
	player_alchemy_symbols = {}
	storage_inventory_pages = []
	player_weapon_clip_sizes = {}
	player_weapon_attachments = {}
	player_weapon_firemodes = {}
	playtime = 0.0
	timer_active = true
	Util.has_stored_seed = false
	Util.RNG.randomize()
	Items.reset_crafting_recipe_unlock()
	enemies_killed = 0
	shots_fired = 0
	shots_hit = 0
	current_save_slot = -1



const GEHENNA_PENDING_PATH: = "user://gehenna_pending.save"
const GEHENNA_SCENE_PATH: = "res://scenes/gehenna/gehenna1.tscn"






func set_gehenna_pending() -> bool:
	if current_save_slot < 0:
		return false
	var file: = FileAccess.open(GEHENNA_PENDING_PATH, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(str(current_save_slot))
	return true


func gehenna_pending_slot() -> int:
	if not FileAccess.file_exists(GEHENNA_PENDING_PATH):
		return -1
	var text: = FileAccess.get_file_as_string(GEHENNA_PENDING_PATH).strip_edges()
	return text.to_int() if text.is_valid_int() else -1

func clear_gehenna_pending() -> void :
	if FileAccess.file_exists(GEHENNA_PENDING_PATH):
		DirAccess.remove_absolute(GEHENNA_PENDING_PATH)

func _start_gehenna_trip() -> void :

	reset_game_state()
	if Util.Player():
		Util.Player().freeze()
	Util.Reset()
	Util.timer_absolute(self, 0.1, func(): Util.change_to_scene(GEHENNA_SCENE_PATH, "", true))

var release_tag: String = "1sidfbisuhiasd"
var demo_tag: String = "asdbqp1023njk"

func get_version_tag():
	if Util.IsGameBuildDemo():
		return demo_tag
	else:
		return release_tag

func get_version_string():
	return G.VERSION + "," + get_version_tag()

func SaveGameOptions():
	var options = FileAccess.open(OPTIONS_DATA_PATH, FileAccess.WRITE)
	options.store_line(JSON.stringify(FS.game_options))


func LoadGameOptions():
	var options: = FileAccess.open(OPTIONS_DATA_PATH, FileAccess.READ)
	if not options:
		return
	var json_data = parse_to_json(options.get_line())
	if json_data == null:
		return
	if !(json_data is Dictionary):
		return
	if !json_data.has("resolution"):
		return
	var json_dict: Dictionary = json_data
	for key in json_dict.keys():
		if FS.game_options.has(key):
			FS.game_options[key] = json_dict[key]
	FS.game_options["resolution"] = Util.string_to_vector2(FS.game_options["resolution"])
	for key_option in FS.game_options.keys():
		if key_option.contains("key_"):
			var action: String = key_option.substr(4)
			if !InputMap.has_action(action):
				continue
			var mapping: Dictionary = FS.game_options[key_option]
			if mapping["type"] == "key":

				var event: = InputEventKey.new()
				event.keycode = mapping["value"]
				event.pressed = true
				Util.rebind_keyboard_mouse_action(action, event)
			elif mapping["type"] == "mouse_button":

				var event: = InputEventMouseButton.new()
				event.button_index = mapping["value"]
				event.pressed = true
				Util.rebind_keyboard_mouse_action(action, event)
		elif key_option.begins_with("joy_"):
			var action: String = key_option.substr(4)
			if !InputMap.has_action(action):
				continue
			var mapping: Dictionary = FS.game_options[key_option]
			if mapping["type"] == "joy_button":

				var event: = InputEventJoypadButton.new()
				event.button_index = mapping["value"]
				event.pressed = true
				Util.rebind_joypad_action(action, event)
			elif mapping["type"] == "joy_axis":

				var event: = InputEventJoypadMotion.new()
				event.axis = mapping["value"]
				event.axis_value = 1.0
				Util.rebind_joypad_action(action, event)
	FS.game_options["text_speed"] = min(2.5, max(0.5, FS.game_options["text_speed"]))



func FormatSaveHeader(raw: String) -> String:
	var parts: = raw.split("|")
	if parts.size() == 4:
		var diff_str: String
		match int(parts[3]):
			G.Difficulty.HARD: diff_str = tr("Hard")
			G.Difficulty.CHAOS: diff_str = tr("Chaos")
			_: diff_str = tr("Normal")
		return "[" + tr(parts[0]) + "] " + parts[1] + "  " + parts[2] + " [" + diff_str + "]"
	return _translate_legacy_header(raw)






func _translate_legacy_header(raw: String) -> String:
	var regex: = RegEx.new()
	regex.compile("^\\[([^\\]]+)\\](.*)$")
	var m: = regex.search(raw)
	if not m:
		return raw
	var translated: = "[" + tr(m.get_string(1).strip_edges()) + "]" + m.get_string(2)
	for diff in ["Hard", "Chaos", "Normal"]:
		if translated.ends_with("[" + diff + "]"):
			translated = translated.substr(0, translated.length() - diff.length() - 1) + tr(diff) + "]"
			break
	return translated







func read_save_header_lines(slot: int) -> PackedStringArray:
	if not FileAccess.file_exists("user://inventory" + str(slot) + ".save"):
		return PackedStringArray()
	var save_game: = FileAccess.open("user://data" + str(slot) + ".save", FileAccess.READ)
	if save_game == null:
		return PackedStringArray()
	return PackedStringArray([save_game.get_line(), save_game.get_line()])



func storage_page_save_path(file_index: int, slot: int) -> String:
	if file_index == 0:
		return "user://external_inventory" + str(slot) + ".save"
	return "user://external_inventory" + str(file_index + 1) + "_" + str(slot) + ".save"


func _item_save_dict(uuid: int, item_data: InventoryItemData) -> Dictionary:
	var save_dict: = {
		"uuid": uuid, 
		"res_path": item_data.resource_path, 
		"filename": Items.item_name_to_filename_table[item_data.unique_name], 
		"quantity": item_data.quantity, 
		"rotated": item_data.rotated, 
		"slots": item_data.slots, 
		"equip_slot": item_data.equip_slot, 
		"is_note": false
	}
	if item_data is InventoryItemDataWeapon:
		save_dict["clip_size"] = item_data.clip_size
		save_dict["attachments"] = item_data.attachments
		save_dict["firemode_burst"] = item_data.firemode_burst_enabled
		save_dict["firemode_precision"] = item_data.firemode_precision_enabled
		save_dict["firemode_double_shot"] = item_data.firemode_double_shot_enabled
		save_dict["loaded_ammo_type"] = item_data.loaded_ammo_type
	elif item_data is InventoryItemDataEquipment:
		save_dict["attached_accessory"] = item_data.attached_accessory
	return save_dict

func SaveGame(slot: int) -> String:
	var save_inventory = FileAccess.open("user://inventory" + str(slot) + ".save", FileAccess.WRITE)
	if save_inventory == null: return ""
	current_save_slot = slot



	if slot == gehenna_pending_slot():
		clear_gehenna_pending()

	for uuid in Util.Player().inventory_data.item_datas.keys():
		var item_data: = Util.Player().inventory_data.item_datas[uuid]
		if item_data.quantity <= 0:
			continue
		var save_dict: = _item_save_dict(uuid, item_data)
		save_dict["is_keychain_item"] = false
		if item_data is InventoryItemDataWeapon:

			save_dict["clip_size"] = Util.Player().get_weapon_clip_size(item_data.unique_name)
		save_inventory.store_line(JSON.stringify(save_dict))

	for item_data in Util.Player().inventory_data.keychain_item_datas:
		var save_dict: = {
			"res_path": item_data.resource_path, 
			"filename": Items.item_name_to_filename_table[item_data.unique_name], 
			"is_keychain_item": true, 
			"quantity": item_data.quantity, 
		}
		save_inventory.store_line(JSON.stringify(save_dict))


	for note_name in Util.Player().notes:
		var note_data: = Util.Player().get_note(note_name)
		var save_dict: = {
			"res_path": note_data.resource_path, 
			"is_note": true, 
			"is_recipe": note_data.is_recipe, 
			"is_keychain_item": false, 
		}
		save_inventory.store_line(JSON.stringify(save_dict))


	var symbol_data: = ",".join(Util.Player().alchemy_symbols.keys())
	save_inventory.store_line(JSON.stringify({"found_symbols": symbol_data}))


	var storage_files: Array[FileAccess] = []
	for file_index in STORAGE_PAGE_SAVE_FILES:
		var storage_file: = FileAccess.open(storage_page_save_path(file_index, slot), FileAccess.WRITE)
		if storage_file == null: return ""
		storage_files.append(storage_file)
	for page in Util.Player().storage_inventory_pages.size():
		var page_data: = Util.Player().storage_inventory_pages[page]
		if page_data == null:
			continue
		for uuid in page_data.item_datas.keys():
			var item_data: = page_data.item_datas[uuid]
			var save_dict: = _item_save_dict(uuid, item_data)


			if page >= STORAGE_PAGE_SAVE_FILES:
				save_dict["page"] = page
			storage_files[page % STORAGE_PAGE_SAVE_FILES].store_line(JSON.stringify(save_dict))


	var save_game: = FileAccess.open("user://data" + str(slot) + ".save", FileAccess.WRITE)
	if save_game == null: return ""
	save_game.store_line(get_version_string())



	var date: = Time.get_date_dict_from_system()
	var date_str: = "%d-%02d-%02d" % [date.year, date.month, date.day]
	var _h: = int(playtime) / 3600
	var _m: = (int(playtime) / 60) % 60
	var _s: = int(playtime) % 60
	var time_str: = "%d:%02d:%02d" % [_h, _m, _s]
	var line1: String = Util.World().scene_name + "|" + time_str + "|" + date_str + "|" + str(int(Util.difficulty()))
	save_game.store_line(line1)


	var line2: String = Util.World().get_scene_file_path()
	save_game.store_line(line2)


	save_scene_state(Util.get_simple_filename(Util.World()))
	var json_string: = JSON.stringify(world_state)


	save_game.store_line(json_string)


	var metadata = {


		"seed": str(Util.Seed()), 
		"playtime": playtime, 
		"enemies_killed": enemies_killed, 
		"shots_fired": shots_fired, 
		"shots_hit": shots_hit, 
		"difficulty": int(Util.difficulty()), 
	}
	save_game.store_line(JSON.stringify(metadata))

	return FormatSaveHeader(line1)


func load_item_from_data(data: Dictionary) -> InventoryItemData:
	if not data.has("res_path"):
		print("FS: Null data: ", data)
		return null
	var item_data: InventoryItemData
	if ResourceLoader.exists(data["res_path"]):
		item_data = load(data["res_path"])
	elif ResourceLoader.exists("res://resources/items/" + data["filename"] + ".tres"):

		item_data = load("res://resources/items/" + data["filename"] + ".tres")
	return item_data

func load_inventory_item_from_data(data: Dictionary) -> InventoryItemData:
	var item_data: = load_item_from_data(data)
	if item_data == null:
		return item_data
	item_data = item_data.duplicate()
	item_data.quantity = data.get("quantity", 1)
	item_data.rotated = data.get("rotated", false)
	item_data.equip_slot = data.get("equip_slot", 0)
	var slots: Array[int]
	slots.assign(data.get("slots", []))
	if slots.size() != item_data.width * item_data.height and item_data.unique_name == "throwable_nail_bomb":
		slots.clear()
	item_data.slots = slots
	if item_data is InventoryItemDataWeapon:
		item_data.clip_size = data.get("clip_size", item_data.clip_size)

		item_data.loaded_ammo_type = int(data.get("loaded_ammo_type", -1))
		var attachments: Array[String] = []
		attachments.assign(data.get("attachments", []))

		item_data.attachments = attachments
		if data.has("firemode_burst"):
			item_data.firemode_burst_enabled = data["firemode_burst"]
		if data.has("firemode_precision"):
			item_data.firemode_precision_enabled = data["firemode_precision"]
		if data.has("firemode_double_shot"):
			item_data.firemode_double_shot_enabled = data["firemode_double_shot"]
	elif item_data is InventoryItemDataEquipment:
		item_data.attached_accessory = data.get("attached_accessory", "")
	return item_data

func add_item_to_keychain_array(item_data: InventoryItemData, keychain_array):

	for existing_data in keychain_array:
		if item_data.unique_name == existing_data.unique_name:
			if item_data.is_stackable and existing_data.is_stackable:
				existing_data.quantity += item_data.quantity
			return
	keychain_array.push_back(item_data)





func LoadGame(slot: int, ignore_gehenna_mark: bool = false) -> String:

	if not ignore_gehenna_mark and slot == gehenna_pending_slot():
		_start_gehenna_trip()
		return ""


	if not FileAccess.file_exists("user://data" + str(slot) + ".save"):
		return ""
	player_state = {}
	var save_game: = FileAccess.open("user://data" + str(slot) + ".save", FileAccess.READ)
	var _line0: = save_game.get_line()

	var version_infos: = _line0.split(",")
	if version_infos.size() <= 1:
		print("Save file is outdated.")
		return ""
	if version_infos[1] != get_version_tag():
		print("Save file does not match release/demo tag.")
		return ""
	var line1: = save_game.get_line()
	var line2: = save_game.get_line()


	var target_scene: = ""
	if ResourceLoader.exists(line2):
		target_scene = line2
	else:
		print("[FS] Fallback loading from path: ", line2)
		var suffix: = Util.get_simple_filename_from_res_path(line2)
		var res_path: = Util.simple_scene_name_to_full_path(suffix)
		if ResourceLoader.exists(res_path):
			target_scene = res_path

	if target_scene == "":

		Util.simple_message("Save data is corrupted.")
		return ""

	world_state = {}
	global_node_data_cache = {}
	while save_game.get_position() < save_game.get_length():
		var line: = save_game.get_line()
		if line == "":
			continue
		var json_data = parse_to_json(line)
		if json_data == null:
			continue


		if json_data is Dictionary:
			world_state.assign(json_data)
		break


	var metadata: Dictionary[String, Variant] = {}
	var metadata_json_data = parse_to_json(save_game.get_line())

	if metadata_json_data != null and metadata_json_data is Dictionary:
		metadata.assign(metadata_json_data)
		if metadata.has("seed"):

			var seed_val = metadata["seed"]
			Util.LoadSeed(seed_val.to_int() if seed_val is String else int(seed_val))
		if metadata.has("playtime"):
			playtime = float(metadata["playtime"])
			timer_active = true
		if metadata.has("enemies_killed"):
			enemies_killed = int(metadata["enemies_killed"])
		if metadata.has("shots_fired"):
			shots_fired = int(metadata["shots_fired"])
		if metadata.has("shots_hit"):
			shots_hit = int(metadata["shots_hit"])
		if metadata.has("difficulty"):
			Util.set_difficulty(metadata["difficulty"] as G.Difficulty)


	InputMap.load_from_project_settings()
	in_map_stateless_storage = {}
	pending_external_storage_transfers = []
	should_transfer_player_item_data = true
	pending_player_item_data_transfer = {}
	should_transfer_player_keychain_item_data = true
	pending_player_keychain_item_data_transfer = []
	should_transfer_player_notes = true
	pending_player_notes_transfer = []
	pending_player_alchemy_symbols = {}
	Items.reset_crafting_recipe_unlock()
	var save_inventory: = FileAccess.open("user://inventory" + str(slot) + ".save", FileAccess.READ)
	while save_inventory.get_position() < save_inventory.get_length():
		var json_data = parse_to_json(save_inventory.get_line())
		if json_data == null or !(json_data is Dictionary):
			continue
		var data: Dictionary[String, Variant]
		data.assign(json_data)
		if data.has("is_keychain_item") and data["is_keychain_item"]:

			var item_data_raw: = load_item_from_data(data)
			if item_data_raw == null:
				continue
			var item_data: = item_data_raw.duplicate()
			if item_data.item_category == G.ItemCategory.KEY_ITEM_KEYCHAIN:
				if data.has("quantity"):
					item_data.quantity = data["quantity"]
				add_item_to_keychain_array(item_data, pending_player_keychain_item_data_transfer)
			else:
				print("[FS] Item does not belong in keychain: ", item_data.name)
		elif data.has("is_note") and data["is_note"]:

			if !ResourceLoader.exists(data["res_path"]):
				continue
			var note_data: = load(data["res_path"])
			pending_player_notes_transfer.append(note_data)
		elif data.has("found_symbols"):

			if data["found_symbols"]:
				var symbols = data["found_symbols"].split(",")
				for symbol in symbols:
					pending_player_alchemy_symbols[int(symbol) as TransformationCircle.Symbol] = true
		else:

			var item_data: = load_inventory_item_from_data(data)
			if item_data == null:
				continue
			if item_data.quantity <= 0:
				continue

			if item_data.unique_name == "antique_chest_key":

				add_item_to_keychain_array(item_data, pending_player_keychain_item_data_transfer)
				continue
			pending_player_item_data_transfer[int(data["uuid"])] = item_data




	for page in G.NUM_STORAGE_PAGES:
		var page_transfer: Dictionary[int, InventoryItemData] = {}
		pending_external_storage_transfers.append(page_transfer)
	for file_index in STORAGE_PAGE_SAVE_FILES:
		var page_path: = storage_page_save_path(file_index, slot)
		if not FileAccess.file_exists(page_path):
			continue
		var save_ext_page: = FileAccess.open(page_path, FileAccess.READ)
		while save_ext_page and save_ext_page.get_position() < save_ext_page.get_length():
			var json_data = parse_to_json(save_ext_page.get_line())
			if json_data == null or !(json_data is Dictionary):
				continue
			var data: Dictionary
			data.assign(json_data)
			var item_data: = load_inventory_item_from_data(data)
			if item_data == null:
				continue
			var page: = int(data.get("page", file_index))
			if page < 0 or page >= G.NUM_STORAGE_PAGES:
				print("[FS] Storage item on unknown page ", page, ": ", item_data.unique_name)
				continue
			pending_external_storage_transfers[page][int(data["uuid"])] = item_data

	current_save_slot = slot


	if Util.Player():
		Util.Player().freeze()

	Util.Reset()
	Util.timer_absolute(
		self, 
		0.1, 
		func():
			print("[Loading] Initiating change to ", target_scene)
			Util.change_to_scene(target_scene, "", true)
	)

	return line1

func centre_window():
	var center_screen: = DisplayServer.screen_get_position() + DisplayServer.screen_get_size() / 2
	var window_size: = get_window().get_size_with_decorations()
	get_window().set_position(center_screen - window_size / 2)

func is_windowed():
	return DisplayServer.window_get_mode() <= DisplayServer.WINDOW_MODE_MAXIMIZED and DisplayServer.window_get_mode() >= DisplayServer.WINDOW_MODE_WINDOWED

func update_window_mode(window_mode: G.WindowMode) -> bool:
	match window_mode:
		G.WindowMode.WINDOWED:
			if is_windowed() and DisplayServer.window_get_flag(DisplayServer.WINDOW_FLAG_BORDERLESS) == false:
				return false
			DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, false)
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		G.WindowMode.FULLSCREEN:
			if DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN:
				return false
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN)
		G.WindowMode.BORDERLESS_WINDOWED:
			if is_windowed() and DisplayServer.window_get_flag(DisplayServer.WINDOW_FLAG_BORDERLESS) == true:
				return false
			DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, true)
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	return true

func apply_option_settings():

	var window_mode: = FS.game_options["window_mode"] as G.WindowMode
	var is_window_mode_updated: = update_window_mode(window_mode)


	if window_mode == G.WindowMode.FULLSCREEN:
		FS.game_options["resolution"] = DisplayServer.screen_get_size()
	else:
		var screen_size: = DisplayServer.screen_get_size()
		var res: = FS.game_options["resolution"] as Vector2
		if res.x > screen_size.x or res.y > screen_size.y:
			FS.game_options["resolution"] = Vector2(screen_size)
	if !is_window_mode_updated and DisplayServer.window_get_size() == Vector2i(FS.game_options["resolution"]):

		return
	DisplayServer.window_set_size(FS.game_options["resolution"])
	get_viewport().content_scale_size = FS.game_options["resolution"]
	if Util.is_in_main_menu():

		$"/root/Root/Control".scale = Vector2(FS.game_options["ui_scale"], FS.game_options["ui_scale"])
		$"/root/Root/Control".size = FS.game_options["resolution"] / FS.game_options["ui_scale"]

	centre_window()


	var master_bus_index = AudioServer.get_bus_index("Master")
	AudioServer.set_bus_volume_db(master_bus_index, min(6.0, max(-6.0, FS.game_options["master_volume"])))
	var weapon_bus_index = AudioServer.get_bus_index("Weapon")
	AudioServer.set_bus_volume_db(weapon_bus_index, min(6.0, max(-6.0, FS.game_options.get("weapon_volume", 0.0))))

func save_to_dict(source: Object, target: Dictionary, properties: Array[String]) -> void :
	for prop in properties:
		target[prop] = source.get(prop)

func load_if_exists(target: Object, source: Dictionary, properties: Array[String]):
	for prop in properties:
		if source.has(prop):
			target.set(prop, retype_like(target.get(prop), source[prop]))








func retype_like(current, value):
	if current is Dictionary and value is Dictionary:
		return Dictionary(value, current.get_typed_key_builtin(), current.get_typed_key_class_name(), current.get_typed_key_script(), current.get_typed_value_builtin(), current.get_typed_value_class_name(), current.get_typed_value_script())
	if current is Array and value is Array:
		return Array(value, current.get_typed_builtin(), current.get_typed_class_name(), current.get_typed_script())
	return value








func save_shop_limits(shop_items: Dictionary, target: Dictionary, key: String = "_shop_limits") -> void :
	var limits: = {}
	for item_name in shop_items:
		limits[item_name] = shop_items[item_name]["limit"]
	target[key] = limits







func load_shop_limits(shop_items: Dictionary, source: Dictionary, key: String = "_shop_limits", legacy_key: String = "_shop_items") -> void :
	var limits: Dictionary = source.get(key, {})
	if limits.is_empty():
		limits = source.get(legacy_key, {})
	for item_name in limits:
		if !shop_items.has(item_name):
			continue
		var limit = limits[item_name]
		if limit is Dictionary:
			if !limit.has("limit"):
				continue
			limit = limit["limit"]
		shop_items[item_name]["limit"] = int(limit)

func safe_free(source) -> void :
	if is_instance_valid(source) and source is Node:
		source.queue_free()

func safe_free_timer(source, duration: float) -> void :
	Util.timer(source, duration, 
		func():
			if source is Node:
				source.queue_free()
	)

# PRIVATE DIAGNOSTIC OVERLAY ONLY. No state or inventory payloads are logged.
func _batch_native_diag(stage: String, node: Node = null) -> void:
	if not "--batch-native-diagnostics" in OS.get_cmdline_user_args(): return
	var where := ""
	var script_path := ""
	if is_instance_valid(node):
		where = str(node.get_path()) if node.is_inside_tree() else "outside_tree:" + str(node.name)
		var script = node.get_script()
		if script != null: script_path = script.resource_path
	print("BATCH_NATIVE_DIAG FS ", stage, " node=", where, " script=", script_path, " ms=", Time.get_ticks_msec())
