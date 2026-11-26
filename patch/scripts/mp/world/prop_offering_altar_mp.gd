extends "res://scripts/props/prop_offering_altar.gd"
const Readiness = preload("res://scripts/coop/world_readiness.gd")
const Transactions = preload("res://scripts/coop/offering_transactions.gd")
const Slot = preload("res://scripts/coop/offering_slot.gd")
const ITEMS := ["homunculus1", "homunculus2", "homunculus3"]
var _session: Node
var _began_online := false
var _world: Node
var _placed: Array = [-1, -1, -1]
var _receipts: Array = [{}, {}, {}]
var _services: Array = []
var _sources: Array = []
var _done := false
var _failed := false
var _sequence := ""
var _sequence_elapsed := 0.0
var _sequence_waiting: Array = []

func _ready() -> void:
	super()
	_session = get_node_or_null("/root/MPSession")
	if _session == null or not _session.is_online(): return
	_began_online = true
	_world = get_parent()
	while _world != null and not _world is Scene: _world = _world.get_parent()
	add_to_group("Persist")
	add_to_group("CoopNarrativeSequences")
	multiplayer.peer_disconnected.connect(_peer_left)
	multiplayer.server_disconnected.connect(func():
		if _sequence != "": _failed = true
	)
	for index in range(3):
		var source = Slot.new()
		source.name = "CoopOfferingSlot"
		source.altar = self
		source.slot = index
		altar_spawn[index].add_child(source)
		_sources.append(source)
		var service = Transactions.install_slot(_session, index)
		_services.append(service)
		service.bind_generator(source)

func mp_syncs_itself() -> bool: return true
func is_busy() -> bool: return _failed or _sequence != ""
func has_active_transactions() -> bool: return _sequence != "" and not _failed
func requires_checkpoint() -> bool: return _failed
func can_restore_checkpoint() -> bool: return _failed or _sequence == ""

func try_place(slot: int) -> void:
	if _failed: return
	if _began_online and (not is_instance_valid(_session) or not _session.is_online()): return
	if is_instance_valid(_session) and bool(_session.get("_host_lost")): return
	if not _began_online: super(slot); return
	if slot < 0 or slot >= 3 or not Readiness.ready(_session, _world): return
	_services[slot].request_install(_sources[slot])

func available_items() -> Array:
	var items: Array = []
	for index in range(3):
		if index not in _placed: items.append(ITEMS[index])
	return items

func apply_offering(slot: int, item_name: String, token: String, donor: String) -> void:
	if _receipts[slot].has(token): return
	var index := ITEMS.find(item_name)
	if index < 0 or _placed[slot] >= 0 or index in _placed:
		_failed = true
		return
	_placed[slot] = index
	_receipts[slot][token] = {"item": item_name, "donor": donor}
	_apply_placed_pose()
	if not _done and has_offering.all(func(placed): return placed):
		_sequence = token
		_sequence_elapsed = 0.0
		if multiplayer.is_server():
			_sequence_waiting = _session.peers_in_scene().duplicate()
			_sequence_waiting.append(1)
		validate()

func validate() -> void:
	if _done: return
	if not has_offering.all(func(placed): return placed): return
	_done = true
	# Original defeat reward, two-second statue break, then two-second cry.
	super()

func _offering_sequence_context() -> String: return _sequence

func _offering_sequence_finished(context: String) -> void:
	if context != _sequence or _sequence == "" or _failed or not is_instance_valid(_world) or _world != Util.World(): return
	if not is_instance_valid(_session) or not _session.is_online(): return
	if multiplayer.is_server(): _finish_peer(1, _sequence)
	else: _finished.rpc_id(1, _sequence)

func _process(delta: float) -> void:
	if _sequence == "" or _failed or not is_instance_valid(_session) or not _session.is_online(): return
	# This node and the original Util.timer chain pause together. A long menu
	# pause must not count as a missing authored completion on resume.
	_sequence_elapsed += delta
	if multiplayer.is_server() and _sequence_elapsed > 60.0:
		# Missing completion never counts as success and must not prevent recovery.
		_uncertain.rpc(_sequence)
		_uncertain(_sequence)

@rpc("any_peer", "call_remote", "reliable")
func _finished(token: String) -> void:
	if multiplayer.is_server(): _finish_peer(multiplayer.get_remote_sender_id(), token)

func _finish_peer(peer: int, token: String) -> void:
	if token != _sequence or peer not in _sequence_waiting or _failed: return
	_sequence_waiting.erase(peer)
	if _sequence_waiting.is_empty():
		_settled.rpc(token)
		_settled(token)

@rpc("authority", "call_remote", "reliable")
func _settled(token: String) -> void:
	if token == _sequence and not _failed: _sequence = ""

func _peer_left(_peer: int) -> void:
	if _sequence == "" or not multiplayer.is_server(): return
	_uncertain.rpc(_sequence)
	_uncertain(_sequence)

@rpc("authority", "call_remote", "reliable")
func _uncertain(token: String) -> void:
	if token == _sequence: _failed = true

func _apply_placed_pose() -> void:
	for model in homunculus:
		if is_instance_valid(model): model.hide()
	for slot in range(3):
		var index: int = _placed[slot]
		has_offering[slot] = index >= 0
		if index >= 0 and is_instance_valid(homunculus[index]):
			homunculus[index].global_position = altar_spawn[slot].global_position
			homunculus[index].show()

func _completed_pose() -> void:
	# Restore only stable geometry; never rerun the reward, audio or destruction.
	if is_instance_valid(sound_ambience): sound_ambience.stop()
	if is_instance_valid(madness): FS.safe_free(madness)
	if is_instance_valid(statue_god): statue_god.hide()
	if is_instance_valid(seed): Util.enable(seed)
	for model in homunculus:
		if is_instance_valid(model): model.hide()

# Godot JSON represents saved integers as floats. Check the original value
# before converting, including for single-slot snapshots received on rejoin.
func _slot_index(value: Variant) -> int:
	if (value is int or value is float) and value >= -1 and value < ITEMS.size() and value == int(value):
		return int(value)
	return -2

func apply_slot_snapshot(slot: int, data: Dictionary) -> void:
	# A reconnect cannot replace an unfinished live defeat with its final pose.
	if str(data.get("sequence", "")) != "":
		_failed = true
		return
	var index := _slot_index(data.get("placed", -1))
	var receipts = data.get("receipts", {})
	if slot < 0 or slot >= _placed.size() or index < -1 or not receipts is Dictionary:
		_failed = true
		return
	for other in range(3):
		if other != slot and index >= 0 and _placed[other] == index:
			_failed = true
			return
	_placed[slot] = index
	_receipts[slot] = receipts.duplicate(true)
	_apply_placed_pose()
	if has_offering.all(func(placed): return placed):
		_done = true
		_completed_pose()

func save_vars(data: Dictionary) -> void:
	data["_coop_offering_placed"] = _placed.duplicate()
	data["_coop_offering_receipts"] = _receipts.duplicate(true)

func load_vars(data: Dictionary) -> void:
	var placed = data.get("_coop_offering_placed", [-1, -1, -1])
	var receipts = data.get("_coop_offering_receipts", [{}, {}, {}])
	if not placed is Array or placed.size() != 3 or not receipts is Array or receipts.size() != 3:
		_failed = true
		return
	var normalized: Array = []
	for value in placed:
		var index := _slot_index(value)
		if index < -1 or (index >= 0 and index in normalized):
			_failed = true
			return
		normalized.append(index)
	for row in receipts:
		if not row is Dictionary:
			_failed = true
			return
	_placed = normalized
	_receipts = receipts.duplicate(true)
	_sequence = ""
	_sequence_waiting.clear()
	_failed = false
	_done = -1 not in normalized
	_apply_placed_pose()
	if _done: _completed_pose()

func on_checkpoint_restored() -> void:
	_sequence = ""
	_sequence_waiting.clear()
	# load_vars supplied the validated world state; each service resets its escrow.

