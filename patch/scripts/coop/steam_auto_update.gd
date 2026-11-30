extends Node
## Installed Steam entry only. Tests/development packs never contact releases.
signal finished
var waiting := false
var _was_paused := false
var _restarting := false
var _elapsed := 0.0
var _token := ""
var _reply := ""
var _ack := ""
var _worker_pid := -1
var _overlay: CanvasLayer
var _label: Label
var _progress: ProgressBar

func _json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path): return {}
	var value = JSON.parse_string(FileAccess.get_file_as_string(path))
	return value if value is Dictionary else {}

func _restore_invite(text: String) -> void:
	var lobby := text.trim_prefix("--lobby=")
	var invites := get_node_or_null("/root/MPInvites")
	if is_instance_valid(invites) and lobby.is_valid_int() and int(lobby) > 0:
		invites.set("_launch_lobby", int(lobby))

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)
	var args := OS.get_cmdline_args() + OS.get_cmdline_user_args()
	var fixture := "--coop-auto-update-test" in args
	if OS.get_name() != "Windows" or (DisplayServer.get_name() == "headless" and not fixture): return
	if not fixture and ("--main-pack" in args or "--path" in args): return
	var game := OS.get_executable_path()
	var folder := game.get_base_dir()
	var marker := _json(folder.path_join(".hypnostasis-coop-steam.json"))
	if str(marker.get("game", "")).replace("\\", "/").to_lower() != game.replace("\\", "/").to_lower(): return
	var digest := str(marker.get("updater_sha256", ""))
	if digest.length() != 64 or not digest.is_valid_hex_number(): return
	var worker_name := ".hypnostasis-coop-updater-" + digest + ".exe"
	if marker.get("updater_file", "") != worker_name: return
	var worker := folder.path_join(worker_name)
	if FileAccess.get_sha256(worker) != digest: return
	var cache := OS.get_environment("TEMP").path_join("HypnostasisCoopUpdater")
	if DirAccess.make_dir_recursive_absolute(cache) != OK: return
	var skip := cache.path_join(game.to_lower().sha256_text() + "-skip.json")
	var bypass := _json(skip)
	if not bypass.is_empty():
		DirAccess.remove_absolute(skip)
		if str(bypass.get("game", "")).replace("\\", "/").to_lower() == game.replace("\\", "/").to_lower() and float(bypass.get("expires", 0)) > Time.get_unix_time_from_system():
			_restore_invite.call_deferred(str(bypass.get("lobby", "")))
			return
	_token = Crypto.new().generate_random_bytes(16).hex_encode()
	var job := cache.path_join(_token)
	if DirAccess.make_dir_recursive_absolute(job) != OK: return
	var helper := job.path_join("SteamLauncher.exe")
	if DirAccess.copy_absolute(worker, helper) != OK: return
	_reply = job.path_join("reply.json")
	_ack = job.path_join("ack.json")
	var command := PackedStringArray(["--game-start", game, "--pid", str(OS.get_process_id()), "--reply", _reply, "--ack", _ack, "--skip", skip, "--token", _token])
	var invite_args := args.duplicate()
	if Steamworks._steam != null:
		invite_args.append_array(str(Steamworks._steam.getLaunchCommandLine()).split(" ", false))
	var invite_index := invite_args.find("+connect_lobby")
	if invite_index >= 0 and invite_index + 1 < invite_args.size() and str(invite_args[invite_index + 1]).is_valid_int():
		command.append("--lobby=" + str(invite_args[invite_index + 1]))
	if fixture: command.append("--no-steam-restart")
	_worker_pid = OS.create_process(helper, command, false)
	if _worker_pid < 0: return
	waiting = true
	_was_paused = get_tree().paused
	get_tree().paused = true
	_show_overlay.call_deferred()
	set_process(true)
	print("COOP_AUTO_UPDATE checking")

func _show_overlay() -> void:
	if not waiting: return
	_overlay = CanvasLayer.new()
	_overlay.layer = 1000
	add_child(_overlay)
	var background := ColorRect.new()
	background.color = Color(0.025, 0.025, 0.025, 0.82)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.add_child(background)
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	box.offset_left = -280; box.offset_right = 280
	box.offset_top = -45; box.offset_bottom = 90
	background.add_child(box)
	_label = Label.new()
	_label.text = "正在检查联机 Mod 更新…"
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_label)
	_progress = ProgressBar.new()
	_progress.indeterminate = true
	_progress.show_percentage = false
	_progress.custom_minimum_size.y = 18
	box.add_child(_progress)
	var offline := Button.new()
	offline.text = "跳过本次检查，直接启动"
	offline.pressed.connect(_cancel)
	box.add_child(offline)
	offline.grab_focus()

func _answer(status: String) -> bool:
	var file := FileAccess.open(_ack, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify({"token": _token, "status": status}))
		var saved := file.get_error() == OK
		file.close()
		return saved
	return false

func _cancel() -> void:
	_answer("cancel")
	_release()

func _release() -> void:
	if not waiting: return
	waiting = false
	get_tree().paused = _was_paused
	if is_instance_valid(_overlay): _overlay.queue_free()
	set_process(false)
	finished.emit()
	print("COOP_AUTO_UPDATE continue")

func _process(delta: float) -> void:
	_elapsed += delta
	var reply := _json(_reply)
	if reply.get("token", "") == _token:
		match str(reply.get("status", "")):
			"continue":
				_release(); return
			"downloading":
				if is_instance_valid(_progress):
					var percent := int(reply.get("percent", -1))
					_progress.indeterminate = percent < 0
					_progress.show_percentage = percent >= 0
					_progress.value = clampi(percent, 0, 100)
					_label.text = "正在下载联机更新…"
			"verifying":
				if is_instance_valid(_progress):
					_progress.indeterminate = true
					_progress.show_percentage = false
					_label.text = "正在校验更新，完成后将自动重启游戏…"
			"ready":
				if not _answer("update"):
					_cancel(); return
				_restarting = true
				print("COOP_AUTO_UPDATE exit_for_update")
				get_tree().quit(0)
				set_process(false); return
	if _elapsed > 150.0 or not OS.is_process_running(_worker_pid):
		_cancel()

func _exit_tree() -> void:
	if waiting and not _restarting: _answer("cancel")
