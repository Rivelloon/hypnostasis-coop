extends Node
## Host-owned field death. Only a completed whole checkpoint clears final death.
const BLEEDOUT_SECONDS := 60.0
const ALTAR_RANGE := 3.5
const Placement = preload("res://scripts/coop/spawn_placement.gd")
const UI = preload("res://scripts/coop/ui_input_guard.gd")
var states: Dictionary = {}
var _identities: Dictionary = {}
var _sync_after := 0.0
var _online_before := false
var _travel_downed := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("CoopInventoryTransactions")

func session() -> Node: return get_parent()
func saves() -> Node: return session().get_node("MPSaves")
func pid(peer: int) -> String:
	var identity: String = saves().player_id_for_peer(peer)
	return identity if not identity.is_empty() else str(_identities.get(peer, ""))
func is_busy() -> bool: return false
func requires_checkpoint() -> bool: return false
func on_checkpoint_restored() -> void:
	_travel_downed = false
	states.clear()
	_identities.clear()
	_sync_after = 0.0

func player_for(peer: int) -> Node3D:
	if peer == multiplayer.get_unique_id(): return Util.Player()
	if peer not in session().peers_in_scene(): return null
	return session().get_remote_players().get(peer)

func is_dead(peer: int) -> bool:
	return str(states.get(pid(peer), {}).get("phase", "")) == "dead"

func can_rescue(peer: int) -> bool:
	var state: Dictionary = states.get(pid(peer), {})
	return state.get("phase", "") != "dead" and float(state.get("left", BLEEDOUT_SECONDS)) > 0.0

func any_dead() -> bool:
	for state in states.values():
		if state.phase == "dead": return true
	return false

func _settling_rescue(peer: int) -> bool:
	var rescue = session().get_node_or_null("RescueCoordinator")
	if rescue == null: return false
	for job in rescue._jobs.values():
		if int(job.target) == peer and job.state != "channel": return true
	return false

func _process(delta: float) -> void:
	if not session().is_online():
		if _online_before: on_checkpoint_restored()
		_online_before = false
		return
	_online_before = true
	if Util.World() == null or Util.World() != get_tree().current_scene or not Util.World().is_inside_tree() or not Util.World().is_node_ready() or Util.Player() == null or not Util.Player().is_inside_tree(): return
	if saves().loading() or saves().requires_checkpoint(): return
	restore_travel_death()
	if not multiplayer.is_server(): return
	var peers: Array = session().peers_in_scene().duplicate()
	peers.append(multiplayer.get_unique_id())
	var running: bool = not get_tree().paused and not saves().saving() and not session().is_travel_busy()
	var changed := false
	for peer in peers:
		var identity := pid(peer)
		var p = player_for(peer)
		if identity.is_empty() or p == null: continue
		if peer != multiplayer.get_unique_id() and not p._has_state: continue
		var down: bool = bool(p._dead) if peer == multiplayer.get_unique_id() else p.is_dead()
		if not down:
			if states.has(identity) and states[identity].phase == "down" and not session().is_travel_busy():
				states.erase(identity); changed = true
			continue
		if not states.has(identity):
			states[identity] = {"phase":"down", "left":BLEEDOUT_SECONDS}
			changed = true
		var state: Dictionary = states[identity]
		if state.phase == "down" and running:
			state.left = maxf(0.0, float(state.left) - delta)
			if state.left <= 0.0 and not _settling_rescue(peer):
				state.phase = "dead"
				changed = true
				print("COOP_FINAL_DEATH: ", peer)
	_sync_after -= delta
	if changed or _sync_after <= 0.0:
		_sync_after = 0.5
		var identities: Dictionary = {}
		for peer in peers: identities[peer] = pid(peer)
		_state.rpc(states, identities)
		_refresh_remotes()

@rpc("authority", "call_remote", "reliable")
func _state(value: Dictionary, identities: Dictionary) -> void:
	# A state sent before a completed load must not kill its newly restored player.
	if saves().loading(): return
	states = value.duplicate(true)
	_identities = identities.duplicate()
	_refresh_remotes()

func _refresh_remotes() -> void:
	for remote in session().get_remote_players().values():
		if is_instance_valid(remote):
			remote._refresh_label()
			remote._update_collision()

func capture_travel_death() -> void:
	var p = Util.Player()
	_travel_downed = is_instance_valid(p) and p._dead
	if is_instance_valid(p):
		var spectator = p.get_node_or_null("CoopSpectator")
		if spectator != null:
			spectator.release_view()
			spectator.queue_free()

func restore_travel_death() -> void:
	if saves().loading() or (not _travel_downed and not is_dead(multiplayer.get_unique_id())): return
	var p = Util.Player()
	if not is_instance_valid(p) or not p.is_inside_tree() or not p.is_node_ready() or Util.World() != get_tree().current_scene: return
	p.set_health(0)
	if not p._dead: p.die()
	# This flag transfers death to the newly created body once. Keeping it set
	# would kill that body again after a successful gauze rescue.
	_travel_downed = false

func status_text() -> String:
	var me := multiplayer.get_unique_id()
	if is_dead(me):
		return UI.text("你已死亡，纱布无法再救援。\n等待存活队友在铜绿法阵存档，以 50% 生命归队。", "You have died; gauze cannot revive you.\nA survivor can save at a Verdigris circle to bring you back at 50% health.")
	var state: Dictionary = states.get(pid(me), {})
	if state.get("phase", "") == "down":
		return UI.text("你已倒地，剩余 %d 秒可用纱布救援。\n也可由队友在铜绿法阵成功存档，以 50%% 生命归队。", "Downed: %d seconds left for gauze rescue.\nA survivor can also save at a Verdigris circle to revive you at 50%% health.") % ceili(float(state.left))
	if any_dead():
		return UI.text("有队员死亡。铜绿法阵成功存档后，倒地和死亡队友都会半血归队。", "A teammate has died. Successfully save at a Verdigris circle to revive downed and dead teammates at half health.")
	return UI.text("有队员倒地，60 秒内可用 1 份纱布救援，也可在铜绿法阵成功存档使其半血归队。", "A teammate is down. Use 1 gauze within 60 seconds, or successfully save at a Verdigris circle to revive them at half health.")

func altar_context(actor: int, path: String, origin: String = "") -> Dictionary:
	var world = Util.World()
	var p = player_for(actor)
	if world == null or p == null or path.is_empty() or path.length() > 2048: return {}
	var actor_down: bool = bool(p._dead) if actor == multiplayer.get_unique_id() else p.is_dead()
	if actor_down: return {}
	if path.begins_with("/") or ".." in path or ":" in path: return {}
	var circle = world.get_node_or_null(NodePath(path))
	if not circle is TransformationCircle or circle.is_queued_for_deletion() or not world.is_ancestor_of(circle): return {}
	if circle.drawn_symbol != TransformationCircle.Symbol.VERDIGRIS: return {}
	var anchor = circle
	if not origin.is_empty():
		if origin.begins_with("/") or ".." in origin or ":" in origin or origin.length() > 2048: return {}
		anchor = world.get_node_or_null(NodePath(origin))
		if not anchor is TransformationCircle or anchor.is_queued_for_deletion() or not world.is_ancestor_of(anchor): return {}
		if anchor.drawn_symbol != TransformationCircle.Symbol.SULFUR: return {}
	if p.global_position.distance_to(anchor.global_position) > ALTAR_RANGE: return {}
	var origins: Dictionary = {}
	var members: Array = session().peers_in_scene().duplicate()
	members.append(multiplayer.get_unique_id())
	var dead: Dictionary = {}
	for peer in members:
		var member = player_for(peer)
		if member == null: return {}
		var down: bool = bool(member._dead) if peer == multiplayer.get_unique_id() else member.is_dead()
		# Both the rescue window and final death are eligible; only a committed
		# party checkpoint grants revival, never opening the circle UI.
		origins[peer] = p.global_position if down else member.global_position
		if down: dead[peer] = pid(peer)
	if dead.is_empty(): return {"path":path, "actor":actor, "origin":origin, "revivals":{}}
	var positions := Placement.plan(Util.Player(), origins)
	var revivals: Dictionary = {}
	for peer in dead:
		if not positions.has(peer): return {}
		var parent = Util.Player().get_parent()
		var pos: Vector3 = parent.to_local(positions[peer]) if parent is Node3D else positions[peer]
		revivals[dead[peer]] = pos
	return {"path":path, "actor":actor, "origin":origin, "revivals":revivals}

func prepare_saved_revivals(players: Dictionary, context: Dictionary) -> bool:
	for identity in context.revivals:
		if not players.has(identity): return false
		var part: Dictionary = players[identity]
		var cap: float = float(part.get("max_health", 0.0))
		if not is_finite(cap) or cap <= 0.0 or cap > 10000.0: return false
		var pos: Vector3 = context.revivals[identity]
		preload("res://scripts/coop/player_effect_state.gd").cleanse_revival_snapshot(part.player)
		part.player["_health"] = cap * 0.5
		part.player["pos_x"] = pos.x
		part.player["pos_y"] = pos.y
		part.player["pos_z"] = pos.z
		part.player["process_mode"] = Node.PROCESS_MODE_INHERIT
		# A checkpoint revival constructs a new Player; it does not call the
		# ordinary rescue camera reset. Do not persist the corpse's tilted pose.
		for key in ["rot_x", "rot_z", "_eye_rot_x", "_eye_rot_z"]:
			part.player[key] = 0.0
	return true
