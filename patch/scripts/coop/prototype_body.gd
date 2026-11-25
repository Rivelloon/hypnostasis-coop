extends Node3D
## Resource-independent prototype avatar. Forward is +Z, matching the original
## RemotePlayer MODEL_YAW_OFFSET. This model has no gameplay collision or AI.

const HEAD_LAYER: int = 1 << 7
const BODY_LAYER: int = 1
const COAT_COLORS: Array[Color] = [
	Color(0.22, 0.31, 0.29), Color(0.32, 0.24, 0.19),
	Color(0.20, 0.26, 0.36), Color(0.34, 0.28, 0.15),
	Color(0.32, 0.20, 0.25), Color(0.27, 0.29, 0.32),
]

var _identity: int = 0
var _coat: StandardMaterial3D
var _pelvis: Node3D
var _upper: Node3D
var _head: Node3D
var _arms: Array[Node3D] = []
var _legs: Array[Node3D] = []
var _knees: Array[Node3D] = []
var _speed: float = 0.0
var _frozen: bool = false
var _airborne: bool = false
var _vertical_speed: float = 0.0
var _crouch: float = 0.0
var _pitch: float = 0.0
var _aiming: bool = false
var _throw_hold: bool = false
var _held_path: String = ""
var _phase: float = 0.0
var _action_left: float = 0.0

func _ready() -> void:
	_build_avatar()
	_apply_pose(0.0)

func pick_head(seed: int) -> String:
	# RemotePlayer calls this before adding the body to the scene tree.
	_identity = seed
	if _coat != null:
		_coat.albedo_color = COAT_COLORS[posmod(_identity, COAT_COLORS.size())]
	return "PrototypeSurvivor"

func _material(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.95
	return mat

func _pivot(parent: Node3D, node_name: String, at: Vector3) -> Node3D:
	var joint := Node3D.new()
	joint.name = node_name
	joint.position = at
	parent.add_child(joint)
	return joint

func _box(parent: Node3D, node_name: String, size: Vector3, at: Vector3, mat: Material, render_layer: int = BODY_LAYER) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.name = node_name
	var mesh := BoxMesh.new()
	mesh.size = size
	part.mesh = mesh
	part.material_override = mat
	part.position = at
	part.layers = render_layer
	parent.add_child(part)
	return part

func _build_avatar() -> void:
	_coat = _material(COAT_COLORS[posmod(_identity, COAT_COLORS.size())])
	var trousers := _material(Color(0.12, 0.13, 0.14))
	var shoes := _material(Color(0.065, 0.06, 0.055))
	var skin := _material(Color(0.50, 0.40, 0.31))
	var hair := _material(Color(0.11, 0.085, 0.065))
	var dark := _material(Color(0.065, 0.065, 0.065))
	_pelvis = _pivot(self, "Pelvis", Vector3(0, 1.02, 0))
	_box(_pelvis, "Hips", Vector3(0.39, 0.21, 0.24), Vector3(0, 0.025, 0), trousers)
	_upper = _pivot(_pelvis, "UpperBody", Vector3.ZERO)
	_box(_upper, "Coat", Vector3(0.48, 0.62, 0.28), Vector3(0, 0.39, 0), _coat)
	_box(_upper, "Collar", Vector3(0.25, 0.10, 0.31), Vector3(0, 0.70, 0), _coat)
	_box(_upper, "Shirt", Vector3(0.10, 0.45, 0.012), Vector3(0, 0.43, 0.148), trousers)
	_head = _pivot(_upper, "Head", Vector3(0, 0.93, 0))
	_box(_head, "Face", Vector3(0.28, 0.33, 0.26), Vector3.ZERO, skin, HEAD_LAYER)
	_box(_head, "Hair", Vector3(0.29, 0.085, 0.27), Vector3(0, 0.145, -0.005), hair, HEAD_LAYER)
	_box(_head, "Nose", Vector3(0.06, 0.08, 0.055), Vector3(0, -0.005, 0.15), skin, HEAD_LAYER)
	for side in [-1.0, 1.0]:
		_box(_head, "EyeLeft" if side < 0 else "EyeRight", Vector3(0.035, 0.025, 0.012), Vector3(side * 0.07, 0.055, 0.135), dark, HEAD_LAYER)
		var suffix: String = "Left" if side < 0 else "Right"
		var arm := _pivot(_upper, "Arm" + suffix, Vector3(side * 0.31, 0.64, 0))
		_box(arm, "Sleeve", Vector3(0.15, 0.48, 0.17), Vector3(0, -0.23, 0), _coat)
		_box(arm, "Hand", Vector3(0.14, 0.17, 0.14), Vector3(0, -0.53, 0), skin, HEAD_LAYER)
		_arms.append(arm)
		var leg := _pivot(_pelvis, "Leg" + suffix, Vector3(side * 0.12, -0.02, 0))
		_box(leg, "Thigh", Vector3(0.19, 0.47, 0.21), Vector3(0, -0.235, 0), trousers)
		var knee := _pivot(leg, "Knee", Vector3(0, -0.47, 0))
		_box(knee, "Shin", Vector3(0.17, 0.44, 0.18), Vector3(0, -0.22, 0), trousers)
		_box(knee, "Shoe", Vector3(0.20, 0.10, 0.32), Vector3(0, -0.47, 0.06), shoes)
		_legs.append(leg)
		_knees.append(knee)

func get_weapon_grip(_path: String) -> Node3D:
	# Use RemotePlayer's camera-relative holder, which already handles stock
	# weapon meshes, muzzle flashes and lights without imported skeletons.
	return null

func set_held(path: String) -> void:
	_held_path = path

func set_aiming(aiming: bool) -> void:
	_aiming = aiming

func set_throw_hold(holding: bool) -> void:
	_throw_hold = holding

func play_action() -> void:
	if not _frozen:
		_action_left = 0.4

func set_motion(speed: float, frozen: bool = false) -> void:
	_speed = clampf(speed, 0.0, 15.0)
	_frozen = frozen
	if _frozen:
		_action_left = 0.0

func set_look_pitch(pitch: float) -> void:
	_pitch = clampf(pitch, -1.3, 1.3)

func set_air(airborne: bool, vertical_speed: float) -> void:
	_airborne = airborne
	_vertical_speed = vertical_speed

func has_crouch() -> bool:
	return true

func set_crouch(amount: float) -> void:
	_crouch = 0.0 if _frozen else clampf(amount, 0.0, 1.0)

func _process(delta: float) -> void:
	if _pelvis != null:
		_apply_pose(delta)

func _apply_pose(delta: float) -> void:
	var moving: float = clampf(_speed / 3.5, 0.0, 1.0) if not _frozen and not _airborne else 0.0
	_phase += delta * clampf(_speed * 2.4, 0.0, 15.0)
	_action_left = maxf(0.0, _action_left - delta)
	var stride: float = sin(_phase) * 0.48 * moving * (1.0 - _crouch * 0.7)
	var squat: float = _crouch * 1.18
	_pelvis.position.y = lerpf(1.02, 0.39, _crouch) + absf(sin(_phase * 2.0)) * 0.025 * moving
	_upper.scale.y = lerpf(1.0, 0.70, _crouch)
	_upper.rotation.x = 0.0
	_head.rotation.x = -_pitch * 0.6 if not _frozen else 0.0
	var raised: float = -1.2 if _held_path != "" else 0.0
	if _aiming:
		raised = -1.4
	if _throw_hold:
		raised = -2.35
	var action: float = sin((1.0 - _action_left / 0.4) * PI) if _action_left > 0.0 else 0.0
	for i in 2:
		var sign_value: float = 1.0 if i == 0 else -1.0
		_legs[i].rotation.x = stride * sign_value - squat
		_knees[i].rotation.x = squat * 2.0
		if _airborne and not _frozen:
			_legs[i].rotation.x -= 0.3 if _vertical_speed > 0.0 else 0.1
			_knees[i].rotation.x += 0.45
		_arms[i].rotation.x = (raised - action * 0.6) if _held_path != "" else -stride * sign_value * 0.6
		if _frozen:
			_legs[i].rotation.x = 0.0
			_knees[i].rotation.x = 0.0
			_arms[i].rotation.x = 0.0
