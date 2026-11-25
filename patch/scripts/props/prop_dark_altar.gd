extends Node3D

const CoopAltar = preload("res://scripts/coop/dark_altar_transactions.gd")
var _coop_service: Node
var _coop_menu_kind := -1

@export var door_altar: DoorTeleport
@export var effigy_limbs: Node3D
@export var effigy_toy: Node3D
@export var effigy_embryo: Node3D

enum EffigyType{
	NONE, 
	LIMBS, 
	TOY, 
	EMBRYO, 
}

var sound_inserted: AudioStream = load("res://sounds/effects/dark_altar_inserted.wav")
var event_limbs_effigy: EventEmit = EventEmit.new()
var event_toy_effigy: EventEmit = EventEmit.new()
var event_embryo_effigy: EventEmit = EventEmit.new()
var event_embryo_effigy_confirm: EventEmit = EventEmit.new()

func _ready() -> void :
	add_to_group("Persist")
	event_limbs_effigy.target = self
	event_limbs_effigy.emit_string = "insert_limbs_effigy"
	event_limbs_effigy.persist = false

	event_toy_effigy.target = self
	event_toy_effigy.emit_string = "insert_toy_effigy"
	event_toy_effigy.persist = false

	event_embryo_effigy.target = self
	event_embryo_effigy.emit_string = "insert_embryo_effigy"
	event_embryo_effigy.persist = false

	event_embryo_effigy_confirm.target = self
	event_embryo_effigy_confirm.emit_string = "insert_embryo_effigy_confirmed"
	event_embryo_effigy_confirm.persist = false

	door_altar.confirm_enter_messages = ["prop_dark_altar_door_ominous", "prop_dark_altar_door_enter"]

	effigy_limbs.hide()
	effigy_toy.hide()
	effigy_embryo.hide()
	var session = get_node_or_null("/root/MPSession")
	if session != null and session.is_online():
		_coop_service = CoopAltar.install(session)
		_coop_service.bind_source.call_deferred(self)

func emit(input):
	if _coop_service != null and _coop_service._online():
		if input != "interact":
			_coop_command(str(input))
			return
		if _coop_service.is_busy():
			_coop_service.notice("busy")
			return
		_coop_menu_kind = coop_kind()
	match input:
		"interact":
			if effigy_limbs.visible or effigy_toy.visible or effigy_embryo.visible:
				if effigy_limbs.visible:
					if Util.has_defeated_surgeon():
						_remove_defeated_effigies()
						Util.multiple_messages([L10n.tr_prop("prop_dark_altar_rite_fulfilled")])
						return
					Util.multiple_messages([L10n.tr_prop("prop_dark_altar_take_back")], true, [event_limbs_effigy, null])
				elif effigy_toy.visible:
					if Util.has_defeated_trio():
						_remove_defeated_effigies()
						Util.multiple_messages([L10n.tr_prop("prop_dark_altar_rite_fulfilled")])
						return
					Util.multiple_messages([L10n.tr_prop("prop_dark_altar_take_back")], true, [event_toy_effigy, null])
				elif effigy_embryo.visible:
					if Util.has_defeated_madness():
						_remove_defeated_effigies()
						Util.multiple_messages([L10n.tr_prop("prop_dark_altar_rite_fulfilled")])
						return
					Util.multiple_messages([L10n.tr_prop("prop_dark_altar_take_back")], true, [event_embryo_effigy, null])
			else:
				var has_limbs_effigy = Util.Player().has_item("effigy_limbs")
				var has_toy_effigy = Util.Player().has_item("effigy_toy")
				var has_embryo_effigy = Util.Player().has_item("effigy_embryo")
				var choice_events: Array[Event] = []
				var choice_names: Array[String] = []
				if has_limbs_effigy:
					choice_events.push_back(event_limbs_effigy)
					choice_names.push_back(tr(Items.item_table["effigy_limbs"].name))
				if has_toy_effigy:
					choice_events.push_back(event_toy_effigy)
					choice_names.push_back(tr(Items.item_table["effigy_toy"].name))
				if has_embryo_effigy:
					choice_events.push_back(event_embryo_effigy)
					choice_names.push_back(tr(Items.item_table["effigy_embryo"].name))
				choice_events.push_back(null)
				choice_names.push_back(tr("Cancel"))
				if choice_events.size() > 1:
					Util.multiple_messages([L10n.tr_prop("prop_dark_altar_insert_effigy")], true, choice_events, choice_names)
				else:
					Util.multiple_messages([L10n.tr_prop("prop_dark_altar_seems_altar_0"), L10n.tr_prop("prop_dark_altar_seems_altar_1")], false)
		"insert_limbs_effigy":
			if effigy_limbs.visible:
				if not Util.Player().give_item("effigy_limbs"):
					return
				effigy_limbs.hide()
				door_altar.destination_scene = ""
			else:
				effigy_limbs.show()
				Util.Player().remove_item("effigy_limbs")
				Util.multiple_messages([L10n.tr_prop("prop_dark_altar_inserted_limbs")], false)
				Util.play_sound(sound_inserted)
				door_altar.destination_scene = "res://scenes/garden/arena_surgery_room.tscn"
				door_altar.destination_scene_door_path = ""
		"insert_embryo_effigy":
			if effigy_embryo.visible:
				if not Util.Player().give_item("effigy_embryo"):
					return
				effigy_embryo.hide()
				door_altar.destination_scene = ""
			elif not _has_required_tributes():
				Util.multiple_messages([
					L10n.tr_prop("prop_dark_altar_missing_tributes") % str(G.COLOR_ITEM_KEY_ITEM), 
					L10n.tr_prop("prop_dark_altar_insert_anyway"), 
				], true, [event_embryo_effigy_confirm, null])
			else:
				_insert_embryo_effigy()
		"insert_embryo_effigy_confirmed":
			_insert_embryo_effigy()
		"insert_toy_effigy":
			if effigy_toy.visible:
				if not Util.Player().give_item("effigy_toy"):
					return
				effigy_toy.hide()
				door_altar.destination_scene = ""
			else:
				effigy_toy.show()
				Util.Player().remove_item("effigy_toy")
				Util.multiple_messages([L10n.tr_prop("prop_dark_altar_inserted_toy")], false)
				Util.play_sound(sound_inserted)
				door_altar.destination_scene = "res://scenes/slaughterhouse/arena_guilt.tscn"
				door_altar.destination_scene_door_path = "ViewportContainer/Viewport/NavigationRegion3D/DarkDoor"
	_sync_player_altar_effigy()
	_sync_door_light()

var stateless = false
func save_vars(node_data):
	if effigy_limbs.visible:
		node_data["_inserted_effigy"] = EffigyType.LIMBS
	elif effigy_embryo.visible:
		node_data["_inserted_effigy"] = EffigyType.EMBRYO
	elif effigy_toy.visible:
		node_data["_inserted_effigy"] = EffigyType.TOY
	else:
		node_data["_inserted_effigy"] = EffigyType.NONE

func load_vars(node_data):
	# Rebuild NONE as well as the three inserted states.
	effigy_limbs.hide()
	effigy_toy.hide()
	effigy_embryo.hide()
	door_altar.destination_scene = ""
	door_altar.destination_scene_door_path = ""
	if "_inserted_effigy" in node_data:
		var type = node_data["_inserted_effigy"] as EffigyType
		if type == EffigyType.LIMBS:
			effigy_limbs.show()
			door_altar.destination_scene = "res://scenes/garden/arena_surgery_room.tscn"
			door_altar.destination_scene_door_path = ""
		elif type == EffigyType.EMBRYO:
			effigy_embryo.show()
			door_altar.destination_scene = "res://scenes/cave/arena_descension.tscn"
			door_altar.destination_scene_door_path = "Entrance"
		elif type == EffigyType.TOY:
			effigy_toy.show()
			door_altar.destination_scene = "res://scenes/slaughterhouse/arena_guilt.tscn"
			door_altar.destination_scene_door_path = "ViewportContainer/Viewport/NavigationRegion3D/DarkDoor"
	_remove_defeated_effigies()
	call_deferred("_remove_defeated_effigies")

func _remove_defeated_effigies() -> void :
	if effigy_limbs.visible and Util.has_defeated_surgeon():
		effigy_limbs.hide()
		door_altar.destination_scene = ""
	if effigy_embryo.visible and Util.has_defeated_madness():
		effigy_embryo.hide()
		door_altar.destination_scene = ""
	if effigy_toy.visible and Util.has_defeated_trio():
		effigy_toy.hide()
		door_altar.destination_scene = ""
	_sync_player_altar_effigy()
	_sync_door_light()




func _sync_player_altar_effigy() -> void :
	var p = Util.Player()
	if !is_instance_valid(p):
		return
	if effigy_limbs.visible:
		p._altar_effigy = "effigy_limbs"
	elif effigy_toy.visible:
		p._altar_effigy = "effigy_toy"
	elif effigy_embryo.visible:
		p._altar_effigy = "effigy_embryo"
	else:
		p._altar_effigy = ""



func _sync_door_light() -> void :
	var light: = door_altar.get_node_or_null("OmniLight3D") as Node3D
	if light:
		light.visible = effigy_limbs.visible or effigy_toy.visible or effigy_embryo.visible

func _has_required_tributes() -> bool:
	return Util.Player().has_item("homunculus1")\
	and Util.Player().has_item("homunculus2")\
	and Util.Player().has_item("homunculus3")

func _insert_embryo_effigy() -> void :
	effigy_embryo.show()
	Util.Player().remove_item("effigy_embryo")
	Util.multiple_messages([L10n.tr_prop("prop_dark_altar_inserted_embryo")], false)
	Util.play_sound(sound_inserted)
	door_altar.destination_scene = "res://scenes/cave/arena_descension.tscn"
	door_altar.destination_scene_door_path = "Entrance"

# World state is applied only by the bounded host transaction. Generic client
# deltas must not re-open an already claimed slot or overwrite a newer commit.
func mp_syncs_itself() -> bool: return true

func coop_kind() -> int:
	if effigy_limbs.visible: return EffigyType.LIMBS
	if effigy_toy.visible: return EffigyType.TOY
	if effigy_embryo.visible: return EffigyType.EMBRYO
	return EffigyType.NONE

func coop_defeated(kind: int) -> bool:
	if kind == EffigyType.LIMBS: return Util.has_defeated_surgeon()
	if kind == EffigyType.TOY: return Util.has_defeated_trio()
	if kind == EffigyType.EMBRYO: return Util.has_defeated_madness()
	return false

func coop_apply(kind: int) -> void:
	load_vars({"_inserted_effigy": kind})

func coop_insert_feedback(kind: int) -> void:
	var key := "prop_dark_altar_inserted_limbs" if kind == EffigyType.LIMBS else "prop_dark_altar_inserted_toy" if kind == EffigyType.TOY else "prop_dark_altar_inserted_embryo"
	Util.multiple_messages([L10n.tr_prop(key)], false)
	Util.play_sound(sound_inserted)

func _coop_command(command: String) -> void:
	var kind := EffigyType.NONE
	if command == "insert_limbs_effigy": kind = EffigyType.LIMBS
	elif command == "insert_toy_effigy": kind = EffigyType.TOY
	elif command in ["insert_embryo_effigy", "insert_embryo_effigy_confirmed"]: kind = EffigyType.EMBRYO
	if kind == EffigyType.NONE: return
	var current: int = coop_kind()
	if current != _coop_menu_kind or (current != EffigyType.NONE and current != kind):
		_coop_service.notice("changed")
		return
	if kind == EffigyType.EMBRYO and current == EffigyType.NONE and command != "insert_embryo_effigy_confirmed" and not _has_required_tributes():
		Util.multiple_messages([L10n.tr_prop("prop_dark_altar_missing_tributes") % str(G.COLOR_ITEM_KEY_ITEM), L10n.tr_prop("prop_dark_altar_insert_anyway")], true, [event_embryo_effigy_confirm, null])
		return
	_coop_service.request(kind, current == kind)
