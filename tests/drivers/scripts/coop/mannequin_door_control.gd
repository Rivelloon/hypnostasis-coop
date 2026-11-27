extends "res://scripts/coop/monster_party_case.gd"

@rpc("authority","call_local","reliable")
func door_input(path: String) -> void:
	var door=Util.World().get_node_or_null(path)
	if door:door.interacted.emit()

@rpc("authority","call_local","reliable")
func local_room_state(path: String,watch: bool) -> void:
	var a=Util.World().get_node_or_null(path)
	if not a:return
	for tick in 24:
		var p=Util.Player()
		if not is_instance_valid(p) or not is_instance_valid(a):return
		if p.is_reading_messages():Util.next_message()
		if tick==13:
			station_at(a.global_position+Vector3.RIGHT*(2.8 if watch else .75))
		look_at_actor(path,not watch)
		if tick%3==0 or a._caught:
			event("door_observer",[multiplayer.get_unique_id(),tick,a._held,a.can_process(),get_tree().paused,a._inactive_timer,p.alive(),a._caught,p.is_frozen(),p.global_position.distance_to(a.global_position)])
		await delay(.5)

func mannequin() -> void:
	var chosen=null
	for n in actors_for("mannequin7"):
		if chosen==null or n.can_process():chosen=n
	if not chosen:event("party_block","no mannequin");return
	var door=null
	for node in Util.World().find_children("*","Node3D",true,false):
		if node is DoorTransform:door=node;break
	if not door:event("party_block","no original transform door");return
	if "--audit-room-ready" in OS.get_cmdline_user_args():
		room_ready.rpc()
		await delay(1)
	door_input.rpc(path_of(door))
	var path=path_of(chosen)
	var watcher=roster[1] if "--audit-guest-watches" in OS.get_cmdline_user_args() else 1
	for peer in roster:
		if peer==1:local_room_state(path,peer==watcher)
		else:local_room_state.rpc_id(peer,path,peer==watcher)
	await delay(12.5)

@rpc("authority","call_local","reliable")
func room_ready() -> void:
	var p=Util.Player()
	event("room_ready",[multiplayer.get_unique_id(),get_tree().paused,p.hud.esc_menu.visible,p.hud.save_screen.visible,p.is_reading_messages(),Util.World().scene_file_path,saves().loading(),saves().saving()])
