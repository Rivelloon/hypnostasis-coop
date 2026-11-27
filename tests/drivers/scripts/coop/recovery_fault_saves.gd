extends "res://scripts/mp/session/mp_saves.gd"
## PRIVATE message loss/refusal. No product file contains fault switches.
var faults: Dictionary = {}
func drop(key: String) -> bool:
	var n := int(faults.get(key,0))
	if n == 0: return false
	if n > 0: faults[key]=n-1
	print("RECOVERY_FAULT saves ",key)
	return true
@rpc("authority","call_remote","reliable")
func _freeze_for_save(gid: int,scene: String) -> void:
	if drop("freeze"): return
	super(gid,scene)
@rpc("authority","call_remote","reliable")
func _freeze_for_altar_save(gid: int,scene: String) -> void:
	if drop("freeze"): return
	super(gid,scene)
@rpc("authority","call_remote","reliable")
func _req_part(gid: int) -> void:
	if drop("part"): return
	if drop("bad_part"):
		_part_reply.rpc_id(1,gid,"wrong-fixture-identity",_pack(_player_part()))
		return
	super(gid)
@rpc("any_peer","call_remote","reliable")
func _load_prepared(snapshot_id: String) -> void:
	if drop("prepared"): return
	super(snapshot_id)
@rpc("any_peer","call_remote","reliable")
func _restored(snapshot_id: String,scene: String) -> void:
	if not snapshot_id.is_empty() and drop("restored"): return
	super(snapshot_id,scene)
@rpc("authority","call_remote","reliable")
func _load_sealed(snapshot_id: String) -> void:
	if drop("sealed"): return
	super(snapshot_id)
