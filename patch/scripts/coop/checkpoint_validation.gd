extends RefCounted
## Validate extensions before replacing a live world, including visited maps.
const Pressure = preload("res://scripts/coop/enemy_pressure.gd")

static func world(text: String) -> bool:
	var lines := text.split("\n")
	if lines.size()<5: return false
	var worlds=JSON.parse_string(lines[3])
	if not worlds is Dictionary or not JSON.parse_string(lines[4]) is Dictionary: return false
	for scene in worlds:
		var data=worlds[scene]
		if not data is Dictionary or not data.get("state") is Array: return false
		for row in data.state:
			if not row is Dictionary: return false
			if row.has("_coop_reward_receipts") and not preload("res://scripts/coop/reward_transaction.gd").valid_receipts(row._coop_reward_receipts): return false
			if row.has("coop_pressure"):
				if not row.coop_pressure is Dictionary: return false
				var pressure:Dictionary=row.coop_pressure.duplicate(true)
				pressure["stats"]={}
				if not Pressure.valid(pressure): return false
	return true

## Use only after captured_files has matched every original row to the live
## inventory in save order. Stock SaveGame replaces each magazine with the
## runtime weapon's count by model name; a spare has its own magazine.
static func preserve_weapon_magazines(files: Dictionary, p: Player) -> void:
	var lines := str(files.inventory).split("\n")
	var index := 0
	var changed := false
	for uuid in p.inventory_data.item_datas:
		var item: InventoryItemData = p.inventory_data.item_datas[uuid]
		if item.quantity <= 0: continue
		if item is InventoryItemDataWeapon and item.clip_size != p.get_weapon_clip_size(item.unique_name):
			var row: Dictionary = FS._item_save_dict(uuid, item)
			row["is_keychain_item"] = false
			lines[index] = JSON.stringify(row)
			changed = true
		index += 1
	if changed: files.inventory = "\n".join(lines)

static func rows(text: String) -> Array:
	var out: Array=[]
	for line in text.split("\n",false):
		var row=JSON.parse_string(line)
		if not row is Dictionary:return []
		out.append(row)
	return out

static func same(a: Variant,b: Variant) -> bool:
	return JSON.parse_string(JSON.stringify(a))==JSON.parse_string(JSON.stringify(b))

## A dragged item is temporarily owned by a UI control, outside either grid.
## Check both controls even when hidden: visibility alone does not prove that
## an outstanding drag has been returned to its inventory.
static func inventory_in_flight(p: Player) -> bool:
	if not is_instance_valid(p): return false
	var backpack = p.get("inventory_control")
	if is_instance_valid(backpack) and backpack.get("grabbed_item_data") != null: return true
	var gui = Util.GUI()
	var storage = gui.get_node_or_null("ScalingNode/InventoryStorage") if gui != null else null
	return is_instance_valid(storage) and storage.get("grabbed_item_data") != null

## Original SaveGame returns a header without checking every write. Compare
## its files to the frozen in-memory inventory, so a truncated-but-valid JSON
## prefix cannot become a new valid co-op checkpoint. No original FS override.
static func captured_files(files: Dictionary,p: Player) -> bool:
	if p==null or inventory_in_flight(p) or not files.has("data") or not world(files.data):return false
	var expected: Array=[]
	for uuid in p.inventory_data.item_datas:
		var item=p.inventory_data.item_datas[uuid]
		if item.quantity<=0:continue
		var row:Dictionary=FS._item_save_dict(uuid,item)
		row["is_keychain_item"]=false
		if item is InventoryItemDataWeapon:row["clip_size"]=p.get_weapon_clip_size(item.unique_name)
		expected.append(row)
	for item in p.inventory_data.keychain_item_datas:
		expected.append({"res_path":item.resource_path,"filename":Items.item_name_to_filename_table[item.unique_name],"is_keychain_item":true,"quantity":item.quantity})
	for name in p.notes:
		var note=p.get_note(name)
		expected.append({"res_path":note.resource_path,"is_note":true,"is_recipe":note.is_recipe,"is_keychain_item":false})
	expected.append({"found_symbols":",".join(p.alchemy_symbols.keys())})
	if not files.get("inventory") is String or not same(expected,rows(files.inventory)):return false
	var stores: Array=[]
	for i in FS.STORAGE_PAGE_SAVE_FILES:stores.append([])
	for page in p.storage_inventory_pages.size():
		var inventory=p.storage_inventory_pages[page]
		if inventory==null:continue
		for uuid in inventory.item_datas:
			var row:Dictionary=FS._item_save_dict(uuid,inventory.item_datas[uuid])
			if page>=FS.STORAGE_PAGE_SAVE_FILES:row["page"]=page
			stores[page%FS.STORAGE_PAGE_SAVE_FILES].append(row)
	for i in stores.size():
		var key="storage%d" % i
		if not files.get(key) is String or not same(stores[i],rows(files[key])):return false
	return true
