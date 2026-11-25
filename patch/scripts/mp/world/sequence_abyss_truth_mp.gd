extends "res://scripts/sequence/sequence_abyss_truth.gd"
const Coordinator = preload("res://scripts/coop/abyss_truth_sequence.gd")
const MPScripts = preload("res://scripts/mp/session/mp_scripts.gd")
const FIELDS := ["light_group_normal", "light_group_abnormal", "toys", "toy_blood", "abnormal2", "furnitures", "window_normal", "window_abnormal", "window_abnormal2", "wall_normal", "wall_abnormal", "wall_abnormal2", "floor_normal", "floor_abnormal", "ceil_normal", "ceil_abnormal", "abnormal_lights", "wall_rail"]
var coop: Node
var _coop_phase := 0
var _initial: Dictionary = {}
var _light_initial: Dictionary = {}

func _ready() -> void:
	super._ready()
	for key in FIELDS: _remember(get(key))
	for n in furnitures2: _remember(n)
	for n in light_group_normal.get_children():
		_remember(n)
		if n is LightDynamic: _light_initial[n] = n.is_on()
	for n in light_group_abnormal.get_children(): _remember(n)
	var session = load("res://scripts/mp/session/mp_session.gd").current()
	if session == null or not session.is_online() or get_parent().get_parent().get_parent().get_parent().get_parent().scene_file_path != Coordinator.SCENE: return
	coop = Coordinator.install(session)
	for name in ["door8", "DoorApartmentNext", "DoorHospitalNext", "DoorApartmentEntrance3"]:
		MPScripts.swap_script(get_parent().get_node(name), load("res://scripts/mp/world/abyss_truth_door.gd"))
	MPScripts.swap_script(get_parent().get_node("TriggerArea"), load("res://scripts/mp/world/abyss_truth_area.gd"))
	coop.bind_sequence(self)

func _remember(n: Node) -> void:
	if n == null or not n is Node3D: return
	_initial[n] = [n.visible, n.process_mode, n.physics_interpolation_mode, n.is_processing(), n.is_physics_processing(), n.is_processing_input()]

func mp_syncs_itself() -> void: pass

func emit(action: String) -> void:
	if coop == null:
		super.emit(action)
	# All three authored progression emits are now reached from the original
	# door/area intent wrappers. A bare local emit cannot advance shared state.

func apply_phase(phase: int) -> void:
	_coop_phase = clampi(phase, 0, 6)
	_looped_times = maxi(0, _coop_phase - 2)
	for n in _initial:
		if not is_instance_valid(n): continue
		var values: Array = _initial[n]
		n.visible = values[0]
		n.process_mode = values[1]
		n.physics_interpolation_mode = values[2]
		n.set_process(values[3])
		n.set_physics_process(values[4])
		n.set_process_input(values[5])
	for n in _light_initial:
		if is_instance_valid(n): n._is_on = bool(_light_initial[n])
	Util.disable(skip_door)
	door_apartment_next.is_locked = false
	event_enter_door.is_locked = _coop_phase >= 5
	door_apartment_next.destination_door = get_parent().get_node("TeleportCrash")
	if _coop_phase >= 1:
		for n in light_group_normal.get_children():
			if n is LightDynamic: n._is_on = not bool(_light_initial.get(n, true))
			elif n is AudioStreamPlayer3D: n.stop()
			else: n.hide()
		Util.enable(light_group_abnormal)
		for n in light_group_abnormal.get_children(): n.show()
		door_apartment_next.destination_door = door_hospital_entrance
	if _coop_phase >= 2:
		door_apartment_next.destination_door = door_apartment_start
		window_normal.hide()
		window_abnormal.show()
	if _coop_phase >= 3:
		toys.hide()
		toy_blood.hide()
		Util.disable(furnitures)
		Util.enable(abnormal2)
	if _coop_phase >= 4:
		window_abnormal.hide()
		window_abnormal2.show()
		for n in furnitures2: Util.disable(n)
		Util.enable(abnormal_lights)
		Util.disable(abnormal2)
		Util.disable(light_group_abnormal)
		Util.disable(light_group_normal)
		Util.disable(wall_normal)
		Util.enable(wall_abnormal)
	if _coop_phase >= 5:
		window_abnormal.show()
		window_abnormal2.hide()
		Util.disable(abnormal_lights)
		Util.disable(floor_normal)
		Util.disable(wall_abnormal)
		Util.disable(ceil_normal)
		Util.disable(wall_rail)
		Util.enable(floor_abnormal)
		Util.enable(wall_abnormal2)
		Util.enable(ceil_abnormal)
	if _coop_phase >= 6: door_apartment_next.destination_door = door_abyss4_start

func begin_first_loop() -> void:
	toys.hide()
	toy_blood.show()
	door_apartment_next.is_locked = true

func blood_rise() -> void:
	blood_pool_animation.play("blood_rise")
	blood_rise_audio.play()

func finish_blood() -> void:
	blood_pool_animation.play_backwards("blood_rise")
	blood_pool_animation.seek(0)
	blood_pool_animation.stop()

func abort_presentation() -> void:
	blood_rise_audio.stop()
	finish_blood()
	apply_phase(_coop_phase)
	# Recovery blocks further travel; open the immediate doorway so the view
	# and body are not trapped while the host chooses the party checkpoint.
	event_enter_door.is_locked = false
	door_apartment_next.is_locked = false

func original_lightsoff_tail() -> void:
	var e = get_parent().get_node("TriggerArea/EventTeleport/EventEmit").next_event
	# This exact authored tail is EventProperties -> EventVFX. Every participant
	# is already executing the committed step; bypass generic event forwarding
	# so its callback does not replay the same local effect a second time.
	if e != null:
		e.custom_activate()
		if e.next_event != null: e.next_event.custom_activate()

func save_vars(data: Dictionary) -> void:
	data["_looped_times"] = _looped_times
	data["_coop_abyss_truth"] = {"version": 1, "phase": _coop_phase}

func load_vars(data: Dictionary) -> void:
	var state = data.get("_coop_abyss_truth", {})
	_coop_phase = clampi(int(state.get("phase", 0)), 0, 6) if state is Dictionary else 0
	apply_phase.call_deferred(_coop_phase)

