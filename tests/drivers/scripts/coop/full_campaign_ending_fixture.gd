extends "res://scripts/coop/full_campaign_material_fixture.gd"
## PRIVATE sequence fixture. Derived from the earlier real-ending test contract,
## but never writes boss/completion flags and keeps every endpoint in Chinese.
const ROOM := "res://scenes/room.scn"
const CREDITS := "res://scenes/credits.scn"
var ending_number := 1
var ending_path := ""
var checkpoint_hash := ""
func _ready() -> void:
	process_mode=Node.PROCESS_MODE_ALWAYS
	started=Time.get_ticks_msec()
	var enabled=false
	for arg in OS.get_cmdline_user_args():
		if arg=="--late-case=ending": enabled=true
		elif arg.begins_with("--late-players="): players=int(arg.get_slice("=",1))
		elif arg.begins_with("--ending-number="): ending_number=int(arg.get_slice("=",1))
	if not enabled:set_process(false);return
	TranslationServer.set_locale("zh_CN")
	case_name="ending"
	ending_path="res://scenes/ending/ending%d.tscn"%ending_number
	print("ENDING_SCOPE ISOLATED_ORIGINAL_SEQUENCE original Chinese presentations; explicit map/item fixtures; no campaign ending eligibility or earned branch claim")
func sequence() -> Node:return get_node_or_null("/root/CoopEndingSequence")
func check(ok: bool,label: String) -> bool:
	print("ENDING_CHECK ","PASS " if ok else "FAIL ",role," ",label)
	failed=failed or not ok
	return ok
func _process(_delta: float) -> void:
	if finished:return
	if Time.get_ticks_msec()-started>420000:check(false,"private sequence deadline");finish(false);return
	var s=session()
	if s==null or not s.is_node_ready() or not s.is_online():return
	if role=="":role="host" if multiplayer.is_server() else "guest-"+str(multiplayer.get_unique_id())
	if not began and multiplayer.is_server() and multiplayer.get_peers().size()==players-1 and not s.get_node("CampaignAdmission").connection_pending():began=true;run.call_deferred()
func save_open() -> bool:
	return not saves().saving() and not saves().loading() and not saves()._travel_busy() and not saves()._anyone_arriving() and not saves()._inventory_busy() and session().get_node("SharedItems").ready_for_checkpoint()
@rpc("authority","call_local","reliable")
func ending_command(action: String) -> void:
	match action:
		"enter":
			print("ENDING_SCENE_FIXTURE explicit room -> ",ending_path," without author entry eligibility claims")
			FS.save_scene_state(Util.get_simple_filename(Util.World()),true)
			FS.save_player_state()
			Util.change_to_scene(ending_path,"",true)
		"trigger":
			var path="NPCs/StaticBody3D" if ending_number==1 else ("Notes/Note4/StaticBody3D" if ending_number==2 else "ViewportContainer/EndingTrigger")
			Util.World().get_node(path).interact()
		"vote":sequence().vote(true)
		"confirm":sequence().confirm_credits()
@rpc("authority","call_local","reliable")
func sample(id: int,label: String) -> void:
	var p=Util.Player()
	var c=sequence()
	var w=Util.World()
	var actual=get_tree().current_scene
	var in_ending=w!=null and w.scene_file_path==ending_path
	var row={"role":role,"operation_error":operation_error,"dead":p!=null and not p.alive(),"scene":actual.scene_file_path if actual!=null else "","locale":TranslationServer.get_locale(),"items":p.inventory_data.item_datas.size() if p!=null else -1,"gauze":item_count("gauze") if p!=null else -1,"busy":c!=null and c.is_busy(),"protected":c!=null and c._protected,"mode":c._mode if c!=null else "","started":w._ending_started if in_ending else false,"finished":c!=null and c._local_finished,"duration":float(c.finished_at-c.started_at)/1000.0 if c!=null and c.finished_at>0 else -1.0,"branch":c.selected_abnormal() if c!=null else false,"checkpoint_hash":FileAccess.get_sha256(saves().mp_path(1)) if multiplayer.is_server() else ""}
	var f=FileAccess.open("user://ending_"+label+".json",FileAccess.WRITE);f.store_string(JSON.stringify(row));f.close()
	print("ENDING_SAMPLE ",label," ",JSON.stringify(row))
	if multiplayer.is_server():reports[1]=row
	else:report.rpc_id(1,id,row)
func run() -> void:
	roster=[1]
	for peer in multiplayer.get_peers():roster.append(peer)
	if not check(ending_number in [1,2,3] and players in [2,3,4],"bounded original ending and team size"):finish(false);return
	if not check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL),"normal tutorial bootstrap"):finish(false);return
	if not check(await until(func():return ready(TUTORIAL),80),"real tutorial initial checkpoint"):finish(false);return
	_fixture_entry.rpc(ROOM)
	if not check(await until(func():return ready(ROOM),80),"declared room checkpoint fixture ready"):finish(false);return
	give_fixture.rpc("gauze");await delay(.5)
	if not check(await until(save_open,20),"actual equipment/scene/save admission ready"):finish(false);return
	if not await save_group(1):finish(false);return
	checkpoint_hash=FileAccess.get_sha256(saves().mp_path(1))
	if not await collect("pre_ending"):finish(false);return
	for row in reports.values():
		if not check(row.gauze>=1 and str(row.locale).begins_with("zh"),"real ordinary inventory fixture and Chinese endpoint"):finish(false);return
	# Fresh ordinary branch only. Extra ending requires a genuinely earned input
	# checkpoint, never a dark-beast death flag injected by this driver.
	if ending_number==3 and not check(not Util.has_defeated_dark_beast(),"fresh original ordinary ending3 branch; no synthetic boss state"):finish(false);return
	ending_command.rpc("enter")
	finish(await play_ending())

func play_ending() -> bool:
	if not check(await until(func():return ready(ending_path) and sequence()!=null and sequence()._mode=="waiting",80),"all actual ending worlds waiting"):return false
	if not await collect("temporary_inventory"):return false
	for row in reports.values():
		if not check(row.items==0 and row.protected and row.busy and not row.started,"original temporary empty inventory is protected before trigger"):return false
	var refused:Array=[]
	saves().save(1,func(header,error):refused.assign([header,error]))
	if not check(await until(func():return not refused.is_empty(),5),"ending overwrite callback returned"):return false
	print("ENDING_SAVE_REFUSAL ",str(refused)," mode=",sequence()._mode," protected=",sequence()._protected)
	if not check(str(refused[1])!="" and FileAccess.get_sha256(saves().mp_path(1))==checkpoint_hash,"real protected slot refuses overwrite and main checkpoint is byte-identical"):return false
	clear_dialogue.rpc()
	ending_command("trigger")
	if not check(await until(func():return sequence()._mode=="voting",10),"original interact opens unanimous readiness"):return false
	var late_peer=int(roster[-1])
	for peer in roster:
		if peer!=1 and peer!=late_peer:ending_command.rpc_id(int(peer),"vote")
	ending_command("vote");await delay(1.5)
	if not check(sequence()._mode=="voting" and sequence()._votes.size()==players-1,"duplicate host vote cannot substitute last human readiness"):return false
	if not await collect("last_vote_pending"):return false
	for row in reports.values():
		if not check(not row.started,"author presentation has not started without final ready"):return false
	ending_command.rpc_id(late_peer,"vote")
	if not check(await until(func():return sequence()._mode=="playing",15),"all readiness starts author presentation"):return false
	ending_command.rpc("confirm");await delay(.2)
	if not check(sequence()._confirmed.is_empty(),"early F6 confirmation cannot skip original presentation"):return false
	if not check(await until(func():return sequence()._finished.size()==players,150),"each actual Chinese presentation completed at original duration"):return false
	for peer in roster:
		if peer!=late_peer:ending_command.rpc_id(int(peer),"confirm")
	await delay(1.5)
	if not check(sequence()._mode=="playing" and sequence()._confirmed.size()==players-1,"last finished reader still owns final confirmation"):return false
	if not await collect("last_confirmation_pending"):return false
	for row in reports.values():
		if not check(row.scene==ending_path and row.finished and row.duration>10.0,"actual ending persists until all personally confirm"):return false
		if ending_number==3 and not check(not row.branch,"ordinary original branch matches all peers"):return false
	ending_command.rpc_id(late_peer,"confirm")
	if not check(await until(func():return get_tree().current_scene!=null and get_tree().current_scene.scene_file_path==CREDITS and sequence()._mode=="complete",40),"all original credits arrivals ACK complete"):return false
	if not await collect("credits"):return false
	for row in reports.values():
		if not check(row.scene==CREDITS and not row.busy,"each endpoint actually in original credits without lingering lock"):return false
	if not check(FileAccess.get_sha256(saves().mp_path(1))==checkpoint_hash,"ending did not overwrite earlier campaign checkpoint"):return false
	return not failed
@rpc("authority","call_local","reliable")
func _finish(ok: bool) -> void:
	if finished:return
	finished=true
	print("ENDING_FINAL ",role," ",ok and not failed)
	await delay(.5)
	if "--credits-orphan-audit" in OS.get_cmdline_user_args():
		print("ENDING_ORPHAN_AUDIT begin")
		Node.print_orphan_nodes()
	get_tree().quit(0 if ok and not failed else 2)
