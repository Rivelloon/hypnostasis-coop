extends SceneTree

const SteamScript = preload("res://scripts/steamworks.gd")

class FakeSteam extends RefCounted:
	var earned := {}
	var sets: Array[String] = []
	var stores := 0
	var accepts := true
	func getAchievement(id: String) -> Dictionary:
		return {"ret": true, "achieved": earned.has(id)}
	func setAchievement(id: String) -> bool:
		sets.append(id)
		if accepts: earned[id] = true
		return accepts
	func storeStats() -> bool:
		stores += 1
		return true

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
	service._steam = null
	check(not service.unlock_achievement(SteamScript.ACH.AETHER), "Steam unavailable returns safely")
	service.free()
	var production = root.get_node_or_null("Steamworks")
	if production != null: check(not production.achievements_enabled, "live headless Steam service remains protected")
	print("STEAM_ACHIEVEMENTS_TEST: ", JSON.stringify({"pass": failures.is_empty(), "checks": checks, "failures": failures, "real_steam_writes": false}))
	quit(0 if failures.is_empty() else 1)
