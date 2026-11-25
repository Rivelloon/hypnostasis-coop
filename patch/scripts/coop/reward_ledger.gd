extends RefCounted
## Campaign entitlements. Inventory receipts must be checkpointed with inventory.
const VERSION := 1
const TUTORIAL_EQUIPMENT: Array[String] = ["utility_flashlight", "weapon_knife"]
var campaign_id: String = ""
var _unlocks: Dictionary = {}
var _receipts: Dictionary = {}

func reset(id: String) -> void:
	campaign_id = id
	_unlocks.clear()
	_receipts.clear()

func unlock(item: String) -> bool:
	if item.is_empty() or _unlocks.has(item):
		return false
	_unlocks[item] = true
	return true

func is_unlocked(item: String) -> bool:
	return _unlocks.has(item)

## The author removes these temporary items at the approved tutorial exit.
## Keep the campaign identity; a later real-world pickup is a new entitlement.
func retire_tutorial_equipment() -> void:
	for item in TUTORIAL_EQUIPMENT:
		_unlocks.erase(item)
		for id in _receipts:
			_receipts[id].erase(item)

func acknowledge(player_id: String, item: String) -> bool:
	if player_id.is_empty() or not _unlocks.has(item):
		return false
	if not _receipts.has(player_id):
		_receipts[player_id] = {}
	if _receipts[player_id].has(item):
		return false
	_receipts[player_id][item] = true
	return true

func receipts_for(player_id: String) -> Dictionary:
	return (_receipts.get(player_id, {}) as Dictionary).duplicate(true)

func pending(player_id: String) -> Array[String]:
	var result: Array[String] = []
	if player_id.is_empty():
		return result
	var received: Dictionary = _receipts.get(player_id, {})
	for item in _unlocks:
		if not received.has(item):
			result.append(str(item))
	result.sort()
	return result

func replace_receipts(player_id: String, items: Dictionary) -> void:
	if player_id.is_empty():
		return
	var clean: Dictionary = {}
	for item in items:
		if items[item] == true and _unlocks.has(item):
			clean[str(item)] = true
	_receipts[player_id] = clean

func serialize() -> Dictionary:
	return {"version": VERSION, "campaign_id": campaign_id,
		"unlocks": _unlocks.duplicate(true), "receipts": _receipts.duplicate(true)}

func restore(data: Dictionary) -> bool:
	if int(data.get("version", 0)) != VERSION or not data.get("campaign_id") is String:
		return false
	if str(data.campaign_id).is_empty() or not data.get("unlocks") is Dictionary or not data.get("receipts") is Dictionary:
		return false
	reset(data.campaign_id)
	for item in data.unlocks:
		if item is String and data.unlocks[item] == true:
			_unlocks[item] = true
	for id in data.receipts:
		if id is String and data.receipts[id] is Dictionary:
			replace_receipts(id, data.receipts[id])
	return true
