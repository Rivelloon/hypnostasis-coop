extends Scene

@onready var owlman: OwlMan = $NPCs / owlman
@onready var wall_lamp1: LightDynamic = $ViewportContainer / Viewport / NavigationRegion3D / owl_room / LightsNormal / wall_lamp1
@onready var wall_lamp2: LightDynamic = $ViewportContainer / Viewport / NavigationRegion3D / owl_room / LightsNormal / wall_lamp2
@onready var music: AudioStreamPlayer3D = $AudioStreamPlayer3D
@onready var music_abnormal: AudioStreamPlayer = $MusicAbnormal
@onready var lights_normal: Node3D = $ViewportContainer / Viewport / NavigationRegion3D / owl_room / LightsNormal
@onready var lights_abnormal: Node3D = $ViewportContainer / Viewport / NavigationRegion3D / owl_room / LightsAbnormal
@onready var window_abnormal: MeshInstance3D = $ViewportContainer / Viewport / NavigationRegion3D / owl_room / LightsAbnormal / window
@onready var door: DoorTeleport = $ViewportContainer / Viewport / NavigationRegion3D / Door


@onready var owl_interact: StaticBody3D = $ViewportContainer / Viewport / NavigationRegion3D / owl_room / LightsNormal / StaticBody3D

const WINDOW_BREAK_DELAY: = 10.0
const SOUND_GLASS_BREAK: AudioStream = preload("res://sounds/effects/glass_break1.wav")
const SOUND_OWL_SCREAM: AudioStream = preload("res://sounds/npcs/owlman/scream.wav")
const PARTICLE_GLASS_SHATTER: PackedScene = preload("res://effects/particles/particle_glass_shatter.tscn")

var _coop_phase: Node
var _coop_interact_layers: Dictionary = {}

func _ready() -> void :
	super ()

	var forced: bool = Util.FL_FORCE_OWLMAN
	Util.FL_FORCE_OWLMAN = false
	var forced_abnormal: bool = Util.FL_FORCE_OWL_ABNORMAL
	Util.FL_FORCE_OWL_ABNORMAL = false
	var forced_departed: bool = Util.FL_FORCE_OWL_DEPARTED
	Util.FL_FORCE_OWL_DEPARTED = false

	Util.disable(lights_abnormal)
	owlman.abnormal_interacted.connect(_exit_via_owl)
	var session = get_node_or_null("/root/MPSession")
	if session != null and session.is_online():
		_coop_phase = load("res://scripts/coop/owl_party_phase.gd").new()
		_coop_phase.name = "CoopOwlPhase"
		_coop_phase.setup(self, session, {"present": forced, "abnormal": forced_abnormal, "departed": forced_departed})
		add_child(_coop_phase)
		Util.timer(_coop_phase, 0.1, _coop_phase.begin)
		return
	Util.timer(self, 0.1, func():

		door.is_locked = false

		var not_arrived: bool = not FS.world_state.has("parking_lot1")
		var departed: bool = forced_departed or Util.has_fulfilled_all_prophecies()
		if forced_departed or ( not forced and (not_arrived or departed)):
			Util.disable(owlman)
			Util.disable(owl_interact)
			wall_lamp1.turn_off(true)
			wall_lamp2.turn_off(true)
			music.stop()
			var msg_key: = "owl_room_no_one_here_anymore" if departed else "owl_room_no_one_here"
			Util.timer(self, 0.5, func():
				Util.multiple_messages([L10n.tr_msg(msg_key)])
			)
		else:
			Util.enable(owlman)

			var p = Util.Player()
			if forced_abnormal:
				set_abnormal()
			elif p and p._owl_abnormal_state == 1:
				p._owl_abnormal_state = 2
				set_abnormal()
	)


func set_abnormal() -> void :
	owlman.set_abnormal()
	Util.disable(lights_normal)
	Util.enable(lights_abnormal)
	music.stop()
	music_abnormal.play()

	door.is_locked = true
	if _coop_phase == null:
		Util.timer(self, WINDOW_BREAK_DELAY, _break_window)



func _exit_via_owl() -> void :
	if _coop_phase != null:
		_coop_phase.request_exit()
		return
	_coop_exit_authorized()

func _coop_exit_authorized() -> void:
	door.is_locked = false
	var door_sound: = door.open_sound
	door.open_sound = SOUND_OWL_SCREAM
	door.interact()
	door.open_sound = door_sound


func _break_window() -> void :
	if not window_abnormal.visible:
		return
	var pos: = window_abnormal.global_transform * window_abnormal.get_aabb().get_center()
	var shatter = PARTICLE_GLASS_SHATTER.instantiate()
	add_child(shatter)
	shatter.trigger(pos)
	Util.play_sound(SOUND_GLASS_BREAK, pos, 0.0, 20.0)
	Util.disable(window_abnormal)

func _coop_hold_owl() -> void:
	var abnormal_button = lights_abnormal.get_node("StaticBody3D")
	for node in [door, owl_interact, abnormal_button]:
		_coop_interact_layers[node] = node.collision_layer
		node.collision_layer = 0
	Util.disable(owlman)
	Util.disable(lights_normal)
	Util.disable(lights_abnormal)
	music.stop()
	music_abnormal.stop()
	door.is_locked = true

func _coop_apply_owl(mode: String) -> void:
	if mode == "abnormal":
		Util.enable(owlman)
		set_abnormal()
	else:
		Util.enable(lights_normal)
		Util.disable(lights_abnormal)
		if mode == "normal":
			Util.enable(owlman)
			music.play()
		else:
			Util.disable(owlman)
			Util.disable(owl_interact)
			wall_lamp1.turn_off(true)
			wall_lamp2.turn_off(true)
			music.stop()
			var msg_key := "owl_room_no_one_here_anymore" if mode == "departed" else "owl_room_no_one_here"
			Util.timer(self, 0.5, func(): Util.multiple_messages([L10n.tr_msg(msg_key)]))

func _coop_release_owl(mode: String) -> void:
	for node in _coop_interact_layers:
		if is_instance_valid(node): node.collision_layer = int(_coop_interact_layers[node])
	if mode in ["absent", "departed"]: owl_interact.collision_layer = 0

func _coop_window_broken(effect: bool) -> void:
	if effect: _break_window()
	else: Util.disable(window_abnormal)
