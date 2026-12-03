






















extends Node

const PickupMP: = preload("res://scripts/mp/world/pickup_mp.gd")
const MPScripts: = preload("res://scripts/mp/session/mp_scripts.gd")
const MPSession: = preload("res://scripts/mp/session/mp_session.gd")
const XFORM_INTERVAL: = 0.1
const SETTLE_TIMEOUT: = 6.0

var _world: Node
var _session: Node
var _spawning: = false
var _drop_prefix: = 0
var _drop_counter: = 0
var _xform_accum: = 0.0
var _restoring: = true
var _owned_moving: = {}


var _alive: = {}
var _dynamic: = {}
var _claims: = {}
var _pending_claims: = {}
const CLAIM_TIMEOUT: = 3.0


var _offline_drops: Array[String] = []
var _offline_taken: Array[String] = []


var _held_drops: Array[String] = []
var _held_claims: = {}

var _my_drops: = {}
var _taken_by_me: = {}

var _test_items: = false
static var _item_test_done: = false
var _test_take_drops: = false

func _ready() -> void :
	process_mode = Node.PROCESS_MODE_ALWAYS
	_world = get_parent()
	_session = MPSession.get_session(get_tree())
	_drop_prefix = randi() & 2147483647
	for c in _all_pickups():
		_adopt(c)
	_world.child_entered_tree.connect(_on_world_child_entered)
	if _world.is_node_ready():
		_on_world_ready()
	else:
		_world.ready.connect(_on_world_ready, CONNECT_ONE_SHOT)
	_session.peer_entered_scene.connect(_on_peer_entered_scene)
	_session.host_entered_my_scene.connect(_on_host_reached)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.server_disconnected.connect( func(): _pending_claims.clear())
	var args: = OS.get_cmdline_user_args() + OS.get_cmdline_args()
	_test_items = args.has("--mp-test-items")
	_test_take_drops = args.has("--mp-test-take-drops")


func _on_world_ready() -> void :
	_restoring = false
	_alive.clear()
	_dynamic.clear()
	for c in _all_pickups():


		if not c.is_queued_for_deletion():
			_adopt(c)
			var n: = _key(c)
			_alive[n] = true
			if c.owner == null:
				_dynamic[n] = [c.scene_file_path, c.item_data.quantity, c.global_transform]
	print("NetPickups: level ready, %d pickups (%d dropped): %s" % [_alive.size(), _dynamic.size(), ", ".join(_alive.keys())])

func _online() -> bool:
	return _session.is_online()

func _is_authority() -> bool:
	return not _online() or multiplayer.is_server()



func _adopt(p: Node) -> void :
	var n: = String(p.name)
	if not preload("res://scripts/coop/source_identity.gd").has(p, "res://scripts/mp/world/pickup_mp.gd"):
		if p.is_node_ready():
			push_warning("NetPickups: %s was already ready; left unclaimable" % n)
		else:
			MPScripts.swap_script(p, PickupMP)
	if preload("res://scripts/coop/source_identity.gd").has(p, "res://scripts/mp/world/pickup_mp.gd"):
		p.net = self



func _key(p: Node) -> String:
	return String(_world.get_path_to(p))

func _all_pickups() -> Array[Node]:
	var out: Array[Node] = []
	for c in _world.find_children("*", "PickUp", true, false):
		if not _inside_actor(c):
			out.append(c)
	return out


func _inside_actor(n: Node) -> bool:
	var a: = n.get_parent()
	while a and a != _world:
		if a is Player or a is NPCBase:
			return true
		a = a.get_parent()
	return false



func claim_needed() -> bool:
	return _online()

func _save_holds_items() -> bool:
	var saves: = _session.get_node_or_null("MPSaves")
	return saves != null and not multiplayer.is_server() and saves.part_pending()

func _release_held() -> void :
	for n in _held_drops:
		var p: = _world.get_node_or_null(NodePath(n)) as Node3D
		if p and not p.is_queued_for_deletion() and _alive.has(n):
			print("NetPickups: sending held drop %s" % n)
			_session.host_rpc(self, "_req_spawn", [n, p.scene_file_path, p.item_data.quantity, p.global_transform])
	_held_drops.clear()
	var claims: = _held_claims
	_held_claims = {}
	for n in claims:
		if is_instance_valid(claims[n]) and not claims[n].is_queued_for_deletion():
			request_claim(claims[n])

func request_claim(p: Node) -> void :
	var n: = _key(p)
	if multiplayer.is_server():
		if not _alive.has(n) or _claims.has(n):
			_tell_taken()
			return
		p.interact_now()
		return
	if _save_holds_items():
		print("NetPickups: holding the claim on %s until the save is done" % n)
		_held_claims[n] = p
		return
	var now: = Time.get_ticks_msec() / 1000.0
	if _pending_claims.has(n) and now - _pending_claims[n] < CLAIM_TIMEOUT:
		return
	if not _session.host_in_my_scene():
		_tell_taken()
		return
	_pending_claims[n] = now
	_session.host_rpc(self, "_req_claim", [n])

@rpc("any_peer", "call_remote", "reliable")
func _req_claim(n: String) -> void :
	if not multiplayer.is_server():
		return
	var from: = multiplayer.get_remote_sender_id()
	var ok: = _alive.has(n) and not _claims.has(n)
	if ok:
		_claims[n] = from
	print("NetPickups: claim %s by %d -> %s" % [n, from, ok])
	_claim_result.rpc_id(from, n, ok)

@rpc("authority", "call_remote", "reliable")
func _claim_result(n: String, ok: bool) -> void :
	_pending_claims.erase(n)
	var p: = _world.get_node_or_null(NodePath(n))
	if ok and p == null:
		_session.host_rpc(self, "_release_claim", [n])
	if not ok or p == null:
		_tell_taken()
		return
	p.interact_now()
	if Util.is_valid(p) and not p.is_queued_for_deletion():

		_session.host_rpc(self, "_release_claim", [n])

@rpc("any_peer", "call_remote", "reliable")
func _release_claim(n: String) -> void :
	if multiplayer.is_server() and _claims.get(n, 0) == multiplayer.get_remote_sender_id():
		_claims.erase(n)

func _tell_taken() -> void :
	Util.simple_message("MP_PICKUP_TAKEN")



func _on_world_child_entered(node: Node) -> void :
	if _spawning or not node is PickUp:
		return
	_adopt(node)
	if _restoring:
		return
	if _session.host_break_depth > 0 and not multiplayer.is_server():

		node.queue_free.call_deferred()
		return

	_on_local_drop.call_deferred(node)

func _on_local_drop(p: Node3D) -> void :
	if not is_instance_valid(p) or not p.is_inside_tree():
		return
	_drop_counter += 1
	var n: = ("NetLoot_%d_%d" if p.get_meta("coop_world_reward",false) else "NetDrop_%d_%d") % [_drop_prefix, _drop_counter]
	var old: = String(p.name)
	p.name = n
	_owned_moving[n] = SETTLE_TIMEOUT
	_my_drops[n] = true
	var scene: String = p.scene_file_path
	var qty: int = p.item_data.quantity
	_register_spawn(n, scene, qty, p.global_transform)
	print("NetPickups: dropped %s (%s x%d) was %s" % [n, scene.get_file(), qty, old])
	if not _online():
		_offline_drops.append(n)
	elif multiplayer.is_server():
		_session.scene_rpc(self, "_do_spawn", [n, scene, qty, p.global_transform])
	elif _save_holds_items():
		print("NetPickups: holding drop %s until the save is done" % n)
		_held_drops.append(n)
	else:
		_session.host_rpc(self, "_req_spawn", [n, scene, qty, p.global_transform])

@rpc("any_peer", "call_remote", "reliable")
func _req_spawn(n: String, scene: String, qty: int, xform: Transform3D) -> void :
	if not multiplayer.is_server():
		return
	var from: = multiplayer.get_remote_sender_id()
	_spawn_copy(n, scene, qty, xform)
	for peer in _session.peers_in_scene():
		if peer != from:
			_do_spawn.rpc_id(peer, n, scene, qty, xform)

@rpc("authority", "call_remote", "reliable")
func _do_spawn(n: String, scene: String, qty: int, xform: Transform3D) -> void :
	_spawn_copy(n, scene, qty, xform)

func _spawn_copy(n: String, scene: String, qty: int, xform: Transform3D) -> void :
	_register_spawn(n, scene, qty, xform)
	if _world.has_node(NodePath(n)):
		return
	var res: = load(scene) as PackedScene
	if res == null:
		push_warning("NetPickups: can't load %s" % scene)
		return
	var p: = res.instantiate()

	p.item_data = p.item_data.duplicate()
	p.item_data.quantity = qty
	p.name = n
	_adopt(p)
	_spawning = true
	_world.add_child(p)
	_spawning = false
	p.global_transform = xform
	if p is RigidBody3D:
		p.freeze = true
	print("NetPickups: spawned copy %s (%s x%d)" % [n, scene.get_file(), qty])
	if _test_take_drops and multiplayer.is_server():
		get_tree().create_timer(3.0).timeout.connect( func():
			var node: = _world.get_node_or_null(NodePath(n))
			if node:
				print("NetPickups: test pickup of ", n)
				node.interact()
		)

func _register_spawn(n: String, scene: String, qty: int, xform: Transform3D) -> void :
	_alive[n] = true
	_dynamic[n] = [scene, qty, xform]



func _process(delta: float) -> void :
	if ( not _held_drops.is_empty() or not _held_claims.is_empty()) and not _save_holds_items():
		_release_held()
	if _owned_moving.is_empty():
		return
	_xform_accum += delta
	if _xform_accum < XFORM_INTERVAL:
		return
	var step: = _xform_accum
	_xform_accum = 0.0
	for n in _owned_moving.keys():
		var p: = _world.get_node_or_null(NodePath(n)) as Node3D
		if p == null:
			_owned_moving.erase(n)
			continue
		_owned_moving[n] -= step
		var settled: bool = _owned_moving[n] <= 0.0 or not p is RigidBody3D or p.sleeping
		if _dynamic.has(n):
			_dynamic[n][2] = p.global_transform
		if settled:
			_owned_moving.erase(n)
			_session.scene_rpc(self, "_xform_final", [n, p.global_transform])
		else:
			_session.scene_rpc(self, "_xform", [n, p.global_transform])

@rpc("any_peer", "call_remote", "unreliable_ordered")
func _xform(n: String, xform: Transform3D) -> void :
	_apply_xform(n, xform)

@rpc("any_peer", "call_remote", "reliable")
func _xform_final(n: String, xform: Transform3D) -> void :
	_apply_xform(n, xform)

func _apply_xform(n: String, xform: Transform3D) -> void :
	var p: = _world.get_node_or_null(NodePath(n)) as Node3D
	if p != null:
		p.global_transform = xform
	if _dynamic.has(n):
		_dynamic[n][2] = xform





func picked_up(p: Node) -> void :
	_on_local_pickup(_key(p))

func _on_local_pickup(n: String) -> void :
	print("NetPickups: picked up ", n)
	var item_node: Node = _world.get_node_or_null(NodePath(n))
	var wallet: Node = _session.get_node_or_null("PurchaseCoordinator")
	if item_node != null and item_node.item_data.unique_name in ["silver_coin","scarab"] and wallet != null:
		wallet.local_pickup_started(n)
	_taken_by_me[n] = true
	if not _online():
		if item_node != null and wallet != null: wallet.host_record_pickup(item_node, n, 1)
		_forget(n)
		if _offline_drops.has(n):
			_offline_drops.erase(n)
		else:
			_offline_taken.append(n)
	elif multiplayer.is_server():
		_host_remove(n, multiplayer.get_unique_id())
	else:
		_forget(n)
		_session.host_rpc(self, "_req_remove", [n])

@rpc("any_peer", "call_remote", "reliable")
func _req_remove(n: String) -> void :
	if multiplayer.is_server():
		_host_remove(n, multiplayer.get_remote_sender_id())

func _host_remove(n: String, by_peer: int) -> void :
	if not _alive.has(n):
		return
	# Only the host itself or the peer holding this exact pickup claim may commit.
	# The client reaches this path only after PickUp.give_item_data succeeded.
	if by_peer != multiplayer.get_unique_id() and _claims.get(n, 0) != by_peer:
		push_warning("NetPickups: rejected pickup commit without its claim")
		return
	var pickup: Node = _world.get_node_or_null(NodePath(n))
	var shared: Node = _session.get_node_or_null("SharedItems")
	if pickup != null and shared != null and shared.has_method("host_confirm_pickup") and not n.begins_with("NetDrop_"):
		shared.host_confirm_pickup(pickup.item_data, by_peer)
		shared.host_discovered_effigy(_world.scene_file_path.get_file().get_basename(), n, pickup.item_data.unique_name)
	var wallet: Node = _session.get_node_or_null("PurchaseCoordinator")
	if pickup != null and wallet != null:
		wallet.host_record_pickup(pickup, n, by_peer)
	_forget(n)
	_free_copy(n)
	for peer in _session.peers_in_scene():
		if peer != by_peer:
			_do_remove.rpc_id(peer, n)

@rpc("authority", "call_remote", "reliable")
func _do_remove(n: String) -> void :
	_forget(n)
	_free_copy(n)

func _forget(n: String) -> void :
	_alive.erase(n)
	_dynamic.erase(n)
	_claims.erase(n)

func _free_copy(n: String) -> void :
	var p: = _world.get_node_or_null(NodePath(n))
	_owned_moving.erase(n)
	if p == null or p.is_queued_for_deletion():
		return
	p.queue_free()
	print("NetPickups: removed copy ", n)




func _on_peer_entered_scene(id: int) -> void :
	if not multiplayer.is_server():
		return
	var entries: = []
	for n in _dynamic:
		var d: Array = _dynamic[n]
		entries.append([n, d[0], d[1], d[2]])
	_snapshot.rpc_id(id, _alive.keys(), entries)

@rpc("authority", "call_remote", "reliable")
func _snapshot(alive: Array, entries: Array) -> void :
	var alive_set: = {}
	for n in alive:
		alive_set[n] = true

	for c in _all_pickups():
		var n: = _key(c)
		if not alive_set.has(n) and not _my_drops.has(n):
			_forget(n)
			_free_copy(n)
	for e in entries:
		if not _taken_by_me.has(e[0]):
			_spawn_copy(e[0], e[1], e[2], e[3])
	print("NetPickups: applied host snapshot (%d alive, %d dropped)" % [alive.size(), entries.size()])


func _on_host_reached() -> void :
	if multiplayer.is_server():
		return
	for n in _offline_drops:
		if _dynamic.has(n):
			var d: Array = _dynamic[n]
			print("NetPickups: sending offline drop ", n)
			_session.host_rpc(self, "_req_spawn", [n, d[0], d[1], d[2]])
	for n in _offline_taken:
		print("NetPickups: sending offline pickup ", n)
		_session.host_rpc(self, "_req_remove", [n])
	_offline_drops.clear()
	_offline_taken.clear()
	if _test_items and not _item_test_done:
		_item_test_done = true
		_run_item_test()

func _on_peer_disconnected(id: int) -> void :
	if id == 1:
		_pending_claims.clear()
	for n in _claims.keys():
		if _claims[n] == id:
			_claims.erase(n)


func _run_item_test() -> void :
	get_tree().create_timer(2.0).timeout.connect( func():
		var g: = _world.get_node_or_null("Pickup_Gauze")
		if g:
			print("NetPickups: test interact with Pickup_Gauze")
			g.interact()
	)
	get_tree().create_timer(4.0).timeout.connect( func():
		var d: InventoryItemData = Items.item_table["ammo_9mm"].duplicate()
		d.quantity = 7
		print("NetPickups: test drop ammo_9mm x7")
		d.drop()
	)
