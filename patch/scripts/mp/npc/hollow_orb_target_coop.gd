extends "res://scripts/mp/npc/projectile_hollow_orb_mp.gd"

var _coasting := false

func _physics_process(delta: float) -> void:
	if is_instance_valid(_mp_net) and _mp_net.online():
		var peer := int(get_meta("mp_target_peer", 0))
		if multiplayer.is_server() and peer != 0 and not _coasting and not _mp_net.players().has(peer):
			_coasting = true
			_mp_net.projectile_event(self, "coast", [global_position, linear_velocity])
		if _coasting or (peer == multiplayer.get_unique_id() and not Util.Player().alive()):
			_home_remaining -= delta
			return
	super(delta)

func mp_net_event(event: String, args: Array) -> void:
	if event == "coast":
		if multiplayer.get_remote_sender_id() == 1 and args.size() == 2:
			_coasting = true
			global_position = args[0]
			linear_velocity = args[1]
		return
	super(event, args)
