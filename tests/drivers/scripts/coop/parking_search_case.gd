extends "res://scripts/coop/loot_origin_case.gd"
## Four isolated clients, normal difficulty, original parking squads and actual use target.
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	started = Time.get_ticks_msec()
	if not "--parking-search" in OS.get_cmdline_user_args():
		set_process(false)
		return
	case_name = "parking-search"
	players = 4
	Util.FL_NPC_IGNORE = true
	Util.FL_GODMODE = true

@rpc("authority","call_local","reliable")
func inspect_body(path: String, extra: bool) -> void:
	var n = Util.World().get_node(path)
	var p = Util.Player()
	var box = n._loot_hitbox
	if extra:
		check(is_instance_valid(box) and n.dead() and not n.has_loot and n._looted_times_remaining == 0, "reinforcement dead without authored loot")
	else:
		check(n.dead() and n.has_loot and is_instance_valid(box), "authored corpse is searchable " + path)
	if is_instance_valid(box):
		var shape = box.find_children("*","CollisionShape3D",true,false)
		var center: Vector3 = shape[0].global_position if not shape.is_empty() else box.global_position
		p.global_position = center + Vector3(0.55,0.1,0.45)
		p.velocity = Vector3.ZERO
		await delay(.2)
		p.cam.look_at(center)
		p.shapecast_interact.force_shapecast_update()
		p.shapecast_item.force_shapecast_update()
		var target = p._find_interact_target()
		print("PARK_SEARCH ",role," ",path," target=",target," box=",box," layer=",box.collision_layer," visible=",box.is_visible_in_tree()," frozen=",p._frozen)
		if check(target == box, "E targets corpse"):
			var before = p.get_item_count("gauze")
			var queued_before: int = p.hud.message_queue.size()
			p._use()
			if extra:
				check(p.hud.message_queue.size() == queued_before+1 and p.hud.message_queue.back().message == ["NPC_NOTHING_ON_CORPSE"], "E queues stock empty-corpse notice")
				check(not p.is_reading_messages() and claims().local_pending.is_empty() and n.is_looted() and p.get_item_count("gauze") == before, "empty corpse starts no reward")
			else:
				var reader = get_node("/root/VenueStoryFixture")
				if check(await reader.advance_to_choice(), "E opens the original search prompt"):
					check(await reader.choose_original(0), "accept search in original HUD")
					check(await until(func():return p.get_item_count("gauze")==before+1,5),"confirmed search delivers one reward")
			clear_dialogue()
	if multiplayer.is_server(): done[1]=true
	else: done_reply.rpc_id(1)

func inspect_for(peer: int,path: String,extra: bool) -> void:
	done.erase(peer)
	if peer == 1: inspect_body(path,extra)
	else: inspect_body.rpc_id(peer,path,extra)
	check(await until(func():return done.has(peer),8),"endpoint inspected")

func run() -> void:
	roster=[1];roster.append_array(multiplayer.get_peers())
	if not check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL),"start team"):finish(false);return
	if not check(await until(quiet,80),"initial checkpoint"):finish(false);return
	for floor_number in [1,2]:
		actual_scene="res://scenes/parking_lot/parking_lot%d.scn" % floor_number
		_fixture_entry.rpc(actual_scene)
		if not check(await until(quiet,80),"four peers enter "+actual_scene):break
		await delay(1.0)
		var path = "NPCs/squad1/ghoul" if floor_number==1 else "NPCs/ghoul2"
		var n = Util.World().get_node(path)
		if floor_number==1: n.take_damage(999999)
		else: n._on_head_health_depleted()
		if not check(await until(func():return n.dead(),10),"stock death"):continue
		n._pending_loot={"unique_name":"gauze","count":1};n._has_pending_loot=true
		await delay(2.0)
		for peer in roster: await inspect_for(peer,path,false)
		var extras = Util.World().get_children().filter(func(child):return child.has_meta("coop_pressure_extra"))
		check(not extras.is_empty(),"four-person reinforcements spawned")
		if not extras.is_empty():
			var reinforcement=extras[0]
			reinforcement.take_damage(999999);await delay(2.0)
			for peer in roster: await inspect_for(peer,str(reinforcement.name),true)
	finish(not failed)
