extends "res://scripts/coop/economy_case.gd"

## Real authored pickups and LAN roster, per-process in-memory Steam achievements.
class Account extends RefCounted:
	var earned := {}
	var writes := {}
	func getAchievement(id: String) -> Dictionary:
		return {"ret": true, "achieved": earned.has(id)}
	func setAchievement(id: String) -> bool:
		earned[id] = true
		writes[id] = int(writes.get(id, 0)) + 1
		return true
	func storeStats() -> bool: return true
	func run_callbacks() -> void: pass
	func getSteamID() -> int: return 0
	func getPersonaName() -> String: return "Fixture"
	func getCurrentGameLanguage() -> String: return "schinese"

var account := Account.new()
var observations := {}

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	started = Time.get_ticks_msec()
	if "--effigy-awards-four" not in OS.get_cmdline_user_args():
		set_process(false)
		return
	case_name = "effigy-awards"
	players = 4

@rpc("authority", "call_local", "reliable")
func install_account() -> void:
	Steamworks._steam = account
	Steamworks._stats_ready = true
	Steamworks.achievements_enabled = true

@rpc("authority", "call_local", "reliable")
func read_account(serial: int) -> void:
	var data := account.writes.duplicate()
	if multiplayer.is_server(): observations[1] = data
	else: report_account.rpc_id(1, serial, data)

@rpc("any_peer", "call_remote", "reliable")
func report_account(serial: int, data: Dictionary) -> void:
	if serial == sample_id and multiplayer.get_remote_sender_id() in roster:
		observations[multiplayer.get_remote_sender_id()] = data

func run() -> void:
	roster = [1]
	roster.append_array(multiplayer.get_peers())
	install_account.rpc()
	if not check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL), "start campaign"): finish(false); return
	if not check(await until(quiet, 80), "tutorial team ready"): finish(false); return
	var cases := [
		["res://scenes/community_center/community_center1_alt.scn", "effigy_limbs", Steamworks.ACH.LIMBS_EFFIGY],
		["res://scenes/cave/cave3.scn", "effigy_embryo", Steamworks.ACH.EMBRYO_EFFIGY],
		["res://scenes/slaughterhouse/slaughterhouse4.scn", "effigy_toy", Steamworks.ACH.TOY_EFFIGY],
	]
	var acquired := []
	for index in cases.size():
		var entry: Array = cases[index]
		actual_scene = entry[0]
		_fixture_entry.rpc(actual_scene)
		if not check(await until(quiet, 75), "team ready at " + actual_scene): break
		var path := "PickUps/" + str(entry[1])
		if not check(Util.World().get_node_or_null(path) != null, "authored source " + path): break
		op.rpc("clear")
		op.rpc("near", path)
		await delay(0.7)
		send(roster[(index + 1) % 4], "pickup", path)
		acquired.append(entry[2])
		var end := Time.get_ticks_msec() + 12000
		var correct := false
		while not correct and Time.get_ticks_msec() < end:
			sample_id += 1
			observations.clear()
			read_account.rpc(sample_id)
			await delay(0.4)
			correct = observations.size() == 4
			for row in observations.values():
				for other in cases:
					var expected := 1 if other[2] in acquired else 0
					if row.get(other[2], 0) != expected: correct = false
		print("EFFIGY_ACCOUNTS ", entry[1], " ", observations)
		if not check(correct, "all four accounts unlock exactly the acquired effigies once"): break
	finish(not failed)
