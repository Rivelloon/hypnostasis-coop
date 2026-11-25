extends "res://scripts/vgui/hud.gd"

func toggle_shop():
	if not is_shop_open():
		# Network stock refreshes can reopen during the same frame. Detach old
		# rows before the original code builds/indexes the new merchant's rows.
		for child in message_shop.get_children():
			message_shop.remove_child(child)
			child.queue_free()
	super()

func input_shop(input: String):
	var coordinator := get_node_or_null("/root/MPSession/PurchaseCoordinator")
	if coordinator != null and input == "buy" and _shop_currency == "silver_coin" and _shop_item_index < message_shop.get_child_count() - 1:
		var selected = message_shop.get_child(_shop_item_index)
		if selected.limit <= 0: return
		var owner := _shop_owner
		var item: String = selected.item_name
		end_multiple_messages()
		toggle_shop()
		coordinator.request_purchase(owner, item)
		return
	super(input)
