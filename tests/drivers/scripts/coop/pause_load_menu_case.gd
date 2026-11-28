extends "res://scripts/coop/full_campaign_material_fixture.gd"
## PRIVATE: actual paused player HUD, fresh two-player save, mouse callbacks,
## and full host/client restore. Declared map/health fixture, no real saves.
var ui_rows: Dictionary = {}

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	started = Time.get_ticks_msec()
	if not "--pause-load-menu-test" in OS.get_cmdline_user_args():
		set_process(false); return
	case_name = "pause_load_menu"
	TranslationServer.set_locale("zh_CN")

func button() -> Node:
	return Util.Player().hud.esc_menu.get_node("MarginContainer/VBoxContainer/Label2")

func settled() -> bool:
	return ready(DARK) and not saves().saving() and not saves().loading() and not saves()._inventory_busy() and session().get_node("SharedItems").ready_for_checkpoint()

func click(control: Node) -> void:
	var input := InputEventMouseButton.new()
	input.pressed = true
	input.button_index = MOUSE_BUTTON_LEFT
	control._gui_input(input)

@rpc("authority", "call_local", "reliable")
func operate(action: String) -> void:
	match action:
		"baseline": Util.Player().set_health(61 if multiplayer.is_server() else 73)
		"change": Util.Player().set_health(32 if multiplayer.is_server() else 43)
		"open":
			Util.Player().hud.esc_menu.show()
			get_tree().paused = true
			Cursor.set_mode(Cursor.MODE_VISIBLE)
		"close":
			Util.Player().hud.esc_menu.hide()
			get_tree().paused = false
			Cursor.set_mode(Cursor.MODE_CAPTURED)

@rpc("authority", "call_local", "reliable")
func inspect_ui() -> void:
	button()._on_visibility_changed()
	var single := false
	for slot in G.NUM_SAVE_SLOTS:
		if FileAccess.file_exists("user://inventory%d.save" % slot): single = true
	var data := {"available":button().has_save_, "tooltip":button().tooltip_text, "single_save":single, "health":Util.Player().get_health(), "paused":get_tree().paused}
	if multiplayer.is_server(): ui_rows[1] = data
	else: report_ui.rpc_id(1, data)

@rpc("any_peer", "call_remote", "reliable")
func report_ui(data: Dictionary) -> void:
	if multiplayer.is_server() and multiplayer.get_remote_sender_id() in roster:
		ui_rows[multiplayer.get_remote_sender_id()] = data

func gather_ui(label: String) -> bool:
	ui_rows.clear(); inspect_ui.rpc()
	var ok = await until(func(): return ui_rows.size() == players, 6)
	print("PAUSE_LOAD_UI ", label, " ", JSON.stringify(ui_rows))
	return check(ok, "both UI reports " + label)

func run() -> void:
	roster = [1]
	for peer in multiplayer.get_peers(): roster.append(peer)
	if not check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL), "fresh tutorial party"): finish(false); return
	if not check(await until(func(): return ready(TUTORIAL), 70), "initial checkpoint complete"): finish(false); return
	_fixture_entry.rpc(DARK)
	if not check(await until(settled, 60), "declared dark-room fixture ready"): finish(false); return
	operate.rpc("open"); await delay(.2)
	if not await gather_ui("before_manual_save"): finish(false); return
	check(not ui_rows[1].available and not ui_rows[1].single_save, "no manual co-op or single-player slot: host load disabled")
	operate.rpc("close"); operate.rpc("baseline"); await delay(.3)
	var reply: Array = []
	saves().save(1, func(header, error): reply.assign([header, error]))
	if not check(await until(func(): return not reply.is_empty(), 15) and str(reply[0]) != "" and str(reply[1]) == "", "real full-party save committed"): finish(false); return
	operate.rpc("change"); operate.rpc("open"); await delay(.3)
	if not await gather_ui("after_manual_save"): finish(false); return
	check(ui_rows[1].available and not ui_rows[1].single_save, "host enabled by co-op save without any single-player slot")
	for peer in roster:
		if peer != 1: check(not ui_rows[peer].available and str(ui_rows[peer].tooltip).contains("房主"), "guest keeps host-only load explanation")
	var before = Util.World().get_instance_id()
	click(button())
	var screen = button().load_screen
	if not check(screen.visible, "mouse click opens actual pause load screen"): finish(false); return
	var slot = screen.load_buttons[1]
	check(not slot.is_empty, "co-op saved slot shown in real list")
	click(slot)
	check(slot.load_override_menu.visible, "selecting slot opens confirmation")
	click(slot.load_override_menu.yes_button)
	if not check(await until(func(): return Util.World() != null and Util.World().get_instance_id() != before and settled(), 70), "pause-menu confirmation completes whole-party restore"): finish(false); return
	if await gather_ui("after_restore"):
		check(int(ui_rows[1].health) == 61 and not ui_rows[1].paused, "host state restored and unpaused")
		for peer in roster:
			if peer != 1: check(int(ui_rows[peer].health) == 73 and not ui_rows[peer].paused, "guest state restored and unpaused")
	finish(not failed)
