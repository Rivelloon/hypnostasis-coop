extends "res://scripts/triggers/trigger_area.gd"
## Only abyss2's two one-shot ambush Areas. The host serializes the original
## Area entry against its original release button; it still runs the author
## EventProperties/Animation/NPC chain, which NetWorldState already replicates.
const Readiness = preload("res://scripts/coop/world_readiness.gd")
var _session: Node
var _world: Node
var _epoch := ""
var _nonce := ""
var _nonces: Dictionary = {}
var _inside := false
var _wanted := false
var _next_poll := 0
var _lost := false
var _author_release := false
var _was_online := false

func _ready() -> void:
	super()
	_session = get_node_or_null("/root/MPSession")
	_world = get_parent()
	while _world != null and not _world is Scene: _world = _world.get_parent()
	_nonce = "%d-%08x" % [Time.get_ticks_usec(), randi()]
	if _session != null and _session.is_online():
		_was_online = true
		_epoch = _nonce if multiplayer.is_server() else ""
		multiplayer.server_disconnected.connect(func(): _lost = true)

func _online() -> bool: return is_instance_valid(_session) and _session.is_online()
func mp_syncs_itself() -> bool: return true

func _on_body_entered(body: Node3D) -> void:
	if _lost or (_was_online and not _online()): return
	if not _online(): super(body); return
	if body is Player:
		_inside = true
		_wanted = not _disabled

func _on_body_exited(body: Node3D) -> void:
	if _lost or (_was_online and not _online()): return
	if not _online(): super(body); return
	if body is Player:
		_inside = false
		_wanted = false

func _process(delta: float) -> void:
	super(delta)
	if _lost or not _online() or Time.get_ticks_msec() < _next_poll: return
	_next_poll = Time.get_ticks_msec() + 250
	if not Readiness.ready(_session, _world): return
	if not multiplayer.is_server() and _epoch == "":
		_hello.rpc_id(1, _nonce)
		return
	if not _wanted or not _inside or _disabled: return
	if multiplayer.is_server(): _host_enter(1, _nonce, _epoch)
	else: _enter.rpc_id(1, _nonce, _epoch)

@rpc("any_peer", "call_remote", "reliable")
func _hello(nonce: String) -> void:
	if not multiplayer.is_server() or not Readiness.ready(_session, _world): return
	var peer = multiplayer.get_remote_sender_id()
	if peer not in _session.peers_in_scene() or nonce.is_empty() or nonce.length() > 100: return
	_nonces[peer] = nonce
	_welcome.rpc_id(peer, nonce, _epoch, _disabled)

@rpc("authority", "call_remote", "reliable")
func _welcome(nonce: String, epoch: String, disabled: bool) -> void:
	if nonce != _nonce or _lost or not Readiness.ready(_session, _world): return
	_epoch = epoch
	_disabled = disabled
	if disabled: _wanted = false

@rpc("any_peer", "call_remote", "reliable")
func _enter(nonce: String, epoch: String) -> void:
	if multiplayer.is_server(): _host_enter(multiplayer.get_remote_sender_id(), nonce, epoch)

func _actor(peer: int) -> Node3D:
	if peer == 1: return Util.Player()
	return _session.get_remote_players().get(peer)

func _valid_actor(peer: int, nonce: String, epoch: String) -> bool:
	if _lost or epoch != _epoch or not Readiness.ready(_session, _world): return false
	if peer != 1 and (peer not in _session.peers_in_scene() or _nonces.get(peer, "") != nonce): return false
	var actor = _actor(peer)
	return actor != null and ((peer == 1 and actor.alive()) or (peer != 1 and not actor.is_dead()))

func _host_enter(peer: int, nonce: String, epoch: String) -> void:
	if not _valid_actor(peer, nonce, epoch): return
	if _disabled:
		_publish_disabled()
		return
	if Readiness.blocked_by_other(_world, self) or _session.is_travel_busy(): return
	var shape = get_node("CollisionShape3D")
	if not shape.shape is BoxShape3D: return
	var point: Vector3 = shape.to_local(_actor(peer).global_position + Vector3.UP)
	var half: Vector3 = shape.shape.size * 0.5 + Vector3.ONE
	if abs(point.x) > half.x or abs(point.y) > half.y or abs(point.z) > half.z: return
	# Reserve before original callbacks: another player's release button can
	# never cause a late Area request to start a second raising animation.
	_disabled = true
	_wanted = false
	_publish_disabled()
	_trigger_entered()

func emit(value: String) -> void:
	if _lost or (_was_online and not _online()): return
	if not _online(): super(value); return
	if value != "disable" or _epoch == "": return
	if _author_release and multiplayer.is_server():
		_disabled = true
		_wanted = false
		_publish_disabled()
		return
	if multiplayer.is_server(): _host_disable(1, _nonce, _epoch)
	else: _disable.rpc_id(1, _nonce, _epoch)

func request_release() -> void:
	if _lost or not _online() or _epoch == "": return
	if multiplayer.is_server(): _host_release(1, _nonce, _epoch)
	else: _release.rpc_id(1, _nonce, _epoch)

@rpc("any_peer", "call_remote", "reliable")
func _release(nonce: String, epoch: String) -> void:
	if multiplayer.is_server(): _host_release(multiplayer.get_remote_sender_id(), nonce, epoch)

func _host_release(peer: int, nonce: String, epoch: String) -> void:
	if not _valid_actor(peer, nonce, epoch): return
	if Readiness.blocked_by_other(_world, self) or _session.is_travel_busy(): return
	var suffix = "left" if name == "TriggerAreaLeft" else "right"
	var button = _world.get_node("ViewportContainer/Viewport/NavigationRegion3D/Map/abyss2/abyss_button_" + suffix)
	if (_actor(peer).global_position + Vector3.UP).distance_to(button.global_position) > 4.5: return
	var event = button.get_node("EventDisableAmbush")
	if event.target != self or event.emit_string != "disable": return
	_author_release = true
	event.run_author_chain()
	_author_release = false

@rpc("any_peer", "call_remote", "reliable")
func _disable(nonce: String, epoch: String) -> void:
	if multiplayer.is_server(): _host_disable(multiplayer.get_remote_sender_id(), nonce, epoch)

func _host_disable(peer: int, nonce: String, epoch: String) -> void:
	if not _valid_actor(peer, nonce, epoch): return
	var suffix = "left" if name == "TriggerAreaLeft" else "right"
	var button = _world.get_node("ViewportContainer/Viewport/NavigationRegion3D/Map/abyss2/abyss_button_" + suffix)
	if (_actor(peer).global_position + Vector3.UP).distance_to(button.global_position) > 4.5: return
	_disabled = true
	_wanted = false
	_publish_disabled()

func _publish_disabled() -> void:
	_set_disabled.rpc(_epoch)

@rpc("authority", "call_remote", "reliable")
func _set_disabled(epoch: String) -> void:
	if epoch != _epoch: return
	_disabled = true
	_wanted = false
