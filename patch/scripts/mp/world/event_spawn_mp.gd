










extends EventSpawn

const MPSession: = preload("res://scripts/mp/session/mp_session.gd")
const MPScripts: = preload("res://scripts/mp/session/mp_scripts.gd")

var _host_count: = 0
var _spawned: Dictionary = {}

func _session() -> Node:
	return MPSession.current() if is_inside_tree() else null

func custom_activate():
	var s: = _session()
	if s == null or not s.is_online():
		super ()
		return
	var host: = multiplayer.is_server()
	if host and not s.peer_entered_scene.is_connected(_on_peer_entered_scene):
		s.peer_entered_scene.connect(_on_peer_entered_scene)
	var i: = 0
	for k in instances.size():
		var node = instances[k].instantiate()
		if node is PickUp and not host:
			node.free()
			continue
		var mp: Script = MPScripts.npc_mp_script_for(node)
		if mp and not host:
			node.free()
			continue
		var rot: Vector3 = rotations[i] if rotations and rotations[i] else Vector3.INF
		if mp:
			_host_count += 1
			var node_name: = "MPSpawn_%x_%d" % [hash(String(get_path())) & 16777215, _host_count]
			_place(node, mp, node_name, positions[i], rot)
			_spawned[node_name] = [k, positions[i], rot]
			s.scene_rpc(self, "_net_spawn", [k, node_name, positions[i], rot, true])
		else:
			_add(node)
			node.global_position = positions[i]
			if rot != Vector3.INF:
				node.global_rotation_degrees = rot
		if emissions and emissions[i]:
			node.emit(emissions[i])

func _add(node: Node) -> void :
	# Authored EventSpawn pickups are world rewards, never inventory drops.
	if node is PickUp: node.set_meta("coop_world_reward", true)

	if parent and not node is PickUp:
		parent.add_child(node)
	else:
		Util.World().add_child(node)

func _place(node: Node, mp: Script, node_name: String, pos: Vector3, rot: Vector3) -> void :
	MPScripts.swap_script(node, mp)
	node.name = node_name
	if "skin_seed" in node:
		node.skin_seed = hash(node_name)
	_add(node)
	node.global_position = pos
	if rot != Vector3.INF:
		node.global_rotation_degrees = rot

	var ws: Node = Util.World().get_node_or_null("NetWorldState")
	if ws and node.get("event_death"):
		ws._mark_runs_everywhere(node.event_death)

@rpc("authority", "call_remote", "reliable")
func _net_spawn(k: int, node_name: String, pos: Vector3, rot: Vector3, fresh: bool) -> void :
	var where: Node = parent if parent else Util.World()
	if where.has_node(NodePath(node_name)) or k >= instances.size():
		return
	var node = instances[k].instantiate()
	var mp: Script = MPScripts.npc_mp_script_for(node)
	if mp == null:
		node.free()
		return
	print("EventSpawnMP: %s spawned %s (host)" % [name, node_name])
	_place(node, mp, node_name, pos, rot)
	var i: = 0
	if fresh and emissions and emissions[i]:
		node.emit(emissions[i])

func _on_peer_entered_scene(id: int) -> void :
	var where: Node = parent if parent else Util.World()
	for node_name in _spawned:
		if where.has_node(NodePath(node_name)):
			var e: Array = _spawned[node_name]
			_net_spawn.rpc_id(id, e[0], node_name, e[1], e[2], false)
