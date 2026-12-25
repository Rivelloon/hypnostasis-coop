





















extends Node

signal headers_changed
signal player_state_restored(peer: int)
const CheckpointStore = preload("res://scripts/coop/checkpoint_store.gd")
const CheckpointValidation = preload("res://scripts/coop/checkpoint_validation.gd")
const SAVE_SCHEMA := 3
const TeamWallet = preload("res://scripts/coop/team_wallet.gd")
const PurchaseCoordinator = preload("res://scripts/coop/purchase_coordinator.gd")
const AbyssTruth = preload("res://scripts/coop/abyss_truth_sequence.gd")
const Judgement = preload("res://scripts/coop/judgement_sequence.gd")
const WaterMachine = preload("res://scripts/coop/water_machine_transactions.gd")
const CHECKPOINT_SLOT := -2
const MAX_PACKED_BYTES := 16 * 1024 * 1024
const MAX_UNPACKED_BYTES := 32 * 1024 * 1024
var _hold_gid: int = -1
var _was_paused: bool = false
var _held_player: Node
var _was_frozen: bool = false
var _load_id: String = ""
var _load_waiting: Dictionary = {}
var _local_load_ready: bool = false
var _pending_receipts: Dictionary = {}
var _pending_narrative: Dictionary = {}
var _pending_owl_return: Dictionary = {}
var _pending_campaign_narrative: Dictionary = {}
var _pending_wallet_player: Dictionary = {}
var _pending_wallet_campaign: Dictionary = {}
var _has_pending_receipts: bool = false
var _disconnected_ids: Dictionary = {}
var _membership_campaign := ""
var _campaign_members: Dictionary = {}
var _join_wait_peers: Dictionary = {}
var _restore_body: Dictionary = {}
var _load_preparing: bool = false
var _prepare_backup: Dictionary = {}
var _ready_notify_pending: bool = false
var _ready_notify_accum: float = 0.0
var _notified_player: Node
var _load_releasing := false
var _release_waiting: Dictionary = {}
var _release_members: Dictionary = {}
var _release_pending := ""
var _release_world: WeakRef
var _release_retry := 0.0
var _last_sealed_load := ""
var _failed_load := false
var _release_deadline := 0


const GATHER_TIMEOUT: = 5.0
var _altar_source: WeakRef
const LOAD_TIMEOUT_MS := 180000
var _load_deadline := 0
const ID_PATH: = "user://mp_player_id.txt"


var temp_slot: = 1000000 + OS.get_process_id()



var player_id: = ""


var legacy_id: = ""
var last_slot: = -1
var _session: Node
var _prefix: = "user://mp_save"


var _peer_ids: = {}
var _peer_legacy: = {}
var _known_parts: = {}
var _owed: = {}
var _late: Array[int] = []
var _gathers: = {}
var _next_gather: = 1


var _headers: Array = []
var _save_done: Callable
var _save_ticket: = 0




var _part_sent_at: = -1.0
const PART_HOLD_LIMIT: = GATHER_TIMEOUT + 3.0

func _ready() -> void :
	process_mode = Node.PROCESS_MODE_ALWAYS
	_session = get_parent()
	add_to_group("CoopInventoryTransactions")
	var args: = OS.get_cmdline_user_args() + OS.get_cmdline_args()
	for a in args:
		if a.begins_with("--mp-player-id="):
			player_id = a.get_slice("=", 1)
		elif a.begins_with("--mp-legacy-id="):
			legacy_id = a.get_slice("=", 1)
		elif a.begins_with("--mp-save-prefix="):
			_prefix = a.get_slice("=", 1)
	if player_id == "":
		var steam_id: = _steam_id()
		if steam_id != 0:
			player_id = "steam:%d" % steam_id
			legacy_id = _read_id_file()
		else:
			player_id = _load_or_make_id()
	_headers.resize(G.NUM_SAVE_SLOTS)
	_headers.fill("")
	multiplayer.connected_to_server.connect( func(): _hello.rpc_id(1, player_id, legacy_id))
	multiplayer.peer_disconnected.connect(_peer_left)
	multiplayer.server_disconnected.connect(_server_left)
	multiplayer.peer_connected.connect(func(_id):
		if _is_host() and not _gathers.is_empty():
			_abort_save(int(_gathers.keys()[0]), "roster_changed")
	)
	print("MPSaves: player id %s%s" % [player_id, " (was %s)" % legacy_id if legacy_id != "" else ""])

func _steam_id() -> int:
	var sw: = get_node_or_null("/root/Steamworks")
	if sw == null or sw._steam == null:
		return 0
	return int(sw._steam.getSteamID())

func _read_id_file() -> String:
	if FileAccess.file_exists(ID_PATH):
		return FileAccess.get_file_as_string(ID_PATH).strip_edges()
	return ""

func _load_or_make_id() -> String:
	var s: = _read_id_file()
	if s != "":
		return s
	var id: = "%08x%08x" % [randi(), randi()]
	var f: = FileAccess.open(ID_PATH, FileAccess.WRITE)
	if f:
		f.store_string(id)
	return id

func mp_path(slot: int) -> String:
	return _prefix + "__checkpoint.save" if slot == CHECKPOINT_SLOT else "%s%d.save" % [_prefix, slot]

func _is_host() -> bool:
	return not _session.is_online() or multiplayer.is_server()

func can_load() -> bool:
	return _is_host()






func headers() -> Array:
	return _local_headers() if _is_host() else _headers

func refresh_headers() -> void :
	if not _is_host():
		_session.host_rpc(self, "_req_headers")

func _local_headers() -> Array:
	var out: Array = []
	for slot in G.NUM_SAVE_SLOTS:
		var body := _read_body(slot)
		out.append(str(body.get("header", "")))
	return out

func loadable(slot: int) -> bool:
	return not _read_body(slot).is_empty()

@rpc("any_peer", "call_remote", "reliable")
func _req_headers() -> void :
	if multiplayer.is_server():
		_headers_reply.rpc_id(multiplayer.get_remote_sender_id(), _local_headers())

@rpc("authority", "call_remote", "reliable")
func _headers_reply(h: Array) -> void :
	_headers = h
	headers_changed.emit()






var _remote_altar_origin: WeakRef

func set_remote_altar_source(circle: Node, origin: Node) -> void:
	_altar_source = weakref(circle)
	_remote_altar_origin = weakref(origin)

func set_altar_source(circle: Node) -> void:
	_remote_altar_origin = null
	_altar_source = weakref(circle)

func _remote_origin_path(altar: String) -> String:
	var origin = _remote_altar_origin.get_ref() if _remote_altar_origin != null else null
	if altar.is_empty() or altar != altar_source_path() or origin == null or Util.World() == null or not Util.World().is_ancestor_of(origin): return ""
	return str(Util.World().get_path_to(origin))

func altar_source_path() -> String:
	var circle = _altar_source.get_ref() if _altar_source != null else null
	if circle == null or Util.World() == null or not Util.World().is_ancestor_of(circle): return ""
	return str(Util.World().get_path_to(circle))

func _life() -> Node: return _session.get_node("PartyLife")

func save(slot: int, done: Callable, altar: String = "") -> void :
	var origin := _remote_origin_path(altar)
	if _is_host():
		_host_save(slot, done, altar, multiplayer.get_unique_id() if _session.is_online() else 1, origin)
		return
	if not _session.host_in_my_scene():
		done.call("", "arriving")
		return
	if _save_done.is_valid():
		done.call("", "busy")
		return
	_save_ticket += 1
	var ticket: = _save_ticket
	_save_done = done
	_session.host_rpc(self, "_req_save", [slot, ticket, altar, origin])
	get_tree().create_timer(GATHER_TIMEOUT + 5.0).timeout.connect( func():
		if _save_ticket == ticket and _save_done.is_valid():
			print("MPSaves: the host never answered the save")
			var d: = _save_done
			_save_done = Callable()
			d.call("", "timeout")
	)

@rpc("any_peer", "call_remote", "reliable")
func _req_save(slot: int, ticket: int, altar: String = "", origin: String = "") -> void :
	if not multiplayer.is_server():
		return
	var from: = multiplayer.get_remote_sender_id()
	print("MPSaves: peer %d asks to save in slot %d" % [from, slot])
	_host_save(slot, func(header: String, error: String):
		if from in multiplayer.get_peers(): _save_reply.rpc_id(from, ticket, header, error)
	, altar, from, origin)

@rpc("authority", "call_remote", "reliable")
func _save_reply(ticket: int, header: String, error: String) -> void :
	if ticket != _save_ticket: return
	_save_ticket += 1
	if _save_done.is_valid():
		var d: = _save_done
		_save_done = Callable()
		d.call(header, error)

func _host_save(slot: int, done: Callable, altar: String = "", actor: int = 1, origin: String = "") -> void:
	if slot != CHECKPOINT_SLOT and (slot < 0 or slot >= G.NUM_SAVE_SLOTS):
		done.call("", "invalid_slot")
		return
	if saving() or not _load_id.is_empty():
		done.call("", "busy")
		return
	if _travel_busy() or _anyone_arriving() or not _join_wait_peers.is_empty():
		done.call("", "arriving")
		return
	if not missing_members().is_empty():
		done.call("", "member_absent")
		return
	var altar_context: Dictionary = {}
	if not altar.is_empty():
		altar_context = _life().altar_context(actor, altar, origin)
		if altar_context.is_empty():
			done.call("", "altar_unavailable")
			return
	if (_anyone_down() and altar_context.get("revivals", {}).is_empty()) or Util.World() == null:
		done.call("", "down")
		return
	# The author intentionally omits scene state for unfinished areas.
	# Reject before temp snapshots can mix the old world with new inventory.
	if Util.World().in_development:
		done.call("", "unsupported_scene")
		return
	if _inventory_busy():
		done.call("", "inventory_busy")
		return
	if not _shared().ready_for_checkpoint():
		done.call("", "equipment_pending")
		return
	var peers: Array = _session.peers_in_scene() if _session.is_online() else []
	var roster: Dictionary = {}
	for peer in peers:
		var pid: String = player_id_for_peer(peer)
		if pid.is_empty():
			done.call("", "unidentified_player")
			return
		roster[peer] = pid
	var gid: int = _next_gather
	_next_gather += 1
	_gathers[gid] = {"slot": slot, "parts": {}, "waiting": peers.duplicate(),
		"asked": peers.duplicate(), "roster": roster, "done": done,
		"world": Util.World(), "scene": Util.World().scene_file_path, "phase": "freeze", "altar": altar_context}
	_hold_begin(gid)
	for peer in peers:
		if not altar_context.get("revivals", {}).is_empty():
			_freeze_for_altar_save.rpc_id(peer, gid, Util.World().scene_file_path)
		else:
			_freeze_for_save.rpc_id(peer, gid, Util.World().scene_file_path)
	get_tree().create_timer(GATHER_TIMEOUT, true).timeout.connect(func():
		if _gathers.has(gid): _abort_save(gid, "timeout")
	)
	if peers.is_empty():
		_begin_capture.call_deferred(gid)

func missing_members() -> Array[String]:
	var missing: Array[String] = []
	if _membership_campaign.is_empty() or _membership_campaign != _current_campaign(): return missing
	var present: Array = _peer_ids.values() if _session.is_online() else []
	present.append(player_id)
	for pid in _campaign_members:
		if str(pid) not in present: missing.append(str(pid))
	return missing

func _anyone_down() -> bool:
	var p: = Util.Player()
	if p == null or p._dead:
		return true
	if _session.is_online():
		var remotes: Dictionary = _session.get_remote_players()
		for id in _session.peers_in_scene():
			var r: Node = remotes.get(id)
			if r and r.is_dead():
				return true
	return false





func _anyone_arriving() -> bool:
	if not _session.is_online():
		return false
	var here: Array[int] = _session.peers_in_scene()
	for id in multiplayer.get_peers():
		if id not in here:
			return true
	return false


func part_pending() -> bool:
	return _hold_gid >= 0

func saving() -> bool:
	return _hold_gid >= 0 or not _gathers.is_empty()

## A failed committed load is an unresolved checkpoint, not a running save.
## Existing recovery/admission guards can then permit a complete rewind and
## a known returning member without allowing ordinary play or fresh admission.
func is_busy() -> bool: return _failed_load
func requires_checkpoint() -> bool: return _failed_load
func has_active_transactions() -> bool:
	return not _load_id.is_empty() or not _gathers.is_empty() or _hold_gid > 0
func can_restore_checkpoint() -> bool:
	return _failed_load and not has_active_transactions() and Util.World() != null and Util.World().is_node_ready()
func on_checkpoint_restored() -> void:
	# Called only by the completed whole-cohort load, never by failure/retry.
	# Do not clear the root release protocol's pending/sealed state here.
	_failed_load = false

func hold_failed_world() -> void:
	if not _failed_load or not _load_id.is_empty(): return
	var barrier = _session.get_node_or_null("SceneBarrier")
	if barrier != null and (barrier.is_waiting() or not str(barrier._context).is_empty()):
		# This is synchronous: cancellation must not expose a gameplay frame.
		barrier._cancel()
	_session.cancel_group_load()
	var scene = get_tree().current_scene
	var script = scene.get_script() if scene != null else null
	var authorized_loader: bool = script != null and script.resource_path == "res://scripts/vgui/loading.gd"
	# A committed original FS load may still be inside the author's pausable
	# Loading Control. Let that loader reach World, then hold the World instead.
	get_tree().paused = not authorized_loader

@rpc("authority", "call_remote", "reliable")
func _req_part(gid: int) -> void:
	if _hold_gid != gid:
		_part_reply.rpc_id(1, gid, player_id, PackedByteArray())
		return
	var part: Dictionary = _player_part()
	_part_reply.rpc_id(1, gid, player_id, _pack(part))

@rpc("authority", "call_remote", "reliable")
func _net_gather_done(gid: int) -> void:
	_hold_end(gid)

@rpc("any_peer", "call_remote", "reliable")
func _part_reply(gid: int, pid: String, packed: PackedByteArray) -> void:
	if not multiplayer.is_server() or not _gathers.has(gid):
		return
	var g: Dictionary = _gathers[gid]
	var from: int = multiplayer.get_remote_sender_id()
	if g.phase != "capture" or not from in g.waiting:
		return
	var part: Dictionary = _unpack(packed)
	if pid != str(g.roster.get(from, "")) or not _valid_part(part, g.scene):
		_abort_save(gid, "invalid_player_part")
		return
	g.parts[pid] = part
	g.waiting.erase(from)
	if g.waiting.is_empty():
		_finish_save(gid)

func _finish_save(gid: int) -> void:
	if not _gathers.has(gid):
		return
	var g: Dictionary = _gathers[gid]
	if not g.waiting.is_empty() or g.phase != "capture":
		_abort_save(gid, "incomplete_snapshot")
		return
	var altar: Dictionary = g.get("altar", {})
	var reviving: bool = not altar.get("revivals", {}).is_empty()
	if reviving:
		var current = _life().altar_context(int(altar.actor), str(altar.path), str(altar.get("origin", "")))
		if current.is_empty() or current.revivals.keys() != altar.revivals.keys():
			_abort_save(gid, "altar_unavailable")
			return
	if not is_instance_valid(g.world) or g.world != Util.World() or _anyone_arriving() or (_anyone_down() and not reviving):
		_abort_save(gid, "world_changed")
		return
	if _session.is_online() and multiplayer.get_peers().size() != g.roster.size():
		_abort_save(gid, "roster_changed")
		return
	var files: Dictionary = _stock_save()
	var host_part: Dictionary = _player_part(files)
	if not _valid_files(files, true) or not _valid_part(host_part, g.scene):
		_abort_save(gid, "host_snapshot_failed")
		return
	var players: Dictionary = g.parts.duplicate(true)
	players[player_id] = host_part
	if reviving and not _life().prepare_saved_revivals(players, altar):
		_abort_save(gid, "invalid_player_part")
		return
	if reviving:
		files.data = _data_with_player(files.data, Util.get_simple_filename(Util.World()), str(Util.Player().get_path()), players[player_id], false)
	var lines: PackedStringArray = files.data.split("\n")
	var body: Dictionary = {"schema": SAVE_SCHEMA, "game_version": FS.get_version_tag(),
		"header": lines[1], "snapshot_id": "%s-%d-%d" % [player_id, Time.get_ticks_usec(), gid],
		"host_id": player_id, "host": files, "scene": g.scene,
		"host_scene_key": Util.get_simple_filename(Util.World()),
		"host_player_path": str(Util.Player().get_path()), "players": players,
		"reward_ledger": _shared().serialize_ledger(),
		"owl_return": _session.get_node("TravelCoordinator").owl_return_checkpoint(),
		"team_wallet": _wallet().serialize_campaign(),
		"narrative_campaign": _journal().serialize_campaign() if _journal() != null else {}}
	if not _valid_body(body) or not CheckpointStore.write(mp_path(g.slot), body, _valid_body):
		_abort_save(gid, "write_failed")
		return
	_known_parts = players.duplicate(true)
	last_slot = g.slot
	var done: Callable = g.done
	_release_gather(gid)
	headers_changed.emit()
	if reviving:
		# Commit the revived snapshot first. No live revival exists on a failed write.
		# Loading uses the existing all-member prepare/commit/release protocol.
		_revival_committed.rpc()
		if not load_slot(int(g.slot)):
			hold_failed_world()
			done.call("", "revival_restore")
			return
	done.call(FS.FormatSaveHeader(lines[1]), "")

@rpc("authority", "call_local", "reliable")
func _revival_committed() -> void:
	# Durable revived snapshot now owns recovery, even if load preparation fails.
	# Mark every peer before sending its load payload so no client resumes alone.
	_failed_load = true
	hold_failed_world()

func _stock_save() -> Dictionary:
	var prev: int = FS.current_save_slot
	_clear_temp()
	var header: String = FS.SaveGame(temp_slot)
	FS.current_save_slot = prev
	var files: = _read_temp()
	_clear_temp()
	if header == "" or not files.has("data") or not CheckpointValidation.captured_files(files, Util.Player()):
		return {}
	CheckpointValidation.preserve_weapon_magazines(files, Util.Player())
	return files




func _player_part(files: Dictionary = {}) -> Dictionary:
	var p = Util.Player()
	if p == null or not p.is_inside_tree() or Util.World() == null:
		return {}
	if files.is_empty(): files = _stock_save()
	if not _valid_files(files, true): return {}
	var inventory_files: Dictionary = {}
	for key in files:
		if key != "data": inventory_files[key] = files[key]
	var node: Dictionary = {}
	p.save_vars(node)
	FS.save_default(p, node)
	# A downed member can only be saved as an altar revival. Compute the
	# half-health basis on the owning player, before snapshot assembly.
	var cap: float = p.get_base_max_health() if p._dead and p._is_mutilated else p.MAX_HEALTH
	return {"player": _parse_json(JSON.stringify(node)), "max_health": cap,
		"files": inventory_files, "difficulty": int(Util.difficulty()),
		"scene": Util.World().scene_file_path,
		"receipts": _shared().export_player_receipts(),
		"wallet_receipts": _wallet().serialize_player(),
		"narrative": _journal().serialize_player() if _journal() != null else {}}

func load_slot(slot: int) -> bool:
	if not _is_host() or saving() or not _load_id.is_empty() or _travel_busy(true): return false
	var body: Dictionary = _read_body(slot)
	if body.is_empty() or body.host_id != player_id: return false
	var compatibility_error: String = AbyssTruth.checkpoint_error(body.host)
	if compatibility_error.is_empty(): compatibility_error = Judgement.checkpoint_error(body.host)
	if compatibility_error.is_empty(): compatibility_error = WaterMachine.checkpoint_error(body.host)
	if not compatibility_error.is_empty():
		Util.simple_message(compatibility_error)
		return false
	if _session.is_online():
		for peer in multiplayer.get_peers():
			if not body.players.has(player_id_for_peer(peer)):
				Util.simple_message("此存档不包含所有在线队员。请缺少记录的队员先退出，整队读回后再加入。" if TranslationServer.get_locale().begins_with("zh") else "This checkpoint has no state for every connected player. Rejoin after loading it.")
				return false
	# Every application of a checkpoint is a fresh cohort, even the same slot.
	_reset_load_release()
	_load_id = "%s:load:%d:%d" % [body.snapshot_id, Time.get_ticks_usec(), randi()]
	_prepare_backup = {"cohort": _load_id, "last_slot": last_slot, "known_parts": _known_parts, "restore_body": _restore_body}
	_local_load_ready = false
	_restore_body = body
	_known_parts = body.players.duplicate(true)
	_pending_receipts = body.players[player_id].receipts
	_pending_narrative = body.players[player_id].get("narrative", {})
	_pending_wallet_player = body.players[player_id].wallet_receipts
	_has_pending_receipts = true
	_load_waiting.clear()
	_load_preparing = true
	_hold_begin(0)
	if not _write_temp(body.host):
		_fail_group_load("Could not write the checkpoint's temporary files.")
		return false
	if _session.is_online():
		for peer in multiplayer.get_peers():
			var pid: String = player_id_for_peer(peer)
			var part: Dictionary = body.players[pid]
			_load_waiting[peer] = true
			_hand_part(peer, body)
	last_slot = slot
	if _load_waiting.is_empty(): _commit_group_load.call_deferred()
	var expected_id: String = _load_id
	get_tree().create_timer(GATHER_TIMEOUT, true).timeout.connect(func():
		if _load_preparing and _load_id == expected_id: _fail_group_load("Checkpoint preparation timed out.")
	)
	return true

func _read_body(slot: int) -> Dictionary:
	if slot != CHECKPOINT_SLOT and (slot < 0 or slot >= G.NUM_SAVE_SLOTS): return {}
	for path in [mp_path(slot), mp_path(slot) + ".bak"]:
		var body: Dictionary = CheckpointStore.read_one(path)
		if _valid_body(body): return body
	return {}

# Called once per authenticated Steam account, after Steam initialization.
func saved_rune_awards(account: String) -> Dictionary:
	return _saved_team_awards(account, preload("res://scripts/coop/rune_achievements.gd"))

func saved_elixir_awards(account: String) -> Dictionary:
	return _saved_team_awards(account, preload("res://scripts/coop/elixir_achievements.gd"))

func _saved_team_awards(account: String, awards: Script) -> Dictionary:
	var found := {}
	var slots := range(G.NUM_SAVE_SLOTS)
	slots.append(CHECKPOINT_SLOT)
	for slot in slots:
		var body := _read_body(slot)
		if not body.is_empty() and body.players.has(account):
			found.merge(awards.from_checkpoint(body))
			if found.size() == awards.IDS.size(): break
	return found

func _hand_part(peer: int, body: Dictionary = {}) -> void:
	# Never splice an old personal inventory into a newer live world.
	if body.is_empty(): return
	var pid: String = player_id_for_peer(peer)
	if not body.players.has(pid): return
	var part: Dictionary = body.players[pid]
	var files: Dictionary = part.files.duplicate(true)
	files["data"] = _data_with_player(body.host.data, body.host_scene_key, body.host_player_path, part, false)
	_load_part.rpc_id(peer, _pack({"files": files, "receipts": part.receipts,
		"wallet_receipts": part.wallet_receipts, "team_wallet": body.team_wallet,
		"owl_return": body.get("owl_return", {}),
		"narrative": part.get("narrative", {}), "narrative_campaign": body.get("narrative_campaign", {}),
		"snapshot_id": _load_id, "scene": body.scene}), false)

func _data_with_player(data: String, key: String, player_path: String, part: Dictionary, strip_position: bool) -> String:
	var lines: PackedStringArray = data.split("\n")
	var world = _parse_json(lines[3])
	var entry: Dictionary = (part.get("player", {}) as Dictionary).duplicate()
	if strip_position:
		for k in ["pos_x", "pos_y", "pos_z", "rot_x", "rot_y", "rot_z"]:
			entry.erase(k)
	entry["path"] = player_path
	if world is Dictionary and world.has(key):
		var state: Array = world[key]["state"]
		var at: = -1
		for i in state.size():
			if state[i] is Dictionary and str(state[i].get("path", "")) == player_path:
				at = i
				break
		if at >= 0:
			state[at] = entry
		else:
			state.append(entry)
		lines[3] = JSON.stringify(world)
	return "\n".join(lines)

@rpc("authority", "call_remote", "reliable")
func _load_part(packed: PackedByteArray, _near_host: bool) -> void:
	var payload: Dictionary = _unpack(packed)
	if _transactions_busy(true) or not TeamWallet.valid(payload.get("team_wallet", {})) or not PurchaseCoordinator.valid_player(payload.get("wallet_receipts", {})):
		_load_error.rpc_id(1, str(payload.get("snapshot_id", "")), "An inventory transaction is active or the wallet snapshot is invalid.")
		return
	if not payload.get("files") is Dictionary or not _valid_files(payload.files, true) or not payload.get("receipts") is Dictionary:
		_load_error.rpc_id(1, str(payload.get("snapshot_id", "")), "Invalid checkpoint payload")
		return
	var compatibility_error: String = AbyssTruth.checkpoint_error(payload.files)
	if compatibility_error.is_empty(): compatibility_error = Judgement.checkpoint_error(payload.files)
	if compatibility_error.is_empty(): compatibility_error = WaterMachine.checkpoint_error(payload.files)
	if not compatibility_error.is_empty():
		_load_error.rpc_id(1, str(payload.get("snapshot_id", "")), compatibility_error)
		return
	_reset_load_release()
	_load_id = str(payload.get("snapshot_id", ""))
	_pending_receipts = payload.receipts
	_pending_narrative = payload.get("narrative", {})
	_pending_campaign_narrative = payload.get("narrative_campaign", {})
	_pending_owl_return = payload.get("owl_return", {})
	_pending_wallet_campaign = payload.team_wallet
	_pending_wallet_player = payload.wallet_receipts
	_has_pending_receipts = true
	_local_load_ready = false
	_hold_begin(0)
	if not _write_temp(payload.files):
		_load_error.rpc_id(1, _load_id, "Could not write checkpoint files")
		return
	_load_preparing = true
	_load_prepared.rpc_id(1, _load_id)

@rpc("authority", "call_remote", "reliable")
func _no_part() -> void:
	Util.simple_message("No matching co-op checkpoint exists for this player. Load a group checkpoint or start a new campaign.")

func _adopt_legacy(peer: int) -> void :
	var pid: String = _peer_ids.get(peer, "")
	var legacy: String = _peer_legacy.get(peer, "")
	if pid == "" or legacy == "" or legacy == pid:
		return
	var moved: = false
	for parts in [_known_parts, _owed]:
		if parts.has(legacy) and not parts.has(pid):
			parts[pid] = parts[legacy]
			parts.erase(legacy)
			moved = true
	if moved:
		print("MPSaves: player %s's part was saved under its old id %s" % [pid, legacy])



signal player_identified(peer: int, pid: String, legacy: String)

@rpc("any_peer", "call_remote", "reliable")
func _hello(pid: String, legacy: String = "") -> void:
	if not multiplayer.is_server(): return
	var from: int = multiplayer.get_remote_sender_id()
	var admission: Node = _session.get_node_or_null("CampaignAdmission")
	if admission == null or admission.bound_identity(from) != pid:
		_reject_join(from, "The player identity differs from the authenticated connection.")
		return
	var transport: MultiplayerPeer = multiplayer.multiplayer_peer
	if transport != null and transport.has_method("get_steam_id_for_peer_id"):
		var verified_steam_id: int = int(transport.call("get_steam_id_for_peer_id", from))
		var verified_pid: String = "steam:%d" % verified_steam_id
		if verified_steam_id <= 0 or pid != verified_pid:
			_reject_join(from, "The claimed Steam identity does not match this connection.")
			return
		pid = verified_pid
	if pid.is_empty() or pid.length() > 128 or pid == player_id:
		_reject_join(from, "The player identity is invalid or already connected.")
		return
	for peer in _peer_ids:
		if peer != from and _peer_ids[peer] == pid:
			_reject_join(from, "This player identity is already connected.")
			return
	if _peer_ids.get(from, "") == pid: return
	# Reconnecting after unsaved play requires an explicit team rewind, not an old
	# inventory silently combined with the world's current progress.
	_peer_ids[from] = pid
	_peer_legacy[from] = legacy
	player_identified.emit(from, pid, legacy)
	var returning: bool = is_campaign_member(pid) and (_disconnected_ids.has(pid) or _known_parts.has(pid))
	if not _membership_campaign.is_empty(): _campaign_members[pid] = true
	if returning and _load_id.is_empty():
		_join_wait_peers[from] = true
		_join_waiting.rpc_id(from)

func _current_campaign() -> String:
	var shared: Node = _session.get_node_or_null("SharedItems")
	return str(shared.serialize_ledger().get("campaign_id", "")) if shared != null and _is_host() else ""

func is_campaign_member(pid: String) -> bool:
	return not _membership_campaign.is_empty() and _membership_campaign == _current_campaign() and _campaign_members.has(pid)

func has_rejoin_checkpoint(pid: String, reserved: Array = []) -> bool:
	if not is_campaign_member(pid): return false
	var slots: Array = [last_slot, CHECKPOINT_SLOT]
	for slot in slots:
		var body: Dictionary = _read_body(int(slot))
		if body.is_empty() or body.host_id != player_id or str(body.reward_ledger.campaign_id) != _membership_campaign or not body.players.has(pid): continue
		if not AbyssTruth.checkpoint_error(body.host).is_empty(): continue
		if not Judgement.checkpoint_error(body.host).is_empty(): continue
		if not WaterMachine.checkpoint_error(body.host).is_empty(): continue
		var complete := true
		for other in reserved:
			if not body.players.has(other): complete = false
		for peer in multiplayer.get_peers():
			var other: String = player_id_for_peer(peer)
			if other.is_empty() or not body.players.has(other): complete = false; break
		if complete: return true
	return false

func _adopt_membership(campaign: String, members: Dictionary) -> void:
	# A successful whole-party rewind chooses one complete timeline, including
	# its roster. Unsaved future arrivals may retry only after this commit.
	_campaign_members.clear()
	_disconnected_ids.clear()
	_membership_campaign = campaign
	for pid in members: _campaign_members[str(pid)] = true

func reset_campaign(campaign: String, preserve_admission: bool = false) -> void:
	_session.get_node("SharedProgress").reset_campaign()
	_failed_load = false
	for gid in _gathers.keys(): _abort_save(int(gid), "new_campaign")
	_hold_end(_hold_gid)
	_reset_load_release()
	_load_id = ""
	_load_waiting.clear()
	_load_preparing = false
	_local_load_ready = false
	_has_pending_receipts = false
	_ready_notify_pending = false
	_notified_player = null
	_pending_receipts.clear()
	_pending_narrative.clear()
	_pending_campaign_narrative.clear()
	_pending_wallet_player.clear()
	_pending_wallet_campaign.clear()
	_pending_owl_return.clear()
	_restore_body.clear()
	_prepare_backup.clear()
	_known_parts.clear()
	_disconnected_ids.clear()
	_join_wait_peers.clear()
	_owed.clear()
	_late.clear()
	_campaign_members.clear()
	_membership_campaign = campaign
	if not campaign.is_empty():
		_campaign_members[player_id] = true
		for pid in _peer_ids.values(): _campaign_members[str(pid)] = true
	last_slot = -1
	_clear_temp()
	var admission: Node = _session.get_node_or_null("CampaignAdmission")
	if admission != null and not preserve_admission: admission.reset_campaign()

func _process(delta: float) -> void:
	if Util.Player() == null or not Util.Player().hud.save_screen.visible: _altar_source = null
	if _failed_load and _load_id.is_empty(): hold_failed_world()
	if _is_host() and not _load_id.is_empty() and not _load_preparing and _load_deadline > 0 and Time.get_ticks_msec() >= _load_deadline:
		_fail_group_load("Timed out waiting for the complete restored party. Restore the checkpoint again.")
		return
	if _session.is_online():
		_release_retry += delta
		if _load_releasing and _is_host():
			if Time.get_ticks_msec() > _release_deadline:
				_fail_group_load("Timed out waiting for every player to finish loading. Restore the party checkpoint.")
				return
			_finish_released_group()
			if _release_retry >= 1.0 and _load_releasing:
				_release_retry = 0.0
				for peer in _release_waiting: _load_finished.rpc_id(int(peer), _load_id)
		elif not _release_pending.is_empty() and _release_retry >= 1.0:
			_release_retry = 0.0
			_ack_actual_release()
	# Retransmit a ready notification if it preceded host scene/identity readiness.
	if _is_host() or not _ready_notify_pending or not _session.is_online(): return
	if not is_instance_valid(_notified_player) or _notified_player != Util.Player() or Util.World() == null: return
	_ready_notify_accum += delta
	if _ready_notify_accum >= 1.0:
		_ready_notify_accum = 0.0
		_restored.rpc_id(1, _load_id, Util.World().scene_file_path)

func _temp_files() -> Dictionary:
	var out: = {
		"data": "user://data%d.save" % temp_slot, 
		"inventory": "user://inventory%d.save" % temp_slot, 
	}
	for i in FS.STORAGE_PAGE_SAVE_FILES:
		out["storage%d" % i] = FS.storage_page_save_path(i, temp_slot)
	return out

func _read_temp() -> Dictionary:
	var out: = {}
	var files: = _temp_files()
	for k in files:
		if FileAccess.file_exists(files[k]):
			out[k] = FileAccess.get_file_as_string(files[k])
	return out

func _write_temp(parts: Dictionary) -> bool:
	if not _valid_files(parts, true): return false
	_clear_temp()
	var paths: Dictionary = _temp_files()
	for key in paths:
		var file := FileAccess.open(paths[key], FileAccess.WRITE)
		if file == null: return false
		file.store_string(str(parts.get(key, "")))
		file.flush()
		if file.get_error() != OK: return false
		file.close()
	return true

func _clear_temp() -> void :
	for path in _temp_files().values():
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)

static func _pack(data: Dictionary) -> PackedByteArray:
	var raw: PackedByteArray = JSON.stringify(data).to_utf8_buffer()
	if raw.size() > MAX_UNPACKED_BYTES: return PackedByteArray()
	var out := PackedByteArray()
	out.resize(4)
	out.encode_u32(0, raw.size())
	out.append_array(raw.compress(FileAccess.COMPRESSION_ZSTD))
	return out if out.size() <= MAX_PACKED_BYTES else PackedByteArray()

static func _unpack(bytes: PackedByteArray) -> Dictionary:
	if bytes.size() < 5 or bytes.size() > MAX_PACKED_BYTES: return {}
	var size: int = bytes.decode_u32(0)
	if size <= 0 or size > MAX_UNPACKED_BYTES: return {}
	var raw: PackedByteArray = bytes.slice(4).decompress(size, FileAccess.COMPRESSION_ZSTD)
	if raw.size() != size: return {}
	var data = _parse_json(raw.get_string_from_utf8())
	return data if data is Dictionary else {}

func _shared() -> Node:
	return _session.get_node("SharedItems")

func _journal() -> Node:
	return get_node_or_null("/root/CoopNarrativeJournal")

func _wallet() -> Node:
	return _session.get_node_or_null("PurchaseCoordinator")

func player_id_for_peer(peer: int) -> String:
	var me: int = multiplayer.get_unique_id() if _session.is_online() else 1
	return player_id if peer == me else str(_peer_ids.get(peer, ""))

func _travel_busy(restoring: bool = false) -> bool:
	if _transactions_busy(restoring): return true
	for sequence in get_tree().get_nodes_in_group("CoopNarrativeSequences"):
		if sequence.has_method("is_busy") and sequence.is_busy(): return true
	if _barrier_waiting(): return true
	var rescue: Node = _session.get_node_or_null("RescueCoordinator")
	if rescue != null and not rescue.is_in_group("CoopInventoryTransactions") and rescue.has_method("is_busy") and rescue.is_busy(): return true
	var travel: Node = _session.get_node_or_null("TravelCoordinator")
	if travel != null and travel.has_method("is_busy") and travel.is_busy(): return true
	return bool(_session.get("_group_reloading")) or str(_session.get("_net_transition")) not in ["", "<null>"]

func _transactions_busy(restoring: bool = false) -> bool:
	for service in get_tree().get_nodes_in_group("CoopInventoryTransactions"):
		if not service.has_method("is_busy") or not service.is_busy(): continue
		if restoring and service.has_method("can_restore_checkpoint") and service.can_restore_checkpoint(): continue
		return true
	return false

func _transactions_restored() -> void:
	for service in get_tree().get_nodes_in_group("CoopInventoryTransactions"):
		if service.has_method("on_checkpoint_restored"): service.on_checkpoint_restored()

func _barrier_waiting() -> bool:
	var barrier: Node = _session.get_node_or_null("SceneBarrier")
	return barrier != null and barrier.has_method("is_waiting") and barrier.is_waiting()

func _hold_begin(gid: int) -> void:
	if _hold_gid >= 0: return
	_hold_gid = gid
	_was_paused = get_tree().paused
	_held_player = Util.Player()
	_was_frozen = bool(_held_player._frozen) if is_instance_valid(_held_player) else false
	if is_instance_valid(_held_player): _held_player.freeze()
	get_tree().paused = true

func _hold_end(gid: int) -> void:
	if _hold_gid != gid: return
	_hold_gid = -1
	if is_instance_valid(_held_player) and _held_player == Util.Player() and not _was_frozen:
		_held_player.unfreeze()
	_held_player = null
	if not _barrier_waiting(): get_tree().paused = _was_paused

@rpc("authority", "call_remote", "reliable")
func _freeze_for_save(gid: int, scene: String) -> void:
	_freeze_save(gid, scene, false)

@rpc("authority", "call_remote", "reliable")
func _freeze_for_altar_save(gid: int, scene: String) -> void:
	_freeze_save(gid, scene, true)

func _freeze_save(gid: int, scene: String, altar: bool) -> void:
	var player = Util.Player()
	var valid: bool = not saving() and _load_id.is_empty() and not _travel_busy() and not _inventory_busy() and _shared().ready_for_checkpoint() \
		and player != null and (not player._dead or altar) and Util.World() != null and Util.World().scene_file_path == scene
	if valid:
		_hold_begin(gid)
	_frozen_ack.rpc_id(1, gid, valid)

@rpc("any_peer", "call_remote", "reliable")
func _frozen_ack(gid: int, ok: bool) -> void:
	if not _is_host() or not _gathers.has(gid): return
	var from: int = multiplayer.get_remote_sender_id()
	var g: Dictionary = _gathers[gid]
	if g.phase != "freeze" or not from in g.waiting: return
	if not ok:
		_abort_save(gid, "freeze_refused")
		return
	g.waiting.erase(from)
	if g.waiting.is_empty(): _begin_capture.call_deferred(gid)

func _begin_capture(gid: int) -> void:
	if not _gathers.has(gid): return
	var g: Dictionary = _gathers[gid]
	if not g.waiting.is_empty(): return
	g.phase = "capture"
	g.waiting = g.asked.duplicate()
	for peer in g.asked:
		if not peer in multiplayer.get_peers():
			_abort_save(gid, "disconnected")
			return
		_req_part.rpc_id(peer, gid)
	if g.waiting.is_empty(): _finish_save(gid)

func _release_gather(gid: int) -> void:
	if not _gathers.has(gid): return
	var g: Dictionary = _gathers[gid]
	_gathers.erase(gid)
	for peer in g.asked:
		if peer in multiplayer.get_peers(): _net_gather_done.rpc_id(peer, gid)
	_hold_end(gid)

func _abort_save(gid: int, reason: String) -> void:
	if not _gathers.has(gid): return
	var done: Callable = _gathers[gid].done
	print("MPSaves: entire save aborted: ", reason)
	_release_gather(gid)
	if done.is_valid(): done.call("", reason)

func _peer_left(peer: int) -> void:
	var pid: String = str(_peer_ids.get(peer, ""))
	if not pid.is_empty(): _disconnected_ids[pid] = true
	_peer_ids.erase(peer)
	_peer_legacy.erase(peer)
	_join_wait_peers.erase(peer)
	if _is_host() and not _gathers.is_empty(): _abort_save(int(_gathers.keys()[0]), "disconnected")
	if not _load_id.is_empty() and (_load_waiting.has(peer) or _release_members.has(peer)):
		_fail_group_load("A player disconnected while loading the checkpoint.")

func _server_left() -> void:
	_save_ticket += 1
	if _save_done.is_valid():
		var done := _save_done
		_save_done = Callable()
		done.call("", "disconnected")
	_load_waiting.clear()
	_join_wait_peers.clear()
	_ready_notify_pending = false
	_failed_load = false
	_prepare_backup.clear()
	_hold_end(_hold_gid)
	_reset_load_release()
	_load_id = ""
	_load_preparing = false
	_has_pending_receipts = false
	_clear_temp()

func _reject_join(peer: int, message: String) -> void:
	_join_rejected.rpc_id(peer, message)
	get_tree().create_timer(0.2, true).timeout.connect(func():
		if peer in multiplayer.get_peers(): multiplayer.multiplayer_peer.disconnect_peer(peer)
	)

@rpc("authority", "call_remote", "reliable")
func _join_rejected(message: String) -> void:
	Util.simple_message(message)
	push_warning("MPSaves: " + message)

@rpc("authority", "call_remote", "reliable")
func _join_waiting() -> void:
	# The author's loading Control is pausable. Holding an empty/menu player
	# after its _ready would stop loading itself. Admission owns the waiting
	# state until notify_scene_ready can freeze the actual arriving player.
	if Util.World() != null: _hold_begin(0)
	Util.simple_message("已重连，正在等待房主读取完整队伍检查点；不会把旧背包放入当前进度。" if TranslationServer.get_locale().begins_with("zh") else "Reconnected. Waiting for the host to reload a complete co-op checkpoint for the team.")

func _valid_files(files: Dictionary, need_world: bool) -> bool:
	if not files.get("inventory") is String: return false
	var allowed: Dictionary = _temp_files()
	for key in files:
		if not allowed.has(key) or not files[key] is String: return false
		if str(files[key]).to_utf8_buffer().size() > MAX_UNPACKED_BYTES: return false
		if key != "data":
			for line in str(files[key]).split("\n", false):
				if not _parse_json(line) is Dictionary: return false
	if need_world:
		if not files.get("data") is String: return false
		var lines: PackedStringArray = files.data.split("\n")
		if lines.size() < 4 or lines[0].get_slice(",", 1) != FS.get_version_tag(): return false
		if not lines[2].begins_with("res://") or not _parse_json(lines[3]) is Dictionary: return false
		if not CheckpointValidation.world(files.data): return false
	return true

func _valid_part(part: Dictionary, scene: String) -> bool:
	return part.get("player") is Dictionary and part.get("files") is Dictionary \
		and part.get("receipts") is Dictionary and str(part.get("scene", "")) == scene \
		and _valid_files(part.files, false) and _valid_journal(part.get("narrative", {}), false) \
		and PurchaseCoordinator.valid_player(part.get("wallet_receipts", {})) \
		and preload("res://scripts/coop/campaign_items.gd").valid(part.get("receipts",{}).get("economy",{}),false)

func _valid_body(body: Dictionary) -> bool:
	if int(body.get("schema", 0)) != SAVE_SCHEMA or body.get("game_version", "") != FS.get_version_tag(): return false
	for key in ["host_id", "header", "snapshot_id", "host_scene_key", "host_player_path", "scene"]:
		if not body.get(key) is String or str(body[key]).is_empty(): return false
	if not body.get("host") is Dictionary or not _valid_files(body.host, true): return false
	if not body.get("players") is Dictionary or not body.players.has(body.host_id): return false
	if not body.get("reward_ledger") is Dictionary or int(body.reward_ledger.get("version", 0)) != 1: return false
	if not body.reward_ledger.get("campaign_id") is String or str(body.reward_ledger.campaign_id).is_empty(): return false
	if not body.reward_ledger.get("unlocks") is Dictionary or not body.reward_ledger.get("receipts") is Dictionary: return false
	if not preload("res://scripts/coop/campaign_items.gd").valid(body.reward_ledger.get("economy",{}),true): return false
	if not _valid_journal(body.get("narrative_campaign", {}), true): return false
	if not body.get("owl_return", {}) is Dictionary: return false
	if not TeamWallet.valid(body.get("team_wallet", {})): return false
	var lines: PackedStringArray = body.host.data.split("\n")
	if lines[2] != body.scene: return false
	var world = _parse_json(lines[3])
	if not world.has(body.host_scene_key) or not world[body.host_scene_key] is Dictionary: return false
	if not world[body.host_scene_key].get("state") is Array: return false
	for pid in body.players:
		if not pid is String or not body.players[pid] is Dictionary or not _valid_part(body.players[pid], body.scene): return false
		var receipts: Dictionary = body.players[pid].receipts
		if int(receipts.get("version", 0)) != 1 or not receipts.get("items") is Dictionary: return false
		if str(receipts.get("campaign_id", "")) != body.reward_ledger.campaign_id: return false
	return true

func save_checkpoint(done: Callable = Callable()) -> void:
	_host_save(CHECKPOINT_SLOT, done if done.is_valid() else func(_header, error): print("MPSaves checkpoint: ", error))

func ensure_presentation_checkpoint(done: Callable) -> void:
	if not _is_host() or saving() or loading() or requires_checkpoint():
		done.call(null, "checkpoint_busy"); return
	var down := false
	var members: Array = _session.peers_in_scene().duplicate()
	members.append(multiplayer.get_unique_id())
	for peer in members: down = down or preload("res://scripts/coop/presentation_view.gd").peer_dead(_session,int(peer))
	if not down:
		save_checkpoint(done); return
	var campaign: String = str(_shared().serialize_ledger().get("campaign_id", ""))
	for slot in [last_slot, CHECKPOINT_SLOT]:
		var body := _read_body(int(slot))
		if body.is_empty() or str(body.reward_ledger.campaign_id) != campaign: continue
		print("COOP_PRESENTATION_RECOVERY: retained prior complete checkpoint; slot=",slot)
		done.call(FS.FormatSaveHeader(body.header), ""); return
	done.call(null, "no_complete_recovery_checkpoint")

func ensure_initial_checkpoint(done: Callable = Callable()) -> void:
	if not _is_host(): return
	var body: Dictionary = _read_body(CHECKPOINT_SLOT)
	var ledger: Dictionary = _shared().serialize_ledger()
	if not body.is_empty() and body.reward_ledger.campaign_id == ledger.get("campaign_id", ""):
		if done.is_valid(): done.call(FS.FormatSaveHeader(body.header), "")
		return
	save_checkpoint(done)

func load_checkpoint() -> bool:
	var body: Dictionary = _read_body(CHECKPOINT_SLOT)
	if body.is_empty() or body.reward_ledger.campaign_id != _shared().serialize_ledger().get("campaign_id", ""): return false
	return load_slot(CHECKPOINT_SLOT)

func load_latest_checkpoint() -> bool:
	if last_slot >= 0 and load_slot(last_slot): return true
	return load_checkpoint()

func loading() -> bool:
	return not _load_id.is_empty()

@rpc("any_peer", "call_remote", "reliable")
func _load_prepared(snapshot_id: String) -> void:
	if not _is_host() or not _load_preparing or snapshot_id != _load_id: return
	_load_waiting.erase(multiplayer.get_remote_sender_id())
	if _load_waiting.is_empty(): _commit_group_load.call_deferred()

func _commit_group_load() -> void:
	if not _is_host() or not _load_preparing or not _load_waiting.is_empty(): return
	if not _shared().restore_ledger(_restore_body.reward_ledger):
		_fail_group_load("Invalid reward ledger in checkpoint.")
		return
	if not _wallet().restore_campaign(_restore_body.team_wallet):
		_fail_group_load("Invalid shared wallet in checkpoint.")
		return
	_shared().restore_team_discoveries(_restore_body)
	# Copy a legacy shared remainder only to identities actually in that save.
	for saved_pid in _restore_body.players:
		_wallet().account.enroll(str(saved_pid))
		if not _restore_body.team_wallet.has("scarabs"):
			var count := 0
			for line in str(_restore_body.players[saved_pid].files.get("inventory","")).split("\n",false):
				var row=JSON.parse_string(line)
				if row is Dictionary and row.get("filename","")=="scarab" and row.get("is_keychain_item",false): count+=int(row.get("quantity",1))
			_wallet().account.scarabs[str(saved_pid)]=count
	_wallet().account.opening_balance = 0
	if _journal() != null: _journal().restore_campaign(_restore_body.get("narrative_campaign", {}))
	_load_preparing = false
	_load_deadline = Time.get_ticks_msec() + LOAD_TIMEOUT_MS
	_prepare_backup.clear()
	_load_waiting.clear()
	_session.begin_group_load()
	if _session.is_online():
		for peer in multiplayer.get_peers():
			var part: Dictionary = _restore_body.players[player_id_for_peer(peer)]
			_shared().restore_player_receipts(part.receipts, peer)
			_load_waiting[peer] = true
			_commit_load.rpc_id(peer, _load_id)
	_start_local_load()

@rpc("authority", "call_remote", "reliable")
func _commit_load(snapshot_id: String) -> void:
	if snapshot_id != _load_id or not _load_preparing: return
	_load_preparing = false
	_session.begin_group_load(false)
	_start_local_load()

func _start_local_load() -> void:
	var anchor: Dictionary = _restore_body.get("owl_return", {}) if _is_host() else _pending_owl_return
	_session.get_node("TravelCoordinator").restore_owl_return(anchor)
	_pending_owl_return = {}
	if not _is_host():
		if not _wallet().restore_campaign(_pending_wallet_campaign):
			_load_error.rpc_id(1, _load_id, "Invalid shared wallet in checkpoint.")
			return
	_pending_wallet_campaign.clear()
	if not _is_host() and _journal() != null:
		_journal().restore_campaign(_pending_campaign_narrative)
	_pending_campaign_narrative.clear()
	_hold_end(0)
	var ok: bool = FS.LoadGame(temp_slot, true) != ""
	_clear_temp()
	FS.current_save_slot = -1
	if not ok:
		if _is_host(): _fail_group_load("The game refused the prepared checkpoint.")
		else: _load_error.rpc_id(1, _load_id, "The game refused the prepared checkpoint.")

@rpc("any_peer", "call_remote", "reliable")
func _load_error(cohort: String, message: String) -> void:
	if _is_host() and not _load_id.is_empty() and cohort == _load_id and (_load_waiting.has(multiplayer.get_remote_sender_id()) or _release_members.has(multiplayer.get_remote_sender_id())):
		_fail_group_load(message)

func _fail_group_load(message: String) -> void:
	var preparation_only: bool = _load_preparing
	_load_preparing = false
	if _session.is_online() and _is_host(): _cancel_load.rpc(_load_id, message, preparation_only)
	_cancel_local_load(message, preparation_only)

@rpc("authority", "call_remote", "reliable")
func _cancel_load(cohort: String, message: String, preparation_only: bool) -> void:
	if cohort == _load_id and not cohort.is_empty(): _cancel_local_load(message, preparation_only)

func _cancel_local_load(message: String, preparation_only: bool) -> void:
	if str(_prepare_backup.get("cohort", "")) == _load_id and not _load_id.is_empty():
		if preparation_only:
			last_slot = int(_prepare_backup.last_slot)
			_known_parts = _prepare_backup.known_parts
			_restore_body = _prepare_backup.restore_body
		_prepare_backup.clear()
	_reset_load_release()
	_load_id = ""
	_load_waiting.clear()
	_load_preparing = false
	_has_pending_receipts = false
	_ready_notify_pending = false
	_clear_temp()
	if preparation_only:
		_hold_end(0)
		_session.cancel_group_load()
		if _failed_load: hold_failed_world()
	else:
		# A peer failed after commit: do not resume a partially restored team.
		_failed_load = true
		_hold_end(0)
		hold_failed_world()
	Util.simple_message((("读档准备未完成，当前世界未替换。请由房主从菜单重试读档。\n" if preparation_only else "队伍存档恢复未完成，请由房主按 F10 重试，或按 Esc 返回菜单。\n") if TranslationServer.get_locale().begins_with("zh") else "Co-op checkpoint load failed: ") + message)
	push_error("MPSaves: " + message)

## Called by SceneBarrier/bootstrap only after scene+player+inventory restore.
func notify_scene_ready() -> void:
	var player = Util.Player()
	if player == null or not player.is_inside_tree() or Util.World() == null: return
	if _failed_load and _load_id.is_empty():
		hold_failed_world()
		return
	var admission: Node = _session.get_node_or_null("CampaignAdmission")
	if not _is_host() and _load_id.is_empty() and admission != null and admission.awaiting_local_checkpoint(): _hold_begin(0)
	if _has_pending_receipts:
		_shared().restore_player_receipts(_pending_receipts)
		_wallet().restore_player(_pending_wallet_player)
		if _journal() != null: _journal().restore_player(_pending_narrative)
		_has_pending_receipts = false
	_shared().on_player_state_restored()
	if _wallet() != null: _wallet().on_player_state_restored()
	_session.get_node("SharedProgress").on_player_state_restored()
	_local_load_ready = true
	_notified_player = player
	player_state_restored.emit(multiplayer.get_unique_id() if _session.is_online() else 1)
	if _is_host():
		_finish_group_load_if_ready()
	elif _session.is_online():
		_ready_notify_pending = true
		_ready_notify_accum = 0.0
		_restored.rpc_id(1, _load_id, Util.World().scene_file_path)

@rpc("any_peer", "call_remote", "reliable")
func _restored(snapshot_id: String, scene: String) -> void:
	if not _is_host() or Util.World() == null or scene != Util.World().scene_file_path: return
	if _failed_load and _load_id.is_empty(): return
	var peer: int = multiplayer.get_remote_sender_id()
	if _join_wait_peers.has(peer) and _load_id.is_empty(): return
	if not _load_id.is_empty() and snapshot_id != _load_id: return
	if player_id_for_peer(peer).is_empty(): return
	_ready_acked.rpc_id(peer, snapshot_id, scene)
	_load_waiting.erase(peer)
	_join_wait_peers.erase(peer)
	_shared().on_player_state_restored(peer)
	if _wallet() != null: _wallet().on_player_state_restored(peer)
	player_state_restored.emit(peer)
	_finish_group_load_if_ready()

func _finish_group_load_if_ready() -> void:
	if _load_id.is_empty() or not _local_load_ready or not _load_waiting.is_empty() or _load_preparing or _load_releasing: return
	_prepare_backup.clear()
	_adopt_membership(str(_restore_body.reward_ledger.campaign_id), _restore_body.players)
	_load_releasing = true
	_release_deadline = Time.get_ticks_msec() + 30000
	_release_waiting.clear()
	_release_members.clear()
	_release_retry = 0.0
	if _session.is_online():
		for peer in multiplayer.get_peers():
			_release_waiting[peer] = true
			_release_members[peer] = true
		_load_finished.rpc(_load_id)
	_finish_released_group()

## A restored inventory alone does not mean the reliable scene-release message
## has reached that player. Keep the host held until each actual world opens.
func _finish_released_group() -> void:
	if not _load_releasing or not _release_waiting.is_empty() or _barrier_waiting() or saving(): return
	var cohort := _load_id
	_load_releasing = false
	_release_members.clear()
	_last_sealed_load = cohort
	_load_id = ""
	_disconnected_ids.clear()
	_transactions_restored()
	get_tree().paused = false
	if _session.is_online(): _load_sealed.rpc(cohort)
	print("COOP_LOAD_RELEASED: ", cohort)

@rpc("authority", "call_remote", "reliable")
func _load_finished(snapshot_id: String) -> void:
	if snapshot_id.is_empty() or snapshot_id != _load_id or _load_preparing or not _local_load_ready: return
	if Util.World() == null or not is_instance_valid(_notified_player) or _notified_player != Util.Player(): return
	if _release_pending.is_empty():
		_release_pending = snapshot_id
		_release_world = weakref(Util.World())
	_ready_notify_pending = false
	_ack_actual_release()

func _ack_actual_release() -> void:
	if _is_host() or not _session.is_online() or _release_pending.is_empty() or _release_pending != _load_id: return
	if _release_world == null or _release_world.get_ref() != Util.World() or not _local_load_ready or _has_pending_receipts: return
	if _barrier_waiting() or saving() or Util.Player() != _notified_player: return
	# The scene barrier and local restore are both ready. Keep the world paused
	# and loading() true until the host seals everyone; do not let an early
	# client walk or take environmental damage while another ACK is outstanding.
	_load_release_ack.rpc_id(1, _release_pending)

@rpc("any_peer", "call_remote", "reliable")
func _load_release_ack(snapshot_id: String) -> void:
	if not _is_host() or snapshot_id.is_empty(): return
	var peer := multiplayer.get_remote_sender_id()
	if peer not in multiplayer.get_peers(): return
	if _load_id.is_empty() and snapshot_id == _last_sealed_load:
		_load_sealed.rpc_id(peer, snapshot_id)
		return
	if not _load_releasing or snapshot_id != _load_id or not _release_waiting.has(peer): return
	_release_waiting.erase(peer)
	_finish_released_group()

@rpc("authority", "call_remote", "reliable")
func _load_sealed(snapshot_id: String) -> void:
	if snapshot_id.is_empty() or snapshot_id != _load_id or snapshot_id != _release_pending: return
	if _release_world == null or _release_world.get_ref() != Util.World() or _barrier_waiting(): return
	_load_id = ""
	_release_pending = ""
	_release_world = null
	_transactions_restored()
	if not saving(): get_tree().paused = false
	print("COOP_LOAD_RELEASED: ", snapshot_id)

func _reset_load_release() -> void:
	_load_releasing = false
	_release_waiting.clear()
	_release_members.clear()
	_release_pending = ""
	_release_world = null
	_release_retry = 0.0
	_last_sealed_load = ""
	_release_deadline = 0
	_load_deadline = 0

@rpc("authority", "call_remote", "reliable")
func _ready_acked(snapshot_id: String, scene: String) -> void:
	if snapshot_id == _load_id and Util.World() != null and Util.World().scene_file_path == scene:
		_ready_notify_pending = false

static func _parse_json(text: String):
	var parser := JSON.new()
	return parser.data if parser.parse(text) == OK else null

func _inventory_busy() -> bool:
	if _transactions_busy(): return true
	if _wallet() == null or _wallet().serialize_campaign().is_empty() and _is_host(): return true
	var player = Util.Player()
	return CheckpointValidation.inventory_in_flight(player)

static func _valid_journal(value, campaign: bool) -> bool:
	if not value is Dictionary: return false
	if value.is_empty(): return true
	if int(value.get("version", 0)) != 1: return false
	if not preload("res://scripts/coop/tutorial_presenter.gd").valid_saved(value.get("tutorials",{}),campaign): return false
	var entries = value.get("entries" if campaign else "private", [])
	if not entries is Array: return false
	if campaign:
		if not value.get("campaign_id", "") is String: return false
		if not (value.get("sequence", 0) is int or value.get("sequence", 0) is float): return false
	else:
		if not value.get("read", {}) is Dictionary: return false
	for entry in entries:
		if not entry is Dictionary or not entry.get("id") is String: return false
	return true
