extends Node3D

class_name DoorTeleport

enum BlockedType{
	BLOCKED_SELF_FRONT, 
	BLOCKED_SELF_BACK, 
	BLOCKED_BY_OBJECT, 
}

@export var destination_door: DoorTeleport
@export var destination_scene: String
@export var destination_scene_door_path: String
@export var destination_position_offset: Vector3
@export var local_position_offset: bool
@export var destination_rotation_y: float
@export var face_away_on_arrival: bool = false
@export var enter: bool = true
@export var open_sound: AudioStream
@export var locked_sound: AudioStream
@export var is_blocked: bool = false
@export var blocked_type: BlockedType
@export var blocked_message: String = "prop_door_blocked"
@export var unblock_message: String = "prop_door_unblocked"
@export var is_locked: bool = false
@export var allow_enter_locked_door_on_back_side: bool = false

@export var flip_locked_door_enter_side: bool = false
@export var locked_message: String = "prop_door_locked"
@export var unlock_message: String = "prop_door_unlocked"
@export var unlock_event: Event
@export var broken_message: String = "prop_door_broken"
@export var lock: Lock
@export var lock_focus_ref: Node3D
@export var transition_time: float = 0.5
@export var key: InventoryItemData
@export var has_label: bool
@export var event_only: bool = false
@export var event_interact: Event
@export var event_enter: Event
@export var event_exit: Event
@export var flags: Dictionary[String, String]

@export var confirm_enter_messages: Array[String] = []



var _audio_unlocked: AudioStream = preload("res://sounds/door/unlock.wav")
var _switch_to_other_scene_after_interacting_activated: bool = false
var _label: Node3D
var _sound_tinnitus: AudioStream = preload("res://sounds/effects/tinnitus.wav")
var _event_enter_confirmed: EventEmit

func _ready():
	if persist:
		add_to_group("Persist")
	if persist_location:
		add_to_group("PersistLocation")
	if persist_rotation:
		add_to_group("PersistRotation")
	if lock:
		lock.set_locked_target(self)
	if flags.has("switch_to_other_scene_after_interacting") and _switch_to_other_scene_after_interacting_activated:
		destination_scene = flags["switch_to_other_scene_after_interacting"]
	if flags.has("demo_destination_scene") and flags.has("demo_destination_scene_door_path") and Util.GameBuild() == G.Build.DEMO:
		destination_scene = flags["demo_destination_scene"]
		destination_scene_door_path = flags["demo_destination_scene_door_path"]
	if has_label:
		_label = $Label3D
		_label.text = name.substr(4)

func interact():
	if process_mode == PROCESS_MODE_DISABLED:
		return
	if event_interact:
		event_interact.activate()
		if event_only:
			return

	var door_forward = Util.get_forward(self)
	var player_dir = (Util.Player().global_position - global_position).normalized()
	var angle = player_dir.dot(door_forward)
	if !is_blocked and blocked_type == BlockedType.BLOCKED_BY_OBJECT:

		var is_clear_of_breakables = true
		for child in get_children():
			if child is Breakable or child is BreakableStatic:
				is_clear_of_breakables = false
				break
		if is_clear_of_breakables:
			is_locked = false
			is_blocked = false
		else:
			is_blocked = true
	if is_blocked:
		match blocked_type:
			BlockedType.BLOCKED_SELF_FRONT:
				if angle > 0:
					unblock()
					return
			BlockedType.BLOCKED_SELF_BACK:
				if angle < 0:
					unblock()
					return
			BlockedType.BLOCKED_BY_OBJECT:
				var is_clear_of_breakables = true
				for child in get_children():
					if child is Breakable or child is BreakableStatic:
						is_clear_of_breakables = false
						break
				if is_clear_of_breakables:
					unblock()
					unlock()
					return
		Util.simple_message(L10n.tr_prop(blocked_message))
		if locked_sound:
			Util.play_sound(locked_sound)
		return
	if is_locked:
		if angle > 0 and _vicar_party_entry():
			handle_teleport(angle)
			return
		if key and Util.Player().has_item(key.unique_name):
			Util.simple_message(L10n.tr_prop("prop_door_unlocked_with") % key.get_display_name())
			is_locked = false
			Util.play_sound(_audio_unlocked)
			return
		if allow_enter_locked_door_on_back_side and (angle < 0 if flip_locked_door_enter_side else angle > 0):
			handle_teleport(angle)
			return
		Util.simple_message(L10n.tr_prop(locked_message))
		if Util.is_valid(lock):
			if lock.focus:
				if lock_focus_ref:
					Util.Player().focus(lock_focus_ref)
				else:
					Util.Player().focus(lock)
				if lock.auto_interact:
					lock.interact()
			elif lock is LockCardReader:
				lock.interact()
				return
		if locked_sound:
			Util.play_sound(locked_sound)
		return
	if ( not destination_door) and destination_scene.is_empty() and destination_position_offset == Vector3():
		Util.simple_message(L10n.tr_prop(broken_message))
		if locked_sound:
			Util.play_sound(locked_sound)
		return
	if Util.is_valid(lock) and lock is LockCardReader and lock.locked:

		lock.interact()
		return
	if !confirm_enter_messages.is_empty():
		if !_event_enter_confirmed:
			_event_enter_confirmed = EventEmit.new()
			_event_enter_confirmed.target = self
			_event_enter_confirmed.emit_string = "enter_confirmed"
			_event_enter_confirmed.persist = false
		var messages: Array[String] = []
		for key in confirm_enter_messages:
			messages.push_back(L10n.tr_prop(key))
		Util.multiple_messages(messages, true, [_event_enter_confirmed, null])
		return
	handle_teleport(angle)


func handle_teleport(angle: float):
	if destination_door and destination_door.lock and Util.is_valid(destination_door.lock) and destination_door.lock is LockCardReader and destination_door.lock.locked:
		pass
	else:
		if destination_door and destination_door.is_blocked:

			destination_door.is_blocked = false
			Util.simple_message(L10n.tr_prop(unblock_message))
		if destination_door and destination_door.is_locked:

			destination_door.is_locked = false
			Util.simple_message(L10n.tr_prop(unlock_message))
	Util.Player().freeze()

	if !destination_scene.is_empty():
		if !ResourceLoader.exists(destination_scene):
			Util.simple_message(L10n.tr_prop("prop_door_scene_missing"))
			Util.Player().unfreeze()
			return

		Util.Player().start_door_transit(0.6 + 0.1)
		if Util.World().scene_name == "Tutorial":
			Util.screen_fade_in(true)
			Util.play_sound(_sound_tinnitus)
		else:
			Util.screen_fade_in()
		Util.timer(
			self, 
			0.6, 
			func():
				if !Util.Player().alive():
					Util.screen_fade_out()
					Util.Player().unfreeze()
					return
				var dest: String = destination_scene
				var coop_session: Node = get_node_or_null("/root/MPSession")
				if coop_session == null or not coop_session.is_online():
					_coop_before_scene_departure(dest)
				Util.change_to_scene(dest, destination_scene_door_path)
		)
	else:

		Util.Player().start_door_transit(transition_time + 0.1)
		Util.screen_fade_in()
		Util.timer(
			self, 
			transition_time, 
			func():
				if !Util.Player().alive():

					Util.screen_fade_out()
					return
				Util.screen_fade_out()
				Util.Player().start_door_arrival_grace()
				if destination_position_offset != Vector3():
					if local_position_offset:
						Util.Player().global_position = global_position + get_global_transform().basis * destination_position_offset * (-1 if angle > 0 else 1)
					else:
						Util.Player().global_position = global_position + destination_position_offset * (-1 if angle > 0 else 1)
					Util.Player()._last_teleported_door_position = Util.Player().global_position
					Util.Player()._last_used_door = self
					if flags.has("notify_fear"):
						if Util.is_valid(Util.World().fear):
							if flags.has("fear_curtain1"):
								Util.timer(Util.World().fear, 0.1, func(): Util.World().fear.player_has_used_door("fear_curtain1"))
							if flags.has("fear_curtain2"):
								Util.timer(Util.World().fear, 0.1, func(): Util.World().fear.player_has_used_door("fear_curtain2"))
							if flags.has("fear_pool1"):
								Util.timer(Util.World().fear, 0.1, func(): Util.World().fear.player_has_used_door("fear_pool1"))
							if flags.has("fear_pool2"):
								Util.timer(Util.World().fear, 0.1, func(): Util.World().fear.player_has_used_door("fear_pool2"))
							if flags.has("fear_center"):
								Util.timer(Util.World().fear, 0.1, func(): Util.World().fear.player_has_used_door("center"))
							if flags.has("fear_room"):
								Util.timer(Util.World().fear, 0.1, func(): Util.World().fear.player_has_used_door("fear_room"))
					return
				var dest_pos = destination_door.global_position
				Util.Player().global_position = dest_pos + Util.get_forward(destination_door) * (-1 if enter else 1)
				if destination_door.destination_rotation_y > 0:
					Util.Player().eye.global_rotation_degrees.y = destination_door.destination_rotation_y
				elif destination_door.face_away_on_arrival:
					var away: Vector3 = Util.Player().global_position - dest_pos
					if Vector2(away.x, away.z).length_squared() > 0.0001:

						Util.Player().eye.global_rotation.y = atan2( - away.x, - away.z)
		)
	Util.timer(self, transition_time + 0.25, func(): Util.Player().unfreeze())
	if open_sound:
		Util.play_sound(open_sound)
	if event_enter and angle > 0 and not (is_locked and _vicar_party_entry()):
		event_enter.activate()
	if event_exit and angle < 0:
		event_exit.activate()

# DoorBoss locks on first entry. Teammates outside can follow into the active
# arena; the exit stays locked and the opening encounter runs only once.
func _vicar_party_entry() -> bool:
	var world = Util.World()
	if world == null or world.scene_file_path != "res://scenes/sulfur_pit/sulfur_pit2.tscn":
		return false
	if self != world.get_node_or_null("ViewportContainer/Viewport/NavigationRegion3D/Doors/DoorBoss"):
		return false
	var session = get_node_or_null("/root/MPSession")
	var boss = world.get_node_or_null("NPCs/bosssquad/vicar")
	return session != null and session.is_online() and boss != null and boss.alive()

# The online gate calls this on every peer after host acceptance. Keeping it
# separate prevents an eventual host rejection from clearing local equipment.
func _coop_before_scene_departure(_destination: String) -> void:
	if flags.has("switch_to_other_scene_after_interacting"):
		destination_scene = flags["switch_to_other_scene_after_interacting"]
		_switch_to_other_scene_after_interacting_activated = true
	var simple_world_name: String = Util.get_simple_filename(Util.World())
	if simple_world_name == "tutorial":
		var coop_session: Node = get_node_or_null("/root/MPSession")
		if coop_session != null and coop_session.is_online():
			coop_session.get_node("SharedItems").retire_tutorial_equipment()
	if simple_world_name == "tutorial" or simple_world_name.contains("ending"):
		for i in G.NUM_WEAPON_SLOTS:
			Util.Player().unequip(i + 1, "InventoryItemDataWeapon")
		Util.Player().enable_utility(false)
		for i in 4:
			Util.Player().unequip(i + 1, "InventoryItemDataEquipment")
		Util.Player().inventory.clear_inventory_data()
		Util.Player().set_health(Util.Player().MAX_HEALTH)
		Util.Player().set_sanity(Util.Player().MAX_SANITY)
		Util.Player().set_status_effect(G.StatusEffect.BLEEDING, false)
		Util.Player().notes = {}

func unlock():
	if is_locked:
		Util.simple_message(L10n.tr_prop(unlock_message))
		is_locked = false
		lock = null
		if unlock_event:
			unlock_event.activate()


func unblock():
	if is_blocked:
		is_blocked = false
		Util.simple_message(L10n.tr_prop(unblock_message))
		Util.play_sound(_audio_unlocked)

func emit(s: String) -> void :
	match s:
		"unlock_silent":
			is_locked = false
			is_blocked = false
			lock = null
			if unlock_event:
				unlock_event.activate()
		"lock":
			is_locked = true
		"enter_confirmed":
			var player_dir = (Util.Player().global_position - global_position).normalized()
			handle_teleport(player_dir.dot(Util.get_forward(self)))

var stateless = false
@export var persist: bool = true
@export var persist_location: bool = false
@export var persist_rotation: bool = false

func save_vars(node_data):
	FS.save_to_dict(self, node_data, [
		"is_locked", 
		"is_blocked", 
		"_switch_to_other_scene_after_interacting_activated", 
	])

func load_vars(node_data):
	FS.load_if_exists(self, node_data, [
		"is_locked", 
		"is_blocked", 
		"_switch_to_other_scene_after_interacting_activated", 
	])
	if !is_locked and Util.is_valid(lock) and !(lock is LockCardReader):
		lock.queue_free()
