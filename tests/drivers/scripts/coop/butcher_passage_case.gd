extends "res://scripts/coop/full_campaign_material_fixture.gd"

const SCENE := "res://scenes/slaughterhouse/slaughterhouse3.scn"
const GUARD := "ViewportContainer/Viewport/NavigationRegion3D/slaughterhouse3/butcher_guard"
var mode_name := "gate"
var moved := false
var denied := false

func _ready() -> void:
	if "--butcher-passage-four" not in OS.get_cmdline_user_args():
		set_process(false)
		return
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--passage-timing="): mode_name = arg.get_slice("=",1)
	players = 4
	started = Time.get_ticks_msec()

func guard() -> Node3D: return Util.World().get_node(GUARD)

@rpc("authority","call_local","reliable")
func at_door() -> void:
	clear_dialogue()
	var p := Util.Player()
	p.global_position = guard().global_position + Vector3.RIGHT * 1.8
	p.velocity = Vector3.ZERO
	moved = false
	denied = false

@rpc("authority","call_local","reliable")
func use_door(mode: String) -> void:
	var p := Util.Player()
	var g := guard()
	var button = g.get_node("StaticBody3D")
	if mode in ["mask","approve"]:
		var item := "head_butcher_mask" if mode == "mask" else "body_butcher_apron"
		if not p.has_item(item):
			if not check(p.give_item(item), "costume fixture fits inventory"): return
		if not check(await until(func(): return p.has_item(item),2), "original item check sees costume"): return
	if mode == "follow":
		# Older checkpoints saved the button with inherited process mode.
		var legacy := {}
		FS.save_default(button,legacy)
		button.save_vars(legacy)
		legacy.process_mode = Node.PROCESS_MODE_INHERIT
		FS.load_default(button,legacy)
		button.load_vars(legacy)
		if not check(not (p.has_item("head_butcher_mask") and p.has_item("body_butcher_apron")), "follower lacks full costume"): return
	button.interact()
	if mode == "contend": return
	if mode == "now":
		button.interact()
		check(button.is_busy() and session().get_node("TravelCoordinator").inventory_transaction_block_reason() == "transaction","crossing blocks competing travel")
	if mode not in ["follow","now"]:
		if not check(await until(func():return p.is_reading_messages() and not p.hud.messages.is_empty(),2), "original dialogue visible"): return
		print("GATE_DIALOGUE ",mode," ",p.hud.messages)
		if mode == "approve":
			await delay(1.4)
		denied = p.is_reading_messages() and g.visible
		for i in 12:
			if not p.is_reading_messages(): break
			p.hud.simple_message.visible_ratio = 1.0
			p.hud.next_message()
			await delay(0.15)
	await delay(1.0)
	moved = p.global_position.distance_to(g.global_position) < 0.8 and not p.is_frozen()

@rpc("authority","call_local","reliable")
func observe(id: int) -> void:
	var g := guard()
	var button = g.get_node("StaticBody3D")
	var shape = button.get_node("CollisionShape3D")
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape.shape
	q.transform = shape.global_transform
	q.collision_mask = button.collision_layer
	var reachable := false
	for hit in g.get_world_3d().direct_space_state.intersect_shape(q,64):
		if hit.collider == button: reachable = true
	var row := {"reading":Util.Player().is_reading_messages(),"frozen":Util.Player().is_frozen(),"away":not g.visible and g.process_mode == Node.PROCESS_MODE_DISABLED,
		"collider":reachable, "moved":moved, "denied":denied}
	if multiplayer.is_server(): reports[1] = row
	else: report.rpc_id(1,id,row)

func snapshot() -> Dictionary:
	sample_id += 1
	reports.clear()
	observe.rpc(sample_id)
	check(await until(func():return reports.size()==4,5), "four observations")
	print("GATE_OBSERVATIONS ",reports)
	return reports.duplicate(true)

func press(peer: int, mode: String) -> void:
	use_door.rpc_id(peer,mode)
	await delay(5.0)

func run() -> void:
	roster = [1]
	roster.append_array(multiplayer.get_peers())
	if not check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL),"tutorial start"): finish(false); return
	if not check(await until(func():return ready(TUTORIAL),75),"tutorial checkpoint"): finish(false); return
	if mode_name not in ["gate","drop"]:
		var map := "res://scenes/room.scn" if mode_name=="room" else ("res://scenes/venue/venue1.scn" if mode_name=="venue" else SCENE)
		_fixture_entry.rpc(map)
		if not check(await until(func():return ready(map),75),"timing map loaded"): finish(false); return
		await delay(2)
		clear_dialogue.rpc()
		await delay(.5)
		if mode_name == "venue": finish(await venue_sequence())
		else: finish(await readiness_sequence())
		return
	_fixture_entry.rpc(SCENE)
	if not check(await until(func():return ready(SCENE),75),"original guard map"): finish(false); return
	if not check(await until(func():return session().get_node("SharedItems").ready_for_checkpoint(),20),"equipment sync settled"): finish(false); return
	if not await save_group(2): finish(false); return
	if mode_name == "drop": finish(await lost_reader()); return
	for opener in [roster[1],1]:
		at_door.rpc()
		await delay(0.6)
		await press(opener,"mask")
		var refused := await snapshot()
		if not check(refused[opener].denied and not refused[opener].away and not refused[opener].moved,"mask alone refused"): finish(false); return
		use_door.rpc_id(opener,"approve")
		await delay(.6)
		for peer in roster:
			if peer != opener: use_door.rpc_id(peer,"contend")
		await delay(.32)
		var contention := await snapshot()
		if not check(contention[opener].reading,"first entrant still reading approval"): finish(false); return
		for peer in roster:
			if peer != opener and not check(not contention[peer].reading and not contention[peer].frozen and not contention[peer].away,"other visitors cannot interrupt approval"): finish(false); return
		await delay(3.2)
		var opened := await snapshot()
		for row in opened.values():
			if not check(row.away and row.collider,"guard dismissed and physical use collider remains"): finish(false); return
		if not check(opened[opener].moved,"disguised first entrant crossed"): finish(false); return
		if not check(await until(func():return session().get_node("SharedItems").ready_for_checkpoint(),20),"admitted state settled"): finish(false); return
		for peer in roster:
			if peer != opener: use_door.rpc_id(peer,"now")
		await delay(.11)
		if not await save_group(1,true): finish(false); return
		await delay(1.4)
		var immediate := await snapshot()
		for peer in roster:
			if not check(immediate[peer].moved and not immediate[peer].frozen,"immediate follow without save or reload"): finish(false); return
		if not await save_group(3): finish(false); return
		if not await restore_group(3,SCENE): finish(false); return
		at_door.rpc()
		await delay(0.7)
		var restored := await snapshot()
		for row in restored.values():
			if not check(row.away and row.collider,"saved admission retained on reload"): finish(false); return
		for peer in roster:
			if peer != opener:
				use_door.rpc_id(peer,"follow")
				await delay(.37)
		await delay(1.8)
		var crossed := await snapshot()
		for peer in roster:
			if peer != opener and not check(crossed[peer].moved,"teammate without costume crossed and regained control"): finish(false); return
		if opener != 1 and not await restore_group(2,SCENE): finish(false); return
	finish(not failed)

const MEMORY_PATH = "ViewportContainer/Viewport/NavigationRegion3D/slaughterhouse3/SequenceSlaughterMemories"
func sequence() -> Node:
	if mode_name == "room": return get_node("/root/CoopRoomSequence")
	return Util.World().get_node(MEMORY_PATH)

@rpc("authority","call_local","reliable")
func gather(index: int) -> void:
	var p := Util.Player()
	var seq := sequence()
	if mode_name == "room":
		var source = Util.World().get_node("ViewportContainer/Viewport/Map/laptop1/StaticBody3D")
		var helper = preload("res://scripts/coop/party_feedback_case.gd").new()
		check(helper.floor_near(source),"laptop floor")
		helper.free()
		if index == 0: p.give_item("laptop_charger")
	else:
		p.global_position = seq.to_global(Vector3(.5 if index%2 else -.5,0,1.65 if index<2 else 2.65))
	p.velocity = Vector3.ZERO

@rpc("authority","call_local","reliable")
func confirm(yes: bool) -> void:
	sequence().vote(yes)

func voting(seq: Node) -> bool:
	return (seq._mode if mode_name=="room" else seq._phase) == "voting"

func idle(seq: Node) -> bool:
	return (seq._mode if mode_name=="room" else seq._phase) == ""

func propose(seq: Node) -> bool:
	if not voting(seq):
		if mode_name=="room": seq.request_begin()
		else: seq.emit("room_entered")
	return await until(func():return voting(seq),18)

func readiness_sequence() -> bool:
	var seq := sequence()
	if mode_name != "room" and not await until(func():return seq._sync_ready() and seq._snapshot_peers.is_empty(),10): return false
	for i in roster.size(): gather.rpc_id(roster[i],i)
	await delay(1.5)
	for peer in roster:
		if not check(seq._inside(seq._actor(peer)),"inside "+str(peer)+" at "+str(seq._actor(peer).global_position)): return false
	if not check(await propose(seq),"first offer"): return false
	var old_epoch = seq._epoch
	confirm.rpc_id(roster[1],true)
	if not check(await until(func():return seq._votes.has(roster[1]),3),"first real client vote"): return false
	confirm.rpc_id(roster[2],false)
	if not check(await until(func():return idle(seq),4),"decline cancels offer"): return false
	if mode_name=="room":
		if not check(Util.Player().has_item("laptop_charger"),"decline preserved charger"): return false
	elif not check(not seq._door_closed,"decline kept door open"): return false
	await delay(.45)
	if not check(await propose(seq),"can re-offer"): return false
	var last = roster[3]
	if mode_name=="room": seq._host_vote(last,old_epoch,1,true,false)
	else: seq._host_vote(last,old_epoch,true)
	if not check(not seq._votes.has(last),"obsolete vote cannot satisfy new offer"): return false
	for peer in roster.slice(0,3): confirm.rpc_id(peer,true)
	if not check(await until(func():return seq._votes.size()==3,4),"three real votes, no premature start"): return false
	# Deterministic transport ordering fixture. Last visitor really stands inside.
	# Only the server replica has a stale pose when the vote handler runs.
	var actor=seq._actor(last)
	var fresh=actor.global_position
	actor.global_position=fresh+Vector3.RIGHT*35
	if mode_name=="room": seq._host_vote(last,seq._epoch,1,true,false)
	else: seq._host_vote(last,seq._epoch,true)
	var held: bool = voting(seq) and seq._votes.has(last)
	actor.global_position=fresh
	if not check(held,"vote retained with stale remote pose, door still open"): return false
	if mode_name=="room":
		if not check(await until(func():return seq._stage==1 and seq._mode=="playing",15),"all readers confirmed and page opened without second vote"): return false
		return check(not Util.Player().has_item("laptop_charger") and seq._laptop()._powered,"single charger consumed after preparation")
	if not check(await until(func():return seq._door_closed and idle(seq),10),"door closed once after fresh position and prepare"): return false
	return check(not Util.Player().is_frozen(),"door closed and player released")

func servant() -> Node: return Util.World().get_node("NPCs/Normal/masked_servant_entrance")

@rpc("authority","call_local","reliable")
func visit(id: int, entering: bool, armed: bool) -> void:
	var p := Util.Player()
	var n := servant()
	var from_side=n.door_man_position_exit_ref if entering else n.door_man_position_enter_ref
	if entering and not armed:
		p.global_position=from_side.global_position
		p.velocity=Vector3.ZERO
	if armed:
		p.give_item("weapon_g17")
		if not check(await until(func():return p.has_any_weapon() and not p.is_frozen() and not p.is_reading_messages(),5),"contraband equipped before visit"): return
	await delay(.55)
	print("VENUE_SIDE from=",p.global_position," enter=",n.door_man_position_enter_ref.global_position," exit=",n.door_man_position_exit_ref.global_position," rot=",n.global_rotation_degrees," servant=",n.servant_type)
	var ok: bool = p.global_position.distance_to(from_side.global_position)<1.0
	var button: Node
	for b in n.find_children("*","",true,false):
		if b is TriggerButton and b.target == n and b.can_process(): button=b; break
	if ok and button != null:
		button.interact()
		ok=await until(func():return p.is_reading_messages() and not p.hud.messages.is_empty(),4)
		print("VENUE_VISITOR ",role," entering=",entering," rotation=",n.global_rotation_degrees," invitation=",p.has_item("invitation")," weapon=",p.has_any_weapon()," script=",n.get_script().resource_path," messages=",p.hud.messages)
		for i in 24:
			if not p.is_reading_messages() or p.hud._use_choice: break
			p.hud.simple_message.visible_ratio=1.0
			p.hud.next_message()
			await delay(.12)
		await delay(.85)
		var dest = n.door_man_position_enter_ref if entering and not armed else n.door_man_position_exit_ref
		if armed:
			ok=ok and p.has_any_weapon()
			print("VENUE_ARMED refused_at_exit=",p.global_position.distance_to(dest.global_position)<.85," read=",ok," frozen=",p.is_frozen()," reading=",p.is_reading_messages()," inventory=",p._is_inventory_open()," crossing=",n._crossing)
		ok=ok and not p.is_frozen() and not p.is_reading_messages() and p.global_position.distance_to(dest.global_position)<.85
	else: ok=false
	var row={"ok":ok,"position":str(p.global_position),"rotation":str(n.global_rotation_degrees)}
	if multiplayer.is_server(): reports[1]=row
	else: report.rpc_id(1,id,row)

func venue_sequence() -> bool:
	give_fixture("invitation")
	if not check(await until(func():return Util.Player().has_item("invitation") and session().get_node("SharedItems").ready_for_checkpoint(),10),"invitation fixture"): return false
	await delay(1)
	if not await save_group(2): return false
	for step in [[roster[1],true],[1,true],[roster[2],true],[roster[1],false],[roster[3],true],[1,false],[1,true,true]]:
		sample_id+=1
		reports.clear()
		visit.rpc_id(step[0],sample_id,step[1],step.size()>2)
		if not check(await until(func():return reports.has(step[0]),9),"visitor finished"): return false
		print("VENUE_VISIT ",step," ",reports)
		if not check(reports[step[0]].ok,"visitor personal direction"): return false
		await delay(.55)
		if step[0]==1 and step[1] and step.size()==2:
			if not await save_group(3) or not await restore_group(3,"res://scenes/venue/venue1.scn"): return false
			await delay(1)
	return true

# Clean LAN disconnect during the original approval text. The reconnecting
# visitor returns with their original test identity and a new transport ID.
var rejoin_at := 0

func _process(delta: float) -> void:
	if rejoin_at>0 and Time.get_ticks_msec()>=rejoin_at and Util.is_in_main_menu() and session()!=null and session().can_connect_here():
		rejoin_at=0
		print("GATE_CLIENT_REJOIN")
		session().join("127.0.0.1")
	super(delta)

@rpc("authority","call_remote","reliable")
func hold_dialogue(id: int) -> void:
	var p = Util.Player()
	guard().get_node("StaticBody3D").interact()
	if not check(await until(func():return p.is_reading_messages(),3),"approval open before disconnect"): return
	print("GATE_BEFORE_DISCONNECT ",p.hud.messages)
	rejoin_at=Time.get_ticks_msec()+8500
	report.rpc_id(1,id,{"reading":true})

func lost_reader() -> bool:
	var reader = roster[1]
	var original_id=saves().player_id_for_peer(reader)
	at_door.rpc()
	give_fixture.rpc_id(reader,"head_butcher_mask")
	give_fixture.rpc_id(reader,"body_butcher_apron")
	await delay(1.2)
	if not await save_group(2): return false
	var key=str(guard().get_path())
	var locks=session().get_node("TalkLocks")
	sample_id+=1
	hold_dialogue.rpc_id(reader,sample_id)
	if not check(await until(func():return reports.has(reader) and locks._locks.get(key)==reader,5),"guest holds conversation"): return false
	multiplayer.multiplayer_peer.disconnect_peer(reader,false)
	if not check(await until(func():return not reader in multiplayer.get_peers() and not locks._locks.has(key),6),"disconnect released guard lock"): return false
	if not check(guard().visible,"unread approval did not admit team"): return false
	await press(1,"mask")
	if not check(denied and not moved,"host can speak after disconnect, mask alone still refused"): return false
	if not check(await until(func():return multiplayer.get_peers().size()==3 and saves()._join_wait_peers.size()==1 and session().get_node("CampaignAdmission").can_restore_checkpoint(),65),"same profile back for checkpoint"): return false
	if not await restore_group(2,SCENE): return false
	roster=[1]
	roster.append_array(multiplayer.get_peers())
	var returning := 0
	for peer in roster:
		if saves().player_id_for_peer(peer)==original_id: returning=peer
	if not check(returning>1 and returning!=reader,"same identity new connection"): return false
	at_door.rpc()
	await delay(.8)
	await press(returning,"approve")
	var state=await snapshot()
	for row in state.values():
		if not check(row.away and row.collider,"all peers see reopened passage after recovery"): return false
	return check(state[returning].moved,"returning visitor can complete original approval")
