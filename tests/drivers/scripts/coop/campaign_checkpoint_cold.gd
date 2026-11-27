extends "res://scripts/coop/sewer_slot3_case.gd"
## PRIVATE cold-process acceptance against the exact stored whole-party body.
## No map, item, movement, health or story fixtures in this continuation.
const ROUTES := {
	"forest":"res://scenes/garden/deep_forest1.tscn",
	"highway":"res://scenes/highway/highway1.tscn",
	"clock":"res://scenes/world_clock/world_clock.tscn",
	"flower":"res://scenes/abyss/dark_room.scn",
}
func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--closure-cold="): phase=arg.get_slice("=",1)
	if phase == "": set_process(false); return
	process_mode = Node.PROCESS_MODE_ALWAYS
	born = Time.get_ticks_msec()
func run() -> void:
	roster=[1]; roster.append_array(multiplayer.get_peers())
	if not ROUTES.has(phase): stop_case.rpc("FAIL_ARGS"); return
	var expected_scene: String=ROUTES[phase]
	var body: Dictionary=saves()._read_body(1)
	if body.is_empty() or body.get("scene") != expected_scene or not saves().load_slot(1):
		stop_case.rpc("FAIL_LOAD"); return
	if not await until(func():return ready(expected_scene) and not saves().loading(),90):
		stop_case.rpc("FAIL_RELEASE"); return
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
			"narrative": same_data(live.narrative, expected.narrative),
			"campaign_story": same_data(live.story, body.narrative_campaign),
			"player_story": same_data(live.player_story, story_flags(expected.player)),
			"wallet_balance": live.balance == body.team_wallet.balance,
			"personal_receipts": same_data(live.receipts, expected.wallet_receipts),
			"host_wallet": peer != 1 or same_data(live.wallet, body.team_wallet)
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
	stop_case.rpc("PASS")
