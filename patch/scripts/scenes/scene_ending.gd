extends Scene

var _coop_ending: Node

var sound_headshot: AudioStream = preload("res://sounds/effects/head_destroyed.wav")
var sound_boom: AudioStream = preload("res://sounds/weapons/revolver/ending_fire1.ogg")
var credits: PackedScene = load("res://scenes/credits.scn")
@export var ending1_lookat: Node3D
@export var ending1_hidden: Node3D
@export var ending3_camera_heaven: Camera3D
@export var ending3_camera_reality: Camera3D
@export var ending3_sound_heartbeat: AudioStreamPlayer3D
@export var ending3_sound_death: AudioStreamPlayer

@export var env_ending3_normal: Environment = preload("res://scenes/ending/ending3_normal.tres")
@export var env_ending3_abnormal: Environment = preload("res://scenes/ending/ending3_abnormal.tres")
@export var ending3_extra_cam: Camera3D
@export var ending3_extra_reflection: Control
@export var ending3_dir_light: DirectionalLight3D
@export var lullaby_loop: AudioStreamPlayer
@export var ending3_bg: AudioStreamPlayer
@export var ending3_extra_bg: AudioStreamPlayer

var _follow_cam: bool = false
var _ending_started: bool = false
var _light_anim_active: = false
var _light_anim_time: = 0.0
var _dir_light_base_basis: = Basis()

func _reveal_duration(text: String) -> float:
	return 0.08 * text.length() / (0.5 if L10n.is_cjk_locale() else 1.0)

func _process(delta: float) -> void :
	if _follow_cam and ending1_lookat:
		var cam = Util.Player().cam
		cam.global_transform = cam.global_transform.interpolate_with(ending1_lookat.global_transform, 1.0 - exp(-4.0 * delta))
	if _light_anim_active and ending3_dir_light:
		_light_anim_time += delta
		var rx: = sin(_light_anim_time * 0.71) * 0.035 + sin(_light_anim_time * 0.23) * 0.018
		var ry: = sin(_light_anim_time * 0.41 + 1.3) * 0.04 + sin(_light_anim_time * 0.17) * 0.022
		ending3_dir_light.basis = _dir_light_base_basis * Basis.from_euler(Vector3(rx, ry, 0.0))
func _ready():
	var session = get_node_or_null("/root/MPSession")
	if session != null and session.is_online():
		_coop_ending = load("res://scripts/coop/ending_sequence.gd").install(session)
		_coop_ending.bind_ending(self)

	$GUI / Ending.hide()
	is_ending = true
	super ()


	for path in ["GUI/Ending", "GUI/EndingReflection"]:
		var n: = get_node_or_null(path)
		if n:
			L10n.apply_ui_font(n)
	if ending3_extra_reflection:
		L10n.apply_ui_font(ending3_extra_reflection)
	remove_from_group("Persist")
	for i in G.NUM_WEAPON_SLOTS:
		Util.Player().unequip(i + 1, "InventoryItemDataWeapon")
		Util.Player().inventory.clear_inventory_data()
	Util.Player().set_health(100)
	Util.Player().set_status_effect(G.StatusEffect.BLEEDING, false)
	Util.Player().set_status_effect(G.StatusEffect.MUTILATED, false)
	Util.Player().set_status_effect(G.StatusEffect.DYSPNEA, false)
	Util.Player().set_status_effect(G.StatusEffect.POISONED, false)
	Util.Player().set_status_effect(G.StatusEffect.BURNING, false)
	Util.Player().set_status_effect(G.StatusEffect.PSYCHOSIS, false)
	Util.Player().set_status_effect(G.StatusEffect.PARALYSIS, false)
	Util.Player().set_status_effect(G.StatusEffect.NAUSEA, false)
	Util.HUD().get_node("Status").hide()
	if ending1_hidden:
		ending1_hidden.hide()

func _unlock_difficulty_achievement() -> void :
	if Util.difficulty() == G.Difficulty.HARD:
		Steamworks.unlock_achievement(Steamworks.ACH.GOLDEN_SUN)
	elif Util.difficulty() == G.Difficulty.CHAOS:
		Steamworks.unlock_achievement(Steamworks.ACH.CHAOS_CLEAR)
	else:
		Steamworks.unlock_achievement(Steamworks.ACH.CLOSURE)

func _submit_time_stat(ending_num: int) -> void :
	FS.record_best_time(ending_num, Util.difficulty(), FS.playtime)
	if ending_num == 3 and Util.is_hard_or_harder() and _ending_has_dark_beast():
		FS.record_best_time(3, Util.difficulty(), FS.playtime, true)

func _ending_has_dark_beast() -> bool:
	if _coop_ending != null and _coop_ending.owns(self):
		return _coop_ending.selected_abnormal()
	return Util.has_defeated_dark_beast()

func emit(s: String) -> void:
	if _coop_ending != null and _coop_ending.owns(self):
		_coop_ending.request_start(s)
		return
	_play_ending(s)

func _ending_presentation_finished() -> void:
	if _coop_ending != null and _coop_ending.owns(self):
		_coop_ending.local_finished(self)
	else:
		get_tree().change_scene_to_packed(credits)

func _play_ending(s: String) -> void :
	if s in ["ending1", "ending2", "ending3"]:



		if _ending_started:
			return
		_ending_started = true
	match s:
		"ending1":
			FS.unlock_ending(0)
			Steamworks.unlock_achievement(Steamworks.ACH.TERMINUS)
			_unlock_difficulty_achievement()
			_submit_time_stat(1)
			$GUI / Ending / RichTextLabel.text = tr("ending_1_title")

			Util.timer(self, 0.25, func(): ending1_hidden.show())
			Util.Player().freeze()
			_follow_cam = true
			Util.timer(self, 1.4, 
				func():
					Util.Player().animation.play("draw_weapon")
					Util.Player().animation.advance(0.0)
					Util.enable(Util.Player().weapon_revolver)
					Util.Player().weapon_revolver.get_node("AnimationPlayer").play("idle")
			)
			Util.timer(self, 3.5, 
				func():
					Util.Player().weapon_revolver.get_node("AnimationPlayer").play("suicide")
					Util.timer(self, 0.4, 
						func():
							Util.play_sound(sound_boom)
							Util.Player().weapon_revolver.fake_fire()
							Util.HUD().screen_die.show()
							Util.HUD().animation.play("die_fade_in")
							Util.HUD().animation.seek(2)
							Util.timer(self, 5, 
								func():
									$GUI / Ending.show()
									Util.timer(self, 5, 
										func():
											_ending_presentation_finished()
									)
							)
					)
			)
		"ending2":
			FS.unlock_ending(1)
			Steamworks.unlock_achievement(Steamworks.ACH.CONFINEMENT)
			_unlock_difficulty_achievement()
			_submit_time_stat(2)
			$GUI / Ending / RichTextLabel.text = tr("ending_2_title")
			Util.screen_fade_in(false, 5.0)
			var label = $GUI / EndingReflection / Foreground / MarginContainer / VBoxContainer / Label
			label.text = tr("ending_2_letter")
			label.visible_ratio = 0.0
			await get_tree().create_timer(5).timeout
			$GUI / EndingReflection.show()
			$GUI / EndingReflection.modulate.a = 0
			var tween = create_tween()
			tween.tween_property($GUI / EndingReflection, "modulate:a", 1.0, 1.5)
			await get_tree().create_timer(0.5).timeout

			var tween2 = create_tween()
			tween2.tween_property(label, "visible_ratio", 1.0, _reveal_duration(label.text))
			tween2.tween_interval(2.0)
			tween2.tween_property($GUI / EndingReflection / Foreground, "modulate:a", 0.0, 1.5)
			tween2.tween_callback(
				func():
					Util.timer(self, 2.5, 
						func():
							var tween3 = create_tween()
							$GUI / Ending.modulate.a = 0
							tween3.tween_property($GUI / Ending, "modulate:a", 1.0, 1.5)
							$GUI / Ending.show()
							Util.timer(self, 6.5, 
								func():
									_ending_presentation_finished()
							)
					)
			)
		"ending3":
			Util.Player().freeze()
			FS.unlock_ending(2)
			Steamworks.unlock_achievement(Steamworks.ACH.REUNION)
			_unlock_difficulty_achievement()
			_submit_time_stat(3)
			$GUI / Ending / RichTextLabel.text = tr("ending_3_title")
			Util.screen_fade_in(false, 4.0)
			await get_tree().create_timer(4.0).timeout
			Util.Player().cam.current = false
			ending3_camera_heaven.current = true
			Util.screen_fade_out(false, 4.0)
			await get_tree().create_timer(4.0).timeout
			await get_tree().create_timer(2.0).timeout
			ending3_sound_heartbeat.stop()
			ending3_sound_death.play()
			Util.screen_fade_in(true, 4.0)
			await get_tree().create_timer(4.0).timeout
			ending3_camera_heaven.current = false
			ending3_camera_reality.current = true
			Util.screen_fade_out(true, 4.0)
			await get_tree().create_timer(4.0).timeout
			var label = $GUI / EndingReflection / Foreground / MarginContainer / VBoxContainer / Label
			label.text = tr("ending_3_obituary")
			label.visible_ratio = 0.0
			await get_tree().create_timer(5).timeout
			$GUI / EndingReflection.show()
			$GUI / EndingReflection.modulate.a = 0
			var tween = create_tween()
			tween.tween_property($GUI / EndingReflection, "modulate:a", 1.0, 1.5)
			await get_tree().create_timer(0.5).timeout

			var tween2 = create_tween()
			tween2.tween_property(label, "visible_ratio", 1.0, _reveal_duration(label.text))
			tween2.tween_interval(2.0)
			tween2.tween_property($GUI / EndingReflection / Foreground, "modulate:a", 0.0, 1.5)
			tween2.tween_callback(
				func():
					if _ending_has_dark_beast():
						_ending3_abnormal_sequence()
					else:
						_ending3_finish()
			)

func _ending3_finish() -> void :
	_light_anim_active = false
	Util.timer(self, 2.5, 
		func():
			var tween3 = create_tween()
			$GUI / Ending.modulate.a = 0
			tween3.tween_property($GUI / Ending, "modulate:a", 1.0, 1.5)
			$GUI / Ending.show()
			Util.timer(self, 6.5, 
				func():
					_ending_presentation_finished()
			)
	)

func _ending3_abnormal_sequence() -> void :
	Steamworks.unlock_achievement(Steamworks.ACH.DISTANT_DREAM)
	await get_tree().create_timer(1.5).timeout
	lullaby_loop.stop()
	ending3_bg.stop()
	ending3_extra_bg.play()
	Util.screen_fade_in(false, 4.0)
	await get_tree().create_timer(4.0).timeout
	ending3_camera_reality.current = false
	ending3_extra_cam.current = true
	$"3dEnv".environment = env_ending3_abnormal
	if ending3_dir_light:
		_dir_light_base_basis = ending3_dir_light.basis
		_light_anim_active = true
	Util.screen_fade_out(false, 4.0)
	await get_tree().create_timer(2.0).timeout
	await get_tree().create_timer(2.0).timeout
	var extra_label = ending3_extra_reflection.get_node("Foreground/MarginContainer/VBoxContainer/Label")
	extra_label.text = tr("ending_3_visit")
	extra_label.visible_ratio = 0.0
	ending3_extra_reflection.show()
	ending3_extra_reflection.modulate.a = 0
	var tween_a = create_tween()
	tween_a.tween_property(ending3_extra_reflection, "modulate:a", 1.0, 1.5)
	await get_tree().create_timer(0.5).timeout
	var tween_b = create_tween()
	tween_b.tween_property(extra_label, "visible_ratio", 1.0, _reveal_duration(extra_label.text))
	tween_b.tween_interval(2.0)
	tween_b.tween_property(ending3_extra_reflection.get_node("Foreground"), "modulate:a", 0.0, 1.5)
	tween_b.tween_callback( func(): _ending3_finish())
