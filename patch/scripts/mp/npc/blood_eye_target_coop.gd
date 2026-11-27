extends "res://scripts/mp/npc/cultist_blood_eye_mp.gd"

func _living_peer(session: Node, id: int) -> Node3D:
	if id == multiplayer.get_unique_id():
		var player = Util.Player()
		return player if is_instance_valid(player) and player.alive() else null
	var avatar = session.get_remote_players().get(id)
	if id in session.peers_in_scene() and is_instance_valid(avatar) and avatar.visible and not avatar.is_dead():
		return avatar
	return null

func _mp_target() -> Node3D:
	var session = MPSession.current()
	if session == null or not session.is_online() or not has_meta("mp_target_peer"):
		return super()
	var selected := int(get_meta("mp_target_peer"))
	var target := _living_peer(session, selected)
	if target != null or not multiplayer.is_server():
		return target
	var replacement := 0
	var candidates: Array = [1]
	candidates.append_array(session.peers_in_scene())
	for id in candidates:
		target = _living_peer(session, id)
		if target != null:
			replacement = id
			break
	if selected != replacement:
		_set_eye_target(replacement)
		session.scene_rpc(self, "_set_eye_target", [replacement])
	return target

@rpc("authority","call_remote","reliable")
func _set_eye_target(peer: int) -> void:
	set_meta("mp_target_peer",peer)
