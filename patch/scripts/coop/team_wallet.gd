extends RefCounted
## Host-only account. Reservations are deliberately not serializable.
const VERSION := 1
const MAX_BALANCE := 1000000
var balance: int = 0
var sequence: int = 0
var credits: Dictionary = {}
var receipts: Dictionary = {}
var levels: Dictionary = {}
var pending: Dictionary = {}

func credit(source: String, amount: int) -> bool:
	if source.is_empty() or amount <= 0 or amount > MAX_BALANCE or credits.has(source): return false
	if balance + amount > MAX_BALANCE: return false
	credits[source] = amount
	balance += amount
	sequence += 1
	return true

func reserve(id: String, descriptor: Dictionary) -> bool:
	var cost := int(descriptor.get("cost", -1))
	if id.is_empty() or cost < 0 or cost > balance or pending.has(id) or receipts.has(id): return false
	balance -= cost
	pending[id] = descriptor.duplicate(true)
	sequence += 1
	return true

func finish(id: String, delivered: bool) -> bool:
	if not pending.has(id): return false
	var row: Dictionary = pending[id]
	if not delivered: balance += int(row.cost)
	receipts[id] = {"delivered": delivered, "pid": row.pid, "kind": row.kind,
		"source": row.source, "item": row.get("item", ""), "cost": row.cost}
	pending.erase(id)
	sequence += 1
	return true

func serialize() -> Dictionary:
	if not pending.is_empty(): return {}
	return {"version": VERSION, "balance": balance, "sequence": sequence,
		"credits": credits.duplicate(true), "receipts": receipts.duplicate(true), "levels": levels.duplicate(true)}

static func valid(data: Dictionary) -> bool:
	if int(data.get("version", 0)) != VERSION: return false
	for key in ["balance", "sequence"]:
		if not (data.get(key) is int or data.get(key) is float) or float(data[key]) != floor(float(data[key])): return false
	if int(data.balance) < 0 or int(data.balance) > MAX_BALANCE or int(data.sequence) < 0: return false
	for key in ["credits", "receipts", "levels"]:
		if not data.get(key) is Dictionary: return false
	for key in data.credits:
		if not key is String or int(data.credits[key]) <= 0 or int(data.credits[key]) > MAX_BALANCE: return false
	for key in data.receipts:
		var row = data.receipts[key]
		if not key is String or not row is Dictionary or not row.get("delivered") is bool or not row.get("pid") is String: return false
	for pid in data.levels:
		if not pid is String or int(data.levels[pid]) < 0 or int(data.levels[pid]) > 2: return false
	return true

func restore(data: Dictionary) -> bool:
	if not valid(data): return false
	balance = int(data.balance)
	sequence = int(data.sequence)
	credits = data.credits.duplicate(true)
	receipts = data.receipts.duplicate(true)
	levels = data.levels.duplicate(true)
	pending.clear()
	return true
