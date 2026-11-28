

extends Event
class_name EventTransform

@export var target: Node3D
@export var transform_position: Vector3
@export var transform_rotation: Vector3
@export var transform_destination_node: Node3D
@export var duration: float

enum TransformMode{
	DISPLACEMENT, 
	REPLACE, 
}
@export var mode: TransformMode = TransformMode.DISPLACEMENT
@export var is_local: bool = true







var _pending_position: Vector3
var _pending_rotation: Vector3
var _has_pending: bool = false
var _tween: Tween
var _coop_end := Transform3D.IDENTITY
var _coop_loaded_pose := false

func custom_ready():
	if !persist:
		return

func custom_activate():
	if !target:
		return

	var end_position
	var end_rotation
	if transform_destination_node:
		end_position = transform_destination_node.global_position
		end_rotation = transform_destination_node.global_rotation
	elif mode == TransformMode.REPLACE:
		end_position = transform_position
		end_rotation = transform_rotation
	else:
		var base_position: Vector3
		var base_rotation: Vector3
		if _has_pending and _tween and _tween.is_valid():
			base_position = _pending_position
			base_rotation = _pending_rotation
		elif is_local:
			base_position = target.position
			base_rotation = target.rotation_degrees
		else:
			base_position = target.global_position
			base_rotation = target.global_rotation_degrees
		end_position = base_position + transform_position
		end_rotation = base_rotation + transform_rotation
		_pending_position = end_position
		_pending_rotation = end_rotation
		_has_pending = true

	if _coop_world_target():
		var rotation_radians: Vector3 = end_rotation if transform_destination_node else Vector3(deg_to_rad(end_rotation.x), deg_to_rad(end_rotation.y), deg_to_rad(end_rotation.z))
		var global_mode: bool = transform_destination_node != null or not is_local
		var basis_scale: Vector3 = target.global_basis.get_scale() if global_mode else target.basis.get_scale()
		_coop_end = Transform3D(Basis.from_euler(rotation_radians) * Basis.from_scale(basis_scale), end_position)
		if global_mode and target.get_parent() is Node3D:
			_coop_end = target.get_parent().global_transform.affine_inverse() * _coop_end
		target.set_meta("coop_transform_writer", self)
	if _tween and _tween.is_valid():
		_tween.kill()

	if duration <= 0:
		if transform_destination_node:
			target.global_position = end_position
			target.global_rotation = end_rotation
		else:
			if is_local:
				target.position = end_position
				target.rotation_degrees = end_rotation
			else:
				target.global_position = end_position
				target.global_rotation_degrees = end_rotation
	else:
		_tween = get_tree().create_tween()
		if transform_destination_node:
			_tween.tween_property(target, "global_position", end_position, duration)
			_tween.parallel().tween_property(target, "global_rotation", end_rotation, duration)
		else:
			if is_local:
				_tween.tween_property(target, "position", end_position, duration)
				_tween.parallel().tween_property(target, "rotation_degrees", end_rotation, duration)
			else:
				_tween.tween_property(target, "global_position", end_position, duration)
				_tween.parallel().tween_property(target, "global_rotation_degrees", end_rotation, duration)

# Persist the mechanism's pose, not merely its consumed trigger. Every event
# targeting the same prop writes the same latest pose; loading is idempotent
# and never replays callbacks, sounds, displacement or rewards.
func _coop_world_target() -> bool:
	var session = get_node_or_null("/root/MPSession")
	var p = Util.Player()
	return persist and session != null and session.is_online() and is_instance_valid(target) and target != p and (p == null or not p.is_ancestor_of(target)) and Util.World() != null and Util.World().is_ancestor_of(target)

func coop_transform_in_motion() -> bool:
	if not is_instance_valid(target) or not target.has_meta("coop_transform_writer"): return false
	var writer = target.get_meta("coop_transform_writer",null)
	return is_instance_valid(writer) and writer._tween != null and writer._tween.is_valid() and writer._tween.is_running()

func save_vars(data):
	super.save_vars(data)
	if not _coop_world_target() or not target.has_meta("coop_transform_writer"): return
	var pose: Transform3D = target.transform
	var writer = target.get_meta("coop_transform_writer")
	if is_instance_valid(writer) and writer._tween != null and writer._tween.is_valid() and writer._tween.is_running():
		pose = writer._coop_end
	data["coop_target_pose"] = [pose.basis.x.x,pose.basis.x.y,pose.basis.x.z,pose.basis.y.x,pose.basis.y.y,pose.basis.y.z,pose.basis.z.x,pose.basis.z.y,pose.basis.z.z,pose.origin.x,pose.origin.y,pose.origin.z]

func load_vars(data):
	super.load_vars(data)
	if not _coop_world_target(): return
	var network = Util.World().get_node_or_null("NetWorldState")
	# Live event flag replication must not cut short the authored tween.
	# Actual checkpoint load still restores the committed final pose.
	if network != null and network._applying and coop_transform_in_motion(): return
	var a = data.get("coop_target_pose", [])
	if not a is Array or a.size() != 12: return
	for value in a:
		if not (value is float or value is int) or not is_finite(float(value)): return
	if _tween != null and _tween.is_valid(): _tween.kill()
	_has_pending = false
	target.transform = Transform3D(Basis(Vector3(a[0],a[1],a[2]),Vector3(a[3],a[4],a[5]),Vector3(a[6],a[7],a[8])),Vector3(a[9],a[10],a[11]))
	target.set_meta("coop_transform_writer", self)
	_coop_loaded_pose = true

func scene_loaded():
	# Legacy tutorial checkpoints have a disabled one-shot but no door pose.
	# Repair only this verified prop, never infer arbitrary quest completion.
	if _coop_world_target() and not _coop_loaded_pose and Util.World().scene_file_path.ends_with("/tutorial.tscn") and str(Util.World().get_path_to(self)) == "TriggerAreaDoorOpen/EventTransform" and get_parent().get("_disabled") == true:
		target.rotation_degrees = transform_rotation
		target.set_meta("coop_transform_writer", self)
	super.scene_loaded()
