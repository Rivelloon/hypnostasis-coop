extends "res://scripts/coop/target_field_gaps.gd"
## Samples on the joining client start on its own first physics frame with a world actor.
var late_path := ""
var last_target := -2
var first_frame := 0
var seen_bounds := 0

func _physics_process(delta: float) -> void:
	super(delta)
	if suite!="join-gap" or seen_bounds>=100 or Util.World()==null or Util.World().scene_file_path!=destination:return
	if late_path=="":
		var options=actors_for("ghoul")
		if options.is_empty():return
		late_path=path_of(options[0])
	var a=Util.World().get_node_or_null(late_path)
	var net=a.get_node_or_null("NpcNet") if a else null
	if not net:return
	var now=Time.get_ticks_usec()
	if seen_bounds==0:first_frame=now
	if last_target!=net.target_peer or seen_bounds==99:
		event("join_frame",[late_path,seen_bounds,(now-first_frame)/1000.0,net.target_peer,multiplayer.get_unique_id()])
	last_target=net.target_peer
	seen_bounds+=1

@rpc("authority","call_local","reliable")
func face_prop(path: String, away: bool) -> void:
	look_at_actor(path,away)

@rpc("authority","call_local","reliable")
func watch_choice(path: String) -> void:
	var a=Util.World().get_node_or_null(path)
	if a and await until(func():return is_instance_valid(a) and a._gehenna_choice_pending and not a._peace_choice_events.is_empty(),12):
		event("option_disconnect",[multiplayer.get_unique_id(),a._gehenna_choice_pending])
		if not multiplayer.is_server():
			print("CONTACT_COLLECTION_FINISHED")
			get_tree().quit()

func party_jester() -> void:
	var a=target_for("masked_jester")
	if not a:return
	sanity.rpc(100)
	await delay(.8)
	sanity.rpc(0)
	await until(func():return a._haunted>0,8)
	await both("three_low",a)
	var winner=a._haunted
	if winner<=0:return
	if winner==1:
		sanity(100)
		await until(func():return a._haunted!=1 and a._haunted>0,9)
		winner=a._haunted
	if winner<=1:
		event("option_block","no remote choice owner");return
	jester_contact.rpc_id(winner,path_of(a))
	watch_choice.rpc_id(winner,path_of(a))
	await until(func():return not multiplayer.get_peers().has(winner),14)
	if not multiplayer.get_peers().has(winner):roster.erase(winner)
	await delay(1.2)
	await both("after_choice_loss",a)

func mannequin() -> void:
	if not Util.World().has_method("_release_mannequins"):return
	scene_event.rpc("release_mannequins")
	var items=actors_for("mannequin7")
	if items.is_empty():event("mannequin_block","no authored instance");return
	var a=items[0]
	event("mannequin_initial",[a.can_process(),a.is_visible_in_tree(),a._held,a._inactive_timer])
	var path=path_of(a)
	for i in roster.size():
		var point=point_for(a,1.1+i*.5)
		if point==null:return
		station_peer(roster[i],point+(Vector3.RIGHT if i==1 else Vector3.LEFT)*.45)
		if roster[i]==1:face_prop(path,false)
		else:face_prop.rpc_id(roster[i],path,true)
	for i in 16:
		await delay(.8)
		if is_instance_valid(a):
			event("mannequin_state",[i,a.can_process(),a._held,a._caught,a._inactive_timer])
			await both("mannequin_"+str(i),a)

func party_wrath() -> void:
	var a=target_for("masked_wrath")
	if not a and helper:
		helper.configure.rpc(guest)
		var enabled=await helper.press_switch(helper.VIEW+"abyss_button") and await helper.judge_action("arena") and await helper.together("arena_active")
		event("arena_reentry",enabled)
		await delay(1.5)
		a=target_for("masked_wrath")
	if not a:return
	var spots=arena_stations(a)
	if spots.size()!=3:
		event("sword_block","unobstructed stations unavailable");return
	var net=a.get_node("NpcNet")
	sword_fixture_health.rpc()
	a.set_physics_process(false)
	a.global_position=spots[0]
	for phase_index in 2:
		if phase_index==1:
			a.take_damage(ceili(a._health)+1,1,true)
			await until(func():return a._is_stage_two and not a._in_transform,15)
		for i in roster.size():
			station_peer(roster[i],spots[1] if i==roster.size()-1-phase_index else spots[2]+Vector3.RIGHT*i*.9)
		await delay(.5)
		var lead=roster[roster.size()-1-phase_index]
		net.notice(lead)
		net._pick_target(4)
		net._host_sync(.2)
		await delay(.4)
		var tag="arena_sword_party_"+str(phase_index)
		await both(tag,a)
		watch_flights.rpc(tag)
		a.state_machine.start("attack_summon",true)
		mirror_animation(net)
		await delay(1.8)
		station_peer(lead,spots[2])
		await delay(5)
		watch_flights.rpc("")
		for key in sword_reports:
			if key[0]!=tag:continue
			var row=sword_reports[key]
			event("party_flight",[tag,role_id(key[1]),key[2],role_id(row[0]),str(row[1]),str(row[2]),row[3]])

func run() -> void:
	assign_roster()
	if suite=="party-wrath":sword_fixture_health.rpc()
	if not await restore_branch():
		event("party_block","restore");completed.rpc();return
	if suite=="join-gap":
		await late_join()
	else:
		var ok=await until(func():return session().peers_in_scene().size()==connected_count-1,75)
		if ok:
			assign_roster()
			if suite=="party-mannequin":
				if "--audit-room-ready" in OS.get_cmdline_user_args():
					var admission=session().get_node("CampaignAdmission")
					if not await until(func():return not saves().loading() and not saves()._anyone_arriving() and Array(multiplayer.get_peers()).all(func(peer):return not admission.has_late_reservation(peer)),28):
						event("party_block","prior admission still resolving");completed.rpc();return
				if "--audit-original-trip" in OS.get_cmdline_user_args():
					request_room_trip.rpc_id(roster[1])
				else:
					fixture_map.rpc("res://scenes/gehenna/gehenna1.tscn")
				await until(func():return session().peers_in_scene().size()==connected_count-1 and Util.World().scene_file_path.ends_with("gehenna1.tscn"),24)
				await delay(1)
			match suite:
				"party-mannequin":await mannequin()
				"party-wrath":await party_wrath()
				"party-jester":await party_jester()
		else:event("party_block",["admission",session().peers_in_scene().size()])
	completed.rpc()


@rpc("authority","call_remote","reliable")
func request_room_trip() -> void:
	Util.send_player_to_gehenna()
