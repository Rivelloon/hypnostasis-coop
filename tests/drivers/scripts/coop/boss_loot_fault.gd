extends "res://scripts/coop/boss_loot.gd"
## PRIVATE fault injection: suppress only host delivery of final commit.
## Grant, inventory insertion, receipt, save fence and recovery are product code.
var fixture_drop_commit := false
var fixture_dropped := 0
func _send(peer: int, method: String, args: Array) -> void:
	if fixture_drop_commit and method == "_commit":
		fixture_dropped += 1
		print("BOSS_CLOSURE_DROP_COMMIT ", fixture_dropped)
		return
	super(peer, method, args)
