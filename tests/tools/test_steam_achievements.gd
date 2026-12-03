extends SceneTree

const SteamScript = preload("res://scripts/steamworks.gd")
const Effigies = preload("res://scripts/coop/effigy_achievements.gd")
const Runes = preload("res://scripts/coop/rune_achievements.gd")

class FakeSteam extends RefCounted:
	var earned := {}
	var sets: Array[String] = []
	var stores := 0
	var accepts := true
	var store_ok := true
	func getAchievement(id: String) -> Dictionary:
		return {"ret": true, "achieved": earned.has(id)}
	func setAchievement(id: String) -> bool:
		sets.append(id)
		if accepts: earned[id] = true
		return accepts
	func storeStats() -> bool:
		stores += 1
		return store_ok

var failures: Array[String] = []
var checks: Array[String] = []

func _initialize() -> void:
	_run.call_deferred()

func check(value: bool, label: String) -> void:
	checks.append(label)
	if not value: failures.append(label)

func _run() -> void:
	check(SteamScript.achievement_writes_allowed("Windows", PackedStringArray()), "normal interactive play enabled")
	check(not SteamScript.achievement_writes_allowed("headless", PackedStringArray()), "headless tests disabled")
	check(not SteamScript.achievement_writes_allowed("Windows", PackedStringArray(["--coop-disable-achievements"])), "GPU test flag disabled")
	check(not SteamScript.achievement_writes_allowed("Windows", PackedStringArray(["--coop-test-campaign"])), "campaign automation disabled")
	var service = SteamScript.new()
	check(not service.achievements_enabled, "headless instance protected before ready")
	var fake := FakeSteam.new()
	service._steam = fake
	check(not service.unlock_achievement(SteamScript.ACH.SALT) and fake.sets.is_empty(), "disabled gateway makes no Steam writes")
	service.achievements_enabled = true
	check(service.unlock_achievement(SteamScript.ACH.SALT), "natural achievement ID accepted")
	check(fake.sets == [SteamScript.ACH.SALT] and fake.stores == 1, "achievement stored on local service")
	check(service.unlock_achievement(SteamScript.ACH.SALT) and fake.sets.size() == 1 and fake.stores == 1, "already unlocked does not write again")
	fake.accepts = false
	check(not service.unlock_achievement(SteamScript.ACH.AETHER) and fake.stores == 1, "failed set does not submit stats")
	_check_effigies(service, fake)
	_check_runes()
	service._steam = null
	check(not service.unlock_achievement(SteamScript.ACH.AETHER), "Steam unavailable returns safely")
	service.free()
	var production = root.get_node_or_null("Steamworks")
	if production != null: check(not production.achievements_enabled, "live headless Steam service remains protected")
	print("STEAM_ACHIEVEMENTS_TEST: ", JSON.stringify({"pass": failures.is_empty(), "checks": checks, "failures": failures, "real_steam_writes": false}))
	quit(0 if failures.is_empty() else 1)

func _check_effigies(service: Node, fake: FakeSteam) -> void:
	var removed_limbs := {"path":"/root/World/PickUps/effigy_limbs", "deleted":true}
	var world := {"community_center1_alt":{"state":[removed_limbs]}}
	var body := {"reward_ledger":{}, "host":{"data":"header\ntime\nscene\n"+JSON.stringify(world)}, "players":{}}
	var discoveries := Effigies.checkpoint_discoveries(body)
	check(discoveries == {"effigy_limbs":true}, "legacy authored pickup tombstone backfills only limbs")
	body.players.absent = {"player":{}, "files":{"storage1":'{"filename":"effigy_toy","quantity":1}'}}
	body.players.active = {"player":{"_altar_effigy":"effigy_embryo"}, "files":{"inventory":""}}
	discoveries = Effigies.checkpoint_discoveries(body)
	check(discoveries.size()==3, "absent teammate storage and placed altar count")
	var confirmed := {}
	fake.accepts = true
	fake.store_ok = false
	Effigies.reconcile(service, {"effigy_limbs":true}, confirmed)
	check(confirmed.is_empty(), "unsubmitted Steam stats remain pending")
	var set_count := fake.sets.size()
	fake.store_ok = true
	Effigies.reconcile(service, {"effigy_limbs":true}, confirmed)
	check(confirmed.has("effigy_limbs") and fake.sets.size()==set_count, "failed Steam store retried without setting achievement twice")
	Effigies.reconcile(service, discoveries, confirmed)
	var ids := ["NEW_ACHIEVEMENT_1_3","NEW_ACHIEVEMENT_1_4","NEW_ACHIEVEMENT_1_5"]
	check(confirmed.size()==3 and fake.sets.slice(-3)==ids, "three independent real Steam IDs")
	set_count = fake.sets.size()
	var stores := fake.stores
	Effigies.reconcile(service, discoveries, {})
	check(fake.sets.size()==set_count and fake.stores==stores, "reloading on account with achievements makes zero writes")
	body.players.clear()
	world = {"slaughterhouse4":{"state":[removed_limbs, {"path":"/root/World/PickUps/effigy_toy","deleted":false}]}}
	body.host.data = "header\ntime\nscene\n"+JSON.stringify(world)
	check(Effigies.checkpoint_discoveries(body).is_empty(), "uncollected and mislocated idols do not qualify")
	body.reward_ledger.effigy_discoveries = {"effigy_embryo":true, "effigy_toy":false, "bogus":true}
	check(Effigies.checkpoint_discoveries(body)=={"effigy_embryo":true}, "only confirmed campaign discovery survives consumption")
	for item in Effigies.SCENES:
		check(Effigies.source_matches(Effigies.SCENES[item],"PickUps/"+str(item),item), "authored pickup "+str(item))
		check(not Effigies.source_matches(Effigies.SCENES[item],"NetDrop_1",item), "transfer cannot earn "+str(item))

func _check_runes() -> void:
	var symbols := TransformationCircle.Symbol
	var levels := {str(symbols.SALT): 2, symbols.LUNA: 2.0, symbols.AETHER: 1, symbols.SULFUR: "2", symbols.VERDIGRIS: 2}
	check(Runes.from_levels(levels) == {SteamScript.ACH.SALT_II:true, SteamScript.ACH.LUNA_II:true}, "runes use actual level two, support JSON and enum keys, and exclude Verdigris")
	var live: Dictionary[TransformationCircle.Symbol, int] = {TransformationCircle.Symbol.AETHER: 2, TransformationCircle.Symbol.VERDIGRIS: 2}
	check(Runes.from_levels(live) == {SteamScript.ACH.AETHER_II:true}, "live typed enum dictionary grants only the actual upgraded rune")
	var serialized: Dictionary[String, int] = {"2":2, "03":2, "+5":2, "2e0":2, "4.0":2}
	check(Runes.from_levels(serialized) == {SteamScript.ACH.AETHER_II:true}, "typed save keys accept only the canonical decimal form")
	var invalid := {"bogus":true, SteamScript.ACH.SALT_II:false, SteamScript.ACH.AETHER_II:1}
	check(Runes.valid_awards(invalid).is_empty(), "malformed or unknown award flags grant nothing")
	var body := {"reward_ledger":{}, "players":{
		"host":{"player":{"last_drawn_symbol":symbols.AETHER}},
		"absent":{"player":{"_symbol_levels":{str(symbols.SULFUR):2}}}
	}}
	check(Runes.from_checkpoint(body) == {SteamScript.ACH.SULFUR_II:true}, "old member upgrade qualifies the party without inferring an upgrade from attunement")
	body.reward_ledger.rune_upgrades = {SteamScript.ACH.AETHER_II:true}
	check(Runes.from_checkpoint(body).size() == 2, "confirmed rune flag survives alongside absent member legacy data")
