extends Camera3D
const CoopUI = preload("res://scripts/coop/ui_input_guard.gd")
## A local view in the dead player's SubViewport. Network pose and rescue still use player.cam.
var session: Node
var player: Node
var target_id := 0
var orbit_yaw := 0.0
var orbit_pitch := 0.16
var orbit_distance := 2.85
var orbit_target := 0
var _caption: Label
var _hid_death_screen := false

func _ready() -> void:
	top_level = true
	process_mode = Node.PROCESS_MODE_ALWAYS
	fov = player.cam.fov
	near = 0.05
	far = player.cam.far
	cull_mask = player.cam.cull_mask
	# The teammate's head is on the layer excluded by the first-person view.
	set_cull_mask_value(8, true)
	_caption = Label.new()
	_caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	player.hud.add_child(_caption)
	_caption.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_caption.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_caption.position.y += 24
	_caption.add_theme_color_override("font_outline_color", Color.BLACK)
	_caption.add_theme_constant_override("outline_size", 4)
	_caption.add_theme_font_override("font", CoopUI.font())
	_caption.hide()

func _eligible() -> Array:
	var ids := []
	for id in session.get_remote_players():
		var actor = session.get_remote_players()[id]
		if id in session.peers_in_scene() and is_instance_valid(actor) and actor._has_state and actor.is_visible_in_tree() and not actor.is_dead():
			ids.append(id)
	ids.sort()
	return ids

func _physics_process(_delta: float) -> void:
	if not player._dead or not session.is_online() or session._group_reloading or Util.Player() != player:
		release_view()
		queue_free()
		return
	if preload("res://scripts/coop/presentation_view.gd").active(player):
		_caption.hide()
		_hid_death_screen = true
		if not Util.World().is_ending: player.hud.screen_die.hide()
		return
	if get_tree().paused:
		_caption.hide()
		return
	if not current and not player.cam.current:
		# Authored cinematic owns the viewport, including for dead spectators.
		_caption.hide()
		_hid_death_screen = true
		player.hud.screen_die.hide()
		return
	var ids := _eligible()
	if ids.is_empty():
		release_view()
		return
	if not ids.has(target_id):
		target_id = ids[0]
	var actor = session.get_remote_players()[target_id]
	var feed = session.get_node_or_null("SpectatorFeed")
	var interaction: Dictionary = feed.interaction_view(target_id) if feed != null and feed.local_view_allowed(player) else {}
	if not interaction.is_empty():
		global_transform = interaction.camera
		fov = clampf(float(interaction.fov), 20.0, 140.0)
	else:
		_follow_third_person(actor)
	make_current()
	if player.hud.screen_die.visible:
		_hid_death_screen = true
		player.hud.screen_die.hide()
	var zh := TranslationServer.get_locale().begins_with("zh")
	var hint := "   移动鼠标旋转 · 滚轮缩放" if zh else "   Mouse to orbit · Scroll to zoom"
	if ids.size() > 1: hint += " · 鼠标左右键切换队友" if zh else " · Click left/right to switch"
	_caption.text = ("旁观 · " if zh else "Spectating · ") + actor._short_name() + hint
	_caption.visible = not player.hud.esc_menu.visible and interaction.is_empty()

func _follow_third_person(actor: Node3D) -> void:
	fov = player.cam.fov
	var height := clampf(actor.eye_position.y - actor._feet_target.y, 0.7, 2.1)
	var pivot: Vector3 = actor.global_position + Vector3.UP * height
	if orbit_target != target_id:
		orbit_target = target_id
		orbit_yaw = actor.global_rotation.y
	var direction := Vector3(sin(orbit_yaw) * cos(orbit_pitch), sin(orbit_pitch), cos(orbit_yaw) * cos(orbit_pitch))
	var arm := direction * orbit_distance
	var query := PhysicsRayQueryParameters3D.create(pivot, pivot + arm, 32769)
	query.exclude = [player.get_rid()]
	var hit: Dictionary = player.get_world_3d().direct_space_state.intersect_ray(query)
	var distance := arm.length()
	if not hit.is_empty():
		distance = maxf(0.0, pivot.distance_to(hit.position) - 0.18)
	global_position = pivot + arm.normalized() * distance
	look_at(global_position - direction, Vector3.UP)

func handle_switch(event: InputEvent) -> bool:
	if not current or get_tree().paused or player.hud.esc_menu.visible:
		return false
	var feed = session.get_node_or_null("SpectatorFeed")
	if CoopUI.text_entry_active(get_tree()) or (feed != null and not feed.local_view_allowed(player)): return false
	var direction := 0
	if event is InputEventKey and event.pressed and not event.echo:
		var code: int = event.physical_keycode if event.physical_keycode != 0 else event.keycode
		if code in [KEY_BRACKETRIGHT, KEY_PAGEDOWN]: direction = 1
		elif code in [KEY_BRACKETLEFT, KEY_PAGEUP]: direction = -1
	elif event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_LEFT: direction = 1
			MOUSE_BUTTON_RIGHT: direction = -1
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				if feed != null and not feed.interaction_view(target_id).is_empty(): return false
				var steps := maxf(0.1, event.factor)
				orbit_distance = clampf(orbit_distance + (0.5 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -0.5) * steps, 0.6, 6.0)
				return true
	elif event is InputEventMouseMotion:
		if feed != null and not feed.interaction_view(target_id).is_empty(): return false
		orbit_yaw -= event.relative.x * 0.004
		orbit_pitch = clampf(orbit_pitch + event.relative.y * 0.004, -1.2, 1.35)
		return true
	if direction == 0: return false
	var ids := _eligible()
	if ids.size() < 2:
		return false
	target_id = ids[posmod(maxi(0, ids.find(target_id)) + direction, ids.size())]
	return true

func release_view() -> void:
	if current and is_instance_valid(player) and player.is_inside_tree() and is_instance_valid(player.cam) and player.cam.is_inside_tree():
		player.cam.make_current()
	if _hid_death_screen and is_instance_valid(player) and player._dead and is_instance_valid(player.hud):
		player.hud.screen_die.show()
	_hid_death_screen = false
	target_id = 0
	orbit_target = 0
	if is_instance_valid(_caption):
		_caption.hide()

func _exit_tree() -> void:
	# The viewport may already be tearing down. Never switch its cameras here.
	_hid_death_screen = false
	if is_instance_valid(_caption):
		_caption.queue_free()
