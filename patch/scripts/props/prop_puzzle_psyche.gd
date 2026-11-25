extends Node3D

@export var reward: Node3D
@export var button_sun: Node3D
@export var button_fire: Node3D
@export var button_wind: Node3D
@export var button_water: Node3D
@export var button_earth: Node3D


const correct_order: Array[String] = ["sun", "fire", "wind", "water", "earth"]

var interaction_order: Array[String] = ["", "", "", "", ""]
var _solved: bool = false

var sound_solved: AudioStream = preload("res://sounds/props/drop.wav")
var sound_press: AudioStream = preload("res://sounds/buttons/combination_lock_press.ogg")

func _ready() -> void :
	add_to_group("Persist")

func scene_loaded() -> void :
	if _solved:
		Util.enable(reward)
	else:
		Util.disable(reward)

func emit(s: String) -> void :
	if _solved:
		Util.multiple_messages([L10n.tr_prop("prop_puzzle_psyche_inactive")])
		return
	match s:
		"water", "earth", "fire", "wind", "sun":
			press(s)

func press(element: String) -> void :
	Util.play_sound(sound_press, global_position)
	animate_button(get_button(element))
	interaction_order.pop_front()
	interaction_order.push_back(element)
	if interaction_order == correct_order:
		_solved = true
		Util.enable(reward)
		Util.play_sound(sound_solved, reward.global_position)
		author_puzzle_message("prop_puzzle_psyche_solved")
	elif not interaction_order.has(""):
		author_puzzle_message("prop_puzzle_psyche_wrong")
		for i in interaction_order.size():
			interaction_order[i] = ""

func get_button(element: String) -> Node3D:
	match element:
		"sun": return button_sun
		"fire": return button_fire
		"wind": return button_wind
		"water": return button_water
		"earth": return button_earth
	return null

func animate_button(button: Node3D) -> void :
	if button == null:
		return
	var start_position: = button.position
	var pressed_position: = start_position + button.transform.basis * Vector3(0, 0, -0.03)
	var tween: = create_tween()
	tween.tween_property(button, "position", pressed_position, 0.1)
	tween.tween_property(button, "position", start_position, 0.1)

var stateless = false
func save_vars(node_data):
	FS.save_to_dict(self, node_data, [
		"_solved", 
	])

func load_vars(node_data) -> void :
	FS.load_if_exists(self, node_data, [
		"_solved", 
	])

func author_puzzle_message(key: String) -> void:
	Util.multiple_messages([L10n.tr_prop(key)])
