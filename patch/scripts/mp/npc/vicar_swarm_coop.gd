extends "res://scripts/npc/projectile/projectile_cultist_swarm.gd"

const Remote = preload("res://scripts/mp/session/remote_player.gd")
var net: Node
var settled := false

func _ready():
	net = get_meta("mp_net")
	net.register_projectile(self)
	for area in find_children("*", "Area3D", true, false):
		if multiplayer.is_server():
			area.collision_mask |= Remote.NPC_BLOCKER_LAYER
			if not area.body_entered.is_connected(_on_area_3d_body_entered):
				area.body_entered.connect(_on_area_3d_body_entered)
		else:
			area.collision_mask = 0
	if multiplayer.is_server():
		Util.timer(self, 6, _commit.bind(0))

func _process(delta: float):
	if settled or not is_instance_valid(net):
		return
	var target = net.players().get(int(get_meta("mp_target_peer")))
	if is_instance_valid(target):
		global_position += global_position.direction_to(target.global_position + Vector3.UP) * delta * 3

func _on_area_3d_body_entered(body: Node3D):
	if not multiplayer.is_server() or settled:
		return
	var peer: int = net.projectile_contact_peer(body)
	if peer >= 0:
		_commit(peer)

func emit(event: String):
	if event == "hurt" and multiplayer.is_server() and not settled:
		_commit(1)

func _commit(peer: int):
	if settled:
		return
	net.projectile_event(self, "swarm_end", [global_position, peer])
	_finish(global_position, peer)

func _finish(at: Vector3, peer: int):
	settled = true
	global_position = at
	if multiplayer.get_unique_id() == peer:
		super.emit("hurt")
	else:
		FS.safe_free(self)

func mp_net_event(event: String, args: Array):
	if event == "swarm_end" and multiplayer.get_remote_sender_id() == 1 and not settled:
		_finish(args[0], args[1])

