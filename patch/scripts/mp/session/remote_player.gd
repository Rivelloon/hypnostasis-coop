extends Node3D


const BODY_SCENE: = "res://scenes/mp/player/mp_player_body.tscn"
const MPPlayerBody: = preload("res://scripts/mp/session/mp_player_body.gd")

const MODEL_YAW_OFFSET: = PI

const STAND_EYE_HEIGHT: = 1.955
const TARGET_HEAD_HEIGHT: = 2.04

const CROUCH_EYE_DROP: = 1.2
const LERP_RATE: = 15.0

var peer_id: int = 0
var senses: = Vector3(1, 0, 0)


var eye_position: = Vector3.ZERO
var velocity: = Vector3.ZERO
var airborne: = false
var _last_state_feet: = Vector3.ZERO
var _last_state_ms: = -1

var _model: Node3D
var _model_base_scale: = 1.0
var _label: Label3D
var _has_state: = false
var _feet_target: = Vector3.ZERO
var _yaw_target: = 0.0
var _crouch_target: = 1.0
var _crouch_amount: = 0.0
var _crouch_amount_target: = 0.0

func setup(id: int) -> void :
	peer_id = id
	name = "RemotePlayer_%d" % id

func _ready() -> void :
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false

	var body_resource := load(BODY_SCENE) as PackedScene
	_model = body_resource.instantiate() as Node3D if body_resource != null else MPPlayerBody.new()
	_model.rotation.y = MODEL_YAW_OFFSET
	var head: String = _model.pick_head(peer_id) if _model.has_method("pick_head") else ""
	add_child(_model)
	_model_base_scale = _model.scale.y
	print("RemotePlayer %d: model %s, head %s" % [peer_id, BODY_SCENE.get_file(), head])

	_label = Label3D.new()
	_label.text = _short_name()
	_label.font = L10n.get_ui_font()
	_label.font_size = 32
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.pixel_size = 0.0012
	_label.outline_size = 4
	_label.no_depth_test = false
	_label.position.y = TARGET_HEAD_HEIGHT + 0.35
	add_child(_label)
	var board: = get_parent().get_node_or_null("Scoreboard")
	if board != null:
		board.rows_changed.connect(_refresh_label)

	_add_npc_blocker()
	_add_revive_target()
	_camera_body_meshes.assign(_model.find_children("*", "MeshInstance3D", true, false))


const INTERACT_LAYER: = 8
const ReviveTrigger: = preload("res://scripts/mp/session/revive_trigger.gd")
var _dead: = false
var _revive_body: StaticBody3D

func is_dead() -> bool:
	return _dead

func _add_revive_target() -> void :
	_revive_body = StaticBody3D.new()
	_revive_body.name = "ReviveTarget"
	_revive_body.set_script(ReviveTrigger)
	_revive_body.peer_id = peer_id
	_revive_body.collision_layer = 0
	_revive_body.collision_mask = 0
	var shape: = CollisionShape3D.new()
	var box: = BoxShape3D.new()
	box.size = Vector3(0.8, 0.6, 1.9)
	shape.shape = box
	shape.position.y = 0.3
	_revive_body.add_child(shape)
	add_child(_revive_body)


func set_dead(dead: bool) -> void :
	if dead == _dead:
		return
	_dead = dead
	print("RemotePlayer %d: %s" % [peer_id, "DEAD" if dead else "alive"])
	_refresh_label()
	_label.modulate = Color(1, 0.15, 0.15) if dead else Color.WHITE
	if _model:
		if _model.has_method("set_dead"):
			_model.set_dead(dead)
		else:
			_model.rotation.x = - PI / 2 if dead else 0.0
			_model.position.y = 0.18 if dead else 0.0
	_update_collision()


func _display_name() -> String:
	var board: = get_parent().get_node_or_null("Scoreboard") if get_parent() else null
	if board != null and board.rows.has(peer_id):
		return board.rows[peer_id].name
	return "Player %d" % peer_id

func _refresh_label() -> void :
	if _label:
		var life = get_parent().get_node_or_null("PartyLife")
		var final_dead: bool = life != null and life.is_dead(peer_id)
		var down := ("死亡" if final_dead else "倒地") if TranslationServer.get_locale().begins_with("zh") else ("Dead" if final_dead else "Down")
		_label.text = "%s · %s" % [_short_name(), down] if _dead else _short_name()

func _short_name() -> String:
	var text := _display_name().replace("\n", " ").replace("\r", " ").replace("\t", " ")
	return text.left(17) + "…" if text.length() > 18 else text

func _update_label() -> void:
	# Limit the screen footprint at close range; retain depth testing and a
	# short viewing distance so names do not reveal teammates across the map.
	# Session persists under the root viewport; the author's active camera
	# lives in the scene's SubViewport instead.
	var player = Util.Player()
	if player == null or _label == null:
		return
	var camera: Camera3D = player.get_viewport().get_camera_3d()
	if camera == null:
		return
	_label.position.y = 0.65 if _dead else TARGET_HEAD_HEIGHT + 0.25 - _crouch_amount_target * CROUCH_EYE_DROP
	var distance := camera.global_position.distance_to(_label.global_position)
	var opacity := smoothstep(0.6, 1.1, distance) * (1.0 - smoothstep(6.0, 9.0, distance))
	_label.visible = opacity > 0.01
	_label.modulate.a = opacity
	_label.scale = Vector3.ONE * clampf(distance * 0.8, 0.15, 3.2)


const NPC_BLOCKER_LAYER: = 256
const STAND_CAPSULE_HEIGHT: = 2.25
const CROUCH_CAPSULE_HEIGHT: = 1.05
# Only weapon hitboxes accept stock weapon damage calls. NPCs may also hold
# this RemotePlayer as a target and must keep their own damage routing.
class TeamWeaponHitBox extends HitBox:
	var _corroded_duration := 0.0

	func take_damage(amount: float, _group: int) -> void:
		var remote = get_parent()
		if remote.visible and not remote.is_dead():
			remote.get_parent().team_weapon_hit(remote.peer_id, amount)

var _team_hitbox: HitBox
var _team_shape: CollisionShape3D
var _npc_shape: CollisionShape3D
var _npc_capsule: CapsuleShape3D
var _collision_crouched: = false

func _add_npc_blocker() -> void :
	var body: = AnimatableBody3D.new()
	body.name = "NpcBlocker"
	body.collision_layer = 0
	body.collision_mask = 0
	body.sync_to_physics = false
	var shape: = CollisionShape3D.new()
	var capsule: = CapsuleShape3D.new()
	capsule.radius = 0.4
	capsule.height = STAND_CAPSULE_HEIGHT
	shape.shape = capsule
	shape.position.y = capsule.height * 0.5
	_npc_shape = shape
	_npc_capsule = capsule
	body.add_child(shape)
	add_child(body)
	_team_hitbox = TeamWeaponHitBox.new()
	_team_hitbox.name = "TeamHitBox"
	_team_hitbox.entity = _team_hitbox
	_team_hitbox.hit_group = HitBox.HitGroup.BODY
	_team_hitbox.hide_effects = true
	_team_hitbox.collision_mask = 0
	_team_shape = CollisionShape3D.new()
	_team_shape.shape = capsule
	_team_shape.position = shape.position
	_team_hitbox.add_child(_team_shape)
	add_child(_team_hitbox)
	_update_collision()

func _set_collision_crouch(crouched: bool) -> void:
	# Match Player._handle_crouch immediately. Camera/visual interpolation and
	# head bob must not decide whether the host's NPC attack overlaps a player.
	_collision_crouched = crouched
	if _npc_capsule == null or _npc_shape == null:
		return
	var height: float = CROUCH_CAPSULE_HEIGHT if crouched else STAND_CAPSULE_HEIGHT
	if not is_equal_approx(_npc_capsule.height, height):
		_npc_capsule.height = height
		_npc_shape.position.y = height * 0.5
		_team_shape.position.y = height * 0.5

func capsule_height() -> float:
	return CROUCH_CAPSULE_HEIGHT if _collision_crouched else STAND_CAPSULE_HEIGHT


var _present: = true


func set_present(present: bool) -> void :
	_present = present
	if not present:
		_has_state = false
		_actions = -1
		_last_state_ms = -1
		velocity = Vector3.ZERO
		airborne = false
	visible = present and _has_state
	_update_collision()


func _update_collision() -> void :
	if _team_hitbox:
		_team_hitbox.collision_layer = 4 if visible and not _dead and get_parent().friendly_fire else 0
	var b: = get_node_or_null("NpcBlocker") as CollisionObject3D
	if b:
		b.collision_layer = NPC_BLOCKER_LAYER if visible and not _dead else 0
	if _revive_body:
		var life = get_parent().get_node_or_null("PartyLife")
		var rescuable: bool = life == null or not life.is_dead(peer_id)
		_revive_body.collision_layer = INTERACT_LAYER if visible and _dead and rescuable else 0


const LIGHT_ROOT: = "Eyes/ScreenShakeLayer/Camera3D"
const LIGHT_NODES: = ["Flashlight", "WideBeamFlashlight", "CompactFlashlight", "GasLamp", "LedLamp"]

var _head: Node3D
var _lights: Array = []
var _head_height_target: = STAND_EYE_HEIGHT
var _pitch_target: = 0.0

func _ensure_head() -> void :
	if _head == null:
		_head = Node3D.new()
		_head.name = "Head"
		add_child(_head)
	if not _lights.is_empty():
		return


	var p: = Util.Player()
	if p == null or not p.is_inside_tree():
		return
	for n in LIGHT_NODES:
		var src: = p.get_node_or_null(LIGHT_ROOT + "/" + n) as Light3D if p else null
		if src == null:
			_lights.append(null)
			continue
		var l: = src.duplicate() as Light3D
		l.visible = false
		_ignore_own_head(l)
		_head.add_child(l)
		_lights.append(l)


func _ignore_own_head(l: Light3D) -> void :
	l.shadow_caster_mask &= ~ MPPlayerBody.HEAD_LAYER

func _apply_lights(energies: PackedFloat32Array) -> void :
	_ensure_head()
	for i in _lights.size():
		var l: Light3D = _lights[i]
		if l == null:
			continue
		var e: = energies[i] if i < energies.size() else 0.0
		if l.visible != (e > 0.0):
			print("RemotePlayer %d: %s %s (energy %.2f)" % [peer_id, LIGHT_NODES[i], "on" if e > 0.0 else "off", e])
		l.visible = e > 0.0
		if e > 0.0:
			l.light_energy = e


const HOLD_OFFSET: = Vector3(0.22, -0.22, -0.45)
const HEAD_MUZZLE: = Vector3(0, 0.05, -0.35)
var _held_path: = ""
var _holder: Node3D
var _flash: OmniLight3D

func set_held(path: String) -> void :
	if path == _held_path:
		return
	for mesh in _camera_held_meshes:
		_set_camera_mesh_hidden(mesh, false)
	_camera_held_meshes.clear()
	_camera_held_hidden = false
	_held_path = path
	if _model and _model.has_method("set_held"):
		_model.set_held(path)
	_ensure_head()
	if _holder == null:
		_holder = Node3D.new()
		_holder.name = "Held"
		_holder.position = HOLD_OFFSET
		_head.add_child(_holder)
		_flash = OmniLight3D.new()
		_flash.light_color = Color(1.0, 0.8, 0.5)
		_flash.omni_range = 4.0
		_flash.light_energy = 3.0
		_flash.position = HEAD_MUZZLE
		_flash.visible = false
		_holder.add_child(_flash)
	for c in _holder.get_children():
		if c != _flash:
			c.queue_free()
	_place_holder(_model.get_weapon_grip(path) if _model and _model.has_method("get_weapon_grip") else null)
	if path == "" or not ResourceLoader.exists(path):
		return
	var held_resource := load(path) as PackedScene
	if held_resource == null:
		return
	var inst := held_resource.instantiate()
	var held_meshes: Array[Node] = inst.find_children("*", "MeshInstance3D", true, false)
	if inst is MeshInstance3D:
		held_meshes.push_front(inst)
	for m in held_meshes:
		var copy: = (m as MeshInstance3D).duplicate(0) as MeshInstance3D
		for c in copy.get_children():
			copy.remove_child(c)
			c.free()
		copy.transform = _relative_to(m, inst)
		copy.skin = null
		copy.skeleton = NodePath("")

		copy.layers = MPPlayerBody.HEAD_LAYER
		_remove_pickup_highlight(m as MeshInstance3D, copy)
		_holder.add_child(copy)
		_camera_held_meshes.append(copy)
	inst.free()
	_update_camera_overlap()
	print("RemotePlayer %d: holding %s" % [peer_id, path.get_file()])

static func _remove_pickup_highlight(source: MeshInstance3D, copy: MeshInstance3D) -> void :
	if source.material_override:
		copy.material_override = _plain_material(source.material_override)
	elif source.mesh:
		for s in source.mesh.get_surface_count():
			var mat: = source.get_active_material(s)
			if mat:
				copy.set_surface_override_material(s, _plain_material(mat))


static var _plain_materials: = {}

static func _plain_material(mat: Material) -> Material:
	var source: = mat as ShaderMaterial
	if source == null or source.shader == null or not source.shader.code.contains("TIME"):
		return mat
	if _plain_materials.has(source):
		return _plain_materials[source]
	var code: = source.shader.code
	var plain: = StandardMaterial3D.new()
	var color = source.get_shader_parameter("albedo")
	var texture: = source.get_shader_parameter("texture_albedo") as Texture2D
	plain.albedo_color = color if color is Color else Color.WHITE
	plain.albedo_texture = texture
	var uv_scale = source.get_shader_parameter("uv1_scale")
	var uv_offset = source.get_shader_parameter("uv1_offset")
	plain.uv1_scale = uv_scale if uv_scale is Vector3 else Vector3.ONE
	plain.uv1_offset = uv_offset if uv_offset is Vector3 else Vector3.ZERO
	plain.uv1_triplanar = code.contains("uv1_triplanar_pos")
	var sharpness = source.get_shader_parameter("uv1_blend_sharpness")
	if sharpness is float:
		plain.uv1_triplanar_sharpness = sharpness
	plain.vertex_color_use_as_albedo = code.contains("albedo_tex *= COLOR")
	plain.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS if code.contains("filter_nearest_mipmap") else BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	if code.contains("cull_disabled"):
		plain.cull_mode = BaseMaterial3D.CULL_DISABLED
	if plain.albedo_color.a < 1.0 or (texture and texture.has_alpha() and code.contains("depth_prepass_alpha")):
		plain.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS
	_plain_materials[source] = plain
	return plain


func _place_holder(grip: Node3D) -> void :
	var parent: Node3D = grip if grip else _head
	if _holder.get_parent() != parent:
		_holder.reparent(parent, false)
	_holder.transform = Transform3D.IDENTITY if grip else Transform3D(Basis(), HOLD_OFFSET)
	var muzzle: = grip.get_node_or_null("Muzzle") as Node3D if grip else null
	_flash.position = muzzle.position if muzzle else (Vector3.ZERO if grip else HEAD_MUZZLE)

static func _relative_to(n: Node3D, root: Node) -> Transform3D:
	var t: = n.transform
	var p: = n.get_parent()
	while p != null and p != root:
		if p is Node3D:
			t = (p as Node3D).transform * t
		p = p.get_parent()
	return t


var _tac_light: SpotLight3D
var _laser: Node3D
var _aim: Node3D

func set_gun_lights(v: Vector2) -> void :
	if _holder == null:
		return
	if v.x > 0.0 and _tac_light == null:
		_tac_light = _copy_from_attachment("attachment_tactical_light", "SpotLight3D") as SpotLight3D
	if v.y > 0.0 and _laser == null:
		_laser = _copy_from_attachment("attachment_laser_sight", "LaserOrigin/LaserMesh") as Node3D
	if _tac_light:
		if _tac_light.visible != (v.x > 0.0):
			print("RemotePlayer %d: tactical light %s" % [peer_id, "on" if v.x > 0.0 else "off"])
		_tac_light.visible = v.x > 0.0
		if v.x > 0.0:
			_tac_light.light_energy = v.x
	if _laser:
		if _laser.visible != (v.y > 0.0):
			print("RemotePlayer %d: laser %s" % [peer_id, "on" if v.y > 0.0 else "off"])
		_laser.visible = v.y > 0.0

func _copy_from_attachment(attachment: String, node_path: String) -> Node:
	var data: Dictionary = Attachments.attachments_data.get(attachment, {})
	var scene: PackedScene = data.get("model")
	if scene == null:
		return null
	var inst: = scene.instantiate()
	var src: = inst.get_node_or_null(node_path)
	var copy: Node3D = src.duplicate() as Node3D if src else null
	inst.free()
	if copy == null:
		return null
	copy.transform = Transform3D.IDENTITY
	copy.visible = false
	if copy is Light3D:
		_ignore_own_head(copy)
	if _aim == null:
		_aim = Node3D.new()
		_aim.name = "Aim"
		add_child(_aim)
		_update_aim()
	_aim.add_child(copy)
	return copy

func _update_aim() -> void :
	if _aim and _head:
		_aim.global_transform = Transform3D(_head.global_basis.orthonormalized(), muzzle_position())

func muzzle_position() -> Vector3:
	if _flash and _flash.is_inside_tree():
		return _flash.global_position
	return global_position + Vector3(0, STAND_EYE_HEIGHT, 0)

func muzzle_flash() -> void :
	if _model and _model.has_method("play_shot"): _model.play_shot()
	if _flash == null:
		return
	_flash.visible = true
	get_tree().create_timer(0.06).timeout.connect( func(): if is_instance_valid(_flash): _flash.visible = false)


const ARMS_AIM: = 1
const ARMS_HOLD: = 2
const ARMS_CROUCH: = 4
const ARMS_RELOAD: = 8
const ARMS_HURT: = 16
const ARMS_ACTION_SHIFT: = 8
const ARMS_ACTION_WRAP: = 256
var _actions: = -1

func set_arms(arms: int) -> void :
	_set_collision_crouch((arms & ARMS_CROUCH) != 0)
	_crouch_amount_target = 1.0 if _collision_crouched else 0.0
	if _model == null:
		return
	if _model.has_method("set_aiming"):
		_model.set_aiming( not _dead and (arms & ARMS_AIM) != 0)
	if _model.has_method("set_throw_hold"):
		_model.set_throw_hold( not _dead and (arms & ARMS_HOLD) != 0)
	if _model.has_method("set_reloading"):
		_model.set_reloading(not _dead and (arms & ARMS_RELOAD) != 0)
	if _model.has_method("set_hurt"):
		_model.set_hurt(not _dead and (arms & ARMS_HURT) != 0)
	var actions: = arms >> ARMS_ACTION_SHIFT


	if _actions >= 0 and actions != _actions and not _dead and _model.has_method("play_action"):
		_model.play_action()
	_actions = actions

func push_state(feet: Vector3, eye: Vector3, yaw: float, pitch: float, lights: PackedFloat32Array = PackedFloat32Array()) -> void :
	var now: = Time.get_ticks_msec()
	if _last_state_ms >= 0 and now > _last_state_ms:
		var v: = (feet - _last_state_feet) / ((now - _last_state_ms) / 1000.0)
		velocity = velocity.lerp(v, 0.5) if v.length() < 30.0 else velocity
	_last_state_feet = feet
	_last_state_ms = now
	eye_position = eye
	_feet_target = feet
	_yaw_target = yaw
	_pitch_target = pitch
	_head_height_target = eye.y - feet.y
	_crouch_target = clampf((eye.y - feet.y) / STAND_EYE_HEIGHT, 0.45, 1.0)
	# The replicated crouch flag drives the body; camera bob is not crouching.
	_apply_lights(lights)
	if not _has_state or global_position.distance_squared_to(feet) > 36.0:
		_has_state = true
		global_position = feet
		rotation.y = yaw
		_head.position.y = _head_height_target
		_head.rotation.x = pitch
		visible = _present
		_update_collision()
		print("RemotePlayer %d: first state at %s" % [peer_id, feet])

func _process(delta: float) -> void :
	if not _has_state:
		return
	var t: = 1.0 - exp( - LERP_RATE * delta)
	var previous_position := global_position
	global_position = global_position.lerp(_feet_target, t)
	var displayed_velocity := (global_position - previous_position) / maxf(delta, 0.001)
	rotation.y = lerp_angle(rotation.y, _yaw_target, t)
	if _head:
		_head.position.y = lerpf(_head.position.y, _head_height_target, t)
		_head.rotation.x = lerp_angle(_head.rotation.x, _pitch_target, t)
		if _model and _model.has_method("set_look_pitch"):
			_model.set_look_pitch(_head.rotation.x)

	if _model and _model.has_method("set_motion"):
		# Packet batches can share one arrival timestamp. Animate the displacement
		# actually displayed this frame instead of the packet-derived velocity.
		_model.set_motion(Vector2(displayed_velocity.x, displayed_velocity.z).length(), _dead)
	if _model and _model.has_method("set_air"):
		_model.set_air(airborne, velocity.y)


	if _model and _model.has_method("has_crouch") and _model.has_crouch():
		_crouch_amount = lerpf(_crouch_amount, _crouch_amount_target, t)
		_model.set_crouch(_crouch_amount)
		_model.scale.y = _model_base_scale
	elif _model:
		_model.scale.y = _model_base_scale * lerpf(_model.scale.y / maxf(_model_base_scale, 0.001), _crouch_target, t)
	_update_aim()
	_update_label()
	_update_camera_overlap()


const CAMERA_OVERLAP_ENTER_MARGIN := 0.02
const CAMERA_OVERLAP_EXIT_MARGIN := 0.08
var _camera_body_hidden := false
var _camera_held_hidden := false
var _camera_body_meshes: Array[MeshInstance3D] = []
var _camera_held_meshes: Array[MeshInstance3D] = []
var _camera_mesh_visibility: Dictionary = {}

func _update_camera_overlap() -> void:
	# Never change RemotePlayer.visible: it also controls NPC/revive collision.
	# Read the real player SubViewport camera, including its authored forward
	# offset/head bob; the persistent session's root viewport is not the view.
	var player = Util.Player()
	var camera: Camera3D = player.get_viewport().get_camera_3d() if player != null and player.is_inside_tree() else null
	var body_hidden := false
	var held_hidden := false
	if visible and camera != null:
		var point := camera.global_position
		var body_margin := CAMERA_OVERLAP_EXIT_MARGIN if _camera_body_hidden else CAMERA_OVERLAP_ENTER_MARGIN
		if _model != null and _model.has_method("camera_overlaps_visual_body"):
			body_hidden = _model.camera_overlaps_visual_body(point, body_margin)
		if not body_hidden:
			var held_margin := CAMERA_OVERLAP_EXIT_MARGIN if _camera_held_hidden else CAMERA_OVERLAP_ENTER_MARGIN
			for mesh in _camera_held_meshes:
				if not is_instance_valid(mesh) or mesh.is_queued_for_deletion(): continue
				# Copied weapon meshes have no skin: their own transformed AABB is
				# sufficient. A nearby muzzle alone must not hide the actor body.
				var scale_value := mesh.global_basis.get_scale().abs()
				var local_margin := held_margin / maxf(0.001, minf(scale_value.x, minf(scale_value.y, scale_value.z)))
				if mesh.get_aabb().grow(local_margin).has_point(mesh.to_local(point)):
					held_hidden = true
					break
	_camera_body_hidden = body_hidden
	_camera_held_hidden = held_hidden
	for mesh in _camera_body_meshes: _set_camera_mesh_hidden(mesh, body_hidden)
	for mesh in _camera_held_meshes: _set_camera_mesh_hidden(mesh, body_hidden or held_hidden)
	if body_hidden and _label != null: _label.visible = false

func _set_camera_mesh_hidden(mesh: MeshInstance3D, hidden: bool) -> void:
	if not is_instance_valid(mesh) or mesh.is_queued_for_deletion(): return
	if hidden:
		if not _camera_mesh_visibility.has(mesh): _camera_mesh_visibility[mesh] = mesh.visible
		mesh.visible = false
	elif _camera_mesh_visibility.has(mesh):
		mesh.visible = bool(_camera_mesh_visibility[mesh])
		_camera_mesh_visibility.erase(mesh)
