extends Node
const Wallet = preload("res://scripts/coop/team_wallet.gd")
const MPScripts = preload("res://scripts/mp/session/mp_scripts.gd")
const Policy = preload("res://scripts/coop/item_policy.gd")
const COIN := "silver_coin"
const TIMEOUT := 8.0
const ACOLYTE := "res://scripts/npc/cultist_acolyte.gd"
const CORVID := "res://scripts/npc/corvid_male.gd"
const SWAPS := {
	"res://scripts/npc/masked_servant.gd":"res://scripts/coop/personal_servant.gd",
	"res://scripts/vgui/hud.gd": "res://scripts/coop/shop_hud.gd",
	"res://scripts/npc/mannequin.gd": "res://scripts/coop/wallet_mannequin.gd",
	"res://scripts/npc/owlman.gd": "res://scripts/coop/wallet_owlman.gd",
	"res://scripts/mp/world/door_greed_mp.gd": "res://scripts/coop/wallet_greed.gd",
	"res://scripts/events/event_item.gd": "res://scripts/coop/wallet_event_item.gd",
	"res://scripts/mp/world/event_item_host_only.gd": "res://scripts/coop/wallet_event_item.gd",
	"res://scripts/mp/world/event_loot_mp.gd": "res://scripts/coop/wallet_corpse_loot.gd",
}
var account = Wallet.new()
var _session: Node
var _initialized := false
var _campaign := ""
var _epoch := ""
var _retired_epochs: Dictionary = {}
var _accept_epoch_change := true
var _sequence := -1
var _balance := 0
var _scarabs := 0
var _nonce := 0
var _active: Dictionary = {}
var _local_receipts: Dictionary = {}
var _local_offers: Dictionary = {}
var _rejected: Dictionary = {}
var _pickup_waiting: Dictionary = {}
var _event_queue: Dictionary = {}
var _local_pending := ""
var _needs_checkpoint := false
var _ready_player: Node
var _effects := 0
var _seen_world: Node
var _scan_accum := 0.0
var _refreshing_shop := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_session = get_parent()
	add_to_group("CoopInventoryTransactions")
	get_tree().node_added.connect(_node_added)
	multiplayer.peer_disconnected.connect(_peer_left)
	multiplayer.server_disconnected.connect(func():
		if not _local_pending.is_empty(): _uncertain("The host disconnected during a purchase. Restore a group checkpoint.")
	)
	_epoch = "%d-%d" % [Time.get_ticks_usec(), randi()]

func _host() -> bool:
	return not _session.is_online() or multiplayer.is_server()

func _pid(peer: int) -> String:
	var saves := _session.get_node_or_null("MPSaves")
	return saves.player_id_for_peer(peer) if saves != null else ""

func _enroll_members() -> void:
	if not _host(): return
	account.owner_id = _pid(1)
	var saves = _session.get_node("MPSaves")
	for pid in saves._campaign_members: account.enroll(str(pid))
	account.enroll(account.owner_id)
	for peer in _session.get_node("SharedItems")._approved:
		account.enroll(_pid(int(peer)))

func personal_balance(peer: int) -> int:
	return account.funds(_pid(peer))

func _world() -> Node:
	return Util.World()

func _path(node: Node) -> String:
	return str(_world().get_path_to(node)) if _world() != null and _world().is_ancestor_of(node) else ""

func _source(kind: String, path: String, item: String = "") -> String:
	return "%s|%s|%s|%s" % [_world().scene_file_path, kind, path, item]

func _node_added(node: Node) -> void:
	# Deferred because LevelInjector first installs its original MP adapters.
	_install.call_deferred(node)

func _install(node) -> void:
	if not is_instance_valid(node): return
	var script: Script = node.get_script()
	if script != null and SWAPS.has(script.resource_path):
		var was_host_only := script.resource_path == "res://scripts/mp/world/event_item_host_only.gd"
		MPScripts.swap_script(node, load(SWAPS[script.resource_path]))
		if was_host_only: node._wallet_host_only = true

func _process(delta: float) -> void:
	_scan_accum += delta
	if _scan_accum >= 0.5:
		_scan_accum = 0.0
		var world := _world()
		if world != null:
			if world != _seen_world:
				_seen_world = world
				for node in world.find_children("*", "", true, false): _install(node)
			_install(Util.HUD())
	if is_instance_valid(_ready_player) and _ready_player == Util.Player() and _initialized:
		_project_balance()
	if _initialized and not _needs_checkpoint and _local_pending.is_empty() and _active.is_empty() and not _external_busy(true) and not _event_queue.is_empty():
		var key = _event_queue.keys()[0]
		var event: Node = _event_queue[key].get_ref()
		_event_queue.erase(key)
		if is_instance_valid(event): request_action(event, "event_coin")
		else: _uncertain("A queued silver reward lost its scene. Restore a group checkpoint.")
	for id in _active.keys():
		if Time.get_ticks_msec() > int(_active[id].deadline):
			_uncertain("A purchase could not be confirmed. Restore a group checkpoint before continuing.")
			return
	for source in _pickup_waiting:
		if Time.get_ticks_msec() > int(_pickup_waiting[source]):
			_uncertain("The silver pickup could not be confirmed. Restore a group checkpoint.")
			return

func on_player_state_restored(peer: int = 0) -> void:
	var mine := multiplayer.get_unique_id() if _session.is_online() else 1
	if peer == 0 or peer == mine:
		var new_player: bool = not is_instance_valid(_ready_player) or _ready_player != Util.Player()
		_ready_player = Util.Player()
		var campaign: String = str(_session.get_node("SharedItems").export_player_receipts().get("campaign_id", ""))
		if not _host() and new_player: _accept_epoch_change = true
		if _host() and campaign != _campaign:
			_campaign = campaign
			account = Wallet.new()
			_initialized = false
			_local_receipts.clear()
			if not _epoch.is_empty(): _retired_epochs[_epoch] = true
			_epoch = "%d-%d" % [Time.get_ticks_usec(), randi()]
		if _host() and not _initialized:
			account.owner_id = _pid(mine)
			account.balance = _ready_player.get_item_count(COIN)
			account.scarab_opening = _ready_player.get_item_count("scarab")
			_initialized = true
		if _host():
			_enroll_members()
			account.opening_balance = 0
			account.scarab_opening = 0
			var pid := _pid(mine)
			if not pid.is_empty(): account.levels[pid] = int(_ready_player.inventory_extra_rows)
		if _host(): _broadcast_balance()
		elif _session.is_online(): _sync_request.rpc_id(1)
	elif _host() and _session.is_online() and _initialized and is_instance_valid(_ready_player) and _ready_player == Util.Player():
		_enroll_members()
		_balance_state.rpc_id(peer, _epoch, account.sequence, personal_balance(peer), account.funds(_pid(peer),"scarab"))

@rpc("any_peer", "call_remote", "reliable")
func _sync_request() -> void:
	if _host() and _initialized and is_instance_valid(_ready_player) and _ready_player == Util.Player():
		_enroll_members()
		_balance_state.rpc_id(multiplayer.get_remote_sender_id(), _epoch, account.sequence, personal_balance(multiplayer.get_remote_sender_id()),account.funds(_pid(multiplayer.get_remote_sender_id()),"scarab"))

func _project_balance() -> void:
	_project_currency(COIN,account.balance if _host() else _balance)
	_project_currency("scarab",account.funds(_pid(1),"scarab") if _host() else _scarabs)

func _project_currency(currency: String,target: int) -> void:
	var p = Util.Player()
	if p == null or p != _ready_player: return
	var current: int = p.get_item_count(currency)
	if current == target: return
	if current > target:
		p.inventory_data.subtract_any_item_data(currency, true, current - target)
	else:
		var item: Resource = Items.item_table[currency].duplicate()
		item.quantity = target - current
		p.inventory_data.pick_up_item_data(item)

func _broadcast_balance() -> void:
	_balance = account.balance
	_sequence = account.sequence
	_project_balance()
	if _session.is_online() and _host():
		_enroll_members()
		for peer in multiplayer.get_peers(): _balance_state.rpc_id(peer, _epoch, account.sequence, personal_balance(peer), account.funds(_pid(peer),"scarab"))

@rpc("authority", "call_remote", "reliable")
func _balance_state(epoch: String, seq: int, balance: int, scarabs: int = -1) -> void:
	if balance < 0 or balance > Wallet.MAX_BALANCE: return
	if _retired_epochs.has(epoch): return
	if epoch != _epoch and not _accept_epoch_change: return
	if epoch == _epoch and seq < _sequence: return
	if epoch != _epoch and not _local_pending.is_empty():
		_uncertain("The wallet changed during a pending purchase. Restore a group checkpoint.")
		return
	if epoch != _epoch and not _epoch.is_empty(): _retired_epochs[_epoch] = true
	_epoch = epoch
	_accept_epoch_change = false
	_sequence = seq
	_balance = balance
	if scarabs>=0: _scarabs=scarabs
	_initialized = true
	_project_balance()

func host_record_pickup(pickup: Node, path: String, _peer: int) -> void:
	if not _host() or pickup.item_data.unique_name not in [COIN,"scarab"]: return
	_enroll_members()
	if account.credit(_source("pickup", path), int(pickup.item_data.quantity),pickup.item_data.unique_name):
		_broadcast_balance()
	if _peer == (multiplayer.get_unique_id() if _session.is_online() else 1): _pickup_confirmed(_epoch, _source("pickup", path), account.sequence, account.balance)
	else: _pickup_confirmed.rpc_id(_peer, _epoch, _source("pickup", path), account.sequence, personal_balance(_peer))

func local_pickup_started(path: String) -> void:
	_pickup_waiting[_source("pickup", path)] = Time.get_ticks_msec() + int(TIMEOUT * 1000)

@rpc("authority", "call_remote", "reliable")
func _pickup_confirmed(epoch: String, source: String, sequence: int, balance: int) -> void:
	if epoch != _epoch: return
	_pickup_waiting.erase(source)
	_balance_state(epoch, sequence, balance)

func request_purchase(owner: Node, item: String) -> void:
	request_action(owner, "shop", item)

func queue_event_coin(event: Node) -> void:
	_event_queue[_path(event)] = weakref(event)

func request_action(owner: Node, kind: String, item: String = "") -> void:
	if not _initialized or not _local_pending.is_empty() or _needs_checkpoint or not _active.is_empty() or _effects > 0 or _external_busy(kind == "event_coin"):
		Util.simple_message("Wait for the current co-op operation to finish.")
		return
	var path := _path(owner)
	if path.is_empty(): return
	_nonce += 1
	var id := "%s:%d:%d" % [_epoch, Time.get_ticks_usec(), _nonce]
	_local_pending = id
	if _host(): _request(multiplayer.get_unique_id() if _session.is_online() else 1, _epoch, id, kind, path, item)
	else: _request_rpc.rpc_id(1, _epoch, id, kind, path, item)
	get_tree().create_timer(TIMEOUT, true).timeout.connect(func():
		if _local_pending == id: _uncertain("The purchase result is unknown. Restore a group checkpoint.")
	)

func _external_busy(ignore_story: bool = false) -> bool:
	var saves := _session.get_node_or_null("MPSaves")
	if saves != null and (saves.saving() or saves.loading()): return true
	for group in ["CoopInventoryTransactions", "CoopNarrativeSequences"]:
		if ignore_story and group == "CoopNarrativeSequences": continue
		for service in get_tree().get_nodes_in_group(group):
			if service != self and service.has_method("is_busy") and service.is_busy(): return true
	for name in ["TravelCoordinator", "SceneBarrier", "RescueCoordinator"]:
		var node := _session.get_node_or_null(name)
		if node != null:
			if node.has_method("is_busy") and node.is_busy(): return true
			if node.has_method("is_waiting") and node.is_waiting(): return true
	return false

@rpc("any_peer", "call_remote", "reliable")
func _request_rpc(epoch: String, id: String, kind: String, path: String, item: String) -> void:
	if _host(): _request(multiplayer.get_remote_sender_id(), epoch, id, kind, path, item)

func _request(peer: int, epoch: String, id: String, kind: String, path: String, item: String) -> void:
	if _rejected.has(id):
		if _rejected[id].peer == peer: _send_settled(peer, id, false, _rejected[id].message)
		return
	if epoch != _epoch or id.length() > 200 or _needs_checkpoint or _external_busy(kind == "event_coin"):
		_reject(peer, id, "The team is not ready for a purchase.")
		return
	if account.receipts.has(id):
		if account.receipts[id].pid == _pid(peer): _send_settled(peer, id, bool(account.receipts[id].delivered), "")
		return
	if _active.has(id): return
	var owner := _world().get_node_or_null(NodePath(path)) if _world() != null else null
	if owner == null or not _peer_near(peer, owner):
		_reject(peer, id, "Move closer to the merchant or offering.")
		return
	var row := _offer(owner, kind, item, peer)
	if row.is_empty():
		print("Coop wallet unavailable offer: ", kind, " ", path, " ", item)
		_reject(peer, id, "This offer is no longer available.")
		return
	for active in _active.values():
		if active.row.lock == row.lock:
			_reject(peer, id, "A teammate is using this offer. Please try again.")
			return
	row["pid"] = _pid(peer)
	row["path"] = path
	row["scene"] = _world().scene_file_path
	row["kind"] = kind
	row["item"] = item
	if row.pid.is_empty() or not account.reserve(id, row):
		_reject(peer, id, "You do not have enough coins.")
		return
	_active[id] = {"peer": peer, "row": row, "deadline": Time.get_ticks_msec() + int(TIMEOUT * 1000), "phase": "offered"}
	_broadcast_balance()
	if peer == (multiplayer.get_unique_id() if _session.is_online() else 1): _deliver(_epoch, id, row)
	else: _deliver.rpc_id(peer, _epoch, id, row)

func _peer_near(peer: int, owner: Node) -> bool:
	if _session.is_online() and peer != multiplayer.get_unique_id() and not peer in _session.peers_in_scene(): return false
	var actor: Node = Util.Player() if peer == (multiplayer.get_unique_id() if _session.is_online() else 1) else _session.get_remote_players().get(peer)
	if actor == null: return false
	# EventItem may be a non-spatial child of an explicitly activated event chain.
	if owner is EventItem: return _host()
	if not owner is Node3D: return false
	return actor.global_position.distance_to(owner.global_position) <= 6.0

static func _script_has(owner: Node, base: String) -> bool:
	var script: Script = owner.get_script()
	while script != null:
		if script.resource_path == base: return true
		script = script.get_base_script()
	return false

const SHOP_SCRIPTS := [
	"res://scripts/npc/anima.gd",
	"res://scripts/npc/butcher_friendly.gd",
	CORVID,
	ACOLYTE,
	"res://scripts/npc/mannequin.gd",
	"res://scripts/npc/masked_servant.gd",
	"res://scripts/npc/owlman.gd",
]

func manages_shop(owner: Node) -> bool:
	if not is_instance_valid(owner): return false
	var script: Script = owner.get_script()
	while script != null:
		if script.resource_path in SHOP_SCRIPTS: return true
		script = script.get_base_script()
	return false

func _shop_source(owner: Node, item: String) -> String:
	# The original traveling acolyte persists his shop to the same sewer2 record.
	if _script_has(owner, ACOLYTE): return "cultist_acolyte|shop|" + item
	return _source("shop", _path(owner), item)

func _shop_items(owner: Node) -> Dictionary:
	return owner._shop_items_receptionist if _script_has(owner,"res://scripts/npc/masked_servant.gd") else owner._shop_items

func _offer(owner: Node, kind: String, item: String, peer: int) -> Dictionary:
	_enroll_members()
	var path := _path(owner)
	var source := _shop_source(owner, item) if kind == "shop" else _source(kind, path, item)
	var row := {"currency":"scarab" if _script_has(owner,"res://scripts/npc/masked_servant.gd") else "silver_coin","cost": 0, "source": source, "lock": source, "input": "", "credit": 0}
	match kind:
		"shop":
			if not manages_shop(owner) or not _shop_items(owner).has(item): return {}
			if _script_has(owner, "res://scripts/npc/mannequin.gd") and int(owner.dialogue) != 2: return {}
			var entry: Dictionary = _shop_items(owner)[item]
			if item == "backpack_expansion":
				var level := int(account.levels.get(_pid(peer), 0))
				if level >= 2: return {}
				row.cost = ([5, 10] if _script_has(owner, "res://scripts/npc/mannequin.gd") else [6, 12])[level]
				row["level"] = level
				row.lock += "|" + _pid(peer)
			else:
				var stock := _stock(owner,item)
				if _remaining(stock,item,_pid(peer)) <= 0: return {}
				if Policy.personal_shop(item): row.lock += "|" + _pid(peer)
				if not Items.item_table.has(item) and item not in ["transformation_circle", "unknown_symbol_luna"]: return {}
				row.cost = int(entry.price)
		"secret":
			if not _script_has(owner, "res://scripts/npc/mannequin.gd") or owner._secret_bought: return {}
			if int(owner.dialogue) != 5: return {}
			row.cost = 1
		"trade":
			if not _script_has(owner, "res://scripts/npc/mannequin.gd") or not owner.TRADES.has(owner.dialogue) or _trade_count(owner,_pid(peer)) >= owner.TRADE_MAX: return {}
			row.input = owner.TRADES[owner.dialogue].item
			row.credit = 1
			row.source += "|%s|%d" % [_pid(peer),_trade_count(owner,_pid(peer))]
			row.lock += "|"+_pid(peer)
		"greed":
			if not _script_has(owner, "res://scripts/door_greed.gd") or not owner.is_locked or owner._is_drinking: return {}
			row.cost = 3
			row.input = "alchemy_ingredient_blood"
		"effigy":
			if not _script_has(owner, "res://scripts/npc/owlman.gd") or not item in owner.EFFIGIES or item in owner._rewarded_effigies: return {}
			row.credit = 1
		"event_coin":
			if not owner is EventItem or owner.method != EventItem.Method.GIVE or owner.item == null or owner.item.unique_name != COIN: return {}
			row.credit = int(owner.item.quantity)
		"corpse_coin":
			if not owner.has_method("get_or_generate_loot") or not owner.has_method("is_looted") or owner.is_looted(): return {}
			if not owner is NPCBase or owner._health > 0: return {}
			if item not in ["butcher_frog", "butcher_bear", "butcher_rabbit"]: return {}
			if owner._loot_hitbox == null or owner._loot_hitbox.npc_name != item: return {}
			var loot: Dictionary = owner.get_or_generate_loot(item)
			if loot.get("unique_name", "") != COIN: return {}
			row.credit = int(loot.get("count", 1))
			row.source += "|%d" % int(owner._looted_times_remaining)
		_:
			return {}
	if int(row.credit) > 0 and account.credits.has(row.source): return {}
	return row

@rpc("authority", "call_remote", "reliable")
func _deliver(epoch: String, id: String, row: Dictionary) -> void:
	if epoch != _epoch or id != _local_pending or _needs_checkpoint: return
	if _local_receipts.has(id):
		_ack_delivery(id, bool(_local_receipts[id]))
		return
	_local_offers[id] = row.duplicate(true)
	var ok := _deliver_local(row)
	_local_receipts[id] = ok
	_ack_delivery(id, ok)

func _deliver_local(row: Dictionary) -> bool:
	var p = Util.Player()
	if p == null or p != _ready_player or _world() == null or row.scene != _world().scene_file_path: return false
	var owner := _world().get_node_or_null(NodePath(row.path))
	if owner == null: return false
	# Effigy eligibility belongs to the requesting original player, like trade input.
	if row.kind == "effigy" and not Util.has_obtained_effigy(str(row.item)): return false
	if str(row.input) != "":
		if _item_count(p, str(row.input)) < 1: return false
		p.remove_item(row.input)
	if row.kind == "shop":
		if row.item == "backpack_expansion":
			if int(p.inventory_extra_rows) != int(row.level) or int(row.level) >= 2: return false
			p.buy_inventory_extra_row()
		elif Items.item_table.has(row.item):
			var proto: Resource = Items.item_table[row.item].duplicate()
			if proto.item_category != G.ItemCategory.KEY_ITEM_KEYCHAIN and not p.inventory_data.can_pick_up_item_data(proto): return false
			return p.give_item(row.item)
	return true

static func _item_count(player: Node, item: String) -> int:
	# The original UI count cache updates on a later frame; transactions read data.
	var count := 0
	for data in player.inventory_data.item_datas.values():
		if data != null and data.unique_name == item: count += int(data.quantity)
	for data in player.inventory_data.keychain_item_datas:
		if data != null and data.unique_name == item: count += int(data.quantity)
	return count

func _ack_delivery(id: String, ok: bool) -> void:
	if _host(): _accept_delivery(multiplayer.get_unique_id() if _session.is_online() else 1, id, ok)
	else: _delivered.rpc_id(1, _epoch, id, ok)

@rpc("any_peer", "call_remote", "reliable")
func _delivered(epoch: String, id: String, ok: bool) -> void:
	if _host() and epoch == _epoch: _accept_delivery(multiplayer.get_remote_sender_id(), id, ok)

func _accept_delivery(peer: int, id: String, ok: bool) -> void:
	if not _active.has(id) or int(_active[id].peer) != peer or _active[id].phase != "offered": return
	var row: Dictionary = _active[id].row
	if ok:
		var owner := _world().get_node_or_null(NodePath(row.path)) if _world() != null else null
		if owner == null or _world().scene_file_path != row.scene:
			_uncertain("The world changed during a purchase. Restore a group checkpoint.")
			return
		_commit_world(owner, row)
		if int(row.credit) > 0:
			if row.kind == "trade": account.credit_personal(row.source,row.pid,int(row.credit))
			else: account.credit(row.source, int(row.credit))
	account.finish(id, ok)
	_active[id].phase = "settled"
	_broadcast_balance()
	_send_settled(peer, id, ok, "" if ok else "Purchase cancelled: inventory full or required item missing. Coins were returned.")

func _commit_world(owner: Node, row: Dictionary) -> void:
	match row.kind:
		"shop":
			if row.item == "backpack_expansion": account.levels[row.pid] = int(row.level) + 1
			else:
				var stock := _stock(owner,str(row.item))
				if Policy.personal_shop(str(row.item)): stock.bought[row.pid] = int(stock.bought.get(row.pid,0)) + 1
				else: stock.remaining = maxi(0,int(stock.remaining)-1)
				if row.item == "transformation_circle": owner.on_buy_shop_item(row.item)
				if row.item == "unknown_symbol_luna": Util.Player().add_symbol(TransformationCircle.Symbol.LUNA)
		"secret": owner._secret_bought = true
		"trade":
			var stock := _trade_stock(owner)
			stock.bought[row.pid] = _trade_count(owner,row.pid)+1
			owner._trades_done = _trade_count(owner,_pid(1))
		"effigy": owner._rewarded_effigies.append(row.item)
		"corpse_coin": owner.looted_once()
		"greed": _animate_greed(owner)
	var state := _managed_state(owner)
	if manages_shop(owner): _apply_shop_limits(owner,1)
	if not state.is_empty() and _session.is_online():
		for peer in _session.peers_in_scene():
			var personalized := state.duplicate(true)
			if _script_has(owner,"res://scripts/npc/mannequin.gd"): personalized["_blood_trades_done"] = _trade_count(owner,_pid(peer))
			if manages_shop(owner): personalized["limits"] = _shop_limits(owner,peer)
			_world_state.rpc_id(peer, _epoch, row.scene, row.path, personalized)

func _trade_stock(owner: Node) -> Dictionary:
	var source := _source("trade-count",_path(owner))
	if not account.stocks.has(source):
		account.stocks[source] = {"base":int(owner._trades_done),"members":1,"remaining":0,"bought":{}}
	return account.stocks[source]

func _trade_count(owner: Node,pid: String) -> int:
	var stock := _trade_stock(owner)
	return int(stock.bought.get(pid,stock.base))

func _stock(owner: Node,item: String) -> Dictionary:
	var key := _shop_source(owner,item)
	if not account.stocks.has(key):
		_enroll_members()
		var count := clampi(account.balances.size(),1,4)
		var base := maxi(0,int(_shop_items(owner)[item].limit))
		var bought := {}
		if Policy.personal_shop(item):
			# Legacy world shop limits describe everybody's remaining stock. The
			# original per-person offer plus old payer receipts recover eligibility.
			if _script_has(owner,"res://scripts/npc/owlman.gd"): base=int(owner._default_shop_items[item].limit)
			elif _script_has(owner,"res://scripts/npc/mannequin.gd"): base=int(owner.SHOP_ITEMS[item].limit)
			elif _script_has(owner,"res://scripts/npc/masked_servant.gd"): base=1
			for receipt in account.receipts.values():
				if receipt.get("delivered",false) and receipt.get("kind","")=="shop" and receipt.get("source","")==key:
					bought[receipt.pid]=int(bought.get(receipt.pid,0))+1
		account.stocks[key] = {"base":base,"members":count,"remaining":base * count if Policy.supplies(item) else base,"bought":bought}
	return account.stocks[key]

func _remaining(stock: Dictionary,item: String,pid: String) -> int:
	return maxi(0,int(stock.base)-int(stock.bought.get(pid,0))) if Policy.personal_shop(item) else int(stock.remaining)

func _shop_limits(owner: Node,peer: int) -> Dictionary:
	var limits := {}
	for item in _shop_items(owner):
		if item != "backpack_expansion": limits[item] = _remaining(_stock(owner,item),item,_pid(peer))
	return limits

func _apply_shop_limits(owner: Node,peer: int) -> void:
	for item in _shop_limits(owner,peer): owner.update_shop(item,_remaining(_stock(owner,item),item,_pid(peer)))

func refresh_shop(owner: Node) -> void:
	if not manages_shop(owner) or not _initialized: return
	if _host():
		_apply_shop_limits(owner,1)
	else: _request_shop_state.rpc_id(1,_epoch,_path(owner))

@rpc("any_peer","call_remote","reliable")
func _request_shop_state(epoch: String,path: String) -> void:
	if not _host() or epoch != _epoch or _world()==null: return
	var peer := multiplayer.get_remote_sender_id()
	var owner = _world().get_node_or_null(path)
	if not manages_shop(owner) or not _peer_near(peer,owner): return
	var state := _managed_state(owner)
	state["limits"] = _shop_limits(owner,peer)
	if _script_has(owner,"res://scripts/npc/mannequin.gd"): state["_blood_trades_done"] = _trade_count(owner,_pid(peer))
	_world_state.rpc_id(peer,_epoch,_world().scene_file_path,path,state)

func request_trade_dialogue(owner: Node) -> void:
	if not _initialized or _external_busy() or is_busy(): return
	if _host(): owner.show_personal_trade(_trade_count(owner,_pid(1)))
	else: _request_trade_dialogue.rpc_id(1,_epoch,_path(owner))

@rpc("any_peer","call_remote","reliable")
func _request_trade_dialogue(epoch: String,path: String) -> void:
	if not _host() or epoch!=_epoch or _world()==null: return
	var peer:=multiplayer.get_remote_sender_id()
	var owner=_world().get_node_or_null(path)
	if owner==null or not _script_has(owner,"res://scripts/npc/mannequin.gd") or not _peer_near(peer,owner): return
	_show_trade_dialogue.rpc_id(peer,_epoch,_world().scene_file_path,path,_trade_count(owner,_pid(peer)))

@rpc("authority","call_remote","reliable")
func _show_trade_dialogue(epoch: String,scene: String,path: String,count: int) -> void:
	if epoch!=_epoch or _world()==null or scene!=_world().scene_file_path: return
	var owner=_world().get_node_or_null(path)
	if owner!=null and owner.has_method("show_personal_trade") and _peer_near(multiplayer.get_unique_id(),owner): owner.show_personal_trade(count)

func gift_currency(to: int,amount: int,currency: String = "silver_coin") -> void:
	if currency not in [COIN,"scarab"]: return
	if not _initialized or amount<=0: return
	_nonce += 1
	var id := "%s:gift:%s:%d" % [_epoch,_pid(multiplayer.get_unique_id()),_nonce]
	if _host(): _gift(1,_epoch,id,to,amount,currency)
	else: _gift_request.rpc_id(1,_epoch,id,to,amount,currency)

@rpc("any_peer","call_remote","reliable")
func _gift_request(epoch: String,id: String,to: int,amount: int,currency: String = "silver_coin") -> void:
	if _host(): _gift(multiplayer.get_remote_sender_id(),epoch,id,to,amount,currency)

func _gift(from: int,epoch: String,id: String,to: int,amount: int,currency: String = "silver_coin") -> void:
	if currency not in [COIN,"scarab"] or epoch!=_epoch or id.length()>200: return
	if _external_busy() or is_busy(): _gift_failed_to(from,"当前正在存读档或处理物品，请稍后再赠送。"); return
	if to!=1 and to not in _session.peers_in_scene(): _gift_failed_to(from,"接收队友已离开当前场景。"); return
	if from!=1 and from not in _session.peers_in_scene(): return
	_enroll_members()
	if account.receipts.has(id): return
	if account.transfer(id,_pid(from),_pid(to),amount,currency):
		_broadcast_balance()
		_gift_notice.rpc(from,to,amount,currency)
	else: _gift_failed_to(from,"赠送未完成：请检查余额、数量和接收队友。")

func _gift_failed_to(peer: int,message: String) -> void:
	if peer==multiplayer.get_unique_id(): _gift_failed(message)
	else: _gift_failed.rpc_id(peer,message)

@rpc("authority","call_remote","reliable")
func _gift_failed(message: String) -> void:
	_session.get_node("Chat").notice(message)

@rpc("authority","call_local","reliable")
func _gift_notice(from: int,to: int,amount: int,currency: String = "silver_coin") -> void:
	var gifts = _session.get_node("ItemGifts")
	_session.get_node("Chat").notice("%s 向 %s 赠送了 %d %s。" % [gifts.player_name(from),gifts.player_name(to),amount,"圣甲虫" if currency=="scarab" else "银币"])

func _animate_greed(owner: Node) -> void:
	owner._is_drinking = true
	owner.state_machine.start("drink")
	_effects += 1
	Util.timer(owner, owner.DEVOUR_SOUND_DELAY, func(): Util.play_sound(owner._audio_devour, owner.global_position))
	get_tree().create_timer(owner.DRINK_TIME, true).timeout.connect(func():
		if is_instance_valid(owner):
			owner._is_drinking = false
			owner.unlock()
		_effects = maxi(0, _effects - 1)
	)

func _managed_state(owner: Node) -> Dictionary:
	var state := {}
	if manages_shop(owner):
		var limits := {}
		for item in _shop_items(owner):
			if item != "backpack_expansion": limits[item] = int(_shop_items(owner)[item].limit)
		state["limits"] = limits
	for key in protected_state_keys(owner):
		if key == "_blood_trades_done": state[key] = owner._trades_done
		elif key not in ["_shop_limits","_shop_items","_shop_limits_receptionist","_shop_items_receptionist"]: state[key] = owner.get(key)
	return state

func protected_state_keys(owner: Node) -> Array:
	if _script_has(owner, "res://scripts/npc/mannequin.gd"): return ["_blood_trades_done", "_secret_bought", "_shop_limits", "_shop_items"]
	if _script_has(owner, "res://scripts/npc/owlman.gd"): return ["_rewarded_effigies", "_shop_limits", "_shop_items"]
	if _script_has(owner,"res://scripts/npc/masked_servant.gd"): return ["_shop_limits_receptionist","_shop_items_receptionist"]
	if _script_has(owner, "res://scripts/npc/anima.gd"): return ["_has_purchased_extra_transformation_circle", "_shop_limits", "_shop_items"]
	if manages_shop(owner): return ["_shop_limits", "_shop_items"]
	return []

@rpc("authority", "call_remote", "reliable")
func _world_state(epoch: String, scene: String, path: String, state: Dictionary) -> void:
	if epoch != _epoch or _world() == null or _world().scene_file_path != scene: return
	var owner := _world().get_node_or_null(NodePath(path)) if _world() != null else null
	if owner == null: return
	if manages_shop(owner):
		for item in state.get("limits", {}):
			if item != "backpack_expansion" and _shop_items(owner).has(item): owner.update_shop(item, int(state.limits[item]))
	for key in protected_state_keys(owner):
		if not state.has(key): continue
		if key == "_blood_trades_done": owner._trades_done = int(state[key])
		elif key == "_rewarded_effigies": owner._rewarded_effigies.assign(state[key])
		elif key not in ["_shop_limits", "_shop_items","_shop_limits_receptionist","_shop_items_receptionist"]: owner.set(key, state[key])
	if state.get("_has_purchased_extra_transformation_circle", false): Util.enable(owner.extra_transformation_circle)
	var hud = Util.HUD()
	if hud != null and hud.is_shop_open() and hud._shop_owner == owner:
		_refreshing_shop = true
		hud.toggle_shop()
		hud.toggle_shop()
		_refreshing_shop = false

func _send_settled(peer: int, id: String, ok: bool, message: String) -> void:
	if peer == (multiplayer.get_unique_id() if _session.is_online() else 1): _settled(_epoch, id, ok, message)
	else: _settled.rpc_id(peer, _epoch, id, ok, message)

@rpc("authority", "call_remote", "reliable")
func _settled(epoch: String, id: String, ok: bool, message: String) -> void:
	if epoch != _epoch or id != _local_pending: return
	_local_pending = ""
	var row: Dictionary = _local_offers.get(id, {})
	_local_offers.erase(id)
	if ok and not row.is_empty():
		var owner := _world().get_node_or_null(NodePath(row.path)) if _world() != null else null
		if owner != null:
			if row.kind == "secret": owner._tell_secret()
			elif row.kind == "shop" and row.item == "unknown_symbol_luna": owner.on_buy_shop_item(row.item)
			elif int(row.credit) > 0: Util.simple_message(("兑换所得银币已存入你的钱包：%d" if row.kind == "trade" else "每位战役成员各获得银币：%d") % int(row.credit))
	if not message.is_empty(): Util.simple_message(message)
	if _host(): _finish_ack(multiplayer.get_unique_id() if _session.is_online() else 1, id)
	else: _settled_ack.rpc_id(1, epoch, id)

@rpc("any_peer", "call_remote", "reliable")
func _settled_ack(epoch: String, id: String) -> void:
	if _host() and epoch == _epoch: _finish_ack(multiplayer.get_remote_sender_id(), id)

func _finish_ack(peer: int, id: String) -> void:
	if _active.has(id) and _active[id].peer == peer and _active[id].phase == "settled": _active.erase(id)

func _reject(peer: int, id: String, message: String) -> void:
	print("Coop wallet rejected: ", message)
	_rejected[id] = {"peer": peer, "message": message}
	_send_settled(peer, id, false, message)

func _peer_left(peer: int) -> void:
	for transaction in _active.values():
		if int(transaction.peer) == peer:
			_uncertain("A teammate left during a purchase. Restore a group checkpoint.")
			return

func _uncertain(message: String) -> void:
	_needs_checkpoint = true
	_active.clear()
	_local_pending = ""
	_pickup_waiting.clear()
	_event_queue.clear()
	Util.simple_message(message)
	push_warning("Coop wallet: " + message)
	if _host() and _session.is_online(): _recovery_required.rpc(_epoch, message)

@rpc("authority", "call_remote", "reliable")
func _recovery_required(epoch: String, message: String) -> void:
	if epoch != _epoch: return
	_needs_checkpoint = true
	_active.clear()
	_local_pending = ""
	_pickup_waiting.clear()
	_event_queue.clear()
	Util.simple_message(message)

func is_busy() -> bool:
	return _needs_checkpoint or has_active_transactions()

func has_active_transactions() -> bool:
	return not _active.is_empty() or not _local_pending.is_empty() or not _pickup_waiting.is_empty() or not _event_queue.is_empty() or _effects > 0

func requires_checkpoint() -> bool:
	return _needs_checkpoint

func can_restore_checkpoint() -> bool:
	return not has_active_transactions()

func on_checkpoint_restored() -> void:
	_needs_checkpoint = false
	_active.clear()
	_local_pending = ""
	_effects = 0
	_local_offers.clear()
	_rejected.clear()
	_pickup_waiting.clear()
	_event_queue.clear()
	account.pending.clear()
	_project_balance()

func serialize_campaign() -> Dictionary:
	var data: Dictionary = account.serialize() if _host() and _initialized and not is_busy() else {}
	if not data.is_empty(): data["campaign_id"] = _campaign
	return data

func restore_campaign(data: Dictionary) -> bool:
	if not account.restore(data): return false
	_campaign = str(data.get("campaign_id", ""))
	_initialized = true
	if not _epoch.is_empty(): _retired_epochs[_epoch] = true
	_epoch = "%d-%d" % [Time.get_ticks_usec(), randi()]
	_accept_epoch_change = true
	_sequence = -1
	_balance = account.balance
	_ready_player = null
	return true

func serialize_player() -> Dictionary:
	return {"version": 1, "receipts": _local_receipts.duplicate(true)}

func restore_player(data: Dictionary) -> bool:
	if not valid_player(data): return false
	_local_receipts = data.receipts.duplicate(true)
	_local_pending = ""
	return true

static func valid_player(data: Dictionary) -> bool:
	if int(data.get("version", 0)) != 1 or not data.get("receipts") is Dictionary: return false
	for key in data.receipts:
		if not key is String or not data.receipts[key] is bool: return false
	return true
