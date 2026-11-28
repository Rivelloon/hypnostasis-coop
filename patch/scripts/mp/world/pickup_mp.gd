




extends PickUp

var net: Node

func _ready():
	var session = get_node_or_null("/root/MPSession")
	if session != null and session.is_online(): do_not_spawn_if_owned = false
	super()

func interact():
	var items = get_node_or_null("/root/MPSession/CampaignItems")
	if items != null and items.eligible_pickup(self):
		items.request_pickup(self)
		return
	if is_instance_valid(net) and net.claim_needed():
		net.request_claim(self)
		return
	_stock_interact()


func interact_now() -> void :
	_stock_interact()

func _stock_interact() -> void :


	var owned_weapon: bool = item_data is InventoryItemDataWeapon and Util.Player().has_item_anywhere(item_data.unique_name)
	if is_instance_valid(net) and net.claim_needed() and owned_weapon and str(name).begins_with("NetDrop_"):
		Util.simple_message(L10n.tr_prop("prop_pickup_already_own_weapon"))
		return
	if is_instance_valid(net) and net.claim_needed() and owned_weapon:
		# First world equipment grants a copy even if this collector bought one
		# earlier. An existing weapon must not prevent teammates' entitlement.
		if Util.Player().give_item_data(item_data):
			if event: event.activate()
			FS.safe_free(self)
	else:
		super.interact()
	if is_queued_for_deletion() and is_instance_valid(net):
		var shared: = get_node_or_null("/root/MPSession/SharedItems")
		if shared and not str(name).begins_with("NetDrop_"):
			shared.local_picked_up(item_data.unique_name)
		# Receipt and inventory change precede the host's successful-claim commit.
		net.picked_up(self)
