extends Scene

@export var anim_judgement: AnimationPlayer
@export var boss_trigger: TriggerArea
@export var wrath: NPCBase
@export var hard_mode_particle_warning: GPUParticles3D
var flower_brooch_placed: bool = false
var gramophone_disc_inserted: bool = false
var seed_planted: bool = false

var sound_gate_rise = load("res://sounds/props/abyss_gate_rise.ogg")
var event_judgement: EventEmit
var event_save_game: EventEmit
var event_ascend: EventEmit
var event_enter_arena: EventEmit
@onready var door_arena: DoorTeleport = $ViewportContainer / Viewport / DoorArena
@onready var stairs: Node3D = $ViewportContainer / Viewport / NavigationRegion3D / abyss4 / Stairs
@onready var stairs_anim: AnimationPlayer = $ViewportContainer / Viewport / NavigationRegion3D / abyss4 / AnimationPlayer
@onready var stairs_event: Event = $ViewportContainer / Viewport / abyss_button / EventAnimation
var _has_passed_judgement: bool = false
var _has_entered_arena: bool = false
var _coop_schema: int = 1
var _coop_branch: String = ""
var _coop_gate_open: bool = false
var _coop_replaying: bool = false

func _coop() -> Node:
	return get_node_or_null("/root/CoopJudgementSequence")

func _coop_bind() -> void:
	var session: Node = get_node_or_null("/root/MPSession")
	if session != null and session.is_online():
		load("res://scripts/coop/judgement_sequence.gd").install(session).bind_world(self)

func _ready():
	add_to_group("Persist")
	super._ready()
	event_judgement = EventEmit.new()
	event_judgement.emit_string = "judgement"
	event_judgement.target = self
	event_ascend = EventEmit.new()
	event_ascend.emit_string = "do_ascend"
	event_ascend.target = self
	event_enter_arena = EventEmit.new()
	event_enter_arena.emit_string = "enter_arena"
	event_enter_arena.target = self

	var event_door_arena_warning: = EventEmit.new()
	event_door_arena_warning.emit_string = "door_arena_warning"
	event_door_arena_warning.target = self
	door_arena.event_interact = event_door_arena_warning
	door_arena.event_only = true
	Util.timer(self, 0.2, 
		func():
			_snap_stairs()
			if wrath.dead():
				Util.disable(boss_trigger)


				if wrath.arena_fence_anim:
					wrath.arena_fence_anim.play("fence_up")
					wrath.arena_fence_anim.seek(wrath.arena_fence_anim.current_animation_length, true)
				anim_judgement.play("open_judgement_door")
				anim_judgement.seek(anim_judgement.current_animation_length, true)
	)
	if Util.is_hard_or_harder():
		hard_mode_particle_warning.show()
	else:
		hard_mode_particle_warning.hide()
	_coop_bind.call_deferred()




func _snap_stairs() -> void :
	if !stairs_event.is_disabled():
		return
	stairs_anim.play("stairs")
	stairs_anim.seek(stairs_anim.current_animation_length, true)

var _sound_tinnitus: AudioStream = preload("res://sounds/effects/tinnitus.wav")
func emit(s: String) -> void :
	if not _coop_replaying and _coop() != null and _coop().handle_emit(self, s):
		return
	match s:
		"judgement_dialogue":
			if _has_passed_judgement:
				return
			Util.multiple_messages(
				[L10n.tr_msg("Wake up from the slumber?"), "(WARNING: Point of no return)"], 
				true, [event_judgement, null], [L10n.tr_msg("Yes"), L10n.tr_msg("No")], 
			)
			pass
		"door_arena_warning":

			if _has_entered_arena:
				emit("enter_arena")
				return
			Util.multiple_messages(
				["(WARNING: Point of no return)", L10n.tr_msg("Still proceed?")], 
				true, [event_enter_arena, null], [L10n.tr_msg("Yes"), L10n.tr_msg("No")], 
			)
		"enter_arena":

			var event_warning: = door_arena.event_interact
			door_arena.event_interact = null
			door_arena.event_only = false
			door_arena.interact()
			_has_entered_arena = true
			door_arena.event_interact = event_warning
			door_arena.event_only = true
		"open_judgement_door":
			anim_judgement.play("open_judgement_door")
		"judgement":
			var flower_brooch_data = FS.get_global_node_cache_data("slaughterhouse3", G.flower_brooch_path)
			var has_placed_flower = flower_brooch_data and flower_brooch_data["_has_placed_flower"]
			var gramophone_data = FS.get_global_node_cache_data("venue1_hotel2", G.gramophone_path)
			var has_inserted_dic = gramophone_data and gramophone_data["_inserted_disc"]
			var seed_data = FS.get_global_node_cache_data("lighthouse1", G.seed_path)
			var has_seed = seed_data and seed_data["_seed_planted"]
			print("has flower: ", has_placed_flower)
			print("has disc: ", has_inserted_dic)
			print("has seed: ", has_seed)

			Util.play_sound(sound_gate_rise)
			if has_placed_flower and has_inserted_dic and has_seed:

				anim_judgement.play("ladder_drop")
				return
			var defeated_surgeon = has_placed_flower or Util.Player().has_item("flower_brooch")
			var defeated_trio = has_inserted_dic or Util.Player().has_item("record_disc")
			var defeated_madness = has_seed or Util.Player().has_item("unsettling_seed")
			if defeated_surgeon and defeated_trio and defeated_madness:

				anim_judgement.play("enter_heaven")
				return

			anim_judgement.play("enter_hell")
			_has_passed_judgement = true
		"play_music1":
			$AudioStreamPlayer.play()
			$AudioStreamPlayer2.stop()
		"play_music2":
			$AudioStreamPlayer.stop()
			$AudioStreamPlayer2.play()
		"stop_music":
			$AudioStreamPlayer.stop()
			$AudioStreamPlayer2.stop()
		"ascend":
			if Util.is_hard_or_harder():
				if Util.has_defeated_dark_beast():
					Util.multiple_messages(
						[L10n.tr_msg("It is time to leave now."), L10n.tr_msg("......"), L10n.tr_msg("Thank [color=#007FFF]you[/color],"), L10n.tr_msg("For everything.")], 
						false, [], [], event_ascend, 
					)
				else:
					Util.multiple_messages(
						[L10n.tr_msg("A faint malevolent influence is still around."), L10n.tr_msg("Something might still be left undone."), L10n.tr_msg("Still proceed?")], 
						true, [event_ascend, null], [L10n.tr_msg("Yes"), L10n.tr_msg("No")], 
					)
			else:
				emit("do_ascend")
		"drop_ladder":
			anim_judgement.play("ladder_drop")
		"do_ascend":
			Util.Player().freeze()
			Util.play_sound(_sound_tinnitus)
			Util.screen_fade_in(true)
			Util.timer_absolute(
				self, 
				1.0, 
				func():
					Util.change_to_scene("res://scenes/ending/ending3.tscn", "ViewportContainer/Viewport/Spawn")
			)

var stateless = false
func save_vars(node_data):
	FS.save_to_dict(self, node_data, [
		"_has_entered_arena", 
		"_coop_schema", "_coop_branch", "_coop_gate_open",
	])

func load_vars(node_data):
	FS.load_if_exists(self, node_data, [
		"_has_entered_arena", 
		"_coop_schema", "_coop_branch", "_coop_gate_open",
	])
	_coop_restore_geometry.call_deferred()

# These hooks keep the author dialogue, local door transit, animation tracks and
# ending fade. The coordinator owns only agreement, branch choice and persistence.
func _coop_original_emit(s: String) -> void:
	_coop_replaying = true
	emit(s)
	_coop_replaying = false

func _coop_show_dialogue(kind: String, yes: Event, no: Event, hard_policy: int = 0) -> void:
	match kind:
		"judgement":
			Util.multiple_messages([L10n.tr_msg("Wake up from the slumber?"), "(WARNING: Point of no return)"], true, [yes, no], [L10n.tr_msg("Yes"), L10n.tr_msg("No")])
		"arena":
			if _has_entered_arena: yes.activate()
			else: Util.multiple_messages(["(WARNING: Point of no return)", L10n.tr_msg("Still proceed?")], true, [yes, no], [L10n.tr_msg("Yes"), L10n.tr_msg("No")])
		"ascend":
			if hard_policy == 1:
				Util.multiple_messages([L10n.tr_msg("It is time to leave now."), L10n.tr_msg("......"), L10n.tr_msg("Thank [color=#007FFF]you[/color],"), L10n.tr_msg("For everything.")], false, [], [], yes)
			elif hard_policy == 2:
				Util.multiple_messages([L10n.tr_msg("A faint malevolent influence is still around."), L10n.tr_msg("Something might still be left undone."), L10n.tr_msg("Still proceed?")], true, [yes, no], [L10n.tr_msg("Yes"), L10n.tr_msg("No")])
			else: yes.activate()

func _coop_author_branch() -> String:
	# Same predicates and original item IDs as the author's judgement case above.
	# Called once on the host, whose keychain is the shared campaign keychain.
	var flower = FS.get_global_node_cache_data("slaughterhouse3", G.flower_brooch_path)
	var disc = FS.get_global_node_cache_data("venue1_hotel2", G.gramophone_path)
	var seed = FS.get_global_node_cache_data("lighthouse1", G.seed_path)
	var used_flower: bool = flower != null and bool(flower.get("_has_placed_flower", false))
	var used_disc: bool = disc != null and bool(disc.get("_inserted_disc", false))
	var used_seed: bool = seed != null and bool(seed.get("_seed_planted", false))
	if used_flower and used_disc and used_seed: return "ladder_drop"
	if (used_flower or Util.Player().has_item("flower_brooch")) and (used_disc or Util.Player().has_item("record_disc")) and (used_seed or Util.Player().has_item("unsettling_seed")): return "enter_heaven"
	return "enter_hell"

func _coop_present_branch(branch: String) -> void:
	if branch not in ["enter_hell", "enter_heaven", "ladder_drop"]: return
	Util.play_sound(sound_gate_rise)
	anim_judgement.play(branch)

func _coop_restore_geometry() -> void:
	if not is_node_ready() or anim_judgement == null: return
	if _coop_gate_open:
		anim_judgement.play("open_judgement_door")
		anim_judgement.seek(anim_judgement.current_animation_length, true)
		anim_judgement.stop(true)
	if _coop_branch in ["enter_hell", "enter_heaven", "ladder_drop"]:
		anim_judgement.play(_coop_branch)
		anim_judgement.seek(anim_judgement.current_animation_length, true)
		anim_judgement.stop(true)
		_has_passed_judgement = true
