extends "res://scripts/coop/full_campaign_material_fixture.gd"
## PRIVATE authored altar, declared health/placement; no synthetic material award.
const ALTAR := "ViewportContainer/Viewport/NavigationRegion3D/Map/sewer2_room1/sacrificial_altar"
var rows:Dictionary={}
func _ready() -> void:
	process_mode=Node.PROCESS_MODE_ALWAYS;started=Time.get_ticks_msec()
	if not "--reward-sacrifice-test" in OS.get_cmdline_user_args():set_process(false);return
	players=2;case_name="reward_sacrifice"
func altar() -> Node:return Util.World().get_node(ALTAR)
func settled() -> bool:return ready(SEWER) and not saves()._inventory_busy() and session().get_node("SharedItems").ready_for_checkpoint()
func send(peer:int,action:String) -> void:
	if peer==1:act(action)
	else:act.rpc_id(peer,action)
@rpc("authority","call_local","reliable")
func act(action:String) -> void:
	if action=="near":floor_near(altar());Util.Player().set_health(100)
	elif action=="sacrifice":altar().emit("sacrifice")
	elif action=="clear_bleeding_fixture":
		# After verifying the original random ailment/cost, stop its ongoing
		# damage only in this private fixture for an exact saved-health comparison.
		Util.Player().set_status_effect(G.StatusEffect.BLEEDING,false)
@rpc("authority","call_local","reliable")
func inspect() -> void:
	var amount:=item_count("alchemy_ingredient_blood")
	for item in Util.Player().inventory_data.keychain_item_datas:
		if item.unique_name=="alchemy_ingredient_blood":amount+=int(item.quantity)
	var row={"health":Util.Player().get_health(),"blood":amount,"bleeding":Util.Player().has_status_effect(G.StatusEffect.BLEEDING),"busy":altar().get_node("CoopRewardTransaction").is_busy()}
	if multiplayer.is_server():rows[1]=row
	else:report_rows.rpc_id(1,row)
@rpc("any_peer","call_remote","reliable")
func report_rows(row:Dictionary) -> void:
	if multiplayer.is_server() and multiplayer.get_remote_sender_id() in roster:rows[multiplayer.get_remote_sender_id()]=row
func gather(label:String) -> bool:
	rows.clear();inspect.rpc()
	var ok=await until(func():return rows.size()==players,5)
	print("REWARD_SACRIFICE_SNAPSHOT ",label," ",JSON.stringify(rows))
	return check(ok,"all sacrifice endpoint reports "+label)
func run() -> void:
	roster=[1]+Array(multiplayer.get_peers())
	if not check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL),"new campaign"):finish(false);return
	if not check(await until(func():return ready(TUTORIAL),70),"tutorial ready"):finish(false);return
	_fixture_entry.rpc(SEWER)
	if not check(await until(settled,70),"sewer altar ready"):finish(false);return
	act.rpc("near");await delay(1)
	if not await gather("before"):finish(false);return
	var baseline=rows.duplicate(true)
	send(int(roster[1]),"sacrifice")
	if not check(await until(func():return altar().get_node("CoopRewardTransaction").is_busy(),3),"authored personal sacrifice protected"):finish(false);return
	if not await save_group(0,true):finish(false);return
	await delay(2);clear_dialogue.rpc()
	if not await gather("after_guest"):finish(false);return
	var cost:int=10+(5 if rows[roster[1]].bleeding else 0)
	check(rows[roster[1]].blood==1 and rows[roster[1]].health==baseline[roster[1]].health-cost,"only actor receives blood and pays original slash damage including first bleeding tick")
	check(rows[1].blood==0 and rows[1].health==baseline[1].health,"host inventory and health unchanged")
	act.rpc("clear_bleeding_fixture");await delay(.1)
	send(int(roster[1]),"sacrifice");await delay(1.5)
	if not await gather("duplicate"):finish(false);return
	check(rows[roster[1]].blood==1 and rows[roster[1]].health==baseline[roster[1]].health-cost,"holding original material prevents repeat cost")
	clear_dialogue.rpc()
	if not await save_group(1) or not await restore_group(1,SEWER):finish(false);return
	if not check(await until(settled,15),"restored sacrifice state ready"):finish(false);return
	if not await gather("restored"):finish(false);return
	check(rows[roster[1]].blood==1 and rows[roster[1]].health==baseline[roster[1]].health-cost,"cost and personal reward restored in same checkpoint")
	send(1,"sacrifice");await delay(2);clear_dialogue.rpc()
	if not await gather("host"):finish(false);return
	var host_cost:int=10+(5 if rows[1].bleeding else 0)
	check(rows[1].blood==1 and rows[1].health==baseline[1].health-host_cost,"host retains independent original sacrifice including original bleeding roll")
	finish(not failed)
