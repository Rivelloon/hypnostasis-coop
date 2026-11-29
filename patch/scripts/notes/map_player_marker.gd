extends Control
class_name MapPlayerMarker
















const _RADIUS_RATIO: = 0.0352


const _OFFSET_RATIO: = 0.5
const _COLOR: = Color(0.5, 0.04, 0.04, 0.85)
const _CIRCLE: = preload("res://resources/textures/vgui/map_circle.png")



const _CIRCLE_RING_RATIO: = 0.86



const _SCHEMATIC_POWER: = 4.0






const _SCHEMATIC_HEIGHT_WEIGHT: = 2.0

var _world_to_map: Transform2D


var _anchor_world: PackedVector2Array
var _anchor_miss: PackedVector2Array


var _schematic: = false
var _anchor_world_3d: PackedVector3Array
var _anchor_map: PackedVector2Array
var _offset: Vector2
var _circle_rotation: float

# Presentation only: positions use the existing pose stream; no saved state.
var _map_scenes: PackedStringArray
var _labels: Dictionary = {}
var _markers: Array = []
var _refresh_time := 0.0
const TEAM_COLORS := [Color(0.12, 0.48, 0.86), Color(0.12, 0.62, 0.3), Color(0.7, 0.35, 0.8)]

static func _session() -> Node:
	return Engine.get_main_loop().root.get_node_or_null("MPSession")

static func _online() -> bool:
	var s := _session()
	return s != null and s.is_online()

static func region_for(player: Player) -> String:
	var area := player.get_map_override_area()
	return area.map_of_scene if area != null else Util.get_simple_filename_from_res_path(Util.World().scene_file_path)


static func attach(overlay: Control) -> void :


	if Util.is_hard_or_harder():
		return



	var anchors: = overlay.find_children("*", "MapAnchor", true, false).filter(
		func(a: Node) -> bool: return a.world_xz != Vector2.ZERO)
	if anchors.size() < 3:
		return
	var player: = Util.Player()
	if player == null or Util.World() == null:
		return


	var current_map: = player.get_current_scene_map()
	if _online():
		# Notes can include a neighbouring map sheet (e.g. the abattoir tunnel).
		# Only known sheets are considered; never grant undiscovered maps.
		current_map = null
		for note in player.notes.values():
			if note.map_scene != null and note.map_scene.resource_path == overlay.scene_file_path:
				current_map = note
				break
	if current_map == null or current_map.map_scene == null or current_map.map_scene.resource_path != overlay.scene_file_path:
		return




	var marker: = MapPlayerMarker.new()
	marker._map_scenes = current_map.map_of_scenes
	if current_map.map_schematic:
		var world_3d: = PackedVector3Array()
		var map_points: = PackedVector2Array()
		for a in anchors:
			world_3d.append(_schematic_space(a.get_world_position()))
			map_points.append(a.get_map_point())
		marker._schematic = true
		marker._anchor_world_3d = world_3d
		marker._anchor_map = map_points
	else:
		var world: = PackedVector2Array()
		var map_points: = PackedVector2Array()
		for a in anchors:
			world.append(a.world_xz)
			map_points.append(a.get_map_point())
		var world_to_map: = _fit_anchors(world, map_points)
		if world_to_map == Transform2D():
			push_warning("%s: MapAnchors are in a line or share a world position; no player marker." % overlay.scene_file_path)
			marker.free()
			return
		var miss: = PackedVector2Array()
		for i in world.size():
			miss.append(map_points[i] - world_to_map * world[i])
		marker._world_to_map = world_to_map
		marker._anchor_world = world
		marker._anchor_miss = miss

	marker._offset = Vector2.from_angle(randf() * TAU) * randf() * _OFFSET_RATIO

	marker._circle_rotation = randf() * TAU

	anchors[0].get_parent().add_child(marker)







static func _fit_anchors(world: PackedVector2Array, map_points: PackedVector2Array) -> Transform2D:
	var mean_w: = Vector2.ZERO
	var mean_m: = Vector2.ZERO
	for i in world.size():
		mean_w += world[i]
		mean_m += map_points[i]
	mean_w /= world.size()
	mean_m /= world.size()

	var sww: = Transform2D(Vector2.ZERO, Vector2.ZERO, Vector2.ZERO)
	var smw: = Transform2D(Vector2.ZERO, Vector2.ZERO, Vector2.ZERO)
	for i in world.size():
		var dw: = world[i] - mean_w
		var dm: = map_points[i] - mean_m
		sww.x += dw * dw.x
		sww.y += dw * dw.y
		smw.x += dm * dw.x
		smw.y += dm * dw.y
	var trace: = sww.x.x + sww.y.y
	if trace <= 0.0 or sww.determinant() < trace * trace * 0.001:
		return Transform2D()
	var linear: = smw * sww.affine_inverse()
	linear.origin = mean_m - linear.basis_xform(mean_w)
	return linear








func _map_point(world: Vector2) -> Vector2:
	var correction: = Vector2.ZERO
	var total_weight: = 0.0
	for i in _anchor_world.size():
		var d2: = world.distance_squared_to(_anchor_world[i])
		if d2 < 0.0001:
			return _world_to_map * world + _anchor_miss[i]
		var w: = 1.0 / d2
		correction += _anchor_miss[i] * w
		total_weight += w
	return _world_to_map * world + correction / total_weight








func _schematic_point(world: Vector3) -> Vector2:
	var p: = _schematic_space(world)
	var total: = Vector2.ZERO
	var total_weight: = 0.0
	for i in _anchor_world_3d.size():
		var d2: = p.distance_squared_to(_anchor_world_3d[i])
		if d2 < 0.0001:
			return _anchor_map[i]
		var w: = pow(d2, - _SCHEMATIC_POWER * 0.5)
		total += _anchor_map[i] * w
		total_weight += w
	return total / total_weight

static func _schematic_space(world: Vector3) -> Vector3:
	return Vector3(world.x, world.y * _SCHEMATIC_HEIGHT_WEIGHT, world.z)

func _ready() -> void :
	mouse_filter = MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	resized.connect(queue_redraw)

func _draw() -> void :
	if _online():
		_draw_team()
		return
	var player: = Util.Player()
	if player == null or size.x <= 0.0 or size.y <= 0.0:
		return
	var pos: = player.global_position
	var point: = _schematic_point(pos) if _schematic else _map_point(Vector2(pos.x, pos.z))
	var radius: = size.x * _RADIUS_RATIO




	var margin: = Vector2(radius, radius)
	var center: = (point * size + _offset * radius).clamp(margin, size - margin)
	var half: = radius / _CIRCLE_RING_RATIO
	draw_set_transform(center, _circle_rotation)
	draw_texture_rect(_CIRCLE, Rect2( - half, - half, half * 2.0, half * 2.0), false, _COLOR)
	draw_set_transform(Vector2.ZERO)


# Return feet/corpse positions, never the spectator camera position.
func team_entries() -> Array:
	var out: Array = []
	var p := Util.Player()
	var s := _session()
	if not _online() or p == null or Util.World() == null or s._my_scene == "": return out
	var board := s.get_node("Scoreboard")
	var life := s.get_node("PartyLife")
	var mine: int = s.multiplayer.get_unique_id()
	if region_for(p) in _map_scenes:
		out.append({"id":mine, "position":p.global_position, "name":board.display_name(mine), "self":true, "down":p._dead, "dead":life.is_dead(mine)})
	var ids: Array = s.get_remote_players().keys()
	ids.sort()
	for id in ids:
		var remote = s.get_remote_players()[id]
		if not is_instance_valid(remote) or not remote.visible or not remote._has_state: continue
		if id not in s.peers_in_scene() or remote._last_state_ms < 0 or Time.get_ticks_msec() - remote._last_state_ms > 3000: continue
		if remote.get_meta("coop_map_scene", "") != s._my_scene or remote.get_meta("coop_map_region", "") not in _map_scenes: continue
		out.append({"id":id, "position":remote.global_position, "name":board.display_name(id), "self":false, "down":remote.is_dead(), "dead":life.is_dead(id)})
	return out

func _process(delta: float) -> void:
	if not is_visible_in_tree(): return
	_refresh_time += delta
	if _refresh_time < 0.1: return
	_refresh_time = 0.0
	_refresh_team()
	queue_redraw()

func _refresh_team() -> void:
	_markers.clear()
	for label in _labels.values(): label.hide()
	if not _online() or Util.is_hard_or_harder() or size.x <= 0 or size.y <= 0: return
	var font_size := clampi(int(size.x * 0.024), 16, 24)
	var occupied: Array[Rect2] = []
	var radius := size.x * _RADIUS_RATIO
	var peer_color := 0
	var active: Array = []
	for entry in team_entries():
		var pos: Vector3 = entry.position
		var point := _schematic_point(pos) if _schematic else _map_point(Vector2(pos.x, pos.z))
		var center := (point * size + _offset * radius).clamp(Vector2.ONE * radius, size - Vector2.ONE * radius)
		var color: Color = _COLOR if entry.self else TEAM_COLORS[peer_color % TEAM_COLORS.size()]
		if not entry.self: peer_color += 1
		var label: Label = _labels.get(entry.id)
		if label == null:
			label = Label.new()
			label.mouse_filter = MOUSE_FILTER_IGNORE
			label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
			label.add_theme_font_override("font", L10n.get_ui_font())
			label.add_theme_color_override("font_color", Color.WHITE)
			label.add_theme_color_override("font_outline_color", Color(0.05, 0.05, 0.05, 0.95))
			label.add_theme_constant_override("outline_size", 5)
			label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			add_child(label)
			_labels[entry.id] = label
		var zh := TranslationServer.get_locale().begins_with("zh")
		var text: String = str(entry.name).replace("\n", " ").replace("\r", " ").replace("\t", " ").left(32)
		if entry.self: text += "（我）" if zh else " (me)"
		if entry.dead: text += " · 死亡" if zh else " · Dead"
		elif entry.down: text += " · 倒地" if zh else " · Down"
		label.text = text
		label.tooltip_text = text
		label.add_theme_font_size_override("font_size", font_size)
		var extent := Vector2(minf(size.x * 0.42, label.get_theme_font("font").get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x + 8), font_size + 10)
		label.size = extent
		var rect := _label_rect(center, extent, radius, occupied)
		label.position = rect.position
		label.show()
		occupied.append(rect)
		active.append(entry.id)
		_markers.append({"center":center, "radius":radius, "color":color, "rect":rect})
	for id in _labels.keys():
		if id not in active:
			_labels[id].queue_free()
			_labels.erase(id)

func _label_rect(center: Vector2, extent: Vector2, radius: float, occupied: Array[Rect2]) -> Rect2:
	var start := center + Vector2(radius * 0.65, radius * 0.65)
	var best := Rect2(start.clamp(Vector2.ONE * 4, (size - extent - Vector2.ONE * 4).max(Vector2.ONE * 4)), extent)
	for step in range(12):
		var offset := Vector2(0, (extent.y + 4) * ((step + 1) / 2) * (1 if step % 2 else -1)) if step > 0 else Vector2.ZERO
		var rect := Rect2((start + offset).clamp(Vector2.ONE * 4, (size - extent - Vector2.ONE * 4).max(Vector2.ONE * 4)), extent)
		var clear := true
		for other in occupied:
			if rect.grow(2).intersects(other): clear = false; break
		if clear: return rect
	return best

func _draw_team() -> void:
	for marker in _markers:
		var center: Vector2 = marker.center
		var rect: Rect2 = marker.rect
		draw_line(center, center.clamp(rect.position, rect.end), marker.color, 1.5, true)
		var half: float = marker.radius / _CIRCLE_RING_RATIO
		draw_set_transform(center, _circle_rotation)
		draw_texture_rect(_CIRCLE, Rect2(-half, -half, half * 2, half * 2), false, marker.color)
		draw_set_transform(Vector2.ZERO)
