extends Node

@export var env: WorldEnvironment
@export var npc_group1: Node3D
@export var npc_group2: Node3D
@export var anim_player: AnimationPlayer
@export var player_spawn: Node3D
@export var wrath: Node3D
@export var wrath_dialogue: Node3D
@export var sorrow: Node3D
@export var fear: Node3D
@export var sound_sentence: AudioStreamPlayer
@export var sound_descent: AudioStreamPlayer

var _sound_applause: AudioStream = preload("res://sounds/ambience/applause.ogg")

var incense_data_path: String = "/root/World/ViewportContainer/Viewport/NavigationRegion3D/PuzzleIncense"
var fog_density_default: float = 0.01
var volumetric_fog_density_default: float = 0.05
var fog_density_trial: float = 0.1
var volumetric_fog_density_trial: float = 0.65
var _in_trial: bool = false
var _sentenced: bool = false

func _ready() -> void :
	add_to_group("Persist")
	check_npcs()

func scene_loaded():
	if _sentenced:
		Util.disable(npc_group1)
		Util.disable(npc_group2)
		for node in get_tree().get_nodes_in_group("light"):
			node.turn_off(true)
		env.environment.volumetric_fog_albedo = 0

func get_current_incense_count() -> int:
	var hotel1 = FS.get_global_node_cache_data("venue1_hotel", incense_data_path)
	var hotel2 = FS.get_global_node_cache_data("venue1_hotel2", incense_data_path)
	var library = FS.get_global_node_cache_data("venue1_library", incense_data_path)
	var hotel1_count: = 0
	var hotel2_count: = 0
	var library_count: = 0
	if hotel1 and !hotel1.is_empty():
		hotel1_count = hotel1["_ignited_incense_count"]
	if hotel2 and !hotel2.is_empty():
		hotel2_count = hotel2["_ignited_incense_count"]
	if library and !library.is_empty():
		library_count = library["_ignited_incense_count"]
	return hotel1_count + hotel2_count + library_count

func is_wrath_ready() -> bool:
	return get_current_incense_count() >= 8

func is_sorrow_ready() -> bool:
	var npc = FS.get_global_node_cache_data("venue1_lounge", "/root/World/NPCs/sorrow")
	return npc and npc["_agreed_to_leave"]

func is_fear_ready() -> bool:
	return is_wrath_ready()

func check_npcs():
	wrath.hide_weapon()
	if is_wrath_ready():
		wrath.show()
		Util.enable(wrath_dialogue)
	else:
		wrath.hide()
		Util.disable(wrath_dialogue)
	if is_sorrow_ready():
		Util.enable(sorrow)
	else:
		Util.disable(sorrow)
	if is_fear_ready():
		Util.enable(fear)
	else:
		Util.disable(fear)
	if _in_trial:
		Util.disable(npc_group1)
		Util.enable(npc_group2)
		env.environment.fog_density = fog_density_trial
		env.environment.volumetric_fog_density = volumetric_fog_density_trial
		env.environment.volumetric_fog_albedo = 0
		for node in get_tree().get_nodes_in_group("light"):
			node.turn_off(true)
		sound_sentence.play()
	else:
		Util.enable(npc_group1)
		Util.disable(npc_group2)
		env.environment.fog_density = fog_density_default
		env.environment.volumetric_fog_density = volumetric_fog_density_default

func is_ready_for_trial():
	return wrath.visible and sorrow.visible and fear.visible

func emit(s: String) -> void :
	match s:
		"begin_trial":
			var context = author_trial_context()
			Util.screen_fade_in()
			Util.timer(Util.Player(), 1.0, 
				func():
					Util.screen_fade_out()
					Util.Player().global_position = player_spawn.global_position
					check_npcs()
					author_trial_arrived(context)
			)
			_in_trial = true
		"begin_sentence":
			anim_player.play("descent")
			sound_descent.play()
			Util.play_sound(_sound_applause)
			_sentenced = true

var stateless = false
func save_vars(node_data):
	FS.save_to_dict(self, node_data, [
		"_sentenced", 
	])

func load_vars(node_data):
	FS.load_if_exists(self, node_data, [
		"_sentenced", 
	])

func has_sentenced():
	return

# Extension point after the original fade, one-second timer and original spawn.
func author_trial_context() -> Dictionary: return {}
func author_trial_arrived(_context: Dictionary) -> void: pass
