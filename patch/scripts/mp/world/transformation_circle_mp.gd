








extends TransformationCircle

const MPSession: = preload("res://scripts/mp/session/mp_session.gd")
const TravelConfirm: = preload("res://scripts/mp/world/travel_confirm.gd")

var _claimed_by: = 0
var _mp_travel_ok: = false

func _session() -> Node:
	return MPSession.current()

func _ready() -> void :
	super ()


	MPSession.get_session(get_tree()).peer_entered_scene.connect(_on_peer_entered_scene)
	multiplayer.peer_disconnected.connect( func(id): if _claimed_by == id: _claimed_by = 0)

func emit(action) -> void:
	var s = _session()
	if action == "save_game" and s != null and s.is_online():
		if drawn_symbol != Symbol.VERDIGRIS or Util.Player() == null or Util.Player()._dead: return
		s.get_node("MPSaves").set_altar_source(self)
	super(action)

func draw_symbol(selected_symbol) -> void :
	var s: = _session()
	if s == null or not s.is_online() or selected_symbol == Symbol.NONE:
		super (selected_symbol)
		return
	if drawn_symbol != Symbol.NONE:
		_tell_already_drawn()
		return
	if multiplayer.is_server():
		if _claimed_by != 0:
			_tell_already_drawn()
			return
		_draw_granted(selected_symbol)
		return
	_session().host_rpc(self, "_req_draw", [int(selected_symbol)])

@rpc("any_peer", "call_remote", "reliable")
func _req_draw(symbol: int) -> void :
	if not multiplayer.is_server():
		return
	var from: = multiplayer.get_remote_sender_id()
	var ok: = drawn_symbol == Symbol.NONE and _claimed_by == 0
	if ok:
		_claimed_by = from
	print("TransformationCircleMP: draw claim by %d -> %s" % [from, ok])
	_draw_result.rpc_id(from, symbol, ok)

@rpc("authority", "call_remote", "reliable")
func _draw_result(symbol: int, ok: bool) -> void :
	if not ok or drawn_symbol != Symbol.NONE:
		_tell_already_drawn()
		return
	_draw_granted(symbol as Symbol)



func _draw_granted(symbol: Symbol) -> void :
	super.draw_symbol(symbol)
	if drawn_symbol == Symbol.NONE:

		if multiplayer.is_server():
			_claimed_by = 0
		else:
			_session().host_rpc(self, "_release_draw")
		return
	var p: = Util.Player()
	if p and p.last_drawn_symbol != drawn_symbol:
		p.last_drawn_symbol = drawn_symbol
		p.sync_orb_stat_caps()
		p._sulfur_cloak_survive_cooldown = 0.0
	print("TransformationCircleMP: drew symbol %d" % drawn_symbol)
	if multiplayer.is_server():
		_claimed_by = 0
		_session().scene_rpc(self, "_net_drawn", [int(drawn_symbol)])
		ensure_sulfur_stock()
	else:
		_session().host_rpc(self, "_report_drawn", [int(drawn_symbol)])

@rpc("any_peer", "call_remote", "reliable")
func _release_draw() -> void :
	if multiplayer.is_server() and _claimed_by == multiplayer.get_remote_sender_id():
		_claimed_by = 0

@rpc("any_peer", "call_remote", "reliable")
func _report_drawn(symbol: int) -> void :
	if not multiplayer.is_server():
		return
	var from: = multiplayer.get_remote_sender_id()
	_claimed_by = 0
	_show_drawn(symbol as Symbol)
	for id in _session().peers_in_scene():
		if id != from:
			_net_drawn.rpc_id(id, symbol)
	ensure_sulfur_stock()

@rpc("authority", "call_remote", "reliable")
func _net_drawn(symbol: int) -> void :
	_show_drawn(symbol as Symbol)



func _show_drawn(symbol: Symbol) -> void :
	if drawn_symbol == symbol:
		return
	print("TransformationCircleMP: a teammate drew symbol %d here" % symbol)
	drawn_symbol = symbol
	set_state()

func erase_symbol() -> void :
	if not can_erase() or _claimed_by != 0: return
	var s: = _session()
	if s == null or not s.is_online():
		super ()
		return
	if multiplayer.is_server():
		super ()
		s.scene_rpc(self, "_net_erased")
		return
	s.host_rpc(self, "_req_erase", [int(drawn_symbol)])

@rpc("any_peer", "call_remote", "reliable")
func _req_erase(expected: int) -> void :
	if not multiplayer.is_server():
		return
	var from: = multiplayer.get_remote_sender_id()
	if from not in _session().peers_in_scene() or expected != drawn_symbol: return
	var ok: = drawn_symbol != Symbol.NONE and pre_drawn_symbol == Symbol.NONE and _claimed_by == 0
	print("TransformationCircleMP: erase by %d -> %s" % [from, ok])
	if not ok:
		return
	_net_erased()
	for id in _session().peers_in_scene():
		if id != from:
			_net_erased.rpc_id(id)
	_erase_granted.rpc_id(from)

@rpc("authority", "call_remote", "reliable")
func _erase_granted() -> void :
	super.erase_symbol()

@rpc("authority", "call_remote", "reliable")
func _net_erased() -> void :
	_forget_symbol()
	_show_blank()

func _on_peer_entered_scene(id: int) -> void :
	if multiplayer.is_server() and drawn_symbol == Symbol.NONE:
		_net_erased.rpc_id(id)
	if multiplayer.is_server() and drawn_symbol != Symbol.NONE:
		_net_drawn.rpc_id(id, int(drawn_symbol))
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

func _tell_already_drawn() -> void :
	Util.simple_message("MP_CIRCLE_ALREADY_DRAWN")
	_keep_attunement()




func _keep_attunement() -> void :
	var p: = Util.Player()
	if p == null:
		return
	var prev = p.last_drawn_symbol
	var prev_cooldown: float = p._sulfur_cloak_survive_cooldown
	( func():
		if is_instance_valid(p) and p.last_drawn_symbol != prev:
			p.last_drawn_symbol = prev
			p.sync_orb_stat_caps()
			p._sulfur_cloak_survive_cooldown = prev_cooldown
	).call_deferred()



func _luna_teleport_to_scene(scene_path: String) -> void :
	if _mp_travel_ok or not TravelConfirm.needed():
		_mp_travel_ok = false
		super (scene_path)
		return
	TravelConfirm.ask(self, func():
		_mp_travel_ok = true
		_luna_teleport_to_scene(scene_path)
	)
