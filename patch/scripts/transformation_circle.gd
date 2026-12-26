extends Node3D
class_name TransformationCircle

enum Symbol{
	NONE, 
	VERDIGRIS, 
	AETHER, 
	SULFUR, 
	LUNA, 
	SALT, 
}
@export var pre_drawn_symbol: Symbol
@export var luna_target_main: TransformationCircle
var _luna_target_back: TransformationCircle
var _luna_target_back_path: String = ""
var event_draw: EventEmit
var event_emit_save_game: EventEmit
var event_open_storage: EventEmit
const CIRCLE_REMINDER_ENABLED: bool = true
const CIRCLE_REMINDER_PATH: String = "res://scripts/effects/circle_reminder.gd"
const CIRCLE_REMINDER_READY_GRACE: float = 1.5
var _reminder_armed: bool = false
var touched: bool = false

var event_luna_touch: EventEmit
var event_attune: EventEmit
var event_attune_confirm: EventEmit
var event_erase: EventEmit
var event_erase_confirm: EventEmit
var event_sulfur_shop: EventShop
var drawn_symbol: Symbol = Symbol.NONE
static var sound_draw: AudioStream = load("res://sounds/player/draw.ogg")
static var sound_drawn: AudioStream = load("res://sounds/player/drawn.ogg")




static var sound_erase: AudioStream = load("res://sounds/items/glass_shard_hit1.wav")

const ERASE_ITEM: String = "tear_drop"
const SULFUR_SHOP_ENABLED: bool = false
const SulfurShop: = preload("res://scripts/sulfur_shop.gd")


const SALT_AUTOSAVE_ENABLED: bool = false
const SaltAutosave: = preload("res://scripts/salt_autosave.gd")



var _sulfur_stock: Dictionary = {}

var _sulfur_attune_events: Dictionary[Symbol, EventEmit] = {}




@onready var symbols: Dictionary[Symbol, Node] = {
	Symbol.AETHER: $Symbols / AETHER, 
	Symbol.VERDIGRIS: $Symbols / VERDIGRIS, 
	Symbol.SULFUR: $Symbols / SULFUR, 
	Symbol.LUNA: $Symbols / LUNA, 
	Symbol.SALT: $Symbols / SALT, 
}
@onready var area_effect: Area3D = $AreaEffect
var _effect_cooldown: float = 0.0



const SALT_DRAW_RESTORE_RATIO: float = 0.5
const SULFUR_DRAW_RESTORE_RATIO: float = 0.5
const SALT_AILMENTS: Array[G.StatusEffect] = [
	G.StatusEffect.BLEEDING, 
	G.StatusEffect.POISONED, 
	G.StatusEffect.ASPHYXIATION, 
	G.StatusEffect.PARALYSIS, 
	G.StatusEffect.DYSPNEA, 
	G.StatusEffect.NAUSEA, 
	G.StatusEffect.BURNING, 
	G.StatusEffect.MUTILATED, 
]
const SULFUR_AILMENTS: Array[G.StatusEffect] = [
	G.StatusEffect.PSYCHOSIS, 
	G.StatusEffect.DEPRESSION, 
]

static var symbol_name_to_enum: Dictionary[String, Symbol] = {
	"VERDIGRIS": Symbol.VERDIGRIS, 
	"AETHER": Symbol.AETHER, 
	"SULFUR": Symbol.SULFUR, 
	"LUNA": Symbol.LUNA, 
	"SALT": Symbol.SALT, 
}

static var symbol_icon_paths: Dictionary[Symbol, String] = {
	Symbol.VERDIGRIS: "res://resources/textures/alchemy/symbol_verdigris.png", 
	Symbol.AETHER: "res://resources/textures/alchemy/symbol_aether.png", 
	Symbol.SULFUR: "res://resources/textures/alchemy/symbol_sulfur.png", 
	Symbol.LUNA: "res://resources/textures/alchemy/symbol_luna.png", 
	Symbol.SALT: "res://resources/textures/alchemy/symbol_salt.png", 
}

func _ready() -> void :
	if pre_drawn_symbol != Symbol.NONE:
		drawn_symbol = pre_drawn_symbol
		set_state()
	add_to_group("Persist")
	add_to_group("TransformationCircle")
	if CIRCLE_REMINDER_ENABLED:
		area_effect.body_entered.connect(_on_area_effect_body_entered)
		get_tree().create_timer(CIRCLE_REMINDER_READY_GRACE, false, true).timeout.connect(_arm_reminder)
		load(CIRCLE_REMINDER_PATH).prepare_icons()
	event_draw = EventEmit.new()
	event_draw.emit_string = "draw"
	event_draw.target = self
	event_draw.persist = false
	event_emit_save_game = EventEmit.new()
	event_emit_save_game.target = self
	event_emit_save_game.emit_string = "save_game"
	event_emit_save_game.persist = false
	event_open_storage = EventEmit.new()
	event_open_storage.target = self
	event_open_storage.emit_string = "open_storage"
	event_open_storage.persist = false
	event_luna_touch = EventEmit.new()
	event_luna_touch.target = self
	event_luna_touch.emit_string = "luna_touch"
	event_luna_touch.persist = false
	event_attune = EventEmit.new()
	event_attune.target = self
	event_attune.emit_string = "attune"
	event_attune.persist = false
	event_attune_confirm = EventEmit.new()
	event_attune_confirm.target = self
	event_attune_confirm.emit_string = "attune_confirm"
	event_attune_confirm.persist = false
	event_erase = EventEmit.new()
	event_erase.target = self
	event_erase.emit_string = "erase"
	event_erase.persist = false
	event_erase_confirm = EventEmit.new()
	event_erase_confirm.target = self
	event_erase_confirm.emit_string = "erase_confirm"
	event_erase_confirm.persist = false
	event_sulfur_shop = EventShop.new()
	event_sulfur_shop.shop_items = _sulfur_stock
	event_sulfur_shop.shop_owner = self
	event_sulfur_shop.currency = EventShop.SANITY



	add_child(event_draw)
	add_child(event_emit_save_game)
	add_child(event_open_storage)
	add_child(event_luna_touch)
	add_child(event_attune)
	add_child(event_attune_confirm)
	add_child(event_erase)
	add_child(event_erase_confirm)
	add_child(event_sulfur_shop)

func emit(s: String) -> void :
	if !Util.Player().alive():
		return
	if s.begins_with("sulfur_attune_to_"):
		_attune_to(symbol_name_to_enum[s.trim_prefix("sulfur_attune_to_")])
		return
	match s:
		"touch":
			touched = true
			if CIRCLE_REMINDER_ENABLED:
				load(CIRCLE_REMINDER_PATH).show_from(self, true)
			if drawn_symbol != Symbol.NONE:
				var message: String = ""
				var triggers: Array[Event] = []
				var names: Array[String] = []
				match drawn_symbol:
					Symbol.VERDIGRIS:
						triggers = [event_emit_save_game]
						names = [L10n.tr_msg("Save Game")]
					Symbol.AETHER:
						triggers = [event_open_storage]
						names = [L10n.tr_msg("Access Storage")]
					Symbol.SALT:
						message = L10n.tr_msg("tc_salt_touch")
					Symbol.LUNA:
						triggers = [event_luna_touch]
						names = [L10n.tr_msg("Teleport")]
					Symbol.SULFUR:
						if ensure_sulfur_stock():
							triggers = [event_sulfur_shop]
							names = [tr("Trade")]
						else:
							message = L10n.tr_msg("tc_no_more_symbols")


				triggers.append(event_attune)
				names.append(L10n.tr_msg("Attune"))
				if can_erase():
					triggers.append(event_erase)
					names.append(L10n.tr_msg("tc_erase"))
				if triggers.is_empty():
					Util.simple_message(message)
					return
				triggers.append(null)
				names.append(L10n.tr_msg("Done"))
				Util.multiple_messages([message], true, triggers, names)
				return
			if Util.Player().alchemy_symbols.size() <= 0:
				Util.multiple_messages([L10n.tr_msg("tc_empty_0"), L10n.tr_msg("tc_empty_1"), L10n.tr_msg("tc_empty_2")])
				return
			if !Util.Player().has_item("powder_crimson"):
				Util.simple_message(L10n.tr_msg("tc_no_powder"))
				return
			Util.multiple_messages([L10n.tr_msg("tc_draw_prompt")], true, [event_draw, null])
		"draw":
			Util.Player().set_interacting_with_transformation_circle(self)

		"save_game":
			if Util.Player()._dead:
				Util.simple_message(L10n.tr_msg("tc_dead_no_save"))
				return
			Util.Player().hud.save_screen.show()
			Cursor.set_mode(Cursor.MODE_VISIBLE)
			Util.Player().freeze()

		"open_storage":
			Util.open_external_storage()

		"luna_touch":





			var current_scene_name = Util.get_simple_filename(Util.World())
			if current_scene_name == "dark_room" and Util.Player().has_item("flower_brooch"):
				_luna_teleport_to_scene("res://scenes/flower_field/flower_field.scn")
				return
			if current_scene_name == "flower_field":
				_luna_teleport_to_scene("res://scenes/abyss/dark_room.scn")
				return
			Util.Player().freeze()
			Util.screen_fade_in_out()
			if luna_target_main:
				Util.timer(Util.Player(), 0.5, 
					func():
						Util.Player().global_position = luna_target_main.global_position
						Util.Player().coop_remember_luna_return(self, luna_target_main)
						luna_target_main._luna_target_back = self
						luna_target_main._luna_target_back_path = str(get_path())
				)
			else:
				Util.timer(Util.Player(), 0.5, 
					func():
						var target = _resolve_luna_back_target()
						if !target:
							return
						Util.Player().global_position = target.global_position
				)
			Util.timer(Util.Player(), 0.6, func(): Util.Player().unfreeze())

		"attune":
			if drawn_symbol == Symbol.NONE:
				return
			if !_can_attune():
				Util.simple_message(L10n.tr_msg("tc_attune_unknown"))
				return
			if Util.Player().last_drawn_symbol == drawn_symbol:
				Util.simple_message(L10n.tr_msg("tc_currently_attuned"))
				return
			Util.multiple_messages([L10n.tr_msg("tc_attune_cost_prompt")], true, [event_attune_confirm, null], [L10n.tr_msg("Yes"), L10n.tr_msg("No")])
		"attune_confirm":
			if !_can_attune():
				return
			if !Util.Player().has_item("powder_crimson"):
				Util.simple_message(L10n.tr_msg("tc_no_powder_attune"))
				return
			Util.Player().remove_item("powder_crimson")
			_attune_to(drawn_symbol)

		"erase":
			if can_erase():
				Util.multiple_messages([L10n.tr_msg("tc_erase_prompt")], true, [event_erase_confirm, null], [L10n.tr_msg("Yes"), L10n.tr_msg("No")])
		"erase_confirm":
			if can_erase():
				erase_symbol()
func _attune_to(symbol: Symbol) -> void :
	Util.Player().last_drawn_symbol = symbol
	Util.Player().sync_orb_stat_caps()
	Util.screen_fade_in_out()
	Util.timer(self, 1.0, func(): Util.simple_message(L10n.tr_msg("tc_attuned_success")))

func _on_area_effect_body_entered(body: Node3D) -> void:
	if body == Util.Player() and _reminder_armed:
		load(CIRCLE_REMINDER_PATH).show_from(self)

func _arm_reminder() -> void:
	_reminder_armed = true

func _can_attune() -> bool:
	return drawn_symbol != Symbol.NONE and Util.Player().alchemy_symbols.has(drawn_symbol)

func set_state() -> void :
	if drawn_symbol == Symbol.NONE:
		_show_blank()
		return
	for symbol in symbols.values():
		symbol.hide()
	symbols[drawn_symbol].show()

# Runtime only. A circle may be erased and redrawn with the same symbol.
var _circle_revision := 0

func finish_selection(selected_symbol: Symbol, revision: int) -> void:
	if revision == _circle_revision and drawn_symbol == Symbol.NONE:
		draw_symbol(selected_symbol)

func draw_symbol(selected_symbol) -> void :
	if selected_symbol == Symbol.NONE or not symbols.has(selected_symbol):
		return
	drawn_symbol = selected_symbol
	if drawn_symbol == Symbol.AETHER and Util.get_simple_filename(Util.World()).begins_with("venue"):
		drawn_symbol = Symbol.NONE
		Util.simple_message(L10n.tr_msg("tc_no_draw_here"))
		return
	_circle_revision += 1
	var drawing := _circle_revision
	Util.screen_fade_in()
	Util.Player().freeze()
	Util.play_sound(sound_draw)
	Util.Player().remove_item("powder_crimson")
	# Only the player actually paying for this draw becomes attuned.
	var actor := Util.Player()
	var epoch := actor._coop_death_epoch
	actor.last_drawn_symbol = drawn_symbol
	actor.sync_orb_stat_caps()
	actor._sulfur_cloak_survive_cooldown = 0.0
	Util.timer(self, 1.6, 
		func():
			Util.screen_fade_out()
			set_state()
	)
	Util.timer(self, 1.8, 
		func():
			# Keep the paid world change, but never apply personal effects to a
			# downed, revived or replaced player.
			if not is_instance_valid(actor) or not actor.action_still_active(epoch): return
			Util.play_sound(sound_drawn)
			actor.unfreeze()






			# Finish the animation, but don't award a replacement symbol's effect.
			if drawing != _circle_revision: return
			var attunement_text: String = Util.Player().take_attunement_explanation(drawn_symbol)
			var pages: Array[String] = []
			var page_end_event: Event = null
			match drawn_symbol:
				Symbol.VERDIGRIS:
					pages = [L10n.tr_msg("tc_drew_verdigris_0"), L10n.tr_msg("tc_drew_verdigris_1")]
					page_end_event = event_emit_save_game
				Symbol.SULFUR:
					Util.Player().add_sanity(int(Util.Player().MAX_SANITY * SULFUR_DRAW_RESTORE_RATIO))
					_remove_random_ailment(SULFUR_AILMENTS)
					pages = [L10n.tr_msg("tc_drew_sulfur_0"), L10n.tr_msg("tc_drew_sulfur_restore"), L10n.tr_msg("tc_drew_sulfur_1"), L10n.tr_msg("tc_drew_sulfur_2")]
					if ensure_sulfur_stock():
						pages.append(L10n.tr_msg("tc_drew_sulfur_shop"))
						pages.append(L10n.tr_msg("tc_sulfur_shop_ends_restore"))
						page_end_event = event_sulfur_shop
				Symbol.AETHER:
					pages = [L10n.tr_msg("tc_drew_aether_0"), L10n.tr_msg("tc_drew_aether_1")]
				Symbol.LUNA:
					pages = [L10n.tr_msg("tc_drew_luna_0"), L10n.tr_msg("tc_drew_luna_1")]
				Symbol.SALT:
					Util.Player().heal(Util.Player().MAX_HEALTH * SALT_DRAW_RESTORE_RATIO)
					_remove_random_ailment(SALT_AILMENTS)
					pages = [L10n.tr_msg("tc_drew_salt_0"), L10n.tr_msg("tc_drew_salt_1"), L10n.tr_msg("tc_drew_salt_2")]
					if SaltAutosave.start(Util.Player()):
						pages.append(L10n.tr_msg("tc_drew_salt_autosave"))
			if attunement_text != "":
				pages.append(attunement_text)
			Util.multiple_messages(pages, false, [], [], page_end_event)
	)





func can_erase() -> bool:
	return pre_drawn_symbol == Symbol.NONE and drawn_symbol != Symbol.NONE and Util.Player().has_item(ERASE_ITEM)


func erase_symbol() -> void :
	var actor := Util.Player()
	var epoch := actor._coop_death_epoch
	actor.remove_item(ERASE_ITEM)
	Util.Player().freeze()
	Util.play_sound(sound_erase)
	Util.screen_fade_in()
	_forget_symbol()
	Util.timer(self, 1.0,
		func():
			Util.screen_fade_out()
			_show_blank()
	)
	Util.timer(self, 1.2,
		func():
			if not is_instance_valid(actor) or not actor.action_still_active(epoch): return
			actor.unfreeze()
			Util.simple_message(L10n.tr_msg("tc_erased"))
	)

func _forget_symbol() -> void :
	_circle_revision += 1
	drawn_symbol = Symbol.NONE
	_effect_cooldown = 0.0
	_sulfur_stock.clear()


func _show_blank() -> void :
	if drawn_symbol != Symbol.NONE:
		return
	for symbol in symbols.values():
		symbol.hide()

func ensure_sulfur_stock() -> bool:
	if not SULFUR_SHOP_ENABLED or drawn_symbol != Symbol.SULFUR or pre_drawn_symbol != Symbol.NONE:
		return false
	if _sulfur_stock.is_empty():
		var items: Array = SulfurShop.roll(Util.Player().sulfur_shops_opened, _available_sulfur_services())
		Util.Player().sulfur_shops_opened += 1
		_set_sulfur_stock(items.map( func(item_name): return [item_name, 1]))
	return not _sulfur_stock.is_empty()




func _set_sulfur_stock(items: Array) -> void :
	_sulfur_stock.clear()
	for entry in items:
		var item_name: = str(entry[0])
		if SulfurShop.price_of(item_name) > 0:
			_sulfur_stock[item_name] = {"price": SulfurShop.price_of(item_name), "limit": int(entry[-1])}

func _sulfur_stock_list() -> Array:
	var items: Array = []
	for item_name in _sulfur_stock:
		items.append([item_name, _sulfur_stock[item_name]["limit"]])
	return items


func _available_sulfur_services() -> Array[String]:
	var drawn_here: = {}
	for circle in get_tree().get_nodes_in_group("TransformationCircle"):
		if not circle.is_queued_for_deletion():
			drawn_here[circle.drawn_symbol] = true
	var available: Array[String] = []
	for service in SulfurShop.SERVICES:
		var symbol: Symbol = symbol_name_to_enum.get(SulfurShop.SERVICES[service]["symbol"], Symbol.NONE)
		if symbol != Symbol.NONE and drawn_here.has(symbol):
			continue

		if service == "sulfur_storage" and Util.get_simple_filename(Util.World()).begins_with("venue"):
			continue

		if service == "sulfur_attune" and Util.Player().alchemy_symbols.size() < 2:
			continue
		available.append(service)
	return available


func _has_sulfur_traded() -> bool:
	return SULFUR_SHOP_ENABLED and _sulfur_stock.values().any( func(entry): return entry["limit"] <= 0)

func _symbols_to_attune() -> Array[Symbol]:
	var choices: Array[Symbol] = []
	for symbol in Util.Player().alchemy_symbols:
		if symbol != Util.Player().last_drawn_symbol:
			choices.append(symbol)
	return choices


func can_buy_shop_item(item_name: String) -> bool:
	var player = Util.Player()
	match item_name:
		"sulfur_heal":
			if player.get_health() >= player.MAX_HEALTH and not SALT_AILMENTS.any( func(a): return player.has_status_effect(a)):
				Util.simple_message(L10n.tr_msg("tc_sulfur_heal_not_needed"))
				return false
		"sulfur_attune":
			if _symbols_to_attune().is_empty():
				Util.simple_message(L10n.tr_msg("tc_currently_attuned"))
				return false
	return true



func on_buy_shop_item(item_name: String) -> void :
	match item_name:
		"sulfur_save":
			emit("save_game")
		"sulfur_storage":
			emit("open_storage")
		"sulfur_heal":
			Util.Player().heal(Util.Player().MAX_HEALTH * SALT_DRAW_RESTORE_RATIO)
			_remove_random_ailment(SALT_AILMENTS)
			Util.simple_message(L10n.tr_msg("tc_sulfur_healed"))
		"sulfur_attune":
			var choices: = _symbols_to_attune()
			if choices.size() == 1:
				_attune_to(choices[0])
				return

			var events: Array[Event] = []
			var names: Array[String] = []
			for symbol in choices:
				var symbol_name: String = symbol_name_to_enum.find_key(symbol)
				if not _sulfur_attune_events.has(symbol):
					var event: = EventEmit.new()
					event.target = self
					event.emit_string = "sulfur_attune_to_" + symbol_name
					event.persist = false
					add_child(event)
					_sulfur_attune_events[symbol] = event
				events.append(_sulfur_attune_events[symbol])
				names.append(L10n.tr_msg("tc_symbol_name_" + symbol_name.to_lower()))
			Util.multiple_messages([L10n.tr_msg("tc_sulfur_attune_prompt")], true, events, names)


func update_shop(item_name: String, new_limit: int) -> void :
	if _sulfur_stock.has(item_name):
		_sulfur_stock[item_name]["limit"] = new_limit


static func salt_circle_under_player() -> TransformationCircle:
	var player = Util.Player()


	if not Util.is_valid(player) or not player.is_inside_tree():
		return null
	for circle in player.get_tree().get_nodes_in_group("TransformationCircle"):
		if circle.is_queued_for_deletion():
			continue
		if circle.drawn_symbol == Symbol.SALT and circle.area_effect.overlaps_body(player):
			return circle
	return null


func _remove_random_ailment(ailments: Array[G.StatusEffect]) -> void :
	var active: = ailments.filter( func(a): return Util.Player().has_status_effect(a))
	if not active.is_empty():
		Util.Player().set_status_effect(active.pick_random(), false)

func _process(delta: float) -> void :
	if drawn_symbol != Symbol.SULFUR and drawn_symbol != Symbol.SALT:
		return

	var player = Util.Player()
	if not Util.is_valid(player) or not player.is_inside_tree():
		return
	if drawn_symbol == Symbol.SULFUR:
		if _effect_cooldown > 0:
			_effect_cooldown -= delta
		if _effect_cooldown <= 0 and player.get_sanity() <= 50 and area_effect.overlaps_body(player) and not _has_sulfur_traded():
			_effect_cooldown = 0.2
			player.add_sanity(1)
	if drawn_symbol == Symbol.SALT:
		if _effect_cooldown > 0:
			_effect_cooldown -= delta
		if _effect_cooldown <= 0 and player.get_health() <= 25 and area_effect.overlaps_body(player):
			_effect_cooldown = 0.2
			player.heal(1)

func _luna_teleport_to_scene(scene_path: String) -> void :
	Util.Player().freeze()
	Util.screen_fade_in()
	Util.timer(Util.Player(), 0.6, 
		func():
			if !Util.Player().alive():
				Util.screen_fade_out()
				Util.Player().unfreeze()
				return
			Util.pending_luna_teleport = true
			Util.change_to_scene(scene_path)
	)

func _resolve_luna_back_target() -> TransformationCircle:
	var player = Util.Player()
	if player != null:
		var personal: TransformationCircle = player.coop_luna_return_target(self)
		if personal != null: return personal
	var session = get_node_or_null("/root/MPSession")
	if session == null or (not session._host_lost and (not session.is_online() or multiplayer.is_server())):
		# A disconnected client is not a solo session during the3s host-loss exit.
		# The host owns the original world checkpoint, so its legacy path stays
		# compatible. A guest must never adopt that host-only path as personal history.
		if _luna_target_back and is_instance_valid(_luna_target_back):
			return _luna_target_back
		if _luna_target_back_path != "":
			var node = get_node_or_null(_luna_target_back_path)
			if node is TransformationCircle:
				_luna_target_back = node
				return _luna_target_back

	var candidates: Array[TransformationCircle] = []
	for node in get_tree().get_nodes_in_group("Persist"):
		if node is TransformationCircle and node.luna_target_main != null and node != self:
			candidates.append(node)
	if candidates.is_empty():
		return self
	return candidates[randi() % candidates.size()]

var statless = false
func save_vars(node_data) -> void :
	if pre_drawn_symbol != Symbol.NONE:
		if pre_drawn_symbol == Symbol.LUNA:
			node_data["luna_target_back_path"] = _luna_target_back_path
		node_data["touched"] = touched
		return
	node_data["drawn_symbol"] = drawn_symbol
	if not _sulfur_stock.is_empty():
		node_data["sulfur_stock"] = _sulfur_stock_list()

func load_vars(node_data) -> void :
	if pre_drawn_symbol != Symbol.NONE:
		touched = bool(node_data.get("touched", false))
		if pre_drawn_symbol == Symbol.LUNA and node_data.has("luna_target_back_path"):
			_luna_target_back_path = node_data["luna_target_back_path"]
			_luna_target_back = null
		return

	drawn_symbol = int(node_data.get("drawn_symbol", Symbol.NONE)) as Symbol
	_set_sulfur_stock(node_data.get("sulfur_stock", []))
	set_state()
