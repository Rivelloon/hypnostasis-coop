extends EventItem
const MPSession = preload("res://scripts/mp/session/mp_session.gd")
var _wallet_host_only := false
var _coop_corvid_reward_spawned := false
var _coop_corvid_pending := false
var _coop_corvid_uncertain := false

func _is_corvid_reward() -> bool:
	var world = Util.World()
	return world != null and world.scene_file_path == "res://scenes/apartment/apartment1.scn" and world.get_node_or_null("NPCs/crow_male/InteractSit/EventProperties") == self and method == Method.SPAWN and item != null and item.unique_name == "small_tablet_corvid"

func custom_activate():
	var session = get_node_or_null("/root/MPSession")
	if session == null or not session.is_online(): super(); return
	var claims = session.get_node("CampaignItems")
	if item != null and method == Method.GIVE and item.unique_name != "silver_coin":
		if claims.Policy.equipment(item.unique_name) or claims.Policy.supplies(item.unique_name) or item.unique_name == "scarab":
			claims.scripted_reward(self,item.unique_name,int(item.quantity))
			return
	if item != null and method == Method.SPAWN:
		# This exchange runs on its reader, unlike shared scene events. Forward
		# the client's authored reward to the host before the local eye callback.
		if _is_corvid_reward():
			if multiplayer.is_server(): _spawn_corvid_reward()
			elif not _coop_corvid_pending:
				_coop_corvid_pending = true
				add_to_group("CoopInventoryTransactions")
				_retry_corvid_reward()
			return
		if multiplayer.is_server():
			var pickup = load(item.pickup_path).instantiate()
			pickup.item_data = item.duplicate(true)
			pickup.set_meta("coop_world_reward",true)
			Util.World().add_child(pickup)
			pickup.global_position = item_spawn_reference_point.global_position
		return

	if item != null and item.unique_name == "silver_coin" and method == Method.GIVE:
		var wallet := get_node_or_null("/root/MPSession/PurchaseCoordinator")
		if wallet != null: wallet.queue_event_coin(self)
		else: Util.simple_message("Co-op wallet is not ready. This reward has not been collected.")
		return
	# Preserve the prototype's host-only spawned/keychain reward rule.
	if _wallet_host_only and MPSession.client_online() and (method == Method.SPAWN or (item != null and item.item_category == G.ItemCategory.KEY_ITEM_KEYCHAIN)):
		return
	super()

@rpc("any_peer", "call_remote", "reliable")
func _request_corvid_reward() -> void:
	var session = get_node_or_null("/root/MPSession")
	if not multiplayer.is_server() or session == null or not session.is_online() or not _is_corvid_reward(): return
	if multiplayer.get_remote_sender_id() not in session.peers_in_scene(): return
	var saves = session.get_node("MPSaves")
	if saves.saving() or saves.loading(): return
	_spawn_corvid_reward()
	if _coop_corvid_reward_spawned: _corvid_reward_done.rpc_id(multiplayer.get_remote_sender_id())

@rpc("authority", "call_remote", "reliable")
func _corvid_reward_done() -> void:
	_coop_corvid_pending = false
	_coop_corvid_uncertain = false

func _retry_corvid_reward() -> void:
	for attempt in range(24):
		if not _coop_corvid_pending or not is_inside_tree(): return
		var session = get_node_or_null("/root/MPSession")
		if session == null or not session.is_online(): break
		_request_corvid_reward.rpc_id(1)
		await get_tree().create_timer(.5, true).timeout
	if _coop_corvid_pending:
		_coop_corvid_uncertain = true
		push_warning("Corvid reward outcome unconfirmed; restore a party checkpoint.")

func is_busy() -> bool: return _coop_corvid_pending
func requires_checkpoint() -> bool: return _coop_corvid_uncertain
func can_restore_checkpoint() -> bool: return not _coop_corvid_pending or _coop_corvid_uncertain

func _spawn_corvid_reward() -> void:
	if _coop_corvid_reward_spawned or not _is_corvid_reward() or not is_instance_valid(item_spawn_reference_point): return
	var pickup = load(item.pickup_path).instantiate()
	pickup.item_data = item.duplicate(true)
	pickup.set_meta("coop_world_reward", true)
	Util.World().add_child(pickup)
	pickup.global_position = item_spawn_reference_point.global_position
	_coop_corvid_reward_spawned = true
	print("COOP_CORVID_REWARD: spawned authored unique tablet")

func save_vars(node_data):
	super(node_data)
	if _is_corvid_reward(): node_data["_coop_corvid_reward_spawned"] = _coop_corvid_reward_spawned

func load_vars(node_data):
	super(node_data)
	_coop_corvid_reward_spawned = bool(node_data.get("_coop_corvid_reward_spawned", false))
