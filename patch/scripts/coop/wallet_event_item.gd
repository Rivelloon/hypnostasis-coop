extends EventItem
const MPSession = preload("res://scripts/mp/session/mp_session.gd")
var _wallet_host_only := false

func custom_activate():
	if item != null and item.unique_name == "silver_coin" and method == Method.GIVE:
		var wallet := get_node_or_null("/root/MPSession/PurchaseCoordinator")
		if wallet != null: wallet.queue_event_coin(self)
		else: Util.simple_message("Co-op wallet is not ready. This reward has not been collected.")
		return
	# Preserve the prototype's host-only spawned/keychain reward rule.
	if _wallet_host_only and MPSession.client_online() and (method == Method.SPAWN or (item != null and item.item_category == G.ItemCategory.KEY_ITEM_KEYCHAIN)):
		return
	super()
