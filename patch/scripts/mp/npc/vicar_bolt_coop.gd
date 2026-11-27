extends "res://scripts/npc/projectile/projectile_base.gd"

const Remote = preload("res://scripts/mp/session/remote_player.gd")
var net: Node
var settled := false

func _ready():
	net = get_meta("mp_net")
	net.register_projectile(self)
	var lifetime = timeout
	timeout = -1
	if multiplayer.is_server():
		# The flame also collides through the local player's own mask. Remote
		# proxy bodies have a zero mask, so include their layer explicitly.
		if scene_file_path.ends_with("projectile_cultist_flame.tscn") or collision_mask & Util.Player().collision_layer:
			collision_mask |= Remote.NPC_BLOCKER_LAYER
			contact_monitor = true
			max_contacts_reported = maxi(max_contacts_reported, 4)
		var boundary = Util.Player().find_child("AbsoluteBound", true, false)
		if boundary is PhysicsBody3D:
			add_collision_exception_with(boundary)
		if lifetime > 0:
			Util.timer(self, lifetime, _expire)
	else:
		collision_layer = 0
		collision_mask = 0
	for area in find_children("*", "Area3D", true, false):
		if area.get("emit_output_entered") == "damage_player":
			if multiplayer.is_server():
				area.collision_mask |= Remote.NPC_BLOCKER_LAYER
				area.body_entered.connect(_trigger_remote)
			else:
				area.collision_mask = 0
	super()

func _expire():
	net.projectile_event(self, "expire", [global_position])
	FS.safe_free(self)

func _on_body_entered(body: Node3D):
	if settled or not multiplayer.is_server() or body == npc_owner or body == self:
		return
	var peer: int = net.projectile_contact_peer(body)
	if peer >= 0:
		_commit(peer)

func _trigger_remote(body: Node3D):
	if not settled:
		var peer: int = net.projectile_contact_peer(body)
		if peer > 1:
			_commit(peer, true)

func emit(event: String):
	if event == "damage_player":
		if multiplayer.is_server() and not settled:
			_commit(1, true)
		return
	super(event)

func _commit(peer: int, from_trigger := false):
	net.projectile_event(self, "impact", [global_position, peer, from_trigger])
	_apply_impact(global_position, peer, from_trigger)

func _apply_impact(at: Vector3, peer: int, from_trigger: bool):
	settled = true
	global_position = at
	freeze = true
	collision_mask = 0
	collision_layer = 0
	# Stock contact applies direct damage only on the victim, but plays the
	# impact and creates any ground effect at the same spot on each machine.
	var body = Util.Player() if peer == multiplayer.get_unique_id() else $CollisionShape3D
	if from_trigger:
		if body is Player:
			super.emit("damage_player")
		elif remove_on_hit:
			remove(body)
	else:
		super._on_body_entered(body)

func mp_net_event(event: String, args: Array):
	if multiplayer.get_remote_sender_id() != 1:
		return
	if event == "impact" and not settled:
		_apply_impact(args[0], args[1], args[2])
	elif event == "expire":
		settled = true
		global_position = args[0]
		FS.safe_free(self)

