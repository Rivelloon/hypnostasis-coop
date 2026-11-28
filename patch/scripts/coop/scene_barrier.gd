extends Node
## Pause each newly loaded gameplay world until connected peers report readiness.
signal world_released(scene: String)
const SpawnPlacement = preload("res://scripts/coop/spawn_placement.gd")
var _scene := ""
var _epoch := 0
var _waiting := false
var _released := false
var _pending_scene := ""
var _pending_epoch := 0
var _context := ""
var _pending_context := ""
var _completed_epoch := 0
var _ready_peers: Dictionary = {}
var _origins: Dictionary = {}
var _preserve_positions := false
var _local_preserve := false
var _label: Label
var _started_ms := 0
var _late_ticket: Dictionary = {}
var _late_world: WeakRef
var _late_poll := 0.0

func _admission() -> Node: return _session().get_node("CampaignAdmission")

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	multiplayer.peer_disconnected.connect(func(id): _ready_peers.erase(id); _origins.erase(id); _maybe_release())
	multiplayer.server_disconnected.connect(_cancel)
	var layer := CanvasLayer.new()
	layer.layer = 75
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(layer)
	_label = Label.new()
	_label.position = Vector2(24, 24)
	_label.add_theme_color_override("font_shadow_color", Color.BLACK)
	_label.add_theme_constant_override("shadow_offset_x", 2)
	_label.add_theme_constant_override("shadow_offset_y", 2)
	layer.add_child(_label)
	_label.hide()

func is_waiting() -> bool:
	return _waiting

func _session() -> Node:
	return get_parent()

func world_ready(world: Node) -> void:
	if not _session().is_online():
		return
	var recovery_saves = _session().get_node_or_null("MPSaves")
	if recovery_saves != null and recovery_saves.requires_checkpoint() and not recovery_saves.loading():
		_scene = world.scene_file_path
		recovery_saves.hold_failed_world()
		return
	_scene = world.scene_file_path
	_waiting = true
	_released = false
	_started_ms = Time.get_ticks_msec()
	var saves = _session().get_node_or_null("MPSaves")
	var loading_checkpoint: bool = saves != null and saves.loading()
	if not loading_checkpoint:
		_session().get_node("PartyLife").restore_travel_death()
	var gate: Node = _session()._coop_transition_gate()
	_local_preserve = gate != null and gate.take_personal_return(_scene)
	_local_preserve = _local_preserve or loading_checkpoint
	_late_ticket.clear()
	_late_world = weakref(world)
	# A re-created session starts its local epoch at zero. The checkpoint ID
	# keeps the previous world's same-scene ready reply from releasing a new load.
	_context = str(saves.get("_load_id")) if loading_checkpoint else ""
	get_tree().paused = true
	_label.text = "正在等待队友载入…" if TranslationServer.get_locale().begins_with("zh") else "Waiting for teammates to load…"
	_label.show()
	if multiplayer.is_server():
		_epoch += 1
		_ready_peers = {1: true}
		_origins = {1: _local_position()}
		_preserve_positions = _local_preserve
		_prepare.rpc(_scene, _epoch, _context)
		_maybe_release()
	else:
		_late_ticket = _admission().local_arrival(_scene)
		if not _late_ticket.is_empty():
			_context = str(_late_ticket.context)
			_pending_scene = _scene
			_pending_context = _context
			_pending_epoch = int(_late_ticket.epoch)
			_late_ready.rpc_id(1, _late_ticket)
			_late_poll = 0.0
		else:
			_request_prepare.rpc_id(1, _scene, _context)
			if _pending_scene == _scene and _pending_context == _context and _pending_epoch > _completed_epoch:
				_ready_report.rpc_id(1, _scene, _pending_epoch, _context, _local_position(), _local_preserve)
	print("COOP_BARRIER_WAIT: ", _scene)

@rpc("any_peer", "call_remote", "reliable")
func _request_prepare(scene: String, context: String) -> void:
	if multiplayer.is_server() and scene == _scene and context == _context:
		_prepare.rpc_id(multiplayer.get_remote_sender_id(), _scene, _epoch, _context)

@rpc("authority", "call_remote", "reliable")
func _prepare(scene: String, epoch: int, context: String) -> void:
	if not _late_ticket.is_empty(): return
	if epoch <= _completed_epoch or (_waiting and scene == _scene and context != _context):
		return
	_pending_scene = scene
	_pending_epoch = epoch
	_pending_context = context
	if _scene == scene and _waiting:
		_ready_report.rpc_id(1, scene, epoch, context, _local_position(), _local_preserve)

@rpc("any_peer", "call_remote", "reliable")
func _ready_report(scene: String, epoch: int, context: String, position: Vector3, preserve: bool) -> void:
	if not multiplayer.is_server() or scene != _scene or epoch != _epoch or context != _context:
		return
	var peer := multiplayer.get_remote_sender_id()
	if peer not in multiplayer.get_peers():
		return
	if not _session().get_node("MPSaves").loading() and _admission().has_late_reservation(peer): return
	_ready_peers[peer] = true
	_origins[peer] = position
	_preserve_positions = _preserve_positions or preserve
	if _released:
		# A late arrival must not move the already-playing cohort.
		_release.rpc_id(peer, _scene, _epoch, _context, {})
	else:
		_maybe_release()

func _maybe_release() -> void:
	if not is_inside_tree() or not multiplayer.is_server() or not _waiting:
		return
	for id in multiplayer.get_peers():
		if not _ready_peers.has(id):
			return
	var pressure = Util.World().get_node_or_null("CoopEnemyPressure")
	if pressure != null and not pressure.prepare(_epoch, _context): return
	_released = true
	var placements: Dictionary = {} if _preserve_positions else SpawnPlacement.plan(Util.Player(), _origins)
	_release.rpc(_scene, _epoch, _context, placements)
	_finish(_scene, placements)

@rpc("authority", "call_remote", "reliable")
func _release(scene: String, epoch: int, context: String, placements: Dictionary) -> void:
	if not _late_ticket.is_empty(): return
	if _waiting and scene == _scene and context == _context and context == _pending_context and epoch == _pending_epoch and epoch > _completed_epoch:
		_completed_epoch = epoch
		_finish(scene, placements)

@rpc("any_peer", "call_remote", "reliable")
func _late_ready(ticket: Dictionary) -> void:
	if not multiplayer.is_server(): return
	var peer := multiplayer.get_remote_sender_id()
	if peer not in multiplayer.get_peers() or not _admission().validate_arrival(peer, ticket): return
	var pressure=Util.World().get_node_or_null("CoopEnemyPressure")
	if pressure!=null and not pressure.prepare_late(peer,ticket):return
	_late_release.rpc_id(peer, ticket)

func finish_pressure_arrival(peer: int,ticket: Dictionary) -> void:
	if multiplayer.is_server() and peer in multiplayer.get_peers() and _admission().validate_arrival(peer,ticket):
		_late_release.rpc_id(peer,ticket)

@rpc("any_peer", "call_remote", "reliable")
func _late_arrived(ticket: Dictionary) -> void:
	if multiplayer.is_server(): _admission().finish_arrival(multiplayer.get_remote_sender_id(), ticket)

@rpc("authority", "call_remote", "reliable")
func _late_release(ticket: Dictionary) -> void:
	if _late_ticket.is_empty() or _late_ticket != ticket or not _waiting or _local_preserve or _session().get_node("MPSaves").loading(): return
	if _late_world == null or _late_world.get_ref() != Util.World() or _scene != str(ticket.scene): return
	if not _admission().finish_local(ticket): return
	_context = str(ticket.context)
	_pending_scene = _scene
	_pending_context = _context
	_pending_epoch = int(ticket.epoch)
	_completed_epoch = int(ticket.epoch)
	_late_ticket.clear()
	_finish(_scene)
	_late_arrived.rpc_id(1, ticket)
	print("COOP_LATE_ARRIVAL_RELEASE: ", _scene, " epoch=", _completed_epoch)

func _finish(scene: String, placements: Dictionary = {}) -> void:
	_waiting = false
	_label.hide()
	var saves = _session().get_node_or_null("MPSaves")
	if (saves == null or (not saves.saving() and not saves.loading())) and not _admission().requires_checkpoint():
		get_tree().paused = false
	var p = Util.Player()
	if p:
		var peer := multiplayer.get_unique_id()
		if placements.has(peer) and placements[peer] is Vector3:
			p.global_position = placements[peer]
			p.velocity = Vector3.ZERO
			print("COOP_SPAWN: ", peer, " ", p.global_position)
		p.start_door_arrival_grace()
	print("COOP_BARRIER_RELEASE: ", scene)
	world_released.emit(scene)

func _cancel() -> void:
	_late_ticket.clear()
	_late_world = null
	_waiting = false
	_released = false
	_pending_scene = ""
	_context = ""
	_pending_context = ""
	_ready_peers.clear()
	_origins.clear()
	_label.hide()
	get_tree().paused = false

func _local_position() -> Vector3:
	var p = Util.Player()
	return p.global_position if p else Vector3.ZERO

func _process(_delta: float) -> void:
	if _waiting and not _late_ticket.is_empty() and _session().is_online() and not multiplayer.is_server():
		_late_poll += _delta
		if _late_poll >= 0.5:
			_late_poll = 0.0
			_late_ready.rpc_id(1, _late_ticket)
	if _waiting and not _session().is_online():
		_cancel()
		return
	if _waiting and Time.get_ticks_msec() - _started_ms > 30000:
		_label.text = "仍在等待队友；可用 Esc 返回菜单。" if TranslationServer.get_locale().begins_with("zh") else "Still waiting for a teammate. Esc opens the menu."
