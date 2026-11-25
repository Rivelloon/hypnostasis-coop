extends Node
## The authored four-enemy group uses party inventory at entry. Other apartment
## ghosts, local guidance, NPC AI and inventory ownership remain untouched.
const SCENE := "res://scenes/apartment/apartment1.scn"
var _session: Node
var _enemies: Node3D
var _cohort := ""
var _token := ""
var _members: Array = []
var _reports: Dictionary = {}
var _decided := false
var _enabled := false
var _applied := false
var _poll := 0.0

func setup(session: Node, enemies: Node3D) -> void:
	_session = session
	_enemies = enemies
	# Do not let the local ownership check start a different encounter before
	# the real players have finished their original state restoration.
	Util.disable(_enemies)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("CoopNarrativeSequences")

func is_busy() -> bool:
	return is_instance_valid(_session) and _session.is_online() and not _applied

func _current_cohort() -> String:
	if not is_instance_valid(_session) or not _session.is_online() or Util.World() != get_parent(): return ""
	var saves = _session.get_node_or_null("MPSaves")
	var barrier = _session.get_node_or_null("SceneBarrier")
	if saves == null or saves.loading() or barrier == null or barrier.is_waiting() or barrier._scene != SCENE: return ""
	var epoch: int = barrier._epoch if multiplayer.is_server() else barrier._completed_epoch
	if epoch <= 0 or (multiplayer.is_server() and not barrier._released): return ""
	return "%s|%s|%d" % [SCENE, barrier._context, epoch]

func _party() -> Array:
	var members: Array = _session.peers_in_scene().duplicate()
	members.append(multiplayer.get_unique_id())
	members.sort()
	return members

func _has_phase_item() -> bool:
	var player = Util.Player()
	return is_instance_valid(player) and (player.has_item("laptop_charger") or player.has_item("helix_key"))

func _process(delta: float) -> void:
	_poll += delta
	if _poll < 0.35: return
	_poll = 0.0
	var current := _current_cohort()
	if current == "": return
	if multiplayer.is_server():
		if _decided: return
		var members := _party()
		if _cohort != current or _members != members:
			_cohort = current
			_token = "%d-%08x" % [Time.get_ticks_usec(), randi()]
			_members = members
			_reports = {1: _has_phase_item()}
		for peer in _members:
			if peer != 1 and not _reports.has(peer): _offer.rpc_id(peer, _cohort, _token)
		_try_decide()
	elif not _applied:
		_request.rpc_id(1, current)

@rpc("any_peer", "call_remote", "reliable")
func _request(cohort: String) -> void:
	if not multiplayer.is_server() or cohort != _current_cohort() or cohort != _cohort: return
	var peer := multiplayer.get_remote_sender_id()
	if peer not in _party(): return
	if _decided: _commit.rpc_id(peer, _cohort, _token, _enabled)
	else: _offer.rpc_id(peer, _cohort, _token)

@rpc("authority", "call_remote", "reliable")
func _offer(cohort: String, token: String) -> void:
	if _applied or cohort != _current_cohort() or token.is_empty(): return
	_cohort = cohort
	_token = token
	_report.rpc_id(1, cohort, token, _has_phase_item())

@rpc("any_peer", "call_remote", "reliable")
func _report(cohort: String, token: String, has_item: bool) -> void:
	var peer := multiplayer.get_remote_sender_id()
	if not multiplayer.is_server() or _decided or cohort != _current_cohort() or cohort != _cohort or token != _token: return
	if peer not in _members or _members != _party() or _reports.has(peer): return
	_reports[peer] = has_item
	_try_decide()

func _try_decide() -> void:
	if _decided or _members.is_empty() or _members != _party() or _cohort != _current_cohort(): return
	for peer in _members:
		if not _reports.has(peer): return
	_enabled = false
	for value in _reports.values(): _enabled = _enabled or bool(value)
	_decided = true
	_commit.rpc(_cohort, _token, _enabled)
	_apply(_enabled)

@rpc("authority", "call_remote", "reliable")
func _commit(cohort: String, token: String, enabled: bool) -> void:
	if cohort != _current_cohort() or token.is_empty(): return
	if _applied: return
	# A late verified arrival asks for the host's existing encounter snapshot;
	# it must not reroll the encounter from its new local inventory.
	if _token != "" and (token != _token or cohort != _cohort): return
	_cohort = cohort
	_token = token
	_apply(enabled)

func _apply(enabled: bool) -> void:
	_applied = true
	_enabled = enabled
	if enabled: Util.enable(_enemies)
	else: Util.disable(_enemies)
	print("COOP_APARTMENT_PHASE: ", "active" if enabled else "inactive", " cohort=", _cohort)
