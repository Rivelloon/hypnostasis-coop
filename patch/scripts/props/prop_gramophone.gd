extends Node3D

@export var global_bg: AudioStreamPlayer
@onready var audio_player: AudioStreamPlayer3D = $AudioStreamPlayer3D
var event_insert_disc: EventEmit
var sound_lullaby: AudioStream = load("res://sounds/ambience/lullaby_loop.ogg")
var _inserted_disc: bool = false

func _ready() -> void :
	add_to_group("Persist")
	event_insert_disc = EventEmit.new()
	event_insert_disc.target = self
	event_insert_disc.emit_string = "insert_disc"

func scene_loaded():
	if _inserted_disc:
		audio_player.stream = sound_lullaby
		audio_player.play()
		if global_bg:
			global_bg.stop()
		var world = Util.World()
		if world and world.has_method("disable_dolores_haunts"):
			world.disable_dolores_haunts()

func emit(s: String) -> void :
	match s:
		"play":
			pass
		"insert_disc":
			Util.Player().remove_item("record_disc")
			Util.multiple_messages([L10n.tr_prop("prop_gramophone_inserted_disc")])
			audio_player.stream = sound_lullaby
			_inserted_disc = true
			audio_player.play()
			if global_bg:
				global_bg.stop()


			var world = Util.World()
			if world and world.has_method("disable_dolores_haunts"):
				world.disable_dolores_haunts()
		"interact":
			if audio_player.playing or audio_player.stream != null:
				if Util.Player().has_item("record_disc"):
					Util.multiple_messages([L10n.tr_prop("prop_gramophone_stuck_0"), L10n.tr_prop("prop_gramophone_stuck_1")])
				else:
					Util.simple_message(L10n.tr_prop("prop_gramophone_playing_something"))
			else:
				if _inserted_disc:
					Util.multiple_messages([L10n.tr_prop("prop_gramophone_familiar_tune"), L10n.tr_prop("prop_gramophone_belonging")])
					return
				if Util.Player().has_item("record_disc"):
					Util.multiple_messages([L10n.tr_prop("prop_gramophone_insert_disc")], true, [event_insert_disc, null])
				else:
					Util.multiple_messages([L10n.tr_prop("prop_gramophone_empty_0"), L10n.tr_prop("prop_gramophone_empty_1")])

var stateless = false
func save_vars(node_data):
	FS.save_to_dict(self, node_data, [
		"_inserted_disc", 
	])

func load_vars(node_data) -> void :
	FS.load_if_exists(self, node_data, [
		"_inserted_disc", 
	])
