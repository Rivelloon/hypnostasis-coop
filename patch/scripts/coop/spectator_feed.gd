extends Node
## Read-only interaction view. Rendered frames cover notes, translated captions,
## dynamic passwords and local machine screens without replaying any callbacks.
## Only the currently watched survivor sends frames, only during interaction.
const UI = preload("res://scripts/coop/ui_input_guard.gd")
const PERIOD := 0.2
const LEASE_MS := 1500
const MAX_FRAME := 262144
var _subscribers: Dictionary = {}
var _target := 0
var _ticket := 0
var _heartbeat := 0.0
var _send_after := 0.0
var _capturing := false
var _context: Node
var _received_at := 0
var _view: Dictionary = {}
var _image: ImageTexture
var _layer: CanvasLayer
var _picture: TextureRect
var _backdrop: ColorRect
var _hint: Label
var _fallback: RichTextLabel
var frames_received := 0
var last_frame_bytes := 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	multiplayer.peer_disconnected.connect(func(peer):
		_subscribers.erase(peer)
		if peer == _target: _watch(0)
	)
	# Above ordinary recovery captions, otherwise the target's captured caption
	# and the viewer's own caption overlap. Active recovery always yields below.
	_layer = CanvasLayer.new(); _layer.layer = 99; add_child(_layer)
	_backdrop = ColorRect.new(); _backdrop.color = Color.BLACK; _layer.add_child(_backdrop)
	_picture = TextureRect.new(); _picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED; _layer.add_child(_picture)
	_hint = Label.new(); _hint.add_theme_font_override("font", UI.font())
	_hint.add_theme_color_override("font_outline_color", Color.BLACK); _hint.add_theme_constant_override("outline_size", 5)
	_hint.position = Vector2(24, 24); _layer.add_child(_hint)
	_fallback = RichTextLabel.new(); _fallback.bbcode_enabled = true
	_fallback.add_theme_font_override("normal_font", UI.font()); _layer.add_child(_fallback)
	for control in [_backdrop, _picture, _hint, _fallback]: control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hide()

func _player() -> Node:
	var world = Util.World()
	var p = Util.Player()
	if world == null or world != get_tree().current_scene or not world.is_inside_tree() or not world.is_node_ready(): return null
	return p if is_instance_valid(p) and p.is_inside_tree() and p.is_node_ready() else null

func _available(p: Node) -> bool:
	return p != null and get_parent().is_online() and not get_parent()._group_reloading and not get_parent().get_node("TravelCoordinator").is_busy() and not get_parent().get_node("SceneBarrier").is_waiting() and not get_parent().get_node("MPSaves").loading()

func _mode(p: Node) -> bool:
	return p != null and not p._dead and not p.hud.esc_menu.visible and not UI.text_entry_active(get_tree()) and (p.in_inspection() or p.in_focus() or p._reading_messages)

func local_view_allowed(p: Node) -> bool:
	if p == null or not p._dead or get_tree().paused or p.hud.esc_menu.visible or UI.text_entry_active(get_tree()): return false
	var recovery = get_parent().get_node("RecoveryPanel")
	if recovery._armed or recovery._error or recovery.is_waiting(): return false
	if preload("res://scripts/coop/presentation_view.gd").active(p): return false
	if get_parent().get_node("TutorialPresenter").is_presenting(): return false
	if p.should_enable_mouse() or (p._reading_messages and not get_parent()._is_downed_message(p.hud)): return false
	var sp = p.get_node_or_null("CoopSpectator")
	return sp != null and sp.current

func _process(delta: float) -> void:
	var p = _player()
	if p != _context or not _available(p):
		_context = p; _watch(0); _subscribers.clear(); _hide()
		return
	var sp = p.get_node_or_null("CoopSpectator")
	var wanted := int(sp.target_id) if local_view_allowed(p) else 0
	if wanted != _target: _watch(wanted)
	_heartbeat -= delta
	if _target != 0 and _heartbeat <= 0.0:
		_heartbeat = 0.5
		_subscribe.rpc_id(_target, Util.World().scene_file_path, _ticket)
	if _target == 0 or Time.get_ticks_msec() - _received_at > LEASE_MS or not _view.get("active", false):
		_hide()
	else:
		var size := get_viewport().get_visible_rect().size
		_backdrop.size = size; _picture.size = size
		_picture.texture = _image
		_picture.visible = _image != null; _backdrop.visible = _image != null
		_fallback.position = Vector2(60, size.y * .7); _fallback.size = Vector2(size.x - 120, size.y * .25)
		_fallback.text = str(_view.get("text", "")); _fallback.visible = _image == null
		_hint.text = UI.text("跟随交互 · 仅观看   [ / ] 或 PageUp / PageDown 切换", "Watching interaction · read only   [ / ] or PageUp / PageDown to switch")
		_hint.text += "\n" + get_parent().get_node("PartyLife").status_text()
		_hint.show()
	_send_after -= delta
	if _send_after <= 0.0 and not _capturing:
		_send_after = PERIOD
		_publish(p)

func _watch(peer: int) -> void:
	if peer == _target: return
	_target = peer; _ticket += 1; _heartbeat = 0.0
	_view.clear(); _image = null; _received_at = 0; _hide()

func _hide() -> void:
	if _layer != null:
		for child in _layer.get_children(): child.hide()

@rpc("any_peer", "call_remote", "unreliable_ordered", 1)
func _subscribe(scene: String, ticket: int) -> void:
	var peer := multiplayer.get_remote_sender_id()
	var p = _player()
	if not _available(p) or p._dead or Util.World().scene_file_path != scene: return
	var actor = get_parent().get_remote_players().get(peer)
	if peer not in get_parent().peers_in_scene() or not is_instance_valid(actor) or not actor.is_dead(): return
	_subscribers[peer] = {"ticket":ticket, "at":Time.get_ticks_msec()}

func _publish(p: Node) -> void:
	var audience: Dictionary = {}
	for peer in _subscribers.keys():
		var actor = get_parent().get_remote_players().get(peer)
		if Time.get_ticks_msec() - int(_subscribers[peer].at) > LEASE_MS or peer not in get_parent().peers_in_scene() or not is_instance_valid(actor) or not actor.is_dead():
			_subscribers.erase(peer)
		else: audience[peer] = _subscribers[peer].ticket
	if audience.is_empty(): return
	var scene: String = Util.World().scene_file_path
	var data := {"active":_mode(p), "camera":p.cam.global_transform, "fov":p.cam.fov, "text":str(p.hud.simple_message.text).left(16000)}
	var bytes := PackedByteArray()
	if data.active and DisplayServer.get_name() != "headless":
		_capturing = true
		await RenderingServer.frame_post_draw
		_capturing = false
		if p != _player() or not _available(p) or not _mode(p): return
		var rendered := get_viewport().get_texture().get_image()
		if rendered != null and not rendered.is_empty():
			if rendered.get_width() > 1280:
				rendered.resize(1280, maxi(1, roundi(rendered.get_height()*1280.0/rendered.get_width())), Image.INTERPOLATE_BILINEAR)
			bytes = rendered.save_jpg_to_buffer(.82)
			if bytes.size() > MAX_FRAME: bytes = rendered.save_jpg_to_buffer(.55)
			if bytes.size() > MAX_FRAME: bytes = PackedByteArray()
	for peer in audience:
		if peer in multiplayer.get_peers(): _frame.rpc_id(peer, scene, int(audience[peer]), data, bytes)

@rpc("any_peer", "call_remote", "unreliable_ordered", 1)
func _frame(scene: String, ticket: int, data: Dictionary, bytes: PackedByteArray) -> void:
	var p = _player()
	if multiplayer.get_remote_sender_id() != _target or ticket != _ticket or not _available(p) or not local_view_allowed(p): return
	if Util.World().scene_file_path != scene or bytes.size() > MAX_FRAME: return
	if not data.get("active") is bool or not data.get("camera") is Transform3D or not data.camera.is_finite() or not data.get("fov") is float or not is_finite(data.fov): return
	if not data.get("text") is String or data.text.length() > 16000: return
	_view = data; _received_at = Time.get_ticks_msec()
	if not data.active: _image = null; _hide(); return
	if _bounded_jpeg(bytes):
		var rendered := Image.new()
		if rendered.load_jpg_from_buffer(bytes) == OK and rendered.get_width() <= 1280 and rendered.get_height() <= 2048:
			_image = ImageTexture.create_from_image(rendered); frames_received += 1; last_frame_bytes = bytes.size()
	else: _image = null

static func _bounded_jpeg(bytes: PackedByteArray) -> bool:
	# Check the SOF dimensions before allocating decoded pixel memory.
	if bytes.size() < 4 or bytes.size() > MAX_FRAME or bytes[0] != 255 or bytes[1] != 216: return false
	var at := 2
	while at + 4 < bytes.size():
		if bytes[at] != 255: return false
		at += 1
		while at < bytes.size() and bytes[at] == 255: at += 1
		if at + 3 >= bytes.size(): return false
		var marker := int(bytes[at]); at += 1
		if marker == 217 or marker == 218: return false
		var length := (int(bytes[at]) << 8) | int(bytes[at+1])
		if length < 2 or at + length > bytes.size(): return false
		if marker in [192, 193, 194]:
			if length < 8: return false
			var height := (int(bytes[at+3]) << 8) | int(bytes[at+4])
			var width := (int(bytes[at+5]) << 8) | int(bytes[at+6])
			return width > 0 and width <= 1280 and height > 0 and height <= 2048
		at += length
	return false

func interaction_view(peer: int) -> Dictionary:
	return _view if peer == _target and Time.get_ticks_msec() - _received_at <= LEASE_MS and _view.get("active", false) else {}

func _input(event: InputEvent) -> void:
	var p = _player()
	if p == null or not p._dead: return
	var sp = p.get_node_or_null("CoopSpectator")
	# The camera lives in a SubViewport; keyboard events can be consumed before
	# reaching it. Handle spectator controls at the root viewport instead.
	if sp != null and sp.handle_switch(event): get_viewport().set_input_as_handled()

func _exit_tree() -> void:
	_hide()
