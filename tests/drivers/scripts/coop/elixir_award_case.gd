extends "res://scripts/coop/rune_award_case.gd"

const Elixirs = preload("res://scripts/coop/elixir_achievements.gd")
const PARK := "res://scenes/parking_lot/parking_lot3.scn"

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	started = Time.get_ticks_msec()
	cold = "--elixir-cold-four" in OS.get_cmdline_user_args()
	if not cold and "--elixir-four" not in OS.get_cmdline_user_args():
		set_process(false)
		return
	case_name = "elixir-awards"
	players = 4

@rpc("authority", "call_local", "reliable")
func brew(path: String, buttons: Array) -> void:
	var altar = Util.World().get_node(path)
	altar.reset_visuals()
	altar._ingredient_availability.fill(true)
	for button in buttons: altar.interact(button)

func elixirs_match(expected: Array) -> bool:
	var end := Time.get_ticks_msec() + 15000
	while Time.get_ticks_msec() < end:
		sample_id += 1
		observations.clear()
		read_account.rpc(sample_id)
		await delay(0.4)
		var correct := observations.size() == 4
		for row in observations.values():
			for award in Elixirs.IDS.values():
				if row.get(award, 0) != (1 if award in expected else 0): correct = false
		if correct: return true
	print("ELIXIR_ACCOUNTS ", observations, " expected=", expected)
	return false

func run() -> void:
	roster = [1]
	roster.append_array(multiplayer.get_peers())
	login_fake.rpc(0)
	var all := Elixirs.IDS.values()
	if cold:
		check(Util.Player() == null, "cold login before loading checkpoint")
		if not check(await elixirs_match(all), "old host slot and three account receipts restore both awards"): finish(false); return
		login_fake.rpc(10000)
		await delay(2.5)
		check(await elixirs_match([]), "different Steam accounts excluded")
		finish(not failed)
		return
	if not check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL), "start four-player party"): finish(false); return
	if not check(await until(quiet, 80), "tutorial ready"): finish(false); return
	actual_scene = SEWER
	_fixture_entry.rpc(SEWER)
	if not check(await until(quiet, 75), "authored sewer ready"): finish(false); return
	var altar: Node
	for node in Util.World().find_children("*", "", true, false):
		if node.get_script() and node.get_script().resource_path == "res://scripts/mp/world/prop_alchemy_altar_mp.gd": altar = node; break
	if not check(altar != null and await elixirs_match([]), "no craft, no unlock"): finish(false); return
	var path := str(Util.World().get_path_to(altar))
	brew.rpc_id(roster[1], path, [4, 2, 0])
	if not check(await elixirs_match([Elixirs.IDS.elixir_green]), "guest brews green, four distinct accounts once"): finish(false); return
	brew(path, [3, 1, 0])
	if not check(await elixirs_match(all), "host brews red, four distinct accounts once"): finish(false); return
	if not await save_group(2): finish(false); return
	var body: Dictionary = saves()._read_body(2)
	check(Elixirs.valid_awards(body.reward_ledger.elixir_brews).size() == 2, "both receipts in host ledger")
	body.reward_ledger.erase("elixir_brews")
	for part in body.players.values(): part.receipts.erase("elixir_brews")
	check(Elixirs.from_checkpoint(body).size() == 2, "legacy two members' separate inventories prove both")
	check(Store.write(saves().mp_path(2), body, saves()._valid_body), "replace isolated slot with legacy fixture")
	check(saves().saved_elixir_awards("steam:7999999").is_empty(), "unrelated account excluded")
	actual_scene = PARK
	_fixture_entry.rpc(PARK)
	if not check(await until(quiet, 75), "four players enter patched parking arena"): finish(false); return
	var trap: Node
	for lever in get_tree().get_nodes_in_group("lever"):
		if lever.target and lever.target.get_script().resource_path == "res://scripts/coop/parking_spikes.gd": trap = lever.target; break
	if check(trap != null, "patched spike lever injected"):
		trap.emit("on")
		check(await until(func(): return trap.trigger_hurt.hurt_npc and trap.trigger_hurt.damage == 300, 5), "host NPC hit window opens")
		check(await until(func(): return trap.trigger_hurt.damage == 0, 2), "hit window closes")
	var proof := "user://coop_elixir_awards_%d.json" % account.getSteamID()
	for file in [proof, proof + ".bak"]:
		if FileAccess.file_exists(file): check(DirAccess.remove_absolute(file) == OK, "remove host receipt to force checkpoint-only cold scan")
	finish(not failed)
