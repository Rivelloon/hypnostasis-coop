extends Node








































const SCREEN_SHADER: Shader = preload("res://effects/shaders/sulfur_projection_screen.gdshader")
const SOUL_SHADER: Shader = preload("res://effects/shaders/sulfur_projection_soul.gdshader")
const MARKER_SHADER: Shader = preload("res://effects/shaders/sulfur_projection_marker.gdshader")
const WISP_SHADER: Shader = preload("res://effects/shaders/sulfur_projection_wisp.gdshader")
const CIRCLE_TEXTURE: Texture2D = preload("res://resources/textures/effects/transformation_circle.png")

const GHOST_META: StringName = &"sulfur_projection_ghost"
const GRADE_PRIORITY: int = Material.RENDER_PRIORITY_MIN
const HIGHLIGHT_PRIORITY: int = 120


const NPC_SCENE_PREFIX: String = "res://entities/npc/"




const NON_ACTOR_SCENES: Array[String] = [
	"res://entities/npc/girl1_dismembered.tscn", 
	"res://entities/npc/stasis.tscn", 
	"res://entities/npc/stasis_trap.tscn", 
	"res://entities/npc/stasis_mother.tscn", 
	"res://entities/npc/stasis_solid.tscn", 
	"res://entities/npc/stasis_pushable.tscn", 
	"res://entities/npc/despair_corpse.tscn", 
	"res://entities/npc/ending_corpse.tscn", 
	"res://entities/npc/girl_remains_folded.tscn", 
	"res://entities/npc/paranoia_static.tscn", 
	"res://entities/npc/rotten_trigger.tscn", 
	"res://entities/npc/butcher_rabbit_head.tscn", 
	"res://entities/npc/butcher_bear_head.tscn", 
	"res://entities/npc/teddy.tscn", 


	"res://entities/npc/maggot.tscn", 
]


const NON_HOSTILE_SCENES: Array[String] = [
	"res://entities/npc/masked.tscn", 
	"res://entities/npc/masked_fear.tscn", 
	"res://entities/npc/masked_female.tscn", 
	"res://entities/npc/masked_joy.tscn", 
	"res://entities/npc/masked_sorrow.tscn", 
	"res://entities/npc/masked_servant.tscn", 
	"res://entities/npc/owlman.tscn", 
	"res://entities/npc/sage.tscn", 
	"res://entities/npc/prophet.tscn", 
	"res://entities/npc/toy_friendly.tscn", 
]

const FADE_IN_TIME: float = 0.6
const FADE_OUT_TIME: float = 0.35

const REFRESH_INTERVAL: float = 0.25
const ENEMY_COLOR: Color = Color(1.0, 0.12, 0.04)
const FRIENDLY_COLOR: Color = Color(1.0, 0.85, 0.55)


const WISP_DEFAULT_HEIGHT: float = 1.6
const WISP_MIN_HEIGHT: float = 0.6
const WISP_MAX_HEIGHT: float = 3.5


const WISP_SIZE_PER_HEIGHT: float = 1.25

const WISP_DRIFT: float = 0.08
const WISP_ALPHA: float = 0.75

enum TreasureKind{COIN, CHEST, KEY_ITEM}
const COIN_ITEM: String = "silver_coin"
const ANTIQUE_CHEST_SCRIPT_PATH: String = "res://scripts/props/prop_antique_chest.gd"
const COIN_COLOR: Color = Color(0.82, 0.9, 1.0)
const CHEST_COLOR: Color = Color(0.15, 0.95, 0.75)
const KEY_ITEM_COLOR: Color = Color(1.0, 0.92, 0.1)





const COIN_GLINT_SIZE: float = 0.1
const CHEST_GLINT_SIZE: float = 0.12
const KEY_ITEM_GLINT_SIZE: float = 0.1


const CIRCLE_COLOR: Color = Color(1.0, 0.08, 0.22)


const CIRCLE_MARKER_SIZE: float = 0.24
const CIRCLE_SYMBOL_SIZE: float = 0.14



const MARKER_TEXTURE_SIZE: int = 128
const MARKER_LINE_BOOST: float = 3.5


const CIRCLE_HALO_SIZE: float = 0.3
const CIRCLE_HALO_ALPHA: float = 0.3

const CIRCLE_LINE_ENERGY: float = 2.4
const CIRCLE_HALO_ENERGY: float = 1.2
const CIRCLE_MARKER_HEIGHT: float = 1.0

const LOOK_AIM_ANGLE: float = deg_to_rad(5.0)
const AIMED_MARKER_SCALE: float = 1.4

const LOOK_SWITCH_DELAY: float = 0.5

const CULLING_LAYER_MASK: int = 2


const MAX_DISTANCE_FROM_CIRCLE: float = 2.5



const REVEAL_ENEMIES_ENABLED: bool = false


const REMOTE_USE_SANITY_COST: int = 30
const REMOTE_USE_ACTIONS: Dictionary = {
	TransformationCircle.Symbol.VERDIGRIS: ["save_game", "Save Game"], 
	TransformationCircle.Symbol.AETHER: ["open_storage", "Access Storage"], 
}

var circle: Node3D

var _grade_quad: MeshInstance3D
var _screen_mat: ShaderMaterial
var _wisp_texture: Texture2D

var _wisp_mat: ShaderMaterial

var _wisps: Dictionary = {}
var _coin_mat: ShaderMaterial
var _chest_mat: ShaderMaterial
var _key_item_mat: ShaderMaterial
var _glint_texture: Texture2D
var _halo_texture: Texture2D
var _strength: float = 0.0
var _tween: Tween
var _ending: bool = false


var _armed: bool = false
var _refresh_time: float = 0.0
var _last_health: float = 0.0

var _npc_roots: Dictionary = {}

var _treasures: Dictionary = {}


var _souls: Dictionary = {}

var _glints: Dictionary = {}


var _markers: Array[Dictionary] = []

var _aimed_circle: Node3D = null

var _view_circle: Node3D = null
var _remote_cam: Camera3D = null
var _remote_eye: Vector3

var _switching: bool = false

var _opened_areas: Array[EntityCulling] = []

var _utility_was_on: bool = false
var _tactical_light_weapon: Node = null
var _lights_restored: bool = false

var _event_remote_use: EventEmit
var _event_return: EventEmit

func _init(source_circle: Node3D) -> void :
	circle = source_circle

func _ready() -> void :


	process_priority = 1000
	var player = Util.Player()
	player.set_sulfur_projection(self)
	_last_health = player.get_health()
	_switch_off_lights(player)
	_event_remote_use = _make_event("remote_use")
	_event_return = _make_event("return")

	_wisp_texture = _make_wisp_texture()
	_wisp_mat = ShaderMaterial.new()
	_wisp_mat.shader = WISP_SHADER
	_wisp_mat.render_priority = HIGHLIGHT_PRIORITY
	_coin_mat = _make_soul_material(COIN_COLOR)
	_chest_mat = _make_soul_material(CHEST_COLOR)
	_key_item_mat = _make_soul_material(KEY_ITEM_COLOR)
	_glint_texture = _make_glint_texture()
	_halo_texture = _make_halo_texture()
	_build_grade()
	_scan_level()
	get_tree().node_added.connect(_on_node_added)
	_build_circle_markers()
	_refresh_souls()
	_apply_strength()

	_tween = create_tween()
	_tween.tween_property(self, "_strength", 1.0, FADE_IN_TIME)
	Util.play_sound(TransformationCircle.sound_drawn)
	Util.simple_message(L10n.tr_msg("tc_sulfur_projection_leave"))

func _exit_tree() -> void :
	if get_tree().node_added.is_connected(_on_node_added):
		get_tree().node_added.disconnect(_on_node_added)

	for id in _souls.keys():
		_free_ghost(id)
	_return_to_body()
	_restore_lights()
	var player = Util.Player()
	if Util.is_valid(player):
		player.clear_sulfur_projection(self)

func _process(delta: float) -> void :
	_sync_remote_cam()
	_apply_strength()
	_sync_glints()
	_sync_wisps()
	if _ending:
		return
	var player = Util.Player()
	if not _can_continue(player):
		end()
		return
	_last_health = player.get_health()
	if not _switching:
		_update_aim()


	if player.is_reading_messages():
		_armed = false
	if not _armed:
		if not Input.is_action_pressed("use") and not Input.is_action_pressed("enter"):
			_armed = true
	elif not _switching and Input.is_action_just_pressed("use") and not player.is_reading_messages():



		if _aimed_circle:
			_look_from(_aimed_circle)
		elif _view_circle and _remote_action(_view_circle) != "":
			_offer_remote_use()
		elif _view_circle:
			_look_from(circle)
		else:
			end()
		return
	_refresh_time -= delta
	if _refresh_time <= 0.0:
		_refresh_time = REFRESH_INTERVAL
		_refresh_souls()


func end() -> void :
	if _ending:
		return
	_ending = true

	_return_to_body()
	_restore_lights()
	var player = Util.Player()
	if Util.is_valid(player):
		player.clear_sulfur_projection(self)
		if player.alive():
			Util.play_sound(TransformationCircle.sound_drawn)
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(self, "_strength", 0.0, FADE_OUT_TIME)
	_tween.tween_callback(queue_free)



func _switch_off_lights(player) -> void :
	if player.is_utility_on:
		_utility_was_on = true
		player.enable_utility(false, true)
	var weapon = player.weapon
	if weapon and weapon.has_tactical_light() and weapon._tactical_light_on:
		weapon.toggle_tactical_light()
		_tactical_light_weapon = weapon

func _restore_lights() -> void :
	if _lights_restored:
		return
	_lights_restored = true
	var player = Util.Player()
	if not Util.is_valid(player) or not player.alive():
		return
	if _utility_was_on and not player.is_utility_on:
		player.enable_utility(true, true)
	if Util.is_valid(_tactical_light_weapon) and not _tactical_light_weapon._tactical_light_on:
		_tactical_light_weapon.toggle_tactical_light()

func _can_continue(player) -> bool:
	if not Util.is_valid(player) or not player.is_inside_tree() or not player.alive():
		return false
	if not Util.is_valid(circle) or circle.drawn_symbol != TransformationCircle.Symbol.SULFUR:
		return false
	if Util.World() and Util.World().is_ending:
		return false

	if _armed and (player.is_frozen() or player.in_focus()):
		return false

	if player.get_health() < _last_health:
		return false
	var flat_offset: Vector3 = player.global_position - circle.global_position
	flat_offset.y = 0.0
	return flat_offset.length() <= MAX_DISTANCE_FROM_CIRCLE

func _apply_strength() -> void :
	_screen_mat.set_shader_parameter("strength", _strength)
	_screen_mat.set_shader_parameter("remote_view", 1.0 if _view_circle else 0.0)

	var highlight: float = 0.0 if _view_circle else _strength
	_coin_mat.set_shader_parameter("strength", highlight)
	_chest_mat.set_shader_parameter("strength", highlight)
	_key_item_mat.set_shader_parameter("strength", highlight)
	var pulse: float = 0.85 + 0.15 * sin(Time.get_ticks_msec() * 0.002)
	var here: Node3D = _current_view_circle()
	for entry in _markers:
		var marker: Sprite3D = entry.marker
		var target = entry.circle

		marker.visible = Util.is_valid(target) and target != here and _is_circle_shown(target)
		var aimed: bool = target == _aimed_circle and not _ending
		var alpha: float = entry.base_alpha * pulse
		if aimed:

			alpha = minf(entry.base_alpha * 2.0, 1.0)
		marker.modulate.a = alpha * _strength
		marker.pixel_size = entry.base_pixel_size * (AIMED_MARKER_SCALE if aimed else 1.0)

	var twinkle: float = 0.75 + 0.25 * sin(Time.get_ticks_msec() * 0.006)
	for entry in _glints.values():
		var glint: Sprite3D = entry.sprite
		if is_instance_valid(glint):
			glint.modulate.a = 0.95 * highlight * twinkle



func _build_grade() -> void :
	var quad: = QuadMesh.new()
	quad.size = Vector2(2, 2)
	_screen_mat = ShaderMaterial.new()
	_screen_mat.shader = SCREEN_SHADER
	_screen_mat.render_priority = GRADE_PRIORITY
	_grade_quad = MeshInstance3D.new()
	_grade_quad.mesh = quad
	_grade_quad.material_override = _screen_mat
	_grade_quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_grade_quad.gi_mode = GeometryInstance3D.GI_MODE_DISABLED

	_grade_quad.extra_cull_margin = 16384.0
	_grade_quad.ignore_occlusion_culling = true
	add_child(_grade_quad)



func _scan_level() -> void :
	var world = Util.World()
	if not Util.is_valid(world):
		return
	for node in world.find_children("*", "", true, false):
		_consider_node(node)

func _on_node_added(node: Node) -> void :
	if not _ending:
		_consider_node(node)

func _consider_node(node: Node) -> void :
	if not (node is Node3D):
		return
	if node is NPCBase or _is_actor_scene(node):
		if REVEAL_ENEMIES_ENABLED:
			_npc_roots[node.get_instance_id()] = node
	elif node is PickUp:
		var item: InventoryItemData = node.item_data
		if item == null:
			return

		if item.unique_name == COIN_ITEM:
			_treasures[node.get_instance_id()] = {"node": node, "kind": TreasureKind.COIN}
		elif item.item_category == G.ItemCategory.KEY_ITEM or item.item_category == G.ItemCategory.KEY_ITEM_KEYCHAIN:
			_treasures[node.get_instance_id()] = {"node": node, "kind": TreasureKind.KEY_ITEM}
	elif preload("res://scripts/coop/source_identity.gd").has(node, ANTIQUE_CHEST_SCRIPT_PATH):
		_treasures[node.get_instance_id()] = {"node": node, "kind": TreasureKind.CHEST}

func _is_actor_scene(node: Node) -> bool:
	var path: String = node.scene_file_path
	if not path.begins_with(NPC_SCENE_PREFIX) or path in NON_ACTOR_SCENES:
		return false

	return node.get_script() != null

func _is_hostile(npc: Node) -> bool:
	if npc is NPCBase:
		return not npc.friendly
	return not (npc.scene_file_path in NON_HOSTILE_SCENES)






func _is_shown(node: Node) -> bool:
	return node.is_visible_in_tree() and node.can_process()

func _is_alive(npc: Node) -> bool:
	if npc.is_queued_for_deletion():
		return false
	if npc.has_method("alive"):
		return npc.alive()
	if npc.has_method("dead"):
		return not npc.dead()
	return true


func _is_nested_npc(npc: Node) -> bool:
	var current: Node = npc.get_parent()
	while current:
		if _npc_roots.has(current.get_instance_id()):
			return true
		current = current.get_parent()
	return false



func _make_soul_material(color: Color) -> ShaderMaterial:
	var mat: = ShaderMaterial.new()
	mat.shader = SOUL_SHADER
	mat.render_priority = HIGHLIGHT_PRIORITY
	mat.set_shader_parameter("glow_color", color)
	return mat

func _refresh_souls() -> void :
	var live: Dictionary = {}
	var live_wisps: Dictionary = {}
	for id in _npc_roots.keys():
		var npc = _npc_roots[id]
		if not is_instance_valid(npc):
			_npc_roots.erase(id)
			continue
		if not npc.is_inside_tree() or _is_nested_npc(npc) or not _is_alive(npc) or not _is_shown(npc):
			continue
		live_wisps[id] = true
		if not _wisps.has(id) or not is_instance_valid(_wisps[id].sprite):
			var sprite: = _make_marker_sprite(_wisp_texture, 1.0, HIGHLIGHT_PRIORITY)
			sprite.material_override = _wisp_mat
			sprite.modulate.a = 0.0
			var phase: float = randf() * TAU
			sprite.set_instance_shader_parameter("seed", phase)
			add_child(sprite)
			_wisps[id] = {"npc": npc, "sprite": sprite, "phase": phase}

		var color: Color = ENEMY_COLOR if _is_hostile(npc) else FRIENDLY_COLOR
		_wisps[id].sprite.modulate = Color(color, _wisps[id].sprite.modulate.a)
	for id in _wisps.keys():
		if not live_wisps.has(id):
			var sprite = _wisps[id].sprite
			if is_instance_valid(sprite):
				sprite.queue_free()
			_wisps.erase(id)
	_refresh_treasures(live)
	for mesh_id in _souls.keys():
		if not live.has(mesh_id) or not is_instance_valid(_souls[mesh_id].src):
			_free_ghost(mesh_id)


func _add_soul(mesh: MeshInstance3D, mat: ShaderMaterial, live: Dictionary) -> bool:


	if mesh.has_meta(GHOST_META) or not mesh.is_visible_in_tree():
		return false
	var mesh_id: int = mesh.get_instance_id()
	live[mesh_id] = true
	if _souls.has(mesh_id) and not is_instance_valid(_souls[mesh_id].ghost):
		_souls.erase(mesh_id)
	if not _souls.has(mesh_id):
		_souls[mesh_id] = {"src": mesh, "ghost": _make_ghost(mesh)}
	var ghost: MeshInstance3D = _souls[mesh_id].ghost

	ghost.material_override = mat
	return true

func _make_ghost(src: MeshInstance3D) -> MeshInstance3D:
	var ghost: = MeshInstance3D.new()
	ghost.set_meta(GHOST_META, true)
	ghost.mesh = src.mesh
	ghost.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ghost.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	ghost.layers = src.layers
	ghost.custom_aabb = src.custom_aabb

	ghost.extra_cull_margin = maxf(src.extra_cull_margin, 1.0)

	ghost.ignore_occlusion_culling = true
	src.add_child(ghost, false, Node.INTERNAL_MODE_BACK)


	var skeleton: = src.get_node_or_null(src.skeleton) as Skeleton3D
	if skeleton:
		ghost.skin = src.skin
		ghost.skeleton = ghost.get_path_to(skeleton)
	return ghost

func _free_ghost(mesh_id: int) -> void :
	var ghost = _souls[mesh_id].ghost
	if is_instance_valid(ghost):
		ghost.queue_free()
	_souls.erase(mesh_id)



func _sync_wisps() -> void :
	var t: float = Time.get_ticks_msec() * 0.001
	var highlight: float = 0.0 if _view_circle else _strength
	for entry in _wisps.values():
		var npc = entry.npc
		var sprite = entry.sprite
		if not is_instance_valid(npc) or not is_instance_valid(sprite):
			continue
		var feet: Vector3 = npc.global_position
		var height: float = WISP_DEFAULT_HEIGHT
		var head = npc.get("head_hitbox") if npc is NPCBase else null
		if head is Node3D and is_instance_valid(head) and head.is_inside_tree():
			height = clampf(head.global_position.y - feet.y, WISP_MIN_HEIGHT, WISP_MAX_HEIGHT)
		var ph: float = entry.phase
		var drift: = Vector3(sin(t * 0.9 + ph), sin(t * 0.7 + ph * 1.7) * 0.6, cos(t * 0.8 + ph * 2.3)) * WISP_DRIFT * height
		sprite.global_position = feet + Vector3.UP * height * 0.55 + drift

		var swell: float = 1.0 + 0.06 * sin(t * 1.3 + ph * 3.1)
		sprite.pixel_size = height * WISP_SIZE_PER_HEIGHT * swell / maxf(_wisp_texture.get_height(), 1.0)
		sprite.modulate.a = WISP_ALPHA * highlight



func _make_wisp_texture() -> Texture2D:
	var image: = Image.create(64, 96, false, Image.FORMAT_RGBA8)
	image.fill(Color(1, 1, 1, 0))
	return ImageTexture.create_from_image(image)


func _sync_glints() -> void :
	for entry in _glints.values():
		var anchor = entry.anchor
		var glint = entry.sprite
		if is_instance_valid(anchor) and is_instance_valid(glint):
			glint.global_position = _within_view(anchor.global_transform * anchor.get_aabb().get_center())
	for entry in _markers:
		var target = entry.circle
		if Util.is_valid(target):
			entry.marker.global_position = _within_view(_circle_marker_position(target))




func _within_view(point: Vector3) -> Vector3:
	var cam: Camera3D = _view_cam()
	if not Util.is_valid(cam):
		return point
	var from: Vector3 = cam.global_position
	var max_distance: float = cam.far * 0.8
	var offset: Vector3 = point - from
	if offset.length() <= max_distance:
		return point
	return from + offset.normalized() * max_distance





func _refresh_treasures(live: Dictionary) -> void :
	var live_glints: Dictionary = {}
	for id in _treasures.keys():
		var entry: Dictionary = _treasures[id]
		var node = entry.node
		if not is_instance_valid(node) or node.is_queued_for_deletion():
			_treasures.erase(id)
			continue
		if not node.is_inside_tree() or not _is_shown(node):
			continue
		if entry.kind == TreasureKind.CHEST and node.opened:
			continue
		var mat: ShaderMaterial = _treasure_material(entry.kind)
		var anchor: MeshInstance3D = null
		for mesh in node.find_children("*", "MeshInstance3D", true, false):
			if mesh.has_meta(GHOST_META) or not _is_shown(mesh):
				continue
			_add_soul(mesh, mat, live)
			if anchor == null:
				anchor = mesh
		if anchor == null:
			continue
		live_glints[id] = true
		if not _glints.has(id):
			var size: float = _treasure_glint_size(entry.kind)
			var glint: = _make_marker_sprite(_glint_texture, size, HIGHLIGHT_PRIORITY + 3)
			glint.fixed_size = true
			glint.modulate = _treasure_color(entry.kind)
			glint.modulate.a = 0.0
			add_child(glint)
			_glints[id] = {"anchor": anchor, "sprite": glint}
		_glints[id].anchor = anchor
	for id in _glints.keys():
		if not live_glints.has(id):
			var glint = _glints[id].sprite
			if is_instance_valid(glint):
				glint.queue_free()
			_glints.erase(id)

func _treasure_material(kind: TreasureKind) -> ShaderMaterial:
	match kind:
		TreasureKind.CHEST: return _chest_mat
		TreasureKind.KEY_ITEM: return _key_item_mat
	return _coin_mat

func _treasure_color(kind: TreasureKind) -> Color:
	match kind:
		TreasureKind.CHEST: return CHEST_COLOR
		TreasureKind.KEY_ITEM: return KEY_ITEM_COLOR
	return COIN_COLOR

func _treasure_glint_size(kind: TreasureKind) -> float:
	match kind:
		TreasureKind.CHEST: return CHEST_GLINT_SIZE
		TreasureKind.KEY_ITEM: return KEY_ITEM_GLINT_SIZE
	return COIN_GLINT_SIZE



func _make_glint_texture() -> Texture2D:
	var size: int = 64
	var half: float = (size - 1) / 2.0
	var image: = Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		for x in size:
			var dx: float = (x - half) / half
			var dy: float = (y - half) / half
			var r2: float = dx * dx + dy * dy
			var core: float = exp( - r2 * 18.0)
			var halo: float = exp( - r2 * 4.0) * 0.35
			var rays: float = exp( - absf(dx) * 3.0) * exp( - dy * dy * 900.0) + exp( - absf(dy) * 3.0) * exp( - dx * dx * 900.0)
			var edge_fade: float = 1.0 - smoothstep(0.7, 1.0, sqrt(r2))
			image.set_pixel(x, y, Color(1, 1, 1, clampf(core + halo + rays * 0.9, 0.0, 1.0) * edge_fade))
	return ImageTexture.create_from_image(image)


func _make_halo_texture() -> Texture2D:
	var gradient: = Gradient.new()
	gradient.set_color(0, Color(1, 1, 1, 1))
	gradient.set_color(1, Color(1, 1, 1, 0))
	var texture: = GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 0.5)
	texture.width = 64
	texture.height = 64
	return texture



func _build_circle_markers() -> void :


	for other in get_tree().get_nodes_in_group("TransformationCircle"):
		if other.is_queued_for_deletion():
			continue

		if other.pre_drawn_symbol == TransformationCircle.Symbol.LUNA:
			continue
		var drawn: bool = other.drawn_symbol != TransformationCircle.Symbol.NONE

		var base_alpha: float = 1.0 if drawn else 0.55
		var halo: = _make_marker_sprite(_halo_texture, CIRCLE_HALO_SIZE, HIGHLIGHT_PRIORITY)
		halo.fixed_size = true
		_use_glow_material(halo, CIRCLE_HALO_ENERGY)
		add_child(halo)
		_markers.append({"circle": other, "marker": halo, "base_alpha": base_alpha * CIRCLE_HALO_ALPHA, "base_pixel_size": halo.pixel_size})
		var marker: = _make_marker_sprite(_bold_texture(CIRCLE_TEXTURE), CIRCLE_MARKER_SIZE, HIGHLIGHT_PRIORITY + 1)
		_use_glow_material(marker, CIRCLE_LINE_ENERGY)
		marker.fixed_size = true
		add_child(marker)
		marker.global_position = _circle_marker_position(other)
		_markers.append({"circle": other, "marker": marker, "base_alpha": base_alpha, "base_pixel_size": marker.pixel_size})
		if drawn and TransformationCircle.symbol_icon_paths.has(other.drawn_symbol):
			var icon: Texture2D = load(TransformationCircle.symbol_icon_paths[other.drawn_symbol])
			if icon:

				var symbol_sprite: = _make_marker_sprite(_bold_texture(icon), CIRCLE_SYMBOL_SIZE, HIGHLIGHT_PRIORITY + 2)
				_use_glow_material(symbol_sprite, CIRCLE_LINE_ENERGY)
				symbol_sprite.fixed_size = true
				add_child(symbol_sprite)
				symbol_sprite.global_position = marker.global_position
				_markers.append({"circle": other, "marker": symbol_sprite, "base_alpha": base_alpha, "base_pixel_size": symbol_sprite.pixel_size})

func _circle_marker_position(target: Node3D) -> Vector3:
	return target.global_position + Vector3(0, CIRCLE_MARKER_HEIGHT, 0)



func _is_circle_shown(target: Node3D) -> bool:
	return _is_player_drawn(target) or _is_shown(target)

func _is_player_drawn(target: Node3D) -> bool:
	return target.is_inside_tree() and target.pre_drawn_symbol == TransformationCircle.Symbol.NONE\
	and target.drawn_symbol != TransformationCircle.Symbol.NONE



func _current_view_circle() -> Node3D:
	return _view_circle if _view_circle else circle

func _view_cam() -> Camera3D:
	if _remote_cam:
		return _remote_cam
	var player = Util.Player()
	return player.cam if Util.is_valid(player) else null





func _can_look_from(target: Node3D) -> bool:
	return Util.is_valid(target) and target != _current_view_circle()

func _update_aim() -> void :
	var cam: Camera3D = _view_cam()
	if not Util.is_valid(cam):
		_aimed_circle = null
		return
	var forward: Vector3 = - cam.global_transform.basis.z
	var best: Node3D = null
	var best_angle: float = LOOK_AIM_ANGLE
	for entry in _markers:
		var target = entry.circle
		if not _can_look_from(target) or not entry.marker.visible:
			continue
		var to_marker: Vector3 = _circle_marker_position(target) - cam.global_position
		if to_marker.length_squared() < 0.0001:
			continue
		var angle: float = forward.angle_to(to_marker)
		if angle < best_angle:
			best_angle = angle
			best = target
	if best != _aimed_circle and best != null:
		Util.simple_message(L10n.tr_msg("tc_projection_look_from"))
	_aimed_circle = best

func _look_from(target: Node3D) -> void :
	_switching = true
	_aimed_circle = null
	Util.screen_fade_in_out()
	Util.timer(self, LOOK_SWITCH_DELAY, 
		func():
			_switching = false
			if _ending or not Util.is_valid(target):
				return
			if target == circle:
				_return_to_body()
				Util.simple_message(L10n.tr_msg("tc_sulfur_projection_leave"))
			else:
				_move_view_to(target)
				if _remote_action(target) != "":
					Util.simple_message(L10n.tr_msg("tc_projection_remote_hint"))
				else:
					Util.simple_message(L10n.tr_msg("tc_projection_return"))
	)





func _remote_action(target: Node3D) -> String:
	if not Util.is_valid(target) or not REMOTE_USE_ACTIONS.has(target.drawn_symbol):
		return ""
	var player = Util.Player()
	if not Util.is_valid(player) or not player.alchemy_symbols.has(target.drawn_symbol):
		return ""
	return REMOTE_USE_ACTIONS[target.drawn_symbol][0]

func _offer_remote_use() -> void :
	var label: String = REMOTE_USE_ACTIONS[_view_circle.drawn_symbol][1]
	Util.multiple_messages([L10n.tr_msg("tc_projection_remote_prompt")], true, 
		[_event_remote_use, _event_return, null], 
		[L10n.tr_msg(label), L10n.tr_msg("tc_projection_return_choice"), L10n.tr_msg("Done")])


func emit(s: String) -> void :
	if _ending or _switching:
		return
	match s:
		"remote_use":
			_use_remote()
		"return":
			if _view_circle:
				_look_from(circle)

func _use_remote() -> void :
	var target: Node3D = _view_circle
	var action: String = _remote_action(target)
	var player = Util.Player()
	if action == "" or not Util.is_valid(player):
		return
	if player.get_sanity() < REMOTE_USE_SANITY_COST:
		Util.simple_message(L10n.tr_msg("tc_projection_remote_no_sanity"))
		return
	player.add_sanity( - REMOTE_USE_SANITY_COST)


	end()
	target.emit(action)
	var session = preload("res://scripts/mp/session/mp_session.gd").current()
	if action == "save_game" and session != null and session.is_online():
		session.get_node("MPSaves").set_remote_altar_source(target, circle)

func _make_event(emit_string: String) -> EventEmit:
	var event: = EventEmit.new()
	event.target = self
	event.emit_string = emit_string
	event.persist = false
	add_child(event)
	return event

func _move_view_to(target: Node3D) -> void :
	var player = Util.Player()
	if not Util.is_valid(player):
		return
	var cam: Camera3D = player.cam
	if not _remote_cam:
		_remote_cam = Camera3D.new()
		_remote_cam.fov = cam.fov
		_remote_cam.near = cam.near
		_remote_cam.far = cam.far
		_remote_cam.keep_aspect = cam.keep_aspect
		_remote_cam.cull_mask = cam.cull_mask
		_remote_cam.attributes = cam.attributes
		_remote_cam.environment = cam.environment
		_remote_cam.compositor = cam.compositor





		cam.get_viewport().add_child(_remote_cam)


	_remote_eye = target.global_position + Vector3.UP * (cam.global_position.y - player.global_position.y)
	_view_circle = target
	_sync_remote_cam()
	_remote_cam.make_current()
	_open_culling_around(target)
	_apply_strength()


func _sync_remote_cam() -> void :
	if not _remote_cam:
		return
	var player = Util.Player()
	if not Util.is_valid(_view_circle) or not Util.is_valid(player):
		_return_to_body()
		return
	_remote_cam.global_transform = Transform3D(player.cam.global_basis, _remote_eye)

func _return_to_body() -> void :
	_view_circle = null
	_aimed_circle = null
	var none: Array[EntityCulling] = []
	_set_opened_areas(none)
	if not _remote_cam:
		return
	var player = Util.Player()

	if is_instance_valid(_remote_cam) and _remote_cam.current and Util.is_valid(player) and player.cam.is_inside_tree():
		player.cam.make_current()
	if is_instance_valid(_remote_cam):
		_remote_cam.queue_free()
	_remote_cam = null





func _open_culling_around(target: Node3D) -> void :
	var query: = PhysicsPointQueryParameters3D.new()
	query.position = target.global_position + Vector3.UP * CIRCLE_MARKER_HEIGHT
	query.collide_with_areas = true
	query.collide_with_bodies = false
	query.collision_mask = CULLING_LAYER_MASK
	var areas: Array[EntityCulling] = []
	for hit in target.get_world_3d().direct_space_state.intersect_point(query, 32):
		if hit.collider is EntityCulling:
			areas.append(hit.collider)
	_set_opened_areas(areas)

func _set_opened_areas(areas: Array[EntityCulling]) -> void :
	for area in _opened_areas:

		if is_instance_valid(area) and area.is_inside_tree() and not (area in areas):
			area.close_for_remote_view()
	for area in areas:
		if not (area in _opened_areas):
			area.open_for_remote_view()
	_opened_areas = areas

func _make_marker_sprite(texture: Texture2D, width: float, priority: int) -> Sprite3D:
	var sprite: = Sprite3D.new()
	sprite.texture = texture
	sprite.pixel_size = width / maxf(texture.get_width(), 1.0)
	sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	sprite.no_depth_test = true
	sprite.shaded = false
	sprite.double_sided = true
	sprite.render_priority = priority
	sprite.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sprite.ignore_occlusion_culling = true
	sprite.modulate = CIRCLE_COLOR
	sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	return sprite




func _use_glow_material(sprite: Sprite3D, energy: float) -> void :
	var mat: = ShaderMaterial.new()
	mat.shader = MARKER_SHADER
	mat.render_priority = sprite.render_priority
	mat.set_shader_parameter("marker_texture", sprite.texture)
	mat.set_shader_parameter("energy", energy)
	sprite.material_override = mat



static var _bold_cache: Dictionary = {}
func _bold_texture(source: Texture2D) -> Texture2D:
	var key: String = source.resource_path
	if _bold_cache.has(key):
		return _bold_cache[key]
	var image: Image = source.get_image()
	if image == null:
		return source
	if image.is_compressed():
		image.decompress()
	image.convert(Image.FORMAT_RGBA8)


	image.generate_mipmaps()
	image.resize(MARKER_TEXTURE_SIZE, MARKER_TEXTURE_SIZE, Image.INTERPOLATE_TRILINEAR)
	for y in MARKER_TEXTURE_SIZE:
		for x in MARKER_TEXTURE_SIZE:
			var a: float = image.get_pixel(x, y).a
			image.set_pixel(x, y, Color(1, 1, 1, minf(a * MARKER_LINE_BOOST, 1.0)))
	image.generate_mipmaps()
	var texture: = ImageTexture.create_from_image(image)
	_bold_cache[key] = texture
	return texture
