extends Scene

const DiscoBall = preload("res://scripts/props/prop_disco_ball_spin.gd")
const HEAD_SCENE: PackedScene = preload("res://entities/props_static/organic/fucked_up_head.tscn")

const HEAD_LOCAL_TRANSFORM: = Transform3D(Basis(Vector3(0, 0, 6), Vector3(0, 6, 0), Vector3(-6, 0, 0)), Vector3(2.3121238, -1.7827501, 0.027913094))

const UPPER_FLOOR_TOLERANCE: = 1.0
const DARK_ROOM_SCENE_PATH: = "res://scenes/abyss/dark_room.scn"

const DARK_ROOM_SPAWN_POSITION: = Vector3.ZERO
const EXIT_FADE_DURATION: = 1.0
const MAIN_MENU_SCENE_PATH: = "res://scenes/root.tscn"
const Mannequin7 = preload("res://scripts/npc/mannequin7.gd")
const TELEPORT_MANNEQUIN_PAUSE: = 0.5

const MANNEQUIN_DOOR_GRACE: = 7.0
const SOUND_HEAD_CORRECT: AudioStream = preload("res://sounds/props/doll_laugh.ogg")
const SOUND_HEAD_WRONG: AudioStream = preload("res://sounds/props/statue_cry.ogg")

@onready var _base: Node3D = $ViewportContainer / Viewport / NavigationRegion3D / World / gehenna1

var _unlit_lamps: Array[LightDynamic] = []

var _solved_count: = 0

var _color_order: Array[int] = []
var _exiting: = false

var _coop_state: Node

func _enter_tree() -> void:
	var session = get_node_or_null("/root/MPSession")
	if session != null and session.is_online():
		_coop_state = load("res://scripts/coop/gehenna_state.gd").new()
		_coop_state.name = "CoopGehennaState"
		add_child(_coop_state)

func _ready():
	super ()
	_setup_lamps()
	_setup_disco_order()
	_hold_mannequins_until_door_used()

	await get_tree().physics_frame
	if _coop_state != null:
		_coop_state.world_ready()
	else:
		_teleport_player_to_unlit_lamp()


func _hold_mannequins_until_door_used() -> void :
	get_tree().call_group(Mannequin7.GROUP, "hold_movement")
	for node in find_children("*", "", true, false):
		if node is DoorTransform:
			node.interacted.connect(_release_mannequins)

func _release_mannequins() -> void :
	get_tree().call_group(Mannequin7.GROUP, "release_movement", MANNEQUIN_DOOR_GRACE)


func _setup_disco_order() -> void :
	var rng: = RandomNumberGenerator.new()
	rng.seed = hash("gehenna_disco") ^ Util.Seed()
	_color_order.assign(range(DiscoBall.DISCO_COLORS.size()))
	for i in range(_color_order.size() - 1, 0, -1):
		var j: = rng.randi_range(0, i)
		var tmp: = _color_order[i]
		_color_order[i] = _color_order[j]
		_color_order[j] = tmp

	for node in _base.find_children("*", "", true, false):
		if node.get_script() == DiscoBall:
			node.set_color_sequence(_color_order)



func _setup_lamps() -> void :
	var name_regex: = RegEx.create_from_string("^[lr]\\d+$")
	var lamps: Array[LightDynamic] = []

	for node in _base.find_children("*", "", true, false):
		if node is LightDynamic and name_regex.search(node.name):
			lamps.append(node)


	var rng: = RandomNumberGenerator.new()
	rng.seed = hash("gehenna_lamps") ^ Util.Seed()
	for i in range(lamps.size() - 1, 0, -1):
		var j: = rng.randi_range(0, i)
		var tmp: = lamps[i]
		lamps[i] = lamps[j]
		lamps[j] = tmp

	for i in lamps.size():
		var lamp: = lamps[i]
		var spot: SpotLight3D = lamp.get_node("SpotLight3D")


		var bulb: MeshInstance3D = lamp.get_node("Cylinder_018")
		bulb.set_surface_override_material(0, bulb.mesh.surface_get_material(0).duplicate())
		var lit: = i < DiscoBall.DISCO_COLORS.size()
		if lit:
			var color: Color = DiscoBall.DISCO_COLORS[i]
			lamp.light.light_color = color
			spot.light_color = color
			bulb.get_active_material(0).emission = color
			_spawn_head(lamp, i)
		else:
			_unlit_lamps.append(lamp)
		spot.visible = lit
		lamp._is_on = lit

func _spawn_head(lamp: LightDynamic, color_index: int) -> void :
	var head: Node3D = HEAD_SCENE.instantiate()
	lamp.add_child(head)
	head.transform = HEAD_LOCAL_TRANSFORM
	for node in head.find_children("*", "", true, false):
		if node is TriggerInteract:
			if _coop_state != null: _coop_state.register_head(color_index, node)
			var event: = Event.new()
			event.persist = false
			event.set_callback(_on_head_interact.bind(color_index))
			node.add_child(event)
			node.auto_trigger_event = event

		if node is Trigger:
			node.remove_from_group("Persist")

func _on_head_interact(color_index: int) -> void :
	if _coop_state != null:
		_coop_state.request_head(color_index)
		return
	if _exiting:
		return



	if color_index != _color_order[_solved_count]:
		Util.play_sound(SOUND_HEAD_WRONG, Vector3(), 0.0, 10.0, 0.5)
		return
	Util.play_sound(SOUND_HEAD_CORRECT, Vector3(), 0.0, 10.0, 0.5)
	_solved_count += 1
	if _solved_count < DiscoBall.DISCO_COLORS.size():
		_teleport_player_to_unlit_lamp()
		return
	_exit_gehenna()

func _exit_gehenna() -> void :
	if _coop_state != null:
		_coop_state.request_return()
		return
	_exiting = true
	player.freeze()



	get_tree().call_group(Mannequin7.GROUP, "hold_movement")
	Util.screen_fade_in(false, EXIT_FADE_DURATION)
	Util.timer_absolute(self, EXIT_FADE_DURATION, func():

		var slot: int = FS.gehenna_pending_slot()
		if slot >= 0:



			if FS.LoadGame(slot, true) == "":
				Cursor.set_mode(Cursor.MODE_VISIBLE)
				Util.change_to_scene(MAIN_MENU_SCENE_PATH, "", true)
				return
			FS.clear_gehenna_pending()

			Util.gehenna_sanity_boost_pending = true
			return
		Util.gehenna_sanity_boost_pending = true
		if Util.gehenna_return_scene_path != "":
			Util.pending_spawn_position = Util.gehenna_return_position
			Util.pending_spawn_eye_rotation_y = Util.gehenna_return_eye_rotation_y
			Util.change_to_scene(Util.gehenna_return_scene_path)
		else:
			Util.pending_spawn_position = DARK_ROOM_SPAWN_POSITION
			Util.change_to_scene(DARK_ROOM_SCENE_PATH)
		Util.gehenna_return_scene_path = ""
	)

func _teleport_player_to_unlit_lamp() -> void :
	if _unlit_lamps.is_empty():
		return

	var top_y: = - INF
	for unlit in _unlit_lamps:
		top_y = maxf(top_y, unlit.global_position.y)
	var upper_lamps: = _unlit_lamps.filter( func(unlit: LightDynamic): return unlit.global_position.y > top_y - UPPER_FLOOR_TOLERANCE)
	var lamp: LightDynamic = Util.rand_element(upper_lamps)
	var spot: = lamp.global_transform * HEAD_LOCAL_TRANSFORM.origin

	var from: = Vector3(spot.x, lamp.global_position.y, spot.z)
	var query: = PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 10.0, 1)
	var hit: = _base.get_world_3d().direct_space_state.intersect_ray(query)
	player.velocity = Vector3.ZERO
	player.global_position = hit.position if hit else spot

	get_tree().call_group(Mannequin7.GROUP, "pause_movement", TELEPORT_MANNEQUIN_PAUSE)

	player.shapecast_interact.force_shapecast_update()
	player.shapecast_item.force_shapecast_update()
