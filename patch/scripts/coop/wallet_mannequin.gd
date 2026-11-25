extends "res://scripts/npc/mannequin.gd"

func _trade() -> void:
	var wallet := get_node_or_null("/root/MPSession/PurchaseCoordinator")
	if wallet != null: wallet.request_action(self, "trade")
	else: Util.simple_message("Co-op wallet is not ready. Please wait.")

func _buy_secret() -> void:
	var wallet := get_node_or_null("/root/MPSession/PurchaseCoordinator")
	if wallet != null: wallet.request_action(self, "secret")
	else: Util.simple_message("Co-op wallet is not ready. Please wait.")
