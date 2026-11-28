extends "res://scripts/mp/world/door_greed_mp.gd"

func emit(s: String) -> void:
	var session=get_node_or_null("/root/MPSession")
	if session==null or not session.is_online(): super(s); return
	if s == "offer":
		var wallet := get_node_or_null("/root/MPSession/PurchaseCoordinator")
		if wallet != null: wallet.request_action(self, "greed")
		else: Util.simple_message("Co-op wallet is not ready. Please wait.")
		return
	super(s)
