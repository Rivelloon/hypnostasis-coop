extends Node
## Opt-in integration checks against the original campaign, engine and inventory.
## Never instantiated by an ordinary launch.
var _cold_resume := false
var _started := false
var _failed := false
var _samples: Dictionary = {}
var _sample_id := 0
var _pulse := 0.0
var _roster: Array[int] = []
var _finished := false
var _arrival_position: Vector3
var _arrival_recorded := false
var _reported_arrival_motion := false
const FLASHLIGHT := "utility_flashlight"
const KNIFE := "weapon_knife"
const VODKA := "refreshment_vodka"

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_cold_resume = "--coop-test-cold-resume" in OS.get_cmdline_user_args()
	get_parent().get_node("SceneBarrier").world_released.connect(func(scene):
		if not _arrival_recorded and scene == "res://scenes/transition/tutorial.tscn" and Util.Player() != null:
			_arrival_position = Util.Player().global_position
			_arrival_recorded = true
			print("COOP_TEST_ARRIVAL: ", _arrival_position)
	)

func _process(_delta: float) -> void:
	if _arrival_recorded and not _started and not _reported_arrival_motion:
		var player = Util.Player()
		if player != null and Vector2(player.global_position.x - _arrival_position.x, player.global_position.z - _arrival_position.z).length() > 0.1:
			_reported_arrival_motion = true
			print("COOP_TEST_ARRIVAL_MOTION: from=", _arrival_position, " to=", player.global_position, " input=", Input.get_vector("left", "right", "forward", "backward"), " velocity=", player.velocity, " pads=", Input.get_connected_joypads())
	_pulse += _delta
	if _pulse >= 10.0:
		_pulse = 0.0
		var current = get_tree().current_scene
		print("COOP_TEST_PULSE: ", current.scene_file_path if current else "loading", " paused=", get_tree().paused, " online=", get_parent().is_online())
	if _started or not multiplayer.is_server() or not get_parent().is_online():
		return
	if _cold_resume:
		var saves = get_parent().get_node("MPSaves")
		if Util.is_in_main_menu() and multiplayer.get_peers().size() == 1 and saves._peer_ids.size() == 1 and not get_parent().get_node("CampaignAdmission").connection_pending():
			_started = true
			_resume_checkpoint.call_deferred()
		return
	var w = Util.World()
	var boot = get_node("/root/CoopBootstrap")
	if w == null or w.scene_file_path != "res://scenes/transition/tutorial.tscn" or get_tree().paused or boot._need_initial_checkpoint:
		return
	_started = true
	_run.call_deferred()

func _resume_checkpoint() -> void:
	var saves = get_parent().get_node("MPSaves")
	var body: Dictionary = saves._read_body(0)
	if not _check(body.get("players", {}).size() == 2 and saves.load_slot(0), "cold start accepted existing two-player slot"):
		_finish.rpc(false)
		return
	var deadline := Time.get_ticks_msec() + 120000
	while Time.get_ticks_msec() < deadline and (saves.loading() or Util.World() == null or get_tree().paused):
		await _delay(0.1)
	await _delay(1)
	_roster.assign([1])
	for peer in multiplayer.get_peers():
		_roster.append(peer)
	await _collect()
	if _all_reported():
		for peer in _roster:
			var sample: Dictionary = _samples[peer]
			var saved: Dictionary = body.players[saves.player_id_for_peer(peer)].player
			var pos := Vector3(saved.pos_x, saved.pos_y, saved.pos_z)
			_check(sample.get("ready", false) and sample.get("scene", "") == body.scene, "cold restore released original scene on peer %s" % peer)
			_check(sample.flashlight == 1 and sample.knife == 1 and sample.vodka == 0, "cold restore retained checkpoint inventory on peer %s" % peer)
			_check(sample.has("position") and sample.position.distance_to(pos) < 0.05, "cold restore retained personal position on peer %s" % peer)
	_finish.rpc(not _failed)

func _delay(seconds: float) -> void:
	await get_tree().create_timer(seconds, true).timeout

func _check(ok: bool, message: String) -> bool:
	print("COOP_CAMPAIGN_CHECK: ", "PASS " if ok else "FAIL ", message)
	if not ok:
		_failed = true
	return ok

func _expected_players() -> int:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--coop-clients="):
			return int(arg.get_slice("=", 1)) + 1
	return 2

func _all_reported() -> bool:
	return _check(_samples.size() == _expected_players() and _roster.all(func(id): return _samples.has(id)), "entire original test roster reported")

func _run() -> void:
	print("COOP_CAMPAIGN_TEST_BEGIN: actual tutorial, original inventory, original engine")
	var registry := {}
	for item_id in Items.item_table:
		var item = Items.item_table[item_id]
		registry[item_id] = {"resource_path": item.resource_path, "pickup_path": item.pickup_path}
	var registry_file = FileAccess.open("user://item-registry.json", FileAccess.WRITE)
	if registry_file:
		registry_file.store_string(JSON.stringify(registry, "\t"))
		registry_file.close()
	for item in [FLASHLIGHT, KNIFE, VODKA]:
		if not _check(Items.item_table.has(item), "canonical runtime item ID exists: " + item):
			_finish.rpc(false)
			return
	await _delay(1.0)
	var peers = multiplayer.get_peers()
	if not _check(peers.size() == _expected_players() - 1, "required player count still connected"):
		_finish.rpc(false)
		return
	_roster.assign([1])
	for id in peers:
		_roster.append(id)
	await _collect()
	if not _all_reported():
		_finish.rpc(false)
		return
	for i in _roster.size():
		for j in range(i + 1, _roster.size()):
			# Inspect the actual body transform at the release boundary. A graphical
			# player may legitimately move before the later inventory sample.
			var a: Vector3 = _samples[_roster[i]].arrival_position
			var b: Vector3 = _samples[_roster[j]].arrival_position
			_check(_samples[_roster[i]].arrival_recorded and _samples[_roster[j]].arrival_recorded, "both arrival transforms observed before gameplay resumed: %s/%s" % [_roster[i], _roster[j]])
			_check(Vector2(a.x - b.x, a.z - b.z).length() >= 0.85, "separate safe tutorial arrival positions: %s/%s" % [_roster[i], _roster[j]])
	var checkpoint_position: Vector3 = _samples[1].position
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("user://campaign-start.png")
	_take_pickup("flashlight")
	_take_pickup.rpc_id(peers[0], "w_knife")
	await _delay(3.0)
	# The pickup helper teleports beside an item that may sit above the floor.
	# Save from the already validated, grounded entrance instead. Deliberately
	# share this point: restoring a checkpoint must not scatter the party again.
	_stand_for_checkpoint.rpc(checkpoint_position)
	await _delay(1.0)
	await _collect()
	if not _all_reported():
		_finish.rpc(false)
		return
	for id in _samples:
		_check(int(_samples[id].flashlight) == 1 and int(_samples[id].knife) == 1, "each player receives first equipment exactly once: %s" % id)
	var before = _samples.duplicate(true)
	_check(Util.World().get_node_or_null("flashlight") == null and Util.World().get_node_or_null("w_knife") == null, "claimed world pickups removed")
	var saves = get_parent().get_node("MPSaves")
	var result: Array = []
	saves.save(0, func(header, error): result.assign([header, error]))
	var deadline := Time.get_ticks_msec() + 18000
	while result.is_empty() and Time.get_ticks_msec() < deadline:
		await _delay(0.1)
	if not _check(not result.is_empty() and str(result[1]).is_empty(), "atomic real campaign save: %s" % str(result)):
		_finish.rpc(false)
		return
	var saved_body: Dictionary = saves._read_body(0)
	var saved_positions := {}
	for id in _roster:
		var saved_player: Dictionary = saved_body.players[saves.player_id_for_peer(id)].player
		saved_positions[id] = Vector3(saved_player.pos_x, saved_player.pos_y, saved_player.pos_z)
	_take_pickup("ViewportContainer/Viewport/Map/vodka")
	await _delay(1.0)
	_check(Util.World().get_node_or_null("ViewportContainer/Viewport/Map/vodka") == null, "post-save real consumable collected")
	await _collect()
	if not _all_reported():
		_finish.rpc(false)
		return
	_check(_samples.has(1) and int(_samples[1].vodka) == int(before[1].vodka) + 1, "collector actually gained exactly one consumable before rollback")
	for id in peers:
		_check(_samples.has(id) and _samples[id].vodka == before[id].vodka, "consumable is not duplicated to teammate: %s" % id)
	var previous_world = weakref(Util.World())
	if not _check(saves.load_slot(0), "whole party accepts checkpoint load"):
		_finish.rpc(false)
		return
	deadline = Time.get_ticks_msec() + 180000
	while Time.get_ticks_msec() < deadline:
		await _delay(0.1)
		if Util.World() != null and Util.World() != previous_world.get_ref() and not saves.loading() and not get_tree().paused:
			break
	_check(not saves.loading() and not get_tree().paused, "party reload completed and released pause")
	await _delay(2.0)
	await _collect()
	if not _all_reported():
		_finish.rpc(false)
		return
	for id in before:
		_check(_samples.has(id) and _samples[id].flashlight == before[id].flashlight and _samples[id].knife == before[id].knife and _samples[id].vodka == before[id].vodka, "inventory rollback and no duplicate rewards: %s" % id)
		_check((_samples[id].position as Vector3).distance_to(saved_positions[id]) < 0.05, "checkpoint restores personal position without spawn offsets: %s" % id)
	_check(Util.World() != null and Util.World().get_node_or_null("ViewportContainer/Viewport/Map/vodka") != null, "world pickup restored together with inventories")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("user://campaign-integration.png")
	_finish.rpc(not _failed)

@rpc("authority", "call_remote", "reliable")
func _take_pickup(path: String) -> void:
	var w = Util.World()
	var pickup = w.get_node_or_null(NodePath(path)) if w else null
	var p = Util.Player()
	if pickup == null or p == null:
		print("COOP_CAMPAIGN_PICKUP_MISSING: ", path)
		return
	p.global_position = pickup.global_position + Vector3(0.0, 0.15, 0.6)
	p.velocity = Vector3.ZERO
	pickup.interact()
	print("COOP_CAMPAIGN_PICKUP: ", path)

@rpc("authority", "call_local", "reliable")
func _stand_for_checkpoint(position: Vector3) -> void:
	var p = Util.Player()
	if p:
		p.global_position = position
		p.velocity = Vector3.ZERO

func _collect() -> void:
	_sample_id += 1
	_samples.clear()
	_sample.rpc(_sample_id)
	var deadline := Time.get_ticks_msec() + 5000
	while _samples.size() < _expected_players() and Time.get_ticks_msec() < deadline:
		await _delay(0.1)

@rpc("authority", "call_local", "reliable")
func _sample(id: int) -> void:
	var p = Util.Player()
	var data := {"flashlight": -1, "knife": -1, "vodka": -1}
	if p:
		data = {"flashlight": p.get_item_count(FLASHLIGHT), "knife": p.get_item_count(KNIFE), "vodka": p.get_item_count(VODKA), "position": p.global_position, "arrival_position": _arrival_position, "arrival_recorded": _arrival_recorded}
	if _cold_resume:
		data["ready"] = not get_parent().get_node("MPSaves").loading() and not get_tree().paused
		data["scene"] = Util.World().scene_file_path if Util.World() != null else ""
	print("COOP_CAMPAIGN_INVENTORY: ", data)
	if multiplayer.is_server():
		_samples[1] = data
	else:
		_sample_result.rpc_id(1, id, data)

@rpc("any_peer", "call_remote", "reliable")
func _sample_result(id: int, data: Dictionary) -> void:
	if multiplayer.is_server() and id == _sample_id:
		_samples[multiplayer.get_remote_sender_id()] = data

@rpc("authority", "call_local", "reliable")
func _finish(ok: bool) -> void:
	if _finished:
		return
	_finished = true
	print("COOP_CAMPAIGN_INTEGRATION_", "PASS" if ok else "FAIL")
	await _delay(1.0)
	get_tree().quit(0 if ok else 2)
