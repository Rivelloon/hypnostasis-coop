extends Node3D

@export var decal_texture: CompressedTexture2D

@export var event: Event
@export var start_deg1: float
@export var start_deg2: float
@export var start_deg3: float
@export var spin_inner: Node3D
@export var spin_middle: Node3D
@export var spin_outer: Node3D


const SOLVE_TOLERANCE_DEG: float = 5.0

var _solved: bool = false
var _spin_sound_position: float = 0.0
var _spinning: bool = false

func _ready() -> void :
	add_to_group("Persist")
	spin_inner.rotation_degrees = Vector3(0, start_deg1, 0)
	spin_middle.rotation_degrees = Vector3(0, start_deg2, 0)
	spin_outer.rotation_degrees = Vector3(0, start_deg3, 0)
	spin_inner.get_node("Decal").texture_albedo = decal_texture
	spin_middle.get_node("Decal").texture_albedo = decal_texture
	spin_outer.get_node("Decal").texture_albedo = decal_texture

func emit(s: String) -> void :
	match s:
		"interact":
			if _solved:
				Util.simple_message(L10n.tr_prop("prop_contraption_activated"))
				return
			$EventFocus.activate()
		"rotated":
			if _solved:
				return
			_spinning = true
			if not $AudioStreamPlayer.playing:
				$AudioStreamPlayer.play(_spin_sound_position)


			if author_solution_matches():
				author_finish_solution(true, true)

func author_solution_matches() -> bool:
	var a1 = spin_inner.rotation.y
	var a2 = spin_middle.rotation.y
	var a3 = spin_outer.rotation.y
	var tol = deg_to_rad(SOLVE_TOLERANCE_DEG)
	return absf(angle_difference(a1,a2)) <= tol and absf(angle_difference(a2,a3)) <= tol and absf(angle_difference(a1,a3)) <= tol

func author_finish_solution(personal: bool, activate_world: bool) -> void:
	if personal: Util.simple_message(L10n.tr_prop("prop_contraption_you_activated"))
	if activate_world: event.activate()
	if personal: Util.Player().unfocus()
	var tween = create_tween()
	tween.tween_property(spin_inner, "rotation_degrees", Vector3.ZERO, 0.5)
	tween.tween_property(spin_middle, "rotation_degrees", Vector3.ZERO, 0.5)
	tween.tween_property(spin_outer, "rotation_degrees", Vector3.ZERO, 0.5)
	tween.finished.connect(author_solution_finished)
	_solved = true
	return

func author_solution_finished() -> void: pass

func save_vars(node_data):
	node_data["_solved"] = _solved

func load_vars(node_data):
	_solved = node_data["_solved"]
	if _solved:
		spin_inner.rotation_degrees = Vector3()
		spin_middle.rotation_degrees = Vector3()
		spin_outer.rotation_degrees = Vector3()
