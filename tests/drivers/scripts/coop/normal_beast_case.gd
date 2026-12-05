extends "res://scripts/coop/enemy_pressure_case.gd"
## PRIVATE: declared map/orb/position fixtures and lethal test damage.
## Real entrance callbacks, original Boss start/death, checkpoints and ending.
const HIGHWAY := "res://scenes/highway/highway1.tscn"
const BEAST := "NPCs/dark_beast"
const ENDING := "res://scenes/ending/ending3.tscn"
var orb_count := 5
var cold := false

func _ready() -> void:
	process_mode=Node.PROCESS_MODE_ALWAYS
	started=Time.get_ticks_msec()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--normal-beast="): players=int(arg.get_slice("=",1));case_name="normal_beast"
		elif arg.begins_with("--beast-orbs="): orb_count=int(arg.get_slice("=",1))
		elif arg=="--beast-cold": cold=true
	if case_name.is_empty():set_process(false);return
	TranslationServer.set_locale("zh_CN")
	print("BEAST_SCOPE isolated original maps; orb/position fixtures and lethal damage; no natural combat claim; real Steam writes disabled")

func ending_service() -> Node: return get_node_or_null("/root/CoopEndingSequence")

@rpc("authority","call_local","reliable")
func beast_action(action: String) -> void:
	var p=Util.Player()
	var w=Util.World()
	match action:
		"setup":
			Util.FL_FREEZE_NPC=true;Util.FL_NPC_IGNORE=true
			p.set_physics_process(false)
			p._orb_health_upgrades=orb_count;p._orb_damage_upgrades=0;p._orb_stamina_upgrades=0
			claims().host_orbs=orb_count
			p.sync_orb_stat_caps()
			if not p.has_item("sin"): p.inventory_data.keychain_item_datas.push_back(Items.item_table["sin"].duplicate(true))
		"entrance":
			clear_dialogue()
			# Invoke the authored entrance EventEmit, on each real endpoint.
			w.get_node("NPCs/StaticBody3D3/EventEmit").activate()
			# Util.multiple_messages enqueues presentation for a later HUD frame.
			await delay(.3)
			if orb_count<5:
				check(p.is_reading_messages() and Util.HUD()._use_choice and Util.HUD()._choice_events.has(w.event_emit),"low-orb original Yes/No warning, not normal-mode rejection")
				clear_dialogue()
				w.event_emit.activate()
				check(w.override,"original consent callback grants entry")
			else:
				check(not p.is_reading_messages() and not w.override,"five orbs pass without forced retreat or override")
		"difficulty_controls":
			var old=Util._difficulty
			for d in [G.Difficulty.HARD,G.Difficulty.CHAOS]:
				Util._difficulty=d;w.override=false
				w.emit("challenge_beast")
				await delay(.2)
				check(p.is_reading_messages()==(orb_count<5),"hard/chaos retain original orb gate")
				clear_dialogue()
			Util._difficulty=old;w.override=false
		"clean": clear_dialogue()
		"visit_room":
			FS.save_scene_state(Util.get_simple_filename(w),true);FS.save_player_state()
			Util.change_to_scene("res://scenes/room.scn","",true)
		"visit_highway":
			FS.save_scene_state(Util.get_simple_filename(w),true);FS.save_player_state()
			Util.change_to_scene(HIGHWAY,"",true)
		"ending":
			FS.save_scene_state(Util.get_simple_filename(w),true);FS.save_player_state()
			Util.change_to_scene(ENDING,"",true)
		"trigger_ending": w.get_node("ViewportContainer/EndingTrigger").interact()
		"vote": ending_service().vote(true)
		"confirm": ending_service().confirm_credits()

@rpc("authority","call_local","reliable")
func sample(id: int,label: String) -> void:
	var w=Util.World();var n=w.get_node_or_null(BEAST) if w!=null else null
	var c=ending_service();var p=Util.Player()
	var row={"difficulty":Util.difficulty(),"defeated":bool(Util.has_defeated_dark_beast()),"scene":get_tree().current_scene.scene_file_path,"ending_mode":c._mode if c!=null else "","extra":c.selected_abnormal() if c!=null else false,"finished":c._local_finished if c!=null else false}
	if n!=null:
		row.merge({"dead":n.dead(),"hp":n._health,"max":n.max_health,"fence_disabled":w.get_node("NPCs/StaticBody3D").process_mode==Node.PROCESS_MODE_DISABLED,"trigger_disabled":w.get_node("NPCs/StaticBody3D2").process_mode==Node.PROCESS_MODE_DISABLED})
	if p!=null: row["sin_description"]=p._get_orb_sigil_description()
	FileAccess.open("user://normal-beast-"+label+".json",FileAccess.WRITE).store_string(JSON.stringify(row))
	if multiplayer.is_server():reports[1]=row
	else:report.rpc_id(1,id,row)

func verify_dead(label: String) -> void:
	var rows=await snap(label)
	for peer in rows:
		var row:Dictionary=rows[peer]
		check(row.difficulty==G.Difficulty.NORMAL,"normal difficulty preserved "+label)
		check(row.dead and row.fence_disabled and row.trigger_disabled,"Boss dead and original arena unlocked "+label)
		check(row.defeated and row.sin_description=="ITEM_SALVATION_CLEANSED_DESC","persisted victory and salvation predicate "+label)

func run() -> void:
	roster=[1]+Array(multiplayer.get_peers())
	actual_scene=HIGHWAY
	if cold:
		if not check(saves().load_slot(2),"cold load genuine preceding four-player checkpoint"):finish(false);return
		if not check(await until(func():return ready(HIGHWAY),90),"cold party restoration ready"):finish(false);return
		await verify_dead("cold")
		await play_extra_ending()
		finish(not failed);return
	if not check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL),"fresh normal bootstrap"):finish(false);return
	if not check(await until(func():return ready(TUTORIAL),90),"fresh party ready"):finish(false);return
	stimulus.rpc("freeze")
	if not await enter(HIGHWAY):finish(false);return
	beast_action.rpc("setup");await delay(.6)
	beast_action.rpc("difficulty_controls");await delay(.6)
	beast_action.rpc("entrance");await delay(1)
	beast_action.rpc("clean");await delay(.5)
	var n=Util.World().get_node(BEAST)
	check(not n._fight_started,"entrance warning does not bypass authored battle trigger")
	# Original inner trigger chain closes fence and starts boss; no state injection.
	Util.World().get_node("NPCs/StaticBody3D2/EventProperties").activate()
	var expected=roundi(roundi(2000*(1.0+maxi(0,5-orb_count)*.25))*PressureRules.multiplier("dark_beast",players))
	if not check(await until(func():return n._fight_started and not n.sleep and not n._invulnerable,20),"original absorption sequence finishes"):finish(false);return
	check(n.max_health==expected,"original host orb scaling and existing multiplayer multiplier")
	n.emit("start");pressure().ensure(n)
	check(n.max_health==expected,"repeat start does not compound health")
	Util.enable(n);n.set_physics_process(true);Util.FL_FREEZE_NPC=false
	await delay(.8);Util.FL_FREEZE_NPC=true
	var rows=await snap("alive")
	for row in rows.values(): check(not row.dead and row.max==expected,"all endpoints see live Boss at existing health multiplier")
	n.take_damage(999999)
	if not check(await until(func():return n.dead(),5),"original damage and death handler"):finish(false);return
	await delay(3);beast_action.rpc("clean");await delay(.7)
	if not check(await until(quiet,20),"post-death transactions released"):finish(false);return
	if not await save_group(2):finish(false);return
	await verify_dead("saved")
	if not await restore_group(2,HIGHWAY):finish(false);return
	await verify_dead("reloaded")
	if not await restore_group(2,HIGHWAY):finish(false);return
	await verify_dead("reloaded_twice")
	beast_action.rpc("visit_room");actual_scene="res://scenes/room.scn"
	if not check(await until(func():return ready(actual_scene),85),"original scene-save departure"):finish(false);return
	await delay(1);beast_action.rpc("clean");await delay(.5)
	beast_action.rpc("visit_highway");actual_scene=HIGHWAY
	if not check(await until(func():return ready(HIGHWAY),85),"return highway original cached state"):finish(false);return
	await verify_dead("revisited")
	finish(not failed)

func play_extra_ending() -> void:
	var before=FileAccess.get_sha256(saves().mp_path(2))
	beast_action.rpc("ending")
	if not check(await until(func():return ready(ENDING) and ending_service()!=null and ending_service()._mode=="waiting",90),"ending world prepared after earned Boss death"):return
	beast_action.rpc_id(int(roster[1]),"trigger_ending")
	if not check(await until(func():return ending_service()._mode=="voting",10),"guest original ending trigger starts readiness"):return
	beast_action.rpc("vote")
	if not check(await until(func():return ending_service()._mode=="playing",20),"all members start original ending"):return
	var rows=await snap("ending_start")
	for row in rows.values():check(row.extra and row.difficulty==G.Difficulty.NORMAL,"all normal-mode endpoints select original extra ending")
	beast_action.rpc("confirm");await delay(.3)
	check(ending_service()._confirmed.is_empty(),"cannot skip original ending with early confirmation")
	if not check(await until(func():return ending_service()._finished.size()==players,240),"full Chinese extra ending completes at original duration"):return
	rows=await snap("ending_finished")
	for row in rows.values():check(row.finished and row.extra,"each participant completes extra presentation")
	beast_action.rpc("confirm")
	if not check(await until(func():return ending_service()._mode=="complete",45),"whole party reaches credits"):return
	rows=await snap("credits")
	for row in rows.values():check(row.scene=="res://scenes/credits.scn","actual credits on every endpoint")
	check(before==FileAccess.get_sha256(saves().mp_path(2)),"ending never overwrites playable checkpoint")
