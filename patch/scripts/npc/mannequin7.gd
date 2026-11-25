extends Node3D





const GROUP: StringName = &"mannequin7"
const HEAD_BONE: String = "head"

const LOS_MASK: int = 5

const SAMPLE_HEIGHTS: Array[float] = [0.1, 1.0, 1.9]

const SCREEN_MARGIN: float = 64.0

const HEAD_MAX_ANGLE_DEG: float = 75.0
const REPATH_INTERVAL: float = 0.25

const NAVMESH_CELL_HEIGHT_OFFSET: = Vector3(0, 0.19, 0)
const GEHENNA_SCENE_PATH: = "res://scenes/gehenna/gehenna1.tscn"

const DEATH_DELAY: float = 1.0

const RESPAWN_DELAY: float = 4.5
const CATCH_MAX_Y_DIFF: float = 1.5

const SPEED_RAMP_DURATION: float = 120.0
const SPEED_MAX_MULTIPLIER: float = 3.0
const SOUND_CRUSH: AudioStream = preload("res://sounds/npcs/writhe/crush.wav")

@export var max_range: float = 40.0
@export var move_speed: float = 4.0

@export var stop_distance: float = 1.0

@export var catch_distance: float = 1.3

@export var start_delay: float = 10.0

@onready var skeleton: Skeleton3D = find_child("Skeleton3D") as Skeleton3D
@onready var _head_bone: int = skeleton.find_bone(HEAD_BONE) if skeleton else -1

var _path: PackedVector3Array = []
var _path_index: int = 0
var _repath_timer: float = 0.0
var _caught: bool = false
var _inactive_timer: float = 0.0
var _active_time: float = 0.0
var _pause_timer: float = 0.0
var _held: bool = false
var _coop_death_completed := false

func _ready() -> void :
	add_to_group(GROUP)
	_inactive_timer = start_delay


func hold_movement() -> void :
	_held = true


func release_movement(grace: float) -> void :
	if not _held:
		return
	_held = false
	_inactive_timer = grace


func pause_movement(duration: float) -> void :
	_pause_timer = maxf(_pause_timer, duration)

func _physics_process(delta: float) -> void :
	if _caught:
		var session = get_node_or_null("/root/MPSession")
		var rescued = Util.Player()
		if _coop_death_completed and session != null and session.is_online() and is_instance_valid(rescued) and rescued.alive():
			_coop_death_completed = false
			_caught = false
			_inactive_timer = RESPAWN_DELAY
		return
	if _held:
		return
	if _inactive_timer > 0.0:
		_inactive_timer -= delta
		return
	_active_time += delta
	if _pause_timer > 0.0:
		_pause_timer -= delta
		return
	var player: = Util.Player()
	if not Util.is_valid(player) or not Util.is_valid(player.cam) or player._dead:
		return
	var cam: Camera3D = player.cam
	if global_position.distance_squared_to(cam.global_position) > max_range * max_range:
		return
	if _is_watched(cam):

		_repath_timer = 0.0
		return

	_chase(delta, player.global_position)
	_face(cam.global_position)
	_head_look_at(cam.global_position)
	if _can_catch(player, cam):
		_catch(player)

func _is_watched(cam: Camera3D) -> bool:
	var rect: = cam.get_viewport().get_visible_rect().grow(SCREEN_MARGIN)
	var space: = get_world_3d().direct_space_state
	for h in SAMPLE_HEIGHTS:
		var point: = global_position + Vector3.UP * h
		if cam.is_position_behind(point) or not rect.has_point(cam.unproject_position(point)):
			continue
		var query: = PhysicsRayQueryParameters3D.create(cam.global_position, point, LOS_MASK)
		if space.intersect_ray(query).is_empty():
			return true
	return false

func _chase(delta: float, player_pos: Vector3) -> void :
	var flat_offset: = Vector2(player_pos.x - global_position.x, player_pos.z - global_position.z)
	if flat_offset.length() <= stop_distance:
		return

	_repath_timer -= delta
	if _repath_timer <= 0.0:
		_repath_timer = REPATH_INTERVAL
		var map: = get_world_3d().get_navigation_map()
		if NavigationServer3D.map_get_iteration_id(map) == 0:
			return
		var target_on_mesh: = NavigationServer3D.map_get_closest_point(map, player_pos)
		_path = NavigationServer3D.map_get_path(map, global_position, target_on_mesh, true)
		_path_index = 1

	var speed_multiplier: = lerpf(1.0, SPEED_MAX_MULTIPLIER, minf(_active_time / SPEED_RAMP_DURATION, 1.0))
	var step: = move_speed * speed_multiplier * delta
	while step > 0.0 and _path_index < _path.size():
		var target: = _path[_path_index] - NAVMESH_CELL_HEIGHT_OFFSET
		var to_target: = target - global_position
		var dist: = to_target.length()
		if dist <= step:
			global_position = target
			step -= dist
			_path_index += 1
		else:
			global_position += to_target / dist * step
			step = 0.0

func _can_catch(player: Player, cam: Camera3D) -> bool:
	var to_self: = global_position - player.global_position
	if absf(to_self.y) > CATCH_MAX_Y_DIFF:
		return false
	to_self.y = 0.0
	if to_self.length() > catch_distance:
		return false

	var cam_forward: = - cam.global_transform.basis.z
	cam_forward.y = 0.0
	return cam_forward.dot(to_self) < 0.0

func _catch(player: Player) -> void :
	_caught = true

	player.freeze()
	player.set_trauma(1.0)
	Util.play_sound(SOUND_CRUSH)
	Util.timer(self, DEATH_DELAY, func():
		if not Util.is_valid(player):
			return


		player.set_trauma(0.0)
		await get_tree().process_frame
		if not Util.is_valid(player):
			return
		player.die()
		_coop_death_completed = true


		var session = get_node_or_null("/root/MPSession")
		if session == null or not session.is_online():
			Util.timer(self, RESPAWN_DELAY, func():
				Util.change_to_scene(GEHENNA_SCENE_PATH, "", true)
			)
		# Online death keeps the existing party rescue/checkpoint semantics.
		# This personal nightmare must not reload one member's shared world.
	)

func _face(target: Vector3) -> void :
	var flat: = Vector3(target.x, global_position.y, target.z)
	if global_position.distance_squared_to(flat) < 0.01:
		return

	look_at(flat, Vector3.UP, true)

func _head_look_at(target: Vector3) -> void :
	if _head_bone < 0:
		return
	var bone_pose: Transform3D = skeleton.global_transform * skeleton.get_bone_global_pose(_head_bone)
	var to_target: = (target - bone_pose.origin).normalized()
	if rad_to_deg(Util.get_forward(self).normalized().angle_to(to_target)) > HEAD_MAX_ANGLE_DEG:
		return
	var original_scale: = bone_pose.basis.get_scale()
	bone_pose = bone_pose.looking_at(target, Vector3.UP, true)
	bone_pose.basis = bone_pose.basis * Basis().scaled(original_scale)
	skeleton.set_bone_global_pose_override(_head_bone, skeleton.global_transform.affine_inverse() * bone_pose, 1.0, true)
