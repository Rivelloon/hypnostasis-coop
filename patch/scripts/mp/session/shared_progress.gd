













extends Node

var _session: Node
var _baseline_player: Node
var _symbols: = {}
var _levels: Dictionary = {}
var _notes: = {}
var _recipes: = {}
var _keychain: = {}
var _pending: Array[Callable] = []
var _full_owed: Array[int] = []
var _resync_after: = 0
var _restore_cohort := ""
var _cohort_known := false
const CHECK_INTERVAL: = 0.25
var _check_accum: = 0.0

func _ready() -> void :
	process_mode = Node.PROCESS_MODE_ALWAYS
	_session = get_parent()
	multiplayer.peer_connected.connect(_on_peer_connected)
	_install_wallet.call_deferred()

func _install_wallet() -> void:
	if _session.has_node("PurchaseCoordinator"): return
	var wallet: Node = load("res://scripts/coop/purchase_coordinator.gd").new()
	wallet.name = "PurchaseCoordinator"
	_session.add_child(wallet)

func _player() -> Node:
	var p: = Util.Player()
	return p if p != null and p.is_inside_tree() else null

func _restore_blocked() -> bool:
	var saves: Node = _session.get_node_or_null("MPSaves")
	return _resync_after != 0 or (saves != null and saves.loading()) or (_session.is_online() and not multiplayer.is_server() and not _cohort_known)

func _adopt_player(p: Node) -> void:
	if p == _baseline_player: return
	_baseline_player = p
	_rebaseline(p)
	# RPC delivery may precede this node's first _process for the new Player.
	# Every entry uses the same identity baseline, including tree_exiting.
	p.tree_exiting.connect(func():
		if p == _baseline_player and is_instance_valid(p): _flush_local(p)
	, CONNECT_ONE_SHOT)

func _process(delta: float) -> void :
	var p: = _player()
	if p == null or _restore_blocked(): return
	_adopt_player(p)

	if not _pending.is_empty():
		_flush_local(p)
		var ops: = _pending.duplicate()
		_pending.clear()
		for op in ops:
			op.call(p)
		_rebaseline(p)



	if not _full_owed.is_empty():
		var owed: = _full_owed.duplicate()
		_full_owed.clear()
		for id in owed:
			if id in multiplayer.get_peers():
				_send_full(id, p)
	_check_accum += delta
	if _check_accum < CHECK_INTERVAL:
		return
	_check_accum = 0.0
	_flush_local(p)



func _read_symbols(p: Node) -> Dictionary:
	var out: = {}
	for s in p.alchemy_symbols:
		out[int(s)] = true
	return out

func _read_levels(p: Node) -> Dictionary:
	var out := {}
	for symbol in p.alchemy_symbols:
		if p.get_symbol_level(symbol) >= 2: out[int(symbol)] = 2
	return out

func _read_notes(p: Node) -> Dictionary:
	var out: = {}
	for n in p.notes:
		var d: Resource = p.notes[n]
		out[n] = d.resource_path if d else ""
	return out

func _read_recipes() -> Dictionary:
	var out: = {}
	for k in Items.crafting_recipe_notes:
		if Items.crafting_recipe_notes[k]:
			out[k] = true
	return out

func _read_keychain(p: Node) -> Dictionary:
	var out: = {}
	for it in p.inventory_data.keychain_item_datas:
		if it.unique_name in ["silver_coin","scarab","sin"]: continue
		out[it.unique_name] = out.get(it.unique_name, 0) + (it.quantity if it.is_stackable else 1)
	return out

func _rebaseline(p: Node) -> void :
	_symbols = _read_symbols(p)
	_levels = _read_levels(p)
	_notes = _read_notes(p)
	_recipes = _read_recipes()
	_keychain = _read_keychain(p)



func _flush_local(p: Node) -> void :
	if _restore_blocked(): return
	_adopt_player(p)
	var symbols: = _read_symbols(p)
	var levels := _read_levels(p)
	var notes: = _read_notes(p)
	var recipes: = _read_recipes()
	var keys: = _read_keychain(p)
	if _session.is_online():
		for s in symbols:
			if not _symbols.has(s):
				print("SharedProgress: learned symbol %d, sharing" % s)
				_net_symbol.rpc(s, _restore_cohort)
		for symbol in levels:
			if not _levels.has(symbol): _net_symbol_level.rpc(int(symbol), _restore_cohort)
		for n in notes:
			if not _notes.has(n) and notes[n] != "":
				print("SharedProgress: found note %s, sharing" % n)
				_net_note.rpc(notes[n], _restore_cohort)
		for r in recipes:
			if not _recipes.has(r):
				print("SharedProgress: unlocked recipe %s, sharing" % r)
				_net_recipe.rpc(r, _restore_cohort)
		for k in _union(keys, _keychain):
			var d: int = keys.get(k, 0) - _keychain.get(k, 0)
			if d != 0:
				print("SharedProgress: keychain %s %+d, sharing" % [k, d])
				_net_keychain.rpc(k, d, _restore_cohort)
	_symbols = symbols
	_levels = levels
	_notes = notes
	_recipes = recipes
	_keychain = keys

static func _union(a: Dictionary, b: Dictionary) -> Array:
	var out: = a.keys()
	for k in b:
		if not a.has(k):
			out.append(k)
	return out




func _queue(op: Callable) -> void :
	var p: = _player()
	if p == null or _restore_blocked():
		_pending.append(op)
		return
	_flush_local(p)
	op.call(p)
	_rebaseline(p)

@rpc("any_peer", "call_remote", "reliable")
func _net_symbol(s: int, cohort: String) -> void :
	if not _accept_cohort(cohort): return
	_queue( func(p):
		if not p.alchemy_symbols.has(s):
			print("SharedProgress: symbol %d from a teammate" % s)
			p.add_symbol(s as TransformationCircle.Symbol)
	)

@rpc("any_peer", "call_remote", "reliable")
func _net_symbol_level(symbol: int, cohort: String) -> void:
	if not _accept_cohort(cohort) or symbol <= 0 or symbol >= TransformationCircle.Symbol.size(): return
	_queue(func(p):
		if not p.alchemy_symbols.has(symbol): p.add_symbol(symbol)
		if p.get_symbol_level(symbol) < 2:
			p.set_symbol_level(symbol, 2)
			Util.simple_message("队伍已共同解锁二级符号；当前生效符号仍由你自己选择。")
	)

@rpc("any_peer", "call_remote", "reliable")
func _net_note(path: String, cohort: String) -> void :
	if not _accept_cohort(cohort): return
	_queue( func(p): _apply_note(p, path))

func _apply_note(p: Node, path: String) -> void :
	if not ResourceLoader.exists(path):
		return
	var data: Resource = load(path)
	if data == null or p.notes.has(data.name):
		return
	print("SharedProgress: note %s from a teammate" % data.name)
	p.add_note(data)

	if data.is_recipe:
		_learn_recipe(path.get_file().get_basename())

func _learn_recipe(recipe: String) -> void:
	if Items.crafting_recipe_notes.get(recipe,false): return
	Items.unlock_crafting_recipe(recipe)
	_session.get_node("TutorialPresenter").learned_recipe(recipe)

@rpc("any_peer", "call_remote", "reliable")
func _net_recipe(r: String, cohort: String) -> void :
	if not _accept_cohort(cohort): return
	_queue( func(_p):
		if not Items.crafting_recipe_notes.get(r, false):
			print("SharedProgress: recipe %s from a teammate" % r)
			_learn_recipe(r)
	)

@rpc("any_peer", "call_remote", "reliable")
func _net_keychain(k: String, d: int, cohort: String) -> void :
	if not _accept_cohort(cohort): return
	_queue( func(p): _apply_keychain(p, k, d))

func _apply_keychain(p: Node, k: String, d: int) -> void :
	if k in ["silver_coin","scarab","sin"] or d == 0 or not Items.item_table.has(k):
		return
	var proto: InventoryItemData = Items.item_table[k]
	print("SharedProgress: keychain %s %+d from a teammate" % [k, d])
	if d > 0:

		for i in (1 if proto.is_stackable else d):
			var it: = proto.duplicate() as InventoryItemData
			it.quantity = d if proto.is_stackable else 1
			p.give_item_data(it)
		return

	if proto.is_stackable:
		p.inventory_data.subtract_any_item_data(k, true, - d)
	else:
		for i in - d:
			p.inventory_data.subtract_any_item_data(k, true)


func _accept_cohort(cohort: String) -> bool:
	return (multiplayer.is_server() or _cohort_known) and cohort == _restore_cohort

func reset_campaign() -> void:
	_pending.clear()
	_full_owed.clear()
	_baseline_player = null
	_resync_after = 0
	_restore_cohort = ""
	_cohort_known = false
	# Already-connected lobby peers need a fresh full after the new Player
	# appears; there may be no subsequent peer_connected signal.
	for id in multiplayer.get_peers(): _full_owed.append(id)

func resync_after_reload() -> void :
	var p: Node = _baseline_player if is_instance_valid(_baseline_player) else Util.Player()
	_resync_after = p.get_instance_id() if p else -1
	_restore_cohort = str(_session.get_node("MPSaves")._load_id)
	_cohort_known = true
	# A whole checkpoint replaces the old timeline, including unsent queues.
	_pending.clear()
	_full_owed.clear()

func on_player_state_restored() -> void:
	if _resync_after == 0: return
	var p: Node = _player()
	if p == null or p.get_instance_id() == _resync_after: return
	# MPSaves calls only after the author's scene/player/inventory restoration.
	# Establish once here, before release; actual gains after this remain deltas.
	_adopt_player(p)
	_rebaseline(p)
	_resync_after = 0
	for id in multiplayer.get_peers():
		if not id in _full_owed: _full_owed.append(id)



func _on_peer_connected(id: int) -> void :
	var p: = _player()
	if p == null:
		_full_owed.append(id)
		return
	_send_full(id, p)

func _send_full(id: int, p: Node) -> void :
	if _restore_blocked():
		if not id in _full_owed: _full_owed.append(id)
		return
	# Publish any real local delta before its max-merge snapshot.
	_flush_local(p)
	var note_paths: = []
	for n in p.notes:
		var d: Resource = p.notes[n]
		if d and d.resource_path != "":
			note_paths.append(d.resource_path)
	_net_full.rpc_id(id, _read_symbols(p).keys(), note_paths, _read_recipes().keys(), _read_keychain(p), _restore_cohort, _read_levels(p))

@rpc("any_peer", "call_remote", "reliable")
func _net_full(symbols: Array, note_paths: Array, recipes: Array, keychain: Dictionary, cohort: String, levels: Dictionary = {}) -> void :
	# A fresh member learns the host's retained cohort only from its first full.
	# A committed rewind sets it locally from MPSaves; peer snapshots cannot
	# replace it, including delayed snapshots from the abandoned timeline.
	if not _cohort_known and not multiplayer.is_server():
		var saves: Node = _session.get_node_or_null("MPSaves")
		if multiplayer.get_remote_sender_id() != 1 or _resync_after != 0 or (saves != null and saves.loading()): return
		_restore_cohort = cohort
		_cohort_known = true
	if not _accept_cohort(cohort): return
	print("SharedProgress: merging a teammate's progress (%d symbols, %d notes, %d recipes, %d key items)" % [symbols.size(), note_paths.size(), recipes.size(), keychain.size()])
	_queue( func(p):
		for s in symbols:
			if not p.alchemy_symbols.has(s):
				p.add_symbol(int(s) as TransformationCircle.Symbol)
		for symbol in levels:
			var value := int(symbol)
			if value > 0 and value < TransformationCircle.Symbol.size() and p.get_symbol_level(value) < 2: p.set_symbol_level(value, 2)
		for path in note_paths:
			_apply_note(p, path)
		for r in recipes:
			if not Items.crafting_recipe_notes.get(r, false):
				_learn_recipe(r)
		var mine: = _read_keychain(p)
		for k in keychain:
			var extra: int = int(keychain[k]) - int(mine.get(k, 0))
			if extra > 0:
				_apply_keychain(p, k, extra)
	)



func _enter_tree() -> void :
	var args: = OS.get_cmdline_user_args() + OS.get_cmdline_args()
	if args.has("--mp-test-share"):
		multiplayer.connected_to_server.connect(_run_share_test)
	if args.has("--mp-test-share-report"):
		multiplayer.peer_connected.connect( func(_id):
			get_tree().create_timer(9.0).timeout.connect( func(): _report("after"))
		)
	if args.has("--mp-test-circle"):
		var draw_on: = func(circle: String, delay: float):
			get_tree().create_timer(delay).timeout.connect( func():
				var p: = _player()
				p.give_item("powder_crimson")
				var c: = get_tree().current_scene.get_node_or_null(circle)
				print("SharedProgress: test drawing Salt on %s" % circle)
				c.draw_symbol(TransformationCircle.Symbol.SALT)
			)
		var on_connect: = func(_id = 0):

			var host: = multiplayer.is_server()
			draw_on.call("Circle1", 6.0 if host else 6.3)
			draw_on.call("Circle2", 8.3 if host else 8.0)
			get_tree().create_timer(11.0).timeout.connect( func():
				var s: = get_tree().current_scene
				print("SharedProgress: test circles: Circle1=%d Circle2=%d attuned=%d" % [s.get_node("Circle1").drawn_symbol, s.get_node("Circle2").drawn_symbol, _player().last_drawn_symbol])
			)
		if multiplayer.is_server():
			multiplayer.peer_connected.connect(on_connect, CONNECT_ONE_SHOT)
		else:
			multiplayer.connected_to_server.connect(on_connect, CONNECT_ONE_SHOT)

func _run_share_test() -> void :
	get_tree().create_timer(2.0).timeout.connect( func():
		var p: = _player()
		_report("before")
		var keys: InventoryItemData = Items.item_table["antique_chest_key"].duplicate()
		keys.quantity = 3
		p.give_item_data(keys)
		p.give_item("garden_key")
		p.add_symbol(TransformationCircle.Symbol.SALT)
		p.add_note(load("res://resources/notes/note2.tres"))
		Items.unlock_crafting_recipe("recipe_medicine1")
		print("SharedProgress: test found 3 chest keys, garden key, Salt, note2, recipe_medicine1")
	)
	get_tree().create_timer(4.0).timeout.connect( func():
		_player().inventory_data.subtract_any_item_data("antique_chest_key")
		print("SharedProgress: test used one chest key")
	)
	get_tree().create_timer(7.0).timeout.connect( func(): _report("client after"))

func _report(label: String) -> void :
	var p: = _player()
	print("SharedProgress: %s: keychain=%s symbols=%s notes=%d recipe_medicine1=%s" % [label, _read_keychain(p), _read_symbols(p).keys(), p.notes.size(), Items.crafting_recipe_notes.get("recipe_medicine1", false)])
