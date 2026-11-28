extends RefCounted
## Death is not a presentation eligibility rule. This only yields the view;
## it never changes health, death status, inventory or world progression.
static func dead_ready(p: Node, owner: Node = null) -> bool:
	if p == null or not p._dead or p.get_tree().paused: return false
	var session = p.get_node_or_null("/root/MPSession")
	if session == null or not session.is_online(): return false
	return not p.hud.esc_menu.visible and (not p.in_focus() or (owner != null and p.get_meta("coop_presentation_owner",false) == owner)) and not p.in_inspection() and not p._is_inventory_open() and (not p.is_reading_messages() or session._is_downed_message(p.hud)) and p.inventory_control.grabbed_item_data == null

static func active(p: Node) -> bool:
	if p == null or not p.has_meta("coop_presentation_owner"): return false
	var owner = p.get_meta("coop_presentation_owner")
	return is_instance_valid(owner) and owner.is_inside_tree()

static func begin(p: Node, owner: Node) -> void:
	if p == null: return
	if active(p) and p.get_meta("coop_presentation_owner") == owner:
		adjust_dead(p); return
	p.set_meta("coop_presentation_camera",p.cam.transform)
	p.set_meta("coop_presentation_owner", owner)
	p.set_meta("coop_presentation_death_adjusted", false)
	adjust_dead(p)

static func adjust_dead(p: Node) -> void:
	if not p._dead: return
	if p.get_meta("coop_presentation_death_adjusted", false): return
	p.set_meta("coop_presentation_death_adjusted", true)
	var session = p.get_node("/root/MPSession")
	if session._is_downed_message(p.hud): p.hud.end_multiple_messages()
	p.animation.stop()
	p.eye.position = Vector3(0,p.STANDING_EYE_HEIGHT,0)
	p.eye.rotation = Vector3(0,p.eye.rotation.y,0)
	p.cam.rotation = Vector3.ZERO
	p.screen_shake_layer.rotation_degrees = p._screen_shake_start_rotation
	p.cam.attributes.dof_blur_amount = 0.0
	p.cam.make_current()
	p.hud.screen_die.hide()

static func end(p: Node, owner: Node) -> void:
	if p != null and p.get_meta("coop_presentation_owner",false) == owner:
		if p._dead and p.get_meta("coop_presentation_camera") is Transform3D:
			p.cam.transform = p.get_meta("coop_presentation_camera")
		p.remove_meta("coop_presentation_owner")
		p.remove_meta("coop_presentation_camera")

static func peer_dead(session: Node, peer: int) -> bool:
	var actor = Util.Player() if peer == session.multiplayer.get_unique_id() else session.get_remote_players().get(peer)
	return is_instance_valid(actor) and (bool(actor._dead) if peer == session.multiplayer.get_unique_id() else actor.is_dead())

static func living_actor(session: Node, peer: int) -> bool:
	var actor = Util.Player() if peer == session.multiplayer.get_unique_id() else session.get_remote_players().get(peer)
	return is_instance_valid(actor) and not peer_dead(session,peer)
