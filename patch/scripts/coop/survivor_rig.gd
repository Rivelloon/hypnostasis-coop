extends Node3D
## Pure visual adapter. Never instantiate NPC entity scenes, scripts or hitboxes.
const HEAD_LAYER: int = 1 << 7
const BODY_LAYER: int = 1
const BODY_PATH := "res://.godot/imported/masked_butcher.glb-53fd4a8f3f3cf68608ec1c69ab275e9c.scn"
const DONOR_PATH := "res://.godot/imported/masked.glb-6d21d7d0e85853a98470db4802527aba.scn"
const FALLBACK = preload("res://scripts/coop/prototype_body.gd")
const VISUAL_SCALE := 1.06
const PICKUP_BASIS := Basis(Vector3(0,0,-1), Vector3(1,0,0), Vector3(0,-1,0))
const REVERSE_PICKUP_BASIS := Basis(Vector3(0,0,1), Vector3(-1,0,0), Vector3(0,-1,0))
var _identity := 0
var _actor: Node3D
var _skeleton: Skeleton3D
var _animation: AnimationPlayer
var _fallback: Node3D
var _grip: Node3D
var _muzzle: Node3D
var _speed := 0.0
var _dead := false
var _crouch := 0.0
var _pitch := 0.0
var _aiming := false
var _throw_hold := false
var _airborne := false
var _vertical_speed := 0.0
var _phase := 0.0
var _gait_speed := 0.0
var _action_left := 0.0
var _held := ""
var _kind := "none"
var _rest: Array[Transform3D] = []
var _reloading := false
var _reload_phase := 0.0
var _hurt := false
var _shot_left := 0.0
var _bone_indices: Dictionary = {}

func _ready() -> void:
	if not _build():
		_fallback = FALLBACK.new()
		_fallback.pick_head(_identity)
		add_child(_fallback)
		return
	_apply_pose(0.0)

func pick_head(id: int) -> String:
	_identity = id
	return "NeutralSuit"

func _build() -> bool:
	if "--coop-prototype-body" in OS.get_cmdline_user_args(): return false
	var body := load(BODY_PATH) as PackedScene
	var donor_resource := load(DONOR_PATH) as PackedScene
	if body == null or donor_resource == null: return false
	_actor = body.instantiate()
	add_child(_actor)
	_actor.scale = Vector3.ONE * VISUAL_SCALE
	_skeleton = _actor.get_node_or_null("male/Skeleton3D") as Skeleton3D
	if _skeleton == null:
		_actor.queue_free()
		return false
	var donor := donor_resource.instantiate()
	var head := donor.get_node("male/Skeleton3D/head_normal").duplicate() as MeshInstance3D
	var old_head := _skeleton.get_node("head2")
	_skeleton.remove_child(old_head)
	old_head.free()
	_skeleton.add_child(head)
	head.layers = HEAD_LAYER
	_skeleton.get_node("torso_butler").layers = BODY_LAYER
	for i in _skeleton.get_bone_count():
		_rest.append(_skeleton.get_bone_global_rest(i))
		_bone_indices[_skeleton.get_bone_name(i)] = i
	_animation = AnimationPlayer.new()
	_actor.add_child(_animation)
	var source: AnimationPlayer = donor.find_children("*","AnimationPlayer",true,false)[0]
	var library := AnimationLibrary.new()
	for clip_name in ["idle_weapon","idle1","walk_weapon"]:
		var clip := source.get_animation(clip_name).duplicate(true) as Animation
		# Admit only skeleton transforms. Source events/audio cannot become gameplay.
		for track in range(clip.get_track_count()-1,-1,-1):
			if clip.track_get_type(track) not in [Animation.TYPE_POSITION_3D,Animation.TYPE_ROTATION_3D,Animation.TYPE_SCALE_3D]:
				clip.remove_track(track)
		clip.loop_mode = Animation.LOOP_LINEAR
		library.add_animation(clip_name,clip)
	_animation.add_animation_library("",library)
	_animation.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	donor.free()
	_grip = Node3D.new()
	_grip.name = "RightHandGrip"
	add_child(_grip)
	_muzzle = Node3D.new()
	_muzzle.name = "Muzzle"
	_grip.add_child(_muzzle)
	return true

func get_weapon_grip(path: String) -> Node3D:
	if _fallback != null:
		return _fallback.get_weapon_grip(path)
	return _grip
func set_held(path: String) -> void:
	_held = path
	var key := path.get_file().get_basename()
	_kind = "none" if path.is_empty() else "pistol"
	if key in ["w_pump_shotgun","w_hunting_shotgun","w_lar","w_smg","w_sniper_rifle"]: _kind = "long"
	if key in ["w_knife","w_fireaxe","w_mallet","w_pipe"]: _kind = "melee"
	if path.contains("/items/"): _kind = "throwable"
	if _fallback: _fallback.set_held(path)
func set_aiming(value: bool) -> void:
	_aiming = value
	if _fallback: _fallback.set_aiming(value)
func set_throw_hold(value: bool) -> void:
	_throw_hold = value
	if _fallback: _fallback.set_throw_hold(value)
func set_reloading(value: bool) -> void:
	if value != _reloading: _reload_phase = 0.0
	_reloading = value
func set_hurt(value: bool) -> void:
	_hurt = value
func play_shot() -> void:
	if not _dead: _shot_left = 0.12
func play_action() -> void:
	if not _dead: _action_left = 0.45
	if _fallback: _fallback.play_action()
func set_dead(value: bool) -> void:
	_dead = value
	if _fallback:
		_fallback.rotation.x = -PI/2 if value else 0.0
		_fallback.position.y = 0.18 if value else 0.0
func set_motion(speed: float,frozen: bool=false) -> void:
	_speed = clampf(speed,0.0,15.0)
	set_dead(frozen)
	if _fallback: _fallback.set_motion(speed,frozen)
func set_look_pitch(value: float) -> void:
	_pitch = clampf(value,-1.2,1.2)
	if _fallback: _fallback.set_look_pitch(value)
func set_air(airborne: bool,vertical_speed: float) -> void:
	_airborne = airborne
	_vertical_speed = vertical_speed
	if _fallback: _fallback.set_air(airborne,vertical_speed)
func has_crouch() -> bool: return true
func set_crouch(value: float) -> void:
	_crouch = clampf(value,0.0,1.0)
	if _fallback: _fallback.set_crouch(value)
func _process(delta: float) -> void:
	if _skeleton: _apply_pose(delta)

func camera_overlaps_visual_body(world_point: Vector3, margin: float) -> bool:
	# A small render-only trunk/head envelope follows the actual displayed pose,
	# including crouch/death. It is never used as a hitbox or movement collider.
	if _fallback != null:
		for mesh in _fallback.find_children("*", "MeshInstance3D", true, false):
			if str(mesh.name) not in ["Hips", "Coat", "Collar", "Face", "Hair", "Nose"]: continue
			var scale_value: Vector3 = mesh.global_basis.get_scale().abs()
			var local_margin := margin / maxf(0.001, minf(scale_value.x, minf(scale_value.y, scale_value.z)))
			if mesh.get_aabb().grow(local_margin).has_point(mesh.to_local(world_point)): return true
		return false
	if _skeleton == null: return false
	_skeleton.force_update_all_bone_transforms()
	var points: Array[Vector3] = []
	for bone_name in ["spine1", "neck", "top"]:
		var index := _bone(bone_name)
		if index < 0: return false
		points.append(_skeleton.to_global(_skeleton.get_bone_global_pose(index).origin))
	# Smaller than the original .4m actor capsule. Arms/legs do not trigger this
	# protection: normal close gestures must not make the whole teammate vanish.
	var radius := 0.30 + margin
	for i in range(points.size() - 1):
		var segment := points[i + 1] - points[i]
		var along := clampf((world_point - points[i]).dot(segment) / maxf(segment.length_squared(), 0.000001), 0.0, 1.0)
		if world_point.distance_squared_to(points[i] + segment * along) <= radius * radius: return true
	return false

func _bone(name_value: String) -> int: return int(_bone_indices.get(name_value, -1))
func _global_bone(name_value: String) -> Transform3D:
	_skeleton.force_update_all_bone_transforms()
	return _skeleton.get_bone_global_pose(_bone(name_value))
func _point(name_value: String) -> Vector3:
	return to_local(_skeleton.to_global(_global_bone(name_value).origin))
func _set_global_bone(name_value: String, pose: Transform3D) -> void:
	var index := _bone(name_value)
	var parent := _skeleton.get_bone_parent(index)
	var local_pose := pose
	if parent >= 0: local_pose = _skeleton.get_bone_global_pose(parent).affine_inverse() * pose
	_skeleton.set_bone_pose_position(index,local_pose.origin)
	_skeleton.set_bone_pose_rotation(index,local_pose.basis.orthonormalized().get_rotation_quaternion())
	_skeleton.set_bone_pose_scale(index,local_pose.basis.get_scale())
	_skeleton.force_update_all_bone_transforms()
func _rotate_local(name_value: String, axis: Vector3, angle: float) -> void:
	var i := _bone(name_value)
	_skeleton.set_bone_pose_rotation(i,_skeleton.get_bone_pose_rotation(i)*Quaternion(axis,angle))
	_skeleton.force_update_all_bone_transforms()
func _aim_bone(name_value: String, child_name: String, toward: Vector3) -> void:
	var p := _global_bone(name_value)
	var child := _global_bone(child_name).origin
	var target := _skeleton.to_local(to_global(toward))
	var before := (child-p.origin).normalized()
	var after := (target-p.origin).normalized()
	if before.length_squared() < 0.5 or after.length_squared() < 0.5: return
	p.basis = Basis(Quaternion(before,after))*p.basis
	_set_global_bone(name_value,p)
func _solve_limb(upper: String,lower: String,end: String,target: Vector3,pole: Vector3) -> void:
	var a := _point(upper)
	var b := _point(lower)
	var c := _point(end)
	var l1 := a.distance_to(b)
	var l2 := b.distance_to(c)
	var v := target-a
	var distance := clampf(v.length(),absf(l1-l2)+0.001,l1+l2-0.002)
	var direction := v.normalized()
	var bend := (pole-a)-direction*((pole-a).dot(direction))
	if bend.length_squared()<0.000001: bend = direction.cross(Vector3.RIGHT)
	bend = bend.normalized()
	var along := (l1*l1+distance*distance-l2*l2)/(2.0*distance)
	var joint := a+direction*along+bend*sqrt(maxf(0.0,l1*l1-along*along))
	_aim_bone(upper,lower,joint)
	_aim_bone(lower,end,a+direction*distance)

func _apply_pose(delta: float) -> void:
	_action_left = maxf(0.0,_action_left-delta)
	_shot_left = maxf(0.0, _shot_left-delta)
	if _reloading: _reload_phase += delta
	_gait_speed = lerpf(_gait_speed, _speed, 1.0 - exp(-10.0 * delta))
	_phase += delta*minf(_gait_speed,6.0)/(0.5 if _crouch>0.1 else 1.6)
	_skeleton.reset_bone_poses()
	var threshold := 0.12 if _animation.current_animation == "walk_weapon" else 0.28
	var moving := _gait_speed > threshold and not _airborne and not _dead
	var clip := "walk_weapon" if moving and _crouch<0.1 else "idle_weapon"
	if _animation.current_animation != clip:
		_animation.play(clip, 0.15)
	var pace := clampf(_gait_speed * _animation.current_animation_length / 1.6, 0.2, 3.5) if clip == "walk_weapon" else 1.0
	_animation.advance(delta * pace)
	var root_pose := _global_bone("spine1")
	if _dead:
		# Start from the neutral standing skeleton, lay the pelvis on the floor,
		# then articulate limbs. No sitting-death clip or avatar-root rotation.
		root_pose.origin = _skeleton.to_local(to_global(Vector3(0,0.17,0)))
		root_pose.basis = Basis(Vector3.RIGHT,-PI/2)*_rest[0].basis
		_set_global_bone("spine1",root_pose)
		_rotate_local("shin.L",Vector3.RIGHT,0.25)
		_rotate_local("head",Vector3.UP,0.25)
		_solve_limb("upper_arm.L","forearm.L","hand.L",Vector3(0.42,0.13,-0.36),Vector3(0.60,0.18,-0.60))
		_solve_limb("upper_arm.R","forearm.R","hand.R",Vector3(-0.36,0.13,0.02),Vector3(-0.63,0.18,-0.20))
		_carry_helpers()
		return
	if _crouch>0.001:
		root_pose.origin.y -= 0.63*_crouch/(_skeleton.global_basis.get_scale().y/global_basis.get_scale().y)
		root_pose.basis = Basis(Vector3.RIGHT,0.35*_crouch)*root_pose.basis
		_set_global_bone("spine1",root_pose)
		_rotate_local("spine2",Vector3.RIGHT,0.40*_crouch)
		_rotate_local("spine3",Vector3.RIGHT,0.25*_crouch)
		_rotate_local("spine4",Vector3.RIGHT,0.10*_crouch)
		for side in ["L","R"]:
			var sign_value := 1.0 if side=="L" else -1.0
			var step := sin(_phase*TAU)*sign_value if moving else 0.0
			_solve_limb("thigh."+side,"shin."+side,"ankle."+side,Vector3(sign_value*0.13,0.105+maxf(step,0.0)*0.04,0.02+step*0.12),Vector3(sign_value*0.20,0.40,0.65))
			var ankle := _global_bone("ankle."+side)
			ankle.basis = _rest[_bone("ankle."+side)].basis
			_set_global_bone("ankle."+side,ankle)
	_rotate_local("head",Vector3.RIGHT,-_pitch*0.65-_crouch*0.45)
	if _hurt: _rotate_local("spine3",Vector3.RIGHT,0.12)
	if _kind != "none": _pose_arms()
	_carry_helpers()

func _carry_helpers() -> void:
	var pairs := {"handIK.L":"hand.L","handIK.R":"hand.R","elbowIK.L":"forearm.L","elbowIK.R":"forearm.R","heelIK.L":"ankle.L","heelIK.R":"ankle.R","kneelIK.L":"shin.L","kneeIK.R":"shin.R"}
	for helper in pairs:
		var i := _bone(helper)
		var carried := _global_bone(pairs[helper])*_rest[_bone(pairs[helper])].affine_inverse()*_rest[i]
		_set_global_bone(helper,carried)

func _pose_arms() -> void:
	var aim_pitch := Basis(Vector3.RIGHT,-_pitch)
	var right := Vector3(-0.17,1.45,0.38)
	var left := Vector3(0.02,1.43,0.43)
	if _aiming:
		right = Vector3(-0.12,1.65,0.44)
		left = Vector3(-0.035,1.52,0.45)
	if _kind=="long":
		right.z -= 0.10
		left = Vector3(-0.10,right.y-0.06,0.66)
		if _held.ends_with("w_smg.tscn"):
			left = Vector3(-0.05,right.y-0.10,0.43)
	if _kind=="melee":
		right = Vector3(-0.27,1.17,0.37)
		left = Vector3(0.35,1.12,0.16)
		var swing := sin((1.0-_action_left/0.45)*PI) if _action_left>0 else 0.0
		right += Vector3(0.40*swing,0.30*swing,0.20*swing)
	if _throw_hold:
		right = Vector3(-0.27,1.9,-0.10)
	elif _kind == "throwable" and _action_left > 0.0:
		var throw_phase := 1.0 - _action_left / 0.45
		right = Vector3(-0.27, 1.9, -0.10).lerp(Vector3(-0.12, 1.55, 0.72), sin(throw_phase * PI * 0.5))
	if _reloading and _kind in ["pistol", "long"]:
		right = Vector3(-0.18,1.30,0.30)
		left = Vector3(-0.05,1.10 + sin(_reload_phase * 5.0) * 0.08,0.25)
	elif _shot_left > 0.0 and _kind in ["pistol", "long"]:
		right.z -= 0.055 * _shot_left / 0.12
		left.z -= 0.055 * _shot_left / 0.12
	var lower := Vector3(0,-0.80*_crouch,0.20*_crouch)
	var anchor := Vector3(0,1.5,0)
	if _kind in ["pistol","long"]:
		right = anchor+aim_pitch*(right-anchor)
		left = anchor+aim_pitch*(left-anchor)
	right += lower
	left += lower
	_solve_limb("upper_arm.R","forearm.R","hand.R",right,Vector3(-0.65,0.8-_crouch*0.45,0.15))
	_solve_limb("upper_arm.L","forearm.L","hand.L",left,Vector3(0.55,0.85-_crouch*0.45,0.22))
	for side in ["R","L"]:
		var hand := _global_bone("hand."+side)
		var palm := Basis.IDENTITY if side=="L" and _kind in ["pistol","long"] else Basis(Vector3(-1,0,0),Vector3(0,-1,0),Vector3(0,0,1))
		hand.basis = _skeleton.global_basis.orthonormalized().inverse()*global_basis.orthonormalized()*aim_pitch*palm
		_set_global_bone("hand."+side,hand)
		for finger in ["index","middle","ring","pinky"]:
			for segment in ["01","02","03"]:
				_rotate_local(finger+"."+segment+"."+side,Vector3.RIGHT,0.5 if finger=="index" else 0.9)
	var hand_point := _point("hand.R")
	var basis := PICKUP_BASIS
	var offset := Vector3(-0.018,-0.035,0.06)
	var key := _held.get_file().get_basename()
	var muzzle := Vector3(-0.126,0.018,-0.075)
	match key:
		"w_deagle", "w_revolver":
			basis = REVERSE_PICKUP_BASIS
			offset = Vector3(0.0,-0.025,0.07)
			muzzle = Vector3(0.16,0.0,-0.06)
		"w_pump_shotgun", "w_lar", "w_hunting_shotgun":
			basis = REVERSE_PICKUP_BASIS
			offset = Vector3(0.0,-0.015,0.25)
			muzzle = Vector3(0.55,0.0,-0.06)
		"w_sniper_rifle":
			basis = REVERSE_PICKUP_BASIS
			offset = Vector3(0.0,-0.015,0.40)
			muzzle = Vector3(0.75,0.0,-0.06)
		"w_smg":
			offset = Vector3(0.0,-0.015,-0.03)
			muzzle = Vector3(-0.28,0.0,-0.07)
		"w_knife": offset = Vector3(0.0,-0.02,0.16)
	_grip.transform = Transform3D(aim_pitch*basis,hand_point+aim_pitch*offset)
	_muzzle.position = muzzle
