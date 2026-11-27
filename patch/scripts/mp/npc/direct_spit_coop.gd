extends "res://scripts/npc/projectile/projectile_hanged_spit.gd"

const Remote = preload("res://scripts/mp/session/remote_player.gd")
var _net: Node
var _settled := false

func _ready():
	_net = get_meta("mp_net", null)
	if is_instance_valid(_net) and _net.online():
		_net.register_projectile(self)
		if multiplayer.is_server():
			collision_mask |= Remote.NPC_BLOCKER_LAYER
			# Remote blockers share the vanilla layer of the local movement boundary.
			var player = Util.Player()
			if is_instance_valid(player):
				var boundary = player.find_child("AbsoluteBound", true, false)
				if boundary is PhysicsBody3D:
					add_collision_exception_with(boundary)
		else:
			collision_mask = 0
			collision_layer = 0
	super()

func _on_body_entered(body: Node3D):
	if not is_instance_valid(_net) or not _net.online():
		super(body)
		return
	if not multiplayer.is_server() or _settled or _marked_for_removal or _disabled or body == npc_owner or body == self:
		return
	var remote_peer := 0
	if body is CollisionObject3D and body.collision_layer & Remote.NPC_BLOCKER_LAYER:
		var session = _net.session()
		for id in session.peers_in_scene():
			var avatar = session.get_remote_players().get(id)
			if is_instance_valid(avatar) and avatar.get_node_or_null("NpcBlocker") == body:
				remote_peer = id
				break
		if remote_peer == 0:
			return
	if remote_peer == 0 and not body is Player:
		super(body)
		if _disabled or _marked_for_removal:
			_settled = true
			_net.projectile_event(self, "impact", [global_position])
		return
	_settled = true
	if remote_peer != 0:
		_net.session().player_call(remote_peer, "take_damage", [damage, 0.5, damage_type, G.DamageSource.ENEMY])
		if randf() < apply_ailment_chance:
			_net.session().player_call(remote_peer, "set_status_effect", [apply_ailment, true, apply_ailment_duration])
	_net.projectile_event(self, "impact", [global_position])
	super(body)
	if remote_peer != 0:
		_stop_after_player_hit()

func _stop_after_player_hit() -> void:
	_disabled = true
	freeze = true
	$CollisionShape3D.set_deferred("disabled", true)

func mp_net_event(event: String, args: Array) -> void:
	if event == "impact" and multiplayer.get_remote_sender_id() == 1 and not _settled:
		_settled = true
		global_position = args[0]
		super._on_body_entered($CollisionShape3D)
		_stop_after_player_hit()
