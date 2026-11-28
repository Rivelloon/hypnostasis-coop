extends TriggerInteract

var peer_id: int = 0

func _ready() -> void:
	_disabled = false

func interact() -> void:
	var session: Node = get_tree().get_first_node_in_group("mp_session")
	if session == null:
		return
	if session.get_node("PartyLife").is_dead(peer_id):
		session.get_node("ItemGifts").search_corpse(peer_id)
		return
	var rescue: Node = session.get_node_or_null("RescueCoordinator")
	if rescue != null:
		rescue.request(peer_id)
