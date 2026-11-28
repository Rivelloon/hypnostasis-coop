


extends "res://scripts/vgui/saving/save_slot.gd"

const CoopUI = preload("res://scripts/coop/ui_input_guard.gd")

var _waiting: = false

func save_data():
	var s: = get_tree().get_first_node_in_group("mp_session") if is_inside_tree() else null
	var saves: Node = s.get_node_or_null("MPSaves") if s else null
	if saves == null:
		super ()
		return
	if Util.Player()._dead:
		Util.simple_message(CoopUI.text("倒地时无法存档，请等待队友救援。", "Cannot save while you are down. Wait for rescue."))
		return
	if _waiting:
		return
	_waiting = true
	saves.save(save_slot, func(header: String, error: String):
		if not is_instance_valid(self):
			return
		_waiting = false
		if header == "":
			Util.simple_message(save_error_message(error))
			return
		set_text(header)
		save_menu._on_button_pressed()
		Util.simple_message(tr("Game progress saved."))
	, saves.altar_source_path())

static func save_error_message(error: String) -> String:
	var zh := {
		"altar_unavailable":"请由存活队员靠近有效的铜绿法阵存档；成功后倒地和死亡队员都会半血归队。",
		"revival_restore":"队伍存档已保存，但复活同步未完成。请由房主按 F10 重试整队恢复。",
		"member_absent":"有本战役队员缺席，暂不能覆盖完整队伍存档。请等原队员重连并由房主整队回档；未保存的新队员退出后，可先回读其加入前的检查点。",
		"down":"有队员倒地或死亡。请及时救援，或由存活队友在铜绿法阵成功存档，使其半血归队。", "arriving":"队友正在加载，请等全员到达后再存档。",
		"unsupported_scene":"此区域原版暂不支持存档。请返回完整区域后再保存；上一份队伍存档未改动。",
		"busy":"正在保存或读取队伍存档，请稍候。", "inventory_busy":"物品交互尚未结束，请完成交付或交易后再存档。",
		"equipment_pending":"装备发放尚未完成，请等待领取结果后再存档。", "unidentified_player":"队友身份尚未确认，请等待连接完成。",
		"disconnected":"保存期间有队友掉线，本次保存取消，上一份有效队伍档保留。",
		"timeout":"队友响应超时，本次保存取消，请确认大家仍在线后重试。"
	}
	var en := {"altar_unavailable":"A survivor must save near a valid Verdigris circle. Successful saves revive downed and dead teammates at half health.", "revival_restore":"Checkpoint saved, but revival restore is incomplete. Host: F10 to retry party recovery.", "member_absent":"A campaign member is absent. Keep the complete checkpoint: reconnect and restore the party, or restore a checkpoint from before an unsaved newcomer joined.", "down":"Rescue downed teammates, or have a survivor successfully save at a Verdigris circle to revive downed and dead teammates at half health.", "arriving":"Wait for all teammates to finish loading.", "unsupported_scene":"This original area does not support saves. Return to a supported area; the previous party checkpoint is unchanged.", "busy":"A party save or load is in progress.", "inventory_busy":"Finish the current item interaction before saving.", "equipment_pending":"Wait for equipment delivery to finish.", "unidentified_player":"Wait for teammate identities to be confirmed.", "disconnected":"A teammate disconnected. This save was cancelled; the previous valid checkpoint is retained.", "timeout":"A teammate timed out. Check everyone is online and retry."}
	return str((zh if CoopUI.chinese() else en).get(error, CoopUI.text("本次保存未完成，请确认队伍状态后重试。", "Saving did not complete. Check the party state and retry.")))
