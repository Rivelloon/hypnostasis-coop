extends "res://scripts/mp/world/event_loot_mp.gd"

func custom_activate():
	var session=get_node_or_null("/root/MPSession")
	if session==null or not session.is_online(): super(); return
	if item_pool == G.ItemPool.NONE and item_pool_identifier in ["butcher_frog", "butcher_bear", "butcher_rabbit"]:
		var wallet := get_node_or_null("/root/MPSession/PurchaseCoordinator")
		if wallet != null and is_instance_valid(npc): wallet.request_action(npc, "corpse_coin", item_pool_identifier)
		else: Util.simple_message("Co-op wallet is not ready. This reward has not been collected.")
		return
	var claims=get_node_or_null("/root/MPSession/CampaignItems")
	if claims!=null and claims.online() and item_pool==G.ItemPool.NONE and is_instance_valid(npc):
		claims.request(npc,"corpse",item_pool_identifier)
		return
	super()
