extends "res://scripts/npc/projectile/projectile_holy_sword.gd"

var caster: Node
var serial: int

func face(direction: Vector3) -> void:
	if direction.is_zero_approx(): return
	var axis := direction.normalized()
	look_at(global_position + axis, Vector3.RIGHT if absf(axis.y) > 0.9999 else Vector3.UP)

func _process(delta: float) -> void:
	if _launched:
		super(delta)
		return
	_elapsed += delta
	if _elapsed >= TIMEOUT or not is_instance_valid(caster):
		queue_free()
		return
	var body: Node3D = caster.net.players().get(get_meta("mp_target_peer"))
	if is_instance_valid(body):
		face(body.global_position + Vector3.UP - global_position)
	if caster.net.is_host() and _elapsed >= LAUNCH_DELAY:
		caster.launch_sword(serial, global_position, -global_basis.z.normalized())

func release(origin: Vector3, direction: Vector3) -> void:
	if _launched: return
	global_position = origin
	face(direction)
	_direction = direction
	_launched = true
	_elapsed = LAUNCH_DELAY
	_trail.emitting = true
	Util.play_sound(_launch_sounds.pick_random(), global_position, 0, 0)
