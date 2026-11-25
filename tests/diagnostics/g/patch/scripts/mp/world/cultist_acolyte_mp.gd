extends "res://scripts/npc/cultist_acolyte.gd"
const Readiness = preload("res://scripts/coop/world_readiness.gd")
const Transactions = preload("res://scripts/coop/acolyte_red_elixir_transactions.gd")
const LocalCommands = preload("res://scripts/coop/acolyte_local_commands.gd")
const TravelConfirm = preload("res://scripts/mp/world/travel_confirm.gd")
const SULFUR := "res://scenes/sulfur_pit/sulfur_pit3.tscn"
var destination_scene := SULFUR
var destination_scene_door_path := ""
var _coop_world: Node
var _coop_session: Node
var _coop_service: Node
var _coop_proxy: Node
var _began_online := false
var _coop_moved := false
var _coop_revision := 0
var _coop_receipts: Dictionary = {}
var _red_feedback: Dictionary = {}
var _coop_busy := false
var _coop_failed := false
var _coop_waiting: Array = []
var _coop_deadline := 0
var _coop_command := ""
var _coop_actor := 0
var _invitation_pending := false
var _invitation_revision := 0
var _invitation_actor := 0
var _invitation_deadline := 0

func _ready() -> void:
	super()
	_coop_session = get_node_or_null("/root/MPSession")
	if _coop_session == null or not _coop_session.is_online(): return
	_began_online = true
	_coop_world = get_parent()
	while _coop_world != null and not _coop_world is Scene: _coop_world = _coop_world.get_parent()
	add_to_group("CoopNarrativeSequences")
	_coop_service = Transactions.install_acolyte(_coop_session)
	_coop_service.bind_generator(self)
	multiplayer.server_disconnected.connect(func(): _coop_failed = true)
	multiplayer.peer_disconnected.connect(_coop_left)

func _add_emit_event(command: String) -> EventEmit:
	var event: EventEmit = super(command)
	var session = get_node_or_null("/root/MPSession")
	if session != null and session.is_online():
		if _coop_proxy == null:
			_coop_proxy = LocalCommands.new()
			_coop_proxy.name = "CoopLocalCommands"
			_coop_proxy.acolyte = self
			add_child(_coop_proxy)
		event.target = _coop_proxy
	return event

func _coop_online() -> bool:
	return is_instance_valid(_coop_session) and _coop_session.is_online()
func _coop_invalid() -> bool:
	return _coop_failed or (_began_online and not _coop_online()) or (is_instance_valid(_coop_session) and bool(_coop_session.get("_host_lost")))
func mp_syncs_itself() -> bool: return true
func is_busy() -> bool:
	if _coop_busy or _coop_failed: return true
	# During accepted handoff TravelCoordinator owns the lock. If it retires
	# without leaving this World, close the save gap before poll reports failure.
	return _invitation_pending and _coop_online() and not _coop_session.get_node("TravelCoordinator").is_busy()
func requires_checkpoint() -> bool: return _coop_failed
func has_active_transactions() -> bool: return _coop_busy and not _coop_failed
func can_restore_checkpoint() -> bool: return not _coop_busy or _coop_failed

func scene_loaded():
	super()
	_coop_moved = _is_at_permanent_location()

func coop_near(peer: int) -> bool:
	var actor = Util.Player() if peer == multiplayer.get_unique_id() else _coop_session.get_remote_players().get(peer)
	if not is_instance_valid(actor): return false
	if (peer == multiplayer.get_unique_id() and not actor.alive()) or (peer != multiplayer.get_unique_id() and actor.is_dead()): return false
	return actor.global_position.distance_to(global_position) < 4.5

func coop_can_give() -> bool:
	return not _coop_invalid() and _coop_world.scene_file_path == "res://scenes/sewer/sewer2.tscn" and _is_at_permanent_location() and not _has_consumed_red_elixir

func emit(command: String) -> void:
	if _coop_invalid(): return
	if not _began_online: super(command); return
	if not Readiness.ready(_coop_session, _coop_world) or _coop_service._generation == "" or is_busy(): return
	match command:
		"give_elixir":
			# Finish the author's Yes callback/unfreeze before escrow checks the
			# consenting player's live inventory and frozen/grabbed-item state.
			if coop_can_give(): _coop_service.request_install.call_deferred(self)
		"fade_and_teleport", "raise_gates":
			_request_command(command)
		"go_to_sulfur":
			if not _has_consumed_red_elixir or _coop_world.scene_file_path != "res://scenes/sewer/sewer2.tscn": return
			TravelConfirm.ask(self, func():
				if not _coop_invalid(): _request_command("go_to_sulfur")
			, SULFUR)
		"talk":
			if _coop_service.is_busy(): _coop_service._notice("busy"); return
			var count = _talked_to_times
			# Keep author dialogue/random topics personal, but commit its persistent
			# talk counter through the same owner as subsequent move/quest state.
			super(command)
			_talked_to_times = count
			if _coop_world.scene_file_path == "res://scenes/sewer/sewer2.tscn": _request_command("talk")
		_:
			super(command)

func _request_command(command: String) -> void:
	var generation: String = _coop_service._generation
	if multiplayer.is_server(): _host_command(1, generation, command)
	else: _command_request.rpc_id(1, generation, command)

@rpc("any_peer", "call_remote", "reliable")
func _command_request(generation: String, command: String) -> void:
	if multiplayer.is_server(): _host_command(multiplayer.get_remote_sender_id(), generation, command)

func _host_command(peer: int, generation: String, command: String) -> void:
	if _coop_invalid() or _coop_busy or generation != _coop_service._generation or _coop_service.is_busy(): return
	if not Readiness.ready(_coop_session, _coop_world) or not coop_near(peer): return
	if peer != 1 and peer not in _coop_session.peers_in_scene(): return
	for member in _coop_service._peers():
		if not _coop_service._ready_peers.has(member): return
	if command == "go_to_sulfur":
		if not _has_consumed_red_elixir or _coop_world.scene_file_path != "res://scenes/sewer/sewer2.tscn": return
		if not _coop_session.get_node("TravelCoordinator").has_authorized_travel(SULFUR, peer): return
		if Readiness.blocked_by_other(_coop_world, self): return
	elif _coop_service._blocked(): return
	match command:
		"talk":
			if _coop_world.scene_file_path != "res://scenes/sewer/sewer2.tscn": return
			_talked_to_times = min(10, _talked_to_times + 1)
		"fade_and_teleport":
			if _talked_to_times <= 0 or not is_instance_valid(cultist_permanent_location) or _is_at_permanent_location(): return
		"raise_gates":
			if _coop_world.scene_file_path != SULFUR or not _has_consumed_red_elixir or not is_instance_valid(cave_entrance_door): return
		"go_to_sulfur":
			_has_gone_to_sulfur = true
			Util.disable(self)
		_:
			return
	_coop_revision += 1
	_coop_waiting = _coop_service._peers()
	_coop_command = command
	_coop_actor = peer
	_state_commit.rpc(generation, _coop_revision, coop_state(), command, peer)
	_state_commit(generation, _coop_revision, coop_state(), command, peer)

@rpc("authority", "call_remote", "reliable")
func _state_commit(generation: String, revision: int, state: Dictionary, command: String, actor: int) -> void:
	if _coop_invalid() or generation != _coop_service._generation or (not multiplayer.is_server() and revision <= _coop_revision): return
	coop_apply_state(state)
	_coop_revision = revision
	_coop_busy = true
	_coop_deadline = Time.get_ticks_msec() + 15000
	if command == "fade_and_teleport":
		if multiplayer.get_unique_id() == actor: Util.screen_fade_in_out()
		Util.timer_absolute(self, 0.5, func():
			if _coop_invalid() or generation != _coop_service._generation or revision != _coop_revision or _coop_world != Util.World(): return
			global_position = cultist_permanent_location.global_position
			_coop_moved = true
			_state_done(generation, revision)
		)
	else:
		if command == "raise_gates": super.emit("raise_gates")
		_state_done(generation, revision)

func _state_done(generation: String, revision: int) -> void:
	if multiplayer.is_server(): _host_done(1, generation, revision)
	else: _state_ack.rpc_id(1, generation, revision)

@rpc("any_peer", "call_remote", "reliable")
func _state_ack(generation: String, revision: int) -> void:
	if multiplayer.is_server(): _host_done(multiplayer.get_remote_sender_id(), generation, revision)

func _host_done(peer: int, generation: String, revision: int) -> void:
	if generation != _coop_service._generation or revision != _coop_revision or peer not in _coop_waiting or _coop_failed: return
	_coop_waiting.erase(peer)
	if _coop_waiting.is_empty():
		_state_settled.rpc(generation, revision, _coop_command, _coop_actor)
		_state_settled(generation, revision, _coop_command, _coop_actor)

@rpc("authority", "call_remote", "reliable")
func _state_settled(generation: String, revision: int, command: String, actor: int) -> void:
	if generation != _coop_service._generation or revision != _coop_revision or _coop_invalid(): return
	_coop_busy = false
	# Quest escrow and state ACK are already closed. Only the F6 initiator
	# starts the original freeze/fade/1s continuation; Gate travels the cohort.
	if command == "go_to_sulfur":
		_invitation_pending = true
		_invitation_revision = revision
		_invitation_actor = actor
		_invitation_deadline = Time.get_ticks_msec() + 60000
		if multiplayer.get_unique_id() == actor: _begin_invitation(generation)

func _begin_invitation(generation: String) -> void:
	# Same original effects/time, but a disconnected client must not finish
	# this pending callback via Util's offline single-player scene path.
	var player = Util.Player()
	if not is_instance_valid(player) or not player.alive():
		_invitation_failed(generation, _invitation_revision)
		return
	var original_player = weakref(player)
	var original_world = weakref(_coop_world)
	_has_gone_to_sulfur = true
	Util.disable(self)
	player.freeze()
	Util.screen_fade_in()
	Util.timer_absolute(self, 1.0, func():
		var current = original_player.get_ref()
		var world = original_world.get_ref()
		if not is_instance_valid(world) or world != Util.World(): return
		if not is_instance_valid(current) or current != Util.Player():
			_invitation_failed(generation, _invitation_revision)
			return
		if _coop_invalid() or generation != _coop_service._generation or not current.alive() or not _coop_session.get_node("TravelCoordinator").has_authorized_travel(SULFUR, multiplayer.get_unique_id()):
			if current.hud: current.hud.clear_transition_fade()
			if current.alive(): current.unfreeze()
			_invitation_failed(generation, _invitation_revision)
			return
		Util.change_to_scene(SULFUR)
	)

func _invitation_failed(generation: String, revision: int) -> void:
	if generation != _coop_service._generation or revision != _invitation_revision or not _invitation_pending: return
	_coop_failed = true
	if multiplayer.is_server():
		_state_failed.rpc(generation)
	elif _coop_online():
		_invitation_failure.rpc_id(1, generation, revision)

@rpc("any_peer", "call_remote", "reliable")
func _invitation_failure(generation: String, revision: int) -> void:
	if not multiplayer.is_server() or not _invitation_pending or generation != _coop_service._generation or revision != _invitation_revision: return
	if multiplayer.get_remote_sender_id() != _invitation_actor: return
	_state_failed.rpc(generation)
	_state_failed(generation)

func coop_poll() -> void:
	_batch_native_detached_poll("entered")
	if not _coop_online() or _coop_failed or _coop_world != Util.World(): return
	_batch_native_detached_poll("before_is_server")
	if not multiplayer.is_server(): return
	if _invitation_pending and (not _coop_session.get_node("TravelCoordinator").is_busy() or Time.get_ticks_msec() > _invitation_deadline):
		# Util.change_to_scene is void: a rejected Gate request is not success.
		# Remaining in this World after the travel owner retires is unresolved.
		_state_failed.rpc(_coop_service._generation)
		_state_failed(_coop_service._generation)
	elif _coop_busy and Time.get_ticks_msec() > _coop_deadline:
		_state_failed.rpc(_coop_service._generation)
		_state_failed(_coop_service._generation)

func _coop_left(_peer: int) -> void:
	if (_coop_busy or _invitation_pending) and multiplayer.is_server():
		_state_failed.rpc(_coop_service._generation)
		_state_failed(_coop_service._generation)

@rpc("authority", "call_remote", "reliable")
func _state_failed(generation: String) -> void:
	if generation == _coop_service._generation: _coop_failed = true

func coop_red_commit(token: String, donor: String, requester: int) -> void:
	if _coop_receipts.has(token): return
	_has_consumed_red_elixir = true
	_coop_revision += 1
	_coop_receipts[token] = donor
	_red_feedback[token] = requester

func coop_red_released(token: String) -> void:
	var actor: int = int(_red_feedback.get(token, 0))
	_red_feedback.erase(token)
	if actor == multiplayer.get_unique_id() and not _coop_invalid():
		Util.multiple_messages(["Thank you.", "...", "This is wonderful...", "NPC_ACOLYTE_SULFUR_THANKS"], true, [event_go_to_sulfur, event_offer_shop], [L10n.tr_msg("Yes"), tr("Not now")])

func coop_state() -> Dictionary:
	var data: Dictionary = {}
	save_vars(data)
	data["moved"] = _coop_moved
	data["revision"] = _coop_revision
	data["enabled"] = process_mode != Node.PROCESS_MODE_DISABLED
	return data

func coop_apply_state(data: Dictionary) -> void:
	FS.load_if_exists(self, data, ["_talked_to_times", "_has_consumed_red_elixir", "_has_gone_to_sulfur"])
	FS.load_shop_limits(_shop_items, data)
	if event_shop: event_shop.shop_items = _shop_items
	_coop_receipts = data.get("_coop_red_receipts", {}).duplicate(true)
	_coop_revision = int(data.get("revision", 0))
	_coop_moved = bool(data.get("moved", false))
	if _coop_moved and is_instance_valid(cultist_permanent_location): global_position = cultist_permanent_location.global_position
	# Original scene_loaded hides the workshop NPC on a later visit after red
	# handoff, but live handoff leaves him there for Not now / invitation. The
	# flags alone cannot distinguish these two author states; copy actual pose.
	if bool(data.get("enabled", true)): Util.enable(self)
	else: Util.disable(self)

func save_vars(data):
	super(data)
	data["_coop_red_receipts"] = _coop_receipts.duplicate(true)
	if is_instance_valid(_coop_world) and _coop_world.scene_file_path != "res://scenes/sewer/sewer2.tscn":
		var cached = _get_sewer2_acolyte_data()
		if not cached.is_empty(): cached["_coop_red_receipts"] = _coop_receipts.duplicate(true)

func load_vars(data):
	super(data)
	var stored = data
	if is_instance_valid(_coop_world) and _coop_world.scene_file_path != "res://scenes/sewer/sewer2.tscn":
		var cached = _get_sewer2_acolyte_data()
		if not cached.is_empty(): stored = cached
	_coop_receipts = stored.get("_coop_red_receipts", {}).duplicate(true)
	_coop_busy = false
	_coop_failed = false
	_coop_waiting.clear()
	_red_feedback.clear()
	_invitation_pending = false

func on_checkpoint_restored() -> void:
	_coop_busy = false
	_coop_waiting.clear()
	_red_feedback.clear()
	_invitation_pending = false

# PRIVATE opt-in observation only; never guards the original multiplayer call.
var _batch_native_poll_seen := {}
func _batch_native_detached_poll(stage: String) -> void:
	if not "--batch-native-diagnostics" in OS.get_cmdline_user_args() or is_inside_tree(): return
	if _batch_native_poll_seen.has(stage): return
	_batch_native_poll_seen[stage] = true
	print("BATCH_NATIVE_DIAG ACOLYTE_NPC ", stage, " source_id=", get_instance_id(), " source_inside=", is_inside_tree(), " world_valid=", is_instance_valid(_coop_world), " world_inside=", _coop_world.is_inside_tree() if is_instance_valid(_coop_world) else false, " cached_world_same=", _coop_world == Util.World(), " failed=", _coop_failed, " ms=", Time.get_ticks_msec())
