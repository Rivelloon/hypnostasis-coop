extends RefCounted
## Host-only account. Reservations are deliberately not serializable.
const VERSION := 2
const MAX_BALANCE := 1000000
var owner_id := ""
var opening_balance := 0
var balances: Dictionary = {}
var stocks: Dictionary = {}
var scarabs: Dictionary = {}
var scarab_opening := 0
var balance: int:
	get: return funds(owner_id)
	set(value):
		opening_balance = value
		if not owner_id.is_empty(): balances[owner_id] = value
var sequence: int = 0
var credits: Dictionary = {}
var receipts: Dictionary = {}
var levels: Dictionary = {}
var pending: Dictionary = {}

func enroll(pid: String) -> void:
	if not pid.is_empty() and not balances.has(pid): balances[pid] = opening_balance
	if not pid.is_empty() and not scarabs.has(pid): scarabs[pid] = scarab_opening

func funds(pid: String, currency: String = "silver_coin") -> int:
	return int(scarabs.get(pid,scarab_opening)) if currency=="scarab" else int(balances.get(pid, opening_balance))

func transfer(id: String, sender: String, recipient: String, amount: int, currency: String = "silver_coin") -> bool:
	var purse: Dictionary = scarabs if currency=="scarab" else balances
	if id.is_empty() or receipts.has(id) or pending.has(id) or sender == recipient: return false
	if not balances.has(sender) or not balances.has(recipient) or amount <= 0 or amount > funds(sender,currency) or funds(recipient,currency) + amount > MAX_BALANCE: return false
	purse[sender] -= amount
	purse[recipient] += amount
	receipts[id] = {"delivered":true,"pid":sender,"kind":"gift","recipient":recipient,"cost":amount,"currency":currency}
	sequence += 1
	return true

func credit(source: String, amount: int, currency: String = "silver_coin") -> bool:
	var purse: Dictionary = scarabs if currency=="scarab" else balances
	if source.is_empty() or amount <= 0 or amount > MAX_BALANCE or credits.has(source): return false
	if balances.is_empty(): return false
	for pid in purse:
		if funds(pid,currency) + amount > MAX_BALANCE: return false
	credits[source] = amount
	for pid in purse: purse[pid] += amount
	sequence += 1
	return true

func credit_personal(source: String, pid: String, amount: int) -> bool:
	if source.is_empty() or credits.has(source) or not balances.has(pid) or amount <= 0 or funds(pid)+amount > MAX_BALANCE: return false
	credits[source] = amount
	balances[pid] += amount
	sequence += 1
	return true

func reserve(id: String, descriptor: Dictionary) -> bool:
	var currency := str(descriptor.get("currency","silver_coin"))
	var purse: Dictionary = scarabs if currency=="scarab" else balances
	var cost := int(descriptor.get("cost", -1))
	var pid := str(descriptor.get("pid", ""))
	if not balances.has(pid) or id.is_empty() or cost < 0 or cost > funds(pid,currency) or pending.has(id) or receipts.has(id): return false
	purse[pid] -= cost
	pending[id] = descriptor.duplicate(true)
	sequence += 1
	return true

func finish(id: String, delivered: bool) -> bool:
	if not pending.has(id): return false
	var row: Dictionary = pending[id]
	if not delivered:
		var purse: Dictionary = scarabs if row.get("currency","")=="scarab" else balances
		purse[row.pid] += int(row.cost)
	receipts[id] = {"delivered": delivered, "pid": row.pid, "kind": row.kind,
		"source": row.source, "item": row.get("item", ""), "cost": row.cost}
	pending.erase(id)
	sequence += 1
	return true

func serialize() -> Dictionary:
	if not pending.is_empty(): return {}
	return {"version": VERSION, "balance": balance, "sequence": sequence, "balances":balances.duplicate(true), "opening_balance":opening_balance, "stocks":stocks.duplicate(true), "scarabs":scarabs.duplicate(true), "scarab_opening":scarab_opening,
		"credits": credits.duplicate(true), "receipts": receipts.duplicate(true), "levels": levels.duplicate(true)}

static func valid(data: Dictionary) -> bool:
	if int(data.get("version", 0)) not in [1, VERSION]: return false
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
	if int(data.version) == VERSION:
		if not data.get("balances") is Dictionary or not data.get("stocks") is Dictionary: return false
		if not _money(data.get("opening_balance")): return false
		for pid in data.balances:
			if not pid is String or pid.is_empty() or not _money(data.balances[pid]): return false
		if not data.get("scarabs",{}) is Dictionary or not _money(data.get("scarab_opening",0)): return false
		for pid in data.get("scarabs",{}):
			if not pid is String or pid not in data.balances or not _money(data.scarabs[pid]): return false
		for source in data.stocks:
			var row = data.stocks[source]
			if not source is String or not row is Dictionary or not row.get("bought") is Dictionary: return false
			if not _money(row.get("remaining")) or not _money(row.get("base")) or int(row.get("members",0)) not in [1,2,3,4]: return false
			for pid in row.bought:
				if not pid is String or not _money(row.bought[pid]): return false
	return true

static func _money(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and float(value)==floor(float(value)) and float(value)>=0 and float(value)<=MAX_BALANCE

func restore(data: Dictionary) -> bool:
	if not valid(data): return false
	# Version 1 had one shared balance. Enrolling the original roster copies
	# that remaining amount once; historical income is never replayed.
	opening_balance = int(data.get("opening_balance",data.balance))
	balances = data.get("balances",{}).duplicate(true)
	stocks = data.get("stocks",{}).duplicate(true)
	scarabs = data.get("scarabs",{}).duplicate(true)
	scarab_opening = int(data.get("scarab_opening",0))
	sequence = int(data.sequence)
	credits = data.credits.duplicate(true)
	receipts = data.receipts.duplicate(true)
	levels = data.levels.duplicate(true)
	pending.clear()
	return true
