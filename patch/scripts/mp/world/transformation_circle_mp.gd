








extends TransformationCircle

const MPSession: = preload("res://scripts/mp/session/mp_session.gd")
const TravelConfirm: = preload("res://scripts/mp/world/travel_confirm.gd")

var _claimed_by: = 0
var _claim_symbol := Symbol.NONE
var _waiting_symbol := Symbol.NONE
var _waiting_revision := -1
var _erasing := false
var _waiting_erase := false
var _menu_revision := -1
var _confirm_revision := -1
var _confirmation := ""
var _mp_travel_ok: = false

func _session() -> Node:
	return MPSession.current()

func _ready() -> void :
	super ()


	MPSession.get_session(get_tree()).peer_entered_scene.connect(_on_peer_entered_scene)
	add_to_group("CoopInventoryTransactions")
	multiplayer.peer_disconnected.connect(_peer_left)

func _peer_left(id: int) -> void:
	if _claimed_by == id:
		_claimed_by = 0
		_erasing = false
		_claim_symbol = Symbol.NONE
	if id == 1:
		_waiting_erase = false
		_waiting_symbol = Symbol.NONE
		_waiting_revision = -1

func is_busy() -> bool:
	return _claimed_by != 0 or _waiting_erase or _waiting_revision >= 0

func _changing_scene_or_saving() -> bool:
	var saves = _session().get_node("MPSaves")
	return saves.saving() or saves.loading() or _session()._group_reloading or not str(_session()._net_transition).is_empty()

func _changed_notice() -> void:
	Util.simple_message("法阵状态已变化或正在使用，请重新交互。" if TranslationServer.get_locale().begins_with("zh") else "The circle changed or is in use. Interact again.")

func emit(action) -> void:
	var s = _session()
	if s == null or not s.is_online():
		super(action)
		return
	if action == "touch":
		_menu_revision = _circle_revision
		_confirmation = ""
	elif action in ["erase_confirm", "attune_confirm"]:
		var valid: bool = action == _confirmation and _confirm_revision == _circle_revision
		_confirmation = ""
		if not valid:
			_changed_notice()
			return
	elif action in ["save_game", "open_storage", "luna_touch", "draw", "attune", "erase"]:
		if _menu_revision >= 0 and _menu_revision != _circle_revision:
			_changed_notice()
			return
	if action in ["erase", "attune"]:
		_confirm_revision = _circle_revision
		_confirmation = str(action) + "_confirm"
	if action == "open_storage" and drawn_symbol != Symbol.AETHER: return
	if action == "luna_touch" and drawn_symbol != Symbol.LUNA: return
	if action == "save_game":
		if drawn_symbol != Symbol.VERDIGRIS or Util.Player() == null or Util.Player()._dead: return
		s.get_node("MPSaves").set_altar_source(self)
	super(action)

func finish_selection(selected_symbol: Symbol, revision: int) -> void:
	# A second blank after draw + erase is a different choice, too.
	if revision != _circle_revision:
		_changed_notice()
		return
	super(selected_symbol, revision)

func _can_draw(symbol: int) -> bool:
	var p := Util.Player()
	return symbols.has(symbol) and pre_drawn_symbol == Symbol.NONE and drawn_symbol == Symbol.NONE \
		and p != null and p.alive() and p._count_in_bag("powder_crimson") > 0 and not _changing_scene_or_saving()

func draw_symbol(selected_symbol) -> void:
	if selected_symbol == Symbol.NONE: return
	var s := _session()
	if s == null or not s.is_online():
		super(selected_symbol)
		return
	if is_busy() or not _can_draw(selected_symbol):
		_changed_notice()
		return
	if multiplayer.is_server():
		_draw_granted(selected_symbol)
	elif 1 in s.peers_in_scene():
		_waiting_symbol = selected_symbol
		_waiting_revision = _circle_revision
		s.host_rpc(self, "_req_draw", [int(selected_symbol), _waiting_revision])
	else:
		_changed_notice()

@rpc("any_peer", "call_remote", "reliable")
func _req_draw(symbol: int, revision: int) -> void:
	if not multiplayer.is_server(): return
	var from := multiplayer.get_remote_sender_id()
	var ok: bool = from in _session().peers_in_scene() and symbols.has(symbol) and pre_drawn_symbol == Symbol.NONE \
		and revision == _circle_revision and drawn_symbol == Symbol.NONE and not is_busy() and not _changing_scene_or_saving()
	if ok:
		_claimed_by = from
		_claim_symbol = symbol as Symbol
	_draw_result.rpc_id(from, symbol, revision, ok)

@rpc("authority", "call_remote", "reliable")
func _draw_result(symbol: int, revision: int, ok: bool) -> void:
	var pending := revision == _waiting_revision and symbol == _waiting_symbol
	if pending:
		_waiting_revision = -1
		_waiting_symbol = Symbol.NONE
	if not ok or not pending or revision != _circle_revision or not _can_draw(symbol):
		if ok: _session().host_rpc(self, "_report_drawn", [symbol, revision, false])
		_changed_notice()
		return
	_draw_granted(symbol as Symbol)

func _draw_granted(symbol: Symbol) -> void:
	var revision := _circle_revision
	super.draw_symbol(symbol)
	var paid := drawn_symbol == symbol and _circle_revision == revision + 1
	if not multiplayer.is_server():
		_session().host_rpc(self, "_report_drawn", [int(symbol), revision, paid])
	if not paid: return
	_menu_revision = _circle_revision
	if multiplayer.is_server():
		_session().scene_rpc(self, "_net_drawn", [int(symbol), _circle_revision])
		ensure_sulfur_stock()

@rpc("any_peer", "call_remote", "reliable")
func _report_drawn(symbol: int, revision: int, paid: bool) -> void:
	if not multiplayer.is_server(): return
	var from := multiplayer.get_remote_sender_id()
	if from != _claimed_by or _erasing or symbol != _claim_symbol or revision != _circle_revision: return
	_claimed_by = 0
	_claim_symbol = Symbol.NONE
	if not paid: return
	_circle_revision += 1
	_show_drawn(symbol as Symbol)
	for id in _session().peers_in_scene():
		if id != from:
			_net_drawn.rpc_id(id, symbol, _circle_revision)
	ensure_sulfur_stock()

@rpc("authority", "call_remote", "reliable")
func _net_drawn(symbol: int, revision: int) -> void :
	if revision < _circle_revision: return
	_circle_revision = revision
	_show_drawn(symbol as Symbol)



func _show_drawn(symbol: Symbol) -> void :
	if drawn_symbol == symbol:
		return
	print("TransformationCircleMP: a teammate drew symbol %d here" % symbol)
	drawn_symbol = symbol
	set_state()

func _can_pay() -> bool:
	var p = Util.Player()
	return p != null and p.alive() and can_erase() and p._count_in_bag(ERASE_ITEM) > 0

func erase_symbol() -> void:
	var s := _session()
	if s == null or not s.is_online():
		super()
		return
	if not _can_pay() or is_busy() or _changing_scene_or_saving():
		_changed_notice()
		return
	if multiplayer.is_server():
		super()
		s.scene_rpc(self, "_net_erased", [_circle_revision])
	elif 1 in s.peers_in_scene():
		_waiting_erase = true
		s.host_rpc(self, "_req_erase", [int(drawn_symbol), _circle_revision])

# Reserve the original revision until the actor rechecks and pays. A denied
# request, missing item or disconnect leaves the shared circle untouched.
@rpc("any_peer", "call_remote", "reliable")
func _req_erase(expected: int, revision: int) -> void:
	if not multiplayer.is_server(): return
	var sender := multiplayer.get_remote_sender_id()
	var ok: bool = sender in _session().peers_in_scene() and expected == drawn_symbol and revision == _circle_revision and drawn_symbol != Symbol.NONE \
		and pre_drawn_symbol == Symbol.NONE and not is_busy() and not _changing_scene_or_saving()
	if ok:
		_claimed_by = sender
		_erasing = true
	_erase_result.rpc_id(sender, revision, ok)

@rpc("authority", "call_remote", "reliable")
func _erase_result(revision: int, ok: bool) -> void:
	var paid := ok and _waiting_erase and revision == _circle_revision and _can_pay()
	_waiting_erase = false
	if paid:
		super.erase_symbol()
	else:
		_changed_notice()
	if ok: _session().host_rpc(self, "_report_erased", [revision, paid])

@rpc("any_peer", "call_remote", "reliable")
func _report_erased(revision: int, paid: bool) -> void:
	if not multiplayer.is_server() or not _erasing or multiplayer.get_remote_sender_id() != _claimed_by: return
	_claimed_by = 0
	_erasing = false
	if not paid or revision != _circle_revision: return
	_forget_symbol()
	_show_blank()
	_session().scene_rpc(self, "_net_erased", [_circle_revision])

@rpc("authority", "call_remote", "reliable")
func _net_erased(revision: int) -> void:
	if revision < _circle_revision: return
	if drawn_symbol != Symbol.NONE:
		_forget_symbol()
	_show_blank()
	_circle_revision = revision

func _on_peer_entered_scene(id: int) -> void:
	if not multiplayer.is_server(): return
	if drawn_symbol == Symbol.NONE:
		_net_erased.rpc_id(id, _circle_revision)
	else:
		_net_drawn.rpc_id(id, int(drawn_symbol), _circle_revision)
		if ensure_sulfur_stock():
			_net_sulfur_stock.rpc_id(id, _sulfur_stock_list())

func ensure_sulfur_stock() -> bool:
	var s: = _session()
	if s == null or not s.is_online():
		return super ()
	if not SULFUR_SHOP_ENABLED or drawn_symbol != Symbol.SULFUR or pre_drawn_symbol != Symbol.NONE:
		return false
	if not multiplayer.is_server():
		return not _sulfur_stock.is_empty()
	var before: = _sulfur_stock_list()
	var stocked: = super ()
	if _sulfur_stock_list() != before:
		s.scene_rpc(self, "_net_sulfur_stock", [_sulfur_stock_list()])
	return stocked

@rpc("authority", "call_remote", "reliable")
func _net_sulfur_stock(items: Array) -> void :
	_set_sulfur_stock(items)
	_reopen_sulfur_shop()



func update_shop(item_name: String, new_limit: int) -> void :
	super (item_name, new_limit)
	var s: = _session()
	if s and s.is_online():
		s.scene_rpc(self, "_net_sulfur_bought", [item_name])

@rpc("any_peer", "call_remote", "reliable")
func _net_sulfur_bought(item_name: String) -> void :
	if _sulfur_stock.has(item_name):
		super.update_shop(item_name, maxi(0, int(_sulfur_stock[item_name]["limit"]) - 1))
		_reopen_sulfur_shop()


func _reopen_sulfur_shop() -> void :
	var hud = Util.HUD()
	if hud and hud.is_shop_open() and hud._shop_owner == self:
		hud.toggle_shop()
		hud.toggle_shop()

func _luna_teleport_to_scene(scene_path: String) -> void :
	if _mp_travel_ok or not TravelConfirm.needed():
		_mp_travel_ok = false
		super (scene_path)
		return
	TravelConfirm.ask(self, func():
		_mp_travel_ok = true
		_luna_teleport_to_scene(scene_path)
	)
