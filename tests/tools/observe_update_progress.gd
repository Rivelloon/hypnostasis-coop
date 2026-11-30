extends SceneTree

func _initialize() -> void:
	observe.call_deferred()

func observe() -> void:
	var updater = root.get_node("SteamAutoUpdate")
	var downloaded := false
	var verified := false
	while updater.waiting:
		await process_frame
		if not is_instance_valid(updater._progress):
			continue
		if not downloaded and updater._progress.show_percentage and updater._progress.value == 37:
			downloaded = true
			FileAccess.open(updater._ack + ".observed", FileAccess.WRITE).close()
		if downloaded and not verified and updater._progress.indeterminate and not updater._progress.show_percentage:
			verified = true
			FileAccess.open(updater._ack + ".verified", FileAccess.WRITE).close()
	var lobby = load("res://scripts/mp/ui/lobby_panel.gd").new()
	root.add_child(lobby)
	var version := OS.get_environment("COOP_EXPECTED_TAG").trim_prefix("coop-")
	for label in lobby.find_children("*", "Label", true, false):
		if label.text.ends_with(" · " + version) and downloaded and verified:
			print("PASS download percent, verification stage and installed lobby version")
			quit(0)
			return
	quit(1)
