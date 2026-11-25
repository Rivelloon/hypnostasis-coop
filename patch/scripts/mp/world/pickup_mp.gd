




extends PickUp

var net: Node

func interact():
	if is_instance_valid(net) and net.claim_needed():
		net.request_claim(self)
		return
	_stock_interact()


func interact_now() -> void :
	_stock_interact()

func _stock_interact() -> void :


	var owned_weapon: bool = item_data is InventoryItemDataWeapon and Util.Player().has_item_anywhere(item_data.unique_name)
	if is_instance_valid(net) and net.claim_needed() and owned_weapon:
		Util.simple_message(L10n.tr_prop("prop_pickup_already_own_weapon"))
		if event:
			event.activate()
		return
	super.interact()
	if is_queued_for_deletion() and is_instance_valid(net):
		var shared: = get_node_or_null("/root/MPSession/SharedItems")
		if shared:
			shared.local_picked_up(item_data.unique_name)
		# Receipt and inventory change precede the host's successful-claim commit.
		net.picked_up(self)
