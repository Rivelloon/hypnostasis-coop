extends TriggerInteract

var peer_id: int = 0

func _ready() -> void:
	_disabled = false

func interact() -> void:
	var session: Node = get_tree().get_first_node_in_group("mp_session")
	if session == null:
		return
	var rescue: Node = session.get_node_or_null("RescueCoordinator")
	if rescue != null:
		rescue.request(peer_id)
