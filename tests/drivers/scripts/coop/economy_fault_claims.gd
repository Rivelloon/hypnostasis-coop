extends "res://scripts/coop/campaign_items.gd"
## PRIVATE application-ACK loss; real item insertion and timeout remain intact.
var drop_delivery := false
func _delivered(peer: int,packet: Dictionary,ok: bool) -> void:
	if drop_delivery: return
	super(peer,packet,ok)
