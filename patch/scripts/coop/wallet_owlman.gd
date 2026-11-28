extends "res://scripts/npc/owlman.gd"

func emit(s: String) -> void:
	var session=get_node_or_null("/root/MPSession")
	if session==null or not session.is_online(): super(s); return
	if s == "effigy_reward":
		var wallet := get_node_or_null("/root/MPSession/PurchaseCoordinator")
		if wallet != null and not _pending_effigy.is_empty():
			wallet.request_action(self, "effigy", _pending_effigy)
			_pending_effigy = ""
		return
	super(s)
