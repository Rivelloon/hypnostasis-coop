extends "res://scripts/coop/full_campaign_material_fixture.gd"
## PRIVATE: authored maps/puzzles; declared teleport and input-key fixtures.
## Card legacy-save coverage explicitly restores historical cards/receipts;
## reader fixtures use original scripts outside the authored world/doors.
const APARTMENT := "res://scenes/apartment/apartment1.scn"
const CARD_MAP := "res://scenes/slaughterhouse/slaughterhouse2.scn"
var mode := ""
var rows: Dictionary={}
var scene := ""
var old_context := ""
var card_reader_results: Dictionary={}
func _ready() -> void:
	process_mode=Node.PROCESS_MODE_ALWAYS
	started=Time.get_ticks_msec()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--reward-mechanisms="):mode=arg.get_slice("=",1)
	if mode=="":set_process(false);return
	players=3;case_name="reward_"+mode
	# Readiness sampling also runs on clients; run() itself is host-only.
	scene=CARD_MAP if mode=="card" else APARTMENT
func source() -> Node:
	var target="reward_card_upgrade.gd" if mode=="card" else "reward_rabbit.gd"
	for n in Util.World().find_children("*","Node",true,false):
		if n.get_script()!=null and n.get_script().resource_path.ends_with(target):return n
	return null
func settled() -> bool:return ready(scene) and not saves()._inventory_busy() and session().get_node("SharedItems").ready_for_checkpoint()
func tablets() -> Array:
	var out:Array=[]
	for n in Util.World().find_children("*","Node3D",true,false):
		if n is PickUp and not n.is_queued_for_deletion() and n.item_data.unique_name=="small_tablet_rabbit":out.append(n)
	return out
func send(peer: int,action: String,value: int=0) -> void:
	if peer==1:act(action,value)
	else:act.rpc_id(peer,action,value)
@rpc("authority","call_local","reliable")
func act(action: String,value: int=0) -> void:
	match action:
		"rabbit":source().emit(str(value))
		"near_card":floor_near(source())
		"card":
			source().emit("touch")
			source().interact(15)
			for c in source().correct_password:source().enter_password(c)
		"wrong":
			source().emit("touch")
			source().interact(15)
			for c in "!!!!!!":source().enter_password(c)
		"card_fixture":Util.Player().give_item("security_keycard_lv1")
		"legacy_card_fixture":
			# Host-only isolated inventory provenance, not a new level 3 upgrade.
			if multiplayer.is_server():
				print("CARD_LEGACY_FIXTURE replace level 2 with historical level 3")
				Util.Player().remove_item("security_keycard_lv2")
				Util.Player().give_item("security_keycard_lv3")
				session().get_node("SharedProgress")._flush_local(Util.Player())
		"legacy_receipts_fixture":
			print("CARD_LEGACY_FIXTURE load historical selected_level and receipts ",value)
			source().load_vars({"correct_password":source().correct_password,"selected_level":3,"_coop_reward_receipts":{"2":true,"3":true} if value==3 else {}})
		"card_readers":probe_card_readers()
		"die":Util.Player().set_health(0);Util.Player().die()
		"remember":old_context=source().get_node("CoopRewardTransaction").context()
		"stale":
			var tx=source().get_node("CoopRewardTransaction")
			if not multiplayer.is_server():tx._request.rpc_id(1,"stale-request",old_context,"check",{"index":3})
		"collect":
			if tablets().size()==1:
				Util.Player().global_position=tablets()[0].global_position+Vector3(0,0,.6)
				Util.Player().velocity=Vector3.ZERO
				await delay(.8)
				if tablets().size()==1:tablets()[0].interact()
@rpc("authority","call_local","reliable")
func inspect() -> void:
	var s=source()
	var row={"state":s.coop_reward_state(),"busy":s.get_node("CoopRewardTransaction").is_busy(),"context":s.get_node("CoopRewardTransaction").context(),"keys":session().get_node("SharedProgress")._read_keychain(Util.Player()),"tablet":item_count("small_tablet_rabbit"),"drops":tablets().size()}
	row.card_readers=card_reader_results.duplicate(true)
	var tx=s.get_node("CoopRewardTransaction")
	# Base ready() also checks a host-only initial-checkpoint flag; clients
	# leave that flag set. Use the actual per-endpoint product readiness here.
	row.source_ready=Ready.ready(session(),Util.World()) and Util.World().scene_file_path==scene and not get_tree().paused and not saves()._inventory_busy() and session().get_node("SharedItems").ready_for_checkpoint() and tx.context()!="" and (multiplayer.is_server() or tx._state_context==tx.context())
	row.readiness_details={"scene":scene,"world":Util.World().scene_file_path,"ready":ready(scene),"inventory_busy":saves()._inventory_busy(),"items_ready":session().get_node("SharedItems").ready_for_checkpoint(),"state_context":tx._state_context,"peers":session().peers_in_scene().size(),"world_ready":Ready.ready(session(),Util.World()),"paused":get_tree().paused,"initial":get_node("/root/CoopBootstrap")._need_initial_checkpoint}
	row.blockers=[]
	for group in ["CoopInventoryTransactions","CoopNarrativeSequences"]:
		for service in get_tree().get_nodes_in_group(group):
			if service.has_method("is_busy") and service.is_busy():row.blockers.append(str(service.get_path()))
	if multiplayer.is_server():rows[1]=row
	else:report_rows.rpc_id(1,row)
@rpc("any_peer","call_remote","reliable")
func report_rows(row: Dictionary) -> void:
	if multiplayer.is_server() and multiplayer.get_remote_sender_id() in roster:rows[multiplayer.get_remote_sender_id()]=row
func gather(label: String) -> bool:
	rows.clear();inspect.rpc()
	var ok=await until(func():return rows.size()==players,6)
	print("REWARD_MECHANISM_SNAPSHOT ",label," ",JSON.stringify(rows))
	return check(ok,"all endpoint reports "+label)
func settled_after() -> bool:
	await delay(1.3)
	clear_dialogue.rpc()
	return check(await until(settled,15),"transactions and pending delivery settled")
func run() -> void:
	roster=[1]+Array(multiplayer.get_peers())
	scene=CARD_MAP if mode=="card" else APARTMENT
	if "--reward-cold" in OS.get_cmdline_user_args():
		if not check(saves().load_slot(3),"cold exact-team checkpoint accepted"):finish(false);return
		if not check(await until(settled,80),"cold all players restored"):finish(false);return
		await delay(1)
		if not await gather("cold"):finish(false);return
		var total:=0
		for row in rows.values():
			total+=int(row.tablet)
			check(row.state.remaining==0 and row.state.receipts.has("tablet") and row.drops==0,"cold unique-world receipt restored before readiness")
		check(total==1,"cold physical reward still belongs to only its collector")
		act.rpc("rabbit",3)
		if not await settled_after():finish(false);return
		check(tablets().is_empty(),"cold replay cannot duplicate reward")
		finish(not failed);return
	if not check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL),"new campaign"):finish(false);return
	if not check(await until(func():return ready(TUTORIAL),70),"tutorial initial checkpoint"):finish(false);return
	_fixture_entry.rpc(scene)
	if not check(await until(func():return settled() and source()!=null,70),"original map adapter ready"):finish(false);return
	await delay(1.5)
	if mode=="fault":await run_fault()
	elif mode=="card":await run_card()
	else:await run_rabbit()
func run_fault() -> void:
	if not await save_group(0):finish(false);return
	var tx=source().get_node("CoopRewardTransaction")
	tx.set_script(load("res://scripts/coop/reward_transaction_fault.gd"))
	tx.hold_confirmations=true
	send(int(roster[1]),"rabbit",0)
	if not check(await until(func():return tx._job.get("phase","")=="result",8),"actual commit awaits suppressed final ACK"):finish(false);return
	check(source().num_rabbits==3,"world mutation occurred before fault")
	tx._job.deadline=Time.get_ticks_msec()-1
	if not check(await until(func():return tx.requires_checkpoint() and session().get_node("CampaignItems").requires_checkpoint(),5),"unknown final outcome holds reward operations for checkpoint recovery"):finish(false);return
	if not await save_group(1,true):finish(false);return
	if not await restore_group(0,scene):finish(false);return
	if not check(await until(settled,15),"valid checkpoint releases all transaction holds"):finish(false);return
	await delay(1)
	if not await gather("fault_recovered"):finish(false);return
	for row in rows.values():check(row.state.remaining==4 and row.drops==0 and not row.busy,"world and receipt restore together after unknown confirmation")
	finish(not failed)
func run_rabbit() -> void:
	if not await save_group(0):finish(false);return
	# Replace only the private ACK receiver after the actual adapter exists.
	source().get_node("CoopRewardTransaction").set_script(load("res://scripts/coop/reward_transaction_fault.gd"))
	send(int(roster[1]),"rabbit",0)
	if not check(await until(func():return source().num_rabbits==3,8),"client first rabbit commits"):finish(false);return
	if not await settled_after():finish(false);return
	check(not source().get_node("CoopRewardTransaction").drop_once,"lost final ACK injected and recovered")
	# Two teammates submit the same original interaction concurrently.
	act.rpc("rabbit",1)
	if not await settled_after():finish(false);return
	check(source().num_rabbits==2,"concurrent same-rabbit checks count once")
	send(1,"rabbit",2)
	if not await settled_after():finish(false);return
	if not await gather("three_checked"):finish(false);return
	for row in rows.values():check(row.state.remaining==1 and row.state.checked==[true,true,true,false],"split exploration merged on every endpoint")
	act.rpc("remember")
	if not await save_group(1) or not await restore_group(1,scene):finish(false);return
	act.rpc("stale");await delay(1)
	check(source().num_rabbits==1 and tablets().is_empty(),"old checkpoint request cannot complete current puzzle")
	send(int(roster[2]),"rabbit",3)
	if not await settled_after():finish(false);return
	if not await gather("solved"):finish(false);return
	for row in rows.values():check(row.state.remaining==0 and row.drops==1,"one original tablet and solved state on all endpoints")
	if not await save_group(2) or not await restore_group(2,scene):finish(false);return
	act.rpc("rabbit",3)
	if not await settled_after():finish(false);return
	check(tablets().size()==1 and source()._coop_reward_receipts.has("tablet"),"uncollected receipt restores before replay")
	send(int(roster[1]),"collect");await delay(2)
	if not await gather("collected"):finish(false);return
	var total:=0
	for row in rows.values():total+=int(row.tablet)
	check(total==1 and tablets().is_empty(),"physical tablet belongs to exactly one collector")
	if not await save_group(3) or not await restore_group(3,scene):finish(false);return
	act.rpc("rabbit",3)
	if not await settled_after():finish(false);return
	check(tablets().is_empty(),"collected unique reward remains consumed across restore")
	# Persistence validator must reject invalid extension types, but accept legacy.
	var validate=load("res://scripts/coop/reward_transaction.gd")
	check(validate.valid_receipts({"tablet":true}) and not validate.valid_receipts({"tablet":"true"}),"receipt types validated")
	finish(not failed)
func card_party_ready() -> bool:
	# Loading the player is earlier than receiving the source's current
	# authoritative password/receipt snapshot. Do not type six characters in
	# one script frame against a source that is still being restored.
	var end=Time.get_ticks_msec()+15000
	while Time.get_ticks_msec()<end:
		rows.clear();inspect.rpc()
		await until(func():return rows.size()==players,3)
		var ok=rows.size()==players
		for row in rows.values():ok=ok and row.source_ready and row.blockers.is_empty() and row.state.password==source().correct_password
		if ok:return check(true,"all peers accepted authoritative card state and idle generation")
		await delay(.1)
	print("CARD_READINESS_FAILED ",JSON.stringify(rows))
	return check(false,"all peers accepted authoritative card state and idle generation")
func probe_card_readers() -> void:
	card_reader_results.clear()
	var donor: LockCardReader=null
	for node in Util.World().find_children("*","Node3D",true,false):
		if node is LockCardReader:donor=node;break
	if donor==null:return
	# Reuse the real reader script/material with a real DoorTeleport target.
	# Keep these nodes under the private driver so no authored door is unlocked.
	for level in [1,2]:
		print("CARD_READER_FIXTURE_BEGIN ",role," level=",level," script=",donor.get_script().resource_path)
		var door=DoorTeleport.new()
		door.name="CardReaderFixture%d_%d" % [level,get_child_count()]
		door.persist=false
		door.is_locked=true
		var reader: LockCardReader=donor.get_script().new()
		reader.name="Reader"
		reader.keycard_name="security_keycard_lv%d" % level
		reader.locked=true
		# Copy only the required visual resources, not live-node signal bindings.
		var mesh=MeshInstance3D.new()
		mesh.name="Cube_003"
		mesh.mesh=donor.mesh.mesh
		mesh.set_surface_override_material(1,donor.mesh.get_surface_override_material(1))
		reader.add_child(mesh)
		reader.light_unlocked=SpotLight3D.new()
		reader.light_locked=SpotLight3D.new()
		reader.add_child(reader.light_unlocked)
		reader.add_child(reader.light_locked)
		door.add_child(reader)
		door.lock=reader
		add_child(door)
		reader.remove_from_group("Persist")
		reader.set_disabled(true)
		reader.interact()
		var disabled_kept=reader.locked and door.is_locked
		reader.set_disabled(false)
		reader.interact()
		card_reader_results[str(level)]={"disabled_kept":disabled_kept,"reader_unlocked":not reader.locked,"door_unlocked":not door.is_locked,"green_light":reader.light_unlocked.visible,"red_light":reader.light_locked.visible}
		print("CARD_READER_FIXTURE_DONE ",role," level=",level," result=",JSON.stringify(card_reader_results[str(level)]))
		# The MP reader's NetSounds watcher and sound creation are deferred and
		# capture this reader. Keep these four tiny non-Persist fixtures alive
		# under the private driver until exit, rather than freeing their captures.
func verify_card_readers(label: String,level_owned: int) -> bool:
	act.rpc("card_readers")
	if not await gather(label):return false
	for row in rows.values():
		check(row.card_readers.size()==2,"both original card reader fixtures exist "+label)
		for level in [1,2]:
			var result: Dictionary=row.card_readers.get(str(level),{})
			var allowed=level<=level_owned
			check(result.get("disabled_kept",false),"powered-off reader keeps door locked "+label+" level "+str(level))
			check(result.get("reader_unlocked")==allowed and result.get("door_unlocked")==allowed and result.get("green_light")==allowed and result.get("red_light")== (not allowed),"original card reader access and door/lights agree "+label+" level "+str(level))
	clear_dialogue.rpc()
	return not failed
func run_card() -> void:
	act.rpc("near_card");send(int(roster[1]),"card_fixture");await delay(2)
	clear_dialogue.rpc()
	if not await gather("initial_key"):finish(false);return
	for row in rows.values():check(row.keys.get("security_keycard_lv1",0)==1,"shared initial card")
	if not await verify_card_readers("level1_access",1):finish(false);return
	if not await save_group(0):finish(false);return
	send(int(roster[1]),"card",2)
	if not check(await until(func():return source().get_node("CoopRewardTransaction").is_busy(),4),"upgrade begins before interruption"):finish(false);return
	send(int(roster[1]),"die")
	if not await settled_after():finish(false);return
	check(source()._coop_reward_receipts.is_empty(),"death during upgrade delay does not commit")
	if not await gather("cancelled_by_death"):finish(false);return
	for row in rows.values():check(row.keys.get("security_keycard_lv1",0)==1 and not row.keys.has("security_keycard_lv2"),"interrupted upgrade retains shared original card")
	if not await restore_group(0,scene):finish(false);return
	act.rpc("near_card");await delay(.7)
	if not await card_party_ready():finish(false);return
	send(int(roster[1]),"wrong");await delay(1.5);clear_dialogue.rpc()
	check(source()._coop_reward_receipts.is_empty(),"wrong password has no reward")
	send(int(roster[1]),"card",2)
	if not check(await until(func():return source().get_node("CoopRewardTransaction").is_busy(),4),"delayed upgrade enters save fence"):finish(false);return
	check(saves()._inventory_busy(),"shared save blocked during authored upgrade delay")
	if not await settled_after():finish(false);return
	if not await gather("lv2"):finish(false);return
	for row in rows.values():check(row.keys.get("security_keycard_lv2",0)==1 and not row.keys.has("security_keycard_lv1"),"one shared upgrade replaces old card")
	if not await save_group(1) or not await restore_group(1,scene):finish(false);return
	act.rpc("near_card");await delay(.6)
	if not await card_party_ready():finish(false);return
	act.rpc("card")
	if not await settled_after():finish(false);return
	if not await gather("repeat_lv2"):finish(false);return
	for row in rows.values():check(row.keys.get("security_keycard_lv2",0)==1 and not row.keys.has("security_keycard_lv1") and not row.keys.has("security_keycard_lv3") and row.state.receipts.has("2") and not row.state.receipts.has("3"),"competing repeat upgrades retain one shared level2 card")
	check(not source().coop_reward_quote(1,"upgrade",{"password":source().correct_password,"level":3}).get("ok",false),"host rejects removed level3 upgrade request")
	if not await save_group(2) or not await restore_group(2,scene):finish(false);return
	act.rpc("near_card");await delay(.6)
	if not await card_party_ready():finish(false);return
	act.rpc("card")
	if not await settled_after():finish(false);return
	if not await gather("restored_lv2"):finish(false);return
	for row in rows.values():check(row.keys.get("security_keycard_lv2",0)==1 and not row.keys.has("security_keycard_lv1") and not row.keys.has("security_keycard_lv3") and row.state.receipts.has("2") and not row.state.receipts.has("3"),"level2 card and receipt survive same-map load/retry without level3")
	var legacy_password: String=source().correct_password
	send(1,"legacy_card_fixture")
	act.rpc("legacy_receipts_fixture",3)
	await delay(2)
	if not await gather("legacy_lv3_fixture"):finish(false);return
	for row in rows.values():check(row.keys.get("security_keycard_lv3",0)==1 and not row.keys.has("security_keycard_lv1") and not row.keys.has("security_keycard_lv2") and row.state.receipts=={"2":true,"3":true},"declared legacy level3 card and historical receipts installed on every endpoint")
	if not await save_group(3) or not await restore_group(3,scene):finish(false);return
	act.rpc("near_card");await delay(.6)
	if not await card_party_ready():finish(false);return
	act.rpc("card")
	if not await settled_after():finish(false);return
	if not await gather("restored_legacy_lv3"):finish(false);return
	for row in rows.values():check(row.keys.get("security_keycard_lv3",0)==1 and not row.keys.has("security_keycard_lv1") and not row.keys.has("security_keycard_lv2") and row.state.receipts=={"2":true,"3":true} and row.state.password==legacy_password,"historical level3 card/password/both receipts survive load and retry without downgrade")
	if not await verify_card_readers("legacy_level3_access",3):finish(false);return
	# Pre-adapter saves can own level 3 without any co-op reward receipts.
	act.rpc("legacy_receipts_fixture",0)
	send(int(roster[1]),"card")
	if not await settled_after():finish(false);return
	if not await gather("legacy_lv3_without_receipts"):finish(false);return
	for row in rows.values():check(row.keys.get("security_keycard_lv3",0)==1 and not row.keys.has("security_keycard_lv1") and not row.keys.has("security_keycard_lv2") and row.state.receipts.is_empty(),"legacy level3 without receipts cannot mint a lower card or upgrade receipt")
	finish(not failed)
