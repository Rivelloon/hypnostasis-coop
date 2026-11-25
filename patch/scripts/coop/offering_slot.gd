extends Node3D
## A stable transaction source at the actual authored interaction, not altar origin.
var altar: Node
var slot := -1

func coop_state() -> Dictionary:
	return {"placed": int(altar._placed[slot]), "receipts": altar._receipts[slot].duplicate(true), "sequence": altar._sequence}

func coop_apply_state(data: Dictionary) -> void:
	altar.apply_slot_snapshot(slot, data)
