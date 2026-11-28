extends RefCounted
## One classification for rewards, shops and world pickup entitlements.
## Inventory transfers and crafted/purchased items never create world rewards.
static func equipment(item: String) -> bool:
	var data = Items.item_table.get(item)
	return data is InventoryItemDataEquipment or data is InventoryItemDataWeapon or data is InventoryItemDataAttachment

static func supplies(item: String) -> bool:
	var data = Items.item_table.get(item)
	return data is InventoryItemDataConsumable or item.begins_with("alchemy_ingredient_") or item == "throwable_glass_shards" or (data != null and item != "silver_coin" and data.item_category in [G.ItemCategory.AMMO,G.ItemCategory.CONSUMABLE,G.ItemCategory.MATERIAL,G.ItemCategory.THROWABLE])

static func personal_shop(item: String) -> bool:
	return equipment(item) or item == "backpack_expansion"
