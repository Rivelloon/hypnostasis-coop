extends Node
## Host-authorized, once-per-campaign equipment entitlements.
## A receipt is saved WITH the inventory that received it, never independently.
const RewardLedger := preload("res://scripts/coop/reward_ledger.gd")
const Effigies := preload("res://scripts/coop/effigy_achievements.gd")
const RETRY_INTERVAL := 2.0
var _ledger = RewardLedger.new()
var _token: String = ""
var _campaign: String = ""
var _local_receipts: Dictionary = {}
var _effigy_discoveries := {}
var _effigy_confirmed := {}
const Runes = preload("res://scripts/coop/rune_achievements.gd")
const Elixirs = preload("res://scripts/coop/elixir_achievements.gd")
var _elixir_account := Elixirs.new()
var _local_brews := {}
var _team_brews := {}
var _rune_account := Runes.new()
var _rune_upgrades := {}
var _achievement_offers := {}
var _local_owed: Dictionary = {}
var _no_room_notified: Dictionary = {}
var _approved: Dictionary = {}
var _announced: Dictionary = {}
var _begun: Dictionary = {}
var _confirmed: Dictionary = {}
var _local_begin: Dictionary = {}
var _unidentified_collectors: Dictionary = {}
var _local_ready: bool = false
var _ready_player: Node
var _accum: float = 0.0
var _ready_nonce: String = ""
var _retired_tutorial_world: WeakRef

func _session() -> Node:
	return get_parent()

func _online() -> bool:
	return _session().is_online()

func _host() -> bool:
	return not _online() or multiplayer.is_server()

func _me() -> int:
	return multiplayer.get_unique_id() if _online() else 1

func _saves() -> Node:
	return _session().get_node_or_null("MPSaves")

func _player_id(peer: int) -> String:
	var saves: Node = _saves()
	if saves == null:
		return ""
	if saves.has_method("player_id_for_peer"):
		return str(saves.player_id_for_peer(peer))
	if peer == _me():
		return str(saves.player_id)
	return str(saves._peer_ids.get(peer, ""))

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	reset_campaign()
	multiplayer.peer_disconnected.connect(_on_disconnected)
	multiplayer.server_disconnected.connect(_on_server_disconnected)

func reset_campaign() -> void:
	var economy = get_node_or_null("../CampaignItems")
	if economy != null: economy.reset_campaign()
	var id := "%d-%08x" % [Time.get_ticks_usec(), randi()]
	_ledger.reset(id)
	_campaign = id if _host() else ""
	_local_receipts.clear()
	_effigy_discoveries.clear()
	_team_brews.clear()
	_local_brews.clear()
	_rune_upgrades.clear()
	_retired_tutorial_world = null
	_reset_delivery()

func _reset_delivery() -> void:
	_achievement_offers.clear()
	_token = "%d-%08x" % [Time.get_ticks_usec(), randi()]
	_ready_nonce = "%d-%08x" % [Time.get_ticks_usec(), randi()]
	_local_owed.clear()
	_no_room_notified.clear()
	_approved.clear()
	_announced.clear()
	_begun.clear()
	_confirmed.clear()
	_local_begin.clear()
	_unidentified_collectors.clear()
	_local_ready = false
	_ready_player = null

## Only the approved original tutorial departure calls this, on every member,
## immediately before clearing the temporary inventory and saving the scene.
func retire_tutorial_equipment() -> void:
	var world = Util.World()
	if not _online() or world == null or world.scene_file_path != "res://scenes/transition/tutorial.tscn":
		return
	if _retired_tutorial_world != null and _retired_tutorial_world.get_ref() == world:
		return
	if _host(): _ledger.retire_tutorial_equipment()
	for item in RewardLedger.TUTORIAL_EQUIPMENT:
		_local_receipts.erase(item)
	_reset_delivery()
	_retired_tutorial_world = weakref(world)
	print("COOP_TUTORIAL_EQUIPMENT_RETIRED: campaign=", _campaign)

func _delivery_context() -> String:
	var world = Util.World()
	if world == null or (_retired_tutorial_world != null and _retired_tutorial_world.get_ref() == world):
		return ""
	if not _online(): return world.scene_file_path
	var barrier = _session().get_node_or_null("SceneBarrier")
	var saves = _saves()
	if barrier == null or barrier.is_waiting() or barrier._scene != world.scene_file_path:
		return ""
	if saves != null and (saves.loading() or saves.part_pending()): return ""
	var epoch: int = barrier._epoch if _host() else barrier._completed_epoch
	return "%s|%s|%d" % [barrier._scene, barrier._context, epoch]

func _announce_local() -> void:
	var context := _delivery_context()
	if not _local_ready or context.is_empty(): return
	if _host():
		_approved[_me()] = true
		_announced[_me()] = {"receipts": export_player_receipts(), "context": context, "nonce": _ready_nonce}
		_try_begin(_me())
	elif _online():
		_ready_request.rpc_id(1, export_player_receipts(), context, _ready_nonce)

func serialize_ledger() -> Dictionary:
	var data:Dictionary = _ledger.serialize() if _host() else {}
	if _host(): data["economy"] = get_node("../CampaignItems").serialize_campaign()
	if _host():
		data["effigy_discoveries"] = _effigy_discoveries.duplicate()
		if not _team_brews.is_empty(): data["elixir_brews"] = _team_brews.duplicate()
		data["rune_upgrades"] = _rune_upgrades.duplicate()
	return data

func restore_ledger(data: Dictionary) -> bool:
	if not _host() or not _ledger.restore(data):
		return false
	_campaign = _ledger.campaign_id
	get_node("../CampaignItems").restore_campaign(data.get("economy",{}))
	_retired_tutorial_world = null
	_reset_delivery()
	return true

func export_player_receipts() -> Dictionary:
	var economy = get_node_or_null("../CampaignItems")
	var receipts := {"version": 1, "campaign_id": _campaign, "items": _local_receipts.duplicate(true), "economy":economy.serialize_player() if economy!=null else {}}
	if not _local_brews.is_empty(): receipts["elixir_brews"] = _local_brews.duplicate()
	return receipts

## peer_id > 0: host reconciles the ledger with that player's SAVED inventory.
## peer_id == 0: this process restores its own saved inventory receipts.
func restore_player_receipts(data: Dictionary, peer_id: int = 0) -> void:
	var items: Dictionary = data.get("items", {}) if data.get("items", {}) is Dictionary else {}
	var campaign: String = str(data.get("campaign_id", ""))
	if peer_id > 0 and _host():
		_ledger.replace_receipts(_player_id(peer_id), items if campaign == _ledger.campaign_id else {})
		_begun.erase(peer_id)
		_confirmed.erase(peer_id)
		_approved.erase(peer_id)
		_announced.erase(peer_id)
		return
	_local_ready = false
	_ready_player = null
	_local_begin.clear()
	get_node("../CampaignItems").restore_player(data.get("economy",{}))
	_ready_nonce = "%d-%08x" % [Time.get_ticks_usec(), randi()]
	_local_owed.clear()
	_local_receipts.clear()
	_campaign = campaign
	_local_brews = Elixirs.valid_awards(data.get("elixir_brews", {}))
	for item in items:
		if items[item] == true and _eligible(str(item)):
			_local_receipts[str(item)] = true
	if _host():
		_ledger.replace_receipts(_player_id(_me()), _local_receipts if campaign == _ledger.campaign_id else {})
		_begun.erase(_me())
		_confirmed.erase(_me())
		_approved.erase(_me())
		_announced.erase(_me())

## Call locally AFTER inventory restoration; the host also calls with the peer ID
## after restoring/reconciling its saved part. Both gates must open before grants.
func on_player_state_restored(peer_id: int = 0) -> void:
	if peer_id > 0 and _host() and peer_id != _me():
		_approved[peer_id] = true
		_try_begin(peer_id)
		return
	var player = Util.Player()
	if player == null or not player.is_inside_tree():
		return
	if _ready_player != player:
		_local_begin.clear()
		_confirmed.erase(_me())
		_ready_nonce = "%d-%08x" % [Time.get_ticks_usec(), randi()]
	_ready_player = player
	_local_ready = true
	_announce_local()

@rpc("any_peer", "call_remote", "reliable")
func _ready_request(receipts: Dictionary, context: String, nonce: String) -> void:
	if not _host() or context.is_empty() or context != _delivery_context() or nonce.is_empty():
		return
	var peer: int = multiplayer.get_remote_sender_id()
	_announced[peer] = {"receipts": receipts, "context": context, "nonce": nonce}
	_try_begin(peer)

func _begin_identity(campaign: String, token: String, context: String, nonce: String) -> Dictionary:
	return {"campaign": campaign, "token": token, "context": context, "nonce": nonce}

func _peer_confirmed(peer: int, context: String) -> bool:
	if _begun.get(peer, "") != context or not _announced.has(peer): return false
	var nonce: String = str(_announced[peer].get("nonce", ""))
	return not nonce.is_empty() and _confirmed.get(peer, {}) == _begin_identity(_ledger.campaign_id, _token, context, nonce)

## Local restored inventory readiness precedes the campaign-token handshake.
## Mutations must use the accepted generation, never an old token paired with
## a new scene/load context. This does not require every other player to ACK.
func transaction_context() -> String:
	var delivery := _delivery_context()
	if delivery.is_empty() or not _local_ready or _ready_player!=Util.Player() or _campaign.is_empty():return ""
	if _host():
		if not _peer_confirmed(_me(),delivery):return ""
	elif _local_begin!=_begin_identity(_campaign,_token,delivery,_ready_nonce):return ""
	return _token+"|"+delivery

## Save admission must precede freeze: freezing first would stop this handshake.
## A sent begin is not proof the recipient accepted its campaign and receipts.
func ready_for_checkpoint() -> bool:
	if not _online(): return true
	var context := _delivery_context()
	if context.is_empty() or not _local_ready or _ready_player != Util.Player() or _campaign.is_empty(): return false
	if _host():
		if not _peer_confirmed(_me(), context): return false
		for peer in multiplayer.get_peers():
			if not _peer_confirmed(peer, context): return false
		return true
	return _local_begin == _begin_identity(_campaign, _token, context, _ready_nonce)

func _try_begin(peer: int) -> void:
	var context := _delivery_context()
	if not _host() or context.is_empty() or not _approved.has(peer) or not _announced.has(peer): return
	var announcement: Dictionary = _announced[peer]
	if str(announcement.get("context", "")) != context or _peer_confirmed(peer, context): return
	var id: String = _player_id(peer)
	if id.is_empty(): return
	if _begun.get(peer, "") != context:
		# Reconcile only the first begin. Retries must not re-import stale receipts.
		var advertised: Dictionary = announcement.receipts
		if str(advertised.get("campaign_id", "")) == _ledger.campaign_id:
			var items: Dictionary = advertised.get("items", {}) if advertised.get("items", {}) is Dictionary else {}
			for item in items:
				if items[item] == true and _eligible(str(item)):
					_ledger.acknowledge(id, str(item))
		if _unidentified_collectors.has(peer):
			for item in _unidentified_collectors[peer]:
				_ledger.acknowledge(id, str(item))
			_unidentified_collectors.erase(peer)
		_begun[peer] = context
	var receipts: Dictionary = _ledger.receipts_for(id)
	var identity := _begin_identity(_ledger.campaign_id, _token, context, str(announcement.nonce))
	if peer == _me():
		if _local_begin != identity:
			_begin_local(_ledger.campaign_id, _token, receipts)
			_local_begin = identity
		_confirmed[peer] = identity
		_offer_peer(peer)
	else:
		# Periodic ready announcements retry an unconfirmed begin, with the same
		# delivery token. Acceptance on the recipient is idempotent.
		_begin_delivery.rpc_id(peer, _ledger.campaign_id, _token, receipts, context, str(announcement.nonce))

@rpc("authority", "call_remote", "reliable")
func _begin_delivery(campaign: String, token: String, receipts: Dictionary, context: String, nonce: String) -> void:
	if not _local_ready or context.is_empty() or context != _delivery_context() or nonce != _ready_nonce:
		return
	var identity := _begin_identity(campaign, token, context, nonce)
	if _local_begin != identity:
		_begin_local(campaign, token, receipts)
		_local_begin = identity
	_send_begin_accepted(campaign, token, context, nonce)

func _send_begin_accepted(campaign: String, token: String, context: String, nonce: String) -> void:
	_begin_accepted.rpc_id(1, campaign, token, context, nonce)

@rpc("any_peer", "call_remote", "reliable")
func _begin_accepted(campaign: String, token: String, context: String, nonce: String) -> void:
	if not _host() or context.is_empty() or context != _delivery_context() or campaign != _ledger.campaign_id or token != _token: return
	var peer: int = multiplayer.get_remote_sender_id()
	if not _approved.has(peer) or not _announced.has(peer) or _begun.get(peer, "") != context: return
	if str(_announced[peer].get("nonce", "")) != nonce or nonce.is_empty(): return
	_confirmed[peer] = _begin_identity(campaign, token, context, nonce)
	_offer_peer(peer)

func _begin_local(campaign: String, token: String, receipts: Dictionary) -> void:
	if not _host():
		_effigy_discoveries.clear()
		_team_brews.clear()
		if _campaign != campaign: _local_brews.clear()
		_rune_upgrades.clear()
	_campaign = campaign
	_token = token
	_local_receipts = receipts.duplicate(true)
	_local_owed.clear()
	_no_room_notified.clear()

func _eligible(item: String) -> bool:
	return preload("res://scripts/coop/item_policy.gd").equipment(item)

## Called only by host NetPickups AFTER the collector reports successful insertion
## and the host verifies the outstanding claim, before the world pickup is removed.
func host_confirm_pickup(item: InventoryItemData, collector_peer: int) -> void:
	if not _host() or item == null or not _eligible(item.unique_name):
		return
	_authorize(item.unique_name, collector_peer)

## Integration hook for an authoritative scripted reward, not a client RPC.
func authorize_scripted_reward(item: String, collector_peer: int = 0) -> bool:
	if not _host() or not _eligible(item):
		return false
	_authorize(item, collector_peer)
	return true

func _authorize(item: String, collector_peer: int) -> void:
	_ledger.unlock(item)
	if collector_peer > 0:
		var id: String = _player_id(collector_peer)
		if not id.is_empty():
			_ledger.acknowledge(id, item)
		else:
			if not _unidentified_collectors.has(collector_peer):
				_unidentified_collectors[collector_peer] = {}
			_unidentified_collectors[collector_peer][item] = true
		if collector_peer == _me():
			_local_receipts[item] = true
	for peer in _begun:
		_offer_peer(int(peer))

## A local successful pickup is proof for its own receipt, not permission to unlock
## any teammate's equipment. The host's successful-claim hook authorizes sharing.
func local_picked_up(item: String) -> void:
	if _eligible(item) and not _campaign.is_empty():
		_local_receipts[item] = true

func record_brew(item: String) -> void:
	if not _online() or not Elixirs.IDS.has(item): return
	_local_brews[Elixirs.IDS[item]] = true
	if _host(): _team_brews.merge(_local_brews)
	_announce_local()

func _offer_peer(peer: int) -> void:
	var context := _delivery_context()
	if context.is_empty() or not _peer_confirmed(peer, context):
		return
	var receipts: Dictionary = _announced[peer].receipts
	if receipts.get("campaign_id") == _ledger.campaign_id:
		_team_brews.merge(Elixirs.valid_awards(receipts.get("elixir_brews", {})))
	if peer != _me() and (not _effigy_discoveries.is_empty() or not _rune_upgrades.is_empty() or not _team_brews.is_empty()):
		var offer := [context, _announced[peer].nonce, _effigy_discoveries.size(), _rune_upgrades.size(), _team_brews.size()]
		if _achievement_offers.get(peer) != offer:
			_achievement_offer.rpc_id(peer, _ledger.campaign_id, _token, _announced[peer].nonce, _effigy_discoveries.keys(), _rune_upgrades, _team_brews)
			_achievement_offers[peer] = offer
	var pending: Array[String] = _ledger.pending(_player_id(peer))
	if pending.is_empty():
		return
	if peer == _me():
		_accept_offer(_ledger.campaign_id, _token, pending)
	else:
		_offer.rpc_id(peer, _ledger.campaign_id, _token, pending)

@rpc("authority", "call_remote", "reliable")
func _achievement_offer(campaign: String, token: String, nonce: String, items: Array, runes: Dictionary, brews: Dictionary) -> void:
	if campaign != _campaign or token != _token or nonce != _ready_nonce: return
	for item in items:
		if Effigies.SCENES.has(item): _effigy_discoveries[item] = true
	_rune_upgrades.merge(Runes.valid_awards(runes))
	_team_brews.merge(Elixirs.valid_awards(brews))

func host_discovered_effigy(scene: String, path: String, item: String) -> void:
	if _online() and _host() and Effigies.source_matches(scene, path, item):
		_effigy_discoveries[item] = true
		for peer in _begun: _offer_peer(int(peer))

func restore_team_discoveries(body: Dictionary) -> void:
	_effigy_discoveries = Effigies.checkpoint_discoveries(body)
	_rune_upgrades = Runes.from_checkpoint(body)
	_team_brews = Elixirs.from_checkpoint(body)

@rpc("authority", "call_remote", "reliable")
func _offer(campaign: String, token: String, items: Array[String]) -> void:
	_accept_offer(campaign, token, items)

func _accept_offer(campaign: String, token: String, items: Array[String]) -> void:
	if not _local_ready or campaign != _campaign or token != _token:
		return
	for item in items:
		if _eligible(item):
			_local_owed[item] = true
	_give_owed()

func _give_owed() -> void:
	if not _local_ready or _local_owed.is_empty() or _delivery_context().is_empty():
		return
	var p = Util.Player()
	var saves: Node = _saves()
	if p == null or p != _ready_player or not p.is_inside_tree() or get_tree().paused:
		return
	if saves != null and saves.part_pending():
		return
	if p.inventory_control.grabbed_item_data:
		return
	for name in _local_owed.keys():
		var item: String = str(name)
		if not _local_receipts.has(item):
			var data: InventoryItemData = Items.item_table[item].duplicate(true)
			data.quantity = 1
			if not p.inventory_data.can_pick_up_item_data(data):
				if not _no_room_notified.has(item):
					_no_room_notified[item] = true
					Util.simple_message(("装备待领取，请腾出背包空间：%s" if TranslationServer.get_locale().begins_with("zh") else "Co-op equipment is waiting. Make room in your bag: %s") % data.get_display_name())
				continue
			if not p.give_item_data(data):
				continue
		# Commit receipt immediately after insertion; a lost ACK only retries the ACK.
		_local_receipts[item] = true
		_local_owed.erase(item)
		_no_room_notified.erase(item)
		if _host():
			_ledger.acknowledge(_player_id(_me()), item)
		else:
			_ack.rpc_id(1, _campaign, _token, item)

@rpc("any_peer", "call_remote", "reliable")
func _ack(campaign: String, token: String, item: String) -> void:
	if not _host() or campaign != _ledger.campaign_id or token != _token:
		return
	var peer: int = multiplayer.get_remote_sender_id()
	if _begun.has(peer) and _eligible(item):
		_ledger.acknowledge(_player_id(peer), item)

func _process(delta: float) -> void:
	_accum += delta
	if _accum < RETRY_INTERVAL:
		return
	_accum = 0.0
	_announce_local()
	var admitted := _online() and not transaction_context().is_empty()
	if _host():
		if admitted:
			# SharedProgress already merges genuine local/remote level-two unlocks into the host.
			_rune_upgrades.merge(Runes.from_levels(Util.Player()._symbol_levels))
		for peer in _approved:
			_try_begin(int(peer))
		for peer in _begun:
			_offer_peer(int(peer))
	_give_owed()
	_elixir_account.reconcile(Steamworks, _saves(), _team_brews if admitted else {})
	_rune_account.reconcile(Steamworks, _saves(), _rune_upgrades if admitted else {})
	if not _effigy_discoveries.is_empty() and admitted:
		Effigies.reconcile(Steamworks, _effigy_discoveries, _effigy_confirmed)

func _on_disconnected(peer: int) -> void:
	_achievement_offers.erase(peer)
	_approved.erase(peer)
	_announced.erase(peer)
	_begun.erase(peer)
	_confirmed.erase(peer)
	_unidentified_collectors.erase(peer)

func _on_server_disconnected() -> void:
	_local_begin.clear()
	_confirmed.clear()
	_local_ready = false
	_ready_player = null
	_local_owed.clear()
