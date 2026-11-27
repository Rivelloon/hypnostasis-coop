extends "res://scripts/npc/froggy.gd"

const Session = preload("res://scripts/mp/session/mp_session.gd")
const Remote = preload("res://scripts/mp/session/remote_player.gd")
const RADIUS := 4.25
var _requested := false

func emit(input: String) -> void:
	var session := Session.current()
	if input != "explode" or session == null or not session.is_online():
		super(input)
		return
	if _exploded or _requested:
		return
	if multiplayer.is_server():
		_detonate()
	else:
		_requested = true
		session.host_rpc(self, "_request_burst")

@rpc("any_peer", "call_remote", "reliable")
func _request_burst() -> void:
	var session := Session.current()
	if multiplayer.is_server() and multiplayer.get_remote_sender_id() in session.peers_in_scene():
		_detonate()

func _detonate() -> void:
	if _exploded or _requested:
		return
	_requested = true
	var session := Session.current()
	var space := get_world_3d().direct_space_state
	var bodies = Util.get_entities_in_sphere(global_position, RADIUS, space, null, Remote.NPC_BLOCKER_LAYER)
	for peer in session.peers_in_scene():
		var avatar = session.get_remote_players().get(peer)
		if not is_instance_valid(avatar) or not avatar.visible or avatar.is_dead():
			continue
		if avatar.get_node_or_null("NpcBlocker") not in bodies:
			continue
		var ray: Vector3 = avatar.global_position + Vector3.UP - global_position
		if Util.trace_line(global_position, ray.normalized(), space, ray.length(), 1).hit:
			continue
		var distance := global_position.distance_to(avatar.global_position)
		var amount := maxf(10.0, 40.0 * (RADIUS - distance) / RADIUS)
		session.player_call(peer, "take_damage", [amount, 1, G.DamageType.POISON, G.DamageSource.ENEMY])
		session.player_call(peer, "add_trauma", [0.8])
	session.scene_rpc(self, "_show_burst", [global_position])
	super.emit("explode")

@rpc("authority", "call_remote", "reliable")
func _show_burst(origin: Vector3) -> void:
	if _exploded:
		return
	_exploded = true
	global_position = origin
	explode_particles.emitting = true
	Util.play_sound(_sound_explode, origin, 1.0, 15)
	frog_mesh.hide()
	var gib = particle_head_gib.instantiate()
	Util.World().add_child(gib)
	gib.global_position = origin
	gib.get_node("Destruction").destroy(2)
	FS.safe_free(self)
