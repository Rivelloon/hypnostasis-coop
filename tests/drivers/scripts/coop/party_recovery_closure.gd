extends "res://scripts/coop/full_campaign_material_fixture.gd"
## PRIVATE original-engine boundary tests. New tutorial parties, declared map,
## item/position stimuli and message-loss shims, never an earned playthrough.
const Store = preload("res://scripts/coop/checkpoint_store.gd")
var hooked: Node
var rejoin := false
var rejoin_after := 0
var want_rejoin := false
var baseline: Dictionary = {}
var answers: Dictionary = {}
var current_scene := TUTORIAL
var guest := 0

func _ready() -> void:
	process_mode=Node.PROCESS_MODE_ALWAYS
	started=Time.get_ticks_msec()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--recovery-case="): case_name=arg.get_slice("=",1)
		elif arg.begins_with("--recovery-players="): players=int(arg.get_slice("=",1))
	if case_name.is_empty(): set_process(false);return
	TranslationServer.set_locale("zh_CN")
	print("RECOVERY_SCOPE declared original tutorial/dark-room party; ordinary items, local placement, death entry and dropped application receipts; no balance/Steam/visual claim")

func hook(node: Node,script: Script) -> void:
	var values: Dictionary={}
	for property in node.get_property_list():
		if int(property.usage) & PROPERTY_USAGE_SCRIPT_VARIABLE: values[property.name]=node.get(property.name)
	node.set_script(script)
	for key in values: node.set(key,values[key])

func _process(_delta: float) -> void:
	if finished: return
	if Time.get_ticks_msec()-started>420000: check(false,"case deadline");finish(false);return
	var s=session()
	if s==null or not s.is_node_ready() or not s.has_node("RescueCoordinator"): return
	if hooked!=s:
		hook(s.get_node("MPSaves"),preload("res://scripts/coop/recovery_fault_saves.gd"))
		hook(s.get_node("RescueCoordinator"),preload("res://scripts/coop/recovery_fault_rescue.gd"))
		hooked=s
		print("RECOVERY_SHIMS attached; existing runtime fields preserved")
	if rejoin and Time.get_ticks_msec()>=rejoin_after and Util.is_in_main_menu() and s.can_connect_here():
		rejoin=false;s.join("127.0.0.1")
	if not s.is_online(): return
	role="host" if multiplayer.is_server() else "guest-"+str(multiplayer.get_unique_id())
	if not began and multiplayer.is_server() and multiplayer.get_peers().size()==players-1 and not s.get_node("CampaignAdmission").connection_pending():
		began=true;run.call_deferred()

func check(ok: bool,label: String) -> bool:
	print("RECOVERY_CHECK ","PASS " if ok else "FAIL ",role," ",label)
	failed=failed or not ok
	return ok
func rescue() -> Node: return session().get_node("RescueCoordinator")
func settled() -> bool:
	return ready(current_scene) and not saves().loading() and not saves().saving() and not saves()._inventory_busy() and session().get_node("SharedItems").ready_for_checkpoint()

@rpc("authority","call_local","reliable")
func command(action: String, data: Variant=null) -> void:
	var p=Util.Player()
	match action:
		"setup":
			for i in range(3): p.give_item("gauze")
		"add": p.give_item(str(data))
		"storage":
			Util.open_external_storage()
			check(p.storage_inventory_data.pick_up_item_data(Items.item_table.gauze.duplicate()),"declared gauze inserted through original storage grid")
			Util.close_external_storage()
		"close_dialogue": p.hud.end_multiple_messages()
		"die": p.die()
		"position": p.global_position=data;p.velocity=Vector3.ZERO
		"rescue": rescue().request(int(data))
		"rescue_fault": rescue().faults=data
		"save_fault": saves().faults=data
		"clear_faults": saves().faults.clear();rescue().faults.clear()
		"rejoin":
			rejoin=true;rejoin_after=Time.get_ticks_msec()+int(data if data!=null else 3000)
		"key":
			var e:=InputEventKey.new();e.keycode=int(data);e.pressed=true
			Input.parse_input_event(e)
			await delay(.08)
			e=InputEventKey.new();e.keycode=int(data);e.pressed=false;Input.parse_input_event(e)
		"client_save":
			saves().save(2,func(header,error): answers["first"]=[header,error])
			var pending=saves()._save_ticket
			saves().save(3,func(header,error): answers["second"]=[header,error])
			saves()._save_reply(pending-1,"stale","old")
			check(not answers.has("first") and answers.get("second",[]).size()==2 and answers.second[1]=="busy","overlap refused and stale reply cannot settle newer save")
			check(await until(func():return answers.has("first"),15),"client save callback completes")
			check(not str(answers.first[0]).is_empty() and str(answers.first[1]).is_empty(),"current ticket receives real host save")
			response.rpc_id(1,"client_save",not failed)
		"host_loss_client":
			saves().faults={"freeze":-1}
			saves().save(1,func(header,error):answers["lost_host"]=[header,error])
			response.rpc_id(1,"loss_armed",true)
			check(await until(func():return Util.is_in_main_menu() and (session()==null or not session().is_online()),35),"host loss returns client to menu")
			check(answers.has("lost_host") and answers.lost_host[1]=="disconnected","host loss resolves outstanding save callback")
			check(not get_tree().paused,"host-loss menu remains usable")
			await delay(.5)
			var menu = get_tree().current_scene.get_node("Control/MarginContainer/VBoxContainer")
			var coop = menu.get_node("CoopButton")
			check(coop.get_theme_font_size("font_size") == menu.get_child(0).get_theme_font_size("font_size"), "host-loss menu retains authored font size")
			for entry in menu.get_children():
				if entry is Control: print("MENU_ENTRY ",entry.name," ",entry.get_class()," font=",entry.get_theme_font_size("font_size")," text=",entry.get("text"))

			_finish(not failed)
		"exit_clean": finish(not failed)

func send(peer: int,action: String,data: Variant=null) -> void:
	if peer==1: command(action,data)
	else: command.rpc_id(peer,action,data)

@rpc("any_peer","call_remote","reliable")
func response(key: String,value: Variant) -> void:
	if multiplayer.is_server(): answers[key]=value

@rpc("authority","call_local","reliable")
func sample(id: int,label: String) -> void:
	var p=Util.Player()
	var part=saves()._player_part()
	var counts: Dictionary={}
	for item in p.inventory_data.item_datas.values(): counts[item.unique_name]=int(counts.get(item.unique_name,0))+int(item.quantity)
	var row={"pid":saves().player_id,"hp":p.get_health(),"dead":p._dead,"inv":counts,"files":part.get("files",{}),"receipts":part.get("receipts",{}),"wallet_receipts":part.get("wallet_receipts",{}),"narrative":part.get("narrative",{}),"scene":Util.World().scene_file_path,"paused":get_tree().paused,"frozen":p.is_frozen(),"rescue_busy":rescue().is_busy(),"uncertain":rescue().requires_checkpoint(),"load_failed":saves().requires_checkpoint(),"loading":saves().loading(),"saving":saves().saving(),"campaign":session().get_node("SharedItems").serialize_ledger(),"wallet":session().get_node("PurchaseCoordinator").serialize_campaign()}
	var merchant=Util.World().get_node_or_null("NPCs/owlman")
	row["world_flags"]={"owl_talks":int(merchant._talked_to_times)} if merchant!=null else {}
	row["narrative_campaign"]=get_node("/root/CoopNarrativeJournal").serialize_campaign()
	print("RECOVERY_SAMPLE ",label," ",JSON.stringify(row))
	if multiplayer.is_server(): reports[1]=row
	else: report.rpc_id(1,id,row)

func snap(label: String) -> Dictionary:
	roster=[1]
	for id in multiplayer.get_peers():roster.append(id)
	sample_id+=1;reports.clear();sample.rpc(sample_id,label)
	if not check(await until(func():return reports.size()==multiplayer.get_peers().size()+1,8),"snapshot endpoints "+label): return {}
	var out: Dictionary={}
	for row in reports.values(): out[row.pid]=row.duplicate(true)
	return out

func same(before: Dictionary,after: Dictionary) -> bool:
	if before.is_empty() or after.size()!=multiplayer.get_peers().size()+1:return check(false,"complete identity snapshots required for comparison")
	var ok=true
	for pid in after:
		if not before.has(pid): ok=false;continue
		for key in ["hp","dead","inv","files","receipts","wallet_receipts","narrative","narrative_campaign","world_flags","scene","campaign","wallet"]:
			var a=before[pid][key]
			var b=after[pid][key]
			if key=="campaign":
				a=canonical_ledger(a);b=canonical_ledger(b)
			elif key=="narrative_campaign":
				# Only the host issues sequence numbers; restores publish its campaign.
				# JSON normalizes persisted numeric fields (integer vs parsed float).
				a=JSON.parse_string(JSON.stringify(before[saves().player_id][key]))
				b=JSON.parse_string(JSON.stringify(b))
			elif key=="files":
				a=canonical_files(a);b=canonical_files(b)
			elif key=="wallet":
				# Personal-wallet v2 dictionaries retain JSON floats on restore.
				# Compare every persisted field with the same JSON number types,
				# rather than treating unchanged integer balances as lost state.
				a=JSON.parse_string(JSON.stringify(a));b=JSON.parse_string(JSON.stringify(b))
			if a!=b:
				print("RECOVERY_DIFFERENCE ",pid," ",key)
				ok=false
	return check(ok,"whole checkpoint matches world/identity/inventory/storage/receipts/wallet/narrative")

func canonical_ledger(value: Dictionary) -> Dictionary:
	# Reconciliation may materialize an empty per-member receipt dictionary.
	# Empty and absent both mean no reward claimed; retain every nonempty entry.
	var out=value.duplicate(true)
	if out.has("receipts"):
		for pid in out.receipts.keys():
			if out.receipts[pid].is_empty():out.receipts.erase(pid)
	return out

func canonical_files(value: Dictionary) -> Dictionary:
	var out: Dictionary={}
	for key in value:
		var rows: Array[String]=[]
		for line in str(value[key]).split("\n",false):
			var row: Dictionary=JSON.parse_string(line)
			# Original InventoryData rebuilds Resource instance IDs on loading.
			# Preserve all gameplay fields, slots, rotation, equipment and quantity.
			row.erase("uuid")
			rows.append(JSON.stringify(row))
		rows.sort();out[key]=rows
	return out

func save_now(slot: int) -> bool:
	if not check(await until(settled,15),"settled before save"): return false
	var reply: Array=[]
	saves().save(slot,func(h,e):reply.assign([h,e]))
	return check(await until(func():return not reply.is_empty(),12) and not str(reply[0]).is_empty() and str(reply[1]).is_empty(),"complete save slot "+str(slot)+" "+str(reply))

func restore_now(slot: int) -> bool:
	var old=Util.World().get_instance_id()
	if not check(saves().load_slot(slot),"load accepted "+str(slot)): return false
	return check(await until(func():return Util.World()!=null and Util.World().get_instance_id()!=old and settled(),65),"all endpoints released from load")

func recover_ui() -> bool:
	var original=Util.World().get_instance_id()
	send(1,"key",KEY_F10);await delay(.15)
	check(session().get_node("RecoveryPanel")._armed,"recovery requires explicit confirmation")
	send(1,"key",KEY_F6)
	return check(await until(func():return Util.World()!=null and Util.World().get_instance_id()!=original and settled(),65),"F10/F6 complete party recovery")

func run() -> void:
	roster=[1]
	for id in multiplayer.get_peers(): roster.append(id)
	guest=roster[1]
	if not check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL),"new original tutorial party"): finish(false);return
	if not check(await until(func():return ready(TUTORIAL),70),"initial checkpoint ready"): finish(false);return
	if case_name=="opening": await opening();finish(not failed);return
	current_scene=OWL if case_name=="whole_state" else DARK
	_fixture_entry.rpc(current_scene)
	if not check(await until(settled,60),"declared dark-room fixture ready"): finish(false);return
	command.rpc("setup");await delay(.8)
	if case_name=="whole_state": command.rpc("storage");await delay(.3)
	if not await save_now(1): finish(false);return
	baseline=await snap("baseline")
	match case_name:
		"receipts": await receipts()
		"save_load": await save_load()
		"corrupt": await corrupt()
		"membership": await membership()
		"target_drop": await target_drop()
		"actor_drop": await actor_drop()
		"whole_state": await whole_state()
		"host_loss":
			var board = session().get_node("Scoreboard")
			var expected: String = board.display_name(guest)
			check(board.rows.has(guest) and expected != str(guest), "guest has a registered display name")
			# Simulate a missed registration. The next ordinary roster reports the missing row.
			board.rows.erase(guest)
			check(await until(func(): return board.rows.has(guest) and board.display_name(guest) == expected, 8), "lost guest registration repaired by client")
			check(session().get_remote_players()[guest]._display_name() == expected, "remote actor displays registered nickname")
			send(guest,"host_loss_client")
			check(await until(func():return answers.has("loss_armed") and saves().saving(),8),"host exits with a real pending client save")
			_finish(not failed)
			return
		_: check(false,"known case")
	finish(not failed)

func place_rescuers() -> void:
	var origin=Util.Player().global_position
	for i in range(roster.size()): send(roster[i],"position",origin+Vector3(.55*i,0,0))
	await delay(.6)

func receipts() -> void:
	await place_rescuers()
	# Client debit, host death/revive, with all three confirmations lost once.
	rescue().faults={"consumed":1,"revived":1}
	send(guest,"rescue_fault",{"outcome":1})
	Util.Player().die();await delay(.5);send(guest,"rescue",1)
	if not check(await until(func():return not Util.Player()._dead and not rescue().is_busy(),18),"lost debit/revive ACKs settle"): return
	await delay(2)
	var now=await snap("receipt_retries")
	var pid=saves().player_id_for_peer(guest)
	check(now[pid].inv.gauze==baseline[pid].inv.gauze-1 and not now[pid].rescue_busy,"lost final outcome replay costs exactly one gauze")
	check(Util.Player().get_health()==10,"revival retains authored mod health cost")
	if not await restore_now(1) or not same(baseline,await snap("receipt_reset")): return
	await place_rescuers()
	send(guest,"die");await delay(.6)
	var before=await snap("contest_before")
	rescue().request(guest)
	if roster.size()>2: send(roster[2],"rescue",guest)
	if not check(await until(func():return not rescue()._dead(rescue()._player(guest)) and not rescue().is_busy(),12),"contested rescue completes once"): return
	await delay(.5)
	var after=await snap("contest_after")
	var cost=0
	for who in before: cost+=int(before[who].inv.gauze)-int(after[who].inv.gauze)
	check(cost==1,"two rescuers cannot double debit one target")
	for stage in ["consumed","revived"]:
		if not await restore_now(1): return
		await place_rescuers();rescue().faults={stage:-1}
		Util.Player().die();await delay(.5);send(guest,"rescue",1)
		if not check(await until(func():return rescue().requires_checkpoint(),18),"persistent "+stage+" loss enters recovery"): return
		var digest=FileAccess.get_sha256(saves().mp_path(1));var reply: Array=[]
		saves().save(1,func(h,e):reply.assign([h,e]))
		check(not reply.is_empty() and str(reply[0]).is_empty() and FileAccess.get_sha256(saves().mp_path(1))==digest,"uncertain result cannot overwrite checkpoint")
		command.rpc("clear_faults");await delay(.2)
		if not await recover_ui() or not same(baseline,await snap("recovered_"+stage)): return

func save_load() -> void:
	var digest=FileAccess.get_sha256(saves().mp_path(1))
	for fault in ["freeze","part","bad_part"]:
		send(guest,"save_fault",{fault:1});await delay(.15)
		var reply: Array=[];saves().save(1,func(h,e):reply.assign([h,e]))
		check(await until(func():return not reply.is_empty(),12),"failed save reports "+fault)
		check(str(reply[0]).is_empty() and not str(reply[1]).is_empty() and FileAccess.get_sha256(saves().mp_path(1))==digest,"incomplete "+fault+" preserves whole old file")
		check(await until(settled,10),"failed save releases both players "+fault)
	command.rpc("clear_faults");await delay(.1)
	send(guest,"client_save")
	check(await until(func():return answers.has("client_save"),20) and answers.get("client_save",false),"client concurrent request isolation")
	# Preparation fails before any player/world is applied.
	saves().faults={"prepared":-1};var original=Util.World();var slot=saves().last_slot
	check(saves().load_slot(1),"prepare starts")
	check(await until(func():return not saves().loading(),12),"preparation timeout completes")
	check(Util.World()==original and saves().last_slot==slot and not saves().requires_checkpoint(),"preparation abort preserves live world and load selection")
	command.rpc("clear_faults");await delay(.15)
	# Suppress restored notices after commit. Expire only the private clock
	# deadline to exercise the 180-second production timeout without waiting.
	saves().faults={"restored":-1};check(saves().load_slot(1),"committed load starts")
	if not check(await until(func():return saves()._local_load_ready and not saves()._load_preparing and not saves()._load_waiting.is_empty(),35),"host restored while peer completion withheld"): return
	print("RECOVERY_FIXTURE expire committed-load deadline; real production budget is 180000 ms")
	saves()._load_deadline=Time.get_ticks_msec()-1
	check(await until(func():return saves().requires_checkpoint() and not saves().loading(),5),"post-commit timeout holds partial world")
	check(get_tree().paused,"failed partial restore cannot resume gameplay")
	command.rpc("clear_faults");await delay(.2)
	if not await recover_ui(): return
	for i in range(2):
		send(guest,"save_fault",{"sealed":1});await delay(.1)
		if not await restore_now(1) or not same(baseline,await snap("repeat_"+str(i))):return

func opening() -> void:
	baseline=await snap("opening_checkpoint")
	check(saves().last_slot==saves().CHECKPOINT_SLOT and saves().loadable(saves().CHECKPOINT_SLOT),"opening has automatic checkpoint before manual slots")
	command.rpc("add","gauze");await delay(.4)
	var original=Util.World().get_instance_id();command.rpc("die")
	if not check(await until(func():return Util.World()!=null and Util.World().get_instance_id()!=original and ready(TUTORIAL) and not saves().loading(),60),"opening wipe automatically reloads original checkpoint"): return
	same(baseline,await snap("opening_wipe"))
	# Isolated profile only: preserve both files, temporarily make none usable.
	var path=saves().mp_path(saves().CHECKPOINT_SLOT)
	var copies: Dictionary={}
	for suffix in ["",".bak"]:
		if FileAccess.file_exists(path+suffix):
			copies[suffix]=FileAccess.get_file_as_bytes(path+suffix)
			var f=FileAccess.open(path+suffix,FileAccess.WRITE);f.store_string("declared corrupt checkpoint fixture");f.close()
	command.rpc("die");await delay(7)
	check(Util.Player()._dead and not saves().loading(),"missing checkpoint never gives free revival")
	send(1,"key",KEY_F10);await delay(.15);send(1,"key",KEY_F6);await delay(.3)
	check(session().get_node("RecoveryPanel")._error and Util.Player()._dead,"manual recovery gives explicit unavailable result")
	send(1,"key",KEY_ESCAPE);await delay(.3)
	check(Util.Player().hud.esc_menu.visible,"downed player retains menu escape")
	Util.Player().hud.esc_menu.hide();get_tree().paused=false
	for suffix in copies:
		var f=FileAccess.open(path+suffix,FileAccess.WRITE);f.store_buffer(copies[suffix]);f.close()
	if await recover_ui(): same(baseline,await snap("opening_retry"))

func corrupt() -> void:
	if not await save_now(2): return
	command.rpc("add","gauze");await delay(.5)
	if not await save_now(2): return
	var path=saves().mp_path(2);var digest=FileAccess.get_sha256(path)
	# A directory at the temporary file path reproduces a real open/write failure.
	DirAccess.make_dir_absolute(path+".tmp")
	var reply: Array=[];saves().save(2,func(h,e):reply.assign([h,e]))
	check(await until(func():return not reply.is_empty(),12) and reply[1]=="write_failed" and FileAccess.get_sha256(path)==digest,"write failure preserves valid primary")
	DirAccess.remove_absolute(path+".tmp")
	var f=FileAccess.open(path,FileAccess.WRITE);f.store_string("truncated fixture");f.close()
	if not await restore_now(2) or not same(baseline,await snap("backup_fallback")): return
	f=FileAccess.open(path+".bak",FileAccess.WRITE);f.store_string("truncated fixture");f.close()
	var original=Util.World()
	check(not saves().load_slot(2) and Util.World()==original and not saves().loading(),"both corrupt rejected without changing world")
	if await restore_now(1):same(baseline,await snap("other_valid_slot"))

func membership() -> void:
	var departed=roster.back();var digest=FileAccess.get_sha256(saves().mp_path(1))
	send(departed,"rejoin",15000);await delay(.15)
	session().multiplayer.multiplayer_peer.disconnect_peer(departed,false)
	check(await until(func():return multiplayer.get_peers().size()==players-2,8),"known member disconnected")
	var reply: Array=[];saves().save(1,func(h,e):reply.assign([h,e]))
	check(not reply.is_empty() and reply[1]=="member_absent" and FileAccess.get_sha256(saves().mp_path(1))==digest,"absent member cannot be silently dropped from overwritten checkpoint")
	players-=1
	if not await restore_now(1) or not same(baseline,await snap("absent_member_load")):return
	check(saves().missing_members().size()==1,"subset load preserves absent saved member")
	players+=1
	if not check(await until(func():return multiplayer.get_peers().size()==players-1 and saves()._join_wait_peers.size()==1 and session().get_node("CampaignAdmission").can_restore_checkpoint(),65),"same identity returns under new peer ID and waits for common rewind"):return
	if await restore_now(1): same(baseline,await snap("known_rejoin"))

func target_drop() -> void:
	await place_rescuers();send(guest,"die");await delay(.5)
	send(guest,"rejoin");await delay(.1)
	rescue().request(guest)
	if not check(await until(func():return not rescue()._jobs.is_empty(),3),"rescue channel starts before target disconnect"):return
	var count=item_count("gauze")
	multiplayer.multiplayer_peer.disconnect_peer(guest,false)
	check(await until(func():return not rescue().is_busy(),5) and item_count("gauze")==count,"target disconnect during channel consumes nothing")
	if not check(await until(func():return multiplayer.get_peers().size()==1 and saves()._join_wait_peers.size()==1 and session().get_node("CampaignAdmission").can_restore_checkpoint(),65),"downed identity reconnect waits for full restore"):return
	if await restore_now(1):same(baseline,await snap("downed_rejoin"))

func actor_drop() -> void:
	await place_rescuers();rescue().faults={"consumed":-1}
	Util.Player().die();await delay(.5)
	send(guest,"rejoin");send(guest,"rescue",1)
	if not check(await until(func():return int(rescue().seen.get("consumed",0))>0,10),"actual client debit observed before rescuer disconnect"):return
	multiplayer.multiplayer_peer.disconnect_peer(guest,false)
	check(await until(func():return rescue().requires_checkpoint(),8),"rescuer disconnect after debit holds recovery instead of guessing refund")
	rescue().faults.clear()
	if not check(await until(func():return multiplayer.get_peers().size()==players-1 and saves()._join_wait_peers.size()==1 and session().get_node("CampaignAdmission").can_restore_checkpoint(),65),"paid rescuer rejoins original identity"):return
	if await recover_ui():same(baseline,await snap("paid_rescuer_rejoin"))

func reward_acked(item: String) -> bool:
	var ledger=session().get_node("SharedItems").serialize_ledger()
	var ids: Array=[saves().player_id]
	for peer in multiplayer.get_peers(): ids.append(saves()._peer_ids.get(peer,""))
	for pid in ids:
		if str(pid).is_empty() or not ledger.get("receipts",{}).get(pid,{}).get(item,false):return false
	return true

func read_original_dialogue() -> void:
	var merchant=Util.World().get_node("NPCs/owlman")
	session().get_node("TalkLocks").request(merchant,merchant.emit.bind("interact"))
	var journal=get_node("/root/CoopNarrativeJournal")
	check(await until(func():return not journal.serialize_campaign().entries.is_empty(),8),"original NPC dialogue recorded through real talk lock")
	command.rpc("close_dialogue")
	await delay(.3)
	command.rpc("key",KEY_F8)
	await delay(.3)
	command.rpc("key",KEY_F8)
	await delay(.2)

func whole_state() -> void:
	print("RECOVERY_FIXTURE declared scripted knife reward, +5 wallet credit and extra storage gauze; original owl dialogue mutates real world/journal")
	check(session().get_node("SharedItems").authorize_scripted_reward("weapon_knife"),"scripted reward uses production ledger/delivery")
	var wallet=session().get_node("PurchaseCoordinator")
	check(wallet.account.credit("declared-recovery-fixture",5),"declared credit uses production wallet")
	wallet._broadcast_balance()
	command.rpc("storage")
	await read_original_dialogue()
	check(await until(func():return settled() and reward_acked("weapon_knife"),15),"changed reward and wallet acknowledged")
	var changed=await snap("changed_whole_state")
	check(changed[saves().player_id].campaign!=baseline[saves().player_id].campaign and changed[saves().player_id].wallet.balance==5 and changed[saves().player_id].world_flags!=baseline[saves().player_id].world_flags,"world, reward and wallet really changed before rewind")
	for pid in changed: check(changed[pid].inv.get("weapon_knife",0)==1,"every member actually received weapon before rewind")
	if not await restore_now(1) or not same(baseline,await snap("whole_state_restored")):return
	check(session().get_node("SharedItems").authorize_scripted_reward("weapon_knife"),"rewound reward can be earned again")
	check(await until(func():return settled() and reward_acked("weapon_knife"),15),"reward acknowledged after rewind")
	await read_original_dialogue()
	var awarded=await snap("reward_earned_again")
	for pid in awarded:check(not awarded[pid].narrative.read.is_empty() and not awarded[pid].narrative_campaign.entries.is_empty(),"nonempty shared transcript and personal read state included")
	for pid in awarded:check(awarded[pid].inv.get("weapon_knife",0)==1,"rewind does not strand or duplicate equipment qualification")
	if await save_now(2) and await restore_now(2):same(awarded,await snap("nonempty_checkpoint"))
