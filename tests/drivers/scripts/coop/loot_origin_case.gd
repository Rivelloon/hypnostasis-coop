extends "res://scripts/coop/economy_case.gd"
## PRIVATE: original apartment corpse/chest callbacks; explicit position, key,
## fixed loot-roll/full-bag and head-depletion stimuli. Not natural combat/route.
const APARTMENT="res://scenes/apartment/apartment1.scn"
var done:Dictionary={}
var states:Dictionary={}
func _ready() -> void:
	process_mode=Node.PROCESS_MODE_ALWAYS;started=Time.get_ticks_msec()
	if not "--loot-origin-test" in OS.get_cmdline_user_args():set_process(false);return
	case_name="loot-origin";players=3
	# Explicit safety fixture; this case does not measure combat difficulty.
	Util.FL_NPC_IGNORE=true;Util.FL_GODMODE=true
	sample_items.append("accessory_jade_amulet")
	sample_items.append("accessory_amethyst_amulet")
	TranslationServer.set_locale("zh_CN")
@rpc("authority","call_local","reliable")
func act(action:String,path:String="") -> void:
	var p=Util.Player();var node=Util.World().get_node_or_null(path)
	match action:
		"room_jade":
			op("room")
			check(await until(func():return p.get_item_count("accessory_jade_amulet")==1 and shared()._local_receipts.has("accessory_jade_amulet"),5),"owed jade delivered after making room")
		"fill_jade":
			p.give_item("accessory_amber_amulet")
			op("fill")
			check(not p.inventory_data.can_pick_up_item_data(Items.item_table["accessory_jade_amulet"].duplicate(true)),"fixture has no equipment or bag space for jade")
		"corpse":
			var ev=node._loot_hitbox.loot_event
			ev.item_pool_identifier=node._loot_hitbox.npc_name
			ev.custom_activate()
			check(await until(func():return claims().local_pending=="",4),"corpse request returns promptly")
		"bad_choice":
			claims().request(node,"corpse","wrong_species")
			check(await until(func():return claims().local_pending=="",4),"invalid corpse request explicitly rejected")
		"far":
			p.global_position=node.global_position+Vector3(12,0,0);p.velocity=Vector3.ZERO
			claims().request(node,"corpse",node._loot_hitbox.npc_name)
			check(await until(func():return claims().local_pending=="",4),"out-of-range request explicitly rejected")
		"chest":node.emit("check")
		"pickup":node.interact()
		"drop":
			for uuid in p.inventory_data.item_datas.keys():
				var item=p.inventory_data.item_datas[uuid]
				if item.unique_name=="accessory_jade_amulet":
					check(item.drop(),"real inventory drop succeeds")
					p.inventory_data.clear_item_data(item,uuid);break
		"dead":p.set_health(0);p.die()
		"inspect":
			var row={"busy":claims().is_busy(),"recovery":claims().recovery,"pending":claims().local_pending,"jade":p.get_item_count("accessory_jade_amulet"),"amethyst":p.get_item_count("accessory_amethyst_amulet"),"owed":shared()._local_owed.duplicate(),"receipts":shared()._local_receipts.duplicate(),"dead":p._dead}
			if multiplayer.is_server():states[1]=row
			else:state_reply.rpc_id(1,row)
	if multiplayer.is_server():done[1]=true
	else:done_reply.rpc_id(1)
@rpc("any_peer","call_remote","reliable")
func done_reply() -> void:done[multiplayer.get_remote_sender_id()]=true
@rpc("any_peer","call_remote","reliable")
func state_reply(row:Dictionary) -> void:states[multiplayer.get_remote_sender_id()]=row
func step(peer:int,action:String,path:String="") -> bool:
	done.erase(peer)
	if peer==1:act(action,path)
	else:act.rpc_id(peer,action,path)
	return check(await until(func():return done.has(peer),7),action+" callback completed")
func capture(label:String) -> Dictionary:
	states.clear();act.rpc("inspect","")
	check(await until(func():return states.size()==players,5),"all endpoints "+label)
	print("LOOT_ORIGIN_STATE ",label," ",JSON.stringify(states))
	return states.duplicate(true)
func drops(item:String,prefix:String="") -> Array:
	var out=[]
	for n in Util.World().get_children():
		if n is PickUp and n.item_data.unique_name==item and (prefix=="" or str(n.name).begins_with(prefix)):out.append(n)
	return out
func run() -> void:
	roster=[1];roster.append_array(multiplayer.get_peers())
	if not check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL),"new campaign"):finish(false);return
	if not check(await until(quiet,80),"initial checkpoint"):finish(false);return
	actual_scene=APARTMENT;_fixture_entry.rpc(APARTMENT)
	if not check(await until(quiet,80),"original apartment ready"):finish(false);return
	# Head depletion is the original callback; no write to death or quest flags.
	for path in ["NPCs/ghoul_female","NPCs/ghoul_female3"]:
		var npc=Util.World().get_node(path)
		npc._on_head_health_depleted()
		if not check(await until(func():return npc.dead(),9),"head depletion triggers original delayed death"):finish(false);return
		check(npc._health>0 and npc._head_popped,"corpse retains positive body HP")
		# Deterministic first source roll, avoiding random emptiness masking grants.
		npc._pending_loot={"unique_name":"gauze","count":1};npc._has_pending_loot=true
		op.rpc("near",path);await delay(.4)
		var before=await snap("corpse_before")
		for peer in [roster[1],1,roster[2]]:
			if not await step(peer,"corpse",path):finish(false);return
			if not check(await until(func():return not claims().is_busy(),4),"corpse host transaction settled"):finish(false);return
		var after=await snap("corpse_after")
		for peer in roster:check(after[peer].counts.gauze==before[peer].counts.gauze+1,"each member receives one original corpse share")
		check(npc._looted_times_remaining==0,"corpse exhausted after whole roster")
		await step(roster[1],"corpse",path)
		var again=await snap("corpse_again")
		for peer in roster:check(again[peer].counts.gauze==after[peer].counts.gauze,"repeat corpse search does not duplicate")
		# A delayed duplicate request ID must not start another round/job.
		var id=claims()._finished_requests.keys().back();var old=claims()._finished_requests[id]
		claims()._request(old.peer,id,APARTMENT,path,"corpse",npc._loot_hitbox.npc_name,old.context)
		check(not claims().is_busy(),"completed request replay creates no new pending grant")
	var living="NPCs/ghoul_female2"
	op.rpc("near",living);await delay(.3)
	await step(roster[1],"corpse",living)
	await step(1,"bad_choice",living)
	await step(roster[1],"far",living)
	clear_dialogue.rpc();await delay(.3)
	for row in (await capture("rejected_requests")).values():check(not row.busy and not row.recovery,"ordinary refusal never forces recovery")
	if not await save_group(0):finish(false);return
	if not await restore_group(0,APARTMENT):finish(false);return
	check(await until(quiet,25),"corpse receipts cold-world restored")
	# Actual apartment chest and its original item resource.
	var chest=Util.World().get_node("PickUps/antique_chest")
	check(chest.item_data.unique_name=="accessory_jade_amulet","authored chest contains jade")
	give_fixture.rpc("antique_chest_key");await delay(.8)
	op.rpc("near","PickUps/antique_chest");await delay(.5)
	if not check(await until(func():return chest._ready_peers.size()==2 and not chest.is_busy(),15),"chest handshake ready"):finish(false);return
	await step(roster[1],"chest","PickUps/antique_chest")
	if not check(await until(func():return not chest.locked and not chest.is_busy(),8),"guest unlock consumes shared key"):finish(false);return
	await step(roster[1],"chest","PickUps/antique_chest")
	if not check(await until(func():return chest.opened and not chest.is_busy() and drops("accessory_jade_amulet","NetLoot_").size()==1,8),"chest creates world reward rather than transfer"):finish(false);return
	# Full recipient remains owed while another player collects successfully.
	await step(roster[2],"fill_jade");await delay(.5)
	var pickup=drops("accessory_jade_amulet")[0];var drop_path=str(Util.World().get_path_to(pickup))
	await step(roster[1],"pickup",drop_path);await delay(1.2)
	var full=await capture("jade_full_bag")
	check(full[1].jade==1 and full[roster[1]].jade==1 and full[roster[2]].jade==0 and full[roster[2]].owed.has("accessory_jade_amulet"),"jade full bag retains entitlement")
	await step(roster[2],"room_jade")
	for row in (await capture("jade_delivered")).values():check(row.jade==1 and row.receipts.has("accessory_jade_amulet"),"all three jade copies receipted once")
	await step(roster[1],"drop");await delay(.8)
	if not check(drops("accessory_jade_amulet","NetDrop_").size()==1,"real inventory drop remains transfer"):finish(false);return
	var transfer=drops("accessory_jade_amulet","NetDrop_")[0]
	await step(roster[1],"pickup",str(Util.World().get_path_to(transfer)));await delay(.8)
	for row in (await capture("jade_repickup")).values():check(row.jade==1,"re-pickup never repeats team reward")
	clear_dialogue.rpc();await delay(.3)
	if not await save_group(1):finish(false);return
	if not await restore_group(1,APARTMENT):finish(false);return
	await delay(1)
	for row in (await capture("jade_restored")).values():check(row.jade==1 and row.receipts.has("accessory_jade_amulet"),"jade and receipts survive whole checkpoint")
	check(Util.World().get_node("PickUps/antique_chest").opened,"opened chest remains opened")
	# Generic authored EventSpawn is a second producer, including a dead recipient.
	var event=load("res://scripts/mp/world/event_spawn_mp.gd").new()
	event.name="OriginEventFixture"
	Util.World().add_child(event)
	event.instances.assign([load(Items.item_table["accessory_amethyst_amulet"].pickup_path)])
	event.positions.assign([Util.Player().global_position+Vector3(1,0,0)])
	check(event.instances.size()==1 and event.positions.size()==1,"fixture configured typed spawn arrays")
	await step(roster[2],"dead")
	print("ORIGIN_EVENT_BEFORE ",event.get_script().resource_path," instances=",event.instances," session=",event._session()," restoring=",Util.World().get_node("NetPickups")._restoring)
	event.custom_activate();await delay(.8)
	for n in Util.World().get_children():
		if n is PickUp:print("ORIGIN_EVENT_PICKUP ",n.name," item=",n.item_data.unique_name," scene=",n.scene_file_path," reward=",n.get_meta("coop_world_reward",false))
	if not check(drops("accessory_amethyst_amulet","NetLoot_").size()==1,"generic event pickup is a world reward"):finish(false);return
	await step(1,"pickup",str(Util.World().get_path_to(drops("accessory_amethyst_amulet")[0])))
	await delay(1.3)
	for row in (await capture("event_reward_dead_member")).values():check(row.amethyst==1,"event equipment reaches each member including dead")
	finish(not failed)
