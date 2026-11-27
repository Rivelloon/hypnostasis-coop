extends "res://scripts/coop/rescue_coordinator.gd"
## PRIVATE receipt-loss boundary shim. Super performs all debit/revive work.
var faults: Dictionary = {}
var seen: Dictionary = {}
func drop(key: String) -> bool:
	var n := int(faults.get(key,0))
	if n == 0: return false
	if n > 0: faults[key] = n-1
	seen[key]=int(seen.get(key,0))+1
	print("RECOVERY_FAULT rescue ",key)
	return true
func _host_consumed(actor: int,id: String,ok: bool) -> void:
	if ok and drop("consumed"): return
	super(actor,id,ok)
func _host_revived(target: int,id: String,ok: bool) -> void:
	if ok and drop("revived"): return
	super(target,id,ok)
@rpc("authority","call_remote","reliable")
func _outcome(id: String,success: bool) -> void:
	if drop("outcome"): return
	super(id,success)
