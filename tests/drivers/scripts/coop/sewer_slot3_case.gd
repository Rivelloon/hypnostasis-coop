extends "res://scripts/coop/sewer_boundary_probe.gd"
## Two real LAN peers. Door coverage uses a disclosed guest-only placement.
const NEW_SLOT := 0
var phase := ""
var checks := {}

func _ready() -> void:
	if "--early-campaign" in OS.get_cmdline_user_args():
		var early = preload("res://scripts/coop/early_campaign_case.gd").new()
		early.name = "EarlyCampaign"
		add_child(early)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--contact-map="):
			var driver = preload("res://scripts/coop/contact_matrix.gd")
			if "--contact-isolated" in OS.get_cmdline_user_args(): driver = preload("res://scripts/coop/contact_isolation.gd")
			if "--contact-boundary" in OS.get_cmdline_user_args(): driver = preload("res://scripts/coop/contact_boundary.gd")
			if "--contact-detail" in OS.get_cmdline_user_args(): driver = preload("res://scripts/coop/contact_detail.gd")
			if OS.get_cmdline_user_args().has("--targeting"): driver = preload("res://scripts/coop/targeting_case.gd") # --target-suite= selects trials
			if "--melee-wall" in OS.get_cmdline_user_args(): driver = preload("res://scripts/coop/melee_wall_case.gd")
			if "--target-natural" in OS.get_cmdline_user_args(): driver = preload("res://scripts/coop/targeting_natural_case.gd")
			if "--target-fields" in OS.get_cmdline_user_args(): driver = preload("res://scripts/coop/target_field_gaps.gd")
			if "--final-wrath" in OS.get_cmdline_user_args(): driver = preload("res://scripts/coop/wrath_damage_case.gd")
			if "--team-rules-case" in OS.get_cmdline_user_args(): driver = preload("res://scripts/coop/team_rules_case.gd")
			if "--monster-gap" in OS.get_cmdline_user_args(): driver = preload("res://scripts/coop/monster_gap_case.gd")
			if "--monster-party" in OS.get_cmdline_user_args(): driver = preload("res://scripts/coop/monster_party_case.gd")
			if "--monster-event" in OS.get_cmdline_user_args(): driver = preload("res://scripts/coop/monster_event_case.gd")
			if "--monster-window" in OS.get_cmdline_user_args(): driver = preload("res://scripts/coop/monster_window_case.gd")
			if "--monster-condition" in OS.get_cmdline_user_args(): driver = preload("res://scripts/coop/monster_condition_case.gd")
			if "--monster-trigger" in OS.get_cmdline_user_args(): driver = preload("res://scripts/coop/monster_trigger_case.gd")
			if "--monster-state" in OS.get_cmdline_user_args(): driver = preload("res://scripts/coop/monster_state_case.gd")
			if "--monster-cast" in OS.get_cmdline_user_args(): driver = preload("res://scripts/coop/monster_cast_case.gd")
			if "--monster-recheck" in OS.get_cmdline_user_args(): driver = preload("res://scripts/coop/monster_recheck_case.gd")
			if "--monster-recheck-extra" in OS.get_cmdline_user_args(): driver = preload("res://scripts/coop/monster_recheck_extra.gd")
			if "--encounter-followup" in OS.get_cmdline_user_args(): driver = preload("res://scripts/coop/encounter_followup.gd")
			if "--encounter-controls" in OS.get_cmdline_user_args(): driver = preload("res://scripts/coop/encounter_controls.gd")
			if "--mannequin-door-control" in OS.get_cmdline_user_args(): driver = preload("res://scripts/coop/mannequin_door_control.gd")
			if "--encounter-mechanisms" in OS.get_cmdline_user_args(): driver = preload("res://scripts/coop/encounter_mechanisms.gd")
			if "--three-encounters" in OS.get_cmdline_user_args(): driver = preload("res://scripts/coop/three_encounter_checks.gd")
			var matrix = driver.new()
			matrix.name = "ContactMatrix"
			add_child(matrix)
		if arg.begins_with("--attack-window="):
			var attack = preload("res://scripts/coop/attack_window_case.gd").new()
			attack.name = "AttackWindow"
			add_child(attack)
		if arg.begins_with("--party-risks="):
			var resource = preload("res://scripts/coop/party_inventory_case.gd") if "--inventory-admission-case" in OS.get_cmdline_user_args() else preload("res://scripts/coop/party_risk_case.gd")
			var risk = resource.new()
			risk.name = "PartyRisk"
			add_child(risk)
		if arg.begins_with("--slot3-case="): phase = arg.get_slice("=", 1)
	if "--abyss-campaign" in OS.get_cmdline_user_args():
		var abyss = preload("res://scripts/coop/abyss_campaign_case.gd").new()
		abyss.name = "AbyssCampaign"
		add_child(abyss)
	if "--qualified-endings" in OS.get_cmdline_user_args():
		var qualified = preload("res://scripts/coop/qualified_endings_case.gd").new()
		qualified.name = "QualifiedEndings"
		add_child(qualified)
	if "--venue-campaign" in OS.get_cmdline_user_args():
		var venue = preload("res://scripts/coop/venue_campaign_case.gd").new()
		venue.name = "VenueCampaign"
		add_child(venue)
	if "--sulfur-campaign" in OS.get_cmdline_user_args():
		var chain = preload("res://scripts/coop/sulfur_campaign_case.gd").new()
		chain.name = "SulfurCampaign"
		add_child(chain)
	if phase.is_empty():
		set_process(false)
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	born = Time.get_ticks_msec()

func run() -> void:
	roster = [1]
	roster.append_array(multiplayer.get_peers())
	var cold := phase in ["cold", "b-cold", "observer", "corridor"]
	var start_slot := NEW_SLOT if cold else 3
	var expected_scene := C if phase == "cold" else LOWER
	var body: Dictionary = saves()._read_body(start_slot)
	if body.is_empty() or Util.IsGameBuildDemo() or not saves().load_slot(start_slot):
		stop_case.rpc("FAIL_LOAD")
		return
	if not await until(func(): return ready(expected_scene) and not saves().loading(), 90):
		stop_case.rpc("FAIL_RELEASE")
		return
	capture.rpc()
	if not await until(func(): return checks.size() == roster.size(), 12):
		stop_case.rpc("FAIL_CAPTURE")
		return
	var complete := true
	for peer in roster:
		var pid: String = saves().player_id_for_peer(peer)
		var expected: Dictionary = body.players[pid]
		var live: Dictionary = checks[peer]
		var point := Vector3(expected.player.pos_x, expected.player.pos_y, expected.player.pos_z)
		var matched := {
			"scene": live.scene == expected_scene,
			"alive": live.alive,
			"health": live.health == expected.player._health,
			"position": live.position.distance_to(point) < 0.55,
			"identity": live.identity == pid,
			"inventory_and_storage": same_data(item_rows(live.files), item_rows(expected.files)),
			"narrative": same_data(live.narrative, expected_journal(expected.narrative, false)),
			"campaign_story": same_data(live.story, expected_journal(body.narrative_campaign, true)),
			"player_story": same_data(live.player_story, story_flags(expected.player)),
			"wallet_balance": live.balance == body.team_wallet.balance,
			"personal_receipts": same_data(live.receipts, expected.wallet_receipts),
			"host_wallet": peer != 1 or same_data(live.wallet, expected_wallet(body))
		}
		print("SLOT3_CHECK ", "host" if peer == 1 else "guest", " ", JSON.stringify(matched), " hp=", live.health, " position=", live.position, " expected=", point)
		var role := "host" if peer == 1 else "guest"
		var observation := FileAccess.open("user://slot3_live_" + role + ".json", FileAccess.WRITE)
		if observation != null: observation.store_string(JSON.stringify(live))
		if false in matched.values(): complete = false
	if not complete:
		stop_case.rpc("FAIL_RESTORED_STATE")
		return
	print("SLOT3_PARTY_VERIFIED")
	if phase == "observer":
		await observer_case()
		return
	if phase == "b-save":
		await save_arrival(LOWER)
		return
	if phase == "restore" or cold:
		stop_case.rpc("PASS")
		return
	if phase == "guest-door":
		await test_guest_door(body)
	else:
		stop_case.rpc("FAIL_UNKNOWN_CASE")

func same_data(a: Variant, b: Variant) -> bool:
	# Native dictionaries can contain integers while Godot's JSON reader
	# returns floats. Compare the two through the same JSON representation.
	return JSON.parse_string(JSON.stringify(a)) == JSON.parse_string(JSON.stringify(b))

# Legacy saves lack the empty tutorial ledger, pocket and per-player wallet fields.
# Compare the full migrated values, including the identity set and every receipt.
func expected_journal(old: Dictionary, campaign: bool) -> Dictionary:
	var result := old.duplicate(true)
	if not result.has("tutorials"):
		result["tutorials"] = {} if campaign else {"lessons": {}, "seen": {}}
	return result

func expected_wallet(body: Dictionary) -> Dictionary:
	var result: Dictionary = body.team_wallet.duplicate(true)
	if int(result.version) == 1:
		result.version = 2
		result.opening_balance = 0
		result.scarab_opening = 0
		result.stocks = {}
		result.balances = {}
		result.scarabs = {}
		for pid in body.players:
			result.balances[pid] = result.balance
			result.scarabs[pid] = 0
	return result

func item_rows(files: Dictionary) -> Dictionary:
	var result := {}
	for name in files:
		var rows := []
		for line in str(files[name]).split("\n", false):
			var row: Dictionary = JSON.parse_string(line)
			# The stock loader generates fresh object IDs for equipped items.
			row.erase("uuid")
			if not row.has("pocket_item"): row["pocket_item"] = ""
			rows.append(row)
		result[name] = rows
	return result

func story_flags(player: Dictionary) -> Dictionary:
	var flags := {}
	for key in ["_heart_lock_unlocked", "_has_talked_to_owl", "_prophecy_vision_shown", "_altar_effigy", "_symbol_levels"]:
		flags[key] = player.get(key)
	return flags

@rpc("authority", "call_local", "reliable")
func capture() -> void:
	var part: Dictionary = saves()._player_part()
	var p = Util.Player()
	var row := {"scene": Util.World().scene_file_path, "position": p.global_position,
		"health": p.get_health(), "alive": p.alive(), "identity": saves().player_id,
		"files": part.get("files", {}), "narrative": saves()._journal().serialize_player(),
		"story": saves()._journal().serialize_campaign(), "wallet": saves()._wallet().serialize_campaign(),
		"player_story": story_flags(part.get("player", {})), "balance": saves()._wallet()._balance,
		"receipts": saves()._wallet().serialize_player()}
	if multiplayer.is_server(): checks[1] = row
	else: submit.rpc_id(1, row)

@rpc("any_peer","call_remote","reliable")
func submit(row: Dictionary) -> void:
	if multiplayer.is_server() and multiplayer.get_remote_sender_id() in roster:
		checks[multiplayer.get_remote_sender_id()] = row

@rpc("authority","call_local","reliable")
func stop_case(label: String) -> void:
	finished = true
	print("SLOT3_RESULT ", label)
	await delay(0.5)
	get_tree().quit(0 if label == "PASS" else 2)

func test_guest_door(source_checkpoint: Dictionary) -> void:
	var guest: int = multiplayer.get_peers()[0]
	var travel = session().get_node("TravelCoordinator")
	var door = Util.World().get_node(DOORS + "DoorSewerB3")
	for approve in [false, true]:
		use_door_from_fixture.rpc_id(guest)
		if not await until(func(): return travel._phase == "voting" and travel._proposal.get("sender") == guest, 12):
			stop_case.rpc("FAIL_GUEST_PROPOSAL")
			return
		if travel._proposal.source.get_ref() != door or travel._proposal.destination != C:
			stop_case.rpc("FAIL_DOOR_SOURCE")
			return
		if approve:
			enable_vote.rpc()
		else:
			travel.vote(false)
			if not await until(func(): return not travel.is_busy() and ready(LOWER), 8):
				stop_case.rpc("FAIL_DECLINE_CHANGED_WORLD")
				return
			checks.clear()
			capture.rpc()
			if not await until(func(): return checks.size() == roster.size(), 8):
				stop_case.rpc("FAIL_DECLINE_CAPTURE")
				return
			for peer in roster:
				if checks[peer].scene != LOWER or checks[peer].identity != saves().player_id_for_peer(peer):
					stop_case.rpc("FAIL_DECLINE_PARTY")
					return
			print("SLOT3_DECLINE_STAYED_IN_B")
	if not await until(func(): return ready(C) and not travel.is_busy(), 70) or not await collect("actual_arrival", false):
		stop_case.rpc("FAIL_C_DOOR")
		return
	var arrival = Util.World().get_node(DOORS + "DoorSewerB3South")
	for row in reports.values():
		var xyz: Array = row.position
		if row.frozen or Vector3(xyz[0], xyz[1], xyz[2]).distance_to(arrival.global_position) > 6.0:
			stop_case.rpc("FAIL_C_ENTRANCE")
			return
	print("SLOT3_GUEST_DOOR_BOTH_IN_C")
	await save_arrival(C, source_checkpoint)

@rpc("authority", "call_remote", "reliable")
func use_door_from_fixture() -> void:
	var travel = session().get_node("TravelCoordinator")
	if not await until(func(): return ready(LOWER) and not travel.is_busy(), 8): return
	var door = Util.World().get_node(DOORS + "DoorSewerB3")
	var p = Util.Player()
	if not p.alive() or p.is_frozen() or p.is_reading_messages(): return
	if door.is_locked or door.is_blocked or door.destination_scene != C: return
	var point: Vector3 = door.global_position + Vector3(0, 0, -1.25)
	var ray := PhysicsRayQueryParameters3D.create(point + Vector3.UP, point - Vector3.UP * 2, 32769)
	ray.exclude = [p.get_rid()]
	var floor_hit: Dictionary = p.get_world_3d().direct_space_state.intersect_ray(ray)
	if floor_hit.is_empty() or floor_hit.normal.y < 0.7: return
	var feet: Vector3 = floor_hit.position + Vector3.UP * 0.05
	var shape := PhysicsShapeQueryParameters3D.new()
	shape.shape = p.collision_standing.shape
	shape.transform = p.collision_standing.global_transform
	shape.transform.origin += feet - p.global_position
	shape.exclude = [p.get_rid()]
	shape.collision_mask = 32769
	if not p.get_world_3d().direct_space_state.intersect_shape(shape, 1).is_empty(): return
	p.global_position = feet
	p.velocity = Vector3.ZERO
	await get_tree().physics_frame
	if p.global_position.distance_to(door.global_position) <= 2.2:
		print("SLOT3_FIXTURE guest at authored door; corridor omitted")
		door.interact()

func save_arrival(expected_scene: String, source_checkpoint: Dictionary = {}) -> void:
	# The historical profile occupied every slot. Only replace slot 0 in the
	# runner's disposable copy. The source profiles and slot 3 stay intact.
	var result: Array = []
	if not await until(func(): return not saves()._travel_busy() and saves()._shared().ready_for_checkpoint() and not saves()._inventory_busy(), 18):
		stop_case.rpc("FAIL_SAVE_READINESS")
		return
	saves().save(NEW_SLOT, func(header, error): result.assign([header,error]))
	if not await until(func(): return not result.is_empty(), 25) or str(result[1]) != "":
		print("SLOT3_SAVE_ERROR ", result)
		stop_case.rpc("FAIL_SAVE")
		return
	var saved: Dictionary = saves()._read_body(NEW_SLOT)
	if saved.get("scene") != expected_scene or saved.players.size() != 2:
		stop_case.rpc("FAIL_C_CHECKPOINT")
		return
	if not source_checkpoint.is_empty():
		if not same_data(saved.team_wallet, expected_wallet(source_checkpoint)):
			stop_case.rpc("FAIL_DOOR_CHANGED_WALLET")
			return
		for pid in source_checkpoint.players:
			if not saved.players.has(pid):
				stop_case.rpc("FAIL_DOOR_CHANGED_IDENTITY")
				return
			var before: Dictionary = source_checkpoint.players[pid]
			var after: Dictionary = saved.players[pid]
			if not same_data(item_rows(before.files), item_rows(after.files)) or not same_data(before.wallet_receipts, after.wallet_receipts):
				stop_case.rpc("FAIL_DOOR_CHANGED_ITEMS")
				return
	stop_case.rpc("PASS")

func observer_case() -> void:
	var peer = multiplayer.get_peers()[0]
	var actor = session().get_remote_players()[peer]
	var rig = actor._model
	var animation = rig._animation
	if animation == null:
		stop_case.rpc("FAIL_VISUAL_MODEL")
		return
	var before: float = animation.current_animation_position
	await delay(0.23)
	if animation.current_animation != "idle_weapon" or is_equal_approx(before, animation.current_animation_position):
		stop_case.rpc("FAIL_IDLE_ANIMATION_CLOCK")
		return
	var p = Util.Player()
	var origin: Vector3 = p.global_position
	p.die()
	if not await until(func(): return p.has_node("CoopSpectator") and p.get_node("CoopSpectator").current, 10):
		stop_case.rpc("FAIL_OBSERVER_ENTER")
		return
	await delay(4.5)
	var view = p.get_node("CoopSpectator")
	if view.target_id != peer or p.get_viewport().get_camera_3d() != view or not p._dead or p.hud.screen_die.visible or p.global_position.distance_to(origin) > 0.3 or view.global_position.distance_to(actor.global_position) > 5:
		stop_case.rpc("FAIL_OBSERVER_OWNERSHIP")
		return
	print("OBSERVER_VIEW PASS peer=",peer," distance=",view.global_position.distance_to(actor.global_position))
	# Exercise the same local presentation boundary the paid rescue commits.
	session()._revive_local(p)
	await delay(0.5)
	if not p.alive() or not p.cam.current or p.has_node("CoopSpectator"):
		stop_case.rpc("FAIL_OBSERVER_RELEASE")
		return
	print("OBSERVER_RELEASE PASS")
	stop_case.rpc("PASS")
