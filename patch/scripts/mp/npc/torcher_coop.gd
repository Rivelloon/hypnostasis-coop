extends "res://scripts/mp/npc/torcher_mp.gd"

var flame_interrupted := false
var last_flame_state := -1

func _ready() -> void:
	super()
	hurt_flamethrower.visibility_changed.connect(_guard_delayed_ignition)
	if net.session() != null:
		net.session().peer_entered_scene.connect(_send_current_flame)

func _on_animation_start(anim_name) -> void:
	if is_instance_valid(net) and net.online() and String(anim_name).contains("attack"):
		if not multiplayer.is_server():
			return
		if not dead() and _minimum_attack_interval <= 0:
			flame_interrupted = false
	super(anim_name)

func custom_on_flinch():
	super()
	if not is_instance_valid(net) or not net.online() or not multiplayer.is_server():
		return
	# The original ignition schedules a second timer that can outlive a flinch.
	flame_interrupted = true
	_flame_cycle += 1
	particle_flamethrower.emitting = false
	sound_flame_loop.stop()
	_publish_flame()

func _guard_delayed_ignition() -> void:
	if flame_interrupted and hurt_flamethrower.visible:
		Util.disable(hurt_flamethrower)

func _physics_process(delta):
	super(delta)
	if is_instance_valid(net) and net.online() and multiplayer.is_server():
		_publish_flame()

func _flame_state() -> int:
	return int(particle_flamethrower.emitting) + 2 * int(hurt_flamethrower.visible) + 4 * int(light_flamethrower.visible)

func _publish_flame() -> void:
	var state := _flame_state()
	if state != last_flame_state:
		last_flame_state = state
		net.session().scene_rpc(self, "_net_flame", [state])

func _send_current_flame(peer: int) -> void:
	if multiplayer.is_server() and net.online():
		net.session().scene_rpc_to(peer, self, "_net_flame", [_flame_state()])

@rpc("authority", "call_remote", "reliable")
func _net_flame(state: int) -> void:
	if dead():
		return
	var burning := (state & 1) != 0
	if burning != particle_flamethrower.emitting:
		particle_flamethrower.emitting = burning
		if burning:
			sound_flame_loop.volume_db = 0.0
			sound_flame_loop.play()
			sound_flame_ignite.play()
		else:
			sound_flame_loop.stop()
	if state & 2:
		Util.enable(hurt_flamethrower)
	else:
		Util.disable(hurt_flamethrower)
	if state & 4:
		Util.enable(light_flamethrower)
	else:
		Util.disable(light_flamethrower)
