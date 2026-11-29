extends Node


const ITEM_PATH_PREFIX = "res://entities/items/"
const ITEM_PATH_SUFFIX = ".tscn"




class LootEntry:
	var id: StringName
	var weight: float
	var count: int
	var resource: Resource

	func _init(_id: String, _weight: float, _count: int = 1, _resource: Resource = null):
		id = &"" if _id == "null" else StringName(_id)
		weight = _weight
		count = _count
		resource = _resource


var _pool_cache: Dictionary = {}


@onready var items_pool_paper_box: Array[LootEntry] = _make_pool("paper_box", [
	{w = 1.0, id = "powder_white"}, 
	{w = 1.0, id = "gauze"}, 
	{w = 1.0, id = "powder_black"}, 
	{w = 0.5, id = "powder_green"}, 
	{w = 0.2, id = "refreshment_beer", c = 1}, 
	{w = 0.2, id = "refreshment_beer2", c = 1}, 
	{w = 0.2, id = "refreshment_chips", c = 1}, 
	{w = 0.2, id = "refreshment_chocolate_bar", c = 1}, 
	{w = 0.5, id = "scrap_metal"}, 
	{w = 1.0, id = "null"}, 
], true)

@onready var items_pool_tool_box: Array[LootEntry] = _make_pool("tool_box", [
	{w = 1.0, id = "scrap_metal"}, 
	{w = 1.0, id = "gas_canister"}, 
], true)

@onready var items_pool_medicine_chest: Array[LootEntry] = _make_pool("med_chest", [
	{w = 1.0, id = "gauze"}, 
	{w = 1.0, id = "powder_white"}, 
	{w = 1.0, id = "fluid_pack"}, 
	{w = 1.0, id = "painkiller"}, 
	{w = 1.0, id = "antiemetics"}, 
	{w = 1.0, id = "antibiotics"}, 
	{w = 1.0, id = "inhaler"}, 
], true)

@onready var items_pool_vending: Array[LootEntry] = _make_pool("vending", [
	{w = 1.0, id = "refreshment_beer", c = 1}, 
	{w = 1.0, id = "refreshment_beer2", c = 1}, 
	{w = 1.0, id = "refreshment_chips", c = 1}, 
	{w = 1.0, id = "refreshment_energy_drink", c = 1}, 
	{w = 1.0, id = "refreshment_pizza_slice", c = 1}, 
	{w = 1.0, id = "refreshment_chocolate_bar", c = 1}, 
	{w = 0.5, id = "refreshment_vodka", c = 1}, 
], true)


@onready var items_pool_stasis: Array[LootEntry] = _make_pool("stasis", [
	{w = 1.0, id = "powder_white", c = 1}, 
], true)



func _loot_table_events(npc_name: String) -> Array[LootEntry]:
	match npc_name:
		"ghoul", "ghoul2", "ghoul3", "ghoul_female", "cyclops", "infested", "paranoia", "hatred":
			return _make_pool("ghoul_common", [
				{w = 1.0, id = "powder_white", c = 1}, 
				{w = 1.0, id = "powder_black", c = 1}, 
				{w = 0.5, id = "scrap_metal", c = 1}, 
				{w = 0.1, id = "refreshment_energy_drink", c = 1}, 
				{w = 0.1, id = "refreshment_pizza_slice", c = 1}, 
				{w = 0.1, id = "refreshment_chocolate_bar", c = 1}, 
				{w = 0.1, id = "refreshment_beer2", c = 1}, 
				{w = 0.1, id = "refreshment_beer", c = 1}, 
				{w = 1.0, id = "null"}, 
			])
		"cradle":
			return _make_pool("cradle", [
				{w = 1.0, id = "powder_white", c = 1}, 
				{w = 1.0, id = "mandrake_roots", c = 1}, 
				{w = 1.0, id = "powder_green", c = 1}, 
				{w = 1.0, id = "glowing_moss", c = 1}, 
				{w = 1.0, id = "null", c = 1}, 
			])
		"trauma", "folded", "creation":
			return _make_pool("trauma_group", [
				{w = 1.0, id = "powder_black", c = 1}, 
				{w = 1.0, id = "powder_green", c = 1}, 
				{w = 1.0, id = "powder_white", c = 1}, 
				{w = 1.0, id = "null", c = 1}, 
			])
		"vending_machine":
			return items_pool_vending
		"alcoholic":
			return _make_pool("alcoholic", [
				{w = 1.0, id = "refreshment_beer", c = 1}, 
				{w = 1.0, id = "refreshment_beer2", c = 1}, 
				{w = 0.5, id = "refreshment_vodka", c = 1}, 
				{w = 0.25, id = "throwable_bottle", c = 1}, 
				{w = 0.25, id = "throwable_brick", c = 1}, 
				{w = 1.0, id = "null", c = 0.5}, 
			])
		"addiction":
			return _make_pool("addiction", [
				{w = 1.0, id = "painkiller", c = 1}, 
			])
		"writhe":
			return _make_pool("writhe", [
				{w = 1.0, id = "painkiller", c = 1}, 
				{w = 1.0, id = "gauze", c = 1}, 
				{w = 1.0, id = "powder_black", c = 1}, 
				{w = 1.0, id = "powder_white", c = 1}, 
			])
		"brute":
			return _make_pool("brute", [
				{w = 1.0, id = "painkiller", c = 1}, 
				{w = 1.0, id = "powder_black", c = 1}, 
				{w = 1.0, id = "scrap_metal", c = 1}, 
				{w = 0.5, id = "stimulant", c = 1}, 
			])
		"hanged":
			return _make_pool("hanged", [
				{w = 1.0, id = "powder_white", c = 1}, 
				{w = 1.0, id = "powder_green", c = 1}, 
				{w = 0.5, id = "fluid_pack", c = 1}, 
				{w = 1.0, id = "refreshment_beer", c = 1}, 
				{w = 1.0, id = "null", c = 0.5}, 
			])
		"slug":
			return _make_pool("slug", [
				{w = 1.0, id = "powder_white", c = 1}, 
				{w = 1.0, id = "powder_green", c = 1}, 
				{w = 0.5, id = "fluid_pack", c = 1}, 
				{w = 0.5, id = "null", c = 0.5}, 
			])
		"rotten":
			return _make_pool("rotten", [
				{w = 1.0, id = "fluid_pack", c = 1}, 
				{w = 1.0, id = "powder_green", c = 1}, 
				{w = 1.0, id = "powder_black", c = 1}, 
			])
		"schizo":
			return _make_pool("schizo", [
				{w = 1.0, id = "powder_white", c = 1}, 
				{w = 1.0, id = "scrap_metal", c = 1}, 
				{w = 0.5, id = "sedative", c = 1}, 
			])
		"bound", "dysmorphia":
			return _make_pool("bound_group", [
				{w = 1.0, id = "gauze", c = 1}, 
				{w = 1.0, id = "powder_white", c = 1}, 
			])
		"driller":
			return _make_pool("driller", [
				{w = 1.0, id = "scrap_metal", c = 1}, 
				{w = 1.0, id = "powder_black", c = 1}, 
			])
		"torcher":
			return _make_pool("torcher", [
				{w = 2.0, id = "fluid_pack", c = 1}, 
				{w = 1.0, id = "powder_black", c = 1}, 
			])
		"cultist":
			return _make_pool("cultist", [
				{w = 0.25, id = "powder_crimson", c = 1}, 
				{w = 1.0, id = "powder_green", c = 1}, 
				{w = 1.0, id = "powder_white", c = 1}, 
				{w = 1.0, id = "powder_black", c = 1}, 
				{w = 1.0, id = "scrap_metal", c = 1}, 
			])
		"butcher":
			return _make_pool("butcher", [
				{w = 1.0, id = "scrap_metal", c = 1}, 
				{w = 1.0, id = "powder_white", c = 1}, 
				{w = 1.0, id = "powder_black", c = 1}, 
				{w = 0.5, id = "refreshment_ham", c = 1}, 
				{w = 0.25, id = "refreshment_beer", c = 1}, 
				{w = 0.25, id = "refreshment_beer2", c = 1}, 
			])
		"butcher_frog", "butcher_bear", "butcher_rabbit":
			return _make_pool("butcher_boss", [
				{w = 1.0, id = "silver_coin", c = 1}, 
			])
		"teddy":
			return _make_pool("teddy", [
				{w = 1.0, id = "gauze", c = 1}, 
				{w = 1.0, id = "scrap_metal", c = 1}, 
			])
		"anemone":

			return _make_pool("anemone", [
				{w = 1.0, id = "glowing_moss", c = 1}, 
				{w = 1.0, id = "powder_crimson", c = 1}, 
			])
		"rupture":
			return _make_pool("rupture", [
				{w = 1.0, id = "fluid_pack", c = 1}, 
				{w = 1.0, id = "powder_white", c = 1}, 
				{w = 1.0, id = "powder_black", c = 1}, 
				{w = 0.5, id = "glowing_moss", c = 1}, 
				{w = 0.5, id = "mandrake_roots", c = 1}, 
			])
		"vicar":
			return _make_pool("vicar", [
				{w = 1.0, id = "accessory_amber_amulet", c = 1}, 
			])
		"victim":
			return _make_pool("victim", [
				{w = 1.0, id = "refreshment_ham", c = 1}, 
			])
		"cure":
			return _make_pool("cure", [
				{w = 1.0, id = "gas_canister", c = 1}, 
				{w = 0.25, id = "powder_green", c = 1}, 
				{w = 0.5, id = "scrap_metal", c = 1}, 
			])

	return []



func spawn_loot(item_pool_enum: int, position: Vector3) -> void :
	var pool = _get_pickup_pool_by_enum(item_pool_enum)
	if pool.is_empty():
		return

	var entry = _pick_weighted(pool)
	if entry == null or entry.id == &"" or entry.resource == null:
		return
	var pickup = entry.resource.instantiate()
	pickup.set_meta("coop_world_reward",true)
	Util.World().add_child(pickup)
	pickup.global_position = position


func get_event_loot(npc_name: String) -> Dictionary:
	var pool = _loot_table_events(npc_name)
	if pool.is_empty():
		return {}

	var entry = _pick_weighted(pool)
	if entry == null or entry.id == &"":
		return {"unique_name": "null", "count": 1}

	return {"unique_name": str(entry.id), "count": entry.count}



func _get_pickup_pool_by_enum(idx: int) -> Array[LootEntry]:
	match idx:
		G.ItemPool.PAPER_BOX: return items_pool_paper_box
		G.ItemPool.TOOL_BOX: return items_pool_tool_box
		G.ItemPool.MEDICINE_CHEST: return items_pool_medicine_chest
		G.ItemPool.STASIS: return items_pool_stasis
	return []



func _make_pool(cache_key: String, raw_data: Array, load_res: bool = false) -> Array[LootEntry]:
	if cache_key in _pool_cache:
		return _pool_cache[cache_key]

	var new_pool: Array[LootEntry] = []
	for d in raw_data:
		var w = d.get("w", 1.0)
		var id = d.get("id", "null")
		var c = d.get("c", 1)
		var custom_path = d.get("custom_path", "")

		var res: Resource = null
		if load_res and id != "null":
			var path = ""

			if custom_path != "":
				path = custom_path
			else:
				path = ITEM_PATH_PREFIX + id + ITEM_PATH_SUFFIX

			if ResourceLoader.exists(path):
				res = load(path)
			else:
				printerr("Loot Table Error: Could not find resource at: ", path)

		new_pool.append(LootEntry.new(id, w, c, res))

	_pool_cache[cache_key] = new_pool
	return new_pool

func _pick_weighted(pool: Array[LootEntry]) -> LootEntry:
	if pool.is_empty(): return null

	var total_w = 0.0
	for e in pool: total_w += e.weight

	var r = randf() * total_w
	var current_w = 0.0
	for e in pool:
		current_w += e.weight
		if r <= current_w:
			return e
	return pool.back()
