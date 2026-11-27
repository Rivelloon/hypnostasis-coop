extends "res://scripts/npc/projectile/projectile_rupture_spit.gd"

const Remote = preload("res://scripts/mp/session/remote_player.gd")
var _net: Node
var _spawn_mishap := false

func _ready():
	_net = get_meta("mp_net") if has_meta("mp_net") else null
	if is_instance_valid(_net) and _net.online():
		_net.register_projectile(self)
		if multiplayer.is_server():
			collision_mask |= Remote.NPC_BLOCKER_LAYER
		else:
			collision_mask = 0
			collision_layer = 0
	super()

func _on_body_entered(body: Node3D):
	if not is_instance_valid(_net) or not _net.online():
		super(body)
		return
	if not multiplayer.is_server() or _marked_for_removal or _disabled or body == npc_owner or body == self:
		return
	var peer := 0
	if body is Player:
		peer = 1
	elif body is CollisionObject3D and body.collision_layer & Remote.NPC_BLOCKER_LAYER:
		var session = _net.session()
		for id in session.peers_in_scene():
			var avatar = session.get_remote_players().get(id)
			if is_instance_valid(avatar) and avatar.get_node_or_null("NpcBlocker") == body:
				peer = id
				break
		if peer == 0:
			return
		session.player_call(peer, "take_damage", [damage, 0.5, damage_type, G.DamageSource.ENEMY])
		if randf() < apply_ailment_chance:
			session.player_call(peer, "set_status_effect", [apply_ailment, true, apply_ailment_duration])
	_spawn_mishap = peer == 0 and Util.is_valid(parent) and not parent.has_spawned_enough_mishap()
	_net.projectile_event(self, "impact", [global_position, _spawn_mishap])
	super(body)

func mp_net_event(event: String, args: Array) -> void:
	if event != "impact" or multiplayer.get_remote_sender_id() != 1 or _marked_for_removal:
		return
	global_position = args[0]
	_spawn_mishap = args[1]
	# Replay the original impact particles and disposal without a second player hit.
	super._on_body_entered($CollisionShape3D)

func _custom_on_remove_on_hit(body: Node3D):
	if not has_meta("mp_id") or not is_instance_valid(_net) or not _net.online():
		super(body)
		return
	if not _spawn_mishap or not Util.is_valid(parent):
		return
	var child = mishap.instantiate()
	var owner_path := str(Util.World().get_path_to(parent))
	child.name = "Mishap_%s_%s" % [owner_path.sha256_text(), get_meta("mp_id")]
	Util.World().add_child(child, true)
	child.global_position = global_position + Vector3.UP * 0.1
	child.is_spawned_from_rupture = true
	child.parent = parent
	parent.mishap_spawned()
