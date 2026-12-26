extends CharacterBody3D
class_name Player

signal toggle_inventory

@onready var animation: AnimationPlayer = $Animation

@onready var eye: Node3D = $Eyes
@onready var arms: Node3D = $Eyes / ScreenShakeLayer / Camera3D / Arms
@onready var weapon_holder: Node3D = $Eyes / ScreenShakeLayer / Camera3D / Arms / WeaponHolder
@onready var weapon_idle_animation_layer: Node3D = $Eyes / ScreenShakeLayer / Camera3D / Arms / WeaponHolder / WeaponIdleAnimationLayer
@onready var cam: Camera3D = $Eyes / ScreenShakeLayer / Camera3D
@onready var screen_shake_layer: Node3D = $Eyes / ScreenShakeLayer
@onready var raycast: RayCast3D = $Eyes / ScreenShakeLayer / Camera3D / RayCast3D
@onready var shapecast_item: ShapeCast3D = $Eyes / ScreenShakeLayer / Camera3D / ShapeCast3DItem
@onready var shapecast_interact: ShapeCast3D = $Eyes / ScreenShakeLayer / Camera3D / ShapeCast3DInteract

@onready var ground_raycast: RayCast3D = $GroundRayCast3D
@onready var up_raycast: ShapeCast3D = $UpRayCast3D
@onready var water_raycast: RayCast3D = $Eyes / WaterRayCast3D
@onready var shapecast_area: ShapeCast3D = $Eyes / ScreenShakeLayer / Camera3D / ShapeCast3DArea
@onready var noise_area: Area3D = $NoiseArea
@onready var noise_area_collider: CollisionShape3D = $NoiseArea / CollisionShape3D
@onready var flashlight = $Eyes / ScreenShakeLayer / Camera3D / Flashlight

@onready var weapon_glock17: Weapon = $Eyes / ScreenShakeLayer / Camera3D / Arms / WeaponHolder / WeaponIdleAnimationLayer / v_glock
@onready var weapon_m3_super_90: Weapon = $Eyes / ScreenShakeLayer / Camera3D / Arms / WeaponHolder / WeaponIdleAnimationLayer / v_m3
@onready var weapon_smg: Weapon = $Eyes / ScreenShakeLayer / Camera3D / Arms / WeaponHolder / WeaponIdleAnimationLayer / v_mp9
@onready var weapon_knife: Weapon = $Eyes / ScreenShakeLayer / Camera3D / Arms / WeaponHolder / WeaponIdleAnimationLayer / v_knife
@onready var weapon_fireaxe: Weapon = $Eyes / ScreenShakeLayer / Camera3D / Arms / WeaponHolder / WeaponIdleAnimationLayer / v_fireaxe
@onready var weapon_deagle: Weapon = $Eyes / ScreenShakeLayer / Camera3D / Arms / WeaponHolder / WeaponIdleAnimationLayer / v_deagle
@onready var weapon_pipe: Weapon = $Eyes / ScreenShakeLayer / Camera3D / Arms / WeaponHolder / WeaponIdleAnimationLayer / v_pipe
@onready var weapon_m40: Weapon = $Eyes / ScreenShakeLayer / Camera3D / Arms / WeaponHolder / WeaponIdleAnimationLayer / v_m40
@onready var weapon_hunting_sg: Weapon = $Eyes / ScreenShakeLayer / Camera3D / Arms / WeaponHolder / WeaponIdleAnimationLayer / v_hunting_shotgun
@onready var weapon_lar: Weapon = $Eyes / ScreenShakeLayer / Camera3D / Arms / WeaponHolder / WeaponIdleAnimationLayer / v_lar
@onready var weapon_revolver: Weapon = $Eyes / ScreenShakeLayer / Camera3D / Arms / WeaponHolder / WeaponIdleAnimationLayer / v_revolver
@onready var weapon_mallet: Weapon = $Eyes / ScreenShakeLayer / Camera3D / Arms / WeaponHolder / WeaponIdleAnimationLayer / v_mallet
@onready var weapon_throwable: Weapon = $Eyes / ScreenShakeLayer / Camera3D / Arms / WeaponHolder / WeaponIdleAnimationLayer / v_throwable

@onready var inventory_control: Control = $"../../../GUI/ScalingNode/SubViewportContainer/SubViewport/InventoryControl"
@onready var inventory: InventoryPlayer = $"../../../GUI/ScalingNode/SubViewportContainer/SubViewport/InventoryControl/PlayerInventory"
@onready var crosshair: Control = $"../../../GUI/ScalingNode/HUD/Crosshair"
@onready var crosshair_default: ColorRect = $"../../../GUI/ScalingNode/HUD/Crosshair/Default"
@onready var crosshair_interact: TextureRect = $"../../../GUI/ScalingNode/HUD/Crosshair/Interact"
@onready var crosshair_interact_talk: TextureRect = $"../../../GUI/ScalingNode/HUD/Crosshair/InteractTalk"
@onready var crosshair_interact_look: TextureRect = $"../../../GUI/ScalingNode/HUD/Crosshair/InteractLook"
@onready var crosshair_round: Control = $"../../../GUI/ScalingNode/HUD/Crosshair/Round"
@onready var crosshair_standard: Control = $"../../../GUI/ScalingNode/HUD/Crosshair/Standard"
@onready var hud: PlayerHUD = $"../../../GUI/ScalingNode/HUD"
@onready var inventory_viewport: SubViewportContainer = $"../../../GUI/ScalingNode/SubViewportContainer"


@onready var collision_standing: CollisionShape3D = $CollisionShape3D


@onready var sound_generic: AudioStreamPlayer3D = $Audio / Generic
@onready var sound_footstep: Dictionary[int, AudioStreamPlayer3D] = {
	0: $Audio / Footstep, 
	1: $Audio / FootstepWood, 
	2: $Audio / FootstepMetal, 
	4: $Audio / FootstepSand, 
	5: $Audio / FootstepDirt, 
	6: $Audio / FootstepGrass, 
	7: $Audio / FootstepShallowWater, 
	8: $Audio / FootstepMud, 
	10: $Audio / FootstepCarpet, 
	13: $Audio / FootstepMud, 
	14: $Audio / FootstepTile, 
}
@onready var sound_heartbeat: AudioStreamPlayer = $Audio / Heartbeat
@onready var sound_flashlight: AudioStreamPlayer = $Audio / Flashlight
@onready var sound_weapon_away: AudioStreamPlayer = $Audio / WeaponAway
@onready var sound_weapon_show: AudioStreamPlayer = $Audio / WeaponShow
@onready var sound_underwater: AudioStreamPlayer3D = $Audio / UnderwaterAmbience
@onready var sound_water_enter: AudioStream = preload("res://sounds/player/water/water_enter.ogg")
@onready var sound_water_exit: AudioStream = preload("res://sounds/player/water/water_exit.ogg")
@onready var sound_neck_snap: AudioStream = preload("res://sounds/npcs/dolores/neck_break.wav")
@onready var sound_symbol_found: AudioStream = preload("res://sounds/effects/symbol_found.ogg")

@export var inventory_data: InventoryData

@export var storage_inventory_data: InventoryData

var storage_inventory_pages: Array[InventoryData] = []
@onready var hallucinations: Node3D = $Eyes / ScreenShakeLayer / Camera3D / Hallucinations
@onready var hallucination_effects = hallucinations.get_children()
var next_hallucination_interval: float = randf_range(60.0, 120.0)
var next_flashlight_glitch_interval: float = randf_range(10, 60)
var next_text_glitch_interval: float = randf_range(15.0, 40.0)
var _text_glitch_active: bool = false
var _text_glitch_timer: float = 0.0
var _inventory_open_duration: float = 0.0
const INVENTORY_ICON_GLITCH_DELAY: float = 30.0

var mouse_interact = load("res://resources/textures/vgui/interact_small.png")
const WALK_SPEED: float = 3.5
const SPRINT_SPEED: float = 5.8
const CROUCH_SPEED: float = 3
const JUMP_VELOCITY: int = 4
const TUXEDO_DASH_SPEED: float = 12
const TUXEDO_DASH_DURATION: float = 0.2
const TUXEDO_DASH_COOLDOWN: float = 0.5
const TUXEDO_DASH_STAMINA_COST: float = 10.0
var _tuxedo_dash_timer: float = 0.0
var _tuxedo_dash_cooldown_timer: float = 0.0
var _tuxedo_dash_direction: Vector3 = Vector3.ZERO
const POCKET_USE_COOLDOWN: float = 0.6
var _pocket_use_cooldown_timer: float = 0.0


var _pocket_pending_item: String = ""
var _pocket_holding: bool = false
var MOUSE_SENSITIVITY: float = 0.004
var MOUSE_AXIS_X: int = 1
var MOUSE_AXIS_Y: int = 1
var CONTROLLER_LOOK_SENSITIVITY: float = 3.0
var CONTROLLER_DEADZONE: float = 0.15
const CONTROLLER_OUTER_DEADZONE: float = 0.95
var CONTROLLER_CURVE: float = 1.5
const CONTROLLER_ACCEL_DELAY: float = 0.35
const CONTROLLER_ACCEL_MULT: float = 2.5
var CONTROLLER_INVERT_Y: bool = false
var CONTROLLER_VIBRATION: bool = true


var CONTROLLER_AIM_ASSIST_STRENGTH: float = 1.0

var TOGGLE_AIM: bool = true
var TOGGLE_SPRINT: bool = false

var CONTROLLER_TOGGLE_CROUCH: bool = false
const CONTROLLER_FOCUS_CURSOR_SPEED: float = 900.0
var _look_accel_timer: float = 0.0
var _fire_rumble_cooldown: float = 0.0
var _using_controller: bool = false
var _controller_spin_grab: Button3DSpin = null
var MAX_HEALTH: int = 100
const MAX_SANITY: int = 100
var MAX_STAMINA: int = 100
var _orb_sanity_drain_mult: float = 1.0
var _orb_health_upgrades: int = 0
var _orb_damage_upgrades: int = 0

const VERDIGRIS_DAMAGE_PER_ORB: float = 0.04
var _orb_stamina_upgrades: int = 0

const MAX_INVENTORY_EXTRA_ROWS: int = 2
var inventory_extra_rows: int = 0
const SOUND_HEARTBEAT_INTERVAL: float = 1.0
const ACCELERATION: float = 8.0

var base_fov: float = 75.0
const FOV_CHANGE: float = 1.5
var sighted_fov_multiplier: float = 1


var gravity: float = 9.8 * 1.25


const BOB_FREQ: float = 3.0
const BOB_AMP: float = 0.06
const MAX_STEP_HEIGHT: float = 0.25


const WALL_CLIP_FALLBACK_DISTANCE: float = 0.25
const WALL_CLIP_MIN_CHECK_DISTANCE: float = 0.1
const WALL_CLIP_MAX_CHECK_DISTANCE: float = 1.0
const WALL_CLIP_MAX_RETRACT: float = 0.35
const WALL_CLIP_BASE_RETRACT: float = 0.035
@onready var wall_clip_raycast: RayCast3D = $Eyes / ScreenShakeLayer / Camera3D / WallClipRayCast3D




const INTERACT_RANGE: float = 2.15
const INTERACT_ASSIST_ANGLE_CONTROLLER: float = 7.0
const INTERACT_ASSIST_ANGLE_MOUSE: float = 0.0
const INTERACT_ASSIST_STICKY_MULT: float = 1.5
const INTERACT_ASSIST_CANDIDATE_MASK: int = 8 | 1024
const INTERACT_ASSIST_BLOCK_MASK: int = 1 | 8 | 1024
var _interact_target: Object = null
var _interact_assist_query: PhysicsShapeQueryParameters3D = null
@onready var stairs_ahead_raycast: RayCast3D = $StairsAheadRayCast3D
@onready var stairs_below_raycast: RayCast3D = $StairsBelowRayCast3D
var _snapped_to_stairs_last_frame: bool = false
var _last_frame_was_on_floor: int = - INF
var t_bob: float = 0.0
var weapon: Weapon = weapon_glock17
var weapon_slot: int = 0
var weapon_slot_switch_to: int = 0
var weapon_slots: Array[Node3D] = [null, null, null, weapon_throwable]
var weapon_slots_item_data: Array[InventoryItemDataWeapon] = [null, null, null]
var equipment_slots_item_data: Array[InventoryItemDataEquipment] = [null, null, null, null]
var hand_animating: bool = false
var is_utility_on: bool = false
var _last_weapon_slot: int = 0


const FIRE3_HOLD_TIME: float = 0.3
var _reload_pad_holding: bool = false
var _reload_pad_hold_time: float = 0.0
var _reload_pad_fired_fire3: bool = false


var ammo_count: Array[int] = [0, 600, 36, 0, 28, 0, 0]


var notes: Dictionary[String, NoteData] = {}
var has_new_notes: bool = false


var alchemy_symbols: Dictionary[TransformationCircle.Symbol, bool] = {}
var last_drawn_symbol: TransformationCircle.Symbol = TransformationCircle.Symbol.NONE


var sulfur_shops_opened: int = 0




var _attunement_effects_explained: Dictionary[TransformationCircle.Symbol, bool] = {}
var _attunement_adapted_damage_type: G.DamageType = G.DamageType.NONE


var _health: float = MAX_HEALTH
var _sanity: int = MAX_SANITY
var _stamina: float = 100.0
var _mouse_input: Vector2
var _frozen: bool = false
var _invincible: bool = false
var _no_room_to_move: bool = false
var _can_play_footstep: bool = false
var _cam_rotation_before_focus: Vector3
var _cam_position_before_focus: Vector3
var _focus_object: Node3D = null
var _focus_target_id: int = 0
var _focus_releasing: bool = false
var _restore_focus_effects: bool = false
var _saved_vfog_reprojection: float = 0.9
var _saved_sdfgi_enabled: bool = false
var _focus_env_active: bool = false
var _mouse_pos: Vector2
var _is_ready: bool = false
var _def_weapon_holder_position: Vector3
var master_bus_index: int
var water_low_pass_effect_index: int = 2
var headset_low_pass_effect_index: int = 3
var _in_water: bool = false
var _submerged_in_water: bool = false
var _water_tint: Color = Color(0, 164, 199, 0.18)
var _stamina_reduce_underwater_cooldown: float = 0.0
var _has_water_jump_force: bool = false
var _dead: bool = false
var _stamina_recovery_delay: float = 2.0
var _slow_multiplier: float = 1.0
var _control_is_disabled_delay: float = 0.3
var _reading_messages: bool = false
var _suppress_use_interact_until_release: bool = false
var _suppress_jump_until_release: bool = false
var _ground_type: G.GroundType
var _external_velocity: Vector3
var _heartbeat_cooldown: float = 0.0
var _is_airborne: bool = false
var _airborne_velocity_y: float
var _peak_fall_velocity_y: float = 0.0
var _is_bleeding: bool = false
var SANITY_DECREASE_INTERVAL: float = 18
var _sanity_decrease_cooldown: float = 0
const BLEED_INTERVAL: float = 5
const BLEED_WEAROFF_INTERVAL: float = 60
const BLEED_TICK_DAMAGE: int = 5
var _bleeding_cooldown = BLEED_INTERVAL
var _is_poisoned = false
var _bleeding_wear_off_timer = BLEED_WEAROFF_INTERVAL
const POISON_TICK_DAMAGE: int = 2
const POISON_INTERVAL: float = 2
const POISON_WEAROFF_INTERVAL: float = 80
var _poison_cooldown: float = POISON_INTERVAL
var _poison_wear_off_timer = POISON_WEAROFF_INTERVAL
const BURNING_INTERVAL: float = 0.5
const BURNING_WEAROFF_INTERVAL: float = 25
const BURNING_TICK_DAMAGE: int = 1
var _is_burning = false
var _burning_wear_off_timer = BURNING_WEAROFF_INTERVAL
var _burning_cooldown: float = BURNING_INTERVAL
const PSYCHOSIS_MAX_LEVEL: int = 10
const PSYCHOSIS_WEAROFF_INTERVAL: float = 5.0
const PSYCHOSIS_APPLY_COOLDOWN: float = 0.5
var _psychosis_level: int = 0
var _psychosis_wearoff_timer: float = PSYCHOSIS_WEAROFF_INTERVAL
var _psychosis_apply_timer: float = PSYCHOSIS_APPLY_COOLDOWN
const PARALYSIS_DURATION: float = 2.0
var _paralysis_duration: float = 0
var _is_aphyxiated = false
var _is_sprinting: bool = false
var _is_paralyzed: bool = false
var _is_in_dyspnea: bool = false
var _is_mutilated: bool = false
var _is_in_nausea: bool = false
var _is_depressed: bool = false



var _ailment_immunity: Dictionary[G.StatusEffect, float] = {}
var _nausea_wearoff_countdown: float = 0.0

var _is_affected_by_stimulant_shot: bool = false
var _is_affected_by_nootropics_shot: bool = false
var _is_affected_by_spotted_mushroom: bool = false
var _next_weapon_idle_move_interval: float = 0
var _next_weapon_idle_move_target_position: Vector3
var _knockback_force: Vector3
var _hide_basic_gui: bool = false
const DROWN_DAMAGE_INTERVAL: float = 2.0
var _drown_damage_interval: float = DROWN_DAMAGE_INTERVAL
@onready var _original_capsule_height: float = $CollisionShape3D.shape.height
const CROUCH_TRANSLATE: float = 1.2
const CROUCH_JUMP_ADD: float = CROUCH_TRANSLATE * 0.75
var _is_crouched: bool = false


var _sprint_toggled: bool = false


var _crouch_toggled: bool = false


var _crouch_press_from_joypad: bool = false
var _crouch_pressed_frame: int = -100
var _pending_crouch_jump: bool = false
var _is_in_sanity_haven: bool = false


var _stealth_factor: float = 1.0
const NOISE_AREA_CHECK_INTERVAL = 0.5
var _noise_area_check_timer = 0
const NOOTROPICS_WEAROFF_INTERVAL: float = 50.0
const STIMULANT_WEAROFF_INTERVAL: float = 30.0
const MUSHROOM_WEAROFF_INTERVAL: float = 30.0
var _stimulant_wear_off_timer: float = 0.0
var _spotted_mushroom_wear_off_timer: float = 0.0
var _nootropics_wear_off_timer: float = 0.0
const INFUSED_GAUZE_REGEN_DURATION: float = 30.0
const INFUSED_GAUZE_REGEN_TOTAL: float = 30.0
var _infused_gauze_regen_timer: float = 0.0
var _infused_gauze_regen_cooldown: float = 0.0
var _infused_gauze_regen_tick: float = 1.0
const SALT_LIFESTEAL_RATIO: float = 0.15
const SALT_LIFESTEAL_CRITICAL_MULTIPLIER: float = 1.5
const SALT_THROWABLE_IMPACT_MULTIPLIER: float = 1.3
const SALT_MELEE_DAMAGE_BONUS: float = 0.1

const SALT_WEAK_POINT_MELEE_DAMAGE_BONUS: float = 0.1

const SULFUR_DAMAGE_RESISTANCE: float = 0.125
const SULFUR_FOOD_SANITY_MULTIPLIER: float = 1.3

const SULFUR_DAMAGE_BONUS: float = 0.1


const LUNA_SUPPRESSED_DAMAGE_BONUS: float = 0.15
const LUNA_SUPPRESSED_RANGE_BONUS: float = 0.3


const CURE_IMMUNITY_DURATION: float = 1.0




const VERDIGRIS_CURE_IMMUNITY_BONUS: float = 5.0


const LUNA_DETECTION_UPGRADE_LEVEL: int = 2

const SALT_CRITICAL_UPGRADE_LEVEL: int = 2

const SULFUR_DAMAGE_UPGRADE_LEVEL: int = 2



const AETHER_TIME_STOP_UPGRADE_LEVEL: int = 2
const AETHER_TIME_STOP_DURATION: float = 5.0




const AETHER_TIME_STOP_SCALE: float = 0.001
const AETHER_TIME_STOP_COOLDOWN_MSEC: int = 15000
var _aether_time_stop_ready_at_msec: int = 0
var _aether_time_stopped: bool = false
var _symbol_levels: Dictionary[TransformationCircle.Symbol, int] = {}

@onready var utility_gas_lamp: OmniLight3D = $Eyes / ScreenShakeLayer / Camera3D / GasLamp
@onready var utility_led_lamp: OmniLight3D = $Eyes / ScreenShakeLayer / Camera3D / LedLamp




const LAMP_HIP_OFFSET: = Vector3(0.482668, -0.963912, 0.288899)
const LAMP_HIP_Y_CROUCHED: float = -0.549
var _lamp_hip_y: float = LAMP_HIP_OFFSET.y
@onready var utility_compact_flashlight: SpotLight3D = $Eyes / ScreenShakeLayer / Camera3D / CompactFlashlight
@onready var utility_wide_beam_flashlight: SpotLight3D = $Eyes / ScreenShakeLayer / Camera3D / WideBeamFlashlight

const FLASHLIGHT_BASE_ENERGY: float = 1.0
const COMPACT_FLASHLIGHT_BASE_ENERGY: float = 0.9
const WIDE_BEAM_FLASHLIGHT_BASE_ENERGY: float = 1.25
var _interacting_transformation_circle: TransformationCircle
var _selection_revision := -1
var _pma: bool = false
var _last_teleported_door_position: Vector3
var _last_used_door: DoorTeleport
var _under_despair_influence: bool = false


var coop_asked_venue_doorman := false
var _has_talked_to_owl: bool = false


var _owl_abnormal_state: int = 0
var _heart_lock_unlocked: bool = false
var _prophecy_vision_shown: bool = false


var _altar_effigy: String = ""

var _sound_damaged: Dictionary = {
	G.DamageType.SLASH: [
		load("res://sounds/player/damaged/slash1.wav"), 
		load("res://sounds/player/damaged/slash2.wav"), 
		load("res://sounds/player/damaged/slash3.wav"), 
		load("res://sounds/player/damaged/slash4.wav")
	], 

	G.DamageType.BLUNT: [
		load("res://sounds/player/damaged/blunt1.wav"), 
		load("res://sounds/player/damaged/blunt2.wav"), 
		load("res://sounds/player/damaged/blunt1.wav"), 
	], 

	G.DamageType.ACID: [
		load("res://sounds/player/damaged/acidhit1.wav"), 
		load("res://sounds/player/damaged/acidhit2.wav"), 
		load("res://sounds/player/damaged/acidhit3.wav"), 
	], 

	G.DamageType.POISON: [
		load("res://sounds/player/damaged/acidburn1.wav"), 
		load("res://sounds/player/damaged/acidburn2.wav"), 
		load("res://sounds/player/damaged/acidburn3.wav"), 
	], 

	G.DamageType.FALL: [
		load("res://sounds/player/fall.wav"), 
	], 

	G.DamageType.STEAM: [
		load("res://sounds/player/damaged/steamburn1.wav"), 
		load("res://sounds/player/damaged/steamburn2.wav"), 
	], 

	G.DamageType.DARKNESS: [
		load("res://sounds/player/damaged/darkness1.wav"), 
		load("res://sounds/player/damaged/darkness2.wav"), 
	], 

	G.DamageType.FIRE: [
		load("res://sounds/player/damaged/fire1.ogg"), 
		load("res://sounds/player/damaged/fire2.ogg"), 
		load("res://sounds/player/damaged/fire3.ogg"), 
	]
}
var _sound_dryfire: AudioStream = load("res://sounds/weapons/dry_fire.wav")
var _trauma: float = 0.0
var _trauma_reduction_rate: float = 1.0
@onready var _screen_shake_start_rotation: Vector3 = screen_shake_layer.rotation_degrees
@onready var _weapon_idle_animation_layer_start_position: Vector3 = weapon_idle_animation_layer.position

func _notification(what: int) -> void :
	if what == NOTIFICATION_EXIT_TREE:
		# The weapon pre-instantiates one projectile outside the scene tree.
		# Eject/drop transfers ownership to the world and clears this slot.
		if is_instance_valid(weapon_throwable):
			var spare = weapon_throwable.get("_queued_throwable")
			if is_instance_valid(spare) and spare.get_parent() == null and not spare.is_queued_for_deletion():
				weapon_throwable.set("_queued_throwable", null)
				spare.free()
		collision_standing.shape.height = _original_capsule_height
		collision_standing.position.y = _original_capsule_height / 2
	elif what == NOTIFICATION_PREDELETE:



		if _aether_time_stopped:
			Engine.time_scale = 1.0


		if _submerged_in_water:
			AudioServer.set_bus_effect_enabled(master_bus_index, water_low_pass_effect_index, false)






const MOVE_LEFT: StringName = &"_move_left_no_weapon_buttons"
const MOVE_RIGHT: StringName = &"_move_right_no_weapon_buttons"
const WEAPON_PICK_ACTIONS: Array[StringName] = [&"slot1", &"slot2", &"slot3", &"slot4", &"slot_throwable", &"next_weapon", &"prev_weapon"]
var _move_bindings_src: Array = []

func get_move_input() -> Vector2:
	_sync_move_actions()
	return Input.get_vector(MOVE_LEFT, MOVE_RIGHT, &"forward", &"backward")

func _sync_move_actions() -> void :
	var src: Array = InputMap.action_get_events(&"left") + InputMap.action_get_events(&"right")
	for a in WEAPON_PICK_ACTIONS:
		if InputMap.has_action(a):
			src += InputMap.action_get_events(a)
	if src == _move_bindings_src and InputMap.has_action(MOVE_LEFT) and InputMap.has_action(MOVE_RIGHT):
		return
	_move_bindings_src = src
	var weapon_buttons: Array[int] = []
	for a in WEAPON_PICK_ACTIONS:
		if InputMap.has_action(a):
			for e in InputMap.action_get_events(a):
				if e is InputEventJoypadButton:
					weapon_buttons.append(e.button_index)
	for pair in [[&"left", MOVE_LEFT], [&"right", MOVE_RIGHT]]:
		var events: Array = InputMap.action_get_events(pair[0]).filter( func(e):
			return not (e is InputEventJoypadButton and e.button_index in weapon_buttons))


		var existed: = InputMap.has_action(pair[1])
		if existed and InputMap.action_get_events(pair[1]) == events\
		and is_equal_approx(InputMap.action_get_deadzone(pair[1]), InputMap.action_get_deadzone(pair[0])):
			continue
		if existed:
			InputMap.erase_action(pair[1])
		InputMap.add_action(pair[1], InputMap.action_get_deadzone(pair[0]))
		for e in events:
			InputMap.action_add_event(pair[1], e)



		if existed or not Input.is_action_pressed(pair[0]):
			Input.action_release(pair[1])

func _ready() -> void :
	add_to_group("Persist")
	add_to_group("PersistLocation")
	add_to_group("PersistRotation")
	Cursor.set_mode(Cursor.MODE_CAPTURED)
	_sync_move_actions()
	animation.connect("animation_finished", _on_animation_finish)
	Util.disable(weapon_glock17)
	Util.disable(weapon_m3_super_90)
	Util.disable(weapon_smg)
	Util.disable(weapon_knife)
	Util.disable(weapon_pipe)
	Util.disable(weapon_deagle)
	Util.disable(weapon_m40)
	Util.disable(weapon_hunting_sg)
	Util.disable(weapon_lar)
	Util.disable(weapon_revolver)
	Util.disable(weapon_mallet)
	Util.disable(weapon_throwable)
	weapon_slots[3] = weapon_throwable
	storage_inventory_pages = [storage_inventory_data]
	for i in range(1, G.NUM_STORAGE_PAGES):
		storage_inventory_pages.append(InventoryData.new())
	_dead = false
	_frozen = false
	set_process(true)
	collision_layer = 32802
	collision_mask = 32771
	collision_standing.disabled = false
	_trauma = 0
	set_health(MAX_HEALTH)
	set_sanity(MAX_SANITY)
	crosshair_interact.hide()
	update_ammo()
	_is_ready = true
	_def_weapon_holder_position = weapon_holder.position
	noise_area.connect("body_entered", _on_body_entered_noisearea)
	_set_noise_radius(1)

	apply_mouse_settings()
	apply_controller_settings()
	apply_input_mode_settings()


	cam.attributes.dof_blur_amount = 0.0
	floor_snap_length = MAX_STEP_HEIGHT
	floor_max_angle = deg_to_rad(45)

	master_bus_index = AudioServer.get_bus_index("Master")

func apply_mouse_settings():
	MOUSE_SENSITIVITY = FS.game_options["mouse_sensitivity"]
	MOUSE_AXIS_X = -1 if FS.game_options["invert_mouse_x"] else 1
	MOUSE_AXIS_Y = -1 if FS.game_options["invert_mouse_y"] else 1


func apply_controller_settings():
	CONTROLLER_LOOK_SENSITIVITY = FS.game_options["controller_sensitivity"]
	CONTROLLER_INVERT_Y = FS.game_options["controller_invert_y"]
	CONTROLLER_VIBRATION = FS.game_options["controller_vibration"]
	CONTROLLER_DEADZONE = FS.game_options["controller_deadzone"]
	CONTROLLER_CURVE = FS.game_options["controller_look_curve"]
	CONTROLLER_AIM_ASSIST_STRENGTH = FS.game_options["controller_aim_assist"]
	CONTROLLER_TOGGLE_CROUCH = FS.game_options.get("controller_toggle_crouch", false)


	if not CONTROLLER_TOGGLE_CROUCH:
		_crouch_toggled = false



func apply_input_mode_settings():
	TOGGLE_AIM = FS.game_options.get("toggle_aim", true)
	TOGGLE_SPRINT = FS.game_options.get("toggle_sprint", false)


	_sprint_toggled = false



func is_sprint_input_active() -> bool:
	if TOGGLE_SPRINT:
		return _sprint_toggled
	return Input.is_action_pressed("sprint")

func _update_sprint_toggle() -> void :
	if not TOGGLE_SPRINT:
		return

	if _is_inventory_open() or _reading_messages or _control_is_disabled_delay > 0:
		return
	if Input.is_action_just_pressed("sprint"):
		_sprint_toggled = !_sprint_toggled


	if get_move_input() == Vector2.ZERO or get_stamina() <= 0\
	or Input.is_action_pressed("crouch") or Input.is_action_pressed("crouch_jump"):
		_sprint_toggled = false

func reset():
	Cursor.set_mode(Cursor.MODE_CAPTURED)
	crosshair = $"../../../GUI/ScalingNode/HUD/Crosshair"
	crosshair_default = $"../../../GUI/ScalingNode/HUD/Crosshair/Default"
	crosshair_interact = $"../../../GUI/ScalingNode/HUD/Crosshair/Interact"
	crosshair_interact_talk = $"../../../GUI/ScalingNode/HUD/Crosshair/InteractTalk"
	crosshair_interact_look = $"../../../GUI/ScalingNode/HUD/Crosshair/InteractLook"
	crosshair_round = $"../../../GUI/ScalingNode/HUD/Crosshair/Round"
	crosshair_standard = $"../../../GUI/ScalingNode/HUD/Crosshair/Standard"
	inventory_control = $"../../../GUI/ScalingNode/SubViewportContainer/SubViewport/InventoryControl"
	inventory = $"../../../GUI/ScalingNode/SubViewportContainer/SubViewport/InventoryControl/PlayerInventory"
	crosshair = $"../../../GUI/ScalingNode/HUD/Crosshair"
	crosshair_default = $"../../../GUI/ScalingNode/HUD/Crosshair/Default"
	crosshair_interact = $"../../../GUI/ScalingNode/HUD/Crosshair/Interact"
	crosshair_interact_talk = $"../../../GUI/ScalingNode/HUD/Crosshair/InteractTalk"
	inventory_viewport = $"../../../GUI/ScalingNode/SubViewportContainer"
	hud = $"../../../GUI/ScalingNode/HUD"
	_is_ready = true


func update_ammo(reverse_update: bool = false) -> void :
	var type_count: int = G.AmmoType.size()
	if !reverse_update:
		ammo_count.resize(type_count)
		ammo_count.fill(0)




	var removed_item: bool = false
	if reverse_update:
		var old_ammo_count: Array[int] = []
		old_ammo_count.resize(type_count)
		old_ammo_count.fill(0)
		var old_ammo_uuids: Array = []
		for i in type_count:
			old_ammo_uuids.append([])
		for uuid in inventory_data.item_datas:
			var item_data = inventory_data.item_datas[uuid]
			var update_idx: int = G.AMMO_ITEM_TYPES.get(item_data.unique_name, 0)
			if update_idx > 0:
				old_ammo_count[update_idx] += item_data.quantity
				old_ammo_uuids[update_idx].push_front(uuid)

		for update_idx in type_count:
			if update_idx == 0 or update_idx >= ammo_count.size():
				continue
			var ammo_new = ammo_count[update_idx]
			var ammo_old = old_ammo_count[update_idx]
			var ammo_diff = ammo_old - ammo_new
			if ammo_diff == 0:
				continue
			for uuid in old_ammo_uuids[update_idx]:
				var item_data = inventory_data.item_datas[uuid]
				if ammo_diff >= item_data.quantity:



					inventory_data.clear_item_data(item_data, uuid, false)
					removed_item = true
					ammo_diff -= item_data.quantity
				else:
					item_data.quantity -= ammo_diff
					ammo_diff = 0
				if ammo_diff == 0:
					break
	else:
		for uuid in inventory_data.item_datas:
			var item_data = inventory_data.item_datas[uuid]
			var update_idx: int = G.AMMO_ITEM_TYPES.get(item_data.unique_name, 0)
			if update_idx > 0:
				ammo_count[update_idx] += item_data.quantity
	if weapon:
		weapon.update_ammo()
	if reverse_update:
		if removed_item:
			inventory_data.inventory_updated.emit(inventory_data)
		else:
			inventory_data.item_quantities_changed.emit(inventory_data)

func _update_focus_cursor(pos: Vector2) -> void :
	_mouse_pos = pos
	var result = get_mouse_raycast_result()
	if result.hit and _is_mouse_interactable(result.collider):
		Cursor.set_icon(mouse_interact)
	else:
		Cursor.set_icon(null)

func get_mouse_raycast_result():
	var worldspace = get_world_3d().direct_space_state
	var start = cam.project_ray_origin(_mouse_pos)
	var end = cam.project_position(_mouse_pos, 1000)
	return Util.trace_line(start, (end - start).normalized(), worldspace)

func _unhandled_input(event) -> void :
	if event is InputEventMouseMotion:
		if _reading_messages:
			return
		if _frozen or _paralysis_duration > 0 or !cam.current:
			return
		if _focus_object:
			_update_focus_cursor(event.position)
			return
		var sighted_multiplier = 1
		if weapon and weapon.is_sighted():
			sighted_multiplier = weapon.sight_fov_multiplier
		eye.rotate_y( - event.relative.x * MOUSE_SENSITIVITY * MOUSE_AXIS_X * sighted_multiplier)
		cam.rotate_x( - event.relative.y * MOUSE_SENSITIVITY * MOUSE_AXIS_Y * sighted_multiplier)
		cam.rotation.x = clamp(cam.rotation.x, deg_to_rad(-75), deg_to_rad(75))
		cam.rotation.y = 0
		cam.rotation.z = 0
		_mouse_input = event.relative
	if event is InputEventMouseButton:
		if event.pressed:
			if event.button_index == MOUSE_BUTTON_LEFT:
				var result = get_mouse_raycast_result()
				if result.hit and _is_mouse_interactable(result.collider):
					result.collider.press()
		else:
			if event.button_index == MOUSE_BUTTON_LEFT:
				if weapon is WeaponThrowable:
					weapon.fire1_release()


func _input(event: InputEvent) -> void :




	if _aether_time_stopped and event.is_action_pressed("console"):
		_end_aether_time_stop()
	if event is InputEventJoypadButton:
		_using_controller = true
	elif event is InputEventJoypadMotion and abs(event.axis_value) > 0.1:
		_using_controller = true
	elif Cursor.is_stick_pointer_event(event):
		pass
	elif event is InputEventMouseMotion or event is InputEventMouseButton or event is InputEventKey:
		_using_controller = false
	if event.is_action_pressed("crouch"):
		_crouch_press_from_joypad = event is InputEventJoypadButton or event is InputEventJoypadMotion


		if not _crouch_press_from_joypad:
			_crouch_toggled = false


func is_using_controller() -> bool:
	return _using_controller


func _apply_deadzone(raw: Vector2) -> Vector2:
	var stick_len: = raw.length()
	if stick_len < CONTROLLER_DEADZONE:
		return Vector2.ZERO
	var remapped: = (stick_len - CONTROLLER_DEADZONE) / (CONTROLLER_OUTER_DEADZONE - CONTROLLER_DEADZONE)
	return raw.normalized() * clamp(remapped, 0.0, 1.0)


func _handle_controller_look(delta: float) -> void :
	if _frozen or _paralysis_duration > 0 or !cam.current or _reading_messages or _is_inventory_open():
		return
	var look: = _apply_deadzone(Input.get_vector("look_left", "look_right", "look_up", "look_down"))
	if look.length_squared() < 0.001:
		_look_accel_timer = max(_look_accel_timer - delta * 3.0, 0.0)
		return
	var stick_len: = look.length()
	look = look.normalized() * pow(stick_len, CONTROLLER_CURVE)
	if CONTROLLER_INVERT_Y:
		look.y = - look.y
	if stick_len > 0.85:
		_look_accel_timer = min(_look_accel_timer + delta, CONTROLLER_ACCEL_DELAY)
	else:
		_look_accel_timer = max(_look_accel_timer - delta * 3.0, 0.0)
	var t: float = _look_accel_timer / CONTROLLER_ACCEL_DELAY
	var accel: float = lerp(1.0, CONTROLLER_ACCEL_MULT, t * t)
	var sighted_multiplier: = 1.0
	if weapon and weapon.is_sighted():
		sighted_multiplier = weapon.sight_fov_multiplier
	var assist_mult: = 1.0
	if raycast.is_colliding():
		var collider: = raycast.get_collider()




		if collider is HitBox and Util.is_valid(collider.entity) and collider.entity is NPCBase and not collider.entity.friendly and collider.entity.alive():
			assist_mult = 1.0 - clamp(CONTROLLER_AIM_ASSIST_STRENGTH, 0.0, 1.0) * 0.55
	eye.rotate_y( - look.x * CONTROLLER_LOOK_SENSITIVITY * sighted_multiplier * accel * assist_mult * delta)
	cam.rotate_x( - look.y * CONTROLLER_LOOK_SENSITIVITY * sighted_multiplier * accel * assist_mult * delta)
	cam.rotation.x = clamp(cam.rotation.x, deg_to_rad(-75), deg_to_rad(75))
	cam.rotation.y = 0
	cam.rotation.z = 0
	_mouse_input = look * CONTROLLER_LOOK_SENSITIVITY * accel * 50.0 * delta


func warp_focus_cursor(pos: Vector2) -> void :






	Input.warp_mouse(get_viewport().get_screen_transform() * pos)
	_update_focus_cursor(pos)

func _handle_controller_focus_cursor(delta: float) -> void :
	if Util.is_valid(_controller_spin_grab):
		if _controller_spin_grab.is_grabbed():


			return
		_controller_spin_grab = null
	var look: = _apply_deadzone(Input.get_vector("left", "right", "forward", "backward"))
	if look.length_squared() < 0.001:
		return
	var viewport_rect: = get_viewport().get_visible_rect()
	var new_pos: Vector2 = _mouse_pos + look * CONTROLLER_FOCUS_CURSOR_SPEED * delta
	new_pos.x = clamp(new_pos.x, 0, viewport_rect.size.x)
	new_pos.y = clamp(new_pos.y, 0, viewport_rect.size.y)
	warp_focus_cursor(new_pos)


func _is_inventory_open() -> bool:
	return inventory_control.visible



func force_close_inventory() -> void :
	for menu in Util.GUI().find_children("*", "InventoryItemMenu", true, false):
		FS.safe_free(menu)
	if inventory_viewport.visible:
		inventory_viewport.hide()
		Util.play_sound(hud.sound_ui_deny)
		toggle_inventory.emit()
	if Util.InventoryStorage().visible:
		Util.close_external_storage()

var _crouch_consumed_by_cancel: bool = false












func suppress_crouch_this_frame() -> void :
	_crouch_consumed_by_cancel = true






var _esc_consumed_by_ui: bool = false

func consume_esc_press() -> void :
	_esc_consumed_by_ui = true


func _vibrate_fire() -> void :
	if not CONTROLLER_VIBRATION or not _using_controller:
		return
	var joys: = Input.get_connected_joypads()
	if joys.size() > 0:
		Input.start_joy_vibration(joys[0], 0.0, 0.5, 0.08)

func _sway_view(x: float, delta) -> void :
	var target_sway_x = x
	var target_mouse_x = _mouse_input.x
	var target_mouse_y = _mouse_input.y


	if weapon and weapon.is_sighted():
		target_sway_x = 0.0
		target_mouse_x = 0.0
		target_mouse_y = 0.0

	screen_shake_layer.rotation.z = lerp(screen_shake_layer.rotation.z, - target_sway_x * 0.01, 1.0 - exp(-10.0 * delta))

	if weapon:
		weapon_holder.rotation.z = lerp(weapon_holder.rotation.z, - target_sway_x * 0.01, 10 * delta)
		_mouse_input = lerp(_mouse_input, Vector2.ZERO, 10 * delta)
		weapon_holder.rotation.x = lerp(
			weapon_holder.rotation.x, target_mouse_y * 0.002, 10 * delta
		)
		weapon_holder.rotation.y = lerp(
			weapon_holder.rotation.y, clamp(target_mouse_x * 0.002, -0.05, 0.05), 10 * delta
		)

func hallucinate():
	var effect = Util.rand_element(hallucination_effects)
	effect.show()
	var random_pos = Vector3(randf_range(-1.5, 1.5), randf_range(-0.8, 0.8), randf_range(-0.1, 0.1))
	effect.position = random_pos
	effect.modulate.a = 0.5
	Util.timer(self, 0.5, func(): effect.hide())

func in_sanity_haven():
	return _is_in_sanity_haven

func _process(delta) -> void :
	if not _is_ready or ( not Util.World()):
		return
	_update_lamp_positions()



	if not _dead and cam.current and not in_focus():
		_handle_controller_look(delta)


	if _aether_time_stopped and not _is_inventory_open():
		_end_aether_time_stop()
	if _suppress_use_interact_until_release and not Input.is_action_pressed("use"):
		_suppress_use_interact_until_release = false
	if _suppress_jump_until_release and not Input.is_action_pressed("jump"):
		_suppress_jump_until_release = false
	if _reading_messages:
		set_crosshair(CrosshairDisplay.DEFAULT)
		if Util.HUD().is_shop_open():


			if Input.is_action_just_pressed("forward") or Input.is_action_just_pressed("up"):
				Util.HUD().input_shop("up")
			elif Input.is_action_just_pressed("backward") or Input.is_action_just_pressed("down"):
				Util.HUD().input_shop("down")
			elif Input.is_action_just_pressed("use") or Input.is_action_just_pressed("enter"):
				Util.HUD().input_shop("buy")
		else:
			if Input.is_action_just_pressed("use") or Input.is_action_just_pressed("enter") or Input.is_action_just_pressed("jump") or Input.is_action_just_pressed("fire1"):
				Util.next_message()
			elif Input.is_action_just_pressed("left"):
				Util.next_choice(false)
			elif Input.is_action_just_pressed("right"):
				Util.next_choice(true)
			elif Input.is_action_just_pressed("confirm"):
				Util.confirm_choice()
		return
	if _restore_focus_effects:
		_restore_focus_effects = false
		_focus_env_active = false
		if Util.Env():
			Util.Env().volumetric_fog_temporal_reprojection_amount = _saved_vfog_reprojection
			Util.Env().sdfgi_enabled = _saved_sdfgi_enabled
	if Util.Env():
		if _under_despair_influence:

			Util.Env().volumetric_fog_density = lerp(Util.Env().volumetric_fog_density, 1.0, delta)
			Util.Env().fog_light_color = Color(0, 0, 0)
			Util.Env().volumetric_fog_albedo = Color(0, 0, 0)
			Util.Env().adjustment_contrast = lerp(Util.Env().adjustment_contrast, 1.2, delta)
		else:
			if Util.is_valid(Util.World()):
				if abs(Util.Env().volumetric_fog_density - Util.World()._initial_volumetric_fog_density) > 0.01:
					Util.Env().volumetric_fog_density = lerp(Util.Env().volumetric_fog_density, Util.World()._initial_volumetric_fog_density, delta)
				if Util.Env().adjustment_contrast != 1.0:
					Util.Env().adjustment_contrast = lerp(Util.Env().adjustment_contrast, 1.0, delta)


				Util.Env().volumetric_fog_albedo = Util.World()._initial_volumetric_fog_albedo
				Util.Env().fog_light_color = Util.World()._initial_fog_albedo
	_trauma = max(_trauma - delta * _trauma_reduction_rate, 0.0)
	screen_shake_layer.rotation_degrees.x = _screen_shake_start_rotation.x + 20.0 * get_shake_intensity() * randf_range(-1, 1)
	screen_shake_layer.rotation_degrees.y = _screen_shake_start_rotation.y + 20.0 * get_shake_intensity() * randf_range(-1, 1)
	screen_shake_layer.rotation_degrees.z = _screen_shake_start_rotation.z + 20.0 * get_shake_intensity() * randf_range(-1, 1)
	if _dead:
		return







	if _sanity <= G.SANITY_MILD_MADNESS_THRESHOLD or Util.FL_HALLUCINATE_X10:
		if _text_glitch_active:
			_text_glitch_timer -= delta
			if _text_glitch_timer <= 0:
				_text_glitch_active = false
				next_text_glitch_interval = randf_range(_text_glitch_interval_range().x, _text_glitch_interval_range().y)
		else:






			next_text_glitch_interval = min(next_text_glitch_interval, _text_glitch_interval_range().y)
			next_text_glitch_interval -= delta
			if next_text_glitch_interval <= 0:
				_text_glitch_active = true
				_text_glitch_timer = _text_glitch_duration()
	elif _text_glitch_active:
		_text_glitch_active = false

	if _is_inventory_open():
		_inventory_open_duration += delta
	else:
		_inventory_open_duration = 0.0

	if _sulfur_cloak_survive_cooldown > 0:
		_sulfur_cloak_survive_cooldown -= delta
	if _sulfur_cloak_invuln_time > 0:
		_sulfur_cloak_invuln_time -= delta
	var sanity_interval_mult: float = (1.0 / 1.5) if Util.is_hard_or_harder() else 1.0
	var decrease_interval: float = SANITY_DECREASE_INTERVAL * (1 + _psychosis_level * 0.1) * sanity_interval_mult * _orb_sanity_drain_mult
	if has_equipment("accessory_ring_of_sulfur"):
		decrease_interval *= 1.1
	if Util.World() and Util.World().scene_name == "Tutorial":
		decrease_interval *= 10
	if get_tree().get_nodes_in_group("SanityHaven").all( func(area): return !area.overlaps_body(self)):
		if _sanity_decrease_cooldown >= decrease_interval:
			_sanity_decrease_cooldown = 0
			set_sanity(get_sanity() - 1)
		_is_in_sanity_haven = false
		set_status_effect(G.StatusEffect.SANITY_HAVEN, false)
	else:
		_is_in_sanity_haven = true
		set_status_effect(G.StatusEffect.SANITY_HAVEN, true)
		if get_sanity() < 30:

			set_sanity(30)
		if get_sanity() < 60:
			if _sanity_decrease_cooldown >= decrease_interval:
				set_sanity(get_sanity() + 2)
				_sanity_decrease_cooldown = 0
	if _sanity_decrease_cooldown < decrease_interval:
		_sanity_decrease_cooldown += delta

	if _bleeding_wear_off_timer > 0:
		_bleeding_wear_off_timer -= delta
	else:
		set_status_effect(G.StatusEffect.BLEEDING, false)
	if _is_bleeding and _bleeding_cooldown >= BLEED_INTERVAL:
		_bleeding_cooldown = 0
		take_damage(BLEED_TICK_DAMAGE, 1, G.DamageType.INTERNAL)
	if _bleeding_cooldown < BLEED_INTERVAL:
		_bleeding_cooldown += delta
	elif _is_bleeding:
		_is_bleeding = false


	if _is_in_nausea:
		if _nausea_wearoff_countdown <= 0.0:
			set_status_effect(G.StatusEffect.NAUSEA, false)
		else:
			_nausea_wearoff_countdown -= delta
	for ailment in _ailment_immunity.keys():
		_ailment_immunity[ailment] -= delta
		if _ailment_immunity[ailment] <= 0:
			_ailment_immunity.erase(ailment)


	if _poison_wear_off_timer > 0:
		_poison_wear_off_timer -= delta
	else:
		set_status_effect(G.StatusEffect.POISONED, false)
	if _is_poisoned and _poison_cooldown >= POISON_INTERVAL:
		_poison_cooldown = 0
		if get_health() <= POISON_TICK_DAMAGE:
			take_damage(max(0, get_health() - 1))
		else:
			take_damage(POISON_TICK_DAMAGE, 1, G.DamageType.INTERNAL)
		Util.play_sound(Util.rand_element(_sound_damaged[G.DamageType.POISON]))
	if _poison_cooldown < POISON_INTERVAL:
		_poison_cooldown += delta




	if _burning_wear_off_timer > 0:
		_burning_wear_off_timer -= delta
	else:
		set_status_effect(G.StatusEffect.BURNING, false)
	if _is_burning and _burning_cooldown >= BURNING_INTERVAL:
		_burning_cooldown = 0
		take_damage(BURNING_TICK_DAMAGE, 1, G.DamageType.INTERNAL)
		Util.play_sound(Util.rand_element(_sound_damaged[G.DamageType.FIRE]))
	if _burning_cooldown < BURNING_INTERVAL:
		_burning_cooldown += delta
	elif _is_burning:
		_is_burning = false


	if _psychosis_apply_timer > 0:
		_psychosis_apply_timer -= delta
	if _psychosis_wearoff_timer > 0:
		_psychosis_wearoff_timer -= delta
	else:
		if _psychosis_level > 0:
			_psychosis_level -= 1
		_psychosis_wearoff_timer = PSYCHOSIS_WEAROFF_INTERVAL
		if _psychosis_level == 0:
			hud.set_status_effect(G.StatusEffect.PSYCHOSIS, false)
		else:
			hud.set_status_effect(G.StatusEffect.PSYCHOSIS)


	if _is_aphyxiated:
		pass


	if _nootropics_wear_off_timer > 0:
		_nootropics_wear_off_timer -= delta
	else:
		set_status_effect(G.StatusEffect.SHOT_NOOTROPICS, false)


	if _infused_gauze_regen_timer > 0:
		_infused_gauze_regen_timer -= delta
		_infused_gauze_regen_cooldown += delta
		var tick_interval = INFUSED_GAUZE_REGEN_DURATION / INFUSED_GAUZE_REGEN_TOTAL
		if _infused_gauze_regen_cooldown >= tick_interval:
			_infused_gauze_regen_cooldown -= tick_interval
			heal(_infused_gauze_regen_tick)


	if _stimulant_wear_off_timer > 0:
		_stimulant_wear_off_timer -= delta
	else:
		set_status_effect(G.StatusEffect.SHOT_STIMULANT, false)


	if _spotted_mushroom_wear_off_timer > 0:
		_spotted_mushroom_wear_off_timer -= delta
	else:
		set_status_effect(G.StatusEffect.MUSHROOM_SPOTTED, false)

	if _control_is_disabled_delay > 0:
		_control_is_disabled_delay -= delta
	if _slow_multiplier < 1:
		_slow_multiplier = lerp(_slow_multiplier, 1.0, delta)
	if _fire_rumble_cooldown > 0:
		_fire_rumble_cooldown -= delta
	if _heartbeat_cooldown <= 0 and get_heartbeat_enemies_count() > 0 and !Util.World().is_arena and !Util.HUD().is_boss_healthbar_enabled():
		sound_heartbeat.play()
		if is_detected_by_dangerous_enemy():
			_heartbeat_cooldown = SOUND_HEARTBEAT_INTERVAL / 2
		else:
			_heartbeat_cooldown = SOUND_HEARTBEAT_INTERVAL
	_heartbeat_cooldown -= delta







	if weapon:
		if weapon.is_sighted():
			weapon_idle_animation_layer.position = _weapon_idle_animation_layer_start_position
		else:
			weapon_idle_animation_layer.position.x = lerp(weapon_idle_animation_layer.position.x, _next_weapon_idle_move_target_position.x, 0.2 * delta)
			weapon_idle_animation_layer.position.y = lerp(weapon_idle_animation_layer.position.y, _next_weapon_idle_move_target_position.y, 0.2 * delta)
			weapon_idle_animation_layer.position.z = lerp(weapon_idle_animation_layer.position.z, _next_weapon_idle_move_target_position.z, 0.2 * delta)
		if _next_weapon_idle_move_interval <= 0:
			_next_weapon_idle_move_target_position.x = _weapon_idle_animation_layer_start_position.x + 0.02 * randf_range(-1, 1)
			_next_weapon_idle_move_target_position.y = _weapon_idle_animation_layer_start_position.y + 0.02 * randf_range(-1, 1)
			_next_weapon_idle_move_target_position.z = _weapon_idle_animation_layer_start_position.z + 0.02 * randf_range(-1, 1)
			_next_weapon_idle_move_interval = randf_range(1.0, 5.0)
		if _next_weapon_idle_move_interval > 0:
			_next_weapon_idle_move_interval -= delta
	if _focus_object:
		if Input.is_action_just_pressed("use"):
			_use()
			set_crosshair(CrosshairDisplay.NONE)
		elif is_using_controller() and (Input.is_action_just_pressed("fire1") or Input.is_action_just_pressed("jump")):
			var result = get_mouse_raycast_result()
			if result.hit and _is_mouse_interactable(result.collider):
				result.collider.press()
				if result.collider is Button3DSpin:
					_controller_spin_grab = result.collider
		return
	_update_interact_target()
	var collider = _interact_target
	if collider is PickUp:
		set_crosshair(CrosshairDisplay.INTERACT)
	elif collider and _is_interactable(collider):
		if collider is TriggerButton or collider is TriggerInteract:
			match collider.interact_type:
				TriggerButton.InteractType.TALK:
					set_crosshair(CrosshairDisplay.INTERACT_TALK)
				TriggerButton.InteractType.LOOK:
					set_crosshair(CrosshairDisplay.INTERACT_LOOK)
				_:
					set_crosshair(CrosshairDisplay.INTERACT)
		elif collider is Note:
			set_crosshair(CrosshairDisplay.INTERACT_LOOK)
		else:
			set_crosshair(CrosshairDisplay.INTERACT)
	else:
		set_crosshair(CrosshairDisplay.DEFAULT)

	_paralysis_duration -= delta
	if _paralysis_duration <= 0 and _is_paralyzed:
		set_status_effect(G.StatusEffect.PARALYSIS, false)
	if _is_inventory_open() or _frozen or _paralysis_duration > 0 or !cam.current or Util.World().is_ending:
		set_crosshair(CrosshairDisplay.NONE)
		_reload_pad_holding = false
		if Input.is_action_just_pressed("use"):
			if in_inspection():
				uninspect()
			if Util.InventoryStorage() and Util.InventoryStorage().visible:
				Util.close_external_storage()
		if Util.World() and Util.World().is_ending:

			if Input.is_action_just_pressed("use"):
				_use()
		return

	if !hand_animating and weapon and !_is_sprinting and !weapon.in_sprint_anim():
		if Input.is_action_just_pressed("fire1"):
			if weapon.clip1() <= 0 and !weapon.is_melee and !weapon.is_reloading() and !(weapon is WeaponThrowable):
				Util.play_sound(_sound_dryfire)
			weapon.fire1(raycast, false)
			_vibrate_fire()
		elif Input.is_action_pressed("fire1") and (weapon.is_full_auto() or weapon.is_melee):
			weapon.fire1(raycast, true)
			if _fire_rumble_cooldown <= 0:
				_vibrate_fire()
				_fire_rumble_cooldown = 0.08
	if weapon is WeaponThrowable and Input.is_action_just_released("fire1"):
		weapon.fire1_release()




	if Input.is_action_just_pressed("reload") and weapon:
		if Util.last_input_was_joypad and weapon.has_fire3_action() and !is_in_day_scene():
			_reload_pad_holding = true
			_reload_pad_hold_time = 0.0
			_reload_pad_fired_fire3 = false
		else:
			weapon.reload()
	elif _reload_pad_holding:
		if !weapon:
			_reload_pad_holding = false
		elif Input.is_action_pressed("reload"):
			_reload_pad_hold_time += delta
			if !_reload_pad_fired_fire3 and _reload_pad_hold_time >= FIRE3_HOLD_TIME:
				_reload_pad_fired_fire3 = true
				weapon.fire3(raycast)
		else:
			_reload_pad_holding = false
			if !_reload_pad_fired_fire3:
				weapon.reload()


	if Input.is_action_just_pressed("slot1"):
		_switch_weapon(1)
	elif Input.is_action_just_pressed("slot2"):
		_switch_weapon(2)
	elif Input.is_action_just_pressed("slot3"):
		_switch_weapon(3)
	elif Input.is_action_just_pressed("slot4") and has_equipment("body_paramedic_coat"):
		_use_pocket_item()
	elif Input.is_action_just_pressed("slot4"):




		if weapon_slot == 4 and weapon is WeaponThrowable:
			weapon.next_throwable()
		else:
			_switch_weapon(4)
	elif Input.is_action_just_pressed("next_weapon") and has_equipped_weapon():
		if weapon_slot == 4:
			weapon.next_throwable()
		else:
			var mapped_weapon_slot = weapon_slot - 1
			mapped_weapon_slot = (mapped_weapon_slot + 1) % 3
			var checked: = 0
			while weapon_slots[mapped_weapon_slot] == null:
				mapped_weapon_slot = (mapped_weapon_slot + 1) % 3
				checked += 1
				if checked >= 3:
					break
			if weapon_slots[mapped_weapon_slot] != null and mapped_weapon_slot + 1 != weapon_slot:
				_switch_weapon(mapped_weapon_slot + 1)
	elif Input.is_action_just_pressed("prev_weapon") and has_equipped_weapon():
		if weapon_slot == 4:
			weapon.prev_throwable()
		else:
			var mapped_weapon_slot = weapon_slot - 1
			mapped_weapon_slot = posmod(mapped_weapon_slot - 1, 3)
			var checked: = 0
			while weapon_slots[mapped_weapon_slot] == null:
				mapped_weapon_slot = posmod(mapped_weapon_slot - 1, 3)
				checked += 1
				if checked >= 3:
					break
			if weapon_slots[mapped_weapon_slot] != null and mapped_weapon_slot + 1 != weapon_slot:
				_switch_weapon(mapped_weapon_slot + 1)
	elif Input.is_action_just_pressed("quick_switch") and has_equipped_weapon():


		if _last_weapon_slot > 0 and _last_weapon_slot != weapon_slot and weapon_slots[_last_weapon_slot - 1] != null:
			_switch_weapon(_last_weapon_slot)



	if Input.is_action_just_pressed("use") and not _suppress_use_interact_until_release:
		_use()

	if Input.is_action_just_pressed("fire2") and weapon and !is_in_day_scene():
		if weapon.is_melee or weapon is WeaponThrowable:
			weapon.fire2(raycast)
		elif TOGGLE_AIM or !weapon.is_sighted():


			if _sprint_toggled:
				_sprint_toggled = false
				_is_sprinting = false
			weapon.sight()




	elif !TOGGLE_AIM and weapon and !weapon.is_melee and !(weapon is WeaponThrowable) and !is_in_day_scene():




		var want_sighted: bool = Input.is_action_pressed("fire2") and !_is_sprinting
		if want_sighted != weapon.is_sighted():
			weapon.sight()

	if Input.is_action_just_pressed("fire3") and weapon and !is_in_day_scene():
		weapon.fire3(raycast)

	if Input.is_action_just_pressed("utility"):

		if weapon and weapon.has_tactical_light():
			weapon.toggle_tactical_light()
			sound_flashlight.play()
		elif equipment_slots_item_data[3]:
			if is_utility_on:
				enable_utility(false)
			else:
				enable_utility(true)

	if not weapon:
		if not crosshair.visible and !_hide_basic_gui and !Util.FL_HIDECROSSHAIR:
			crosshair.show()
		sighted_fov_multiplier = 1
	else:
		if weapon.is_sighted() and crosshair.visible:
			crosshair.hide()
			sighted_fov_multiplier = weapon.sight_fov_multiplier
		if not weapon.is_sighted() and !crosshair.visible and !_hide_basic_gui and !Util.FL_HIDECROSSHAIR:
			crosshair.show()
			sighted_fov_multiplier = 1
	if _sanity > G.SANITY_MODERATE_MADNESS_THRESHOLD and !Util.FL_HALLUCINATE_X10:
		hallucinations.hide()
	else:
		hallucinations.show()

	if _sanity <= G.SANITY_MODERATE_MADNESS_THRESHOLD or Util.FL_HALLUCINATE_X10:
		next_hallucination_interval -= delta
		if next_hallucination_interval <= 0:
			hallucinate()
			if _sanity > G.SANITY_FULL_MADNESS_THRESHOLD:
				next_hallucination_interval = randf_range(30.0, 200.0)
			else:
				next_hallucination_interval = randf_range(15.0, 90.0)
			if Util.FL_HALLUCINATE_X10:
				next_hallucination_interval *= 0.1

	if _sanity <= G.SANITY_MILD_MADNESS_THRESHOLD and !Util.Player().has_equipment("head_volto"):
		next_flashlight_glitch_interval -= delta
		if next_flashlight_glitch_interval <= 0:
			var energy_level = 1.0
			if _sanity > G.SANITY_MODERATE_MADNESS_THRESHOLD:
				next_flashlight_glitch_interval = randf_range(15, 80)
				energy_level = 0.5
			elif _sanity > G.SANITY_FULL_MADNESS_THRESHOLD:
				next_flashlight_glitch_interval = randf_range(10, 60)
				energy_level = 0.25
			else:
				next_flashlight_glitch_interval = randf_range(7, 30)
				energy_level = 0.0

			flashlight.light_energy = energy_level
			Util.timer(self, 0.2, func(): apply_flashlight_sanity_energy(_sanity))
			if is_utility_on:
				enable_utility(false, true)
				Util.timer(self, 0.2, func(): enable_utility(true, true))
			else:
				enable_utility(true, true)
				Util.timer(self, 0.2, func(): enable_utility(false, true))



func is_text_glitching() -> bool:
	return _text_glitch_active

func _text_glitch_interval_range() -> Vector2:
	if _sanity > G.SANITY_MODERATE_MADNESS_THRESHOLD:
		return Vector2(15.0, 40.0)
	elif _sanity > G.SANITY_FULL_MADNESS_THRESHOLD:
		return Vector2(3.0, 8.0)
	else:
		return Vector2(1.0, 3.0)

func _text_glitch_duration() -> float:
	var max_duration: float = 0.5
	if _sanity > G.SANITY_MODERATE_MADNESS_THRESHOLD:
		max_duration = 0.5
	elif _sanity > G.SANITY_FULL_MADNESS_THRESHOLD:
		max_duration = 1.0
	else:
		max_duration = 1.5
	return randf_range(0.5, max_duration)





func should_glitch_item_icons() -> bool:
	return (_sanity <= G.SANITY_FULL_MADNESS_THRESHOLD or Util.FL_HALLUCINATE_X10) and _inventory_open_duration > INVENTORY_ICON_GLITCH_DELAY

func _handle_crouch(delta) -> void :
	if _crouch_consumed_by_cancel:
		if not Input.is_action_pressed("crouch"):
			_crouch_consumed_by_cancel = false
		return
	if _is_inventory_open():
		return
	var was_crouched_last_frame = _is_crouched

	var toggle_crouch: = CONTROLLER_TOGGLE_CROUCH and _crouch_press_from_joypad
	if toggle_crouch:
		if Input.is_action_just_pressed("crouch"):
			_crouch_toggled = !_crouch_toggled

		elif _crouch_toggled and Input.is_action_just_pressed("sprint"):
			_crouch_toggled = false
	var crouch_input: = _crouch_toggled if toggle_crouch else Input.is_action_pressed("crouch")
	if crouch_input or Input.is_action_pressed("crouch_jump"):
		if Input.is_action_just_pressed("crouch") or Input.is_action_just_pressed("crouch_jump"):
			_crouch_pressed_frame = Engine.get_physics_frames()
		_is_crouched = true
	elif _is_crouched and not self.test_move(self.global_transform, Vector3(0, CROUCH_TRANSLATE, 0)):
		_is_crouched = false
	collision_standing.shape.height = _original_capsule_height - CROUCH_TRANSLATE if _is_crouched else _original_capsule_height
	collision_standing.position.y = collision_standing.shape.height / 2



	var translate_y_if_possible: = 0.0
	if not is_on_floor() and not _snapped_to_stairs_last_frame:
		if was_crouched_last_frame != _is_crouched:
			translate_y_if_possible = CROUCH_JUMP_ADD if _is_crouched else - CROUCH_JUMP_ADD
		elif _pending_crouch_jump:
			translate_y_if_possible = CROUCH_JUMP_ADD
			_pending_crouch_jump = false

	if translate_y_if_possible != 0.0:
		var result = KinematicCollision3D.new()
		test_move(self.global_transform, Vector3(0, translate_y_if_possible, 0), result)
		global_position.y += result.get_travel().y
		eye.position.y -= result.get_travel().y
		eye.position.y = clampf(eye.position.y, 1.955 - CROUCH_TRANSLATE, 1.955)
	_lamp_hip_y = move_toward(_lamp_hip_y, LAMP_HIP_Y_CROUCHED if _is_crouched else LAMP_HIP_OFFSET.y, 7.0 * delta)
	eye.position.y = move_toward(eye.position.y, 1.955 - CROUCH_TRANSLATE if _is_crouched else 1.955, 7.0 * delta)

var cur_speed_in_direction
var ground_accel: = 15.0
var ground_decel: = 7.0
var ground_friction: = 3.5
var direction

func get_move_speed() -> float:
	var sighted_mult: float = 1.0
	if weapon and weapon.is_sighted():
		sighted_mult = 0.75
	var speed_item_mult: float = 1.0
	if has_item("body_track_suit"):
		speed_item_mult = 1.15
	var speed_mult2: float = 1.0
	if _is_affected_by_spotted_mushroom and weapon and weapon.is_melee:
		speed_mult2 *= 1.1
	if last_drawn_symbol == TransformationCircle.Symbol.AETHER:
		speed_mult2 *= 1.0 + get_free_inventory_space_ratio() * 0.12
	if _is_crouched:
		return CROUCH_SPEED * _slow_multiplier * speed_mult2
	if _tuxedo_dash_timer > 0:
		return TUXEDO_DASH_SPEED * _slow_multiplier * speed_mult2 * sighted_mult
	return (SPRINT_SPEED * speed_item_mult if is_sprint_input_active() and get_stamina() > 0 and !Util.World().is_ending and not has_equipment("body_tuxedo") else WALK_SPEED) * _slow_multiplier * speed_mult2 * sighted_mult

var air_cap: = 0.85
var air_accel: = 800.0
var air_move_speed: = 500.0

func clip_velocity(normal: Vector3, overbounce: float, _delta: float) -> void :


	var backoff: = self.velocity.dot(normal) * overbounce



	if backoff >= 0: return

	var change: = normal * backoff
	self.velocity -= change



	var adjust: = self.velocity.dot(normal)
	if adjust < 0.0:
		self.velocity -= normal * adjust

func _handle_air_physics(delta) -> void :
	velocity.y -= gravity * delta
	if _tuxedo_dash_timer > 0:
		velocity.x = Util.abs_max(direction.x * get_move_speed() * 0.5, velocity.x)
		velocity.z = Util.abs_max(direction.z * get_move_speed() * 0.5, velocity.z)
		velocity.x = lerp(velocity.x, direction.x * get_move_speed(), delta * ACCELERATION)
		velocity.z = lerp(velocity.z, direction.z * get_move_speed(), delta * ACCELERATION)
	else:
		velocity.x = lerp(velocity.x, direction.x * get_move_speed(), delta * 3.0)
		velocity.z = lerp(velocity.z, direction.z * get_move_speed(), delta * 3.0)

























func get_jump_velocity():
	if Util.Player().has_equipment("accessory_white_feather_ring"):
		return JUMP_VELOCITY * 1.15
	return JUMP_VELOCITY

func _handle_water_physics(delta) -> bool:


	if _in_water:
		if Input.is_action_pressed("jump"):
			if _submerged_in_water:

				velocity.y = get_jump_velocity() / 2
			elif _has_water_jump_force and ( not water_raycast.is_colliding() or water_raycast.get_collision_point().y >= global_position.y + 1.0):

				velocity.y = get_jump_velocity() * 1.75
				_has_water_jump_force = false
				_spawn_water_splash(1.2)
				play_footstep(G.GroundType.SHALLOW_WATER, false)
			elif Input.is_action_just_pressed("jump") and is_on_floor() and water_raycast.is_colliding() and water_raycast.get_collision_point().y < global_position.y + 1.0:

				_spawn_water_splash(1.2)
				play_footstep(G.GroundType.SHALLOW_WATER, false)

	if !_submerged_in_water:
		return false

	if not is_on_floor():
		velocity.y -= gravity * 0.1 * delta

	velocity.x = lerp(velocity.x, direction.x * get_move_speed(), delta * 3.0)
	velocity.z = lerp(velocity.z, direction.z * get_move_speed(), delta * 3.0)




	return true

func _handle_ground_physics(delta) -> void :
















	velocity.x = Util.abs_max(direction.x * get_move_speed() * 0.5, velocity.x)
	velocity.z = Util.abs_max(direction.z * get_move_speed() * 0.5, velocity.z)
	var slope_boost: = 1.0
	if is_on_floor() and direction.length_squared() > 0.0:
		var floor_normal: = get_floor_normal()
		if floor_normal.angle_to(Vector3.UP) > 0.05:
			if direction.slide(floor_normal).y > 0.0:
				slope_boost = clamp(1.0 / cos(floor_normal.angle_to(Vector3.UP)), 1.0, 1.4)
	velocity.x = lerp(velocity.x, direction.x * get_move_speed() * slope_boost, delta * ACCELERATION)
	velocity.z = lerp(velocity.z, direction.z * get_move_speed() * slope_boost, delta * ACCELERATION)


	var crouch_multipler = 1
	if _is_crouched:
		crouch_multipler = 1.5

	t_bob += delta * velocity.length() * float(is_on_floor()) * crouch_multipler
	cam.transform.origin = _headbob(t_bob)
	_weapon_bob(t_bob, velocity.length(), delta)


	if ground_raycast.is_colliding() and ground_raycast.get_collider():
		if ground_raycast.get_collider() is CSGShape3D or ground_raycast.get_collider() is StaticBody3D:
			var ground_type = ground_raycast.get_collider().get_node_or_null("GroundType")
			if ground_type:
				_ground_type = ground_type.ground_type
			else:
				_ground_type = G.GroundType.GENERIC
		else:
			var ground_type = ground_raycast.get_collider().get_node_or_null("../GroundType")
			if ground_type:
				_ground_type = ground_type.ground_type
			else:
				_ground_type = G.GroundType.GENERIC
		if ground_raycast.get_collider() is ScrollingSurface:

			velocity += ground_raycast.get_collider().direction * delta
	else:
		_ground_type = G.GroundType.GENERIC

func _handle_noclip(delta, input_dir: Vector2) -> bool:
	$CollisionShape3D.disabled = Util.FL_NOCLIP

	if not Util.FL_NOCLIP:
		return false
	var noclip_speed = get_move_speed() * 3.0
	if is_sprint_input_active():
		noclip_speed *= 2.0
	elif Input.is_action_pressed("crouch"):
		noclip_speed *= 0.25

	velocity = cam.global_transform.basis * Vector3(input_dir.x, 0, input_dir.y) * noclip_speed
	global_position += self.velocity * delta

	return true

func _physics_process(delta) -> void :


	var esc_consumed: = _esc_consumed_by_ui
	_esc_consumed_by_ui = false


	if _door_arrival_grace_time > 0:
		_door_arrival_grace_time -= delta
	if _door_transit_time > 0:
		_door_transit_time -= delta
	var _in_ending = Util.World() and Util.World().is_ending
	if Input.is_action_just_pressed("console"):
		if !hud.esc_menu.visible and not _in_ending:
			get_tree().paused = true
			hud.esc_menu.show()
			hud.esc_menu.get_node("Console").show()
			Util.GUI().show()
			Cursor.set_mode(Cursor.MODE_VISIBLE)
			return
	if not esc_consumed and (Input.is_action_just_pressed("esc") or Input.is_action_just_pressed("ui_cancel")):
		var gifts = get_node_or_null("/root/MPSession/ItemGifts")
		if gifts != null and gifts.consume_corpse_cancel():
			esc_consumed = true
	if Input.is_action_just_pressed("esc") and !hud.save_screen.visible and not esc_consumed:
		if hud.esc_menu.visible:
			get_tree().paused = false
			hud.esc_menu.hide()
			if not Util.Player().should_enable_mouse():
				Cursor.set_mode(Cursor.MODE_CAPTURED)
		elif not _in_ending:
			var closed_something = false
			if inventory_viewport.visible:
				inventory_viewport.hide()
				Util.play_sound(hud.sound_ui_deny)
				toggle_inventory.emit()
				closed_something = true
			if in_inspection():
				uninspect()
			if Util.InventoryStorage() and Util.InventoryStorage().visible:
				Util.close_external_storage()
				closed_something = true
			if in_focus():
				unfocus()
				closed_something = true
			if not closed_something:
				get_tree().paused = true
				hud.esc_menu.show()
				Cursor.set_mode(Cursor.MODE_VISIBLE)
	if not _is_ready or _dead or !cam.current or not Util.World():
		velocity = Vector3()
		return

	if in_focus():
		_handle_controller_focus_cursor(delta)

	if _in_water:
		var is_submerged = range(shapecast_area.get_collision_count()).any( func(i): return shapecast_area.get_collider(i) is Water)
		set_submerged_in_water(is_submerged)

	if _in_water and _submerged_in_water:
		hud.set_enable_water_effects(true)
		if get_stamina() <= 0 and _drown_damage_interval <= 0:
			take_damage(10, 1, G.DamageType.DROWN)
			_drown_damage_interval = DROWN_DAMAGE_INTERVAL
		if _drown_damage_interval > 0:
			_drown_damage_interval -= delta

		if _stamina_reduce_underwater_cooldown <= 0:
			if has_equipment("head_oxygen_mask"):
				set_stamina(get_stamina() - 0.5)
			else:
				set_stamina(get_stamina() - 1)
			_stamina_reduce_underwater_cooldown = 0.25
		else:
			_stamina_reduce_underwater_cooldown -= delta
		_stamina_recovery_delay = 1.0
	else:
		hud.set_enable_water_effects(false)

	if get_tree().get_nodes_in_group("ReverbEnabled").all( func(area): return !area.overlaps_body(self)):
		AudioServer.set_bus_effect_enabled(G.AudioBus.PLAYER, 0, false)
		AudioServer.set_bus_effect_enabled(G.AudioBus.WEAPON, 0, false)
		AudioServer.set_bus_effect_enabled(G.AudioBus.NPC, 0, false)
	else:
		AudioServer.set_bus_effect_enabled(G.AudioBus.PLAYER, 0, true)
		AudioServer.set_bus_effect_enabled(G.AudioBus.WEAPON, 0, true)
		AudioServer.set_bus_effect_enabled(G.AudioBus.NPC, 0, true)

	if is_on_floor():
		_last_frame_was_on_floor = Engine.get_physics_frames()
	else:

		if _in_water:
			_is_airborne = false
			_peak_fall_velocity_y = 0.0
		else:
			if !_is_airborne:
				_is_airborne = true
				_peak_fall_velocity_y = 0.0

	if _focus_object:
		if not Util.is_valid(_focus_object):
			unfocus()
			return
		cam.global_position = lerp(cam.global_position, _focus_object.global_position, delta * 10)

		cam.global_rotation.x = lerp_angle(cam.global_rotation.x, _focus_object.global_rotation.x, delta * 10)
		cam.global_rotation.y = lerp_angle(cam.global_rotation.y, _focus_object.global_rotation.y, delta * 10)
		cam.global_rotation.z = lerp_angle(cam.global_rotation.z, _focus_object.global_rotation.z, delta * 10)
		return



	if Input.is_action_just_pressed("map"):
		_toggle_scene_map()

	if _frozen or _paralysis_duration > 0:



		if _paralysis_duration > 0 or in_inspection():

			velocity.x = 0
			velocity.z = 0
			velocity.y -= gravity * delta
			move_and_slide()
		if _frozen and _no_room_to_move and Input.is_action_just_pressed("inventory"):
			Util.simple_message(L10n.tr_msg("It's not possible to do anything in here."))
			Util.play_sound(hud.sound_ui_deny)
		return
	if !_reading_messages and (Util.World() and !Util.World().is_ending) and Input.is_action_just_pressed("inventory"):
		if is_in_day_scene():
			Util.simple_message("I need to fall asleep first.")
			Util.play_sound(hud.sound_ui_deny)
			if inventory_viewport.visible:
				inventory_viewport.hide()
			return
		if weapon_throwable.visible and weapon_throwable.is_throwing():
			Util.play_sound(hud.sound_ui_deny)
			return
		if inventory_viewport.visible:
			inventory_viewport.hide()
			Util.play_sound(hud.sound_ui_deny)
		else:
			inventory_viewport.show()
			Util.play_sound(hud.sound_ui_generic)
			_try_aether_time_stop()
		toggle_inventory.emit()

	_update_sprint_toggle()


	if _is_crouched:
		_is_sprinting = false
	else:
		if is_sprint_input_active() and !_is_inventory_open() and get_stamina() > 0 and is_on_floor() and get_move_input() != Vector2.ZERO and not has_equipment("body_tuxedo"):
			if weapon and weapon.is_sighted():
				weapon.sight()
			if has_equipment("head_oxygen_mask"):
				set_stamina(get_stamina() - 0.3)
			else:
				set_stamina(get_stamina() - 0.5)
			if get_stamina() <= 0:
				_stamina_recovery_delay = 2.0
			else:
				_stamina_recovery_delay = delta + 0.1
			_is_sprinting = true
		else:
			_is_sprinting = false

	if _stamina_recovery_delay > 0:
		_stamina_recovery_delay -= delta

	if _stamina_recovery_delay <= 0 and not in_focus():
		var stamina_recover_amount = 0.4
		var stamina_recover_multiplier: float = 1.0
		if has_equipment("accessory_jade_amulet"):
			stamina_recover_multiplier *= 1.125
		if _is_affected_by_stimulant_shot:
			stamina_recover_multiplier *= 2.0
		set_stamina(get_stamina() + stamina_recover_amount * stamina_recover_multiplier)



	var input_dir = get_move_input()
	if _control_is_disabled_delay > 0 or _reading_messages or _is_inventory_open():
		input_dir = Vector2.ZERO
		direction = Vector3.ZERO
	else:

		direction = (eye.transform.basis * Vector3(input_dir.x, 0, input_dir.y)).normalized()

	if _tuxedo_dash_cooldown_timer > 0:
		_tuxedo_dash_cooldown_timer -= delta

	if _pocket_use_cooldown_timer > 0:
		_pocket_use_cooldown_timer -= delta


	if _pocket_pending_item != "" and not animation.is_playing():
		_pocket_pending_item = ""
	if has_equipment("body_tuxedo") and Input.is_action_just_pressed("sprint") and _tuxedo_dash_cooldown_timer <= 0 and get_stamina() >= TUXEDO_DASH_STAMINA_COST and !_is_inventory_open() and !_reading_messages and _control_is_disabled_delay <= 0 and !Util.World().is_ending:
		_tuxedo_dash_direction = direction if direction.length_squared() > 0.0 else - eye.transform.basis.z.slide(Vector3.UP).normalized()
		_tuxedo_dash_timer = TUXEDO_DASH_DURATION
		_tuxedo_dash_cooldown_timer = TUXEDO_DASH_COOLDOWN
		set_stamina(get_stamina() - TUXEDO_DASH_STAMINA_COST)
		_stamina_recovery_delay = 1.0

	if _tuxedo_dash_timer > 0:
		direction = _tuxedo_dash_direction
		_tuxedo_dash_timer -= delta

	if _handle_noclip(delta, input_dir):
		return


	_handle_crouch(delta)

	if not _handle_water_physics(delta):
		var recently_on_floor: = (Engine.get_physics_frames() - _last_frame_was_on_floor) <= 4
		if (is_on_floor() or _snapped_to_stairs_last_frame or recently_on_floor) and (Input.is_action_just_pressed("jump") or Input.is_action_just_pressed("crouch_jump")) and !_is_inventory_open() and !_reading_messages and !_suppress_jump_until_release and get_stamina() >= 15 and !Util.World().is_ending:
			velocity.y = get_jump_velocity()
			if Engine.get_physics_frames() - _crouch_pressed_frame <= 6:
				_pending_crouch_jump = true
			play_footstep()
			set_stamina(get_stamina() - 15)
			_stamina_recovery_delay = 1.0
			_set_noise_radius(6 * get_stealth_factor())
			_last_frame_was_on_floor = 0
		if is_on_floor() or _snapped_to_stairs_last_frame:
			_handle_ground_physics(delta)
		else:
			_handle_air_physics(delta)


	if _noise_area_check_timer <= 0:
		_passive_noisearea_body_check()
		_noise_area_check_timer = NOISE_AREA_CHECK_INTERVAL
	else:
		_noise_area_check_timer -= delta


	var velocity_clamped = clamp(velocity.length(), 0.5, SPRINT_SPEED * 2)
	var target_fov: float = base_fov * sighted_fov_multiplier + FOV_CHANGE * velocity_clamped
	cam.fov = lerp(cam.fov, target_fov, 1.0 - exp(-8.0 * delta))


	if _tuxedo_dash_timer > 0:
		_set_noise_radius(0)
	elif velocity_clamped <= 1:
		pass
	elif velocity_clamped <= CROUCH_SPEED:
		_set_noise_radius(1 * get_stealth_factor())
	elif velocity_clamped <= WALK_SPEED:
		_set_noise_radius(3 * get_stealth_factor())
	else:
		_set_noise_radius(6 * get_stealth_factor())
	noise_area_collider.shape.radius = lerp(noise_area_collider.shape.radius, 0.0, delta)


	velocity += _knockback_force

	_knockback_force = lerp(_knockback_force, Vector3(), delta * 5)
	var velocity_before_collision = velocity
	if _is_airborne and velocity.y < _peak_fall_velocity_y:
		_peak_fall_velocity_y = velocity.y
	if not _handle_step_up(delta):
		_handle_movement(delta)
		_handle_step_down()
	_sway_view(input_dir.x, delta)

	if is_on_floor() and _is_airborne and (_peak_fall_velocity_y < 0 or velocity_before_collision.y < 0):
		_is_airborne = false
		var peak_fall_speed = - min(_peak_fall_velocity_y, velocity_before_collision.y)
		_peak_fall_velocity_y = 0.0
		var _landed_in_water = _in_water or get_tree().get_nodes_in_group("water_area").any( func(w): return w.overlaps_body(self))
		if _landed_in_water and not _submerged_in_water:
			_spawn_water_splash(1.2)
			play_footstep(G.GroundType.SHALLOW_WATER, false)
		if Util.World() and Util.World().take_fall_damage and not _landed_in_water:
			var fall_damage = max(0, ceil(0.2418 * peak_fall_speed * 200 / WALK_SPEED - 141.75))
			if fall_damage >= 1:
				take_damage(fall_damage, 0.8, G.DamageType.FALL)
	_airborne_velocity_y = velocity.y

func _handle_movement(delta: float) -> void :


	if not _snapped_to_stairs_last_frame:
		var velocity_y: = velocity.y
		var motion: = velocity * delta
		for _i in max_slides:
			var collision: = move_and_collide(motion, true, safe_margin)
			if not collision:
				break
			var normal: = collision.get_normal()
			motion = collision.get_remainder().slide(normal)
			velocity = velocity.slide(normal)


			if abs(normal.y) < 0.7 or (normal.y >= 0.7 and _is_airborne and velocity_y < 0):
				velocity.y = velocity_y
	move_and_slide()

func move_and_slide_own() -> bool:
	var collided: = false


	var motion: = velocity * get_delta_time()
	for step in max_slides:
		var _collision: = move_and_collide(motion)
		if !_collision: break


		var normal = _collision.get_normal()
		motion = _collision.get_remainder().slide(normal)
		velocity = velocity.slide(normal)

		collided = true

	return collided

func get_delta_time() -> float:
	if Engine.is_in_physics_frame():
		return get_physics_process_delta_time()

	return get_process_delta_time()

func _headbob(time) -> Vector3:
	var pos = Vector3.ZERO
	var crouching_multipler = 1
	if _is_crouched:
		crouching_multipler = 0.25
	pos.y = sin(time * BOB_FREQ) * BOB_AMP
	pos.x = cos(time * BOB_FREQ / 2) * BOB_AMP

	var low_pos = BOB_AMP - 0.05
	if pos.y > - low_pos:
		_can_play_footstep = true

	if pos.y < - low_pos and _can_play_footstep and is_on_floor():
		if _in_water and !_submerged_in_water:
			play_footstep(G.GroundType.SHALLOW_WATER)
			_spawn_water_splash(0.6)
		else:
			play_footstep()
		_can_play_footstep = false
	var sighted_bob_multiplier = 1.0
	if velocity.length() < SPRINT_SPEED:
		if weapon and weapon.is_sighted():
			sighted_bob_multiplier = 0.5
	pos.y = pos.y * crouching_multipler * sighted_bob_multiplier
	pos.x = pos.x * crouching_multipler * sighted_bob_multiplier

	return Vector3.ZERO

func _get_wall_clip_local_offset() -> Vector3:
	if weapon and (weapon.ammo_type == G.AmmoType.THROWABLE or weapon.ammo_type == G.AmmoType.MELEE):
		return Vector3.ZERO

	var check_distance: = WALL_CLIP_FALLBACK_DISTANCE
	if weapon and weapon.muzzle:

		var forward: = - cam.global_transform.basis.z
		var muzzle_forward_distance: = (weapon.muzzle.global_position - cam.global_position).dot(forward)
		check_distance = clamp(
			muzzle_forward_distance, WALL_CLIP_MIN_CHECK_DISTANCE, WALL_CLIP_MAX_CHECK_DISTANCE
		)



	var cast_distance = max(check_distance, WALL_CLIP_FALLBACK_DISTANCE)
	wall_clip_raycast.target_position = Vector3(0, 0, - cast_distance)
	wall_clip_raycast.force_raycast_update()
	if not wall_clip_raycast.is_colliding():
		return Vector3.ZERO

	var hit_distance = cam.global_position.distance_to(wall_clip_raycast.get_collision_point())

	var muzzle_retract = max(0.0, check_distance - hit_distance)
	var retract = clamp(WALL_CLIP_BASE_RETRACT + muzzle_retract, 0.0, WALL_CLIP_MAX_RETRACT)

	var world_offset = cam.global_transform.basis.z.normalized() * retract

	return arms.global_transform.basis.inverse() * world_offset

func _weapon_bob(time, velocity_value: float, delta) -> void :
	if weapon_holder:
		var wall_clip_offset: = _get_wall_clip_local_offset()
		if velocity_value > 1 and is_on_floor():
			var bob_amount: float = 0.01
			var bob_multiplier_z: float = 3.0
			var bob_multiplier_y: float = 2.0
			if velocity_value >= SPRINT_SPEED:
				bob_multiplier_y *= 2
				bob_multiplier_z *= 2
			else:
				if weapon and weapon.is_sighted():
					bob_multiplier_y *= 0.1
					bob_multiplier_z *= 0.1
			weapon_holder.position.y = lerp(
				weapon_holder.position.y, 
				(
					_def_weapon_holder_position.y
					+ sin(time * BOB_FREQ) * bob_amount * bob_multiplier_y
					+ wall_clip_offset.y
				), 
				10 * delta
			)
			weapon_holder.position.z = lerp(
				weapon_holder.position.z, 
				(
					_def_weapon_holder_position.z
					+ sin(time * BOB_FREQ * 0.5) * bob_amount * bob_multiplier_z
					+ wall_clip_offset.z
				), 
				10 * delta
			)
		else:
			weapon_holder.position.y = lerp(
				weapon_holder.position.y, 
				_def_weapon_holder_position.y + wall_clip_offset.y, 
				10 * delta
			)
			weapon_holder.position.z = lerp(
				weapon_holder.position.z, 
				_def_weapon_holder_position.z + wall_clip_offset.z, 
				10 * delta
			)
		weapon_holder.position.x = lerp(
			weapon_holder.position.x, 
			_def_weapon_holder_position.x + wall_clip_offset.x, 
			10 * delta
		)

func _switch_to_any_weapon() -> void :
	for i in range(3):
		if weapon_slots[i]:
			_switch_weapon(i + 1)
			return
	_switch_weapon(0)

func _switch_weapon(slot: int) -> void :
	if _pocket_holding or _pocket_pending_item != "":
		return
	if slot == weapon_slot || animation.is_playing() || (( not weapon_slots[slot - 1]) and slot < 4) || Util.World().is_ending:
		return
	if slot == 4:

		if has_equipment("body_paramedic_coat"):
			return
		var throwables = Util.Player().inventory_data.get_throwable_items_list()
		if throwables.values().size() <= 0:
			return
	weapon_slot_switch_to = slot
	if Util.is_valid(weapon):
		weapon.set_player(null)
		weapon.cancel_reload()
		_holster_weapon(weapon)
	else:
		var reload_speed_multiplier: float = 1.0
		if Util.Player()._is_affected_by_nootropics_shot:
			reload_speed_multiplier *= 1.25

		if reload_speed_multiplier > 1.0:
			animation.play("draw_weapon", -1, reload_speed_multiplier)
		else:
			animation.play("draw_weapon")
		weapon = weapon_slots[weapon_slot_switch_to - 1]
		weapon_slot = weapon_slot_switch_to
		if weapon == weapon_throwable:
			weapon.reset()
		var switched_weapon: = weapon
		Util.timer(self, 0.1, 
			func():
				Util.enable(switched_weapon)
		)
		weapon.set_player(self)
		sound_weapon_show.play()

func _holster_weapon(_wpn) -> void :
	hand_animating = true
	var holster_speed_multiplier: float = 1.0
	if Util.Player()._is_affected_by_nootropics_shot:
		holster_speed_multiplier *= 1.25
	if Util.Player().has_equipment("body_tactical_vest"):
		holster_speed_multiplier *= 1.25
	if holster_speed_multiplier > 1.0:
		animation.play("holster_weapon", -1, holster_speed_multiplier)
	else:
		animation.play("holster_weapon")
	sound_weapon_away.play()

func _on_animation_finish(anim_name) -> void :
	if anim_name == "holster_weapon":
		Util.disable(weapon)
		if _pocket_pending_item != "" and _is_redrawing_weapon:
			var pending_item: = _pocket_pending_item
			_pocket_pending_item = ""
			_take_out_and_use_pocket_item(pending_item, func(): _on_animation_finish("holster_weapon"))
			return
		if weapon_slot_switch_to == 0:
			hand_animating = false
			weapon_slot = 0
			_last_weapon_slot = 0
			weapon = null
			return
		var draw_speed_multiplier: float = 1.0
		if Util.Player()._is_affected_by_nootropics_shot:
			draw_speed_multiplier *= 1.25
		if Util.Player().has_equipment("body_tactical_vest"):
			draw_speed_multiplier *= 1.25
		if draw_speed_multiplier > 1.0:
			animation.play("draw_weapon", -1, draw_speed_multiplier)
		else:
			animation.play("draw_weapon")
		weapon = weapon_slots[weapon_slot_switch_to - 1]

		if not _is_redrawing_weapon:
			_last_weapon_slot = weapon_slot
		_is_redrawing_weapon = false
		weapon_slot = weapon_slot_switch_to
		Util.enable(weapon)
		weapon.set_player(self)
		sound_weapon_show.play()
		var switched_weapon: = weapon
		Util.timer(self, 0.1, 
			func():
				Util.enable(switched_weapon)
		)
	elif anim_name == "draw_weapon":
		hand_animating = false

func _use() -> void :
	if _focus_object:
		unfocus()
		return
	_update_interact_target()
	var target = _interact_target
	if target == null:
		return
	if target is PickUp:
		target.interact()
	elif "inventory_data" in target:
		target.player_interact()
	elif _is_interactable(target):
		target.interact()

func _update_interact_target() -> void :
	_interact_target = _find_interact_target()



func _find_interact_target() -> Object:
	if shapecast_item.is_colliding() and shapecast_item.get_collider(0) is PickUp:
		return shapecast_item.get_collider(0)
	if shapecast_interact.is_colliding():
		var collider = shapecast_interact.get_collider(0)
		if Util.is_valid(collider) and ("inventory_data" in collider or _is_interactable(collider)):
			return collider
	var max_angle: = deg_to_rad(INTERACT_ASSIST_ANGLE_CONTROLLER if is_using_controller() else INTERACT_ASSIST_ANGLE_MOUSE)
	if max_angle <= 0.0:
		return null
	var space: = get_world_3d().direct_space_state
	var origin: = cam.global_position
	var forward: = - cam.global_transform.basis.z
	if _interact_assist_query == null:
		var sphere: = SphereShape3D.new()
		sphere.radius = INTERACT_RANGE
		_interact_assist_query = PhysicsShapeQueryParameters3D.new()
		_interact_assist_query.shape = sphere
		_interact_assist_query.collision_mask = INTERACT_ASSIST_CANDIDATE_MASK
		_interact_assist_query.collide_with_bodies = true
		_interact_assist_query.collide_with_areas = false
	_interact_assist_query.transform = Transform3D(Basis.IDENTITY, origin)
	var candidates: Array = []
	for result in space.intersect_shape(_interact_assist_query, 64):
		var collider = result.collider


		if not Util.is_valid(collider) or not (collider is PickUp or _is_interactable(collider)):
			continue
		var shape_node = collider.shape_owner_get_owner(collider.shape_find_owner(result.shape))
		if not (shape_node is CollisionShape3D) or shape_node.shape == null:
			continue
		var xf: Transform3D = shape_node.global_transform
		var inv: = xf.affine_inverse()
		var aabb: = _get_shape_local_aabb(shape_node.shape)
		var local_origin: = inv * origin


		if aabb.grow(0.05).has_point(local_origin):
			continue
		var point: = xf * _closest_point_on_aabb_to_ray(aabb, local_origin, (inv.basis * forward).normalized())
		var to_point: = point - origin
		if to_point.length() > INTERACT_RANGE:
			continue
		var angle: = forward.angle_to(to_point)
		var is_current: bool = collider == _interact_target
		if angle > max_angle * (INTERACT_ASSIST_STICKY_MULT if is_current else 1.0):
			continue
		var center: = xf * aabb.get_center()
		candidates.append({
			"collider": collider, 
			"point": point, 
			"center": center, 
			"score": angle * (0.7 if is_current else 1.0), 
		})
	candidates.sort_custom( func(a, b): return a.score < b.score)
	for c in candidates:
		if _has_interact_line_of_sight(space, origin, c.point, c.collider) or _has_interact_line_of_sight(space, origin, c.center, c.collider):
			return c.collider
	return null

func _has_interact_line_of_sight(space: PhysicsDirectSpaceState3D, origin: Vector3, target: Vector3, collider: Object) -> bool:

	var end: = target + (target - origin).normalized() * 0.05
	var query: = PhysicsRayQueryParameters3D.create(origin, end, INTERACT_ASSIST_BLOCK_MASK)
	var hit: = space.intersect_ray(query)
	return hit.is_empty() or hit.collider == collider



func _closest_point_on_aabb_to_ray(aabb: AABB, origin: Vector3, dir: Vector3) -> Vector3:
	var p: = aabb.get_center()
	for _i in 3:
		var t: = maxf((p - origin).dot(dir), 0.0)
		p = (origin + dir * t).clamp(aabb.position, aabb.end)
	return p

func _get_shape_local_aabb(shape: Shape3D) -> AABB:
	if shape is BoxShape3D:
		var size: Vector3 = (shape as BoxShape3D).size
		return AABB( - size * 0.5, size)
	if shape is SphereShape3D:
		var r: float = (shape as SphereShape3D).radius
		return AABB( - Vector3.ONE * r, Vector3.ONE * r * 2.0)


	return shape.get_debug_mesh().get_aabb()

func _is_interactable(obj: Object):
	return obj is DoorTransform or obj is DoorTeleport or obj is PickUp or obj is LockCardReader or obj is Note or obj is TriggerInteract or obj is TriggerButton or obj is TriggerButtonToggle or obj is ValveControl or obj is PowerLeverControl or obj is RopeAccessDescent or obj is LootCorpse or obj is PropVendingMachine or obj is DarkOrb

func apply_orb_upgrade(type: String) -> void :
	var total_before = _orb_health_upgrades + _orb_damage_upgrades + _orb_stamina_upgrades
	_orb_sanity_drain_mult *= 0.85
	match type:
		"health":
			_orb_health_upgrades += 1
		"damage":
			_orb_damage_upgrades += 1
		"stamina":
			_orb_stamina_upgrades += 1
	sync_orb_stat_caps()
	if last_drawn_symbol == TransformationCircle.Symbol.VERDIGRIS:
		if type == "health":
			heal(5)
		elif type == "stamina":
			set_stamina(get_stamina() + 5)
	if total_before == 0:
		var sigil: InventoryItemData = load("res://resources/items/sin.tres").duplicate()
		sigil.description = _get_orb_sigil_description()
		inventory_data.keychain_item_datas.push_back(sigil)
		Steamworks.unlock_achievement(Steamworks.ACH.SIN)
	else:
		_update_orb_sigil_description()

func add_inventory_extra_row() -> void :
	inventory_extra_rows = mini(inventory_extra_rows + 1, MAX_INVENTORY_EXTRA_ROWS)


	inventory_control.set_player_inventory_data(inventory_data)

	inventory.update_scaling(Util.get_ui_scaling_factor())




func sync_inventory_expansion_shop_entry(entry: Dictionary, prices: Array[int]) -> void :
	entry["limit"] = 1 if inventory_extra_rows < MAX_INVENTORY_EXTRA_ROWS else 0
	entry["price"] = prices[mini(inventory_extra_rows, prices.size() - 1)]

func buy_inventory_extra_row() -> void :
	add_inventory_extra_row()
	Util.simple_message("Your inventory can hold more now.")







func sync_orb_stat_caps() -> void :





	MAX_HEALTH = get_base_max_health() * (0.75 if _is_mutilated else 1.0)
	MAX_STAMINA = get_base_max_stamina() * (0.75 if _is_in_dyspnea else 1.0)
	set_health(min(get_health(), MAX_HEALTH))
	set_stamina(min(get_stamina(), MAX_STAMINA))

func _get_orb_sigil_description() -> String:


	return "ITEM_SALVATION_CLEANSED_DESC" if Util.has_defeated_dark_beast() else "ITEM_SIN_BURDEN_DESC"

func _update_orb_sigil_description() -> void :
	for item_data in inventory_data.keychain_item_datas:
		if item_data.unique_name == "sin":
			item_data.description = _get_orb_sigil_description()
			if Util.has_defeated_dark_beast():
				item_data.name = "ITEM_SALVATION_NAME"
				item_data.texture = load("res://resources/textures/items/salvation.png")
			return

func _is_mouse_interactable(obj: Object):
	return obj is Button3DSpin or obj is Button3D

func use_inventory_item_data(item_data: InventoryItemData, data: InventoryData, uuid) -> void :
	item_data.use(self, data, uuid)

func get_inventory_item_drop_position() -> Vector3:
	var dir = - cam.global_transform.basis.z
	return cam.global_position + dir * 2

func heal(value):
	if value <= 0:
		return
	set_health(min(MAX_HEALTH, get_health() + value))

func heal_over_time(value):
	if value <= 0:
		return

func set_health(value: float):
	_health = snapped(min(max(0, value), MAX_HEALTH), 0.01)
	if hud:
		hud.set_health(_health)
		if _health < 25 and !has_equipment("head_volto"):
			hud.screen_desaturation_health.show()
		else:
			hud.screen_desaturation_health.hide()

func get_health() -> float:
	return _health

func add_sanity(value) -> void :
	set_sanity(get_sanity() + value)


func get_food_sanity_restore(amount: int) -> int:
	if last_drawn_symbol == TransformationCircle.Symbol.SULFUR:
		return roundi(amount * SULFUR_FOOD_SANITY_MULTIPLIER)
	return amount

func set_sanity(value) -> void :
	var new_sanity = min(max(0, value), MAX_SANITY)
	hud.set_sanity(new_sanity, _sanity)
	_sanity = new_sanity

func _update_lamp_positions() -> void :
	var lamp_pos: Vector3 = cam.transform.basis.inverse() * Vector3(LAMP_HIP_OFFSET.x, _lamp_hip_y, LAMP_HIP_OFFSET.z)
	utility_gas_lamp.position = lamp_pos
	utility_led_lamp.position = lamp_pos


func apply_flashlight_sanity_energy(sanity: int) -> void :
	var level: float = Util.get_flashlight_energy_level_from_sanity(sanity)
	flashlight.light_energy = FLASHLIGHT_BASE_ENERGY * level
	utility_compact_flashlight.light_energy = COMPACT_FLASHLIGHT_BASE_ENERGY * level
	utility_wide_beam_flashlight.light_energy = WIDE_BEAM_FLASHLIGHT_BASE_ENERGY * level

func set_stamina(value):
	_stamina = min(max(0, value), MAX_STAMINA)
	hud.set_stamina(_stamina)

func get_sanity() -> int:
	return _sanity

func get_stamina() -> float:
	return _stamina

func get_base_max_health() -> int:
	return 100 + (_orb_health_upgrades * 5 if last_drawn_symbol == TransformationCircle.Symbol.VERDIGRIS else 0)

func get_base_max_stamina() -> int:
	return 100 + (_orb_stamina_upgrades * 5 if last_drawn_symbol == TransformationCircle.Symbol.VERDIGRIS else 0)

func get_forward() -> Vector3:
	return - raycast.get_global_transform().basis.z

func get_right() -> Vector3:
	return cam.get_global_transform().basis.x

func get_up() -> Vector3:
	return Vector3(0, 1, 0)

func get_looking_at_point() -> Vector3:
	if !raycast.is_colliding():
		return Vector3()
	return raycast.get_collision_point()

func is_frozen() -> bool:
	return _frozen

func freeze() -> void :
	_frozen = true

func unfreeze() -> void :
	if _dead:
		return
	_frozen = false

func is_invincible() -> bool:
	return _invincible

func set_invincible(value: bool) -> void :
	_invincible = value

func set_no_room_to_move(value: bool) -> void :
	_no_room_to_move = value

func focus(obj) -> void :
	if _dead and not preload("res://scripts/coop/presentation_view.gd").active(self):
		return
	if not is_instance_valid(obj) or not obj.is_inside_tree() or obj.is_queued_for_deletion() or _focus_releasing:
		return
	if _focus_target_id == obj.get_instance_id():
		return
	if _focus_target_id != 0:
		unfocus()
	_cam_rotation_before_focus = cam.global_rotation
	_cam_position_before_focus = cam.position



	_focus_object = obj
	_focus_target_id = obj.get_instance_id()
	# A same-frame focus replacement reuses the original environment baseline.
	_restore_focus_effects = false
	# A synchronized unlock can delete the focus anchor before another input.
	# Its Node reference then becomes null, but eye.hide() and camera effects
	# remain. Release while the target still exists, on every affected peer.
	obj.tree_exiting.connect(_focus_target_exiting.bind(_focus_target_id), CONNECT_ONE_SHOT)
	eye.hide()
	Cursor.set_mode(Cursor.MODE_VISIBLE)
	set_crosshair(CrosshairDisplay.NONE)
	if is_using_controller():
		var center: = get_viewport().get_visible_rect().size / 2.0
		warp_focus_cursor(center)
	if Util.Env() and not _focus_env_active:
		_saved_vfog_reprojection = Util.Env().volumetric_fog_temporal_reprojection_amount
		_saved_sdfgi_enabled = Util.Env().sdfgi_enabled
		Util.Env().volumetric_fog_temporal_reprojection_amount = 0.0
		Util.Env().sdfgi_enabled = false
		_focus_env_active = true

func _focus_target_exiting(identity: int) -> void:
	if identity == _focus_target_id:
		unfocus()

func unfocus() -> void :
	# Original completion callbacks may also call this after target removal.
	# Keep it idempotent without releasing unrelated freeze/reading states.
	if _focus_releasing or (_focus_target_id == 0 and not is_instance_valid(_focus_object)):
		return
	_focus_releasing = true
	if is_instance_valid(_focus_object):
		var exiting := _focus_target_exiting.bind(_focus_target_id)
		if _focus_object.tree_exiting.is_connected(exiting):
			_focus_object.tree_exiting.disconnect(exiting)
		if _focus_object.has_method("on_unfocus"):
			_focus_object.on_unfocus()
		elif is_instance_valid(_focus_object.get_parent()) and _focus_object.get_parent().has_method("on_unfocus"):
			_focus_object.get_parent().on_unfocus()
	_focus_object = null
	_focus_target_id = 0
	_controller_spin_grab = null
	cam.position = _cam_position_before_focus
	cam.global_rotation = _cam_rotation_before_focus
	eye.show()
	Cursor.set_icon(null)
	Cursor.set_mode(Cursor.MODE_CAPTURED)
	_restore_focus_effects = true
	_focus_releasing = false



func in_focus() -> bool:
	return _focus_object != null

func in_inspection() -> bool:
	return hud.inspection.visible

func should_enable_mouse() -> bool:
	return in_focus() or in_inspection() or _is_inventory_open()






func equip_equipment(item: InventoryItemDataEquipment) -> bool:
	var slot = item.body_part
	var previous: = equipment_slots_item_data[slot - 1]
	var off_grid: = not item.takes_bag_space_when_worn()
	var freed_slot: = inventory_data.get_anchor_slot(item)
	if off_grid:
		inventory_data.free_cells(item)
	if previous and previous != item:


		if off_grid and inventory_data.item_datas.values().has(previous) and not inventory_data.place_in_grid(previous, freed_slot):
			if freed_slot:
				inventory_data.occupy_slot(item, freed_slot)
			hud.set_simple_message_with_pickup_preview(
				tr("LOOT_TRIED_PICKUP_MSG") % ("[color=%s]%s[/color]" % [G.COLOR_ITEM_EQUIPMENT, tr(previous.name)]), 
				previous
			)
			return false
		if slot == 4:

			enable_utility(false, true)
		previous.unequip()
	inventory.update_equipment_gui(slot, item)
	equipment_slots_item_data[slot - 1] = item
	hud.update_volto_effect()
	if item.unique_name == "body_paramedic_coat" and (weapon_slot == 4 or weapon_slot_switch_to == 4):
		_switch_to_any_weapon()
		hud.hide_ammo_throwable()
	inventory_data.inventory_updated.emit(inventory_data)
	return true

func equip_weapon(slot: int, item: InventoryItemDataWeapon, switch_to_equipped: bool = true) -> void :

	inventory.update_weapon_gui(slot, item)
	if slot == weapon_slot and item.equip_slot == slot:
		return
	if weapon_slots_item_data[slot - 1]:
		weapon_slots_item_data[slot - 1].unequip()
		if weapon_slot == slot:

			weapon.set_player(null)
			weapon.cancel_reload()
			Util.disable(weapon)
			weapon_slot = 0
			hud.set_ammo_label(null, 0, 0, 0)
			weapon = null
	if item.equip_slot > 0:
		if item.equip_slot == weapon_slot:

			weapon_slot = slot
		var prev_slot = item.equip_slot - 1
		if weapon_slots_item_data[prev_slot]:
			weapon_slots_item_data[prev_slot].unequip()
			weapon_slots_item_data[prev_slot] = null
			weapon_slots[prev_slot] = null
	var wpn_of_choice: Weapon = get_weapon(item.unique_name)
	item.equip_slot = slot
	if wpn_of_choice:
		wpn_of_choice.set_item_data(item)
		item.reload_attachments()
		weapon_slots[slot - 1] = wpn_of_choice
		weapon_slots_item_data[slot - 1] = item
	if weapon == null and switch_to_equipped:
		_switch_weapon(slot)

func unequip(slot: int, item_type: String) -> void :
	if item_type == "InventoryItemDataWeapon":
		if slot == 0:
			return
		if weapon_slot == 0 and weapon_slot_switch_to == 0:
			return
		inventory.update_weapon_gui(slot, null)
		if weapon_slot == slot:
			weapon.set_player(null)
			weapon.cancel_reload()
			Util.disable(weapon)
			weapon_slot = 0
			weapon = null
			hud.set_ammo_label(null, 0, 0, 0)
		if hand_animating and weapon_slot_switch_to == slot:

			weapon_slot_switch_to = 0

		weapon_slots_item_data[slot - 1] = null
		weapon_slots[slot - 1] = null
	elif item_type == "InventoryItemDataEquipment":
		if slot == 4:

			enable_utility(false, true)
		inventory.update_equipment_gui(slot, null)
		equipment_slots_item_data[slot - 1] = null
		hud.update_volto_effect()


func _spawn_water_splash(splash_scale: float = 1.0) -> void :
	if not water_raycast.is_colliding():
		return
	var ground_type = water_raycast.get_collider().get_node_or_null("GroundType")
	if Util.should_spawn_splashwake(ground_type):
		var splashwake = Util.spawn_splashwake(ground_type)
		Util.World().add_child(splashwake)
		splashwake.global_position = water_raycast.get_collision_point() + Vector3(0, 0.01, 0)
		splashwake.scale = Vector3.ONE * splash_scale


func set_in_water(in_water: bool, tint: Color = Color(0, 164, 199, 0.18)) -> void :
	_in_water = in_water
	_water_tint = tint
	if in_water:
		_has_water_jump_force = true

		if _is_burning:
			set_status_effect(G.StatusEffect.BURNING, false)

func reset_water_state() -> void :
	sound_underwater.stop()
	AudioServer.set_bus_effect_enabled(master_bus_index, water_low_pass_effect_index, false)
	if hud:
		hud.set_enable_water_effects(false)
	_submerged_in_water = false

func set_submerged_in_water(submerged_in_water: bool) -> void :
	if _submerged_in_water != submerged_in_water:
		if _submerged_in_water == true and submerged_in_water == false:
			_has_water_jump_force = true
			Util.play_sound(sound_water_exit)
			sound_underwater.stop()
			Util.timer(self, 0, func():
				AudioServer.set_bus_effect_enabled(master_bus_index, water_low_pass_effect_index, false)
			)
		else:
			Util.play_sound(sound_water_enter)
			sound_underwater.play()
			Util.timer(self, 0.3, func():
				if !_submerged_in_water:
					return
				AudioServer.set_bus_effect_enabled(master_bus_index, water_low_pass_effect_index, true)
			)
		_spawn_water_splash()
		if hud:
			hud.set_enable_water_effects(submerged_in_water)
			hud.set_water_effects_tint(_water_tint)
		_submerged_in_water = submerged_in_water




var survive_lethal_hit: bool = false
var gehenna_instead_of_death = null




const SULFUR_CLOAK_SURVIVE_SANITY_COST: int = 40
const SULFUR_CLOAK_SURVIVE_COOLDOWN: float = 180.0


const SULFUR_CLOAK_SURVIVE_INVULN: float = 1.0
var _sulfur_cloak_survive_cooldown: float = 0.0
var _sulfur_cloak_invuln_time: float = 0.0







const DOOR_ARRIVAL_GRACE: float = 0.5
var _door_arrival_grace_time: float = 0.0

func start_door_arrival_grace() -> void :
	_door_arrival_grace_time = DOOR_ARRIVAL_GRACE

func is_unnoticed_after_door() -> bool:
	return _door_arrival_grace_time > 0





var _door_transit_time: float = 0.0

func start_door_transit(duration: float) -> void :
	_door_transit_time = maxf(_door_transit_time, duration)

func _try_sulfur_cloak_survive(sanity_before_hit: int, source: G.DamageSource) -> bool:
	if source != G.DamageSource.ENEMY or not has_attuned_cloak(TransformationCircle.Symbol.SULFUR):
		return false
	if sanity_before_hit <= G.SANITY_MILD_MADNESS_THRESHOLD or _sulfur_cloak_survive_cooldown > 0:
		return false
	_sulfur_cloak_survive_cooldown = SULFUR_CLOAK_SURVIVE_COOLDOWN
	_sulfur_cloak_invuln_time = SULFUR_CLOAK_SURVIVE_INVULN
	set_health(1)
	add_sanity( - SULFUR_CLOAK_SURVIVE_SANITY_COST)




	for ailment in TransformationCircle.SALT_AILMENTS:
		if has_status_effect(ailment):
			set_status_effect(ailment, false)
		grant_ailment_immunity(ailment, CURE_IMMUNITY_DURATION)
	hud.flash_symbol_faint(TransformationCircle.Symbol.SULFUR)
	Util.simple_message(L10n.tr_msg("tc_sulfur_cloak_survived"))
	return true




func take_damage(damage: float, slow_multipler = 1, damage_type = G.DamageType.NONE, source: G.DamageSource = G.DamageSource.OTHER, roll_ailment: bool = true) -> void :
	if _invincible and damage_type != G.DamageType.INTERNAL:
		return
	if _sulfur_cloak_invuln_time > 0 and source == G.DamageSource.ENEMY:
		return
	if (_door_arrival_grace_time > 0 or _door_transit_time > 0) and source == G.DamageSource.ENEMY:
		return
	if _dead or damage <= 0 or Util.FL_GODMODE:
		return


	var sanity_before_hit: int = _sanity
	if damage_type != G.DamageType.NONE:
		if _sound_damaged.has(damage_type):
			Util.play_sound(Util.rand_element(_sound_damaged[damage_type]))
	damage = on_damage_taken(damage, damage_type)

	match damage_type if roll_ailment else G.DamageType.NONE:
		G.DamageType.SLASH:
			var p: = randf()
			if p <= 0.33:
				set_status_effect(G.StatusEffect.BLEEDING)
			if Util.is_hard_or_harder() and randf() <= 0.1:
				set_status_effect(G.StatusEffect.MUTILATED)
		G.DamageType.ACID:
			var p: = randf()
			if p <= 0.5:
				set_status_effect(G.StatusEffect.NAUSEA)
		G.DamageType.POISON:
			var p: = randf()
			if p <= 0.5:
				set_status_effect(G.StatusEffect.POISONED)
		G.DamageType.BLUNT:
			var p: = randf()
			if p <= 0.33:
				set_status_effect(G.StatusEffect.DYSPNEA)
			if Util.is_hard_or_harder() and randf() <= 0.1:
				set_status_effect(G.StatusEffect.MUTILATED)
		G.DamageType.FIRE:
			var p: = randf()
			if p <= 0.5:
				set_status_effect(G.StatusEffect.BURNING)
		G.DamageType.DARKNESS:

			add_sanity( - roundi(damage))

	set_health(get_health() - damage)
	if get_health() <= 0:
		if survive_lethal_hit:

			set_health(1)
			if gehenna_instead_of_death != null:
				Util.send_player_to_gehenna(gehenna_instead_of_death)
		elif not _try_sulfur_cloak_survive(sanity_before_hit, source):
			die()
	var _joys: = Input.get_connected_joypads()
	if CONTROLLER_VIBRATION and _using_controller and _joys.size() > 0:
		var _rumble_intensity: float = clamp(damage / 40.0, 0.15, 1.0)
		Input.start_joy_vibration(_joys[0], _rumble_intensity * 0.3, _rumble_intensity, 0.35)
	hud.screen_hurt_effect(damage_type)

	if not has_attuned_cloak(TransformationCircle.Symbol.AETHER):
		_slow_multiplier = slow_multipler * _slow_multiplier
	if damage_type != G.DamageType.NONE and damage_type != G.DamageType.FALL and damage_type != G.DamageType.INTERNAL:
		add_trauma(damage / 20.0)





var _coop_death_epoch := 0
var _coop_death_blur: Tween

func action_still_active(epoch: int) -> bool:
	return epoch == _coop_death_epoch and alive() and is_inside_tree() and self == Util.Player()

func cancel_death_presentation() -> void:
	_coop_death_epoch += 1
	if _pocket_holding or not _pocket_pending_item.is_empty():
		_pocket_pending_item = ""
		_pocket_holding = false
		# Holstering detached the weapon. Restore its owner without starting
		# a late draw animation over death, spectator or revival.
		if _is_redrawing_weapon:
			_is_redrawing_weapon = false
			hand_animating = false
			if Util.is_valid(weapon) and weapon_slot > 0 and weapon_slots[weapon_slot - 1] == weapon:
				Util.enable(weapon)
				weapon.set_player(self)
	if _coop_death_blur != null and _coop_death_blur.is_valid(): _coop_death_blur.kill()

func _leave_cutscene_for_death() -> void :
	# Inspection freezes the player separately from focus. Leaving it open on
	# death blocks spectator controls, voting and subsequent revival movement.
	var online_session = get_node_or_null("/root/MPSession")
	if online_session != null and online_session.is_online():
		if in_inspection(): uninspect()
		hud.save_screen.hide()
	if preload("res://scripts/coop/presentation_view.gd").active(self): return
	var session = get_node_or_null("/root/MPSession")
	var view = get_viewport().get_camera_3d()
	if session != null and session.is_online() and view != null and view != cam and view != get_node_or_null("CoopSpectator"):
		return # A shared cinematic continues even if this participant dies.
	if in_focus():
		unfocus()
	if not cam.current:
		set_cam_current()

	if _hide_basic_gui:
		show_basic_gui()

func die():
	if _dead:
		return
	cancel_death_presentation()
	var death_epoch := _coop_death_epoch
	_leave_cutscene_for_death()
	if _is_inventory_open():
		inventory_viewport.hide()

	_end_aether_time_stop()
	if Util.Player().hud.save_screen.visible:
		Util.Player().hud.save_screen.hide()
	velocity = Vector3()
	_dead = true
	sound_underwater.stop()
	var prev_collision_layer: int = collision_layer
	var prev_collision_mask: int = collision_mask
	collision_layer = 0
	collision_mask = 0
	set_process(false)
	collision_standing.disabled = true
	collision_standing.process_mode = Node.PROCESS_MODE_DISABLED
	Util.timer(self, 0.5, 
	func():
		if death_epoch != _coop_death_epoch or not _dead or preload("res://scripts/coop/presentation_view.gd").active(self): return
		_coop_death_blur = create_tween()
		_coop_death_blur.tween_property(cam.attributes, "dof_blur_amount", 0.5, 2))
	Util.timer(self, 2.5, 
	func():
		if death_epoch != _coop_death_epoch or not _dead or preload("res://scripts/coop/presentation_view.gd").active(self): return
		hud.screen_die.show()
		hud.animation.play("die_fade_in"))
	animation.play("die1")
	# Online tutorial deaths use the same rescue/checkpoint rules as the campaign.
	var coop_session = get_tree().get_first_node_in_group("mp_session")
	var coop_online: bool = coop_session != null and coop_session.is_online()
	if Util.World().scene_name == "Tutorial" and not coop_online:
		Util.timer(self, 5, 
			func():
				if death_epoch != _coop_death_epoch: return
				_dead = false
				hud.screen_die.hide()
				hud.animation.play_backwards("die_fade_in")
				var respawn_pos
				var respawn_eye_rotation_y
				_trauma = 0
				if Util.World().get_node("CheckpointArea2/Checkpoint2").process_mode == PROCESS_MODE_INHERIT:
					respawn_pos = Util.World().get_node("CheckpointArea2/Checkpoint2").global_position
					respawn_eye_rotation_y = Util.World().get_node("CheckpointArea2/Checkpoint2").rotation.y
				elif Util.World().get_node("CheckpointArea1/Checkpoint1").process_mode == PROCESS_MODE_INHERIT:
					respawn_pos = Util.World().get_node("CheckpointArea1/Checkpoint1").global_position
					respawn_eye_rotation_y = Util.World().get_node("CheckpointArea1/Checkpoint1").rotation.y
				else:
					respawn_pos = Util.World().spawn_position
					respawn_eye_rotation_y = 0
				global_position = respawn_pos
				collision_layer = prev_collision_layer
				collision_mask = prev_collision_mask
				collision_standing.disabled = false
				collision_standing.process_mode = Node.PROCESS_MODE_INHERIT
				cam.attributes.dof_blur_amount = 0.0
				eye.position = Vector3(0, 1.955, 0)
				eye.rotation = Vector3()
				eye.rotation_degrees.y = respawn_eye_rotation_y
				set_health(MAX_HEALTH)
				set_process(true)
		)
		return
	Util.timer(self, 7, 
		func():
			if death_epoch != _coop_death_epoch: return
			set_process(true)
			var spectator = get_node_or_null("CoopSpectator")
			if not _dead or not cam.current or preload("res://scripts/coop/presentation_view.gd").active(self) or (spectator != null and spectator.current):
				return
			var event_load_game: = Event.new()
			add_child(event_load_game)
			event_load_game.persist = false
			event_load_game.set_callback(
				func():
					Util.GUI().get_child(0).get_node("LoadScreen").show()
					Cursor.set_mode(Cursor.MODE_VISIBLE)
			)
			var event_main_menu: = Event.new()
			add_child(event_main_menu)
			event_main_menu.persist = false
			event_main_menu.set_callback(
				func():
					Util.change_to_scene("res://scenes/root.tscn")
					Cursor.set_mode(Cursor.MODE_VISIBLE)
			)
			var choices: Array[Event] = [event_load_game]
			var choice_names: Array[String] = [tr("Load Game")]
			TransformationCircle.SaltAutosave.add_death_choice(self, choices, choice_names)
			choices.append(event_main_menu)
			choice_names.append(tr("Main Menu"))
			Util.multiple_messages([""], true, choices, choice_names)
	)

func die_despair():
	if _dead:
		return
	cancel_death_presentation()
	var death_epoch := _coop_death_epoch
	_leave_cutscene_for_death()
	if _is_inventory_open():
		inventory_viewport.hide()

	_end_aether_time_stop()
	velocity = Vector3()
	_dead = true
	sound_underwater.stop()
	collision_layer = 0
	collision_mask = 0
	set_process(false)
	collision_standing.disabled = true
	collision_standing.process_mode = Node.PROCESS_MODE_DISABLED
	_coop_death_blur = create_tween()
	_coop_death_blur.tween_property(cam.attributes, "dof_blur_amount", 0.5, 2)
	hud.screen_die.show()
	hud.animation.play("die_despair_fade_in")
	Util.play_sound(sound_neck_snap)
	Util.timer(self, 6, 
		func():
			if death_epoch != _coop_death_epoch: return
			set_process(true)
			var spectator = get_node_or_null("CoopSpectator")
			if not _dead or not cam.current or preload("res://scripts/coop/presentation_view.gd").active(self) or (spectator != null and spectator.current):
				return
			var event_load_game: = Event.new()
			add_child(event_load_game)
			event_load_game.persist = false
			event_load_game.set_callback(
				func():
					Util.GUI().get_child(0).get_node("LoadScreen").show()
					Cursor.set_mode(Cursor.MODE_VISIBLE)
			)
			var event_main_menu: = Event.new()
			add_child(event_main_menu)
			event_main_menu.persist = false
			event_main_menu.set_callback(
				func():
					Util.change_to_scene("res://scenes/root.tscn")
					Cursor.set_mode(Cursor.MODE_VISIBLE)
			)
			var choices: Array[Event] = [event_load_game]
			var choice_names: Array[String] = [tr("Load Game")]
			TransformationCircle.SaltAutosave.add_death_choice(self, choices, choice_names)
			choices.append(event_main_menu)
			choice_names.append(tr("Main Menu"))
			Util.multiple_messages([""], true, choices, choice_names)
	)

func add_knockback(dir: Vector3, force: int) -> void :
	if _dead:
		return
	_control_is_disabled_delay = 0.3
	_knockback_force = dir * force * 0.5
	velocity += dir * force * 0.5

func get_stealth_factor() -> float:
	var coefficient = 1.0
	if has_equipment("head_beret"):
		coefficient *= 0.75
	if has_equipment("body_jacket"):
		coefficient *= 0.75
	if last_drawn_symbol == TransformationCircle.Symbol.LUNA and get_symbol_level(TransformationCircle.Symbol.LUNA) >= LUNA_DETECTION_UPGRADE_LEVEL:
		coefficient *= 0.75
	return _stealth_factor * coefficient

func get_symbol_level(symbol: TransformationCircle.Symbol) -> int:
	return _symbol_levels.get(symbol, 1)

func _try_aether_time_stop() -> void :
	# Co-op deliberately has no time stop: no flag, cooldown or global clock change.
	var session = get_node_or_null("/root/MPSession")
	if session != null and session.is_online():
		return
	if last_drawn_symbol != TransformationCircle.Symbol.AETHER:
		return
	if get_symbol_level(TransformationCircle.Symbol.AETHER) < AETHER_TIME_STOP_UPGRADE_LEVEL:
		return
	var now: = Time.get_ticks_msec()
	if _aether_time_stopped or now < _aether_time_stop_ready_at_msec:
		return
	_aether_time_stopped = true
	_aether_time_stop_ready_at_msec = now + AETHER_TIME_STOP_COOLDOWN_MSEC
	Engine.time_scale = AETHER_TIME_STOP_SCALE

	get_tree().create_timer(AETHER_TIME_STOP_DURATION, true, false, true).timeout.connect(_end_aether_time_stop)

func _end_aether_time_stop() -> void :

	if not _aether_time_stopped:
		return
	_aether_time_stopped = false
	Engine.time_scale = 1.0

func set_symbol_level(symbol: TransformationCircle.Symbol, level: int) -> void :
	_symbol_levels[symbol] = max(1, level)

func get_free_inventory_space_ratio() -> float:
	var slots = inventory.slots
	if slots.is_empty():
		return 0.0
	var occupied: = 0
	for slot in slots:
		if slot.is_occupied:
			occupied += 1
	return float(slots.size() - occupied) / slots.size()

func get_attack_damage_multiplier() -> float:


	var bonus: = 0.0
	if last_drawn_symbol == TransformationCircle.Symbol.VERDIGRIS:
		bonus += _orb_damage_upgrades * VERDIGRIS_DAMAGE_PER_ORB

	if last_drawn_symbol == TransformationCircle.Symbol.SULFUR and get_symbol_level(TransformationCircle.Symbol.SULFUR) >= SULFUR_DAMAGE_UPGRADE_LEVEL and _sanity > G.SANITY_MILD_MADNESS_THRESHOLD:
		bonus += SULFUR_DAMAGE_BONUS
	if last_drawn_symbol == TransformationCircle.Symbol.LUNA and weapon and weapon.is_suppressed():
		bonus += LUNA_SUPPRESSED_DAMAGE_BONUS

	if last_drawn_symbol == TransformationCircle.Symbol.SALT and weapon and weapon.is_melee:
		bonus += SALT_MELEE_DAMAGE_BONUS
	return 1.0 + bonus




func get_equipment_damage_bonus(is_weak_point: bool, is_head: bool, active_weapon) -> float:
	var bonus: = 0.0
	if has_equipment("accessory_cracked_skull_ring"):

		if is_weak_point:
			bonus += 0.15
	if has_equipment("accessory_ruby_amulet") and get_health() <= 25:
		bonus += 0.25

	if !is_detected() and has_equipment("accessory_snake_ring"):
		bonus += 0.15
	if active_weapon != null:
		if active_weapon.is_melee:
			if has_equipment("accessory_ring_of_thorns"):
				bonus += 0.2
			if is_head and has_equipment("head_butcher_mask"):
				bonus += 0.15
		elif active_weapon.is_sighted() and has_equipment("head_noise_control_headset"):
			bonus += 0.1
	return bonus



func get_equipment_damage_penalty(is_weak_point: bool) -> float:
	if has_equipment("accessory_cracked_skull_ring") and not is_weak_point:
		return 0.5
	return 1.0


func get_airborne_damage_multiplier() -> float:
	if _is_airborne and has_equipment("accessory_dark_feather_ring"):
		return 1.15
	return 1.0

func get_attack_range_multiplier() -> float:
	var bonus: = 0.0
	if last_drawn_symbol == TransformationCircle.Symbol.LUNA and weapon and weapon.is_suppressed():
		bonus += LUNA_SUPPRESSED_RANGE_BONUS
	return 1.0 + bonus



func get_throwable_impact_multiplier() -> float:
	if last_drawn_symbol == TransformationCircle.Symbol.SALT:
		return SALT_THROWABLE_IMPACT_MULTIPLIER
	return 1.0





func get_melee_weak_point_multiplier() -> float:
	if last_drawn_symbol != TransformationCircle.Symbol.SALT or get_symbol_level(TransformationCircle.Symbol.SALT) < SALT_CRITICAL_UPGRADE_LEVEL:
		return 1.0
	var attack_multiplier: = get_attack_damage_multiplier()
	return (attack_multiplier + SALT_WEAK_POINT_MELEE_DAMAGE_BONUS) / attack_multiplier

func grant_melee_lifesteal(damage: float, is_critical: bool = false) -> void :
	if last_drawn_symbol == TransformationCircle.Symbol.SALT:
		var lifesteal: = damage * SALT_LIFESTEAL_RATIO
		if is_critical and get_symbol_level(TransformationCircle.Symbol.SALT) >= SALT_CRITICAL_UPGRADE_LEVEL:
			lifesteal *= SALT_LIFESTEAL_CRITICAL_MULTIPLIER
		heal(lifesteal)

func alive() -> bool:
	return !_dead

func has_item_anywhere(unique_name: String) -> bool:
	if has_item(unique_name):
		return true
	for storage in storage_inventory_pages:
		if not storage:
			continue
		for item_data in storage.item_datas.values():
			if item_data.unique_name == unique_name:
				return true
	return false

func has_item(unique_name: String) -> bool:
	if not is_instance_valid(inventory):
		return false
	return inventory.has_item(unique_name)

func get_item_count(unique_name: String) -> int:
	return inventory.get_item_count(unique_name)

func has_any_throwable() -> bool:
	return inventory_data.get_throwable_items_list().size() > 0

func has_any_weapon():
	return has_item("weapon_g17")\
	or has_item("weapon_smg")\
	or has_item("weapon_lar")\
	or has_item("weapon_sniper_rifle")\
	or has_item("weapon_pump_shotgun")\
	or has_item("weapon_hunting_shotgun")\
	or has_item("weapon_deagle")\
	or has_item("weapon_revolver")\
	or has_item("weapon_knife")\
	or has_item("weapon_fireaxe")\
	or has_item("weapon_metal_pipe")\
	or has_item("weapon_mallet")

func remove_item(unique_name: String) -> void :
	inventory.subtract_any_item_data(unique_name)

func remove_items(unique_name: String, count: int) -> void :
	inventory.subtract_any_item_data(unique_name, true, count)

func add_note(note_data: NoteData) -> void :
	for note_name in notes:
		if note_name == note_data.name:
			return
	notes[note_data.name] = note_data
	has_new_notes = true

func clear_new_notes() -> void :
	has_new_notes = false

func get_note(note_name: String) -> NoteData:
	return notes[note_name]




func get_current_scene_map() -> NoteData:
	var override: = get_map_override_area()
	var scene_basename: = override.map_of_scene if override else Util.get_simple_filename_from_res_path(Util.World().scene_file_path)
	for note_data in notes.values():
		if scene_basename in note_data.map_of_scenes:
			return note_data
	return null


func get_map_override_area() -> MapOverrideArea:
	for area in get_tree().get_nodes_in_group("MapOverrideArea"):
		if area.overlaps_body(self):
			return area
	return null



func _toggle_scene_map() -> void :
	if in_inspection():
		uninspect()
		Util.play_sound(hud.sound_ui_deny)
		return
	if _frozen or _paralysis_duration > 0 or _reading_messages or in_focus() or Util.World().is_ending:
		return
	if weapon_throwable.visible and weapon_throwable.is_throwing():
		Util.play_sound(hud.sound_ui_deny)
		return
	var map_note: = get_current_scene_map()
	if map_note == null:
		Util.simple_message("MSG_NO_MAP_HERE")
		Util.play_sound(hud.sound_ui_deny)
		return
	inspect(map_note)
	Util.play_sound(hud.sound_ui_generic)

func add_symbol(symbol: TransformationCircle.Symbol) -> void :
	if alchemy_symbols.has(symbol):
		return
	alchemy_symbols[symbol] = true
	var tutorials = get_node_or_null("/root/MPSession/TutorialPresenter")
	if tutorials != null: tutorials.learned_symbol(int(symbol))



	Util.play_sound(sound_symbol_found)
	match symbol:
		TransformationCircle.Symbol.VERDIGRIS: Steamworks.unlock_achievement(Steamworks.ACH.VERDIGRIS)
		TransformationCircle.Symbol.AETHER: Steamworks.unlock_achievement(Steamworks.ACH.AETHER)
		TransformationCircle.Symbol.SULFUR: Steamworks.unlock_achievement(Steamworks.ACH.SULFUR)
		TransformationCircle.Symbol.SALT: Steamworks.unlock_achievement(Steamworks.ACH.SALT)
		TransformationCircle.Symbol.LUNA: Steamworks.unlock_achievement(Steamworks.ACH.LUNA)

func inspect(note_data: NoteData) -> void :
	hud.inspection.set_note_data(note_data)
	hud.inspection.show()
	freeze()
	Cursor.set_mode(Cursor.MODE_VISIBLE)

func uninspect() -> void :
	hud.inspection.hide()
	unfreeze()
	if !_is_inventory_open():
		Cursor.set_mode(Cursor.MODE_CAPTURED)






	_suppress_use_interact_until_release = true

func set_reading_messages(reading: bool) -> void :




	if _reading_messages and not reading and Input.is_action_pressed("jump"):
		_suppress_jump_until_release = true
	_reading_messages = reading

func set_external_velocity(value: Vector3) -> void :
	_external_velocity = value

func add_external_velocity(value: Vector3) -> void :
	_external_velocity += value

var _detected_enemies: Dictionary
var _is_detected_by_dangerous_enemy: bool = false
func add_detected_enemy(npc: NPCBase) -> void :
	if Util.is_valid(npc):
		_detected_enemies[npc.get_instance_id()] = npc
		if _is_detected_by_dangerous_enemy:
			return
		if npc.is_extremely_dangerous:
			_is_detected_by_dangerous_enemy = true

func remove_detected_enemy(npc: NPCBase) -> void :
	if Util.is_valid(npc):
		_detected_enemies.erase(npc.get_instance_id())

		if _is_detected_by_dangerous_enemy and npc.is_extremely_dangerous:
			_is_detected_by_dangerous_enemy = false
			for id in _detected_enemies.keys():
				if Util.is_valid(_detected_enemies[id]) and _detected_enemies[id].is_extremely_dangerous:
					_is_detected_by_dangerous_enemy = true
					return

func get_detected_enemies_count() -> int:

	for id in _detected_enemies.keys():
		if !Util.is_valid(_detected_enemies[id]):
			_detected_enemies.erase(id)
	return _detected_enemies.keys().size()

func get_heartbeat_enemies_count() -> int:
	var count: = 0
	for id in _detected_enemies.keys():
		if Util.is_valid(_detected_enemies[id]) and not _detected_enemies[id].suppresses_heartbeat:
			count += 1
	return count

func is_detected_by_dangerous_enemy() -> bool:
	return _is_detected_by_dangerous_enemy

func is_detected():
	return _detected_enemies.keys().size() > 0

func add_trauma(trauma_amount: float) -> void :
	_trauma = clamp(_trauma + trauma_amount, 0.1, 1.0)

func add_trauma_ambient(trauma_amount: float) -> void :
	if _trauma < 0.4:
		add_trauma(trauma_amount)

func set_trauma(trauma_amount: float) -> void :
	_trauma = clamp(trauma_amount, 0.0, 1.0)

func get_shake_intensity() -> float:
	return _trauma * _trauma

func _is_surface_too_steep(normal: Vector3) -> bool:
	return normal.angle_to(Vector3.UP) > self.floor_max_angle

func _run_body_test_motion(from: Transform3D, motion: Vector3, result = null) -> bool:
	if not result:
		result = PhysicsTestMotionResult3D.new()
	var params: = PhysicsTestMotionParameters3D.new()
	params.from = from
	params.motion = motion
	return PhysicsServer3D.body_test_motion(self.get_rid(), params, result)

func _handle_step_up(delta: float) -> bool:
	if not is_on_floor() and not _snapped_to_stairs_last_frame:
		return false




	var h_vel: = velocity * Vector3(1, 0, 1)
	var is_pressing: bool = direction is Vector3 and direction.length_squared() > 0.0
	var probe: Vector3
	if h_vel.length() > 0.001:
		var probe_length: = h_vel.length() * delta
		if is_pressing:
			probe_length = maxf(probe_length, MAX_STEP_HEIGHT / 3.0)
		probe = h_vel.normalized() * probe_length
	elif is_pressing:
		probe = direction * (MAX_STEP_HEIGHT / 3.0)
	else:
		return false



	var raised: = global_transform.translated(probe + Vector3(0, MAX_STEP_HEIGHT * 1.1, 0))
	var floor_hit: = KinematicCollision3D.new()
	var hit_static: = test_move(raised, Vector3(0, - MAX_STEP_HEIGHT * 1.1, 0), floor_hit)\
	and (floor_hit.get_collider() is StaticBody3D or floor_hit.get_collider() is CSGShape3D)
	if not hit_static:
		return false



	var step_height: = (raised.origin + floor_hit.get_travel() - global_position).y
	if step_height > MAX_STEP_HEIGHT or step_height <= 0.01:
		return false
	if (floor_hit.get_position() - global_position).y > MAX_STEP_HEIGHT:
		return false




	stairs_ahead_raycast.global_position = floor_hit.get_position() + Vector3(0, MAX_STEP_HEIGHT, 0) + probe.normalized() * 0.1
	stairs_ahead_raycast.force_raycast_update()
	if not stairs_ahead_raycast.is_colliding():
		return false
	if stairs_ahead_raycast.get_collision_normal().angle_to(Vector3.UP) >= deg_to_rad(5):
		return false





	var tread_y: = (raised.origin + floor_hit.get_travel()).y
	var xz_motion: = velocity * Vector3(1, 0, 1) * delta
	var tread_transform: = global_transform
	tread_transform.origin.y = tread_y + 0.05
	var wall_col: = KinematicCollision3D.new()
	if test_move(tread_transform, xz_motion, wall_col):
		xz_motion = xz_motion.slide(wall_col.get_normal())
		xz_motion.y = 0.0
	global_position += xz_motion
	global_position.y = tread_y
	apply_floor_snap()
	_snapped_to_stairs_last_frame = true
	return true

func _handle_step_down() -> void :
	stairs_below_raycast.force_raycast_update()
	var floor_below: = stairs_below_raycast.is_colliding()\
	and not _is_surface_too_steep(stairs_below_raycast.get_collision_normal())
	var was_grounded_last_frame: = Engine.get_physics_frames() == _last_frame_was_on_floor
	var should_snap: = not is_on_floor()\
	and velocity.y <= 0\
	and (was_grounded_last_frame or _snapped_to_stairs_last_frame)\
	and floor_below

	if not should_snap:
		_snapped_to_stairs_last_frame = false
		return

	var floor_hit: = KinematicCollision3D.new()
	if test_move(global_transform, Vector3(0, - MAX_STEP_HEIGHT, 0), floor_hit):
		position.y += floor_hit.get_travel().y
		apply_floor_snap()
		_snapped_to_stairs_last_frame = true
	else:
		_snapped_to_stairs_last_frame = false

func set_spotted_mushroom():
	_spotted_mushroom_wear_off_timer = MUSHROOM_WEAROFF_INTERVAL
	if has_equipment("accessory_amber_amulet"):
		_spotted_mushroom_wear_off_timer *= 1.25
	set_status_effect(G.StatusEffect.MUSHROOM_SPOTTED, true)

func set_infused_gauze_regen(heal_multiplier: float = 1.0):
	var duration = INFUSED_GAUZE_REGEN_DURATION
	if has_equipment("head_birch_crown"):
		duration *= 1.15
	_infused_gauze_regen_timer = duration
	_infused_gauze_regen_cooldown = 0.0
	_infused_gauze_regen_tick = heal_multiplier

func set_sedative():
	_psychosis_level = 0
	_psychosis_apply_timer = 5.0
	hud.set_status_effect(G.StatusEffect.PSYCHOSIS, false)

func set_stimulant():
	_stimulant_wear_off_timer = STIMULANT_WEAROFF_INTERVAL
	if has_equipment("accessory_amber_amulet"):
		_stimulant_wear_off_timer *= 1.25
	set_status_effect(G.StatusEffect.SHOT_STIMULANT, true)

func set_nootropics():
	_nootropics_wear_off_timer = NOOTROPICS_WEAROFF_INTERVAL
	if has_equipment("accessory_amber_amulet"):
		_nootropics_wear_off_timer *= 1.25
	set_status_effect(G.StatusEffect.SHOT_NOOTROPICS)






func cure_status_effect(ailment: G.StatusEffect) -> void :
	set_status_effect(ailment, false)
	var duration: float = CURE_IMMUNITY_DURATION
	if last_drawn_symbol == TransformationCircle.Symbol.VERDIGRIS:
		duration += VERDIGRIS_CURE_IMMUNITY_BONUS
	grant_ailment_immunity(ailment, duration)




func clear_all_ailments() -> void :
	for ailment in TransformationCircle.SALT_AILMENTS + TransformationCircle.SULFUR_AILMENTS:
		if has_status_effect(ailment):
			set_status_effect(ailment, false)
		grant_ailment_immunity(ailment, CURE_IMMUNITY_DURATION)


func grant_ailment_immunity(ailment: G.StatusEffect, duration: float) -> void :
	_ailment_immunity[ailment] = max(_ailment_immunity.get(ailment, 0.0), duration)


func set_status_effect(ailment: G.StatusEffect, enable: bool = true, duration: float = -1.0):
	if Util.FL_GODMODE and enable:
		return
	if ailment == G.StatusEffect.NONE:
		return
	if _pma and ailment == G.StatusEffect.PSYCHOSIS:
		return
	if enable:
		var should_set_status_effect: = on_set_status_effect(ailment)
		if _ailment_immunity.get(ailment, 0.0) > 0:
			return
		if not should_set_status_effect:
			return



	match ailment:
		G.StatusEffect.BLEEDING:
			if enable and Util.Player().has_equipment("body_medical_gown"):
				Util.timer(self, 0.5, 
					func():
						if has_status_effect(G.StatusEffect.BLEEDING):
							inventory.use_item("gauze")
				)
			_is_bleeding = enable

			var bleed_reduction: = 0.0
			if has_equipment("head_beanie"):
				bleed_reduction += 0.1
			if has_equipment("accessory_sapphire_amulet"):
				bleed_reduction += 0.2
			_bleeding_wear_off_timer = BLEED_WEAROFF_INTERVAL * (1.0 - bleed_reduction)
		G.StatusEffect.POISONED:
			if enable and Util.Player().has_equipment("body_medical_gown"):
				Util.timer(self, 0.5, 
					func():
						if has_status_effect(G.StatusEffect.POISONED):
							inventory.use_item("antibiotics")
				)
			_is_poisoned = enable
			_poison_wear_off_timer = POISON_WEAROFF_INTERVAL
			if has_equipment("accessory_sapphire_amulet"):
				_poison_wear_off_timer *= 0.8
		G.StatusEffect.ASPHYXIATION:
			_is_aphyxiated = enable
		G.StatusEffect.PARALYSIS:
			_is_paralyzed = enable
			if enable:
				_paralysis_duration = duration if duration > 0 else PARALYSIS_DURATION
				if has_equipment("accessory_sapphire_amulet"):
					_paralysis_duration *= 0.8
		G.StatusEffect.MUTILATED:
			_is_mutilated = enable
			if _is_mutilated:
				MAX_HEALTH = get_base_max_health() * 0.75
				set_health(get_health())
			else:
				MAX_HEALTH = get_base_max_health()
				set_health(get_health())
		G.StatusEffect.DYSPNEA:
			if enable and Util.Player().has_equipment("body_medical_gown"):
				Util.timer(self, 0.5, 
					func():
						if has_status_effect(G.StatusEffect.DYSPNEA):
							inventory.use_item("inhaler")
				)
			_is_in_dyspnea = enable
			if _is_in_dyspnea:
				MAX_STAMINA = get_base_max_stamina() * 0.75
				set_stamina(get_stamina())
			else:
				MAX_STAMINA = get_base_max_stamina()
				set_stamina(get_stamina())
		G.StatusEffect.NAUSEA:
			if enable and Util.Player().has_equipment("body_medical_gown"):
				Util.timer(self, 0.5, 
					func():
						if has_status_effect(G.StatusEffect.NAUSEA):
							inventory.use_item("antiemetics")
				)
			_is_in_nausea = enable
			_nausea_wearoff_countdown = 30.0
			if has_equipment("accessory_sapphire_amulet"):
				_nausea_wearoff_countdown *= 0.8
		G.StatusEffect.BURNING:
			if enable and Util.Player().has_equipment("body_medical_gown"):
				Util.timer(self, 0.5, 
					func():
						if has_status_effect(G.StatusEffect.BURNING):
							inventory.use_item("cooling_gel")
				)
			_is_burning = enable
			_burning_wear_off_timer = BURNING_WEAROFF_INTERVAL
			if has_equipment("accessory_sapphire_amulet"):
				_burning_wear_off_timer *= 0.8
		G.StatusEffect.PSYCHOSIS:
			if enable:
				if _psychosis_apply_timer > 0:
					return
				if has_equipment("accessory_amethyst_amulet") and randf() < 0.4:
					return
				_psychosis_apply_timer = PSYCHOSIS_APPLY_COOLDOWN
				_psychosis_level = min(_psychosis_level + 1, PSYCHOSIS_MAX_LEVEL)
				_psychosis_wearoff_timer = PSYCHOSIS_WEAROFF_INTERVAL
				if _psychosis_level == PSYCHOSIS_MAX_LEVEL:

					die()
			else:
				_psychosis_level = 0
		G.StatusEffect.DEPRESSION:
			_is_depressed = enable
			if enable:
				hud.whiteout_status_bars()
			else:
				hud.clear_status_bars_whiteout()
		G.StatusEffect.SHOT_STIMULANT:
			_is_affected_by_stimulant_shot = enable
		G.StatusEffect.SHOT_NOOTROPICS:
			_is_affected_by_nootropics_shot = enable
		G.StatusEffect.MUSHROOM_SPOTTED:
			_is_affected_by_spotted_mushroom = enable
		_:
			pass
	hud.set_status_effect(ailment, enable)

func force_add_psychosis():
	if _psychosis_apply_timer > 0:
		return
	if has_equipment("accessory_amethyst_amulet") and randf() < 0.4:
		return
	_psychosis_level = min(_psychosis_level + 1, PSYCHOSIS_MAX_LEVEL)
	if _psychosis_level == PSYCHOSIS_MAX_LEVEL:

		die()
	hud.set_status_effect(G.StatusEffect.PSYCHOSIS, true)




func _on_body_entered_noisearea(body: Node3D):
	if body is NPCBase and body.has_los_to_player_for_noise():
		body.chase_from_noise()

func _passive_noisearea_body_check():
	for body in noise_area.get_overlapping_bodies():
		if body is NPCBase and body.has_los_to_player_for_noise():
			body.chase_from_noise()

func _set_noise_radius(radius: float):
	noise_area_collider.shape.radius = radius

func is_afflicted_by_nausea():
	return _is_in_nausea

func is_afflicted_by_mutilated():
	return _is_mutilated

func is_afflicted_by_dyspnea():
	return _is_in_dyspnea

func is_sprinting():
	return _is_sprinting

func set_extra_bool_keyval(key: String, val: bool):
	_external_velocity[key] = val


func is_in_day_scene() -> bool:
	return Util.is_in_day_scene()

func set_interacting_with_transformation_circle(transformation_cirlce: TransformationCircle) -> void :
	_interacting_transformation_circle = transformation_cirlce
	_selection_revision = transformation_cirlce._circle_revision
	Util.HUD().display_symbol_selections()

func end_interacting_with_transformation_circle(selected_symbol: TransformationCircle.Symbol) -> void :
	var circle := _interacting_transformation_circle
	var revision := _selection_revision
	_interacting_transformation_circle = null
	_selection_revision = -1
	set_reading_messages(false)
	if selected_symbol == TransformationCircle.Symbol.NONE or not is_instance_valid(circle):
		return
	if circle.is_inside_tree() and alchemy_symbols.has(selected_symbol):
		circle.finish_selection(selected_symbol, revision)

func enable_utility(enable: bool, silent: bool = false) -> void :
	var utility: = equipment_slots_item_data[3]
	if not utility:
		return
	if enable:
		is_utility_on = true
		match utility.unique_name:
			"utility_flashlight":
				flashlight.show()
				if !silent:
					sound_flashlight.play()
			"utility_gas_lamp":
				utility_gas_lamp.show()
			"utility_led_lamp":
				utility_led_lamp.show()
			"utility_compact_flashlight":
				if !silent:
					sound_flashlight.play()
				utility_compact_flashlight.show()
			"utility_wide_beam_flashlight":
				if !silent:
					sound_flashlight.play()
				utility_wide_beam_flashlight.show()
	else:
		is_utility_on = false
		match utility.unique_name:
			"utility_flashlight":
				flashlight.hide()
				if !silent:
					sound_flashlight.play()
			"utility_gas_lamp":
				utility_gas_lamp.hide()
			"utility_led_lamp":
				utility_led_lamp.hide()
			"utility_compact_flashlight":
				if !silent:
					sound_flashlight.play()
				utility_compact_flashlight.hide()
			"utility_wide_beam_flashlight":
				if !silent:
					sound_flashlight.play()
				utility_wide_beam_flashlight.hide()

const CROUCH_FOOTSTEP_DB: float = -4.5
const STANDING_EYE_HEIGHT: float = 1.955


func play_footstep(ground_type: int = -1, dampen: bool = true):
	if ground_type == -1:
		ground_type = _ground_type
	var player: AudioStreamPlayer3D = sound_footstep.get(ground_type, sound_footstep[G.GroundType.GENERIC])

	if !player.has_meta("base_volume_db"):
		player.set_meta("base_volume_db", player.volume_db)


	player.volume_db = player.get_meta("base_volume_db")
	if dampen:
		var eye_distance_db: float = linear_to_db(maxf(eye.position.y, 0.1) / STANDING_EYE_HEIGHT)
		player.volume_db += eye_distance_db + (CROUCH_FOOTSTEP_DB if _is_crouched else 0.0)
	player.play()

func refresh_inventory():
	inventory.refresh()

func is_poisoned():
	return _is_poisoned


func has_status_effect(ailment: G.StatusEffect) -> bool:
	match ailment:
		G.StatusEffect.BLEEDING:
			return _is_bleeding
		G.StatusEffect.POISONED:
			return _is_poisoned
		G.StatusEffect.ASPHYXIATION:
			return _is_aphyxiated
		G.StatusEffect.PARALYSIS:
			return _is_paralyzed
		G.StatusEffect.MUTILATED:
			return _is_mutilated
		G.StatusEffect.DYSPNEA:
			return _is_in_dyspnea
		G.StatusEffect.NAUSEA:
			return _is_in_nausea
		G.StatusEffect.BURNING:
			return _is_burning
		G.StatusEffect.PSYCHOSIS:
			return _psychosis_level > 0
		G.StatusEffect.DEPRESSION:
			return _is_depressed
	return false

func noclip() -> bool:
	Util.FL_NOCLIP = !Util.FL_NOCLIP
	_airborne_velocity_y = 0
	_peak_fall_velocity_y = 0.0
	velocity = Vector3()
	return Util.FL_NOCLIP

func hide_basic_gui() -> void :
	_hide_basic_gui = true
	hud.hide_basic_gui()

func show_basic_gui() -> void :
	_hide_basic_gui = false
	hud.show_basic_gui()

func give_item_data(_item_data: InventoryItemData):
	var item_data = _item_data.duplicate()
	var picked_up = inventory_data.pick_up_item_data(item_data)
	if picked_up:
		var color_code: = ""
		match item_data.item_category:
			G.ItemCategory.EQUIPMENT, G.ItemCategory.WEAPON, G.ItemCategory.THROWABLE:
				color_code = G.COLOR_ITEM_EQUIPMENT
				if Util.Player().weapon == Util.Player().weapon_throwable:
					Util.Player().weapon.reset(false)
			G.ItemCategory.KEY_ITEM, G.ItemCategory.KEY_ITEM_KEYCHAIN:
				color_code = G.COLOR_ITEM_KEY_ITEM
			_:
				color_code = G.COLOR_ITEM_OTHER

		var _display_name: String = item_data.get_display_name()
		Util.simple_message(tr("PICKUP_MSG") % ("[color=%s]%s[/color]" % [color_code, _display_name]))
		match item_data.unique_name:
			"unsettling_seed": Steamworks.unlock_achievement(Steamworks.ACH.UNSETTLING_SEED)
			"record_disc": Steamworks.unlock_achievement(Steamworks.ACH.RECORD_DISC)
			"flower_brooch": Steamworks.unlock_achievement(Steamworks.ACH.LILAC_HAIRPIN)
			"effigy_limbs": Steamworks.unlock_achievement(Steamworks.ACH.LIMBS_EFFIGY)
			"effigy_toy": Steamworks.unlock_achievement(Steamworks.ACH.TOY_EFFIGY)
			"effigy_embryo": Steamworks.unlock_achievement(Steamworks.ACH.EMBRYO_EFFIGY)
			"helix_key": Steamworks.unlock_achievement(Steamworks.ACH.HELIX_KEY)
			"laptop_charger": Steamworks.unlock_achievement(Steamworks.ACH.LAPTOP_CHARGER)
			"elixir_green": Steamworks.unlock_achievement(Steamworks.ACH.GREEN_ELIXIR)
			"elixir_red": Steamworks.unlock_achievement(Steamworks.ACH.RED_ELIXIR)
			"homunculus1", "homunculus2", "homunculus3": _check_all_homunculi_found()
	else:
		hud.set_simple_message_with_pickup_preview("Inventory cannot fit item.", item_data)
	return picked_up

func _check_all_homunculi_found() -> void :
	if has_item_anywhere("homunculus1") and has_item_anywhere("homunculus2") and has_item_anywhere("homunculus3"):

		Util.timer(self, 2, func(): Util.simple_message(L10n.tr_prop("prop_homunculi_all_found")))

func give_item(item: String) -> bool:
	var item_data = Items.item_table[item]
	return give_item_data(item_data)

func emit(input: String):
	match input:
		"lowsan":
			set_sanity(get_sanity() - 70)







func take_attunement_explanation(symbol: TransformationCircle.Symbol) -> String:
	if _attunement_effects_explained.has(symbol):
		return ""





	if inventory.get_attunement_effect_line(symbol) == L10n.tr_msg("tc_attunement_no_effect"):
		return ""
	_attunement_effects_explained[symbol] = true
	return inventory.get_attunement_effect_text(symbol)



func has_attuned_cloak(symbol: TransformationCircle.Symbol) -> bool:
	return last_drawn_symbol == symbol and has_equipment("body_crimson_cloak")

func has_equipment(equipment_filename):
	if !Items.item_table.has(equipment_filename):
		return
	var equipment = Items.item_table[equipment_filename]
	for player_equipment in equipment_slots_item_data:
		if player_equipment == null:
			continue
		if equipment.name == player_equipment.name and equipment.body_part == player_equipment.body_part:
			return true

		if player_equipment.attached_accessory == equipment_filename:
			return true
	return false

func on_damage_taken(damage: float, damage_type) -> float:
	var param = {"multiplier": 1.0, "resistance": 0}
	for equip in equipment_slots_item_data:
		if equip:
			equip.on_damage_taken(damage, damage_type, param)
	if last_drawn_symbol == TransformationCircle.Symbol.SULFUR and _sanity > G.SANITY_MILD_MADNESS_THRESHOLD:


		param["symbol_resistance"] = SULFUR_DAMAGE_RESISTANCE


	param["multiplier"] *= G.GLOBAL_DAMAGE_TAKEN_MULT
	if _is_depressed:
		param["multiplier"] *= 1.15
	if Util.is_hard_or_harder():
		if _sanity <= G.SANITY_FULL_MADNESS_THRESHOLD:
			param["multiplier"] *= 1.15
		elif _sanity <= G.SANITY_MODERATE_MADNESS_THRESHOLD:
			param["multiplier"] *= 1.1
		elif _sanity <= G.SANITY_MILD_MADNESS_THRESHOLD:
			param["multiplier"] *= 1.05
	var final_damage: float = damage * param["multiplier"] * max(0, (1 - param["resistance"])) * (1 - param.get("symbol_resistance", 0.0))
	return final_damage

func on_set_status_effect(ailment) -> bool:
	var should_set: bool = true
	for equip in equipment_slots_item_data:
		if equip:
			should_set = equip.on_set_status_effect(ailment)
			if not should_set:
				return false
	return true

enum CrosshairDisplay{
	NONE = 0, 
	DEFAULT = 1, 
	INTERACT = 2, 
	INTERACT_LOOK = 3, 
	INTERACT_TALK = 4, 
	AIM = 3, 
}

func set_crosshair(crosshair_display: CrosshairDisplay):
	match crosshair_display:
		CrosshairDisplay.NONE:
			crosshair_default.hide()
			crosshair_interact.hide()
			crosshair_interact_talk.hide()
			crosshair_interact_look.hide()
			crosshair_round.hide()
			crosshair_standard.hide()
		CrosshairDisplay.DEFAULT:
			crosshair_interact.hide()
			crosshair_interact_talk.hide()
			crosshair_interact_look.hide()
			if weapon != null and !(weapon.is_melee):
				if weapon == weapon_m3_super_90 or weapon == weapon_hunting_sg:
					crosshair_default.hide()
					crosshair_round.show()
					crosshair_standard.hide()
				else:
					crosshair_default.hide()
					crosshair_round.hide()
					crosshair_standard.show()
			else:
				crosshair_default.show()
				crosshair_round.hide()
				crosshair_standard.hide()

		CrosshairDisplay.INTERACT:
			crosshair_default.hide()
			crosshair_interact.show()
			crosshair_interact_talk.hide()
			crosshair_interact_look.hide()
			crosshair_round.hide()
			crosshair_standard.hide()
		CrosshairDisplay.INTERACT_TALK:
			crosshair_default.hide()
			crosshair_interact.hide()
			crosshair_interact_talk.show()
			crosshair_interact_look.hide()
			crosshair_round.hide()
			crosshair_standard.hide()
		CrosshairDisplay.INTERACT_LOOK:
			crosshair_default.hide()
			crosshair_interact.hide()
			crosshair_interact_talk.hide()
			crosshair_interact_look.show()
			crosshair_round.hide()
			crosshair_standard.hide()

func set_crosshair_dynamic_offset(velocity: Vector3):
	if crosshair_round.visible:
		var v = velocity.length()








func get_weapon_clip_size(unique_name: String):
	var wpn_of_choice = get_weapon(unique_name)
	if !wpn_of_choice.is_melee:
		return wpn_of_choice.clip1()
	return 0

func _get_loaded_ammo_type(item: InventoryItemDataWeapon, wpn: Weapon) -> int:
	return item.loaded_ammo_type if item.loaded_ammo_type >= 0 else wpn.ammo_type


func can_swap_weapon_ammo(item: InventoryItemDataWeapon, new_ammo_type: int) -> bool:
	if new_ammo_type < 0:
		return false
	var wpn: Weapon = get_weapon(item.unique_name)
	if not wpn or not wpn.can_load_ammo_type(new_ammo_type):
		return false
	return _get_loaded_ammo_type(item, wpn) != new_ammo_type




func swap_weapon_ammo(item: InventoryItemDataWeapon, new_ammo_type: int) -> String:
	if not can_swap_weapon_ammo(item, new_ammo_type):
		return ""
	var wpn: Weapon = get_weapon(item.unique_name)
	var rounds: int = item.clip_size
	if rounds > 0:
		var refund_name: String = G.get_ammo_item_name(_get_loaded_ammo_type(item, wpn))
		if Items.item_table.has(refund_name):
			var refund: InventoryItemData = Items.item_table[refund_name].duplicate()
			refund.quantity = rounds
			if not inventory_data.can_pick_up_item_data(refund):
				return "AMMO_SWAP_NO_SPACE"
			inventory_data.pick_up_item_data(refund)
	item.loaded_ammo_type = -1 if new_ammo_type == wpn.ammo_type else new_ammo_type
	item.clip_size = 0
	if wpn._item_data == item:
		wpn.cancel_reload()
		wpn.set_clip1(0)
	update_ammo()
	if weapon == wpn:
		_redraw_weapon()
	return ""


var _is_redrawing_weapon: bool = false
func _use_pocket_item() -> void :
	if _dead or _pocket_use_cooldown_timer > 0 or animation.is_playing() or hand_animating or _pocket_holding or _pocket_pending_item != "":
		return
	var coat: InventoryItemDataEquipment = equipment_slots_item_data[InventoryItemDataEquipment.EquipmentBodyPart.BODY - 1]
	if coat == null or not coat.has_pocket_item() or not Items.item_table.has(coat.pocket_item):
		Util.simple_message(L10n.tr_msg("PARAMEDIC_COAT_POCKET_EMPTY"))
		return
	var item_name: String = coat.pocket_item
	var count_before: int = _count_in_bag(item_name)
	if count_before <= 0:
		Util.simple_message(tr("PARAMEDIC_COAT_POCKET_OUT") % ("[color=%s]%s[/color]" % [G.COLOR_ITEM_OTHER, Items.item_table[item_name].get_display_name()]))
		return
	_pocket_use_cooldown_timer = POCKET_USE_COOLDOWN
	if Util.is_valid(weapon) and weapon_slot > 0:

		_pocket_pending_item = item_name
		_redraw_weapon()
		if _is_redrawing_weapon:
			return
		_pocket_pending_item = ""
	_take_out_and_use_pocket_item(item_name, func(): pass)



func _take_out_and_use_pocket_item(item_name: String, done: Callable) -> void :
	var epoch := _coop_death_epoch
	_pocket_holding = true
	var take_out_time: = 0.2
	var item = Items.item_table.get(item_name)
	if item:
		Util.play_item_pickup_sound(item)
		if item.sound_pickup:
			take_out_time = clampf(item.sound_pickup.get_length(), 0.2, 0.45)
	Util.timer(self, take_out_time,
		func():
			if not action_still_active(epoch): return
			var coat = equipment_slots_item_data[InventoryItemDataEquipment.EquipmentBodyPart.BODY - 1]
			if coat == null or coat.unique_name != "body_paramedic_coat" or coat.pocket_item != item_name or _count_in_bag(item_name) == 0:
				_pocket_holding = false
				done.call()
				return
			var hold: float = _consume_pocket_item(item_name)
			Util.timer(self, hold,
				func():
					if not action_still_active(epoch): return
					_pocket_holding = false
					done.call()
			)
	)




func _consume_pocket_item(item_name: String) -> float:
	var count_before: int = _count_in_bag(item_name)

	inventory._refresh_ingredients_count()
	inventory.use_item(item_name)
	if _count_in_bag(item_name) >= count_before:
		return 0.0
	var item = Items.item_table.get(item_name)
	if item is InventoryItemDataConsumable and item.use_sound:
		return clampf(item.use_sound.get_length(), 0.3, 1.0)
	return 0.3

func _count_in_bag(unique_name: String) -> int:
	var count: = 0
	for uuid in inventory_data.item_datas:
		var item_data: InventoryItemData = inventory_data.item_datas[uuid]
		if item_data.unique_name == unique_name:
			count += item_data.quantity
	return count

func _redraw_weapon() -> void :
	if _pocket_holding:
		return
	if not Util.is_valid(weapon) or animation.is_playing() or weapon_slot <= 0:
		return
	weapon_slot_switch_to = weapon_slot
	_is_redrawing_weapon = true
	weapon.set_player(null)
	weapon.cancel_reload()
	_holster_weapon(weapon)

func get_weapon_attachments(unique_name: String) -> Array[String]:
	var wpn_of_choice = get_weapon(unique_name)
	return wpn_of_choice.attachments

func get_active_weapon():
	return weapon

func is_reading_messages():
	return _reading_messages

func has_equipped_weapon():
	for w in weapon_slots:
		if w != null:
			return true
	return false

func set_attachment(weapon_name: String, attachment_name: String, slot: int):
	get_weapon(weapon_name).set_attachment(attachment_name, slot)

func get_weapon(unique_name: String) -> Weapon:
	var wpn_of_choice: Weapon
	match unique_name:
		"weapon_pump_shotgun":
			wpn_of_choice = weapon_m3_super_90
		"weapon_hunting_shotgun":
			wpn_of_choice = weapon_hunting_sg
		"weapon_smg":
			wpn_of_choice = weapon_smg
		"weapon_g17":
			wpn_of_choice = weapon_glock17
		"weapon_deagle":
			wpn_of_choice = weapon_deagle
		"weapon_sniper_rifle":
			wpn_of_choice = weapon_m40
		"weapon_knife":
			wpn_of_choice = weapon_knife
		"weapon_fireaxe":
			wpn_of_choice = weapon_fireaxe
		"weapon_metal_pipe":
			wpn_of_choice = weapon_pipe
		"weapon_lar":
			wpn_of_choice = weapon_lar
		"weapon_revolver":
			wpn_of_choice = weapon_revolver
		"weapon_mallet":
			wpn_of_choice = weapon_mallet
		"weapon_throwable":
			wpn_of_choice = weapon_throwable
	return wpn_of_choice

func set_cam_current():
	cam.current = true
	$Eyes / AudioListener3D.make_current()

# Return intent is personal state. MPSaves already binds each Player part to
# its canonical campaign identity; never broadcast another player's last spoke.
const COOP_LUNA_RETURN_VERSION := 1
const COOP_LUNA_MAX_ROUTES := 256
var _coop_luna_returns: Dictionary = {}

static func _coop_luna_scene_path_valid(value) -> bool:
	return value is String and value.length() <= 512 and value.begins_with("res://") \
		and (value.ends_with(".tscn") or value.ends_with(".scn")) \
		and not value.contains("\n") and not value.contains("\r") and not value.split("/").has("..")

static func _coop_luna_node_path_valid(value) -> bool:
	if not value is String or value.is_empty() or value.length() > 1024 \
		or value.begins_with("/") or value.contains(":") or value.contains("\n") or value.contains("\r"):
		return false
	for component in value.split("/"):
		if component in ["", ".", ".."]: return false
	return true

static func _coop_luna_read_returns(data) -> Dictionary:
	var out: Dictionary = {}
	if not data is Dictionary or data.get("version") != COOP_LUNA_RETURN_VERSION or not data.get("routes") is Dictionary:
		return out
	var count := 0
	for scene in data.routes:
		if not _coop_luna_scene_path_valid(scene) or not data.routes[scene] is Dictionary: continue
		for hub in data.routes[scene]:
			var source = data.routes[scene][hub]
			if not _coop_luna_node_path_valid(hub) or not _coop_luna_node_path_valid(source) or hub == source: continue
			if count >= COOP_LUNA_MAX_ROUTES: return out
			if not out.has(scene): out[scene] = {}
			out[scene][hub] = source
			count += 1
	return out

func coop_remember_luna_return(source: TransformationCircle, hub: TransformationCircle) -> void:
	var world = Util.World()
	if world == null or not is_instance_valid(source) or not is_instance_valid(hub) \
		or source == hub or not world.is_ancestor_of(source) or not world.is_ancestor_of(hub) \
		or source.luna_target_main != hub:
		return
	var scene: String = world.scene_file_path
	var hub_path := str(world.get_path_to(hub))
	var source_path := str(world.get_path_to(source))
	if not _coop_luna_scene_path_valid(scene) or not _coop_luna_node_path_valid(hub_path) or not _coop_luna_node_path_valid(source_path): return
	if not _coop_luna_returns.has(scene): _coop_luna_returns[scene] = {}
	_coop_luna_returns[scene][hub_path] = source_path
	_coop_luna_returns = _coop_luna_read_returns({"version": COOP_LUNA_RETURN_VERSION, "routes": _coop_luna_returns})

func coop_luna_return_target(hub: TransformationCircle) -> TransformationCircle:
	var world = Util.World()
	if world == null or not is_instance_valid(hub) or not world.is_ancestor_of(hub): return null
	var scene: String = world.scene_file_path
	var hub_path := str(world.get_path_to(hub))
	var source_path: String = str(_coop_luna_returns.get(scene, {}).get(hub_path, ""))
	if not _coop_luna_node_path_valid(source_path): return null
	var source = world.get_node_or_null(NodePath(source_path))
	# Resolve only against this live world and the author's explicit spoke->hub
	# relationship. A path from another map or a stale/replaced node is not proof.
	if source is TransformationCircle and source != hub and world.is_ancestor_of(source) and source.luna_target_main == hub:
		return source
	return null

var stateless = false

func save_vars(node_data):
	var effects = load("res://scripts/coop/player_effect_state.gd")
	if effects.online(self): node_data["coop_personal_effects"] = effects.capture(self)
	node_data["coop_luna_returns"] = {"version": COOP_LUNA_RETURN_VERSION, "routes": _coop_luna_returns.duplicate(true)}

	node_data["_health"] = _health
	node_data["_stamina"] = _stamina
	node_data["_sanity"] = _sanity
	node_data["_is_poisoned"] = _is_poisoned
	node_data["_poison_cooldown"] = _poison_cooldown
	node_data["_poison_wear_off_timer"] = _poison_wear_off_timer
	node_data["_is_bleeding"] = _is_bleeding
	node_data["_bleeding_cooldown"] = _bleeding_cooldown
	node_data["_bleeding_wear_off_timer"] = _bleeding_wear_off_timer
	node_data["_sulfur_cloak_survive_cooldown"] = _sulfur_cloak_survive_cooldown
	node_data["_is_burning"] = _is_burning
	node_data["_burning_cooldown"] = _burning_cooldown
	node_data["_burning_wear_off_timer"] = _burning_wear_off_timer
	node_data["_is_paralyzed"] = _is_paralyzed
	node_data["_paralysis_duration"] = _paralysis_duration
	node_data["_is_in_dyspnea"] = _is_in_dyspnea
	node_data["_is_in_nausea"] = _is_in_nausea
	node_data["_nausea_wearoff_countdown"] = _nausea_wearoff_countdown
	node_data["_is_mutilated"] = _is_mutilated
	node_data["_stimulant_wear_off_timer"] = _stimulant_wear_off_timer
	node_data["_spotted_mushroom_wear_off_timer"] = _spotted_mushroom_wear_off_timer

	node_data["is_utility_on"] = is_utility_on
	node_data["_orb_health_upgrades"] = _orb_health_upgrades
	node_data["_orb_damage_upgrades"] = _orb_damage_upgrades
	node_data["_orb_stamina_upgrades"] = _orb_stamina_upgrades
	node_data["inventory_extra_rows"] = inventory_extra_rows


	node_data["_eye_rot_x"] = eye.rotation.x
	node_data["_eye_rot_y"] = eye.rotation.y
	node_data["_eye_rot_z"] = eye.rotation.z


	node_data["_weapon_slot"] = weapon_slot

	node_data["coop_asked_venue_doorman"] = coop_asked_venue_doorman
	node_data["_has_talked_to_owl"] = _has_talked_to_owl
	node_data["_owl_abnormal_state"] = _owl_abnormal_state
	node_data["_altar_effigy"] = _altar_effigy
	node_data["_heart_lock_unlocked"] = _heart_lock_unlocked
	node_data["_prophecy_vision_shown"] = _prophecy_vision_shown
	node_data["last_drawn_symbol"] = last_drawn_symbol
	node_data["sulfur_shops_opened"] = sulfur_shops_opened
	TransformationCircle.SaltAutosave.save_to(self, node_data)



	node_data["_attunement_effects_explained"] = _attunement_effects_explained.keys()
	var symbol_levels: = {}
	for symbol in _symbol_levels:
		symbol_levels[str(symbol)] = _symbol_levels[symbol]
	node_data["_symbol_levels"] = symbol_levels

func load_vars(node_data):
	# Replacement, never merge: a whole rewind must discard unsaved future anchors.
	_coop_luna_returns = _coop_luna_read_returns(node_data.get("coop_luna_returns", {}))
	if node_data.is_empty():
		return
	last_drawn_symbol = node_data.get("last_drawn_symbol", TransformationCircle.Symbol.NONE)
	sulfur_shops_opened = int(node_data.get("sulfur_shops_opened", 0))
	TransformationCircle.SaltAutosave.load_from(self, node_data)
	_symbol_levels = {}
	for key in node_data.get("_symbol_levels", {}):
		_symbol_levels[int(key) as TransformationCircle.Symbol] = int(node_data["_symbol_levels"][key])
	_attunement_effects_explained = {}
	if node_data.has("_attunement_effects_explained"):

		for symbol in node_data["_attunement_effects_explained"]:
			_attunement_effects_explained[int(symbol) as TransformationCircle.Symbol] = true
	elif last_drawn_symbol != TransformationCircle.Symbol.NONE:



		_attunement_effects_explained[last_drawn_symbol] = true

	set_sanity(node_data.get("_sanity", MAX_SANITY))
	_is_poisoned = node_data.get("_is_poisoned", false)
	_poison_cooldown = node_data.get("_poison_cooldown", POISON_INTERVAL)
	if "_poison_wear_off_timer" in node_data:
		_poison_wear_off_timer = node_data["_poison_wear_off_timer"]
	_is_bleeding = node_data.get("_is_bleeding", false)
	_bleeding_cooldown = node_data.get("_bleeding_cooldown", BLEED_INTERVAL)
	_bleeding_wear_off_timer = node_data.get("_bleeding_wear_off_timer", BLEED_WEAROFF_INTERVAL)
	_sulfur_cloak_survive_cooldown = node_data.get("_sulfur_cloak_survive_cooldown", 0.0)
	_is_burning = node_data.get("_is_burning", false)
	_burning_cooldown = node_data.get("_burning_cooldown", BURNING_INTERVAL)
	_burning_wear_off_timer = node_data.get("_burning_wear_off_timer", BURNING_WEAROFF_INTERVAL)
	_is_mutilated = node_data.get("_is_mutilated") or false
	_is_in_dyspnea = node_data.get("_is_in_dyspnea") or false
	_is_in_nausea = node_data.get("_is_in_nausea") or false
	_nausea_wearoff_countdown = node_data.get("_nausea_wearoff_countdown") or 0
	_is_paralyzed = node_data.get("_is_paralyzed", false)
	_paralysis_duration = node_data.get("_paralysis_duration", 0.0)
	_stimulant_wear_off_timer = node_data.get("_stimulant_wear_off_timer", 0.0)
	_spotted_mushroom_wear_off_timer = node_data.get("_spotted_mushroom_wear_off_timer", 0.0)
	_orb_health_upgrades = node_data.get("_orb_health_upgrades", 0)
	_orb_damage_upgrades = node_data.get("_orb_damage_upgrades", 0)
	_orb_stamina_upgrades = node_data.get("_orb_stamina_upgrades", 0)

	inventory_extra_rows = int(node_data.get("inventory_extra_rows", 0))
	sync_orb_stat_caps()
	set_health(node_data.get("_health", MAX_HEALTH))
	set_stamina(node_data.get("_stamina", MAX_STAMINA))
	_orb_sanity_drain_mult = pow(0.85, _orb_health_upgrades + _orb_damage_upgrades + _orb_stamina_upgrades)
	_update_orb_sigil_description()


	if _is_bleeding and _bleeding_wear_off_timer > 0:
		set_status_effect(G.StatusEffect.BLEEDING, true)
	else:
		set_status_effect(G.StatusEffect.BLEEDING, false)
	if _is_mutilated:
		set_status_effect(G.StatusEffect.MUTILATED, true)
	else:
		set_status_effect(G.StatusEffect.MUTILATED, false)
	if _is_in_dyspnea:
		set_status_effect(G.StatusEffect.DYSPNEA, true)
	else:
		set_status_effect(G.StatusEffect.DYSPNEA, false)
	if _is_poisoned:
		set_status_effect(G.StatusEffect.POISONED, true)
	else:
		set_status_effect(G.StatusEffect.POISONED, false)
	if _is_paralyzed:
		set_status_effect(G.StatusEffect.PARALYSIS, true)
	else:
		set_status_effect(G.StatusEffect.PARALYSIS, false)
	if _is_in_nausea and _nausea_wearoff_countdown > 0:
		set_status_effect(G.StatusEffect.NAUSEA, true)
	else:
		set_status_effect(G.StatusEffect.NAUSEA, false)


	if _is_burning and _burning_wear_off_timer > 0:
		hud.set_status_effect(G.StatusEffect.BURNING, true)
	else:
		set_status_effect(G.StatusEffect.BURNING, false)
	if _stimulant_wear_off_timer > 0:
		set_status_effect(G.StatusEffect.SHOT_STIMULANT, true)
	if _spotted_mushroom_wear_off_timer > 0:
		set_status_effect(G.StatusEffect.MUSHROOM_SPOTTED, true)


	if node_data.has("is_utility_on"):
		is_utility_on = node_data["is_utility_on"]
		if is_utility_on:
			Util.timer(self, 0, func(): enable_utility(true, true))


	eye.rotation.x = node_data.get("_eye_rot_x", eye.rotation.x)
	eye.rotation.y = node_data.get("_eye_rot_y", eye.rotation.y)
	eye.rotation.z = node_data.get("_eye_rot_z", eye.rotation.z)


	var active_weapon_slot = node_data.get("_weapon_slot", 0)
	update_ammo()
	if Util.Player().inventory_data != null:
		for uuid in Util.Player().inventory_data.item_datas:
			var item_data = Util.Player().inventory_data.item_datas[uuid]
			if item_data.equip_slot > 0:
				if item_data is InventoryItemDataWeapon:
					equip_weapon(item_data.equip_slot, item_data, false)
					item_data.reload_attachments()
				elif item_data is InventoryItemDataEquipment:
					equip_equipment(item_data)
	_switch_weapon(active_weapon_slot)

	coop_asked_venue_doorman = node_data.get("coop_asked_venue_doorman", false)
	_has_talked_to_owl = node_data.get("_has_talked_to_owl", false)
	_owl_abnormal_state = node_data.get("_owl_abnormal_state", 0)
	_altar_effigy = node_data.get("_altar_effigy", "")
	_heart_lock_unlocked = node_data.get("_heart_lock_unlocked", false)
	_prophecy_vision_shown = node_data.get("_prophecy_vision_shown", false)
	var effects = load("res://scripts/coop/player_effect_state.gd")
	if effects.online(self): effects.restore(self, node_data.get("coop_personal_effects", {}))
