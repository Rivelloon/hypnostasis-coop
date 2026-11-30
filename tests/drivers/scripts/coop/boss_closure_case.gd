extends "res://scripts/coop/full_campaign_material_fixture.gd"
## PRIVATE: actual maps/adapters/ENet/loot/save. Frozen NPC AI, local positions
## and controlled lethal damage are declared stimuli, not a natural boss fight.
const Presentation = preload("res://scripts/coop/boss_presentation.gd")
const Identity = preload("res://scripts/coop/source_identity.gd")
const PARK := "res://scenes/parking_lot/parking_lot3.scn"
var rows: Dictionary = {}
var actions: Dictionary = {}
var sample_serial := 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	started = Time.get_ticks_msec()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--boss-closure="): case_name = arg.get_slice("=", 1)
		if arg.begins_with("--boss-players="): players = int(arg.get_slice("=", 1))
	if case_name == "": set_process(false)

func _process(delta: float) -> void:
	if not finished: started = Time.get_ticks_msec() # outer runner owns deadline
	super(delta)

func service() -> Node: return get_node_or_null("/root/CoopBossLoot")
func boss() -> Node: return Util.World().get_node("abomination")
func quiet() -> bool: return not saves()._inventory_busy() and not saves()._travel_busy() and session().get_node("SharedItems").ready_for_checkpoint()

@rpc("authority", "call_local", "reliable")
func action(code: String, path: String = "", serial: int = 0) -> void:
	var n = Util.World().get_node_or_null(path) if path != "" else null
	match code:
		"freeze":
			Util.FL_FREEZE_NPC = true
			Util.FL_NPC_IGNORE = true
			Util.Player().set_physics_process(false)
		"near":
			Util.Player().global_position = n.get_node("BossBattleLoot").global_position + Vector3(1, 0, 0)
		"show": n.net.sync_boss_presentation(true)
		"kill": n.take_damage(999999)
		"loot": n.emit("loot")
		"fill":
			for i in range(200):
				var item = Items.item_table["powder_white"].duplicate(true)
				if not Util.Player().inventory_data.can_pick_up_item_data(item): break
				Util.Player().inventory_data.pick_up_item_data(item)
		"space":
			for uuid in Util.Player().inventory_data.item_datas.keys():
				var item = Util.Player().inventory_data.item_datas[uuid]
				if item.unique_name == "powder_white": Util.Player().inventory_data.clear_item_data(item, uuid)
		"fault_install":
			preload("res://scripts/mp/session/mp_scripts.gd").swap_script(service(), load("res://scripts/coop/boss_loot_fault.gd"))
		"contracts":
			var projection = load("res://scripts/effects/sulfur_projection.gd").new()
			projection._consider_node(n)
			check(projection._treasures.has(n.get_instance_id()), "sulfur projection recognizes MP antique chest")
			projection.free()
		"terminal_replay":
			if not multiplayer.is_server():
				var before = n._health
				n.net._net_die("die", true, -1)
				n.net._net_state(n.global_position, n.rotation.y, "idle", float(n.max_health), 0)
				if n.has_method("_net_bar_on"): n._net_bar_on()
				if n.has_method("_net_wakeup"): n._net_wakeup()
				if n.has_method("_net_stage_two_done"): n._net_stage_two_done()
				check(n.dead() and n._health == before, "terminal replay neither revives nor changes health " + path)
		"cold_snapshot":
			if not multiplayer.is_server():
				# Real old corpse snapshots can contain positive numerical health.
				n.net._net_snapshot(n.global_position, n.rotation.y, n._head_popped, true, "die", n.is_looted(), 17.0)
				check(n.dead(), "positive-health dead snapshot stays dead " + path)
	if serial != 0:
		if multiplayer.is_server(): actions["1:" + str(serial)] = not failed
		else: action_ack.rpc_id(1, serial, not failed)

@rpc("any_peer", "call_remote", "reliable")
func action_ack(serial: int, ok: bool) -> void:
	if multiplayer.is_server(): actions[str(multiplayer.get_remote_sender_id()) + ":" + str(serial)] = ok

func send(peer: int, code: String, path: String = "") -> void:
	if peer == 1: action(code, path)
	else: action.rpc_id(peer, code, path)

func all_action(code: String, path: String = "") -> bool:
	sample_serial += 1
	action.rpc(code, path, sample_serial)
	var ok = await until(func():
		for peer in roster:
			if not actions.has(str(peer) + ":" + str(sample_serial)): return false
		return true, 10)
	check(ok, "all action ACKs " + code)
	for peer in roster: check(actions.get(str(peer) + ":" + str(sample_serial), false), "endpoint action " + code)
	return not failed

@rpc("authority", "call_local", "reliable")
func inspect(serial: int) -> void:
	var stats: Dictionary = {}
	for network in get_tree().get_nodes_in_group(Presentation.GROUP):
		var n = network.npc
		if not is_instance_valid(n) or not Util.World().is_ancestor_of(n): continue
		stats[str(Util.World().get_path_to(n))] = {"kind":Presentation.kind(n), "dead":n.dead(), "health":n._health, "max":n.max_health}
	var bar = Util.HUD().boss_healthbar
	var row = {"stats":stats, "bar":bar.visible, "values":Array(bar.value), "names":Array(bar.boss_name), "charger":item_count("laptop_charger"), "quiet":quiet()}
	if Util.World().scene_file_path == PARK:
		row["bound"] = service()._source() == boss()
		row["hello"] = service()._hello_done
		row["claimed"] = boss()._has_looted
		row["busy"] = service().is_busy()
	if multiplayer.is_server(): rows[1] = row
	else: reply.rpc_id(1, serial, row)

@rpc("any_peer", "call_remote", "reliable")
func reply(serial: int, row: Dictionary) -> void:
	if multiplayer.is_server() and serial == sample_serial: rows[multiplayer.get_remote_sender_id()] = row

func gather(label: String) -> bool:
	sample_serial += 1
	rows.clear()
	inspect.rpc(sample_serial)
	var ok = await until(func(): return rows.size() == players, 8)
	print("BOSS_CLOSURE_SNAPSHOT ", label, " ", JSON.stringify(rows))
	return check(ok, "all endpoint states " + label)

func enter(scene: String) -> bool:
	_fixture_entry.rpc(scene)
	if not check(await until(func(): return ready(scene), 75), "actual scene ready " + scene): return false
	await all_action("freeze")
	clear_dialogue.rpc()
	return check(await until(quiet, 25), "scene transaction readiness")

func run() -> void:
	roster = [1] + Array(multiplayer.get_peers())
	if case_name == "cold4":
		await cold_four_player_save()
		finish(not failed); return
	if case_name == "cold":
		if not check(saves().load_slot(2), "cold saved reward accepted"): finish(false); return
		if not check(await until(func(): return ready(PARK), 80), "cold world restored"): finish(false); return
		await all_action("freeze")
		await gather("cold")
		var total := 0
		for row in rows.values():
			check(row.bound and row.claimed and row.stats.abomination.dead, "cold restored dead and claimed binding")
			total += int(row.charger)
		check(total == 1, "cold save retains unique charger")
		finish(not failed); return
	if not check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL), "new isolated campaign"): finish(false); return
	if not check(await until(func(): return ready(TUTORIAL), 80), "initial checkpoint"): finish(false); return
	if case_name in ["parking", "fault"]: await parking()
	elif case_name == "bosses": await other_bosses()
	elif case_name == "contracts": await contracts()
	elif case_name == "update": await update_features()
	finish(not failed)

var update_reply: Array = []

func same_saved(a: Variant, b: Variant) -> bool:
	if (a is float or a is int) and (b is float or b is int): return float(a) == float(b)
	if a is Dictionary and b is Dictionary:
		if a.size() != b.size(): return false
		for key in a:
			if not b.has(key) or not same_saved(a[key], b[key]): return false
		return true
	if a is Array and b is Array:
		if a.size() != b.size(): return false
		for i in a.size():
			if not same_saved(a[i], b[i]): return false
		return true
	return a == b

@rpc("authority", "call_local", "reliable")
func cold_part(expected: Dictionary) -> void:
	var actual: Dictionary = saves()._player_part()
	check(not actual.is_empty(), "loaded personal snapshot can be captured")
	for key in ["receipts", "wallet_receipts", "narrative"]:
		check(same_saved(actual.get(key,{}),expected.get(key,{})), "saved personal state retained " + key)
	var files: Dictionary = actual.get("files",{})
	for key in expected.files:
		var want: Array = []
		var got: Array = []
		for line in str(expected.files[key]).split("\n",false): want.append(JSON.parse_string(line))
		for line in str(files.get(key,"")).split("\n",false): got.append(JSON.parse_string(line))
		# Original InventoryData assigns new runtime instance IDs when restoring;
		# item row order is not slot order (slot fields remain in every record).
		var seen: Dictionary = {}
		for row in got:
			if row.has("uuid"):
				check(not seen.has(str(row.uuid)), "restored inventory runtime IDs remain unique")
				seen[str(row.uuid)] = true
		for row in want + got: row.erase("uuid")
		want.sort_custom(func(a,b):return JSON.stringify(a)<JSON.stringify(b))
		got.sort_custom(func(a,b):return JSON.stringify(a)<JSON.stringify(b))
		check(same_saved(want,got), "saved inventory/storage retained " + str(key))
	for key in ["inventory_extra_rows", "_orb_damage_upgrades", "_orb_health_upgrades", "_orb_stamina_upgrades", "_symbol_levels"]:
		check(same_saved(actual.player.get(key),expected.player.get(key)), "saved growth retained " + key)
	if failed:
		var debug_file = FileAccess.open("user://cold-compare.json",FileAccess.WRITE)
		debug_file.store_string(JSON.stringify({"expected":expected,"actual":actual}))
	if multiplayer.is_server(): actions["cold:1"] = not failed
	else: cold_part_ack.rpc_id(1,not failed)

@rpc("any_peer", "call_remote", "reliable")
func cold_part_ack(ok: bool) -> void:
	if multiplayer.is_server(): actions["cold:"+str(multiplayer.get_remote_sender_id())] = ok

func cold_four_player_save() -> void:
	var before: Dictionary = saves()._read_body(0)
	if not check(not before.is_empty() and before.players.size()==4, "four-person original checkpoint recognized"): return
	check(not Util.IsGameBuildDemo(), "verified retail build uses retail save tag")
	if not check(saves().load_slot(0), "four-person checkpoint load accepted"): return
	if not check(await until(func():return ready(before.scene),80), "four original members restored to saved scene"): return
	await all_action("freeze")
	for peer in roster:
		var part: Dictionary = before.players[saves().player_id_for_peer(peer)]
		if peer==1: cold_part(part)
		else: cold_part.rpc_id(peer,part)
	check(await until(func():
		for peer in roster:
			if not actions.has("cold:"+str(peer)): return false
		return true,20), "all four checkpoint audits returned")
	for peer in roster: check(actions.get("cold:"+str(peer),false), "individual checkpoint data retained")
	check(same_saved(saves()._wallet().serialize_campaign(),before.team_wallet), "all personal wallets and shop transactions retained")
	check(same_saved(saves()._shared().serialize_ledger(),before.reward_ledger), "campaign reward ledger retained")

@rpc("any_peer", "call_remote", "reliable")
func update_result(error: String) -> void:
	update_reply.assign([error])

@rpc("authority", "call_local", "reliable")
func update_action(code: String, origin_path: String, target_path: String) -> void:
	var p = Util.Player()
	var origin = Util.World().get_node(origin_path)
	var target = Util.World().get_node(target_path)
	if code == "setup":
		# Explicit fixture: original circle instances, authored paths, chosen symbols.
		origin.drawn_symbol = TransformationCircle.Symbol.SULFUR
		target.drawn_symbol = TransformationCircle.Symbol.VERDIGRIS
		origin.set_state(); target.set_state()
		p.global_position = origin.global_position + Vector3(0, 1, 0)
		p.set_physics_process(false); p.set_sanity(100)
		for symbol in [TransformationCircle.Symbol.SULFUR, TransformationCircle.Symbol.VERDIGRIS, TransformationCircle.Symbol.AETHER]:
			p.alchemy_symbols[symbol] = true # pre-existing knowledge fixture; no first-learning tutorial
		p._sync_move_actions()
		check(not Util.IsGameBuildDemo(), "verified retail game remains retail")
		check(InputMap.has_action(p.MOVE_LEFT) and InputMap.has_action(p.MOVE_RIGHT), "new movement actions installed")
		check(Cursor.has_method("drive_stick_pointer") and p.inventory.has_method("get_tab_focus_target"), "upstream controller inventory interfaces retained")
	elif code == "down": p.die()
	elif code == "use":
		var projection = load("res://scripts/effects/sulfur_projection.gd").new(origin)
		p.add_child(projection)
		projection._move_view_to(target) # direct route fixture, real camera/action/cost/save below
		print("UPDATE_REMOTE before=",p.get_sanity()," symbol=",target.drawn_symbol," knowledge=",p.alchemy_symbols," action=",projection._remote_action(target)," origin=",origin_path," target=",target_path)
		projection._use_remote()
		print("UPDATE_REMOTE after=",p.get_sanity()," screen=",p.hud.save_screen.visible)
		check(is_equal_approx(p.get_sanity(), 70), "remote action costs only caller 30 sanity")
		check(p.hud.save_screen.visible and saves().altar_source_path() == target_path, "remote action opens original save UI")
		await delay(1.0)
		clear_dialogue()
		print("UPDATE_SAVE source=",saves().altar_source_path()," origin=",saves()._remote_origin_path(saves().altar_source_path())," pos=",p.global_position," busy=",saves()._inventory_busy())
		saves().save(3, func(_header, error):
			print("UPDATE_SAVE_RESULT ",error)
			check(error in ["", "revival_restore"], "remote whole-party save commits")
			if multiplayer.is_server(): update_reply.assign([error])
			else: update_result.rpc_id(1, error)
		, saves().altar_source_path())
	elif code == "revived":
		check(not p._dead and p.alive(), "remote checkpoint restores alive player")
		check(not p.is_in_sulfur_projection(), "projection not resurrected by save")

func update_features() -> void:
	var scene := "res://scenes/apartment/apartment1.scn"
	if not await enter(scene): return
	var circles: Array = []
	for n in get_tree().get_nodes_in_group("TransformationCircle"):
		if Util.World().is_ancestor_of(n): circles.append(str(Util.World().get_path_to(n)))
	if not check(circles.size() >= 2, "original scene provides two circle anchors"): return
	var origin: String = circles[0]
	var target: String = circles[1]
	for actor in roster:
		await all_action("freeze")
		update_action.rpc("setup", origin, target)
		await delay(1)
		clear_dialogue.rpc()
		await until(quiet, 10)
		var life = session().get_node("PartyLife")
		check(not life.altar_context(actor, target, origin).is_empty(), "host validates remote source for either actor")
		check(life.altar_context(actor, target, "../../bad").is_empty(), "invalid remote origin rejected")
		check(life.altar_context(actor, target, target).is_empty(), "non-sulfur origin rejected")
		var victim: int = roster[1] if actor == 1 else 1
		if victim == 1: update_action("down", origin, target)
		else: update_action.rpc_id(victim, "down", origin, target)
		await delay(1)
		update_reply.clear()
		var old = weakref(Util.World())
		if actor == 1: update_action("use", origin, target)
		else: update_action.rpc_id(actor, "use", origin, target)
		if not check(await until(func(): return not update_reply.is_empty(), 35), "remote save callback resolves"): return
		if not update_reply[0] in ["", "revival_restore"]: return
		if not check(await until(func(): return ready(scene) and Util.World() != old.get_ref(), 65), "remote revival restores complete party world"): return
		update_action.rpc("revived", origin, target)
		await delay(.5)

func parking() -> void:
	if not await enter(PARK): return
	check(boss().get_script().resource_path.ends_with("abomination_tentacles_coop.gd"), "production final adapter retained")
	check(Identity.has(boss(), "res://scripts/mp/npc/abomination_mp.gd"), "derived source family accepted")
	check(not service().bind_source(Util.Player()), "unrelated source rejected")
	check(service()._source() == boss(), "invalid bind cannot replace real source")
	if not check(await until(func(): return service()._peers.size() == players, 20), "reward cohort handshake"): return
	if not await save_group(0): return
	# Declared controlled combat setup, preserving the original take_damage/die.
	boss().sleep = false
	boss().friendly = false
	boss()._invulnerable = false
	await all_action("show", "abomination")
	await gather("alive")
	for row in rows.values(): check(row.bound and row.hello and row.bar, "all source bound / live bar")
	# Let a guest deliver the killing hit through the real NpcNet request path.
	send(int(roster[1]), "kill", "abomination")
	if not check(await until(func(): return boss().dead(), 15), "guest lethal damage reaches authority"): return
	await delay(0.5)
	await all_action("terminal_replay", "abomination")
	await gather("dead")
	for row in rows.values(): check(row.stats.abomination.dead and not row.bar and row.values[0] == 0, "corpse and final HUD agree")
	clear_dialogue.rpc()
	if not await save_group(1): return
	if not await restore_group(1, PARK): return
	await all_action("freeze")
	await all_action("near", "abomination")
	await delay(0.5)
	await gather("dead_unclaimed_restore")
	for row in rows.values(): check(row.bound and not row.claimed and row.charger == 0, "dead unclaimed survives checkpoint")
	if case_name == "fault":
		await all_action("fault_install")
		service().fixture_drop_commit = true
		send(int(roster[1]), "loot", "abomination")
		if not check(await until(func(): return not service()._tx.is_empty() and service()._tx.phase == "commit", 8), "grant delivered but final commit withheld"): return
		clear_dialogue.rpc()
		if not await save_group(4, true): return
		check(service().fixture_dropped > 0, "actual commit send suppressed")
		if not check(await until(func(): return service().requires_checkpoint(), 15), "unknown delivery times out into recovery"): return
		if not await restore_group(1, PARK): return
		service().fixture_drop_commit = false
		await all_action("freeze")
		await all_action("near", "abomination")
		await gather("fault_rolled_back")
		for row in rows.values(): check(not row.claimed and row.charger == 0 and not row.busy, "checkpoint rolls back item and world together")
	await all_action("fill")
	send(int(roster[1]), "loot", "abomination")
	await delay(1)
	clear_dialogue.rpc()
	await gather("full")
	for row in rows.values(): check(not row.claimed and row.charger == 0 and not row.busy, "full bag leaves claim retryable")
	await all_action("space")
	clear_dialogue.rpc()
	if not check(await until(quiet, 15), "full bag rejection settles"): return
	# Concurrent host and guests use the original semantic corpse event.
	await all_action("loot", "abomination")
	await delay(1.5)
	clear_dialogue.rpc()
	if not check(await until(quiet, 20), "award commits and all locks release"): return
	await gather("awarded")
	var total := 0
	for row in rows.values():
		total += int(row.charger)
		check(row.claimed and not row.busy, "claimed state converged")
	if not check(total == 1, "exactly one world-unique charger across party"): return
	if not await save_group(2): return
	if not await restore_group(2, PARK): return
	await all_action("freeze")
	await all_action("near", "abomination")
	await all_action("loot", "abomination")
	await delay(0.5)
	clear_dialogue.rpc()
	await gather("claimed_restore")
	total = 0
	for row in rows.values(): total += int(row.charger)
	check(total == 1, "saved claimed reward cannot duplicate")
	if not await restore_group(0, PARK): return
	check(not boss().dead() and not boss()._has_looted, "rollback before battle restores authored live boss")

func other_bosses() -> void:
	var maps := ["res://scenes/slaughterhouse/arena_guilt.tscn", "res://scenes/abyss/abyss4.tscn", "res://scenes/garden/arena_surgery_room.tscn", "res://scenes/sulfur_pit/sulfur_pit2.tscn", "res://scenes/highway/highway1.tscn"]
	for scene in maps:
		if not await enter(scene): return
		var paths: Array[String] = []
		for network in get_tree().get_nodes_in_group(Presentation.GROUP):
			if Util.World().is_ancestor_of(network.npc): paths.append(str(Util.World().get_path_to(network.npc)))
		if not check(not paths.is_empty(), "authored Boss nodes present " + scene): return
		for path in paths:
			var n = Util.World().get_node(path)
			n.sleep = false; n.friendly = false; n._invulnerable = false
			await all_action("show", path)
			if Presentation.kind(n) == "masked_wrath":
				n.take_damage(999999)
				if not check(await until(func(): return n._is_stage_two and not n._in_transform, 20), "original damage enters and completes stage two"): return
				n._invulnerable = false
				await delay(0.5)
				for peer in multiplayer.get_peers(): n.net._on_peer_entered_scene(peer)
				await delay(0.5)
				await gather("stage_two_snapshot")
				for row in rows.values(): check(row.stats[path].max == n.max_health and row.stats[path].health == n._health, "phase snapshot preserves scaled health")
			# Controlled damage may be rejected by a special shield; terminal test
			# then uses authored die, explicitly distinguished from normal combat.
			n.take_damage(999999)
			if not n.dead():
				print("BOSS_CLOSURE_DIRECT_DEATH special immunity ", path)
				n.die()
			await delay(0.3)
			await all_action("terminal_replay", path)
			await all_action("cold_snapshot", path)
			await gather("terminal_" + path)
			var slot: int = Presentation.TYPES[Presentation.kind(n)][1]
			for row in rows.values():
				check(row.stats[path].dead, "death replicated " + path)
				check(row.values[slot] == 0, "own Boss slot cleared " + path)
				if Presentation.kind(n) in ["butcher", "butcher_frog", "butcher_rabbit"]:
					for sibling in row.stats.values():
						if not sibling.dead:
							check(row.bar and row.values[int(Presentation.TYPES[sibling.kind][1])] > 0, "surviving sibling retains own health bar")
		await gather("all_dead")
		for row in rows.values(): check(not row.bar, "all Boss health bars closed " + scene)

func contracts() -> void:
	if not await enter("res://scenes/apartment/apartment1.scn"): return
	var chests: Array[Node] = []
	for n in Util.World().find_children("*", "", true, false):
		if Identity.has(n, "res://scripts/props/prop_antique_chest.gd"): chests.append(n)
	if not check(not chests.is_empty(), "actual antique chests present"): return
	for chest in chests:
		check(chest.get_script().resource_path.ends_with("prop_antique_chest_mp.gd"), "actual chest adapter")
		await all_action("contracts", str(Util.World().get_path_to(chest)))
	if not await enter("res://scenes/slaughterhouse/slaughterhouse2.scn"): return
	var world = Util.World()
	var before: int = world.get_num_pigs_killed()
	var target: Node = null
	for n in world.npcs.get_children():
		if Identity.has(n, "res://scripts/npc/victim.gd") and not n.dead(): target = n; break
	if not check(target != null, "actual living victim available"): return
	check(target.get_script().resource_path.ends_with("victim_mp.gd"), "actual victim adapter")
	target.die()
	await delay(0.5)
	check(world.get_num_pigs_killed() == before + 1, "authored count includes MP victim death")
