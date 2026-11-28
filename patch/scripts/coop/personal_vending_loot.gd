extends EventLoot

func custom_activate() -> void:
	var claims=get_node_or_null("/root/MPSession/CampaignItems")
	if claims==null or not claims.online(): super(); return
	claims.request(get_parent(),"vending","vending_machine")
