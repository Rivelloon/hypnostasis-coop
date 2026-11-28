extends "res://scripts/coop/full_campaign_material_fixture.gd"
## PRIVATE: authored mannequin plus named original masked NPC fixture.
const APARTMENT := "res://scenes/apartment/apartment1.scn"
const MANNEQUIN := "ViewportContainer/Viewport/NavigationRegion3D/apartment_base1/mannequin3"
var rows:Dictionary={}
var old_context:=""
var filled_peers:Array=[]
var idle_rows:Dictionary={}
func _ready() -> void:
	process_mode=Node.PROCESS_MODE_ALWAYS;started=Time.get_ticks_msec()
	if not "--reward-npc-test" in OS.get_cmdline_user_args():set_process(false);return
	players=3;case_name="reward_npc"
func claims() -> Node:return session().get_node("CampaignItems")
func mannequin() -> Node:return Util.World().get_node(MANNEQUIN)
func settled() -> bool:return ready(APARTMENT) and not saves()._inventory_busy() and session().get_node("SharedItems").ready_for_checkpoint()
func send(peer: int,action: String) -> void:
	if peer==1:act(action)
	else:act.rpc_id(peer,action)
@rpc("authority","call_local","reliable")
func act(action: String) -> void:
	match action:
		"gift":mannequin()._give_gift()
		"fill":
			for i in range(150):
				var data=Items.item_table["powder_white"].duplicate(true)
				if not Util.Player().inventory_data.can_pick_up_item_data(data):break
				Util.Player().inventory_data.pick_up_item_data(data)
				await get_tree().process_frame
			fixture_filled.rpc_id(1)
		"room":
			for uuid in Util.Player().inventory_data.item_datas.keys():
				var data=Util.Player().inventory_data.item_datas[uuid]
				if data.unique_name=="powder_white":Util.Player().inventory_data.clear_item_data(data,uuid)
		"remember":old_context=claims().context()
		"scarab_challenge":Util.World().get_node("NPCs/Normal/masked")._coop_scarab_reward("challenge")
		"scarab_gamble":Util.World().get_node("NPCs/Normal/masked")._coop_scarab_reward("gamble")
		"stale":
			if not multiplayer.is_server():claims()._script_reward_rpc.rpc_id(1,APARTMENT,MANNEQUIN,"first_aid_kit",1,"old-script",old_context,"")
@rpc("any_peer","call_remote","reliable")
func fixture_filled() -> void:
	if multiplayer.is_server():filled_peers.append(multiplayer.get_remote_sender_id())
@rpc("authority","call_local","reliable")
func inspect() -> void:
	var row={"gift":mannequin()._gift_given,"kits":item_count("first_aid_kit"),"receipt":claims().receipts.duplicate(true),"busy":claims().is_busy()}
	if multiplayer.is_server():rows[1]=row
	else:report_rows.rpc_id(1,row)
@rpc("any_peer","call_remote","reliable")
func report_rows(row: Dictionary) -> void:
	if multiplayer.is_server() and multiplayer.get_remote_sender_id() in roster:rows[multiplayer.get_remote_sender_id()]=row
func gather(label:String) -> bool:
	rows.clear();inspect.rpc()
	var ok=await until(func():return rows.size()==players,5)
	print("REWARD_NPC_SNAPSHOT ",label," ",JSON.stringify(rows))
	return check(ok,"all NPC reward reports "+label)
@rpc("authority","call_local","reliable")
func inspect_idle() -> void:
	var blockers:Array=[]
	for service in get_tree().get_nodes_in_group("CoopInventoryTransactions")+get_tree().get_nodes_in_group("CoopNarrativeSequences"):
		if service.has_method("is_busy") and service.is_busy():blockers.append(str(service.get_path()))
	var row={"blocked":blockers,"ready":session().get_node("SharedItems").ready_for_checkpoint(),"dead":Util.Player()._dead,"travel":saves()._travel_busy(),"inventory":saves()._inventory_busy()}
	if multiplayer.is_server():idle_rows[1]=row
	else:report_idle.rpc_id(1,row)
@rpc("any_peer","call_remote","reliable")
func report_idle(row:Dictionary) -> void:
	if multiplayer.is_server() and multiplayer.get_remote_sender_id() in roster:idle_rows[multiplayer.get_remote_sender_id()]=row
func wait_party_idle() -> bool:
	var end=Time.get_ticks_msec()+30000
	while Time.get_ticks_msec()<end:
		clear_dialogue.rpc()
		idle_rows.clear();inspect_idle.rpc()
		await delay(.25)
		var ok:bool=idle_rows.size()==players
		for row in idle_rows.values():ok=ok and row.ready and not row.dead and not row.travel and not row.inventory and row.blocked.is_empty()
		if ok:return true
	print("REWARD_NPC_IDLE_DIAGNOSTIC ",JSON.stringify(idle_rows))
	return check(false,"all party interactions settle before saved NPC receipts")
func run() -> void:
	roster=[1]+Array(multiplayer.get_peers())
	if not check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL),"new campaign"):finish(false);return
	if not check(await until(func():return ready(TUTORIAL),70),"tutorial ready"):finish(false);return
	_fixture_entry.rpc(APARTMENT)
	if not check(await until(settled,70),"apartment ready"):finish(false);return
	await delay(1)
	if not await save_group(0):finish(false);return
	send(int(roster[1]),"fill")
	if not check(await until(func():return roster[1] in filled_peers,10),"full bag fixture finished with valid item quantities"):finish(false);return
	send(int(roster[1]),"gift");await delay(3)
	clear_dialogue.rpc()
	if not await gather("full"):finish(false);return
	for peer in roster:check(rows[peer].kits==(0 if peer==roster[1] else 1),"gift quantity and full bag policy "+str(peer))
	check(rows[roster[1]].gift and not rows[roster[1]].busy,"gift flag follows committed pending entitlement")
	if not await save_group(1) or not await restore_group(1,APARTMENT):finish(false);return
	await delay(1);send(int(roster[1]),"room");await delay(2)
	act.rpc("gift");await delay(1.5);clear_dialogue.rpc()
	if not await gather("delivered"):finish(false);return
	for row in rows.values():check(row.kits==1,"pending gift delivered once after restore and space")
	act.rpc("remember")
	if not await restore_group(0,APARTMENT):finish(false);return
	await delay(1);act.rpc("stale");await delay(1)
	check(claims().sources.is_empty(),"old scripted RPC cannot award after checkpoint rollback")
	send(1,"gift");await delay(2);clear_dialogue.rpc()
	if not await gather("host_gift"):finish(false);return
	for row in rows.values():check(row.kits==1,"host reward same as guest reward")
	# Semantic reward callbacks on an actual authored NPC. This does not claim
	# to play its drinking/gambling minigames or to change their prerequisites.
	var venue:="res://scenes/venue/venue1.scn"
	_fixture_entry.rpc(venue)
	if not check(await until(func():return ready(venue),70),"authored masked NPC map ready"):finish(false);return
	await delay(1.5)
	var wallet=session().get_node("PurchaseCoordinator")
	var before:Dictionary=wallet.account.scarabs.duplicate(true)
	send(int(roster[1]),"scarab_challenge");await delay(1)
	send(int(roster[2]),"scarab_gamble");await delay(1)
	act.rpc("scarab_challenge");act.rpc("scarab_gamble");await delay(1)
	for pid in before:check(wallet.account.funds(pid,"scarab")==int(before[pid])+2,"distinct NPC reward actions credited once each, not split")
	if not await wait_party_idle():finish(false);return
	if not await save_group(2) or not await restore_group(2,venue):finish(false);return
	act.rpc("scarab_challenge");act.rpc("scarab_gamble");await delay(1)
	for pid in before:check(wallet.account.funds(pid,"scarab")==int(before[pid])+2,"NPC currency receipts survive rollback")
	finish(not failed)
