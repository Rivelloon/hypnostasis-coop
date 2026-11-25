extends Node3D

@export var altar_spawn: Array[Node3D]
@export var homunculus: Array[Node3D]
@export var sound_ambience: AudioStreamPlayer
@export var madness: Node3D
@export var statue_god: Node3D
@export var statue_god_fractured: Node3D
@export var seed: Node3D
var has_offering: Array[bool] = [false, false, false]

var sound_break: AudioStream = load("res://sounds/props/statue_god_break.ogg")
var sound_cry: AudioStream = load("res://sounds/props/statue_cry.ogg")

func _ready() -> void :
	for h in homunculus:
		h.hide()

func emit(s: String) -> void :
	match s:
		"altar1":
			try_place(0)
		"altar2":
			try_place(1)
		"altar3":
			try_place(2)


func try_place(spawn_pos: int):
	if has_offering[spawn_pos]:
		Util.simple_message(L10n.tr_prop("prop_offering_in_place"))
		return
	if Util.Player().has_item("homunculus1"):
		Util.Player().remove_item("homunculus1")
		homunculus[0].global_position = altar_spawn[spawn_pos].global_position
		homunculus[0].show()
		has_offering[spawn_pos] = true
		validate()
		return
	if Util.Player().has_item("homunculus2"):
		Util.Player().remove_item("homunculus2")
		homunculus[1].global_position = altar_spawn[spawn_pos].global_position
		homunculus[1].show()
		has_offering[spawn_pos] = true
		validate()
		return
	if Util.Player().has_item("homunculus3"):
		Util.Player().remove_item("homunculus3")
		homunculus[2].global_position = altar_spawn[spawn_pos].global_position
		homunculus[2].show()
		has_offering[spawn_pos] = true
		validate()
		return
	Util.simple_message(L10n.tr_prop("prop_offering_required"))

func validate():
	var has_all = has_offering[0] and has_offering[1] and has_offering[2]
	if has_all:
		sound_ambience.stop()
		FS.safe_free(madness)

		Util.on_major_boss_killed()
		var p = statue_god.global_position
		var sequence_context = _offering_sequence_context()
		Util.timer(self, 2, 
			func():
				Util.enable(seed)
				statue_god.hide()
				statue_god_fractured.destroy()
				Util.play_sound(sound_break, p, 0, 0)
				Util.timer(self, 2, 
					func():
						Util.play_sound(sound_cry, p, 0, 0)
						_offering_sequence_finished(sequence_context)
				)
				for h in homunculus:
					h.hide()
		)

func _offering_sequence_context() -> String:
	return ""

func _offering_sequence_finished(_context: String) -> void:
	pass
