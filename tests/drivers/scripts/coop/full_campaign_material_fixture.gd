extends Node
## PRIVATE ISOLATED MECHANISM FIXTURE. Starts a declared map and injects only
## named ordinary inventory via give_item. No Vicar/death/quest/door flag writes.
const Ready = preload("res://scripts/coop/world_readiness.gd")
const TUTORIAL := "res://scenes/transition/tutorial.tscn"
const SEWER := "res://scenes/sewer/sewer2.tscn"
const SULFUR := "res://scenes/sulfur_pit/sulfur_pit3.tscn"
const DARK := "res://scenes/abyss/dark_room.scn"
const OWL := "res://scenes/owl_room/owl_room.tscn"
const OWL_DOOR := "ViewportContainer/Viewport/dark_room_base/Doors2/DoorOwl"
var role := ""
var case_name := ""
var players := 2
var began := false
var finished := false
var failed := false
var started := 0
var roster: Array = []
var reports: Dictionary = {}
var sample_id := 0
var auto_vote := false
var operation_error := ""

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	started = Time.get_ticks_msec()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--material-role="): role = arg.get_slice("=", 1)
		elif arg.begins_with("--material-case="): case_name = arg.get_slice("=", 1)
		elif arg.begins_with("--material-players="): players = int(arg.get_slice("=", 1))
	if case_name == "":
		set_process(false)
		return
	print("MATERIAL_SCOPE ISOLATED_PROTOCOL_FIXTURE case=",case_name," players=",players," scene boot and item/position fixtures; not natural campaign, Vicar kill, material sourcing or human interaction validation")

func session() -> Node: return get_node_or_null("/root/MPSession")
func saves() -> Node: return session().get_node("MPSaves")
func delay(t: float) -> void: await get_tree().create_timer(t, true).timeout
func check(ok: bool, label: String) -> bool:
	print("MATERIAL_CHECK ","PASS " if ok else "FAIL ",role," ",label)
	failed = failed or not ok
	return ok
func until(predicate: Callable, seconds: float = 25.0) -> bool:
	var end = Time.get_ticks_msec() + int(seconds * 1000)
	while Time.get_ticks_msec() < end:
		if predicate.call(): return true
		await delay(0.05)
	return false
func npc() -> Node:
	if Util.World() == null: return null
	return Util.World().get_node_or_null("NPC/cultist" if Util.World().scene_file_path == SEWER else "NPCs/cultist")
func owl_door() -> Node: return Util.World().get_node_or_null(OWL_DOOR) if Util.World() != null else null
func ready(scene: String) -> bool:
	var bootstrap = get_node_or_null("/root/CoopBootstrap")
	return session() != null and Util.World() != null and Util.World().scene_file_path == scene and Ready.ready(session(), Util.World()) and session().peers_in_scene().size() == players - 1 and not get_tree().paused and bootstrap != null and not bootstrap._need_initial_checkpoint
func _process(_delta: float) -> void:
	if finished: return
	if Time.get_ticks_msec() - started > 240000:
		check(false,"fixture deadline"); finish(false); return
	var s = session()
	if s == null or not s.is_node_ready(): return
	# The frozen-case runner owns --host / --join. Never create a second peer.
	if role == "" and s.is_online(): role = "host" if multiplayer.is_server() else "guest-"+str(multiplayer.get_unique_id())
	if auto_vote and s.is_online():
		var travel = s.get_node("TravelCoordinator")
		if travel._phase == "voting" and not travel._local_voted: travel.vote(true)
	if not began and s.is_online() and multiplayer.is_server() and multiplayer.get_peers().size() == players - 1 and not s.get_node("CampaignAdmission").connection_pending():
		began = true
		run.call_deferred()

func item_rows(id: String) -> Array:
	var rows: Array = []
	for uuid in Util.Player().inventory_data.item_datas:
		var item = Util.Player().inventory_data.item_datas[uuid]
		if item.unique_name == id: rows.append({"uuid":str(uuid),"quantity":int(item.quantity)})
	return rows
func item_count(id: String) -> int:
	var count = 0
	for row in item_rows(id): count += int(row.quantity)
	return count

@rpc("authority", "call_local", "reliable")
func sample(id: int, label: String) -> void:
	var p = Util.Player()
	var row = {"role":role,"scene":Util.World().scene_file_path if Util.World()!=null else "", "ready":Ready.ready(session(),Util.World()),"pid":str(saves().player_id),"red":item_count("elixir_red"),"red_resources":item_rows("elixir_red"),"health":p.get_health(),"dead":not p.alive(),"frozen":p.is_frozen(),"operation_error":operation_error,"travel_busy":session().get_node("TravelCoordinator").is_busy()}
	var n = npc()
	if n != null and n.has_method("coop_state"):
		row["npc"] = n.coop_state()
		row["npc_busy"] = n.is_busy()
		row["quest_busy"] = n._coop_service.is_busy()
		row["held"] = n._coop_service._held.size()
		if is_instance_valid(n.cave_entrance_door):
			row["gate_unlocked"] = n.cave_entrance_door.get("_door_unlocked")
	var door = owl_door()
	if door != null:
		row["owl"] = {"locked":door.is_locked,"busy":door.is_busy(),"insertion":door.token_insert.visible,"decal":door.decal.visible,"token_count":int(session().get_node("SharedProgress")._read_keychain(p).get("token_owl",0))}
	var file = FileAccess.open("user://material_"+label+".json",FileAccess.WRITE)
	file.store_string(JSON.stringify(row)); file.close()
	if multiplayer.is_server(): reports[1] = row
	else: report.rpc_id(1,id,row)
@rpc("any_peer", "call_remote", "reliable")
func report(id: int, row: Dictionary) -> void:
	if multiplayer.is_server() and id == sample_id and multiplayer.get_remote_sender_id() in roster: reports[multiplayer.get_remote_sender_id()] = row
func collect(label: String) -> bool:
	sample_id += 1; reports.clear(); sample.rpc(sample_id,label)
	var ok = await until(func():return reports.size()==players,5)
	print("MATERIAL_SNAPSHOT ",label," ",JSON.stringify(reports))
	if not check(ok,"all roster reports "+label): return false
	for row in reports.values():
		if not check(row.operation_error=="" and not row.dead,"endpoint healthy / fixture operation succeeded "+str(row.role)): return false
	return true

func floor_near(source: Node3D) -> bool:
	var p = Util.Player()
	var collider = p.get_node_or_null("CollisionShape3D") as CollisionShape3D
	if collider == null or not (collider.shape is CapsuleShape3D):
		operation_error = "actual Player standing capsule unavailable"
		return false
	var space = p.get_world_3d().direct_space_state
	var local_shape = p.global_transform.affine_inverse() * collider.global_transform
	var ids: Array = [1]
	for peer in multiplayer.get_peers(): ids.append(peer)
	ids.sort()
	var offset = maxi(0,ids.find(multiplayer.get_unique_id())) * 4
	var rejected: Dictionary = {"floor":0,"height":0,"capsule":0,"sight":0}
	# Sample only a small ring around the actual, currently placed NPC/door.
	# The initial sewer NPC stands beside a floor edge: fixed world +Z can be void.
	for radius in [1.2,1.8,2.4,3.0]:
		for step in range(16):
			var angle = TAU * float((step+offset)%16) / 16.0
			var point = source.global_position + source.global_basis.orthonormalized() * Vector3(cos(angle)*radius,0,sin(angle)*radius)
			var q = PhysicsRayQueryParameters3D.create(point+Vector3.UP*1.5,point-Vector3.UP*2.0,32769)
			q.exclude = [p.get_rid()]
			var hit = space.intersect_ray(q)
			if hit.is_empty() or hit.normal.y < 0.7:
				rejected.floor += 1; continue
			var foot = hit.position + Vector3.UP*0.06
			if absf(foot.y-source.global_position.y)>1.5 or foot.distance_to(source.global_position)>4.0:
				rejected.height += 1; continue
			var shape_query = PhysicsShapeQueryParameters3D.new()
			shape_query.shape = collider.shape
			shape_query.transform = Transform3D(p.global_basis,foot) * local_shape
			shape_query.collision_mask = p.collision_mask
			shape_query.exclude = [p.get_rid()]
			shape_query.margin = 0.01
			if not space.intersect_shape(shape_query,8).is_empty():
				rejected.capsule += 1; continue
			var sight = PhysicsRayQueryParameters3D.create(foot+Vector3.UP,source.global_position+Vector3.UP,32769)
			sight.exclude = [p.get_rid()]
			if not space.intersect_ray(sight).is_empty():
				rejected.sight += 1; continue
			p.global_position = foot
			p.velocity = Vector3.ZERO
			p._peak_fall_velocity_y=0.0; p._airborne_velocity_y=0.0; p._is_airborne=false
			print("MATERIAL_POSITION_FIXTURE ",role," target=",source.get_path()," floor=",hit.position," collider=",hit.collider.get_path()," capsule_clear=true rejected=",rejected)
			return true
	# Individual rejected probes are expected, not a permanent operation failure.
	# Exhausting the entire bounded search is a failure and cannot be erased later.
	operation_error = "no floor + clear actual capsule + sight within target ring " + str(source.get_path()) + " rejected=" + str(rejected)
	return false
@rpc("authority", "call_local", "reliable")
func near_target() -> void:
	var source = npc() if case_name == "red" else owl_door()
	if source == null: operation_error="missing actual target"; return
	floor_near(source)
@rpc("authority", "call_local", "reliable")
func clear_dialogue() -> void:
	if Util.Player().is_reading_messages(): Util.HUD().end_multiple_messages()
	if Util.Player().in_focus(): Util.Player().unfocus()
@rpc("authority", "call_local", "reliable")
func give_fixture(item: String) -> void:
	# Only isolated inventory provenance; never claimed as a real brewed potion.
	print("MATERIAL_ITEM_FIXTURE ",role," give_item ",item)
	Util.Player().give_item(item)
@rpc("authority", "call_local", "reliable")
func handoff() -> void:
	clear_dialogue()
	if case_name == "red": npc().emit("give_elixir")
	else: owl_door().interact()
@rpc("authority", "call_local", "reliable")
func enable_vote() -> void: auto_vote = true

func save_group(slot: int, expect_block: bool = false) -> bool:
	var result: Array = []
	saves().save(slot,func(header,error):result.assign([header,error]))
	if not check(await until(func():return not result.is_empty(),30),"save callback returns"): return false
	print("MATERIAL_SAVE slot=",slot," expected_block=",expect_block," result=",str(result))
	return check((str(result[1])!="") if expect_block else (str(result[1])==""),"save is blocked during vote" if expect_block else "whole group checkpoint committed")
func restore_group(slot: int, scene: String) -> bool:
	var old = weakref(Util.World())
	if not check(saves().load_slot(slot),"whole checkpoint load accepted"): return false
	return check(await until(func():return ready(scene) and Util.World()!=old.get_ref(),75),"new World plus complete player/barrier restoration")

func run() -> void:
	roster = [1]
	for peer in multiplayer.get_peers(): roster.append(peer)
	var entry = SEWER if case_name == "red" else DARK
	if not check(case_name in ["red","owl"],"known exact fixture case"): finish(false); return
	if not check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL),"normal tutorial campaign bootstrap"): finish(false); return
	if not check(await until(func():return ready(TUTORIAL),80),"real tutorial initial whole checkpoint completed"): finish(false); return
	_fixture_entry.rpc(entry)
	if not check(await until(func():return ready(entry),80),"real initial world and restored Player readiness"): finish(false); return
	if case_name == "red": await run_red()
	else: await run_owl()

@rpc("authority", "call_local", "reliable")
func _fixture_entry(entry: String) -> void:
	# Initial checkpoint is real and complete. This declared all-player map
	# fixture bypasses the campaign route, not readiness or any quest flag.
	print("MATERIAL_SCENE_FIXTURE ",role," tutorial initial checkpoint -> ",entry," skip_scene_save=true; not a natural campaign edge")
	Util.change_to_scene(entry, "", true)

func run_red() -> void:
	if not check(await until(func():return npc()!=null and npc()._coop_service._ready_peers.size()==players,20),"acolyte handshake accepted on full roster"): finish(false); return
	near_target.rpc(); await delay(0.6)
	if not await collect("initial_position"): finish(false); return
	npc().emit("talk"); await delay(0.5)
	# Explicit original semantic callback stimulus; dialogue/aiming is not the
	# target of this isolated protocol case. No talk/move flag assignment.
	clear_dialogue(); await delay(0.2); npc().emit("fade_and_teleport")
	if not check(await until(func():return npc()._is_at_permanent_location() and not npc().is_busy(),20),"original half-second workshop relocation settled"): finish(false); return
	clear_dialogue.rpc(); near_target.rpc(); await delay(0.7)
	if not await collect("before_fixture"): finish(false); return
	for row in reports.values():
		if not check(row.red==0 and not row.npc._has_consumed_red_elixir,"fresh uncompleted red task"): finish(false); return
	give_fixture.rpc("elixir_red"); await delay(0.7)
	if not await collect("before_competing_handoff"): finish(false); return
	for row in reports.values():
		if not check(row.red==1,"one real ordinary red inventory resource per endpoint"): finish(false); return
	# Original author command on each player; host's actual transaction selects
	# exactly one consenting requester. This does not call commit/consume RPCs.
	handoff.rpc()
	if not check(await until(func():return npc()._has_consumed_red_elixir and not npc()._coop_service.is_busy(),25),"real donor escrow and terminal ACK settled"): finish(false); return
	clear_dialogue.rpc(); await delay(0.4)
	if not await collect("after_competing_handoff"): finish(false); return
	var remaining=0; var donor=""
	for row in reports.values():
		remaining+=int(row.red)
		if not check(row.npc._has_consumed_red_elixir and row.held==0 and not row.quest_busy,"shared NPC flag and no unresolved escrow"): finish(false); return
		for value in row.npc._coop_red_receipts.values(): donor=str(value)
	if not check(remaining==players-1,"exactly one personal red consumed across entire team"): finish(false); return
	for row in reports.values():
		if not check(row.red==(0 if row.pid==donor else 1),"only canonical receipt donor lost potion"): finish(false); return
	npc().emit("go_to_sulfur")
	if not check(await until(func():return session().get_node("TravelCoordinator")._phase=="voting",8),"original invitation opens unanimous F6 vote"): finish(false); return
	if not await collect("unvoted_invitation"): finish(false); return
	for row in reports.values():
		if not check(row.scene==SEWER and not row.npc._has_gone_to_sulfur,"no preconsent departure or gone flag"): finish(false); return
	if not await save_group(2,true): finish(false); return
	enable_vote.rpc()
	if not check(await until(func():return ready(SULFUR),75),"real original one-second invitation plus Gate group arrival"): finish(false); return
	await delay(1.0)
	if not await collect("sulfur_arrival"): finish(false); return
	for row in reports.values():
		if not check(row.scene==SULFUR and row.npc._has_consumed_red_elixir and row.npc._has_gone_to_sulfur,"all endpoints actual sulfur3 and original cached NPC facts"): finish(false); return
	if "--material-check-cave-gate" in OS.get_cmdline_user_args():
		near_target.rpc()
		await delay(0.8)
		npc().emit("raise_gates")
		if not check(await until(func():return npc().cave_entrance_door.get("_door_unlocked") == true and not npc().is_busy(),20),"original cave gate unlocked"): finish(false); return
		if not await collect("cave_gate_open"): finish(false); return
		for row in reports.values():
			if not check(row.get("gate_unlocked") == true,"cave gate unlocked on "+str(row.role)): finish(false); return
	if not await save_group(1): finish(false); return
	if not await restore_group(1,SULFUR): finish(false); return
	await delay(1.0)
	if not await collect("sulfur_whole_restore"): finish(false); return
	for row in reports.values():
		if "--material-check-cave-gate" in OS.get_cmdline_user_args() and not check(row.get("gate_unlocked") == true,"cave gate retained across restore on "+str(row.role)): finish(false); return
		if not check(row.red==(0 if row.pid==donor else 1) and row.npc._has_consumed_red_elixir and row.npc._has_gone_to_sulfur,"whole restore preserves exact donor inventory and shared quest"): finish(false); return
	finish(not failed)

func run_owl() -> void:
	if not check(await until(func():return owl_door()!=null and owl_door()._joined and owl_door()._welcomed.size()==players-1,20),"token door full welcome ACK"): finish(false); return
	near_target.rpc(); await delay(0.6)
	give_fixture("token_owl"); await delay(1.0)
	if not await collect("owl_before_unlock"): finish(false); return
	for row in reports.values():
		if not check(row.owl.locked and row.owl.token_count==1,"one shared keychain token projected to each endpoint"): finish(false); return
	handoff.rpc()
	if not check(await until(func():return not owl_door().is_locked and not owl_door().is_busy(),20),"unique host token removal and exact count ACK settle"): finish(false); return
	clear_dialogue.rpc(); await delay(0.4)
	if not await collect("owl_unlocked"): finish(false); return
	for row in reports.values():
		if not check(row.scene==DARK and row.owl.token_count==0 and not row.owl.locked and not row.owl.insertion and row.owl.decal,"unlock remains separate from travel and all visuals/counts match"): finish(false); return
	if not await save_group(1): finish(false); return
	if not await restore_group(1,DARK): finish(false); return
	await delay(1.0)
	if not await collect("owl_whole_restore"): finish(false); return
	for row in reports.values():
		if not check(row.owl.token_count==0 and not row.owl.locked and not row.owl.insertion and row.owl.decal,"restored unlock did not restore consumed token"): finish(false); return
	finish(not failed)

func finish(ok: bool) -> void:
	if finished: return
	if session() != null and session().is_online():
		if multiplayer.is_server(): _finish.rpc(ok and not failed)
		else: _abort_request.rpc_id(1)
	else: _finish(false)

@rpc("any_peer", "call_remote", "reliable")
func _abort_request() -> void:
	if multiplayer.is_server(): _finish.rpc(false)

@rpc("authority", "call_local", "reliable")
func _finish(ok: bool) -> void:
	if finished: return
	finished=true
	print("MATERIAL_FINAL ",role," ",ok and not failed)
	await delay(0.5)
	get_tree().quit(0 if ok and not failed else 2)
