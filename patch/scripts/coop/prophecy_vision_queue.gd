extends Node
## Deferred entry into the untouched author's one-time vision, per actual world.
const NODE_NAME := "CoopProphecyVision"
const VISION := preload("res://entities/scenes/prophecy_vision.tscn")
var _world_ref: WeakRef
var _player_ref: WeakRef
var _vision_ref: WeakRef
var _serial := 0
var _pending := false
var _reserved := false
var _delay_ready := false
var _requested_load := ""
var _cohort := ""
var _poll := 0.0

static func install(source: Node) -> Node:
	var root := source.get_tree().root
	var existing := root.get_node_or_null(NODE_NAME)
	if existing != null: return existing
	var queue: Node = load("res://scripts/coop/prophecy_vision_queue.gd").new()
	queue.name = NODE_NAME
	root.add_child(queue)
	return queue

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("CoopInventoryTransactions")

func _session() -> Node: return get_node_or_null("/root/MPSession")
func _world() -> Node: return _world_ref.get_ref() if _world_ref != null else null
func _vision() -> Node: return _vision_ref.get_ref() if _vision_ref != null else null
func is_busy() -> bool:
	var session = _session()
	# A complete recovery owns the pause and replaces this purely visual state.
	# Do not classify a waiting visual as an active escrow that rejects rejoin.
	if session != null and (session.get_node("MPSaves").requires_checkpoint() or session.get_node("CampaignAdmission").requires_checkpoint()): return false
	if _pending and _party_down(): _reserved = false
	return session != null and session.is_online() and _world() != null and _world() == Util.World() and (_reserved or _vision() != null)
func _party_down() -> bool:
	var player = Util.Player()
	if player != null and bool(player._dead): return true
	var session = _session()
	if session != null:
		for remote in session.get_remote_players().values():
			if is_instance_valid(remote) and remote.is_dead(): return true
	return false
func can_restore_checkpoint() -> bool:
	# The whole checkpoint replaces this visual and its personal shown flag.
	return true
func on_checkpoint_restored() -> void:
	# Do not erase an author's new request already made in the restored world.
	if _world() != Util.World(): _retire()

func request(delay: float = 0.0) -> void:
	var world = Util.World()
	var session = _session()
	if world == null or session == null or not session.is_online() or world.is_ending: return
	if _world() == world and (_pending or _vision() != null): return
	_retire()
	_world_ref = weakref(world)
	_pending = true
	_delay_ready = delay <= 0.0
	var saves = session.get_node("MPSaves")
	var barrier = session.get_node("SceneBarrier")
	_requested_load = str(saves._load_id) if saves.loading() else ""
	if _requested_load.is_empty() and barrier._late_world != null and barrier._late_world.get_ref() == world:
		_requested_load = str(barrier._context)
	print("COOP_PROPHECY_QUEUED: ", _serial, " world=", world.get_instance_id(), " load=", _requested_load)
	if delay > 0.0:
		var serial := _serial
		var reference := weakref(world)
		Util.timer(self, delay, func():
			var ready_world = reference.get_ref()
			if serial == _serial and ready_world != null and ready_world == _world() and ready_world == Util.World(): _delay_ready = true
		)
	_try_reserve()

func _retire() -> void:
	var vision = _vision()
	if vision != null:
		# A load can remove the original effect before its normal final callback.
		# Restore only its own paused audio; never unfreeze a new world's player.
		vision._resume_background_audio()
		vision.queue_free()
	_serial += 1
	_pending = false
	_reserved = false
	_delay_ready = false
	_world_ref = null
	_player_ref = null
	_vision_ref = null
	_requested_load = ""
	_cohort = ""

func _restored_cohort(world: Node, player: Node) -> String:
	var session = _session()
	var saves = session.get_node("MPSaves")
	var barrier = session.get_node("SceneBarrier")
	if saves.loading() or saves.requires_checkpoint() or not saves._local_load_ready or saves._notified_player != player: return ""
	if session.get_node("CampaignAdmission").requires_checkpoint(): return ""
	if barrier.is_waiting() or barrier._scene != world.scene_file_path or barrier._late_world == null or barrier._late_world.get_ref() != world: return ""
	var epoch: int = barrier._epoch if multiplayer.is_server() else barrier._completed_epoch
	if epoch <= 0 or (multiplayer.is_server() and not barrier._released): return ""
	if not _requested_load.is_empty() and _requested_load != str(barrier._context): return "invalid"
	return "%s|%s|%d" % [world.scene_file_path, barrier._context, epoch]

func _eligible(world: Node, player: Node) -> bool:
	if player._heart_lock_unlocked or Util._has_any_heart_lock_unlocked(): return true
	if Util.get_simple_filename(world) == Util.PROPHECY_VISION_EXCLUDED_SCENE: return false
	for lock in get_tree().get_nodes_in_group("HeartLock"):
		if world.is_ancestor_of(lock) and not lock._locked: return true
	return false

func _transactions_idle() -> bool:
	var session = _session()
	var saves = session.get_node("MPSaves")
	if saves.saving() or saves.loading(): return false
	for name in ["TravelCoordinator", "RescueCoordinator", "SceneBarrier"]:
		var other = session.get_node_or_null(name)
		if other != null and ((other.has_method("is_busy") and other.is_busy()) or (other.has_method("is_waiting") and other.is_waiting())): return false
	for group in ["CoopInventoryTransactions", "CoopNarrativeSequences"]:
		for other in get_tree().get_nodes_in_group(group):
			if other != self and other.has_method("is_busy") and other.is_busy(): return false
	return true

func _available(player: Node) -> bool:
	if get_tree().paused or not player.alive() or player.is_frozen() or player.is_reading_messages(): return false
	if player._is_inventory_open() or player.in_inspection() or player.in_focus() or not player.cam.current: return false
	if not Util.HUD().messages.is_empty() or player.hud.esc_menu.visible or player.inventory_control.grabbed_item_data != null: return false
	return _transactions_idle()

func _process(delta: float) -> void:
	_poll += delta
	if _poll < 0.1: return
	_poll = 0.0
	var world = _world()
	if world == null or world != Util.World():
		if _pending or _vision_ref != null: _retire()
		return
	_try_reserve()
	if not _pending or not _reserved or not _delay_ready: return
	var player = Util.Player()
	if player == null or not _available(player): return
	var vision: Node = VISION.instantiate()
	var serial := _serial
	_vision_ref = weakref(vision)
	vision.tree_exiting.connect(_vision_exiting.bind(serial, weakref(vision)), CONNECT_ONE_SHOT)
	_pending = false
	player._prophecy_vision_shown = true
	Util.Viewport().add_child(vision)
	print("COOP_PROPHECY_STARTED: ", serial, " world=", world.get_instance_id(), " cohort=", _cohort)

func _try_reserve() -> void:
	if not _pending or _session() == null or not _session().is_online(): return
	var world = _world()
	if world == null or world != Util.World(): return
	var player = Util.Player()
	if player == null: return
	var cohort := _restored_cohort(world, player)
	if cohort.is_empty(): return
	if cohort == "invalid" or (not _cohort.is_empty() and cohort != _cohort): _retire(); return
	if _player_ref != null and _player_ref.get_ref() != player: _retire(); return
	_cohort = cohort
	_player_ref = weakref(player)
	# Read eligibility and shown only after the real Player state is restored.
	if player._prophecy_vision_shown or not _eligible(world, player): _retire(); return
	if _party_down(): _reserved = false; return
	# Let an already active transaction settle before reserving. Once reserved,
	# the same existing busy contract blocks new transactions/save/travel while UI closes.
	if not _reserved and _transactions_idle(): _reserved = true

func _vision_exiting(serial: int, reference: WeakRef) -> void:
	var vision = reference.get_ref()
	var player = _player_ref.get_ref() if _player_ref != null else null
	var world = _world()
	# The author's unfreeze() deliberately ignores dead players. If this exact
	# effect naturally restored its camera/environment/audio, release only the
	# freeze we acquired from an unfrozen player. An aborted load cannot qualify.
	if serial == _serial and vision != null and vision == _vision() and world != null and world == Util.World() and player != null and player == Util.Player() and not _cohort.is_empty() and _restored_cohort(world, player) == _cohort:
		var natural_end: bool = is_instance_valid(vision._world_env) and vision._world_env.environment == vision._original_environment and not vision.cam.current and player.cam.current and vision._paused_audio_players.is_empty()
		if natural_end and player._dead and player._frozen:
			player._frozen = false
			print("COOP_PROPHECY_RELEASED_DEAD_FREEZE: ", serial, " player=", player.get_instance_id())
	if vision != null: vision._resume_background_audio()
	if serial != _serial: return
	_vision_ref = null
	_pending = false
	_reserved = false
	print("COOP_PROPHECY_FINISHED: ", serial)
