extends "res://scripts/mp/world/stasis_trap_mp.gd"

var _shot_serial := 0
var _shots := {}

func session() -> Node:
	return MPSession.current()

func online() -> bool:
	return session() != null and session().is_online()

func emit(event: String):
	if event != "fire" or not online():
		super(event)
		return
	if multiplayer.is_server():
		_fire_from_muzzle()
	else:
		session().host_rpc(self, "_request_fire", [])

@rpc("any_peer", "call_remote", "reliable")
func _request_fire() -> void:
	if multiplayer.is_server() and multiplayer.get_remote_sender_id() in session().peers_in_scene():
		_fire_from_muzzle()

func _fire_from_muzzle() -> void:
	if _destroyed or not is_instance_valid(range_attack_entity_start_node):
		return
	_shot_serial += 1
	var at: Vector3 = range_attack_entity_start_node.global_position
	var direction: Vector3 = Util.get_forward(self)
	var id := "trap%d" % _shot_serial
	_spawn_shot(id, at, direction)
	session().scene_rpc(self, "_spawn_shot", [id, at, direction])

@rpc("authority", "call_remote", "reliable")
func _spawn_shot(id: String, at: Vector3, direction: Vector3) -> void:
	var shot = range_attack_entity.instantiate()
	shot.set_meta("mp_net", self)
	shot.set_meta("mp_id", id)
	shot.npc_owner = forms[selected_form]
	shot.initial_force_magnitude = 450.0
	shot.direction = direction
	Util.play_rand_sound(sound_shoot, global_position, 0.0, 25)
	Util.World().add_child(shot)
	shot.global_position = at

func register_projectile(shot: Node) -> void:
	var id = shot.get_meta("mp_id")
	_shots[id] = shot
	shot.tree_exiting.connect(func(): _shots.erase(id), CONNECT_ONE_SHOT)

func projectile_event(shot: Node, event: String, args: Array) -> void:
	session().scene_rpc(self, "_receive_impact", [shot.get_meta("mp_id"), event, args])

@rpc("authority", "call_remote", "reliable")
func _receive_impact(id: String, event: String, args: Array) -> void:
	var shot = _shots.get(id)
	if is_instance_valid(shot):
		shot.mp_net_event(event, args)

