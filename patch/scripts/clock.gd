extends Node3D

@export var minute: Node3D
@export var hour: Node3D
@export var target_minute: int
@export var target_hour: int
@export var event: Event
@onready var sound_loop = $ClockSound

var _minute_value: int = 0
var _hour_value: int = 6
var _disabled: bool = false
var _solved: bool = false

func interact(button_id: int):
	if _solved:
		return
	if button_id == 0:

		_minute_value = _minute_value + 1
		var tween = create_tween()
		tween.tween_property(minute, "rotation_degrees", Vector3(0, 0, -30 * _minute_value), 0.5)
		tween.tween_callback(
			func():
				_minute_value = _minute_value % 12
				minute.rotation_degrees = Vector3(fmod(minute.rotation_degrees.x, 360), fmod(minute.rotation_degrees.y, 360), fmod(minute.rotation_degrees.z, 360))
		)
	else:

		_hour_value = _hour_value + 1
		var tween = create_tween()
		tween.tween_property(hour, "rotation_degrees", Vector3(0, 0, -30 * _hour_value), 0.5)
		tween.tween_callback(
			func():
				_hour_value = _hour_value % 12
				hour.rotation_degrees = Vector3(fmod(hour.rotation_degrees.x, 360), fmod(hour.rotation_degrees.y, 360), fmod(hour.rotation_degrees.z, 360))
		)
	if _minute_value == target_minute and _hour_value == target_hour:
		if event:
			event.activate()
		if has_node("Interactable"):
			Util.disable(get_node("Interactable"))
		_solved = true
		_clock_solved_presentation()

func _clock_solved_presentation() -> void:
	if Util.Player().in_focus():
		Util.Player().unfocus()
		Util.simple_message(L10n.tr_prop("prop_clock_solved"))

func emit(input: String):
	if _disabled:
		return
	match input:
		"on":
			sound_loop.play()
		_:
			sound_loop.stop()

func set_emit_disabled(disabled: bool):
	_disabled = disabled
	if _disabled:
		sound_loop.stop()

func is_solved():
	return _solved
