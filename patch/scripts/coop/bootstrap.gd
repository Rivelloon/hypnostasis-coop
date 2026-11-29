extends Node

const SessionScript = preload("res://scripts/mp/session/mp_session.gd")
const INTRO = "res://scenes/transition/transition1.tscn"
var session: Node
var _menu: Node
var _auto_started := false
var _ready_since := 0.0
var _modules_added := false
var _need_initial_checkpoint := false
var _checkpoint_inflight := false
var _checkpoint_retry := 0.0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if DisplayServer.get_name() == "headless":
		Util.shader_warmup_enabled = false
	print("COOP_BOOT: original campaign mod, user_data=", OS.get_user_data_dir())
	_start_session.call_deferred()

func _start_session() -> void:
	var updater=get_node_or_null("/root/SteamAutoUpdate")
	if updater!=null and updater.waiting: await updater.finished
	session = SessionScript.get_session(get_tree())
	load("res://scripts/coop/narrative_journal.gd").install(get_tree())

func _process(delta: float) -> void:
	var updater=get_node_or_null("/root/SteamAutoUpdate")
	if updater!=null and updater.waiting: return
	var scene = get_tree().current_scene
	if scene != _menu and Util.is_in_main_menu():
		_menu = scene
		_add_menu_button.call_deferred(scene)
	if not is_instance_valid(session) or session.is_queued_for_deletion():
		if Util.is_in_main_menu():
			session = SessionScript.get_session(get_tree())
			_modules_added = false
			_ready_since = 0.0
			_need_initial_checkpoint = false
		return
	if not session.is_node_ready():
		return
	if not _modules_added:
		_modules_added = true
		for spec in [["TutorialPresenter", "tutorial_presenter"], ["SceneBarrier", "scene_barrier"], ["TravelCoordinator", "travel_coordinator"], ["PartyLife", "party_life"], ["RescueCoordinator", "rescue_coordinator"], ["RecoveryPanel", "recovery_panel"], ["SpectatorFeed", "spectator_feed"]]:
			var n: Node = load("res://scripts/coop/" + spec[1] + ".gd").new()
			n.name = spec[0]
			session.add_child(n)
		if "--coop-test-campaign" in OS.get_cmdline_user_args():
			var driver: Node = load("res://scripts/coop/campaign_test_driver.gd").new()
			driver.name = "CampaignTestDriver"
			session.add_child(driver)
	_try_initial_checkpoint(delta)
	var args = OS.get_cmdline_user_args()
	if "--coop-autostart" in args and not _auto_started and session.is_online() and multiplayer.is_server():
		var expected := 1
		for arg in args:
			if arg.begins_with("--coop-clients="):
				expected = int(arg.get_slice("=", 1))
		if multiplayer.get_peers().size() >= expected:
			_ready_since += delta
			if _ready_since > 2.0:
				_auto_started = true
				var entry := INTRO
				for arg in args:
					if arg.begins_with("--coop-test-scene="):
						entry = arg.get_slice("=", 1)
				start_campaign(entry)

func _add_menu_button(scene: Node) -> void:
	if not is_instance_valid(scene):
		return
	var container = scene.get_node_or_null("Control/MarginContainer/VBoxContainer")
	var control = scene.get_node_or_null("Control")
	if control != null:
		var ui_scale: float = clampf(float(FS.game_options.get("ui_scale", 1.0)), 0.5, 3.0)
		control.scale = Vector2.ONE * ui_scale
		control.size = get_viewport().get_visible_rect().size / ui_scale
		L10n.apply_ui_font(control)
	if container == null or container.has_node("CoopButton"):
		return
	var b := Button.new()
	b.name = "CoopButton"
	b.text = "合作战役 · 2–4 人" if TranslationServer.get_locale().begins_with("zh") else "Co-op campaign · 2–4 players"
	b.pressed.connect(func(): load("res://scripts/mp/ui/lobby_panel.gd").open(get_tree()))
	container.add_child(b)
	# Match the authored New Game control after this menu instance is localized.
	var reference := container.get_child(0) as Control
	if reference != null:
		b.add_theme_font_override("font", reference.get_theme_font("font"))
		b.add_theme_font_size_override("font_size", reference.get_theme_font_size("font_size"))
		b.flat = true
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	container.move_child(b, 1)

func start_campaign(entry: String = INTRO) -> bool:
	if not is_instance_valid(session) or not session.is_online() or not multiplayer.is_server():
		return false
	if not Util.is_in_main_menu():
		return false
	if session.get_node("CampaignAdmission").connection_pending():
		_auto_started = false
		_ready_since = 0.0
		Util.simple_message("有玩家正在完成连接，请稍后开始。" if TranslationServer.get_locale().begins_with("zh") else "A player is still connecting. Start once their connection is complete.")
		return false
	var seed_value := randi() & 2147483647
	_begin_campaign.rpc(entry, seed_value)
	return true

@rpc("authority", "call_local", "reliable")
func _begin_campaign(entry: String, seed_value: int) -> void:
	if not entry.begins_with("res://scenes/") or not ResourceLoader.exists(entry):
		push_error("Co-op campaign entry is unavailable")
		return
	FS.reset_game_state()
	var alchemy = get_node_or_null("/root/CoopAlchemyInstallation")
	if alchemy != null: alchemy.reset_campaign()
	var valves = get_node_or_null("/root/CoopValveTransactions")
	if valves != null: valves.reset_campaign()
	var water = get_node_or_null("/root/CoopWaterMachine")
	if water != null: water.reset_campaign()
	var boss_loot: Node = get_tree().root.get_node_or_null("CoopBossLoot")
	if boss_loot != null: boss_loot.reset_campaign()
	session.get_node("PartyLife").on_checkpoint_restored()
	session.get_node("SharedItems").reset_campaign()
	session.get_node("ItemGifts").reset_campaign()
	session.get_node("MPSaves").reset_campaign(str(session.get_node("SharedItems").serialize_ledger().get("campaign_id", "")))
	var altar_transactions = get_node_or_null("/root/CoopDarkAltar")
	if altar_transactions != null:
		altar_transactions.reset_campaign()
	for consumption_service_name in ["CoopRopeWell1", "CoopRopeWell2", "CoopOfferingSlot1", "CoopOfferingSlot2", "CoopOfferingSlot3", "CoopAcolyteRedElixir", "CoopAfflictedElixir"]:
		var consumption_service = get_tree().root.get_node_or_null(consumption_service_name)
		if consumption_service != null: consumption_service.reset_campaign()
	var quest = get_node_or_null("/root/CoopQuestConsumption")
	if quest != null:
		quest.reset_campaign()
	var room_sequence = get_node_or_null("/root/CoopRoomSequence")
	if room_sequence != null:
		room_sequence.reset_campaign()
	var abyss_truth = get_node_or_null("/root/CoopAbyssTruth")
	if abyss_truth != null:
		abyss_truth.reset_campaign()
	var ending_sequence = get_node_or_null("/root/CoopEndingSequence")
	if ending_sequence != null:
		ending_sequence.reset_campaign()
	var judgement_sequence = get_node_or_null("/root/CoopJudgementSequence")
	if judgement_sequence != null:
		judgement_sequence.reset_campaign()
	session.get_node("MPSaves").last_slot = -1
	get_tree().root.get_node("CoopNarrativeJournal").reset_campaign(str(seed_value))
	_need_initial_checkpoint = true
	_checkpoint_inflight = false
	_checkpoint_retry = 2.0
	Util.set_difficulty(G.Difficulty.NORMAL)
	Util.LoadSeed(seed_value)
	session._coop_leaving_menu = true
	session.host_seed = seed_value
	session._host_seed_heard = true
	var panel = get_tree().root.get_node_or_null("MPLobbyPanel")
	if panel:
		panel.queue_free()
	print("COOP_CAMPAIGN_BEGIN: ", entry)
	Util.change_to_scene(entry)

func _try_initial_checkpoint(delta: float) -> void:
	if not _need_initial_checkpoint or _checkpoint_inflight or not session.is_online() or not multiplayer.is_server():
		return
	var world = Util.World()
	if world == null or world.scene_file_path != "res://scenes/transition/tutorial.tscn" or get_tree().paused:
		return
	var saves = session.get_node("MPSaves")
	if saves.saving() or saves.loading() or session.is_travel_busy():
		return
	_checkpoint_retry -= delta
	if _checkpoint_retry > 0.0:
		return
	_checkpoint_inflight = true
	saves.ensure_initial_checkpoint(func(_header, error):
		_checkpoint_inflight = false
		_need_initial_checkpoint = not str(error).is_empty()
		_checkpoint_retry = 3.0
		print("COOP_INITIAL_CHECKPOINT: ", "saved" if str(error).is_empty() else error)
	)
