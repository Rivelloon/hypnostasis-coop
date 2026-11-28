extends "res://scripts/coop/reward_transaction.gd"
## PRIVATE: discard a single application-level final ACK, retaining real RPCs.
var drop_once := true
var hold_confirmations := false
func _accept_finished(peer: int,id: String,ctx: String) -> void:
	if hold_confirmations:return
	if drop_once:
		drop_once=false
		print("REWARD_FAULT dropped one final confirmation")
		return
	super(peer,id,ctx)
