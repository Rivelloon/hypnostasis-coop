extends NPCBase

@export var afflicted: Node3D
@export var afflicted_vfx_animation: AnimationPlayer
@export var afflicted_vfx: Node3D
@export var afflicted_particles: Array[GPUParticles3D]
@export var seals: Array[Decal]
@export var sound_scream: AudioStreamPlayer3D
@export var sound_pre_scream: AudioStreamPlayer3D
@onready var spell_display: Node3D = $spell
@onready var shield: Node3D = $Shield
@onready var shield_anim: AnimationPlayer = $Shield / AnimationPlayer
@onready var _shield_light: OmniLight3D = $Shield / OmniLight3D
@onready var spell_animation: AnimationPlayer = $spell / AnimationPlayer
const SOUND_STEP_INTERVAL: float = 1.2
const SOUND_STEP_INTERVAL_RESTARTED: float = 0.6
var _sound_step_interval: float = SOUND_STEP_INTERVAL_RESTARTED

var _range_attack_cooldown: float = 0

var _sounds_step: Array[AudioStream] = [
	load("res://sounds/npcs/cultist/staff_walking_vicar.ogg"), 
]
var _sound_spellcast: Array[AudioStream] = [
	load("res://sounds/npcs/cultist/spellcast2.ogg"), 
]
var _rot_when_precasting: bool = false
@onready var _spell_symbols: Array[Node3D] = [
	$spell / symbol_decay, 
	$spell / symbol_flame, 
]

var _spell_swarm = load("res://entities/npc/projectile/projectile_cultist_swarm.tscn")
var _spell_flame = load("res://entities/npc/projectile/projectile_cultist_flame.tscn")
var _spell_spiral = load("res://entities/npc/projectile/projectile_cultist_black_spiral.tscn")

enum Type{
	DECAY, 
	FIRE, 
	BLOOD_PRIEST, 
}

func _ready():

	max_health = 1500
	movement_speed = 3
	range_attack_range = 20
	melee_attack_range = 2.5
	_flinch_cooldown = 20
	flinch_damage_threshold = 50
	flinch_threshold_coefficients = {
		HitBox.HitGroup.HEAD: 2.5, 
		HitBox.HitGroup.BODY: 1, 
		HitBox.HitGroup.LIMB: 0.75, 
		HitBox.HitGroup.SPECIAL: 1, 
		HitBox.HitGroup.SPECIAL2: 1, 
	}
	angle_radius_flip = true
	spell_display.hide()
	range_attack_entity_start_node = spell_display
	range_attack_angle_radius_degrees = 50
	rotation_speed = 15.0
	_los_lost_duration = 6
	detection_range = 30
	super ()
	sounds_melee_attack = [
		load("res://sounds/npcs/cultist/swing1.ogg"), 
		load("res://sounds/npcs/cultist/swing2.ogg"), 
	]
	for symbol in _spell_symbols:
		symbol.hide()
	shield_anim.play("shield_fade")
	if afflicted_vfx:
		afflicted_vfx.hide()
	for particle in afflicted_particles:
		particle.emitting = false
	_prewarm_scene(_spell_swarm)
	_prewarm_scene(_spell_flame)
	_prewarm_scene(_spell_spiral)












func _custom_can_take_damage(_dmg: int, _hit_group: int):
	if _get_shield_alpha() > 0.1:
		return false
	return true

func emit(s: String) -> void :
	match s:
		"chase":
			force_chase(3)

func _custom_on_player_detected(delta):
	if _scream_attack_cooldown > 0:
		_scream_attack_cooldown -= delta
	if !Util.HUD().is_boss_healthbar_enabled():
		Util.HUD().enable_boss_healthbar(true, ["Vicar"])
	force_chase(3)
	if _range_attack_cooldown > 0:
		_range_attack_cooldown -= delta
	var is_target_in_melee_attack_range = _can_melee_attack(melee_attack_range * 0.6)
	var is_target_in_range_attack_range = _can_range_attack()
	anim_tree.set("parameters/conditions/walk", !is_target_in_melee_attack_range and !is_target_in_range_attack_range)
	if is_target_in_range_attack_range and _range_attack_cooldown <= 0:
		state_machine.travel("attack_alchemy")
	elif is_target_in_melee_attack_range and !state_machine.get_current_node().contains("attack"):
		state_machine.travel(Util.rand_element(["attack_melee1", "attack_melee2", "attack_melee3"]))
	match state_machine.get_current_node():
		"walk":
			if _sound_step_interval <= 0:
				emit_sound(_sounds_step, false, SOUND_STEP_INTERVAL_RESTARTED, 0, 0.01)
				_sound_step_interval = SOUND_STEP_INTERVAL
			else:
				_sound_step_interval -= delta
		_:
			_sound_step_interval = SOUND_STEP_INTERVAL

func is_major_boss() -> bool:
	return true

func custom_on_player_undetected(_delta):
	Util.HUD().enable_boss_healthbar(false, ["Vicar"])

func _custom_on_damage_taken(_dmg: int, _hitgroup: int):
	Util.HUD().set_boss_health(_health, get_max_health())
	if !alive():
		Util.HUD().enable_boss_healthbar(false, ["Vicar"])

func _get_shield_alpha():
	return shield.get_active_material(0).get_shader_parameter("extra_alpha")

func _process(delta):
	super._process(delta)
	_shield_light.light_energy = _get_shield_alpha() * 0.5


const SCREAM_ATTACK_INTERVAL: float = 22.0
var _scream_attack_cooldown: float = 0.0
func _should_scream_attack() -> bool:
	return _health <= max_health * 0.55 and _scream_attack_cooldown <= 0

func _on_animation_start(anim_name) -> void :
	if dead() or _minimum_attack_interval > 0:
		return
	if anim_name.contains("attack_alchemy"):
		if _should_scream_attack() and afflicted:
			_scream_attack_cooldown = SCREAM_ATTACK_INTERVAL + randf_range(-3, 3)
			$spell / symbol_decay.hide()
			$spell / symbol_flame.hide()
			$spell / symbol_blood.show()
			spell_display.show()
			spell_animation.play("invoke")
			Util.play_rand_sound_at_audio_bus(G.AudioBus.NPC, _sound_spellcast, global_position, 0, 15, randf_range(0.95, 1.05))
			shield_anim.play_backwards("shield_fade")
			safe_timer(1.7, 
				func():
					for seal in seals:
						seal.emission_energy = 0.0
					afflicted_vfx.show()
					afflicted_vfx_animation.play("scream_prepare")
					sound_pre_scream.play()
			)
			safe_timer(5.7, 
				func():
					for particle in afflicted_particles:
						particle.emitting = true
					sound_scream.play()
			)
			for i in range(25):
				safe_timer(5.7 + 0.2 * (i + 1), 
					func():
						var dir = (Util.Player().global_position + Vector3(0, 1, 0) - afflicted.global_position).normalized()
						var result = Util.trace_line(
							afflicted.global_position, 
							dir, 
							get_world_3d().direct_space_state, 
							10000, 
							4128
						)
						if result.hit and result.collider is Player:
							Util.Player().take_damage(8, 1, G.DamageType.DARKNESS, G.DamageSource.ENEMY)
				)
			safe_timer(10.7, 
				func():
					for particle in afflicted_particles:
						particle.emitting = false
					shield_anim.play("shield_fade")
					spell_display.hide()
					for seal in seals:
						seal.emission_energy = 0.0
			)
			safe_timer(11.7, 
				func():
					afflicted_vfx.hide()
			)
			_minimum_attack_interval = 0.2
			return
		var p = randf()
		var spell_type
		if p <= 0.33:
			spell_type = Type.DECAY
		elif p <= 0.66:
			spell_type = Type.FIRE
		else:
			spell_type = Type.BLOOD_PRIEST
		match spell_type:
			Type.DECAY:
				$spell / symbol_decay.show()
				$spell / symbol_flame.hide()
				$spell / symbol_blood.hide()
				range_attack_entity = _spell_swarm
			Type.FIRE:
				$spell / symbol_decay.hide()
				$spell / symbol_flame.show()
				$spell / symbol_blood.hide()
				range_attack_entity = _spell_flame
			Type.BLOOD_PRIEST:
				$spell / symbol_decay.hide()
				$spell / symbol_flame.hide()
				$spell / symbol_blood.show()
				range_attack_entity = _spell_spiral
		_rot_when_precasting = true
		safe_timer(0.8, func(): emit_sound(_sounds_step, false, SOUND_STEP_INTERVAL_RESTARTED))
		safe_timer(1.2, 
			func():
				spell_display.show()
				spell_animation.play("invoke")
				Util.play_rand_sound_at_audio_bus(G.AudioBus.NPC, _sound_spellcast, global_position, 0, 15, randf_range(0.95, 1.05))
		)
		safe_timer(1.7, func(): _rot_when_precasting = false)
		safe_timer(3, func(): spell_display.hide())
		_range_attack_cooldown = 6
		match spell_type:
			Type.DECAY:
				range_attack(2, 0, 0, RangeAttackAimMode.CUSTOM)
			Type.FIRE:
				range_attack(2, 300, 1.0)
			Type.BLOOD_PRIEST:
				range_attack(2, 100, 0)
		return
	if anim_name.contains("attack_melee"):

		match anim_name:
			"attack_melee1":
				melee_attack(0.7, 15 * 1.25, 0.5, G.DamageType.BLUNT)
			"attack_melee2":
				melee_attack(0.7, 15 * 1.25, 0.5, G.DamageType.BLUNT)
			"attack_melee3":
				melee_attack(0.7, 15 * 1.25, 0.5, G.DamageType.BLUNT)
				melee_attack(1.4, 15 * 1.25, 1.5, G.DamageType.BLUNT)
		_minimum_attack_interval = 0.2

func _on_animation_finish(anim_name) -> void :
	if dead():
		return
	if anim_name.contains("attack_alchemy"):
		_sound_step_interval = SOUND_STEP_INTERVAL_RESTARTED
		return
	if anim_name.contains("attack_melee"):
		_sound_step_interval = SOUND_STEP_INTERVAL_RESTARTED
		if _can_melee_attack(melee_attack_range * 0.6):
			state_machine.travel(Util.rand_element(["attack_melee1", "attack_melee2", "attack_melee3"]))

func _custom_handle_movement(delta) -> void :
	if _rot_when_precasting and state_machine.get_current_node() == "attack_alchemy":
		var dir = (Util.Player().global_position - global_position).normalized()
		rot(delta, dir)
