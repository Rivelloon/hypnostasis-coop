extends Node
## Only the authored room laptop sequence. The complete sequence is bracketed
## by a group checkpoint; uncertain interruption must restore that checkpoint.
const SCENE := "res://scenes/room.scn"
const LAPTOP := "ViewportContainer/Viewport/Map/laptop1"
const ITEM := "laptop_charger"
const Placement = preload("res://scripts/coop/spawn_placement.gd")
var _session_ref: WeakRef
var _source_ref: WeakRef
var _world_ref: WeakRef
var _epoch := ""
var _mode := ""
var _stage := 0
var _members: Array = []
var _votes: Dictionary = {}
var _acks: Dictionary = {}
var _offers: Dictionary = {}
var _next_stage := 0
var _donor := 0
var _held: Resource
var _held_player: WeakRef
var _recovery := false
var _own_freeze := false
var _saved_position := Vector3.ZERO
var _focus_anchor: Node3D
var _deadline := 0
var _poll := 0.0
var _ui: Label
var _known_world := 0
var _finish_requested := false
var _applied: Dictionary = {}
var _request_at := 0
var _request_pending := false
var _hello_nonce := ""
var _hello_done := false
var _hello_at := 0
var _environment_restored := false

static func install(session: Node) -> Node:
	var root = session.get_tree().root
	var existing = root.get_node_or_null("CoopRoomSequence")
	if existing != null:
		existing._session_ref = weakref(session)
		return existing
	var node = load("res://scripts/coop/room_sequence.gd").new()
	node.name = "CoopRoomSequence"
	node._session_ref = weakref(session)
	root.add_child(node)
	return node

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("CoopInventoryTransactions")
	# Inventory group also gates narrative time; unlike the narrative-only group,
	# it permits an uncertain transaction to restore its complete checkpoint.
	multiplayer.peer_disconnected.connect(_peer_left)
	multiplayer.server_disconnected.connect(_host_lost)
	var layer := CanvasLayer.new()
	layer.layer = 45
	add_child(layer)
	_ui = Label.new()
	_ui.position = Vector2(24, 90)
	_ui.size = Vector2(780, 90)
	_ui.add_theme_font_size_override("font_size", 24)
	_ui.add_theme_color_override("font_outline_color", Color.BLACK)
	_ui.add_theme_constant_override("outline_size", 5)
	_ui.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layer.add_child(_ui)
	L10n.apply_ui_font(_ui)
	_update_ui()

func _session() -> Node: return _session_ref.get_ref() if _session_ref != null else null
func _source() -> Node: return _source_ref.get_ref() if _source_ref != null else null
func _world() -> Node: return _world_ref.get_ref() if _world_ref != null else null
func _laptop() -> Node: return _world().get_node_or_null(LAPTOP) if _world() else null
func online() -> bool: return _session() != null and _session().is_online()
func is_busy() -> bool: return _recovery or _mode not in ["", "checkpoint"]
func has_active_transactions() -> bool: return not _recovery and _mode != ""
func requires_checkpoint() -> bool: return _recovery
func can_restore_checkpoint() -> bool: return _recovery or not has_active_transactions()

func _cohort() -> String:
	if not online(): return ""
	var barrier = _session().get_node_or_null("SceneBarrier")
	if barrier == null: return ""
	var serial: int = barrier._epoch if multiplayer.is_server() else barrier._completed_epoch
	return "%s|%s|%d" % [barrier._scene, barrier._context, serial]

func bind_room(source: Node) -> void:
	if _world() != source.get_parent(): _lost_world()
	_source_ref = weakref(source)
	_world_ref = weakref(source.get_parent())
	_known_world = _world().get_instance_id()
	_request_pending = false
	_hello_nonce = "%d-%08x" % [Time.get_ticks_usec(), randi()]
	_hello_done = multiplayer.is_server()
	if not _recovery:
		_mode = ""
		_stage = 0
		_epoch = ""
		_applied.clear()
		_environment_restored = false
	restore_visuals.call_deferred()

func restore_visuals() -> void:
	if _source() == null or _laptop() == null or _recovery: return
	if bool(_source()._coop_room_state.get("completed", false)) or _laptop()._end_seq:
		_stage = 5
		_source().coop_environment(false)
		_laptop().coop_finished()
		# Original reveal enables this stateless pickup; restore only its existing node.
		var ammunition = _world().get_node_or_null("Pickups/ammo_44mag")
		if ammunition != null: Util.enable(ammunition)
	elif _mode == "":
		_source().coop_environment(false)
	_update_ui()

func on_checkpoint_restored() -> void:
	_release_control()
	_held = null
	_held_player = null
	_recovery = false
	_mode = ""
	_stage = 0
	_members.clear()
	_votes.clear()
	_acks.clear()
	_offers.clear()
	_applied.clear()
	_request_pending = false
	_finish_requested = false
	_environment_restored = false
	_epoch = ""
	_hello_done = multiplayer.is_server()
	restore_visuals()

func reset_campaign() -> void: on_checkpoint_restored()

func _party() -> Array:
	var peers: Array = _session().peers_in_scene().duplicate()
	peers.append(multiplayer.get_unique_id())
	peers.sort()
	return peers

func _actor(peer: int) -> Node:
	return Util.Player() if peer == multiplayer.get_unique_id() else _session().get_remote_players().get(peer)

func _inside(actor: Node) -> bool:
	if not is_instance_valid(actor): return false
	var pos: Vector3 = _world().to_local(actor.global_position)
	# Main room interior; the mirror room is across x<0, outside this gathering zone.
	return pos.x >= 0.3 and pos.x <= 8.8 and pos.z >= -15.7 and pos.z <= 0.0 and pos.y >= 0.1 and pos.y <= 2.1

func _has_item() -> bool:
	if Util.Player() == null or Util.Player()._dead: return false
	for item in Util.Player().inventory_data.item_datas.values():
		if item.unique_name == ITEM: return true
	return false

func _available() -> bool:
	var p = Util.Player()
	if p != null and p._dead: return preload("res://scripts/coop/presentation_view.gd").dead_ready(p,self)
	if p == null or p.is_reading_messages() or p._is_inventory_open() or p.inventory_control.grabbed_item_data != null: return false
	if p.is_frozen() and not _own_freeze: return false
	if p.in_focus() and p._focus_object != _focus_anchor: return false
	return _inside(p) if _stage == 0 else true

func _blocked() -> bool:
	if not online() or _world() == null or _world() != Util.World() or get_tree().paused: return true
	if _session().peers_in_scene().size() != multiplayer.get_peers().size(): return true
	var saves = _session().get_node("MPSaves")
	if saves.saving() or saves.loading(): return true
	for name in ["TravelCoordinator", "RescueCoordinator", "SceneBarrier"]:
		var other = _session().get_node_or_null(name)
		if other != null and ((other.has_method("is_busy") and other.is_busy()) or (other.has_method("is_waiting") and other.is_waiting())): return true
	for group in ["CoopInventoryTransactions", "CoopNarrativeSequences"]:
		for other in get_tree().get_nodes_in_group(group):
			if other != self and other.has_method("is_busy") and other.is_busy(): return true
	return false

func request_begin() -> void:
	if not online() or _laptop() == null: return
	if _stage == 5:
		Util.simple_message(L10n.tr_prop("prop_laptop_not_responding"))
		return
	if _stage in [1, 2, 3] and _mode == "playing":
		_focus(_laptop().focus)
		return
	if _mode != "" or _request_pending or _recovery or _blocked(): return
	_request_pending = true
	_request_at = Time.get_ticks_msec()
	if multiplayer.is_server():
		if not _host_request(1, 0): _request_pending = false
	else: _request.rpc_id(1, 0, _cohort(), "")

func request_page() -> void:
	if _stage not in [1, 2, 3] or not _available(): return
	if _mode == "voting" and _next_stage == _stage + 1:
		vote(true)
		return
	if _mode != "playing": return
	if multiplayer.is_server(): _host_request(1, _stage)
	else: _request.rpc_id(1, _stage, _cohort(), _epoch)

@rpc("any_peer", "call_remote", "reliable")
func _request(stage: int, cohort: String, epoch: String) -> void:
	if multiplayer.is_server():
		var peer := multiplayer.get_remote_sender_id()
		if cohort != _cohort() or (stage > 0 and epoch != _epoch) or not _host_request(peer, stage): _request_declined.rpc_id(peer, stage)

@rpc("authority", "call_remote", "reliable")
func _request_declined(stage: int) -> void:
	if stage == _stage and _mode == "": _request_pending = false

func _host_request(peer: int, stage: int) -> bool:
	if stage != _stage or _blocked() or peer not in _party() or _recovery: return false
	if not preload("res://scripts/coop/presentation_view.gd").living_actor(_session(),peer): return false
	if stage == 0:
		if _mode != "" or not _inside(_actor(peer)): return false
		_mode = "checkpoint"
		# The save freezes all participants before any item/world mutation.
		# MPSaves owns the lock during this phase; making our phase busy too would
		# reject its own asynchronous gathering of the host inventory.
		_session().get_node("MPSaves").ensure_presentation_checkpoint(func(_header, error):
			if _mode != "checkpoint": return
			if str(error) != "":
				_mode = ""
				_request_pending = false
				_notice("checkpoint_failed")
				return
			_epoch = "%d-%08x" % [Time.get_ticks_usec(), randi()]
			_members = _party()
			_offer_next(1))
		return true
	elif _mode == "playing" and stage in [1, 2, 3]:
		_offer_next(stage + 1)
		_host_vote(peer, _epoch, _next_stage, true, false)
		return true
	elif _mode == "voting" and stage in [1, 2, 3] and _next_stage == stage + 1:
		# A second reader may click before the reliable offer reaches their PC.
		# That original-page click is still their own readiness, never another's.
		_host_vote(peer, _epoch, _next_stage, true, false)
		return true
	return false

func _offer_next(stage: int) -> void:
	_votes.clear()
	_offers.clear()
	_acks.clear()
	_publish("_offer", [_epoch, stage, _members, _cohort()])

@rpc("authority", "call_remote", "reliable")
func _offer(epoch: String, next_stage: int, members: Array, cohort: String) -> void:
	if _recovery or cohort != _cohort() or _world() != Util.World(): return
	if _session().get_node("MPSaves").loading() or _session().get_node("SceneBarrier").is_waiting(): return
	if next_stage != _stage + 1 or next_stage not in [1, 2, 3, 4]: return
	if _mode not in ["", "checkpoint", "playing"]: return
	if next_stage > 1 and epoch != _epoch: return
	_epoch = epoch
	_next_stage = next_stage
	_members = members.duplicate()
	_mode = "voting"
	# Only initial gathering expires. Reading is paced by the slowest player;
	# transport preparation/debit/presentation retain their separate deadlines.
	_deadline = Time.get_ticks_msec() + 90000 if next_stage == 1 else 0
	_request_pending = false
	_update_ui()

func vote(agree: bool) -> void:
	if _mode != "voting": return
	if agree and not _available(): _notice("gather"); return
	if multiplayer.is_server(): _host_vote(1, _epoch, _next_stage, agree, _has_item())
	else: _vote.rpc_id(1, _epoch, _next_stage, agree, _has_item())

@rpc("any_peer", "call_remote", "reliable")
func _vote(epoch: String, next_stage: int, agree: bool, has_item: bool) -> void:
	if multiplayer.is_server(): _host_vote(multiplayer.get_remote_sender_id(), epoch, next_stage, agree, has_item)

func _host_vote(peer: int, epoch: String, next_stage: int, agree: bool, has_item: bool) -> void:
	if epoch != _epoch or next_stage != _next_stage or _mode != "voting" or peer not in _members: return
	if not agree:
		if _stage == 0: _publish("_cancel", [_epoch])
		else: _publish("_recover", [_epoch])
		return
	_votes[peer] = true
	_offers[peer] = has_item and preload("res://scripts/coop/presentation_view.gd").living_actor(_session(),peer)
	_try_prepare_votes()

func _try_prepare_votes() -> void:
	if _mode != "voting" or _votes.size() != _members.size(): return
	# Confirmation and movement travel independently. Retain the vote, but
	# require fresh room occupancy before freezing anyone or choosing a donor.
	if _stage == 0:
		for peer in _members:
			if not preload("res://scripts/coop/presentation_view.gd").peer_dead(_session(),peer) and not _inside(_actor(peer)): return
	if _blocked(): _publish("_cancel", [_epoch]) if _stage == 0 else _publish("_recover", [_epoch]); return
	if _stage == 0:
		_donor = 0
		for id in _members:
			if _offers.get(id, false) and preload("res://scripts/coop/presentation_view.gd").living_actor(_session(),id): _donor = id; break
		if _donor == 0 and not _laptop()._powered:
			_publish("_cancel", [_epoch])
			_notice("missing")
			return
	_publish("_prepare", [_epoch, _next_stage])

@rpc("authority", "call_remote", "reliable")
func _prepare(epoch: String, next_stage: int) -> void:
	if epoch != _epoch or next_stage != _next_stage or _mode != "voting": return
	var ok := _available()
	_mode = "preparing"
	_deadline = Time.get_ticks_msec() + 12000
	_update_ui()
	if ok:
		if _stage == 0: _saved_position = Util.Player().global_position
		Util.Player().freeze()
		_own_freeze = true
	if multiplayer.is_server(): _host_prepared(1, epoch, next_stage, ok)
	else: _prepared.rpc_id(1, epoch, next_stage, ok)

@rpc("any_peer", "call_remote", "reliable")
func _prepared(epoch: String, next_stage: int, ok: bool) -> void:
	if multiplayer.is_server(): _host_prepared(multiplayer.get_remote_sender_id(), epoch, next_stage, ok)

func _host_prepared(peer: int, epoch: String, next_stage: int, ok: bool) -> void:
	if epoch != _epoch or next_stage != _next_stage or _mode != "preparing" or peer not in _members: return
	if not ok: _publish("_cancel", [epoch]) if _stage == 0 else _publish("_recover", [epoch]); return
	_acks[peer] = true
	if _acks.size() != _members.size(): return
	if _stage == 0 and not _laptop()._powered:
		_mode = "debit"
		_send(_donor, "_take", [epoch])
	else: _commit_next()

@rpc("authority", "call_remote", "reliable")
func _take(epoch: String) -> void:
	if epoch != _epoch or _stage != 0 or _recovery: return
	var success := _held != null
	if not success and Util.Player() != null and not Util.Player()._dead:
		for uuid in Util.Player().inventory_data.item_datas.keys():
			var item = Util.Player().inventory_data.item_datas[uuid]
			if item.unique_name != ITEM: continue
			_held = item
			_held_player = weakref(Util.Player())
			Util.Player().inventory_data.clear_item_data(item, uuid)
			success = true
			break
	if multiplayer.is_server(): _host_taken(1, epoch, success)
	else: _taken.rpc_id(1, epoch, success)

@rpc("any_peer", "call_remote", "reliable")
func _taken(epoch: String, ok: bool) -> void:
	if multiplayer.is_server(): _host_taken(multiplayer.get_remote_sender_id(), epoch, ok)

func _host_taken(peer: int, epoch: String, ok: bool) -> void:
	if epoch != _epoch or _mode != "debit" or peer != _donor: return
	if not ok: _publish("_recover", [epoch]); return
	_commit_next()

func _commit_next() -> void:
	_acks.clear()
	var positions: Dictionary = {}
	if _next_stage == 4 or _next_stage == 5:
		var target: Vector3 = _laptop().teleport_destination.global_position if _next_stage == 4 else _laptop().end_seq_teleport_destination.global_position
		for id in _members: positions[id] = target
		positions = Placement.plan(Util.Player(), positions)
	_publish("_commit", [_epoch, _next_stage, positions])

@rpc("authority", "call_remote", "reliable")
func _commit(epoch: String, stage: int, positions: Dictionary) -> void:
	if epoch != _epoch or _recovery or stage <= _stage or stage != _stage + 1: return
	_stage = stage
	_applied[stage] = true
	_mode = "presenting"
	_deadline = Time.get_ticks_msec() + 15000
	_update_ui()
	preload("res://scripts/coop/presentation_view.gd").begin(Util.Player(),self)
	match stage:
		1:
			_source().coop_environment(true)
			_laptop().coop_power()
			_focus(_laptop().focus)
			Util.simple_message(L10n.tr_prop("prop_laptop_powered"))
		2, 3: _laptop().coop_page(stage - 2)
		4:
			_laptop().coop_mirror()
			Util.Player().global_position = positions.get(multiplayer.get_unique_id(), _laptop().teleport_destination.global_position)
			Util.Player().velocity = Vector3.ZERO
			_focus(_laptop().switch_focus_target.focus)
			await get_tree().create_timer(1.5, false).timeout
			if epoch != _epoch or _recovery: return
			_laptop().coop_mirror_reveal()
			if Util.Player()._dead: _release_control()
		5:
			_release_control()
			Util.Player().global_position = positions.get(multiplayer.get_unique_id(), _laptop().end_seq_teleport_destination.global_position)
			Util.Player().velocity = Vector3.ZERO
			_laptop().coop_finished()
			_source().coop_environment(false)
			_source()._coop_room_state = {"completed": true, "charger_receipt": epoch}
	_release_freeze()
	if multiplayer.is_server(): _host_presented(1, epoch, stage)
	else: _presented.rpc_id(1, epoch, stage)

@rpc("any_peer", "call_remote", "reliable")
func _presented(epoch: String, stage: int) -> void:
	if multiplayer.is_server(): _host_presented(multiplayer.get_remote_sender_id(), epoch, stage)

func _host_presented(peer: int, epoch: String, stage: int) -> void:
	if epoch != _epoch or stage != _stage or _mode != "presenting" or peer not in _members: return
	_acks[peer] = true
	if _acks.size() == _members.size(): _publish("_settled", [epoch, stage])

@rpc("authority", "call_remote", "reliable")
func _settled(epoch: String, stage: int) -> void:
	if epoch != _epoch or stage != _stage or _recovery or _mode != "presenting": return
	_mode = "" if stage == 5 else "playing"
	if stage == 5:
		_held = null
		_held_player = null
	_update_ui()

func request_end() -> void:
	if _stage != 4 or _mode != "playing": return
	if multiplayer.is_server(): _finish_requested = true
	else: _end_request.rpc_id(1, _epoch)

func request_environment_end() -> void:
	if _stage != 4 or _mode != "playing" or _environment_restored: return
	if multiplayer.is_server(): _host_environment_end(1, _epoch)
	else: _environment_end_request.rpc_id(1, _epoch)

@rpc("any_peer", "call_remote", "reliable")
func _environment_end_request(epoch: String) -> void:
	if multiplayer.is_server(): _host_environment_end(multiplayer.get_remote_sender_id(), epoch)

func _host_environment_end(peer: int, epoch: String) -> void:
	if epoch != _epoch or _stage != 4 or _mode != "playing" or peer not in _members or _environment_restored: return
	var actor = _actor(peer)
	var shape = _source().get_node_or_null("TriggerArea2/CollisionShape3D")
	if actor == null or shape == null or not shape.shape is BoxShape3D: return
	var half: Vector3 = shape.shape.size * 0.5 + Vector3(0.7, 1.0, 0.7)
	var local: Vector3 = shape.to_local(actor.global_position)
	if absf(local.x) > half.x or absf(local.y) > half.y or absf(local.z) > half.z: return
	_publish("_environment_end", [epoch])

@rpc("authority", "call_remote", "reliable")
func _environment_end(epoch: String) -> void:
	if epoch != _epoch or _stage != 4 or _environment_restored or _recovery: return
	_environment_restored = true
	_source().coop_environment(false)

@rpc("any_peer", "call_remote", "reliable")
func _end_request(epoch: String) -> void:
	if multiplayer.is_server() and epoch == _epoch and _stage == 4 and multiplayer.get_remote_sender_id() in _members:
		_finish_requested = true

func _end_is_real() -> bool:
	# Author's end EventEmit is attached to the real revolver pickup. Wait for
	# the host pickup ledger confirmation; an early client event is not proof.
	var shared = _session().get_node("SharedItems")
	return not _laptop().heart_lock._locked and shared._ledger.is_unlocked("weapon_revolver") and _world().get_node_or_null("Pickups/w_revolver") == null

func _focus(target: Node3D) -> void:
	if _focus_anchor == null or not is_instance_valid(_focus_anchor):
		_focus_anchor = Node3D.new()
		_focus_anchor.name = "CoopRoomView" + str(multiplayer.get_unique_id())
		_world().add_child(_focus_anchor)
	if Util.Player().in_focus(): Util.Player().unfocus()
	_focus_anchor.global_transform = target.global_transform
	Util.Player().focus(_focus_anchor)
	Util.Player().cam.global_transform = target.global_transform

func _release_freeze() -> void:
	if _own_freeze and Util.Player() != null: Util.Player().unfreeze()
	_own_freeze = false

func _release_control() -> void:
	preload("res://scripts/coop/presentation_view.gd").end(Util.Player(),self)
	if Util.Player() != null and Util.Player().in_focus() and Util.Player()._focus_object == _focus_anchor: Util.Player().unfocus()
	_release_freeze()
	if is_instance_valid(_focus_anchor): _focus_anchor.queue_free()
	_focus_anchor = null

@rpc("authority", "call_remote", "reliable")
func _cancel(epoch: String) -> void:
	if epoch != _epoch: return
	if _held != null or _stage > 0:
		_recover(epoch)
		return
	_release_control()
	_mode = ""
	_request_pending = false
	_update_ui()

@rpc("authority", "call_remote", "reliable")
func _recover(epoch: String) -> void:
	if epoch != _epoch: return
	_recovery = true
	_mode = ""
	_request_pending = false
	_release_control()
	if _source() != null: _source().coop_environment(false)
	# Keep the physical charger in root escrow. The pre-sequence checkpoint
	# restores exactly one original copy, then on_checkpoint_restored clears it.
	_update_ui()

func _host_lost() -> void:
	if is_busy() or _held != null: _recover(_epoch)

func _lost_world() -> void:
	# Local MultiplayerPeer.close() does not emit peer_disconnected. A host
	# leaving through the real menu must retain escrow and permit group restore.
	if _recovery or (_mode == "" and _held == null): return
	if _stage == 0 and _held == null and _mode in ["checkpoint", "voting"]:
		_cancel(_epoch)
	else:
		_recover(_epoch)

func _peer_left(_peer: int) -> void:
	if online() and multiplayer.is_server() and _mode != "":
		_publish("_cancel", [_epoch]) if _stage == 0 and _mode in ["checkpoint", "voting"] else _publish("_recover", [_epoch])

func _process(delta: float) -> void:
	_poll += delta
	if _poll < 0.15: return
	_poll = 0
	if _request_pending and Time.get_ticks_msec() - _request_at > 12000: _request_pending = false
	if not online() or _world() == null or _world() != Util.World():
		_lost_world()
		return
	if _mode == "playing" and _stage == 4 and _ui != null:
		# Once the player leaves the shared computer view, let the authored scene
		# carry the exploration without a permanent instruction over the world.
		var player = Util.Player()
		_ui.visible = player != null and player.in_focus() and player._focus_object == _focus_anchor
	if not multiplayer.is_server() and not _hello_done and _mode == "" and not _recovery and not get_tree().paused and Time.get_ticks_msec() >= _hello_at:
		_hello.rpc_id(1, _hello_nonce, _cohort())
		_hello_at = Time.get_ticks_msec() + 2000
	if not multiplayer.is_server(): return
	if _mode != "" and _mode != "checkpoint" and _party() != _members:
		_publish("_recover", [_epoch])
		return
	_check_deadline(Time.get_ticks_msec())
	if _stage == 0 and _mode == "voting": _try_prepare_votes()
	if _finish_requested and _stage == 4 and _mode == "playing" and _end_is_real():
		_finish_requested = false
		_next_stage = 5
		_commit_next()

func _check_deadline(now_msec: int) -> void:
	if _deadline > 0 and _mode in ["voting", "preparing", "debit", "presenting"] and now_msec > _deadline:
		_publish("_cancel", [_epoch]) if _stage == 0 and _mode == "voting" else _publish("_recover", [_epoch])

@rpc("any_peer", "call_remote", "reliable")
func _abort_request(epoch: String) -> void:
	if multiplayer.is_server() and epoch == _epoch and multiplayer.get_remote_sender_id() in _members:
		_publish("_recover", [epoch])

@rpc("any_peer", "call_remote", "reliable")
func _hello(nonce: String, cohort: String) -> void:
	if not multiplayer.is_server() or _source() == null or multiplayer.get_remote_sender_id() not in _party() or cohort != _cohort(): return
	_welcome.rpc_id(multiplayer.get_remote_sender_id(), nonce, _source()._coop_room_state, _recovery)

@rpc("authority", "call_remote", "reliable")
func _welcome(nonce: String, state: Dictionary, recovery: bool) -> void:
	if nonce != _hello_nonce or _mode != "" or _source() == null: return
	_hello_done = true
	_source()._coop_room_state = state.duplicate(true)
	if recovery: _recovery = true; _update_ui()
	else: restore_visuals()

func _send(peer: int, method: String, args: Array) -> void:
	if peer == multiplayer.get_unique_id(): callv(method, args)
	elif peer in multiplayer.get_peers(): callv("rpc_id", [peer, method] + args)

func _publish(method: String, args: Array) -> void:
	for peer in _members:
		if peer != multiplayer.get_unique_id(): _send(peer, method, args)
	callv(method, args)

func _input(event: InputEvent) -> void:
	if preload("res://scripts/coop/ui_input_guard.gd").text_entry_active(get_tree()): return
	if not event is InputEventKey or not event.pressed or event.echo: return
	if _mode == "voting" and event.keycode in [KEY_F6, KEY_F7]:
		get_viewport().set_input_as_handled()
		vote(event.keycode == KEY_F6)
	elif _mode == "playing" and event.keycode == KEY_F7:
		get_viewport().set_input_as_handled()
		if multiplayer.is_server(): _publish("_recover", [_epoch])
		else: _abort_request.rpc_id(1, _epoch)

func _update_ui() -> void:
	if _ui == null: return
	var zh := TranslationServer.get_locale().begins_with("zh")
	_ui.visible = _recovery or _mode in ["voting", "playing"]
	if _recovery:
		_ui.text = "剧情已中断，入口已解锁。请按 F10，全队恢复最近有效的整队检查点与物品。" if zh else "Sequence interrupted; entrance unlocked. F10: restore the last complete party checkpoint and items."
	elif _mode == "voting":
		if _next_stage == 1:
			_ui.text = "进入房间并关闭其他界面 · F6 准备 · F7 取消" if zh else "Gather inside and close other screens. F6: ready. F7: cancel."
		else:
			_ui.text = "等待全员看完 · 点击屏幕或按 F6 准备 · F7 中断后需全队回档" if zh else "Waiting for all readers. Click the screen or press F6 when ready. F7 interrupts; the party must restore a checkpoint."
	elif _stage < 4:
		_ui.text = "看完后点击屏幕，等队友一起继续 · F7 中断后需全队回档" if zh else "Click the screen after reading and wait for your teammates. F7 interrupts; the party must restore a checkpoint."
	else:
		_ui.text = "Esc 离开电脑视角 · F7 中断后需全队回档" if zh else "Esc: leave the computer view. F7 interrupts; the party must restore a checkpoint."

func _notice(reason: String) -> void:
	if reason == "missing":
		Util.multiple_messages([L10n.tr_prop("prop_laptop_no_power_0"), L10n.tr_prop("prop_laptop_no_power_1")])
	else:
		var zh := TranslationServer.get_locale().begins_with("zh")
		Util.simple_message(("请全员进入房间并关闭其他界面；检查点必须先成功保存。" if zh else "Gather inside and close other interfaces; the checkpoint must save successfully."))
