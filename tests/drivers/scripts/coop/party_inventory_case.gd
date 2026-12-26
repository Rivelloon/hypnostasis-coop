extends "res://scripts/coop/party_risk_case.gd"
## Complete copies of the two-player invitation checkpoint, plus one unused identity.
const KNIFE := "weapon_knife"
const EXPAND := "backpack_expansion"
const DARK := "res://scenes/abyss/dark_room.scn"

func world_ready() -> bool:
	return ready(DARK if mode.begins_with("capacity") else OWL) and not saves().loading()

func run() -> void:
	guest=multiplayer.get_peers()[0]
	roster=[1,guest]
	var source_slot=4 if mode=="capacity-cold" else 3
	var ok=saves().load_slot(source_slot) and await until(world_ready,60)
	if ok: ok=await until(func():return shared().ready_for_checkpoint(),12)
	if ok:
		match mode:
			"owed": ok=await deferred_knife()
			"capacity": ok=await capacity()
			"capacity-cold": ok=await capacity_restart()
			"late-third": ok=await new_member()
			_: ok=false
	print("INVENTORY_CASE_END ",mode," last_assertion=",fault)
	result.rpc(ok)

func shared(): return session().get_node("SharedItems")

@rpc("authority","call_local","reliable")
func inspect_member(seq: int, roster_phase_wait: bool) -> void:
	if roster_phase_wait and mode=="late-third" and saves().player_id=="inventory-new-third":
		var player=Util.Player()
		var controls=get_node("/root/OrdinaryEscrowCase")
		var deadline=Time.get_ticks_msec()+45000
		var pages=0
		while Time.get_ticks_msec()<deadline:
			if player._prophecy_vision_shown and player.is_reading_messages() and not player.cam.current:
				await controls._press_use()
				pages+=1
			elif pages>0 and player.cam.current and not player.is_frozen():
				break
			await delay(.15)
		print("INVENTORY_NEWCOMER_READING original_inputs=",pages," camera=",player.cam.current," frozen=",player.is_frozen())
	elif roster_phase_wait:
		await until(func():return Util.Player()!=null and Ready.ready(session(),Util.World()) and not Util.Player().is_frozen(),18)
	var p=Util.Player()
	if p==null: return
	var inv=p.inventory_data
	var row={"pid":saves().player_id,"alive":p.alive(),"ready":Ready.ready(session(),Util.World()) and not p.is_frozen(),"scene":Util.World().scene_file_path,"rows":p.inventory_extra_rows,"coins":local_count("silver_coin"),"knife":local_count(KNIFE),"can_fit":inv.can_pick_up_item_data(Items.item_table[KNIFE].duplicate(true)),"owed":shared()._local_owed.has(KNIFE),"notice":shared()._no_room_notified.has(KNIFE),"receipts":shared().export_player_receipts(),"gauze":local_count("gauze"),"ammo":local_count("ammo_9mm"),"revolver":local_count("weapon_revolver"),"flashlight":local_count("utility_flashlight"),"g17":local_count("weapon_g17"),"invitation":local_count("invitation"),"hp":p.get_health()}
	row["grid_height"]=p.inventory_control.player_inventory.inventory_height()
	row["grid_width"]=p.inventory_control.player_inventory.inventory_width()
	row["frozen"]=p.is_frozen()
	row["reading"]=p.is_reading_messages()
	row["world_ready"]=Ready.ready(session(),Util.World())
	if multiplayer.is_server(): reports[1]=row
	else: report.rpc_id(1,seq,row)

func members(label: String) -> Dictionary:
	sample_id+=1
	reports.clear()
	inspect_member.rpc(sample_id,label in ["third_restored","capacity_cold"])
	if not await until(func():return reports.size()==roster.size(),50 if label=="third_restored" else (22 if label=="capacity_cold" else 5)): return {}
	var out={}
	for row in reports.values(): out[row.pid]=row
	print("INVENTORY_OBSERVE ",label," ",JSON.stringify(out))
	return out

@rpc("authority","call_remote","reliable")
func clear_filler() -> void:
	var bag=Util.Player().inventory_data
	for id in bag.item_datas.keys():
		if bag.can_pick_up_item_data(Items.item_table[KNIFE].duplicate(true)): break
		var item=bag.item_datas[id]
		if item.unique_name=="gauze": bag.clear_item_data(item,id)

func deferred_knife() -> bool:
	var key=saves().player_id_for_peer(guest)
	var host=saves().player_id
	var ledger=shared().serialize_ledger()
	fault="unclaimed knife and full guest bag"
	if ledger.unlocks.has(KNIFE): return false
	fill_guest.rpc_id(guest)
	await delay(.6)
	var full=await members("full")
	if full.size()!=2 or full[key].can_fit or full[key].knife!=0 or full[host].knife!=0 or not full[host].can_fit: return false
	if not await save_slot(1): return false
	var pickup=load("res://entities/weapons/w_knife.tscn").instantiate()
	# A runtime-spawned knife without this flag is a player drop (NetDrop)
	# and must never generate a new party entitlement.
	pickup.set_meta("coop_world_reward",true)
	Util.World().add_child(pickup)
	pickup.global_position=Util.Player().global_position+Vector3.UP*.5
	await delay(.4)
	fault="ground pickup committed by host"
	if pickup.item_data.unique_name!=KNIFE or not pickup.has_method("interact_now"): return false
	pickup.interact()
	if not await until(func():return shared().serialize_ledger().unlocks.has(KNIFE),7): return false
	await delay(2.3)
	var held=await members("pending")
	fault="full backpack retains entitlement without a receipt"
	if held.size()!=2 or held[host].knife!=1 or held[key].knife!=0 or not held[key].owed or not held[key].notice or held[key].receipts.items.has(KNIFE) or shared().serialize_ledger().receipts[key].has(KNIFE): return false
	if not await save_slot(2) or not await restore(2): return false
	await delay(2.4)
	var restored=await members("pending_after_restore")
	if restored.size()!=2 or restored[key].knife!=0 or not restored[key].owed or restored[key].can_fit: return false
	clear_filler.rpc_id(guest)
	fault="free slots trigger one automatic delivery and matching receipts"
	if not await until(func():return shared().serialize_ledger().receipts[key].has(KNIFE),9): return false
	await delay(2.4)
	var after=await members("delivered")
	if after.size()!=2 or after[host].knife!=1 or after[key].knife!=1 or after[key].owed or not after[key].receipts.items.has(KNIFE) or after[key].gauze>=full[key].gauze: return false
	if not await save_slot(4) or not await restore(4): return false
	await delay(2.4)
	var last=await members("delivered_restored")
	return last.size()==2 and last[key].knife==1 and last[host].knife==1 and not last[key].owed and last[key].receipts.items.has(KNIFE)

func merchant():
	for n in Util.World().find_children("*","Node3D",true,false):
		if n.has_method("_sync_backpack_expansion") and n._is_in_dark_room(): return n
	return null

@rpc("authority","call_remote","reliable")
func open_expansion_shop() -> void:
	var owner=merchant()
	if owner==null: return
	var pos=owner.global_position
	var hit=floor_sample(pos+Vector3(1,1.7,0),4)
	if hit.get("hit",false):
		var xyz=hit.position
		Util.Player().global_position=Vector3(xyz[0],xyz[1]+.05,xyz[2])
		Util.Player().velocity=Vector3.ZERO

@rpc("authority","call_remote","reliable")
func pay_for_row() -> void:
	var owner=merchant()
	var hud=Util.HUD()
	if owner==null or not owner.is_visible_in_tree() or not owner.can_process() or Util.Player().global_position.distance_to(owner.global_position)>6: return
	owner._sync_backpack_expansion()
	owner._event_shop.activate()
	await delay(.3)
	if not hud.is_shop_open() or hud._shop_owner!=owner: return
	for i in range(hud.message_shop.get_child_count()-1):
		var row=hud.message_shop.get_child(i)
		if row.item_name==EXPAND and row.limit>0:
			hud._shop_item_index=i
			print("INVENTORY_SHOP_ROW ",owner.get_path()," price=",owner._shop_items[EXPAND].price)
			hud.input_shop("buy")
			return

func capacity() -> bool:
	fault="original dark room shop lists expansion, original party at level zero"
	var key=saves().player_id_for_peer(guest)
	var host=saves().player_id
	if merchant()==null or not merchant()._shop_items.has(EXPAND): return false
	open_expansion_shop.rpc_id(guest)
	if not wallet().account.credit("test:expansion-funds",7-wallet().account.balance): return false
	wallet()._broadcast_balance()
	await delay(.75)
	var before=await members("capacity_before")
	if before.size()!=2 or before[key].rows!=0 or before[host].rows!=0 or before[key].coins!=7 or before[host].coins!=7: return false
	if not await save_slot(1): return false
	fault="guest spends six shared coins, only guest gains one row"
	pay_for_row.rpc_id(guest)
	if not await until(func():return wallet().account.levels.get(key,0)==1 and not wallet().is_busy(),10): return false
	await delay(.6)
	var after=await members("capacity_after")
	if not expanded(after): return false
	return await save_slot(4)

func expanded(rows: Dictionary) -> bool:
	if rows.size()!=2: return false
	var host=saves().player_id
	var key=saves().player_id_for_peer(guest)
	return rows[key].rows==1 and rows[host].rows==0 and rows[key].coins==1 and rows[host].coins==1 and wallet().account.levels.get(key,0)==1 and wallet().account.levels.get(host,0)==0

func capacity_restart() -> bool:
	fault="both new processes restore guest upgrade and common balance"
	var rows=await members("capacity_cold")
	if not expanded(rows): return false
	var a=rows[saves().player_id]
	var b=rows[saves().player_id_for_peer(guest)]
	return a.grid_width==b.grid_width and b.grid_height==a.grid_height+1

func new_member() -> bool:
	var original=await members("duo_before_arrival")
	fault="two original players ready before third transport joins"
	if original.size()!=2 or not await save_slot(1) or multiplayer.get_peers().size()!=1: return false
	var old=saves()._read_body(1)
	fault="new player arrives through normal admission and confirms equipment"
	if not await until(func():return session().peers_in_scene().size()==2 and shared().ready_for_checkpoint(),65): return false
	roster=[1]
	roster.append_array(multiplayer.get_peers())
	var newcomer="inventory-new-third"
	if not await until(func():return shared().serialize_ledger().receipts.get(newcomer,{}).size()>=old.reward_ledger.unlocks.size(),12): return false
	await delay(1)
	var joined=await members("third_joined")
	fault="fresh identity has shared gear and progress; original finite ammo remains with guest"
	if not joined.has(newcomer) or joined.size()!=3: return false
	for id in original:
		if joined[id]!=original[id]: return false
	var third=joined[newcomer]
	if not third.ready or not third.alive or third.scene!=OWL or third.ammo!=0 or third.coins!=0 or third.invitation!=1: return false
	if third.revolver!=1 or third.g17!=1 or third.flashlight!=1 or third.receipts.items!=old.reward_ledger.unlocks: return false
	if not await save_slot(4): return false
	fault="three-person save and live restore by identity"
	var saved=saves()._read_body(4)
	if saved.players.size()!=3 or not saved.players.has(newcomer) or saved.team_wallet.campaign_id!=old.team_wallet.campaign_id: return false
	var prev=weakref(Util.World())
	if not saves().load_slot(4) or not await until(func():return Util.World()!=null and Util.World()!=prev.get_ref() and not saves().loading() and session().peers_in_scene().size()==2 and shared().ready_for_checkpoint(),50): return false
	await delay(.7)
	var reread=await members("third_restored")
	return reread==joined
