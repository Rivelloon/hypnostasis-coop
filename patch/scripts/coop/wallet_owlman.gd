extends "res://scripts/npc/owlman.gd"

func emit(s: String) -> void:
	if s == "effigy_reward":
		var wallet := get_node_or_null("/root/MPSession/PurchaseCoordinator")
		if wallet != null and not _pending_effigy.is_empty():
			wallet.request_action(self, "effigy", _pending_effigy)
			_pending_effigy = ""
		return
	super(s)
