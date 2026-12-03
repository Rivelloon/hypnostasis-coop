extends "res://scripts/coop/effigy_award_case.gd"

const Runes = preload("res://scripts/coop/rune_achievements.gd")
const Store = preload("res://scripts/coop/checkpoint_store.gd")

class RuneAccount extends Account:
	var steam_id: int
	func getSteamID() -> int: return steam_id

var cold := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	started = Time.get_ticks_msec()
	var args := OS.get_cmdline_user_args()
	cold = "--rune-awards-cold-four" in args
	if not cold and "--rune-awards-four" not in args:
		set_process(false)
		return
	case_name = "rune-awards"
	players = 4

@rpc("authority", "call_local", "reliable")
func login_fake(offset: int) -> void:
	var fake := RuneAccount.new()
	fake.steam_id = int(str(saves().player_id).get_slice(":", 1)) + offset
	account = fake
	install_account()

@rpc("authority", "call_local", "reliable")
func upgrade_rune(symbol: int) -> void:
	var p = Util.Player()
	clear_dialogue()
	if not p.alchemy_symbols.has(symbol): p.add_symbol(symbol)
	var shrine = load("res://scripts/triggers/trigger_interact_symbol_upgrade.gd").new()
	shrine.symbol = symbol
	Util.World().add_child(shrine)
	# Authored confirmation Event calls the original animating upgrade callback.
	shrine._upgrade_event.activate()
	await until(func(): return not p.is_frozen(), 12)
	clear_dialogue()
	shrine.queue_free()

func accounts_match(allowed: Array, guests: Array) -> bool:
	var end := Time.get_ticks_msec() + 18000
	while Time.get_ticks_msec() < end:
		sample_id += 1
		observations.clear()
		read_account.rpc(sample_id)
		await delay(0.45)
		if observations.size() != players: continue
		var correct := true
		for peer in roster:
			var expected: Array = allowed if peer == 1 else guests
			for award in Runes.IDS.values():
				if observations[peer].get(award, 0) != (1 if award in expected else 0):
					correct = false
		if correct: return true
	print("RUNE_ACCOUNTS expected=", allowed, " guests=", guests, " observed=", observations)
	return false

func run() -> void:
	roster = [1]
	roster.append_array(multiplayer.get_peers())
	login_fake.rpc(0)
	var all := Runes.IDS.values()
	var sulfur := [Steamworks.ACH.SULFUR_II]
	if cold:
		check(saves().last_slot == -1 and Util.Player() == null, "startup at lobby before loading a campaign")
		if not check(await accounts_match(sulfur, all), "startup: legacy host slot and three clients' local account witnesses"): finish(false); return
		login_fake.rpc(10000)
		await delay(2.5)
		if not check(await accounts_match([], []), "another account cannot inherit old startup awards"): finish(false); return
		if not await restore_group(3, TUTORIAL): finish(false); return
		check(await accounts_match(sulfur, sulfur), "joined party earns only the level-two rune from one legacy member")
		finish(not failed)
		return
	if not check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL), "start campaign"): finish(false); return
	if not check(await until(quiet, 80), "four-player tutorial ready"): finish(false); return
	if not await save_group(2): finish(false); return
	var body: Dictionary = saves()._read_body(2)
	body.reward_ledger.erase("rune_upgrades")
	for part in body.players.values(): part.player["_symbol_levels"] = {str(TransformationCircle.Symbol.AETHER): 1}
	var carrier: String = saves().player_id_for_peer(roster[1])
	body.players[carrier].player._symbol_levels[str(TransformationCircle.Symbol.SULFUR)] = 2
	if not check(Store.write(saves().mp_path(3), body, saves()._valid_body), "isolated old-format slot, only one member upgraded"): finish(false); return
	check(saves().saved_rune_awards(saves().player_id) == {Steamworks.ACH.SULFUR_II: true}, "startup reader recognizes only actual level two")
	check(saves().saved_rune_awards("steam:7999999").is_empty(), "unrelated campaign ignored")
	var acquired := []
	# A fresh account scan can see the prepared future legacy fixture. Keep that
	# evidence out of this real-time upgrade run, then restore the fixture at exit.
	var old_path: String = saves().mp_path(3)
	var parked := old_path + ".legacy-fixture"
	if not check(DirAccess.rename_absolute(old_path, parked) == OK, "park old-format fixture for cold run"): finish(false); return
	var index := 0
	for symbol in Runes.IDS:
		var collector: int = roster[(index + 1) % players]
		if collector == 1: upgrade_rune(symbol)
		else: upgrade_rune.rpc_id(collector, symbol)
		acquired.append(Runes.IDS[symbol])
		if not check(await accounts_match(acquired, acquired), "original upgrade reaches four accounts exactly once: " + str(symbol)): break
		index += 1
	check(DirAccess.rename_absolute(parked, old_path) == OK, "restore legacy fixture for fresh process")
	# Simulate the old host: only the legacy checkpoint exists on their PC.
	# Guests keep the new locally earned receipt. All paths are isolated test profiles.
	var proof := "user://coop_rune_awards_%d.json" % account.getSteamID()
	for path in [proof, proof + ".bak"]:
		if FileAccess.file_exists(path): check(DirAccess.remove_absolute(path) == OK, "prepare host without local receipt")
	finish(not failed)
