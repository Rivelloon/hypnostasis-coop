extends "res://scripts/props/prop_elevator.gd"

const MPSession = preload("res://scripts/mp/session/mp_session.gd")
const TravelConfirm = preload("res://scripts/mp/world/travel_confirm.gd")
const FLOORS = ["g", "b1", "b2", "b3"]

var _mp_departure_running: bool = false
var _mp_departure_serial: int = 0
var _mp_departure_owner: int = 0
var _mp_ambient_was_playing: bool = false
var _mp_door_serial: int = 0
var _mp_checkpoint_exit_pending := false

func _ready() -> void:
	super()
	var session = _session()
	var saves = session.get_node_or_null("MPSaves") if session != null else null
	_mp_checkpoint_exit_pending = _online() and saves != null and saves.loading()

func _restore_cabin_exit() -> void:
	if not _mp_checkpoint_exit_pending or not _online(): return
	var saves = _session().get_node_or_null("MPSaves")
	var barrier = _session().get_node_or_null("SceneBarrier")
	if saves == null or saves.loading() or saves.requires_checkpoint() or saves.saving() or (barrier != null and barrier.is_waiting()): return
	var player = Util.Player()
	if player == null or Util.World() == null or not Util.World().is_ancestor_of(self): return
	_mp_checkpoint_exit_pending = false
	if disabled or _mp_departure_running: return
	# The author does not persist elevator doors. A whole save can place a
	# returning player in the cabin behind reset closed doors. Open this powered
	# cabin through the existing door animation/RPC, only after the full load.
	# These local limits are inside the original wall/floor collision bounds;
	# the front limit excludes the corridor. No player position is changed.
	var at: Vector3 = to_local(player.global_position)
	if at.x < -2.5 or at.x > 2.43 or at.z < -5.15 or at.z > -0.85 or at.y < -2.1 or at.y > 0.5: return
	_set_doors(true)
	_session().scene_rpc(self, "_net_doors", [true])
	print("COOP_ELEVATOR_CHECKPOINT_EXIT: ", get_path())

func _session() -> Node:
	return MPSession.current()

func _online() -> bool:
	var session: Node = _session()
	return is_inside_tree() and session != null and session.is_online()

func _floor_destination(floor_name: String) -> String:
	match floor_name:
		"g": return "res://scenes/community_center/community_center1.tscn"
		"b1": return "res://scenes/parking_lot/parking_lot1_demo.tscn" if Util.IsGameBuildDemo() else "res://scenes/parking_lot/parking_lot1.scn"
		"b2": return "res://scenes/parking_lot/parking_lot2.scn"
		"b3": return "res://scenes/parking_lot/parking_lot3.scn"
	return ""

func _floor_spawn(floor_name: String) -> String:
	if floor_name == "g":
		return "ViewportContainer/Viewport/NavigationRegion3D/Doors/elevator_system/ElevatorSpawn"
	if floor_name == "b1" and Util.IsGameBuildDemo():
		return "ViewportContainer/Viewport/NavigationRegion3D/elevator_system/ElevatorSpawn"
	return "ViewportContainer/Viewport/NavigationRegion3D/parking_lot%s_base/elevator_system/ElevatorSpawn" % floor_name.substr(1)

func _coop_allows_destination(destination: String) -> bool:
	if disabled:
		return false
	for floor_name in FLOORS:
		if destination == _floor_destination(floor_name):
			return true
	return false

func _coop_destination_spawn(destination: String) -> String:
	for floor_name in FLOORS:
		if destination == _floor_destination(floor_name):
			return _floor_spawn(floor_name)
	return ""

func emit(action: String):
	if not _online() or disabled:
		super(action)
		return
	if _mp_departure_running:
		return
	if action in FLOORS:
		TravelConfirm.ask(self, func(): _begin_departure(action), _floor_destination(action))
		return
	var was_open: bool = _is_opened
	super(action)
	if _is_opened != was_open:
		_session().scene_rpc(self, "_net_doors", [_is_opened])

func _begin_departure(floor_name: String) -> void:
	var coordinator: Node = _session().get_node_or_null("TravelCoordinator")
	var destination: String = _floor_destination(floor_name)
	if disabled or _mp_departure_running or coordinator == null or not coordinator.has_authorized_travel(destination, multiplayer.get_unique_id()):
		return
	_show_departure(multiplayer.get_unique_id())
	_session().scene_rpc(self, "_net_depart", [destination])
	var serial: int = _mp_departure_serial
	# The original elevator saved before calling Util. Let Util save instead,
	# so the final consent/alive/rescue checks precede every persistent change.
	Util.timer(self, 3.0, func():
		if not _mp_departure_running or serial != _mp_departure_serial:
			return
		Util.change_to_scene(destination, _floor_spawn(floor_name))
	)

func _show_departure(owner: int) -> void:
	_mp_departure_running = true
	_mp_departure_serial += 1
	_mp_departure_owner = owner
	_set_doors(false)
	var ambience: Node = Util.World().get_node_or_null("AudioStreamPlayer")
	if ambience != null:
		_mp_ambient_was_playing = bool(ambience.playing)
		ambience.stop()
	Util.play_sound(_sound_elevator_move, Vector3.ZERO, 8.0)

func _process(_delta: float) -> void:
	_restore_cabin_exit()
	if not _mp_departure_running or not _online():
		return
	var coordinator: Node = _session().get_node_or_null("TravelCoordinator")
	# Each peer restores locally if the initiator disconnects or approval expires.
	if coordinator == null or (coordinator._phase != "departing" and not coordinator.has_authorized_travel("", _mp_departure_owner)):
		_restore_after_cancel()

@rpc("any_peer", "call_remote", "reliable")
func _net_doors(open: bool) -> void:
	if not _mp_departure_running:
		_set_doors(open)

@rpc("any_peer", "call_remote", "reliable")
func _net_depart(destination: String) -> void:
	var coordinator: Node = _session().get_node_or_null("TravelCoordinator")
	var sender: int = multiplayer.get_remote_sender_id()
	if coordinator != null and coordinator.has_authorized_travel(destination, sender) and _coop_allows_destination(destination):
		_show_departure(sender)

func _coop_travel_cancelled() -> void:
	if not _mp_departure_running:
		return
	if _online() and _mp_departure_owner == multiplayer.get_unique_id():
		_session().scene_rpc(self, "_net_cancel_depart")
	_restore_after_cancel()

@rpc("any_peer", "call_remote", "reliable")
func _net_cancel_depart() -> void:
	if multiplayer.get_remote_sender_id() == _mp_departure_owner:
		_restore_after_cancel()

func _restore_after_cancel() -> void:
	_mp_departure_running = false
	_mp_departure_serial += 1
	_mp_departure_owner = 0
	_set_doors(true)
	var ambience: Node = Util.World().get_node_or_null("AudioStreamPlayer")
	if ambience != null and _mp_ambient_was_playing:
		ambience.play()
	_mp_ambient_was_playing = false
	$industrial2.show()

func _set_doors(open: bool) -> void:
	_mp_door_serial += 1
	_apply_doors(open, _mp_door_serial)

func _apply_doors(open: bool, serial: int) -> void:
	if serial != _mp_door_serial:
		return
	if open == _is_opened:
		return
	if _is_in_animation:
		Util.timer(self, 0.5, func(): _apply_doors(open, serial))
		return
	if open:
		open_doors()
	else:
		close_doors()
