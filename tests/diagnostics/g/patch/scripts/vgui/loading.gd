extends Control

@onready var sleep_images: Array[Node] = [
	$Images / MRI1, $Images / MRI2, $Images / MRI3, $Images / MRI4, $Images / MRI5, $Images / MRI6, $Images / MRI7, $Images / MRI8
]
@onready var progress_label: Label = $MarginContainer / ProgresLabel
@onready var white_screen: ColorRect = $WhiteRect

var sleep_image_indices: Array[int]
var _image_index: int
var _prev_image: Node
var _next_image: Node
var _percentage: float = 0.0
var _ready_completed: bool = false
var _started_process: bool = false






var _level: Node


var _load_path: String
var _load_collected: bool = false

# The original custom engine can deadlock ResourceCache against the rendering
# command queue while a worker loads textures and this UI flushes queued frees.
# Keep the original loading UI/split-frame scene lifecycle; only co-op scene
# resource acquisition is synchronous. LoadingConnectionGuard covers this pause.
var _coop_sync_requested: bool = false
var _coop_sync_scene: PackedScene


var _is_fading: bool = false
var _fade_t: float = 0.0
var _hold_timer: float = 0.0
const HOLD_DURATION: float = 0.9
const FADE_DURATION: float = 0.35


var _scanline_glow: ColorRect
var _scanline: ColorRect


var _mri_font: Font
var _mri_font_size: int = 14
var _image_num_label: Label
var _acq_label: Label
var _acq_blink_timer: float = 0.0
var _acq_visible: bool = true
var _crosshair_h: ColorRect
var _crosshair_v: ColorRect


var _current_brightness: float = 1.0


var _label_flicker_timer: float = 0.0

const MRI_COLOR: = Color(0.78, 0.82, 0.85)
const MRI_DIM: = Color(0.45, 0.5, 0.53)





const LOADING_MAX_FPS: = 60
var _max_fps_before: int = -1

func _ready() -> void :
	_batch_native_diag("ready_begin")

	get_tree().paused = false
	_max_fps_before = Engine.max_fps
	if Engine.max_fps == 0 or Engine.max_fps > LOADING_MAX_FPS:
		Engine.max_fps = LOADING_MAX_FPS
	var scaling_factor = Util.get_ui_scaling_factor()
	progress_label.add_theme_font_size_override("font_size", 30 * scaling_factor)
	$MarginContainer.add_theme_constant_override("margin_right", 25 * scaling_factor)
	$MarginContainer.add_theme_constant_override("margin_bottom", 25 * scaling_factor)
	$Images.scale = Vector2(0.5, 0.5) * max(0.3, scaling_factor)
	_percentage = 0.0
	if !Util.next_scene_path.is_empty():
		call_deferred("_load_threaded_request")
	if Util.prev_scene_name == "tutorial" or Util.next_scene_path.contains("ending"):
		white_screen.modulate.a = 1.0
		progress_label.modulate.r = 0
		progress_label.modulate.b = 0
		progress_label.modulate.g = 0
	else:
		white_screen.modulate.a = 0.0
		progress_label.modulate.r = 1
		progress_label.modulate.b = 1
		progress_label.modulate.g = 1
	for i in sleep_images.size():
		sleep_image_indices.push_back(i)
	sleep_image_indices.shuffle()
	for t in sleep_images.size():
		sleep_images[t].modulate.a = 0.0
	_prev_image = sleep_images[sleep_image_indices[0]]
	_prev_image.modulate.a = 1.0
	_image_index = 1
	_hold_timer = HOLD_DURATION
	_is_fading = false
	progress_label.text = "0%"

	_mri_font = ResourceLoader.load("res://resources/fonts/ModernDOS9x16.ttf")
	_mri_font_size = int(14 * scaling_factor)

	var vp = get_viewport_rect().size


	_scanline_glow = ColorRect.new()
	_scanline_glow.color = Color(1, 1, 1, 0.06)
	_scanline_glow.size = Vector2(vp.x, 30)
	add_child(_scanline_glow)

	_scanline = ColorRect.new()
	_scanline.color = Color(1, 1, 1, 0.55)
	_scanline.size = Vector2(vp.x, 3)
	add_child(_scanline)


	_crosshair_h = ColorRect.new()
	_crosshair_h.color = Color(MRI_COLOR.r, MRI_COLOR.g, MRI_COLOR.b, 0.25)
	_crosshair_h.size = Vector2(vp.x, 1)
	_crosshair_h.position = Vector2(0, vp.y * 0.5)
	add_child(_crosshair_h)

	_crosshair_v = ColorRect.new()
	_crosshair_v.color = Color(MRI_COLOR.r, MRI_COLOR.g, MRI_COLOR.b, 0.25)
	_crosshair_v.size = Vector2(1, vp.y)
	_crosshair_v.position = Vector2(vp.x * 0.5, 0)
	add_child(_crosshair_v)


	var pad: = int(10 * scaling_factor)


	var patient_lines: = [
		"PT: [REDACTED]", 
		"ID: 4712-0049", 
		"DOB: --/--/----", 
		"SEX: --", 
	]
	for li in patient_lines.size():
		var lbl: = _mri_label(patient_lines[li], MRI_COLOR)
		lbl.position = Vector2(pad, pad + li * (_mri_font_size + 3))
		add_child(lbl)


	var scanner_lines: = [
		"NEUROLOGY DEPT", 
		"T2-FLAIR AXIAL", 
		"3.0T  HEAD", 
	]
	for li in scanner_lines.size():
		var lbl: = _mri_label(scanner_lines[li], MRI_COLOR)
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		lbl.size.x = vp.x - pad * 2
		lbl.position = Vector2(pad, pad + li * (_mri_font_size + 3))
		add_child(lbl)


	var param_lines: = [
		"TR: 9000ms   TE: 90ms", 
		"TI: 2500ms   FA: 150°", 
		"SL: 5.0mm    SP: 1.2mm", 
	]
	var bl_y: float = vp.y - pad - param_lines.size() * (_mri_font_size + 3)
	for li in param_lines.size():
		var lbl: = _mri_label(param_lines[li], MRI_DIM)
		lbl.position = Vector2(pad, bl_y + li * (_mri_font_size + 3))
		add_child(lbl)


	_image_num_label = _mri_label("IM: 1 / 8", MRI_COLOR)
	_image_num_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_image_num_label.size.x = vp.x - pad * 2
	_image_num_label.position = Vector2(pad, vp.y - pad * 4 - _mri_font_size * 2)
	add_child(_image_num_label)


	_acq_label = _mri_label("● ACQ", MRI_COLOR)
	_acq_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_acq_label.size.x = vp.x - pad * 2
	_acq_label.position = Vector2(pad, vp.y - pad * 4 - _mri_font_size * 3 - 6)
	add_child(_acq_label)




	_batch_native_diag("ready_end")

func _mri_label(text: String, color: Color) -> Label:
	var lbl: = Label.new()
	lbl.text = text
	lbl.add_theme_font_override("font", _mri_font)
	lbl.add_theme_font_size_override("font_size", _mri_font_size)
	lbl.add_theme_color_override("font_color", color)
	lbl.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	lbl.add_theme_constant_override("shadow_offset_x", 1)
	lbl.add_theme_constant_override("shadow_offset_y", 1)
	lbl.size = Vector2(400, _mri_font_size + 4)
	return lbl


func _load_threaded_request():
	_batch_native_diag("load_request_begin")

	_print_gpu_memory("before load, from %s" % Util.prev_scene_name if not Util.prev_scene_name.is_empty() else "before load")


	var coop_session: Node = get_node_or_null("/root/MPSession")
	if coop_session != null and coop_session.is_online():
		_coop_sync_requested = true
		# Let the original loading screen draw before the blocking resource read.
		await get_tree().process_frame
		await get_tree().process_frame
		var started_ms := Time.get_ticks_msec()
		_coop_sync_scene = ResourceLoader.load(Util.next_scene_path, "PackedScene") as PackedScene
		# No threaded request exists to collect if this screen is removed.
		_load_path = ""
		_ready_completed = true
		print("COOP_LOAD_SYNC: ", Util.next_scene_path, " elapsed_ms=", Time.get_ticks_msec() - started_ms, " ok=", _coop_sync_scene != null)
		return

	var err: = ResourceLoader.load_threaded_request(Util.next_scene_path, "", FS.game_options["threaded_level_loading"])

	assert (err == OK)
	if err == OK:
		_load_path = Util.next_scene_path
	_ready_completed = true






func _print_gpu_memory( when : String) -> void :
	print("[Loading] GPU memory (%s): %d MB used, %d MB textures, %d MB buffers" % [
		when , 
		_gpu_memory(RenderingDevice.MEMORY_TOTAL) / 1048576.0, 
		_gpu_memory(RenderingDevice.MEMORY_TEXTURES) / 1048576.0, 
		_gpu_memory(RenderingDevice.MEMORY_BUFFERS) / 1048576.0, 
	])




func _gpu_memory(type: RenderingDevice.MemoryType) -> float:
	var rd: = RenderingServer.get_rendering_device()
	return rd.get_memory_usage(type) if rd else 0.0


const MAIN_MENU_PATH: = "res://scenes/root.tscn"



func _back_to_main_menu() -> void :
	if Util.next_scene_path != MAIN_MENU_PATH:
		Util.change_to_scene(MAIN_MENU_PATH, "", true)


func _exit_tree() -> void :
	if _max_fps_before >= 0:
		Engine.max_fps = _max_fps_before
		_max_fps_before = -1
	Util.release_shared_resources()
	if not _load_path.is_empty() and not _load_collected:
		Util.collect_threaded_load_later(_load_path)
		_load_collected = true

	if is_instance_valid(_level) and not _level.is_inside_tree():
		_level.free()





func _swap_to_level() -> void :

	var tree: = get_tree()


	var level: = _level
	_level = null
	queue_free()
	tree.root.remove_child(self)
	tree.root.add_child(level)
	tree.current_scene = level

	tree.root.update_mouse_cursor_state()
	tree.scene_changed.emit()
	_print_gpu_memory("level added")


func _process(delta: float) -> void :
	if !_ready_completed:

		return
	if _level != null:
		_swap_to_level()
		return
	if !Util.next_scene_path.is_empty() and not _load_collected:
		var progress = []
		if !_started_process:

			_started_process = true
		var status: int
		if _coop_sync_requested:
			progress.append(1.0)
			status = ResourceLoader.THREAD_LOAD_LOADED if _coop_sync_scene != null else ResourceLoader.THREAD_LOAD_FAILED
		else:
			status = ResourceLoader.load_threaded_get_status(Util.next_scene_path, progress)
		progress_label.text = str(floor(progress[0] * 100)) + "%"
		if _percentage != progress[0]:

			_percentage = progress[0]
		if status == ResourceLoader.THREAD_LOAD_LOADED:
			for t in sleep_images.size():
				sleep_images[t].modulate.a = 0.0
			var packed_scene: PackedScene
			if _coop_sync_requested:
				packed_scene = _coop_sync_scene
				_coop_sync_scene = null
			else:
				packed_scene = ResourceLoader.load_threaded_get(Util.next_scene_path)
			_load_collected = true
			Util.release_next_scene()
			Util.release_shared_resources()

			_print_gpu_memory("loaded")
			if not Util.LOADING_SPLIT_FRAMES:
				get_tree().change_scene_to_packed(packed_scene)
				return


			_level = packed_scene.instantiate()

			if _level == null:
				push_error("[Loading] Building %s failed." % Util.next_scene_path)
				_back_to_main_menu()
			return
		if status == ResourceLoader.THREAD_LOAD_FAILED or status == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			push_error("[Loading] Loading %s failed (status %d)." % [Util.next_scene_path, status])
			if status == ResourceLoader.THREAD_LOAD_FAILED and not _coop_sync_requested:
				ResourceLoader.load_threaded_get(Util.next_scene_path)
			_load_collected = true
			Util.release_next_scene()
			Util.release_shared_resources()
			_back_to_main_menu()

	var vp_h = get_viewport_rect().size.y

	if !_is_fading:
		var scan_progress = 1.0 - (_hold_timer / HOLD_DURATION)
		var beam_y = scan_progress * vp_h

		_scanline.color.a = randf_range(0.45, 0.65)
		_scanline.position.y = beam_y - 1.5
		_scanline.modulate.a = 0.75

		_scanline_glow.position.y = beam_y - 28.0
		_scanline_glow.modulate.a = 0.75


		_acq_blink_timer += delta
		if _acq_blink_timer >= 0.5:
			_acq_blink_timer = 0.0
			_acq_visible = !_acq_visible
		_acq_label.visible = _acq_visible
	else:
		_scanline.modulate.a = 0.0
		_scanline_glow.modulate.a = 0.0
		_acq_label.visible = false


	_label_flicker_timer += delta
	if _label_flicker_timer >= 0.08:
		_label_flicker_timer = 0.0
		progress_label.modulate.a = randf_range(0.75, 1.0)


	if _is_fading:
		_fade_t += delta / FADE_DURATION
		if _fade_t >= 1.0:
			_prev_image.modulate = Color(1, 1, 1, 0)
			_next_image.modulate = Color(1, 1, 1, 1)
			_prev_image = _next_image
			_image_index = (_image_index + 1) % sleep_images.size()
			_image_num_label.text = "IM: %d / %d" % [_image_index + 1, sleep_images.size()]
			_is_fading = false
			_hold_timer = HOLD_DURATION
		else:
			var ease_t = smoothstep(0.0, 1.0, _fade_t)
			var b: = _current_brightness
			_prev_image.modulate = Color(b, b, b, 1.0 - ease_t)
			_next_image.modulate.a = ease_t
	else:
		_hold_timer -= delta
		if _hold_timer <= 0.0:
			_next_image = sleep_images[sleep_image_indices[_image_index]]

			_current_brightness = randf_range(0.5, 0.75) if randf() < 0.3 else 1.0
			_fade_t = 0.0
			_is_fading = true

# PRIVATE DIAGNOSTIC OVERLAY ONLY. No lifecycle control is changed.
func _enter_tree() -> void:
	_batch_native_diag("enter_tree")
func _batch_native_diag(stage: String) -> void:
	if not "--batch-native-diagnostics" in OS.get_cmdline_user_args(): return
	print("BATCH_NATIVE_DIAG LOADING ", stage, " destination=", Util.next_scene_path, " ms=", Time.get_ticks_msec())
