extends "res://scripts/mp/npc/hanged_mp.gd"

var drop_started := false

func emit(event: String) -> void:
	if not is_instance_valid(drop_reference) or not is_instance_valid(net) or not net.online():
		super(event)
		return
	if multiplayer.is_server():
		_commit_drop(event)
	else:
		net.session().host_rpc(self, "_request_drop", [event])

@rpc("any_peer", "call_remote", "reliable")
func _request_drop(event: String) -> void:
	if multiplayer.is_server() and multiplayer.get_remote_sender_id() in net.session().peers_in_scene():
		_commit_drop(event)

func _commit_drop(event: String) -> void:
	if drop_started or dead():
		return
	net.session().scene_rpc(self, "_begin_drop", [event])
	_begin_drop(event)

@rpc("authority", "call_remote", "reliable")
func _begin_drop(event: String) -> void:
	if not drop_started and not dead():
		drop_started = true
		super.emit(event)

