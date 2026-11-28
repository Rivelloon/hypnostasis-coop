extends EventItem
const MPSession = preload("res://scripts/mp/session/mp_session.gd")
var _wallet_host_only := false

func custom_activate():
	var session = get_node_or_null("/root/MPSession")
	if session == null or not session.is_online(): super(); return
	var claims = session.get_node("CampaignItems")
	if item != null and method == Method.GIVE and item.unique_name != "silver_coin":
		if claims.Policy.equipment(item.unique_name) or claims.Policy.supplies(item.unique_name) or item.unique_name == "scarab":
			claims.scripted_reward(self,item.unique_name,int(item.quantity))
			return
	if item != null and method == Method.SPAWN:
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
