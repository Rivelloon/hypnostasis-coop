extends Node

signal player_initialized

@export var world_path: String = "/root/World"
@export var player_path: String = "/root/World/ViewportContainer/Viewport/Player"
@export var hud_path: String = "/root/World/GUI/ScalingNode/HUD"
@export var gui_path: String = "/root/World/GUI"

var _world: Scene
var _player: Player
var _player_hud: PlayerHUD
var _gui: CanvasLayer
var _spawn_door_path: String
var _sound_pickup_generic: AudioStream = load("res://sounds/items/pickup_generic.wav")
var _debug_cube = preload("res://entities/debug/debug_cube.tscn")
var _difficulty: G.Difficulty
var chaos_tiered_swaps: bool = true
var prev_scene_name: String
var next_scene_path: String



const LOADING_SPLIT_FRAMES: bool = true

var _kept_next_scene: PackedScene
var shader_warmup_enabled: bool = true
var view_prewarm_enabled: bool = true

func keep_next_scene(scene: PackedScene) -> void :
	_kept_next_scene = scene

func release_next_scene() -> void :
	_kept_next_scene = null




var _uncollected_loads: Array[String] = []

func collect_threaded_load_later(path: String) -> void :
	_uncollected_loads.append(path)

func _collect_finished_loads() -> void :
	for i in range(_uncollected_loads.size() - 1, -1, -1):
		var status: = ResourceLoader.load_threaded_get_status(_uncollected_loads[i])
		if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			continue
		if status != ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			ResourceLoader.load_threaded_get(_uncollected_loads[i])
		_uncollected_loads.remove_at(i)
var pending_luna_teleport: bool = false
var pending_spawn_position = null
var pending_spawn_eye_rotation_y = null
var gehenna_return_scene_path: String
var gehenna_return_position: Vector3
var gehenna_return_eye_rotation_y: float
var gehenna_sanity_boost_pending: bool = false
var loading_screen: PackedScene = preload("res://scenes/transition/loading.tscn")

var _sound_ui_hover = preload("res://sounds/vgui/hover.ogg")
var _sound_ui_click = preload("res://sounds/vgui/click.ogg")
var _game_build: G.Build
var door_owl_return_scene_path: String
var door_owl_return_door_path: String
var particle_splashwake = load("res://effects/particles/splashwake.tscn")
var particle_splashwake_blood = load("res://effects/particles/splashwake_blood.tscn")
var _prophecy_vision_scene: PackedScene = preload("res://entities/scenes/prophecy_vision.tscn")



var FL_CHEATS: bool = false
var FL_FREEZE_NPC: bool = false
var FL_NPC_IGNORE: bool = false
var FL_GODMODE: bool = false
var FL_NOCLIP: bool = false
var FL_SHOWPOS: bool = false
var FL_SHOWFPS: bool = false
var FL_PRINTDMG: bool = false
var FL_HIDECROSSHAIR: bool = false
var FL_HALLUCINATE_X10: bool = false
var FL_FORCE_OWLMAN: bool = false

var FL_TEST_DARK_ROOM_HAUNT: bool = false

var FL_FORCE_OWL_ABNORMAL: bool = false

var FL_FORCE_OWL_DEPARTED: bool = false

var OWL_TEST_FLAGS: Dictionary[String, bool] = {}
var RNG: RandomNumberGenerator = RandomNumberGenerator.new()
var has_stored_seed: bool = false
var stored_seed: int = 0






var last_input_was_joypad: bool = false

enum ControllerFamily{XBOX, PLAYSTATION}






func get_controller_family() -> ControllerFamily:
	var joys: = Input.get_connected_joypads()
	if joys.is_empty():
		return ControllerFamily.XBOX
	var joy_name: = Input.get_joy_name(joys[0]).to_lower()
	if "playstation" in joy_name or "dualshock" in joy_name or "dualsense" in joy_name\
	or joy_name.begins_with("wireless controller"):
		return ControllerFamily.PLAYSTATION
	return ControllerFamily.XBOX

const _XBOX_GLYPH_FOR_PS: = {
	"cross": "a", 
	"circle": "b", 
	"square": "x", 
	"triangle": "y", 
}


func controller_glyph_path(ps_glyph: String) -> String:
	if get_controller_family() == ControllerFamily.PLAYSTATION:
		return "res://resources/textures/vgui/controller/controller_ps_%s.png" % ps_glyph
	return "res://resources/textures/vgui/controller/controller_xbox_%s.png" % _XBOX_GLYPH_FOR_PS[ps_glyph]





const STALL_MSEC: = 500


var _last_process_msec: int = 0



func is_input_from_stall() -> bool:
	return _last_process_msec > 0 and Time.get_ticks_msec() - _last_process_msec > STALL_MSEC

func _process(_delta: float) -> void :
	_last_process_msec = Time.get_ticks_msec()
	if not _uncollected_loads.is_empty():
		_collect_finished_loads()
	if _test_preload_freeze_msec > 0:
		var current: = get_tree().current_scene
		if current and current.scene_file_path == _test_preload_scene_path:
			OS.delay_msec(_test_preload_freeze_msec)
			_test_preload_freeze_msec = 0




var _test_preload_freeze_msec: int = 0
var _test_preload_scene_path: String



































































































func start_test_preload(freeze_sec: float) -> void :
	var main_scene: String = ProjectSettings.get_setting("application/run/main_scene")
	if main_scene.begins_with("uid://"):
		main_scene = ResourceUID.get_id_path(ResourceUID.text_to_id(main_scene))
	_test_preload_scene_path = main_scene
	_test_preload_freeze_msec = int(freeze_sec * 1000.0)
	get_tree().paused = false
	get_tree().change_scene_to_file(main_scene)

func _input(event: InputEvent) -> void :


	if event.is_pressed() and is_input_from_stall():
		get_viewport().set_input_as_handled()
		return
	if is_joypad_nav_event(event):
		last_input_was_joypad = true
	elif Cursor.is_stick_pointer_event(event):
		pass
	elif event is InputEventKey or event is InputEventMouseButton or event is InputEventMouseMotion:
		last_input_was_joypad = false
		if event is InputEventMouseMotion:
			Cursor.note_real_mouse_moved()


# The private mod runtime uses an isolated application name/user directory.
# Preserve the audited original release's content branch only when its local
# builder manifest names the exact supported release build; Steam init and
# ownership checks remain in the original Steamworks path.
func _coop_is_verified_release_build() -> bool:
	var path: String = "res://coop_build_manifest.json"
	if not FileAccess.file_exists(path):
		return false
	var manifest = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not manifest is Dictionary:
		return false
	var original_sha := str(manifest.get("original_sha256", ""))
	match str(manifest.get("game_build", "")):
		"26898169":
			return original_sha == "9e81520d98abefdc6a6215d6ecf6a68a59067e5e68746144b2742ce63bdae83b"
		"27001800":
			return original_sha == "d1549a15940eec6fb8ea9680334ad0751dc0d190a1bd5635a413fb520a523c14"
		"27614065":
			return original_sha == "126518c3533453fe548a0f893d7309d29287412194caefbe62118084ea5bb054"
		"27179779":
			return original_sha == "467756d52984fb61914163ff76c39a73a7db631f21119959c3ef96213935bc27"
		"27107930":
			return original_sha == "6f7bb771b3dd593a575b9bed0e7cfe8627ba66c07b608f456939d1ee6ed024e8"
		"27079425":
			return original_sha == "89853e33f5c2a64f7239d8646f7de8c8a6ad93e032500cdab845b50e4a717509"
		"27020976":
			return original_sha == "3ca3ea8028b3f9ce249a489c114efb84cbd7c28f717667dffc8d8965dae3127a"
		"26923420":
			return original_sha == "3e9352951fbad708e9f0df97c6ddbb07eab83ab4cd89898121badd0eca0dca1a"
	return false

func _ready():


	process_mode = Node.PROCESS_MODE_ALWAYS
	RNG.randomize()
	var application_name: String = str(ProjectSettings.get_setting("application/config/name"))
	if application_name == "Hypnostasis" or (application_name == "HypnostasisCoop" and _coop_is_verified_release_build()):
		_game_build = G.Build.RELEASE
	else:
		_game_build = G.Build.DEMO
	if !has_node(world_path):
		return
	_world = get_node(world_path)
	if not _player:
		_player = get_node(player_path)
		_player_hud = get_node(hud_path)
		_gui = get_node(gui_path)
		player_initialized.emit()

func Seed():
	if has_stored_seed:
		return stored_seed
	return RNG.get_seed()

func LoadSeed(value: int):
	has_stored_seed = true
	stored_seed = value
	RNG.seed = stored_seed

func GameBuild():
	return _game_build

func IsGameBuildDemo():
	return _game_build == G.Build.DEMO

func World():



	if not is_instance_valid(_world):
		_world = null
	return _world


func is_in_shooting_range() -> bool:
	return is_valid(World()) and get_simple_filename(World()) == "shooting_range"

func Player() -> Player:

	if not is_instance_valid(_player):
		_player = null
	return _player

func Env():
	if !Util.is_valid(_world):
		return null
	return _world.env

func Viewport():
	return _world.get_node("ViewportContainer/Viewport")

func force_update() -> void :
	_player_hud = get_node(hud_path)
	_gui = get_node(gui_path)

func GUI() -> CanvasLayer:
	if not is_instance_valid(_gui):
		_gui = null
	return _gui

func HUD() -> PlayerHUD:
	if not is_instance_valid(_player_hud):
		_player_hud = null
	return _player_hud

func InventoryControl():
	return Util.GUI().get_node("ScalingNode/SubViewportContainer/SubViewport/InventoryControl")

func InventoryStorage() -> Inventory:
	return Util.GUI().get_node("ScalingNode").get_node("InventoryStorage")

func Reset():

	Engine.time_scale = 1.0
	_player = null
	_world = null
	_gui = null
	_player_hud = null

func trace_line(
	from: Vector3, 
	dir: Vector3, 
	space_state, 
	distance: float = 10000, 
	collision_mask: int = 5, 
	exclude: Array[RID] = []
):
	var query = PhysicsRayQueryParameters3D.create(from, from + dir * distance, collision_mask, exclude)
	var result = space_state.intersect_ray(query)
	if result:
		result.hit = true
		return result
	else:
		return {hit = false, position = from, normal = Vector3(0, 0, 0)}

func trace_hull(
	from: Vector3, 
	_dir: Vector3, 
	size: Vector3, 
	space_state, 
	_distance: float = 10000, 
	collision_mask: int = 5
):
	var hull = BoxShape3D.new()
	hull.size = size
	var query = PhysicsShapeQueryParameters3D.new()
	query.collision_mask = collision_mask
	query.collide_with_bodies = true
	query.shape = hull
	query.transform.origin = from

	var result = space_state.get_rest_info(query)
	if result:
		return {hit = true, position = result.point, normal = result.normal, collider = instance_from_id(result.collider_id)}
	else:
		return {hit = false, position = from, normal = Vector3(0, 0, 0)}

func trace_sphere(
	from: Vector3, 
	dir: Vector3, 
	radius: float, 
	space_state, 
	distance: float = 10000, 
	collision_mask: int = 5, 
):
	var sphere: = SphereShape3D.new()
	sphere.radius = radius
	var query = PhysicsShapeQueryParameters3D.new()
	query.collision_mask = collision_mask
	query.collide_with_bodies = true
	query.shape = sphere
	query.transform.origin = from
	query.motion = dir * distance
	var results = space_state.intersect_shape(query, 1)
	if results.size() <= 0:
		return {hit = false, position = from, normal = Vector3(0, 0, 0)}
	var result = results[0]
	result.hit = true
	return result

func get_entities_in_sphere(
	origin: Vector3, 
	radius: float, 
	space_state, 
	exclude, 
	collision_mask: int = 3, 
):
	var sphere: = SphereShape3D.new()
	sphere.radius = radius
	var query = PhysicsShapeQueryParameters3D.new()
	query.collision_mask = collision_mask
	query.collide_with_bodies = true
	query.shape = sphere
	query.transform.origin = origin
	query.motion = Vector3()
	if exclude:
		query.exclude = exclude

	var colliders = []
	var results = space_state.intersect_shape(query, 64)
	for result in results:
		colliders.push_back(result.collider)
	return colliders

func vector3_rand(from: float, to: float) -> Vector3:
	return Vector3(randf_range(from, to), randf_range(from, to), randf_range(from, to))

func randi(x: int) -> int:
	return randi_range(0, x)

func is_joypad_nav_event(event: InputEvent) -> bool:
	if event is InputEventJoypadButton:
		return event.pressed
	if event is InputEventJoypadMotion:
		return abs(event.axis_value) > 0.3
	return false





func rebind_keyboard_mouse_action(action: String, new_event: InputEvent) -> void :
	for existing_event in InputMap.action_get_events(action):
		if existing_event is InputEventKey or existing_event is InputEventMouseButton:
			InputMap.action_erase_event(action, existing_event)
	InputMap.action_add_event(action, new_event)




func rebind_joypad_action(action: String, new_event: InputEvent) -> void :
	for existing_event in InputMap.action_get_events(action):
		if existing_event is InputEventJoypadButton or existing_event is InputEventJoypadMotion:
			InputMap.action_erase_event(action, existing_event)
	InputMap.action_add_event(action, new_event)




func find_first_occupied_slot(inv: Inventory) -> InventorySlot:
	for slot in inv.slots:
		if slot.is_occupied:
			return slot
	return inv.slots[0] if inv.slots.size() > 0 else null






func create_inventory_highlight_overlay() -> Panel:
	var style: = StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0)
	style.border_width_left = 1
	style.border_width_top = 1
	style.border_width_right = 1
	style.border_width_bottom = 1
	style.border_color = Color(1, 1, 1, 1)
	var panel: = Panel.new()
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.add_theme_stylebox_override("panel", style)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.visible = false




	panel.z_index = 100
	return panel














func create_inventory_action_hint_label() -> PanelContainer:
	var style: = StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0.7)
	style.border_width_left = 1
	style.border_width_top = 1
	style.border_width_right = 1
	style.border_width_bottom = 1
	style.border_color = Color(1, 1, 1, 0.5)
	style.corner_radius_top_left = 4
	style.corner_radius_top_right = 4
	style.corner_radius_bottom_right = 4
	style.corner_radius_bottom_left = 4

	var panel: = PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", style)
	panel.visible = false
	panel.z_index = 101

	var hbox: = HBoxContainer.new()
	hbox.name = "HBox"
	hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	panel.add_child(hbox)




	var font: Font = load("res://resources/fonts/ModernDOS9x16.ttf")

	var accept_icon: = TextureRect.new()
	accept_icon.name = "AcceptIcon"
	accept_icon.texture = load(controller_glyph_path("cross"))
	accept_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	accept_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	accept_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hbox.add_child(accept_icon)

	var accept_label: = Label.new()
	accept_label.name = "AcceptLabel"
	accept_label.add_theme_font_override("font", font)
	accept_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	accept_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hbox.add_child(accept_label)

	var use_icon_wrapper: = MarginContainer.new()
	use_icon_wrapper.name = "UseIconWrapper"
	use_icon_wrapper.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hbox.add_child(use_icon_wrapper)

	var use_icon: = TextureRect.new()
	use_icon.name = "UseIcon"
	use_icon.texture = load(controller_glyph_path("square"))
	use_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	use_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	use_icon_wrapper.add_child(use_icon)

	var use_label: = Label.new()
	use_label.name = "UseLabel"
	use_label.add_theme_font_override("font", font)
	use_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	use_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hbox.add_child(use_label)

	var container: = CenterContainer.new()
	container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	container.add_child(panel)

	scale_inventory_action_hint_label(panel, get_ui_scaling_factor())
	return panel






func set_inventory_action_hint_text(panel: PanelContainer, accept_text: String, use_text: String) -> void :
	panel.get_node("HBox/AcceptLabel").text = accept_text
	panel.get_node("HBox/AcceptLabel").visible = accept_text != ""
	panel.get_node("HBox/AcceptIcon").visible = accept_text != ""
	panel.get_node("HBox/UseLabel").text = use_text
	panel.get_node("HBox/UseLabel").visible = use_text != ""
	panel.get_node("HBox/UseIconWrapper").visible = use_text != ""







func scale_inventory_action_hint_label(panel: PanelContainer, scaling_factor: float) -> void :
	var base_size: float = 20 * scaling_factor
	var icon_size: float = 26 * 0.6 * scaling_factor
	panel.get_node("HBox/AcceptIcon").custom_minimum_size = Vector2(icon_size, icon_size)
	panel.get_node("HBox/AcceptLabel").add_theme_font_size_override("font_size", base_size)
	panel.get_node("HBox/UseIconWrapper/UseIcon").custom_minimum_size = Vector2(icon_size, icon_size)
	panel.get_node("HBox/UseLabel").add_theme_font_size_override("font_size", base_size)
	panel.get_node("HBox").add_theme_constant_override("separation", 12 * scaling_factor)
	var icon_wrapper: MarginContainer = panel.get_node("HBox/UseIconWrapper")
	icon_wrapper.add_theme_constant_override("margin_top", 0)
	icon_wrapper.add_theme_constant_override("margin_bottom", 0)
	icon_wrapper.add_theme_constant_override("margin_left", 9 * scaling_factor)
	icon_wrapper.add_theme_constant_override("margin_right", 0)
	var style: StyleBox = panel.get_theme_stylebox("panel")
	if style is StyleBoxFlat:
		style.content_margin_top = 8 * scaling_factor
		style.content_margin_bottom = 8 * scaling_factor
		style.content_margin_left = 14 * scaling_factor
		style.content_margin_right = 14 * scaling_factor
	var container: = panel.get_parent()
	if container is Control:





		container.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
		container.offset_left = -220 * scaling_factor
		container.offset_right = 220 * scaling_factor
		container.offset_top = -150 * scaling_factor
		container.offset_bottom = -90 * scaling_factor

func direction_to_side(direction: Vector2) -> int:
	if direction.x < 0:
		return SIDE_LEFT
	if direction.x > 0:
		return SIDE_RIGHT
	if direction.y < 0:
		return SIDE_TOP
	return SIDE_BOTTOM





func resolve_focus_neighbor(control: Control, side: int) -> Control:
	var path: NodePath
	match side:
		SIDE_LEFT:
			path = control.focus_neighbor_left
		SIDE_RIGHT:
			path = control.focus_neighbor_right
		SIDE_TOP:
			path = control.focus_neighbor_top
		SIDE_BOTTOM:
			path = control.focus_neighbor_bottom
	if path.is_empty():
		return null
	var neighbor: = control.get_node_or_null(path)
	if neighbor == control:
		return null
	return neighbor







func control_has_neighbor_escape(control: Control, side: int) -> bool:
	return resolve_focus_neighbor(control, side) != null








func slot_has_real_escape(slot: InventorySlot, side: int) -> bool:
	var neighbor: Control = resolve_focus_neighbor(slot, side)
	if neighbor == null:
		return false
	if neighbor is InventorySlot and neighbor.inventory == slot.inventory:
		return false
	return true








func wire_sort_button_focus(inv: Inventory, button: Button) -> void :
	var width: int = inv.inventory_width()
	if width <= 0 or inv.slots.size() < width:
		return
	for col in width:
		var slot: InventorySlot = inv.slots[col]
		slot.focus_neighbor_top = slot.get_path_to(button)
	button.focus_neighbor_bottom = button.get_path_to(inv.slots[width / 2])
	button.focus_neighbor_top = ^"."
	button.focus_neighbor_left = ^"."
	button.focus_neighbor_right = ^"."
	if button.has_meta("sort_focus_styled"):
		return
	button.set_meta("sort_focus_styled", true)
	button.focus_mode = Control.FOCUS_ALL





	button.add_theme_stylebox_override("focus", button.get_theme_stylebox("hover"))
	button.mouse_exited.connect( func():
		if not last_input_was_joypad and button.has_focus():
			button.release_focus()
	)

func disable(node: Node3D):
	if !Util.is_valid(node):
		return
	node.hide()
	node.set_process(false)
	node.set_physics_process(false)
	node.set_process_input(false)
	node.process_mode = PROCESS_MODE_DISABLED

func enable(node: Node3D):
	if !Util.is_valid(node):
		return
	node.show()
	node.set_process(true)
	node.set_physics_process(true)
	node.set_process_input(true)
	node.process_mode = PROCESS_MODE_INHERIT

func screen_w():
	return DisplayServer.window_get_size().x












func position_item_menu_beside(item_menu: Control, anchor_pos: Vector2, anchor_is_slot: bool = true) -> void :
	var scaling: float = get_ui_scaling_factor()
	var slot_size: float = (64 * scaling) if anchor_is_slot else 0.0
	var gap: float = 10 * scaling



	var bounds: Rect2 = item_menu.get_viewport_rect()
	var x: float = anchor_pos.x + slot_size + gap
	if x + item_menu.size.x > bounds.end.x:
		x = anchor_pos.x - item_menu.size.x - gap
	var y: float = anchor_pos.y
	if y + item_menu.size.y > bounds.end.y:
		y = bounds.end.y - item_menu.size.y
	item_menu.global_position = Vector2(x, y)


	if item_menu is InventoryItemMenu:
		item_menu.pin_root_position()

func screen_h():
	return DisplayServer.window_get_size().y

func safe_look_at(spatial: Node3D, target: Vector3) -> void :
	var origin: = spatial.global_transform.origin
	var v_z: = (origin - target).normalized()


	if origin == target:
		return


	var up: = Vector3.ZERO
	for entry in [Vector3.UP, Vector3.RIGHT, Vector3.BACK]:
		var v_x: Vector3 = entry.cross(v_z).normalized()
		if v_x.length() != 0:
			up = entry
			break


	if up != Vector3.ZERO:
		spatial.look_at(target, up)


func timer(node: Node, delay: float, f: Callable) -> void :

	if not is_instance_valid(node) or not f.is_valid():
		push_warning("[Timer] Start failed: Node or Function invalid.")
		return

	var tree: = get_tree()
	if not tree:
		return

	await tree.create_timer(delay, false).timeout


	if get_tree() != tree:
		return


	if not is_instance_valid(self):
		return


	if is_instance_valid(node) and node.is_inside_tree() and f.is_valid():
		f.call()


func timer_absolute(node: Node, delay: float, f: Callable) -> void :

	if not is_instance_valid(node) or not f.is_valid():
		push_warning("[Timer] Start failed: Node or Function invalid.")
		return

	var tree: = get_tree()
	if not tree:
		return

	await tree.create_timer(delay).timeout


	if get_tree() != tree:
		return


	if not is_instance_valid(self):
		return


	if is_instance_valid(node) and node.is_inside_tree() and f.is_valid():
		f.call()

func next_frame(node: Node, f: Callable) -> void :
	Util.timer(node, 0, f)






func screen_fade_in_out() -> void :
	var hud: = HUD()
	if not hud:
		return
	hud.screen_fade_in_out()

func screen_fade_in(use_white: bool = false, duration: float = 0.0) -> void :
	var hud: = HUD()
	if not hud:
		return
	hud.screen_fade_in(use_white, duration)

func screen_fade_out(use_white: bool = false, duration: float = 0.0) -> void :
	var hud: = HUD()
	if not hud:
		return
	hud.screen_fade_out(use_white, duration)




func screen_instant_black() -> void :
	var hud: = HUD()
	if hud:
		hud.screen_instant_black()
		return
	var root_fade: CanvasItem = get_node_or_null("/root/Root/Control/ScreenFade")
	if root_fade:
		root_fade.show()

func is_valid(obj) -> bool:
	return is_instance_valid(obj)

func rand_element(array):
	return array[randi() % array.size()]











func scramble_text(text: String) -> String:
	var result: = ""
	var inside_tag: = false
	var inside_img: = false
	var tag: = ""
	for c in text:
		if c == "[":
			inside_tag = true
			tag = ""
		elif c == "]":
			inside_tag = false
			if tag.begins_with("img"):
				inside_img = true
			elif tag.begins_with("/img"):
				inside_img = false
			result += c
			continue
		if inside_tag:
			if c != "[":
				tag += c
			result += c
			continue
		if inside_img:
			result += c
			continue
		var code: = c.unicode_at(0)
		if code >= 19968 and code <= 40959:

			result += char(randi_range(19968, 40959))
		elif code >= 12352 and code <= 12543:

			result += char(randi_range(12352, 12543))
		elif code >= 44032 and code <= 55203:

			result += char(randi_range(44032, 55203))
		elif code >= 1040 and code <= 1071:

			result += char(randi_range(1040, 1071))
		elif code >= 1072 and code <= 1103:

			result += char(randi_range(1072, 1103))
		elif c == c.to_upper() and c != c.to_lower():
			result += char(randi_range(65, 90))
		elif c == c.to_lower() and c != c.to_upper():
			result += char(randi_range(97, 122))
		elif c.is_valid_int():
			result += str(randi_range(0, 9))
		else:
			result += c
	return result












func apply_text_glitch(node: Object, state: Dictionary) -> void :
	var glitching: bool = Util.is_valid(Util.Player()) and Util.Player().is_text_glitching()
	if glitching and not state.get("was_glitching", false):
		state.real_text = tr(node.text)
		node.text = scramble_text(state.real_text)
	elif not glitching and state.get("was_glitching", false):
		node.text = state.real_text
	state.was_glitching = glitching

func get_forward(obj) -> Vector3:
	return obj.get_global_transform().basis.z

func get_right(obj) -> Vector3:
	return obj.get_global_transform().basis.x

func snakecase(s: String) -> String:
	var a = s.split(" ")
	return "_".join(a)

func simple_message(s: String, override: bool = true) -> void :
	if not Util.Player():
		return
	if !override and Util.Player().hud.is_message_on_screen():
		return
	Util.Player().hud.set_simple_message(s)

func multiple_messages(s: Array[String], choice: bool = false, choice_triggers: Array[Event] = [], choice_names: Array[String] = ["Yes", "No"], event_message_end: Event = null) -> void :
	Util.Player().set_reading_messages(true)
	Util.Player().hud.set_multiple_messages(s, choice, choice_triggers, choice_names, event_message_end)









func try_multiple_messages(s: Array[String], event_message_end: Event = null) -> void :
	if not Util.Player() or Util.Player().is_reading_messages():
		return
	multiple_messages(s, false, [], [], event_message_end)

func next_message() -> void :
	Util.Player().hud.next_message()

func next_choice(next: bool) -> void :
	Util.Player().hud.next_choice(next)

func confirm_choice() -> void :
	Util.Player().hud.confirm_choice()

func end_active_messages() -> void :
	if not Util.Player():
		return
	Util.Player().hud.end_multiple_messages()


func play_sound(s: AudioStream, pos: Vector3 = Vector3(), volume: float = 0.0, max_distance: float = 10.0, pitch: float = 1.0):
	var audio_player
	if pos == Vector3():
		audio_player = AudioStreamPlayer.new()
		audio_player.stream = s
		get_tree().root.call_deferred("add_child", audio_player)
		audio_player.volume_db = volume
		audio_player.pitch_scale = pitch
		audio_player.call_deferred("play")
		audio_player.connect("finished", func(): FS.safe_free(audio_player))
	else:
		audio_player = AudioStreamPlayer3D.new()
		audio_player.stream = s
		get_tree().root.call_deferred("add_child", audio_player)
		audio_player.position = pos
		audio_player.volume_db = volume
		audio_player.pitch_scale = pitch
		audio_player.max_distance = max_distance
		audio_player.call_deferred("play")
		audio_player.connect("finished", func(): FS.safe_free(audio_player))
	return audio_player


func play_sound_at_audio_bus(audio_bus: G.AudioBus, s: AudioStream, pos: Vector3 = Vector3(), volume: float = 0.0, max_distance: float = 10.0, pitch: float = 1.0):
	var audio_player
	if pos == Vector3():
		audio_player = AudioStreamPlayer.new()
		audio_player.stream = s
		get_tree().root.add_child(audio_player)
		audio_player.volume_db = volume
		audio_player.pitch_scale = pitch
		audio_player.bus = AudioServer.get_bus_name(audio_bus)
		audio_player.play()
		audio_player.connect("finished", func(): FS.safe_free(audio_player), CONNECT_ONE_SHOT)
	else:
		audio_player = AudioStreamPlayer3D.new()
		audio_player.stream = s
		get_tree().root.add_child(audio_player)
		audio_player.global_position = pos
		audio_player.volume_db = volume
		audio_player.pitch_scale = pitch
		audio_player.max_distance = max_distance
		audio_player.bus = AudioServer.get_bus_name(audio_bus)
		audio_player.play()
		audio_player.connect("finished", func(): FS.safe_free(audio_player), CONNECT_ONE_SHOT)
	return audio_player

func play_rand_sound(s: Array[AudioStream], pos: Vector3 = Vector3(), volume: float = 0.0, max_distance: float = 10.0, pitch: float = 1.0) -> void :
	if s.size() > 0:
		Util.play_sound(Util.rand_element(s), pos, volume, max_distance, pitch)

func play_rand_sound_at_audio_bus(audio_bus: G.AudioBus, s: Array[AudioStream], pos: Vector3 = Vector3(), volume: float = 0.0, max_distance: float = 15.0, pitch: float = 1.0) -> void :
	if s.size() > 0:
		Util.play_sound_at_audio_bus(audio_bus, Util.rand_element(s), pos, volume, max_distance, pitch)

func set_spawn_door_path(spawn_door_path: String):
	_spawn_door_path = spawn_door_path

func get_spawn_door_path():
	return _spawn_door_path

func clear_spawn_door_path():
	_spawn_door_path = ""

func play_sound_delayed(delay: float, s: AudioStream, pos: Vector3 = Vector3(), volume: float = 0.0, max_distance: float = 10.0, pitch: float = 1.0) -> void :
	Util.timer(self, delay, 
		func():
			if Util.is_valid(Util.Player()):
				Util.play_sound(s, pos, volume, max_distance, pitch)
	)

func play_sound_at_audio_bus_delayed(delay: float, audio_bus: G.AudioBus, s: AudioStream, pos: Vector3 = Vector3(), volume: float = 0.0, max_distance: float = 10.0, pitch: float = 1.0) -> void :
	Util.timer(self, delay, 
		func():
			if Util.is_valid(Util.Player()):
				Util.play_sound_at_audio_bus(audio_bus, s, pos, volume, max_distance, pitch)
	)

func play_item_pickup_sound(item_data: InventoryItemData):
	if item_data.sound_pickup:
		Util.play_sound(item_data.sound_pickup)
	else:
		Util.play_sound(_sound_pickup_generic)

func color_from_255(r: float, g: float, b: float, a: float = 255.0):
	return Color(r / 255.0, g / 255.0, b / 255.0, a / 255.0)

func change_to_scene(destination_scene: String, destination_scene_door_path: String = "", skip_scene_save: bool = false):

	# Defer before saving, pausing, or freeing the source world. The host
	# approves a vote ticket or a known original narrative edge first.
	var coop_session: Node = get_node_or_null("/root/MPSession")
	var dead_party_follower := false
	if coop_session != null and coop_session.is_online() and not skip_scene_save and not bool(coop_session.get("_group_reloading")) and destination_scene != "res://scenes/root.tscn" and not (is_in_main_menu() and bool(coop_session.get("_coop_leaving_menu"))):
		var decision: int = coop_session.coop_prepare_transition(destination_scene, destination_scene_door_path)
		if decision <= 0:
			if decision < 0:
				var coop_player: Node = Util.Player()
				if coop_player != null:
					if coop_player.hud != null:
						coop_player.hud.clear_transition_fade()
					coop_player.set("_door_transit_time", 0.0)
					if not coop_player._dead:
						coop_player.unfreeze()
			return
		# Only an accepted group-transition envelope can carry downed/dead followers.
		var life = coop_session.get_node_or_null("PartyLife")
		dead_party_follower = life != null and Util.Player() != null and Util.Player()._dead

	if not skip_scene_save and not dead_party_follower and destination_scene != "res://scenes/root.tscn" and Util.Player() and Util.Player()._dead:
		if Util.Player().hud:
			Util.Player().hud.clear_transition_fade()
		return
	# Set both peers' network loading tolerance before a save/import can block
	# the main thread. This also applies to group checkpoint reloads.
	if coop_session != null and coop_session.is_online() and destination_scene != "res://scenes/root.tscn":
		var connection_guard: Node = coop_session.get_node_or_null("LoadingConnectionGuard")
		if connection_guard != null:
			connection_guard.begin(destination_scene)
	if Util.World():
		var prev_world_name = Util.get_simple_filename(Util.World())
		if prev_world_name != "tutorial" and !skip_scene_save:
			FS.save_scene_state(prev_world_name, true)
			save_transition_player_state()
		prev_scene_name = prev_world_name
	if destination_scene_door_path != "":
		Util.set_spawn_door_path(destination_scene_door_path)
	Util.next_scene_path = destination_scene
	get_tree().paused = true
	call_deferred("change_scene_to_packed")

func save_transition_player_state() -> void:
	FS.save_player_state()
	var session := get_node_or_null("/root/MPSession")
	if session == null or not session.is_online(): return
	# FS carries the original inventory resources across maps. If a model is
	# shared, replaying its single name-keyed cache would overwrite each copy's
	# clip, attachments and firing modes. load_vars rebinds the equipped items.
	for item in Player().inventory_data.item_datas.values():
		if item is InventoryItemDataWeapon:
			var weapon: Weapon = Player().get_weapon(item.unique_name)
			if weapon == null or weapon._item_data != item:
				FS.player_weapon_clip_sizes.erase(item.unique_name)

func change_scene_to_packed():
	keep_resources_shared_with(Util.next_scene_path)
	var err = get_tree().change_scene_to_packed(Util.loading_screen)
	assert (err == OK)





var _kept_shared_resources: Array[Resource] = []





func _is_safe_to_keep(resource: Resource) -> bool:
	return resource is Texture or resource is AudioStream or resource is Shader or resource is Font


const _SHARED_WALK_LEAF_EXTENSIONS: Dictionary[String, bool] = {
	"png": true, "jpg": true, "jpeg": true, "webp": true, "svg": true, "bmp": true, "tga": true, 
	"exr": true, "hdr": true, "gif": true, "wav": true, "ogg": true, "mp3": true, "ttf": true, 
	"otf": true, "woff": true, "woff2": true, "gd": true, "gdshader": true, "gdshaderinc": true, 
}



const _SHARED_WALK_BUDGET_MSEC: int = 250

func keep_resources_shared_with(scene_path: String) -> void :
	_kept_shared_resources.clear()


	if not FS.game_options["faster_level_loading"] or scene_path.is_empty() or World() == null:
		return
	var visited: = {scene_path: true}


	var paths: Array[String] = [scene_path]
	var deadline: = Time.get_ticks_msec() + _SHARED_WALK_BUDGET_MSEC
	while not paths.is_empty() and Time.get_ticks_msec() < deadline:
		for dep in ResourceLoader.get_dependencies(paths.pop_back()):



			var dep_path: String = dep.get_slice("::", dep.get_slice_count("::") - 1)
			var uid: = ResourceUID.text_to_id(dep.get_slice("::", 0))
			if uid != ResourceUID.INVALID_ID and ResourceUID.has_id(uid):
				dep_path = ResourceUID.get_id_path(uid)
			elif not ResourceLoader.exists(dep_path):

				continue
			if not dep_path.begins_with("res://") or visited.has(dep_path):
				continue
			visited[dep_path] = true


			if ResourceLoader.has_cached(dep_path):
				var resource: = ResourceLoader.get_cached_ref(dep_path)
				if _is_safe_to_keep(resource):
					_kept_shared_resources.append(resource)
					continue
			if not _SHARED_WALK_LEAF_EXTENSIONS.has(dep_path.get_extension().to_lower()):
				paths.append(dep_path)

func release_shared_resources() -> void :
	_kept_shared_resources.clear()





const GEHENNA_FADE_DURATION: = 1.0

const GEHENNA_GLITCH_SOUND: AudioStream = preload("res://sounds/vgui/glitch.ogg")
const GEHENNA_GLITCH_DURATION: = 2.0

const GEHENNA_GLITCH_REPEAT_COUNT: = 9
const GEHENNA_GLITCH_REPEAT_INTERVAL_START: = 0.28
const GEHENNA_GLITCH_REPEAT_INTERVAL_END: = 0.06
const GEHENNA_GLITCH_REPEAT_PITCH_MIN: = 0.72
const GEHENNA_GLITCH_REPEAT_PITCH_MAX: = 1.45

const GEHENNA_GLITCH_REPEAT_VOLUME_DB: = -4.0
const GEHENNA_GLITCH_BACKGROUND_COLOR: = Color(0.5, 0.5, 0.5)



const GEHENNA_GLITCH_OVERLAY_TEXTURE: Texture2D = preload("res://resources/textures/vgui/pan/pan1.png")
const GEHENNA_GLITCH_OVERLAY_ALPHA: = 0.15

const GEHENNA_GLITCH_CANVAS_LAYER: = 128
var _sending_to_gehenna: bool = false


func send_player_to_gehenna(glitch_color: Color = GEHENNA_GLITCH_BACKGROUND_COLOR) -> void :

	if _sending_to_gehenna or not is_instance_valid(Player()):
		return
	var session = get_node_or_null("/root/MPSession")
	if session != null and session.is_online():
		# Online uses the existing whole-party transition protocol. Never mark
		# a single-player FS slot or terminate one participant's process.
		_sending_to_gehenna = true
		var owner_player = weakref(Player())
		var owner_world = weakref(World())
		var held = {"active": true}
		var cancel_owned = func():
			_sending_to_gehenna = false
			if not held.active: return
			held.active = false
			var original = owner_player.get_ref()
			if original != null and original == Player() and owner_world.get_ref() == World() and original.alive():
				original.unfreeze()
				if original.hud != null: original.hud.clear_transition_fade()
		Player().freeze()
		screen_fade_in(false, GEHENNA_FADE_DURATION)
		timer_absolute(self, GEHENNA_FADE_DURATION, func():
			if owner_world.get_ref() == null or owner_player.get_ref() == null or owner_world.get_ref() != World() or owner_player.get_ref() != Player() or not is_instance_valid(session) or not session.is_online():
				cancel_owned.call()
				return
			var layer = CanvasLayer.new()
			layer.layer = GEHENNA_GLITCH_CANVAS_LAYER
			layer.process_mode = Node.PROCESS_MODE_ALWAYS
			get_tree().root.add_child(layer)
			var background = ColorRect.new()
			background.color = glitch_color
			background.set_anchors_preset(Control.PRESET_FULL_RECT)
			layer.add_child(background)
			background.add_child(make_gehenna_glitch_overlay())
			_play_gehenna_glitch_stutter()
			get_tree().create_timer(GEHENNA_GLITCH_DURATION, true).timeout.connect(func():
				if is_instance_valid(layer): layer.queue_free()
				_sending_to_gehenna = false
				if owner_world.get_ref() != null and owner_player.get_ref() != null and owner_world.get_ref() == World() and owner_player.get_ref() == Player() and is_instance_valid(session) and session.is_online() and Player().alive():
					held.active = false
					change_to_scene(FS.GEHENNA_SCENE_PATH)
				else:
					cancel_owned.call()
			)
		)
		return
	_sending_to_gehenna = true
	Player().freeze()
	screen_fade_in(false, GEHENNA_FADE_DURATION)
	timer_absolute(self, GEHENNA_FADE_DURATION, func():

		if FS.set_gehenna_pending():
			_gehenna_glitch_and_quit(glitch_color)
			return
		_sending_to_gehenna = false

		gehenna_return_scene_path = World().scene_file_path
		gehenna_return_position = Player().global_position
		gehenna_return_eye_rotation_y = Player().eye.global_rotation.y
		change_to_scene(FS.GEHENNA_SCENE_PATH)
	)

func _gehenna_glitch_and_quit(glitch_color: Color) -> void :
	var layer: = CanvasLayer.new()
	layer.layer = GEHENNA_GLITCH_CANVAS_LAYER
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().root.add_child(layer)

	var background: = ColorRect.new()
	background.color = glitch_color
	background.set_anchors_preset(Control.PRESET_FULL_RECT)
	background.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(background)
	background.add_child(make_gehenna_glitch_overlay())

	_play_gehenna_glitch_stutter()
	get_tree().create_timer(GEHENNA_GLITCH_DURATION, true).timeout.connect(get_tree().quit)


func make_gehenna_glitch_overlay() -> TextureRect:
	var overlay: = TextureRect.new()
	overlay.name = "GehennaGlitchOverlay"
	overlay.texture = GEHENNA_GLITCH_OVERLAY_TEXTURE
	overlay.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	overlay.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.modulate = Color(1.0, 1.0, 1.0, GEHENNA_GLITCH_OVERLAY_ALPHA)
	var overlay_material: = CanvasItemMaterial.new()
	overlay_material.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	overlay.material = overlay_material
	return overlay

func _play_gehenna_glitch_stutter() -> void :
	var delay: = 0.0
	for i in GEHENNA_GLITCH_REPEAT_COUNT:
		var pitch: = randf_range(GEHENNA_GLITCH_REPEAT_PITCH_MIN, GEHENNA_GLITCH_REPEAT_PITCH_MAX)
		if i == 0:
			play_sound(GEHENNA_GLITCH_SOUND, Vector3(), 0.0, 10.0, pitch)
		else:
			get_tree().create_timer(delay, true).timeout.connect(
				func(): play_sound(GEHENNA_GLITCH_SOUND, Vector3(), GEHENNA_GLITCH_REPEAT_VOLUME_DB, 10.0, pitch)
			)

		var t: = float(i) / float(maxi(GEHENNA_GLITCH_REPEAT_COUNT - 1, 1))
		delay += lerpf(GEHENNA_GLITCH_REPEAT_INTERVAL_START, GEHENNA_GLITCH_REPEAT_INTERVAL_END, t)




func find_scene_path(map_name: String) -> String:
	if map_name.begins_with("res://"):
		return map_name
	var base_name: = map_name.get_file().get_basename().to_lower()
	return _find_scene_path_recursive("res://scenes", base_name)

func _find_scene_path_recursive(dir_path: String, base_name: String) -> String:
	var dir: = DirAccess.open(dir_path)
	if not dir:
		return ""
	dir.list_dir_begin()
	var file_name: = dir.get_next()
	while file_name != "":
		var full_path: = dir_path + "/" + file_name
		if dir.current_is_dir():
			var found: = _find_scene_path_recursive(full_path, base_name)
			if found != "":
				return found
		elif file_name.get_extension() in ["tscn", "scn"] and file_name.get_basename().to_lower() == base_name:
			return full_path
		file_name = dir.get_next()
	return ""

func angle(a: Vector3, b: Vector3):
	var val = a.dot(b) / (a.length() * b.length())
	return acos(clamp(val, -1.0, 1.0))

func debug_draw_cube(node: Node, pos: Vector3, delete_after: float = 5):
	var cube = _debug_cube.instantiate()
	Util.World().add_child(cube)
	cube.global_position = pos
	Util.timer(node, delete_after, func(): FS.safe_free(cube))

func get_simple_filename_from_res_path(full_res_path: String) -> String:
	var arr = full_res_path.split("/")
	var word = arr[-1].split(".")
	var filename = word[0]
	return filename

func get_simple_filename(obj) -> String:

	if obj == null:
		return ""
	var arr = obj.get_scene_file_path().split("/")
	if arr.size() <= 1:
		return ""
	var word = arr[-1].split(".")
	var filename = word[0]
	return filename

func is_in_day_scene():

	return false

func is_in_apartment_scene() -> bool:
	return _world.scene_name == "Apartment"

func is_in_room() -> bool:
	return _world.scene_name == "Room"

func is_external_inventory_open() -> bool:
	return is_in_room() and Util.GUI().get_node("ScalingNode/InventoryStorage").visible

func string_to_vector2(string: = "") -> Vector2:
	if string:
		var new_string: String = string
		new_string = new_string.erase(0, 1)
		new_string = new_string.erase(new_string.length() - 1, 1)
		var array: Array = new_string.split(", ")

		return Vector2(int(array[0]), int(array[1]))

	return Vector2.ZERO

func reverse_dict(dict: Dictionary):
	var new_dict = {}
	for key in dict.keys():
		new_dict[dict[key]] = key
	return new_dict

func set_difficulty(difficulty: G.Difficulty):
	_difficulty = difficulty

func difficulty():
	return _difficulty

func is_hard_or_harder() -> bool:
	return _difficulty == G.Difficulty.HARD or _difficulty == G.Difficulty.CHAOS



func on_major_boss_killed() -> void :
	var player: = Player()
	if !is_valid(player):
		return
	player.clear_all_ailments()
	if _difficulty == G.Difficulty.NORMAL:
		player.add_sanity(roundi(player.MAX_SANITY * 0.5))

func play_ui_sound_click():
	Util.play_sound(_sound_ui_click)

func play_ui_sound_hover():
	Util.play_sound(_sound_ui_hover)

func abs_max(x, y):
	if abs(x) > abs(y):
		return x
	return y


func get_global_scale(node: Node3D) -> Vector3:
	return node.global_transform.basis.get_scale()

func image_size_str(width: int, scaling_factor: float) -> String:
	var x = max(15, int(width * scaling_factor))
	return str(x) + "x" + str(x)

func add_colors_to_keywords(description: String) -> String:
	var s = Util.get_ui_scaling_factor()
	var kw_health: = tr("KEYWORD_HEALTH")
	var kw_sanity: = tr("KEYWORD_SANITY")
	var kw_stamina: = tr("KEYWORD_STAMINA")
	var kw_bleeding: = tr("KEYWORD_BLEEDING")
	var kw_poison: = tr("KEYWORD_POISON")
	var kw_dyspnea: = tr("KEYWORD_DYSPNEA")
	var kw_mutilation: = tr("KEYWORD_MUTILATION")
	var kw_nausea: = tr("KEYWORD_NAUSEA")
	var kw_paralysis: = tr("KEYWORD_PARALYSIS")
	var kw_burning: = tr("KEYWORD_BURNING")
	var kw_psychosis: = tr("KEYWORD_PSYCHOSIS")
	var kw_depression: = tr("KEYWORD_DEPRESSION")
	var kw_laptop_charger: = tr("KEYWORD_LAPTOP_CHARGER")
	var kw_armor_piercing: = tr("KEYWORD_ARMOR_PIERCING")


	var prefix: = "" if L10n.is_cjk_locale() else " "







	var kw_health_display: = _strip_keyword_suffix(kw_health)
	var kw_sanity_display: = _strip_keyword_suffix(kw_sanity)
	var kw_stamina_display: = _strip_keyword_suffix(kw_stamina)





	var kw_burning_match: = _burning_match_text(kw_burning)




	return description\
	.replace(prefix + kw_health, " [img=" + image_size_str(20, s) + "]res://resources/textures/vgui/health_pixel.png[/img][color=" + G.COLOR_HEALTH + "] " + kw_health_display + "[/color]")\
	.replace(prefix + kw_sanity, " [img=" + image_size_str(20, s) + "]res://resources/textures/vgui/no_madness.png[/img][color=" + G.COLOR_SANITY + "] " + kw_sanity_display + "[/color]")\
	.replace(prefix + kw_stamina, " [img=" + image_size_str(20, s) + "]res://resources/textures/vgui/stamina.png[/img][color=" + G.COLOR_STAMINA + "] " + kw_stamina_display + "[/color]")\
	.replace(kw_bleeding, "[img=" + image_size_str(25, s) + "]res://resources/textures/vgui/bleeding.png[/img]" + kw_bleeding)\
	.replace(kw_poison, "[img=" + image_size_str(25, s) + "]res://resources/textures/vgui/poison.png[/img]" + kw_poison)\
	.replace(kw_dyspnea, "[img=" + image_size_str(25, s) + "]res://resources/textures/vgui/dyspnea.png[/img][img=2]res://resources/textures/vgui/transparent.png[/img]" + kw_dyspnea)\
	.replace(kw_mutilation, "[img=" + image_size_str(25, s) + "]res://resources/textures/vgui/mutilated.png[/img][img=2]res://resources/textures/vgui/transparent.png[/img]" + kw_mutilation)\
	.replace(kw_nausea, "[img=" + image_size_str(25, s) + "]res://resources/textures/vgui/nausea.png[/img][img=2]res://resources/textures/vgui/transparent.png[/img]" + kw_nausea)\
	.replace(kw_paralysis, "[img=" + image_size_str(25, s) + "]res://resources/textures/vgui/paralysis.png[/img]" + kw_paralysis)\
	.replace(kw_burning_match, "[img=" + image_size_str(25, s) + "]res://resources/textures/vgui/burning.png[/img]" + kw_burning_match)\
	.replace(kw_psychosis, "[img=" + image_size_str(25, s) + "]res://resources/textures/vgui/psychosis.png[/img]" + kw_psychosis)\
	.replace(kw_depression, "[img=" + image_size_str(25, s) + "]res://resources/textures/vgui/depression.png[/img]" + kw_depression)\
	.replace(kw_laptop_charger, "[color=" + G.COLOR_ITEM_KEY_ITEM + "]" + kw_laptop_charger + "[/color]")\
	.replace(kw_armor_piercing, "[color=" + G.COLOR_ARMOR_PIERCING + "]" + kw_armor_piercing + "[/color]")

func _strip_keyword_suffix(word: String) -> String:
	match TranslationServer.get_locale():
		"zh_CN", "zh_TW":
			return word.trim_suffix("值")
		"ja":


			return word.trim_suffix("度")
		"ko":
			return word.trim_suffix("력")
		_:
			return word

func _burning_match_text(word: String) -> String:
	match TranslationServer.get_locale():
		"zh_CN":
			return word + "状态"
		"zh_TW":
			return word + "狀態"
		_:
			return word






func add_action_prompts(text: String) -> String:
	return text\
	.replace("{{PROMPT_USE}}", _action_prompt_bbcode("use", controller_glyph_path("square")))\
	.replace("{{PROMPT_INVENTORY}}", _action_prompt_bbcode("inventory", controller_glyph_path("triangle")))\
	.replace("{{PROMPT_FIRE3}}", _fire3_prompt_text())\
	.replace("{{PROMPT_MAP}}", _action_name_prompt_bbcode("map"))




func _action_name_prompt_bbcode(action: StringName) -> String:
	for event in InputMap.action_get_events(action):
		var input_name: = ""
		if last_input_was_joypad:
			input_name = joypad_input_name(event)
		elif event is InputEventKey:
			var code: Key = event.keycode if event.keycode != KEY_NONE else event.physical_keycode
			input_name = OS.get_keycode_string(code)
		if input_name != "":
			return "[color=#FFFF00]" + input_name + "[/color]"
	return ""




func _fire3_prompt_text() -> String:
	if last_input_was_joypad:
		for event in InputMap.action_get_events("reload"):
			var button_name: = joypad_input_name(event)
			if button_name != "":
				return tr("PROMPT_HOLD_BUTTON") % button_name
		return ""
	for event in InputMap.action_get_events("fire3"):
		if event is InputEventMouseButton:
			match event.button_index:
				MOUSE_BUTTON_LEFT: return tr("PROMPT_MOUSE_LEFT")
				MOUSE_BUTTON_RIGHT: return tr("PROMPT_MOUSE_RIGHT")
				MOUSE_BUTTON_MIDDLE: return tr("PROMPT_MOUSE_MIDDLE")
				_: return "Mouse %d" % event.button_index
		if event is InputEventKey:
			var code: Key = event.keycode if event.keycode != KEY_NONE else event.physical_keycode
			return OS.get_keycode_string(code)
	return ""





const _JOY_BUTTON_NAMES_XBOX: = {
	JOY_BUTTON_A: "A", JOY_BUTTON_B: "B", JOY_BUTTON_X: "X", JOY_BUTTON_Y: "Y", 
	JOY_BUTTON_BACK: "View", JOY_BUTTON_START: "Menu", 
	JOY_BUTTON_LEFT_STICK: "LS", JOY_BUTTON_RIGHT_STICK: "RS", 
	JOY_BUTTON_LEFT_SHOULDER: "LB", JOY_BUTTON_RIGHT_SHOULDER: "RB", 
	JOY_BUTTON_DPAD_UP: "D-Up", JOY_BUTTON_DPAD_DOWN: "D-Down", 
	JOY_BUTTON_DPAD_LEFT: "D-Left", JOY_BUTTON_DPAD_RIGHT: "D-Right", 
}
const _JOY_BUTTON_NAMES_PLAYSTATION: = {
	JOY_BUTTON_A: "Cross", JOY_BUTTON_B: "Circle", JOY_BUTTON_X: "Square", JOY_BUTTON_Y: "Triangle", 
	JOY_BUTTON_BACK: "Share", JOY_BUTTON_START: "Options", 
	JOY_BUTTON_LEFT_STICK: "L3", JOY_BUTTON_RIGHT_STICK: "R3", 
	JOY_BUTTON_LEFT_SHOULDER: "L1", JOY_BUTTON_RIGHT_SHOULDER: "R1", 
	JOY_BUTTON_DPAD_UP: "D-Up", JOY_BUTTON_DPAD_DOWN: "D-Down", 
	JOY_BUTTON_DPAD_LEFT: "D-Left", JOY_BUTTON_DPAD_RIGHT: "D-Right", 
}
const _JOY_AXIS_NAMES_XBOX: = {
	JOY_AXIS_TRIGGER_LEFT: "LT", JOY_AXIS_TRIGGER_RIGHT: "RT", 
}
const _JOY_AXIS_NAMES_PLAYSTATION: = {
	JOY_AXIS_TRIGGER_LEFT: "L2", JOY_AXIS_TRIGGER_RIGHT: "R2", 
}



func joypad_input_name(event: InputEvent) -> String:
	var ps: = get_controller_family() == ControllerFamily.PLAYSTATION
	if event is InputEventJoypadButton:
		var names: = _JOY_BUTTON_NAMES_PLAYSTATION if ps else _JOY_BUTTON_NAMES_XBOX
		return names.get(event.button_index, "Btn %d" % event.button_index)
	if event is InputEventJoypadMotion:
		var names: = _JOY_AXIS_NAMES_PLAYSTATION if ps else _JOY_AXIS_NAMES_XBOX
		return names.get(event.axis, "Axis %d" % event.axis)
	return ""

func _action_prompt_bbcode(action: StringName, controller_icon_path: String) -> String:
	if last_input_was_joypad:
		return "[img=48x48]" + controller_icon_path + "[/img]"
	for event in InputMap.action_get_events(action):
		if event is InputEventKey:
			return "[color=#FFFF00]" + OS.get_keycode_string(event.get_keycode_with_modifiers()) + "[/color]"
	return ""

func is_physical_damage(damage_type):
	return damage_type == G.DamageType.SLASH or damage_type == G.DamageType.BLUNT

func is_heat_damage(damage_type):
	return damage_type == G.DamageType.STEAM or damage_type == G.DamageType.FIRE

func is_blast_damage(damage_type):
	return damage_type == G.DamageType.BLAST

func is_poison_damage(damage_type):
	return damage_type == G.DamageType.POISON or damage_type == G.DamageType.ACID

func is_fall_damage(damage_type):
	return damage_type == G.DamageType.FALL

func is_darkness_damage(damage_type):
	return damage_type == G.DamageType.DARKNESS



func explosive_damage(damage, damage_type, radius, origin, space_state, deal_damage_to_player = true, player_trauma: float = 0.8, source: G.DamageSource = G.DamageSource.ENEMY):
	var entities = get_entities_in_sphere(origin, radius, space_state, null)

	for ent in entities:
		if !(ent is NPCBase or ent is Breakable or ent is BreakableStatic or ent is Player):
			continue

		var target_pos = ent.global_position + Vector3.UP
		var dir = (target_pos - origin).normalized()
		var ray_dist = origin.distance_to(target_pos)



		var result = Util.trace_line(
			origin, 
			dir, 
			space_state, 
			ray_dist, 
			1
		)
		if result.hit:
			continue
		if ent is Player and !deal_damage_to_player:
			continue
		var dist = radius - origin.distance_to(ent.global_position)
		var actual_damage = max(damage / 4, damage * dist / radius)
		if ent is NPCBase:
			ent.take_damage(actual_damage, 1)
		elif ent is Player and deal_damage_to_player:
			Util.Player().take_damage(actual_damage, 1, damage_type, source)
			Util.Player().add_trauma(player_trauma)
		elif ent is BreakableStatic:
			ent.take_damage(damage)

func parse_to_json(json_string: String):

	var json = JSON.new()


	var parse_result = json.parse(json_string)
	if not parse_result == OK:
		print("JSON Parse Error: ", json.get_error_message(), " in ", json_string, " at line ", json.get_error_line())
		return ""
	return json

func simple_scene_name_to_full_path(name: String) -> String:
	match name:
		"parking1":
			return ""
		"garden3":
			return "res://scenes/garden/garden3.scn"
		"arena_gehenna":

			return "res://scenes/slaughterhouse/arena_guilt.tscn"
	return ""

func get_viewport_center_position():
	return FS.game_options["resolution"] / 2

func get_ui_scaling_factor() -> float:
	var scaling_factor: float = 1
	scaling_factor = max(0.6, min(1.5, FS.game_options["resolution"].x / 1920.0)) * FS.game_options["ui_scale"]
	return scaling_factor

func update_margins(parent: Control, path: String, value: float):
	parent.get_node(path).add_theme_constant_override("margin_left", value)
	parent.get_node(path).add_theme_constant_override("margin_right", value)
	parent.get_node(path).add_theme_constant_override("margin_top", value)
	parent.get_node(path).add_theme_constant_override("margin_bottom", value)

func open_external_storage():
	var inventory_storage = Util.InventoryStorage()
	inventory_storage.show()
	_player.freeze()
	Cursor.set_mode(Cursor.MODE_VISIBLE)
	inventory_storage.set_player_inventory_data(Util.Player().inventory_data)
	inventory_storage.set_storage_inventory()

func close_external_storage():
	if Util.World().has_node("StorageCloset"):
		var storage_closet = Util.World().get_node("StorageCloset")
		if storage_closet:
			storage_closet.emit("0")
	else:
		var inventory_storage = Util.InventoryStorage()
		inventory_storage.hide()
		_player.unfreeze()
		Cursor.set_mode(Cursor.MODE_CAPTURED)


func main_menu_scene_path() -> String:
	if FS.endings[2]:
		return "res://scenes/root_ending3.tscn"
	if FS.endings[1]:
		return "res://scenes/root_ending2.tscn"
	return "res://scenes/root.tscn"

func is_in_main_menu():

	if get_tree().current_scene == null:
		return false
	var path: = get_tree().current_scene.scene_file_path
	return path == "res://scenes/root.tscn" or path.begins_with("res://scenes/root_")























const TEST_GAME_SCENES: Array[String] = [
	"res://scenes/transition/tutorial.tscn", 
	"res://scenes/room.scn", 
	"res://scenes/apartment/apartment1.scn", 
	"res://scenes/apartment/apartment1a.scn", 
	"res://scenes/apartment/apartment1_basement.tscn", 
	"res://scenes/abyss/dark_room.scn", 
	"res://scenes/flower_field/flower_field.scn", 
	"res://scenes/parking_lot/parking_lot0_normal.tscn", 
	"res://scenes/parking_lot/parking_lot1.scn", 
	"res://scenes/parking_lot/parking_lot1a.scn", 
	"res://scenes/parking_lot/parking_lot2.scn", 
	"res://scenes/parking_lot/parking_lot3.scn", 
	"res://scenes/sewer/sewer1.tscn", 
	"res://scenes/sewer/sewer2.tscn", 
	"res://scenes/sewer/sewer2a.tscn", 
	"res://scenes/sewer/sewer3.tscn", 
	"res://scenes/garden/garden1.scn", 
	"res://scenes/garden/garden3.scn", 
	"res://scenes/garden/deep_forest1.tscn", 
	"res://scenes/garden/arena_surgery_room.tscn", 
	"res://scenes/cave/cave1.tscn", 
	"res://scenes/cave/cave1a.tscn", 
	"res://scenes/cave/cave2.scn", 
	"res://scenes/cave/cave2a.tscn", 
	"res://scenes/cave/cave3.scn", 
	"res://scenes/cave/cave4.scn", 
	"res://scenes/cave/arena_descension.tscn", 
	"res://scenes/highway/highway1.tscn", 
	"res://scenes/community_center/community_center1.tscn", 
	"res://scenes/community_center/community_center1_alt.scn", 
	"res://scenes/lighthouse/lighthouse1.tscn", 
	"res://scenes/owl_room/owl_room.tscn", 
	"res://scenes/shooting_range/shooting_range.tscn", 
	"res://scenes/world_clock/world_clock.tscn", 
	"res://scenes/venue/venue1.scn", 
	"res://scenes/venue/venue1_chapel.scn", 
	"res://scenes/venue/venue1_hotel.scn", 
	"res://scenes/venue/venue1_hotel2.scn", 
	"res://scenes/venue/venue1_library.scn", 
	"res://scenes/venue/venue1_lounge.scn", 
	"res://scenes/slaughterhouse/slaughterhouse1.scn", 
	"res://scenes/slaughterhouse/slaughterhouse2.scn", 
	"res://scenes/slaughterhouse/slaughterhouse2a.scn", 
	"res://scenes/slaughterhouse/slaughterhouse3.scn", 
	"res://scenes/slaughterhouse/slaughterhouse3a.scn", 
	"res://scenes/slaughterhouse/slaughterhouse4.scn", 
	"res://scenes/slaughterhouse/arena_guilt.tscn", 
	"res://scenes/sulfur_pit/sulfur_pit1.tscn", 
	"res://scenes/sulfur_pit/sulfur_pit2.tscn", 
	"res://scenes/sulfur_pit/sulfur_pit3.tscn", 
	"res://scenes/sulfur_pit/sulfur_pit3a.tscn", 
	"res://scenes/gehenna/gehenna1.tscn", 
	"res://scenes/abyss/abyss1.tscn", 
	"res://scenes/abyss/abyss2.tscn", 
	"res://scenes/abyss/abyss3.tscn", 
	"res://scenes/abyss/abyss4.tscn", 
	"res://scenes/ending/ending1.tscn", 
	"res://scenes/ending/ending2.tscn", 
	"res://scenes/ending/ending3.tscn", 
]
const TEST_GAME_DELAY: float = 2.0
var _test_game_idx: int = 0
var _test_game_not_loaded: Array[String] = []

func start_test_game() -> void :
	_test_game_idx = 0
	_test_game_not_loaded.clear()
	_test_game_next()

func _test_game_next() -> void :
	if _test_game_idx >= TEST_GAME_SCENES.size():
		print("[test_game] done, %d/%d scenes loaded%s. Running the enemy spawn test in %s..." % [
			TEST_GAME_SCENES.size() - _test_game_not_loaded.size(), TEST_GAME_SCENES.size(), 
			(", NOT LOADED: " + ", ".join(_test_game_not_loaded)) if not _test_game_not_loaded.is_empty() else "", 
			SPAWN_TEST_SCENE])
		change_to_scene(SPAWN_TEST_SCENE)
		_test_wait_for_level(SPAWN_TEST_SCENE, func(): timer_absolute(self, TEST_GAME_DELAY, func(): start_spawn_test()))
		return
	var scene_path: String = TEST_GAME_SCENES[_test_game_idx]
	_test_game_idx += 1
	print("[test_game] (%d/%d): %s" % [_test_game_idx, TEST_GAME_SCENES.size(), scene_path])
	change_to_scene(scene_path)


	_test_wait_for_level(scene_path, func(): _test_game_level_ready(scene_path))

func _test_game_level_ready(scene_path: String) -> void :
	var world = World()
	if not is_instance_valid(world) or not world is Scene or world.scene_file_path != scene_path:
		print("[test_game] NOT LOADED within %d s: %s" % [TEST_LOAD_TIMEOUT, scene_path])
		_test_game_not_loaded.append(scene_path.get_file())
	timer_absolute(self, TEST_GAME_DELAY, func(): _test_game_next())

const NPC_DIR: String = "res://entities/npc/"

const NPC_VARIANTS: Dictionary = {
	"cultist_blood_priest": {"base": "cultist", "spell_type": 2}, 
	"cultist_fire": {"base": "cultist", "spell_type": 1}, 
	"cultist_decay": {"base": "cultist", "spell_type": 0}, 
	"brute_executioner": {"base": "brute", "variant": 1}, 
}




func instantiate_npc(npc_name: String) -> Node:
	var variant: Dictionary = NPC_VARIANTS.get(npc_name, {})
	var scene_name: String = variant.get("base", npc_name)
	var ent_res: = load(NPC_DIR + scene_name + ".tscn") as PackedScene
	if not ent_res:
		return null
	var ent: = ent_res.instantiate()
	for key in variant:
		if key != "base" and key in ent:
			ent.set(key, variant[key])
	if "allow_in_normal_mode" in ent:
		ent.allow_in_normal_mode = true
	return ent

func add_npc_to_world(ent: Node, pos: Vector3) -> void :
	World().add_child(ent)
	ent.global_position = pos
	if ent.has_method("scene_loaded"):
		ent.scene_loaded()












const SPAWN_TEST_SCENE: String = "res://scenes/shooting_range/shooting_range.tscn"
const SPAWN_TEST_DURATION: float = 1.5
const SPAWN_TEST_DISTANCE: float = 3.0
const SPAWN_TEST_FALL_LIMIT: float = 5.0



class SpawnTestLogger extends Logger:
	var _mutex: = Mutex.new()
	var _errors: Array[String] = []

	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void :
		if error_type == ERROR_TYPE_WARNING:
			return
		var text: = rationale if rationale != "" else code
		_mutex.lock()
		_errors.append("%s (%s:%d, %s)" % [text, file.get_file(), line, function])
		_mutex.unlock()

	func take_errors() -> Array[String]:
		_mutex.lock()
		var errors: Array[String] = _errors.duplicate()
		_errors.clear()
		_mutex.unlock()
		return errors

var _spawn_test_running: bool = false
var _spawn_test_names: Array[String] = []
var _spawn_test_idx: int = 0
var _spawn_test_tested: int = 0
var _spawn_test_failures: Array[String] = []
var _spawn_test_logger: SpawnTestLogger
var _spawn_test_pos: Vector3
var _spawn_test_prev_godmode: bool
var _spawn_test_prev_npc_ignore: bool



func start_spawn_test() -> bool:
	if _spawn_test_running or Player() == null or World() == null:
		print("[test_npcs] can't start: %s." % ("already running" if _spawn_test_running else "no player in this scene"))
		return false
	_spawn_test_running = true
	_spawn_test_names.clear()
	for file in ResourceLoader.list_directory(NPC_DIR):
		if file.get_extension() == "tscn":
			_spawn_test_names.append(file.get_basename())
	_spawn_test_names.append_array(NPC_VARIANTS.keys())
	_spawn_test_idx = 0
	_spawn_test_tested = 0
	_spawn_test_failures.clear()
	_spawn_test_pos = _spawn_test_find_position()


	_spawn_test_prev_godmode = FL_GODMODE
	_spawn_test_prev_npc_ignore = FL_NPC_IGNORE
	FL_GODMODE = true
	FL_NPC_IGNORE = true
	_spawn_test_logger = SpawnTestLogger.new()
	OS.add_logger(_spawn_test_logger)
	print("[test_npcs] checking %d NPC scenes/variants at %s..." % [_spawn_test_names.size(), _spawn_test_pos])
	_spawn_test_next()
	return true



func _spawn_test_find_position() -> Vector3:
	var player: = Player()
	var forward: = player.get_forward()
	forward.y = 0
	var ahead: = player.global_position + forward.normalized() * SPAWN_TEST_DISTANCE



	var space: = player.get_world_3d().direct_space_state
	for candidate in [ahead, player.global_position]:
		var query: = PhysicsRayQueryParameters3D.create(candidate + Vector3(0, 2, 0), candidate + Vector3(0, -10, 0), 1)
		query.exclude = [player.get_rid()]
		var hit: = space.intersect_ray(query)
		if hit:
			return hit.position + Vector3(0, 0.1, 0)
	push_warning("[test_npcs] no WORLD floor found near the player; spawning at %s" % ahead)
	return ahead

func _spawn_test_next() -> void :

	if World() == null:
		_spawn_test_finish(true)
		return
	if _spawn_test_idx >= _spawn_test_names.size():
		_spawn_test_finish()
		return
	var npc_name: = _spawn_test_names[_spawn_test_idx]
	_spawn_test_idx += 1
	_spawn_test_logger.take_errors()
	var ent: = instantiate_npc(npc_name)
	if ent == null:
		var problems: Array[String] = ["scene failed to load"]
		problems.append_array(_spawn_test_logger.take_errors())
		_spawn_test_report(npc_name, problems)
		_spawn_test_next.call_deferred()
		return


	if not ent is NPCBase:
		ent.free()
		_spawn_test_next.call_deferred()
		return
	add_npc_to_world(ent, _spawn_test_pos)
	timer_absolute(self, SPAWN_TEST_DURATION, func(): _spawn_test_check(npc_name, ent))

func _spawn_test_check(npc_name: String, ent: Node) -> void :
	var problems: Array[String] = []
	if not is_instance_valid(ent) or not ent.is_inside_tree():
		problems.append("removed itself after spawning")
	else:
		var pos: Vector3 = ent.global_position
		if not pos.is_finite():
			problems.append("non-finite position %s" % pos)
		elif pos.y < _spawn_test_pos.y - SPAWN_TEST_FALL_LIMIT:
			problems.append("fell %.1fm (through the floor?)" % (_spawn_test_pos.y - pos.y))
		if not ent.alive():
			problems.append("dead after spawning")
		ent.queue_free()
	problems.append_array(_spawn_test_logger.take_errors())
	_spawn_test_report(npc_name, problems)

	await get_tree().process_frame
	_spawn_test_next()

func _spawn_test_report(npc_name: String, problems: Array[String]) -> void :
	_spawn_test_tested += 1
	if problems.is_empty():
		print("[test_npcs] ok    %s" % npc_name)
		return
	print("[test_npcs] FAIL  %s" % npc_name)
	for problem in problems:
		print("[test_npcs]         - %s" % problem)
	_spawn_test_failures.append("%s: %s" % [npc_name, problems[0]])

func _spawn_test_finish(aborted: bool = false) -> void :
	OS.remove_logger(_spawn_test_logger)
	_spawn_test_logger = null
	FL_GODMODE = _spawn_test_prev_godmode
	FL_NPC_IGNORE = _spawn_test_prev_npc_ignore
	_spawn_test_running = false
	var summary: = "test_npcs %s: %d/%d enemies spawned cleanly." % [
		"aborted (scene changed mid-test)" if aborted else "finished", 
		_spawn_test_tested - _spawn_test_failures.size(), _spawn_test_tested, 
	]
	print("[test_npcs] " + summary)
	for failure in _spawn_test_failures:
		print("[test_npcs]   FAIL %s" % failure)
	if Player():
		var msg: Array[String] = [summary]
		if not _spawn_test_failures.is_empty():
			msg.append("Failed: " + ", ".join(PackedStringArray(_spawn_test_failures.map( func(f: String): return f.get_slice(":", 0)))))
		multiple_messages(msg)











var _chaos_test_running: bool = false
var _chaos_test_idx: int = 0
var _chaos_test_swaps: int = 0
var _chaos_test_failures: Array[String] = []
var _chaos_test_logger: SpawnTestLogger
var _chaos_test_prev_difficulty: G.Difficulty
var _chaos_test_prev_godmode: bool
var _chaos_test_prev_npc_ignore: bool


func start_chaos_test() -> bool:
	if _chaos_test_running or _spawn_test_running:
		print("[test_chaos] can't start: a test is already running.")
		return false
	_chaos_test_running = true
	_chaos_test_idx = 0
	_chaos_test_swaps = 0
	_chaos_test_failures.clear()
	_chaos_test_prev_difficulty = _difficulty
	_chaos_test_prev_godmode = FL_GODMODE
	_chaos_test_prev_npc_ignore = FL_NPC_IGNORE
	_difficulty = G.Difficulty.CHAOS

	FL_GODMODE = true
	FL_NPC_IGNORE = true
	_chaos_test_logger = SpawnTestLogger.new()
	OS.add_logger(_chaos_test_logger)
	_chaos_test_next()
	return true

func _chaos_test_next() -> void :
	if _chaos_test_idx >= TEST_GAME_SCENES.size():
		_chaos_test_finish()
		return
	var scene_path: String = TEST_GAME_SCENES[_chaos_test_idx]
	_chaos_test_idx += 1
	print("[test_chaos] (%d/%d): %s" % [_chaos_test_idx, TEST_GAME_SCENES.size(), scene_path])
	_chaos_test_logger.take_errors()


	_difficulty = G.Difficulty.CHAOS
	change_to_scene(scene_path, "", true)

	_test_wait_for_level(scene_path, func(): timer_absolute(self, TEST_GAME_DELAY, func(): _chaos_test_check(scene_path)))




const TEST_LOAD_TIMEOUT: float = 60.0
const TEST_LOAD_POLL: float = 0.5
func _test_wait_for_level(scene_path: String, then: Callable, time_left: float = TEST_LOAD_TIMEOUT) -> void :

	var world = World()
	if (is_instance_valid(world) and world is Scene and world.scene_file_path == scene_path) or time_left <= 0.0:
		then.call()
		return
	timer_absolute(self, TEST_LOAD_POLL, func(): _test_wait_for_level(scene_path, then, time_left - TEST_LOAD_POLL))

func _chaos_test_check(scene_path: String) -> void :
	var problems: Array[String] = []
	var world = World()
	if not is_instance_valid(world) or not world is Scene or world.scene_file_path != scene_path:
		problems.append("level didn't load")
	else:
		var swaps: Array[Dictionary] = world.chaos_swaps
		_chaos_test_swaps += swaps.size()
		for swap in swaps:
			var label: = "%s (%s -> %s)" % [swap.path, swap.from.get_file().get_basename(), swap.to.get_file().get_basename()]
			var replacement = swap.replacement
			if not is_instance_valid(replacement) or not replacement.is_inside_tree():
				problems.append(label + ": replacement removed itself")
				continue
			var pos: Vector3 = replacement.global_position
			if not pos.is_finite():
				problems.append(label + ": non-finite position %s" % pos)
			elif pos.y < swap.pos.y - SPAWN_TEST_FALL_LIMIT:
				problems.append(label + ": fell %.1fm (through the floor?)" % (swap.pos.y - pos.y))
			if swap.had_event_death and not is_instance_valid(replacement.event_death):
				problems.append(label + ": lost its event_death")
		if not swaps.is_empty():
			for node in world.find_children("*", "", true, false):
				for prop in node.get_property_list():

					if not (prop.usage & PROPERTY_USAGE_SCRIPT_VARIABLE and prop.usage & PROPERTY_USAGE_STORAGE):
						continue
					var value = node.get(prop.name)
					for ref in (value if value is Array else [value]):
						for swap in swaps:

							if is_same(ref, swap.original):
								problems.append("%s.%s still points at swapped-out %s" % [world.get_path_to(node), prop.name, swap.path])
		print("[test_chaos]   %d enemies swapped" % swaps.size())
	problems.append_array(_chaos_test_logger.take_errors())
	if problems.is_empty():
		print("[test_chaos] ok    %s" % scene_path)
	else:
		print("[test_chaos] FAIL  %s" % scene_path)
		for problem in problems:
			print("[test_chaos]         - %s" % problem)
		_chaos_test_failures.append("%s: %s" % [scene_path.get_file(), problems[0]])
	_chaos_test_next()

func _chaos_test_finish() -> void :
	OS.remove_logger(_chaos_test_logger)
	_chaos_test_logger = null
	_difficulty = _chaos_test_prev_difficulty
	FL_GODMODE = _chaos_test_prev_godmode
	FL_NPC_IGNORE = _chaos_test_prev_npc_ignore
	_chaos_test_running = false
	var summary: = "test_chaos finished: %d/%d levels clean, %d enemies swapped." % [
		TEST_GAME_SCENES.size() - _chaos_test_failures.size(), TEST_GAME_SCENES.size(), _chaos_test_swaps, 
	]
	print("[test_chaos] " + summary)
	for failure in _chaos_test_failures:
		print("[test_chaos]   FAIL %s" % failure)
	if Player():
		var msg: Array[String] = [summary]
		if not _chaos_test_failures.is_empty():
			msg.append("Failed: " + ", ".join(PackedStringArray(_chaos_test_failures.map( func(f: String): return f.get_slice(":", 0)))))
		multiple_messages(msg)









const GEHENNA_EXIT_TEST_SANITY: Array[int] = [10, 60]
const GEHENNA_EXIT_TEST_MAX_OFFSET: float = 1.5
var _gehenna_exit_test_running: bool = false
var _gehenna_exit_test_idx: int = 0
var _gehenna_exit_test_failures: Array[String] = []
var _gehenna_exit_test_scene: String
var _gehenna_exit_test_position: Vector3
var _gehenna_exit_test_eye_rotation_y: float
var _gehenna_exit_test_prev_sanity: int
var _gehenna_exit_test_prev_godmode: bool


func start_gehenna_exit_test() -> String:
	if _gehenna_exit_test_running or _chaos_test_running or _spawn_test_running:
		return "a test is already running."
	var world = World()
	if Player() == null or not is_instance_valid(world) or not world is Scene:
		return "needs a player in a level."
	if world.scene_file_path == FS.GEHENNA_SCENE_PATH or get_simple_filename(world) == "tutorial":
		return "run it from a regular level, not Gehenna or the tutorial."
	if FS.gehenna_pending_slot() >= 0:
		return "a save is marked for Gehenna (gehenna_mark clear to lift it)."
	_gehenna_exit_test_running = true
	_gehenna_exit_test_idx = 0
	_gehenna_exit_test_failures.clear()
	_gehenna_exit_test_scene = world.scene_file_path
	_gehenna_exit_test_position = Player().global_position
	_gehenna_exit_test_eye_rotation_y = Player().eye.global_rotation.y
	_gehenna_exit_test_prev_sanity = Player().get_sanity()
	_gehenna_exit_test_prev_godmode = FL_GODMODE
	FL_GODMODE = true
	_gehenna_exit_test_next()
	return ""

func _gehenna_exit_test_next() -> void :
	if _gehenna_exit_test_idx >= GEHENNA_EXIT_TEST_SANITY.size():
		_gehenna_exit_test_finish()
		return
	var start_sanity: int = GEHENNA_EXIT_TEST_SANITY[_gehenna_exit_test_idx]
	_gehenna_exit_test_idx += 1
	print("[test_gehenna_exit] (%d/%d): into Gehenna at sanity %d" % [_gehenna_exit_test_idx, GEHENNA_EXIT_TEST_SANITY.size(), start_sanity])

	Player().set_sanity(start_sanity)
	gehenna_return_scene_path = _gehenna_exit_test_scene
	gehenna_return_position = _gehenna_exit_test_position
	gehenna_return_eye_rotation_y = _gehenna_exit_test_eye_rotation_y
	change_to_scene(FS.GEHENNA_SCENE_PATH)
	_test_wait_for_level(FS.GEHENNA_SCENE_PATH, func():

		timer_absolute(self, 1.0, func(): _gehenna_exit_test_leave(start_sanity)))

func _gehenna_exit_test_leave(start_sanity: int) -> void :
	var world = World()
	if not is_instance_valid(world) or world.scene_file_path != FS.GEHENNA_SCENE_PATH:
		_gehenna_exit_test_failures.append("sanity %d: Gehenna didn't load" % start_sanity)
		_gehenna_exit_test_finish()
		return

	Player().set_sanity(start_sanity)
	world._exit_gehenna()
	_test_wait_for_level(_gehenna_exit_test_scene, func():
		timer_absolute(self, 0.5, func(): _gehenna_exit_test_check(start_sanity)))

func _gehenna_exit_test_check(start_sanity: int) -> void :
	var problems: Array[String] = []
	var world = World()
	if not is_instance_valid(world) or world.scene_file_path != _gehenna_exit_test_scene or Player() == null:
		problems.append("didn't come back to %s" % _gehenna_exit_test_scene)
	else:
		var sanity: = Player().get_sanity()
		if start_sanity < G.SANITY_GEHENNA_EXIT and sanity != G.SANITY_GEHENNA_EXIT:
			problems.append("came back at sanity %d, expected the lift to %d" % [sanity, G.SANITY_GEHENNA_EXIT])
		elif start_sanity >= G.SANITY_GEHENNA_EXIT and (sanity < start_sanity - 1 or sanity > start_sanity):
			problems.append("came back at sanity %d, expected it left at %d" % [sanity, start_sanity])
		var offset: = Player().global_position.distance_to(_gehenna_exit_test_position)
		if offset > GEHENNA_EXIT_TEST_MAX_OFFSET:
			problems.append("came back %.1fm from where it left" % offset)
		if gehenna_sanity_boost_pending:
			problems.append("sanity lift still pending after the level loaded")
	if problems.is_empty():
		print("[test_gehenna_exit] ok    sanity %d" % start_sanity)
	else:
		print("[test_gehenna_exit] FAIL  sanity %d" % start_sanity)
		for problem in problems:
			print("[test_gehenna_exit]         - %s" % problem)
			_gehenna_exit_test_failures.append("sanity %d: %s" % [start_sanity, problem])
	if problems.has("didn't come back to %s" % _gehenna_exit_test_scene):
		_gehenna_exit_test_finish()
		return
	_gehenna_exit_test_next()

func _gehenna_exit_test_finish() -> void :
	FL_GODMODE = _gehenna_exit_test_prev_godmode
	gehenna_sanity_boost_pending = false
	if Player():
		Player().set_sanity(_gehenna_exit_test_prev_sanity)
	_gehenna_exit_test_running = false
	var summary: = "test_gehenna_exit finished: %s." % ("passed" if _gehenna_exit_test_failures.is_empty() else "%d problem(s)" % _gehenna_exit_test_failures.size())
	print("[test_gehenna_exit] " + summary)
	for failure in _gehenna_exit_test_failures:
		print("[test_gehenna_exit]   FAIL %s" % failure)
	if Player():
		var msg: Array[String] = [summary]
		msg.append_array(_gehenna_exit_test_failures)
		multiple_messages(msg)

func get_sanity_threshold(value: int) -> int:
	if value <= G.SANITY_FULL_MADNESS_THRESHOLD:
		return G.SANITY_FULL_MADNESS_THRESHOLD
	elif value <= G.SANITY_MODERATE_MADNESS_THRESHOLD:
		return G.SANITY_MODERATE_MADNESS_THRESHOLD
	elif value <= G.SANITY_MILD_MADNESS_THRESHOLD:
		return G.SANITY_MILD_MADNESS_THRESHOLD
	else:
		return 100

func get_flashlight_energy_level_from_sanity(value: int) -> float:
	if value <= G.SANITY_FULL_MADNESS_THRESHOLD:
		return 0.75
	if value <= G.SANITY_MODERATE_MADNESS_THRESHOLD:
		return 0.85
	if value <= G.SANITY_MILD_MADNESS_THRESHOLD:
		return 1.0
	return 1.1

func spawn_splashwake(ground_type: Node) -> Node3D:
	if not ground_type:
		return
	if ground_type.ground_type == G.GroundType.WATER:
		return particle_splashwake.instantiate()
	elif ground_type.ground_type == G.GroundType.WATER_BLOOD:
		return particle_splashwake_blood.instantiate()
	return null

func should_spawn_splashwake(ground_type: Node):
	return ground_type and (ground_type.ground_type == G.GroundType.WATER or ground_type.ground_type == G.GroundType.WATER_BLOOD)

func capped_degrees(angle: float):
	var x = fmod(angle, 360.0)
	if x < 0:
		x += 360.0
	return x

func emit_event(target, signal_str: String) -> EventEmit:
	var e = EventEmit.new()
	e.target = target
	e.emit_string = signal_str
	e.persist = false
	return e



func can_damage_target(origin: Vector3, target: Node3D, space_state, distance: float = -1):

	var target_pos = target.global_position + Vector3.UP
	var dir = (target_pos - origin).normalized()
	var dist
	if distance > 0:
		dist = distance
	else:
		dist = origin.distance_to(target_pos)



	var result = Util.trace_line(
		origin, 
		dir, 
		space_state, 
		dist, 
		1
	)

	return not result.hit

func is_negative_status_effect(ailment: G.StatusEffect):
	match ailment:
		G.StatusEffect.BLEEDING, G.StatusEffect.POISONED, G.StatusEffect.DYSPNEA, G.StatusEffect.MUTILATED, G.StatusEffect.PARALYSIS, G.StatusEffect.NAUSEA, G.StatusEffect.BURNING, G.StatusEffect.PSYCHOSIS, G.StatusEffect.PARASITIC_INFECTION, G.StatusEffect.DEPRESSION, G.StatusEffect.MUTILATED:
			return true
	return false

func is_mental_status_effect(ailment: G.StatusEffect):
	match ailment:
		G.StatusEffect.PSYCHOSIS, G.StatusEffect.DEPRESSION:
			return true
	return false

func get_status_effect_name(ailment: G.StatusEffect) -> String:
	match ailment:
		G.StatusEffect.BLEEDING:
			return tr("KEYWORD_BLEEDING")
		G.StatusEffect.POISONED:
			return tr("KEYWORD_POISON")
		G.StatusEffect.ASPHYXIATION:
			return tr("KEYWORD_ASPHYXIATION")
		G.StatusEffect.PARALYSIS:
			return tr("KEYWORD_PARALYSIS")
		G.StatusEffect.SANITY_HAVEN:
			return tr("KEYWORD_SANITY_HAVEN")
		G.StatusEffect.DYSPNEA:
			return tr("KEYWORD_DYSPNEA")
		G.StatusEffect.NAUSEA:
			return tr("KEYWORD_NAUSEA")
		G.StatusEffect.BURNING:
			return tr("KEYWORD_BURNING")
		G.StatusEffect.PSYCHOSIS:
			return tr("KEYWORD_PSYCHOSIS")
		G.StatusEffect.DEPRESSION:
			return tr("KEYWORD_DEPRESSION")
		G.StatusEffect.PARASITIC_INFECTION:
			return tr("KEYWORD_PARASITIC_INFECTION")
		G.StatusEffect.SHOT_STIMULANT:
			return tr("KEYWORD_SHOT_STIMULANT")
		G.StatusEffect.SHOT_NOOTROPICS:
			return tr("KEYWORD_SHOT_NOOTROPICS")
		G.StatusEffect.MUSHROOM_SPOTTED:
			return tr("KEYWORD_MUSHROOM_SPOTTED")
		G.StatusEffect.MUTILATED:
			return tr("KEYWORD_MUTILATION")
	return ""

func has_visited_venue():
	var servant_data = FS.get_global_node_cache_data("venue1", G.venue_entrance_servant_path)
	var player = Player()
	return (is_instance_valid(player) and player.coop_asked_venue_doorman) or (servant_data is Dictionary and (int(servant_data.get("_talked_to_times", 0)) > 0 or bool(servant_data.get("_has_properly_talked_to_player", false))))

func has_visited_apartment_basement():
	return FS.world_state.has("apartment1_basement")

func has_defeated_abomination():
	var abomination_data = FS.get_global_node_cache_data("parking_lot3", "/root/World/abomination")
	return abomination_data and abomination_data["_npc_state"] == NPCBase.NPCState.DEAD

func has_defeated_vicar():
	var vicar_data = FS.get_global_node_cache_data("sulfur_pit2", G.vicar_path)
	return vicar_data and vicar_data["_npc_state"] == NPCBase.NPCState.DEAD

func has_defeated_surgeon():
	if is_instance_valid(Util.Player()) and Util.Player().has_item("flower_brooch"):
		return true
	var flower_brooch_data = FS.get_global_node_cache_data("slaughterhouse3", G.flower_brooch_path)
	return flower_brooch_data and flower_brooch_data["_has_placed_flower"]

func has_defeated_madness():
	if is_instance_valid(Util.Player()) and Util.Player().has_item("unsettling_seed"):
		return true
	var seed_data = FS.get_global_node_cache_data("lighthouse1", G.seed_path)
	return seed_data and seed_data["_seed_planted"]

func has_defeated_trio():
	if is_instance_valid(Util.Player()) and Util.Player().has_item("record_disc"):
		return true
	var gramophone_data = FS.get_global_node_cache_data("venue1_hotel2", G.gramophone_path)
	return gramophone_data and gramophone_data["_inserted_disc"]



func has_effigy_in_possession(item: String) -> bool:
	var p = Util.Player()
	return is_instance_valid(p) and (p._altar_effigy == item or p.has_item_anywhere(item))

func has_any_effigy_in_possession() -> bool:
	return has_effigy_in_possession("effigy_limbs")\
	or has_effigy_in_possession("effigy_toy")\
	or has_effigy_in_possession("effigy_embryo")



func has_obtained_effigy(item: String) -> bool:
	match item:
		"effigy_limbs":
			if has_defeated_surgeon():
				return true
		"effigy_toy":
			if has_defeated_trio():
				return true
		"effigy_embryo":
			if has_defeated_madness():
				return true
	return has_effigy_in_possession(item)


func has_completed_effigy_quests() -> bool:
	return has_obtained_effigy("effigy_limbs") and has_obtained_effigy("effigy_toy") and has_obtained_effigy("effigy_embryo")

func has_defeated_wrath():
	var wrath_data = FS.get_global_node_cache_data("abyss4", G.wrath_path)
	return wrath_data and wrath_data["_npc_state"] == NPCBase.NPCState.DEAD


func has_venue_sentenced() -> bool:
	var chapel_data = FS.get_global_node_cache_data("venue1_chapel", "/root/World/SequenceChapel")
	return chapel_data.get("_sentenced", false) == true



func is_prophecy_fulfilled(prophet_type: String) -> bool:
	match prophet_type:
		"limbs":
			var data = FS.get_global_node_cache_data("slaughterhouse3", G.flower_brooch_path)
			return data.get("_has_placed_flower", false) == true
		"toy":
			var data = FS.get_global_node_cache_data("venue1_hotel2", G.gramophone_path)
			return data.get("_inserted_disc", false) == true
		"embryo":
			var data = FS.get_global_node_cache_data("lighthouse1", G.seed_path)
			return data.get("_seed_planted", false) == true
	return false

func has_fulfilled_all_prophecies() -> bool:
	return is_prophecy_fulfilled("limbs") and is_prophecy_fulfilled("toy") and is_prophecy_fulfilled("embryo")


const PROPHECY_VISION_EXCLUDED_SCENE: String = "room"





func _has_any_heart_lock_unlocked() -> bool:
	for scene_name in FS.world_state.keys():
		if scene_name == PROPHECY_VISION_EXCLUDED_SCENE:
			continue
		var scene_state: Dictionary = FS.world_state[scene_name]
		if !scene_state.has("state"):
			continue
		for data in scene_state["state"]:
			if data.has("path") and str(data["path"]).contains("heart_lock") and data.get("locked", true) == false:
				return true
	return false




const HEART_LOCK_SCENES: Array[String] = ["room", "community_center1", "parking_lot2"]

func _is_heart_lock_unlocked_in_scene(scene_name: String) -> bool:


	if Util.is_valid(Util.World()) and get_simple_filename(Util.World()) == scene_name:
		for node in get_tree().get_nodes_in_group("HeartLock"):
			if !node._locked:
				return true
		return false
	if !FS.world_state.has(scene_name):
		return false
	var scene_state: Dictionary = FS.world_state[scene_name]
	if !scene_state.has("state"):
		return false
	for data in scene_state["state"]:
		if data.has("path") and str(data["path"]).contains("heart_lock") and data.get("locked", true) == false:
			return true
	return false

func has_unlocked_all_heart_locks() -> bool:
	for scene_name in HEART_LOCK_SCENES:
		if !_is_heart_lock_unlocked_in_scene(scene_name):
			return false
	return true






func maybe_show_prophecy_vision() -> void :
	var session = get_node_or_null("/root/MPSession")
	if session != null and session.is_online():
		load("res://scripts/coop/prophecy_vision_queue.gd").install(self).request()
		return
	if !Util.is_valid(Util.Player()):
		return
	if Util.Player()._prophecy_vision_shown:
		return
	if !Util.Player()._heart_lock_unlocked and !_has_any_heart_lock_unlocked():
		return
	Util.Player()._prophecy_vision_shown = true
	Util.Viewport().add_child(_prophecy_vision_scene.instantiate())

func has_given_red_elixir():
	var acolyte_data = FS.get_global_node_cache_data("sewer2", "/root/World/NPC/cultist")
	return acolyte_data and acolyte_data["_has_consumed_red_elixir"]

func has_finished_green_elixir_quest() -> bool:
	return _get_npc_flag("sewer1", "/root/World/NPCs/afflicted", "_is_unlocked")

func has_finished_red_elixir_quest() -> bool:
	return _get_npc_flag("sewer2", "/root/World/NPC/cultist", "_has_consumed_red_elixir")



func _get_npc_flag(scene_name: String, node_path: String, flag: String) -> bool:
	if is_valid(World()) and get_simple_filename(World()) == scene_name:
		var node: = get_node_or_null(node_path)
		return node != null and node.get(flag) == true
	return FS.get_global_node_cache_data(scene_name, node_path).get(flag, false) == true

func headless_die_delay(base_delay: float) -> float:
	if _player and _player.has_equipment("accessory_mantis_brooch"):
		return base_delay * 0.1
	return base_delay

func has_defeated_dark_beast():
	var dark_beast_data = FS.get_global_node_cache_data("highway1", G.dark_beast_path)
	return dark_beast_data and dark_beast_data["_npc_state"] == NPCBase.NPCState.DEAD
