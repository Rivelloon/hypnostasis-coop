extends Node
class_name SteamWorks


const ACH = {

	"UNSETTLING_SEED": "NEW_ACHIEVEMENT_1_0", 
	"RECORD_DISC": "NEW_ACHIEVEMENT_1_1", 
	"LILAC_HAIRPIN": "NEW_ACHIEVEMENT_1_2", 
	"LIMBS_EFFIGY": "NEW_ACHIEVEMENT_1_3", 
	"TOY_EFFIGY": "NEW_ACHIEVEMENT_1_4", 
	"EMBRYO_EFFIGY": "NEW_ACHIEVEMENT_1_5", 
	"HELIX_KEY": "NEW_ACHIEVEMENT_1_6", 

	"CLOSURE": "NEW_ACHIEVEMENT_1_7", 
	"GOLDEN_SUN": "NEW_ACHIEVEMENT_1_8", 

	"LAPTOP_CHARGER": "NEW_ACHIEVEMENT_1_22", 
	"GREEN_ELIXIR": "NEW_ACHIEVEMENT_1_23", 
	"RED_ELIXIR": "NEW_ACHIEVEMENT_1_24", 

	"TERMINUS": "NEW_ACHIEVEMENT_1_25", 
	"CONFINEMENT": "NEW_ACHIEVEMENT_1_26", 
	"REUNION": "NEW_ACHIEVEMENT_1_27", 

	"APARTMENTS": "NEW_ACHIEVEMENT_1_28", 
	"GARDEN": "NEW_ACHIEVEMENT_1_29", 
	"UNDERGROUND_PARKING": "NEW_ACHIEVEMENT_1_30", 
	"CAVE": "NEW_ACHIEVEMENT_1_31", 
	"SEWER": "NEW_ACHIEVEMENT_2_0", 
	"SULFUR_PIT": "NEW_ACHIEVEMENT_2_1", 
	"COMMUNITY_CENTER": "NEW_ACHIEVEMENT_2_2", 
	"SLAUGHTERHOUSE": "NEW_ACHIEVEMENT_2_3", 
	"OWL": "NEW_ACHIEVEMENT_2_4", 
	"DARK_ROOM": "NEW_ACHIEVEMENT_2_5", 
	"ABYSS": "NEW_ACHIEVEMENT_2_6", 
	"HIGHWAY": "NEW_ACHIEVEMENT_2_7", 

	"DISTANT_DREAM": "NEW_ACHIEVEMENT_2_8", 
	"CHAOS_CLEAR": "NEW_ACHIEVEMENT_2_9", 
	"SKIBIDI": "NEW_ACHIEVEMENT_2_10", 
	"VERDIGRIS": "NEW_ACHIEVEMENT_2_11", 
	"AETHER": "NEW_ACHIEVEMENT_2_12", 
	"SULFUR": "NEW_ACHIEVEMENT_2_13", 
	"SALT": "NEW_ACHIEVEMENT_2_14", 
	"LUNA": "NEW_ACHIEVEMENT_2_15", 
	"SIN": "NEW_ACHIEVEMENT_2_16", 
	"SALVATION": "NEW_ACHIEVEMENT_2_17", 

	"AKASHIC_CLOCK": "NEW_ACHIEVEMENT_2_18", 
	"GEHENNA": "NEW_ACHIEVEMENT_2_19", 

	"AETHER_II": "NEW_ACHIEVEMENT_2_20", 
	"SALT_II": "NEW_ACHIEVEMENT_2_21", 
	"SULFUR_II": "NEW_ACHIEVEMENT_2_22", 
	"LUNA_II": "NEW_ACHIEVEMENT_2_23", 
	"SHOOTING_RANGE": "NEW_ACHIEVEMENT_2_24", 
	"VENUE": "NEW_ACHIEVEMENT_2_25", 
}


const APP_ID: = 3611760

var _steam: Object = null
var _stats_ready: bool = false
var _stats_unstored := false

var achievements_enabled: bool = true

# Normal play retains the original achievement triggers on this Steam account.
# Automated runs must never turn injected test progress into real achievements.
static func achievement_writes_allowed(display_name: String, args: PackedStringArray) -> bool:
	return display_name != "headless" and not "--coop-disable-achievements" in args and not "--coop-test-campaign" in args

func _init() -> void :
	achievements_enabled = achievement_writes_allowed(DisplayServer.get_name(), OS.get_cmdline_user_args())
	print("Steamworks: _init — has Steam singleton: %s" % Engine.has_singleton("Steam"))
	if Engine.has_singleton("Steam"):
		OS.set_environment("SteamAppId", str(APP_ID))
		OS.set_environment("SteamGameId", str(APP_ID))
		print("Steamworks: set SteamAppId/SteamGameId to %d" % APP_ID)

func _ready() -> void :
	if not Engine.has_singleton("Steam"):
		if not OS.has_feature("editor"):
			_alert_steam_required("")
			get_tree().quit()
		return

	print("Steamworks: env SteamAppId=%s SteamGameId=%s" % [
		OS.get_environment("SteamAppId"), 
		OS.get_environment("SteamGameId")
	])

	print("Steamworks: OS=%s PID=%d cmdline=%s" % [
		OS.get_name(), 
		OS.get_process_id(), 
		str(OS.get_cmdline_args())
	])
	print("Steamworks: SteamEnvOverride=%s" % OS.get_environment("SteamEnvOverride"))
	print("Steamworks: SteamClientLaunch=%s" % OS.get_environment("SteamClientLaunch"))

	_steam = Engine.get_singleton("Steam")
	print("Steamworks: singleton class = %s" % _steam.get_class())

	var needs_restart: bool = _steam.restartAppIfNecessary(APP_ID)
	print("Steamworks: restartAppIfNecessary = %s" % needs_restart)
	if needs_restart:
		print("Steamworks: relaunching via Steam...")
		get_tree().quit()
		return

	print("Steamworks: calling steamInitEx...")
	var result: Dictionary = _steam.steamInitEx(APP_ID, true)
	print("Steamworks: steamInitEx raw result: %s" % str(result))
	var status: int = result.get("status", -1)
	var verbal: String = result.get("verbal", "unknown")
	if status == 0:
		_stats_ready = true
		print("Steamworks: initialized. AppID %d, user: %s" % [
			_steam.getAppID(), 
			_steam.getPersonaName()
		])
	else:
		push_warning("Steamworks: steamInitEx failed. Status %d: %s" % [status, verbal])
		_steam = null
		if not OS.has_feature("editor"):
			_alert_steam_required("(status %d): %s" % [status, verbal])
			get_tree().quit()



func _alert_steam_required(detail: String) -> void :
	var locale: = OS.get_locale()
	var lang: = "en"
	if OS.get_locale_language() == "zh":
		lang = "zh_TW" if (locale.contains("TW") or locale.contains("HK") or locale.contains("MO") or locale.contains("Hant")) else "zh_CN"

	var header: String
	var steps: String
	var title: String
	match lang:
		"zh_CN":
			title = "需要 Steam"
			header = "Steam 初始化失败 %s" % detail if detail else "本游戏需要 Steam 才能运行。"
			steps = "请尝试：\n1. 从 Steam 库中启动游戏。\n2. 更新 Steam（Steam > 检查 Steam 客户端更新），或重新下载并安装 Steam。"
		"zh_TW":
			title = "需要 Steam"
			header = "Steam 初始化失敗 %s" % detail if detail else "本遊戲需要 Steam 才能執行。"
			steps = "請嘗試：\n1. 從 Steam 收藏庫啟動遊戲。\n2. 更新 Steam（Steam > 檢查 Steam 用戶端更新），或重新下載並安裝 Steam。"
		_:
			title = "Steam Required"
			header = "Steam init failed %s" % detail if detail else "Steam is required to play this game."
			steps = "Please try:\n1. Launch the game from your Steam library.\n2. Update Steam (Steam > Check for Steam Client Updates), or re-download and reinstall Steam."
	OS.alert(header + "\n\n" + steps, title)

func _process(_delta: float) -> void :
	if _steam != null:
		_steam.run_callbacks()



func is_steam_enabled() -> bool:
	return _steam != null and _stats_ready



func unlock_achievement(api_name: String) -> bool:
	if not achievements_enabled:
		return false
	if _steam == null:
		return false
	var result: Dictionary = _steam.getAchievement(api_name)
	if not result.get("ret", false) or not result.get("achieved", false):
		if not _steam.setAchievement(api_name): return false
		_stats_unstored = true
	if _stats_unstored:
		_stats_unstored = not _steam.storeStats()
	return not _stats_unstored


func is_achievement_unlocked(api_name: String) -> bool:
	if not is_steam_enabled():
		return false
	var result: Dictionary = _steam.getAchievement(api_name)
	return result.get("ret", false) and result.get("achieved", false)





func clear_achievement(api_name: String) -> void :
	if not is_steam_enabled():
		return
	_steam.clearAchievement(api_name)
	_steam.storeStats()





func get_locale() -> String:
	if _steam == null:
		return "en"
	var lang: String = _steam.getCurrentGameLanguage()
	return _STEAM_TO_LOCALE.get(lang, "en")

const _STEAM_TO_LOCALE: Dictionary = {
	"english": "en", 
	"french": "fr", 
	"german": "de", 
	"spanish": "es", 
	"latam": "es_419", 
	"portuguese": "pt", 
	"brazilian": "pt_BR", 
	"russian": "ru", 
	"japanese": "ja", 
	"korean": "ko", 
	"schinese": "zh_CN", 
	"tchinese": "zh_TW", 
	"italian": "it", 
	"dutch": "nl", 
	"polish": "pl", 
	"turkish": "tr", 
	"czech": "cs", 
	"hungarian": "hu", 
	"romanian": "ro", 
	"thai": "th", 
	"arabic": "ar", 
	"vietnamese": "vi", 
	"ukrainian": "uk", 
	"greek": "el", 
	"danish": "da", 
	"finnish": "fi", 
	"norwegian": "no", 
	"swedish": "sv", 
	"bulgarian": "bg", 
}





func get_watermark_id() -> String:
	if _steam == null:
		return ""
	var persona: String = _steam.getPersonaName()
	var steam_id: int = _steam.getSteamID()

	var id_suffix: String = str(steam_id).right(6)
	return "%s·%s" % [persona, id_suffix]
