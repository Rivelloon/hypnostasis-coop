extends "res://scripts/coop/party_feedback_case.gd"
## PRIVATE: four-player laptop with one expired death, one still downed,
## delayed reader and actual authored mirror sequence; supplied charger.
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	started = Time.get_ticks_msec()
	if not "--four-presentation" in OS.get_cmdline_user_args(): set_process(false); return
	case_name = "room"
	players = 4
	TranslationServer.set_locale("zh_CN")

@rpc("authority","call_local","reliable")
func _read_only() -> void:
	if Util.Player().is_reading_messages(): Util.HUD().end_multiple_messages()

func special() -> void:
	var scene = "res://scenes/room.scn"
	_fixture_entry.rpc(scene)
	if not check(await until(func():return ready(scene),80),"four loaded actual laptop room"): return
	act.rpc("near","ViewportContainer/Viewport/Map/laptop1/StaticBody3D")
	await delay(1)
	give_fixture.rpc_id(int(roster[1]),"laptop_charger")
	_read_only.rpc(); await delay(1)
	if not await save_group(2): return
	act("die")
	if not check(await until(func():return life().is_dead(1),70),"host death countdown naturally expires"): return
	send(int(roster[2]),"die"); await delay(7)
	var seq = get_node("/root/CoopRoomSequence")
	send(int(roster[1]),"special_request")
	if not check(await until(func():return seq._mode=="voting",20),"living guest begins with dead and downed readers"): return
	for stage in range(1,5):
		if stage>1:
			_read_only.rpc(); await delay(.3)
			send(int(roster[1]),"room_page")
			if not check(await until(func():return seq._mode=="voting",10),"page offered "+str(stage)): return
		for peer in roster.slice(0,3): send(int(peer),"special_vote")
		await delay(1.0)
		check(seq._stage==stage-1 and seq._mode=="voting","slow fourth reader is not skipped "+str(stage))
		send(int(roster[3]),"special_vote")
		if not check(await until(func():return seq._stage==stage and seq._mode=="playing",20),"all four applied stage "+str(stage)): return
		var data = await snap("four_laptop_stage_"+str(stage))
		for peer in roster:
			var expected_spectator = stage==4 and bool(data[peer].dead)
			check(data[peer].spectator==expected_spectator and not data[peer].deathscreen,"shared reading or normal mirror exploration view "+str(peer))
		check(data[1].dead and data[int(roster[2])].dead,"death/down state preserved at stage "+str(stage))
		_read_only.rpc()
	check(not seq._recovery,"mirror reached without recovery or forced revival")
