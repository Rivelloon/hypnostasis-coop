extends "res://scripts/coop/sewer_boundary_probe.gd"
## Isolated copies of the invited party. All settlement and restoration use product services.
const OWL := "res://scenes/owl_room/owl_room.tscn"
const Store = preload("res://scripts/coop/checkpoint_store.gd")
var guest := 0
var fault := "initial load"
var expect_rejoin := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	born = Time.get_ticks_msec()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--party-risks="): mode = arg.get_slice("=",1)
	set_process(not mode.is_empty())

func _process(delta: float) -> void:
	if mode=="spectator-three":
		if Time.get_ticks_msec()-born>130000 and not finished:
			finished=true
			print("SLOT3_RESULT FAIL three-player timeout")
			get_tree().quit(2)
		if not began and session()!=null and session().is_online() and multiplayer.is_server() and Util.is_in_main_menu() and multiplayer.get_peers().size()==2 and saves()._peer_ids.size()==2 and not session().get_node("CampaignAdmission").connection_pending():
			began=true
			triple.call_deferred()
		return
	if expect_rejoin and Util.is_in_main_menu() and session()!=null and session().can_connect_here():
		expect_rejoin = false
		session().join("127.0.0.1")
	super(delta)

func run() -> void:
	guest = multiplayer.get_peers()[0]
	roster = [1,guest]
	var ok = saves().load_slot(3) and await until(world_ready,65)
	if ok:
		await delay(1)
		match mode:
			"enemy": ok = await enemy_target()
			"version": ok = await version_roundtrip()
			"purchase": ok = await purchase()
			"gift": ok = await gifts()
			"rescue": ok = await rescue()
			"wipe": ok = await wipe()
			"corruption": ok = await corruption()
			"disconnect": ok = await disconnect_save()
			"gift-drop","rescue-drop": ok = await escrow_disconnect(mode=="rescue-drop")
			_: ok = false
	print("PARTY_RISK_END ",mode," last_check=",fault)
	result.rpc(ok)

func world_ready() -> bool:
	return ready("res://scenes/abyss/abyss1.tscn" if mode=="enemy" else OWL) and not saves().loading()

@rpc("authority","call_local","reliable")
func result(ok: bool) -> void:
	finished = true
	print("SLOT3_RESULT ", "PASS" if ok else "FAIL")
	await delay(.35)
	get_tree().quit(0 if ok else 2)

func shop(): return Util.World().get_node("NPCs/owlman")
func wallet(): return session().get_node("PurchaseCoordinator")
func local_count(item: String) -> int:
	var total = 0
	var bag = Util.Player().inventory_data
	for obj in bag.item_datas.values() + Array(bag.keychain_item_datas):
		if obj==null: continue
		if obj.unique_name==item: total += int(obj.quantity)
	return total

@rpc("authority","call_local","reliable")
func observe(ticket: int,item: String) -> void:
	var p=Util.Player()
	var inv={}
	for obj in p.inventory_data.item_datas.values() + Array(p.inventory_data.keychain_item_datas):
		if obj==null: continue
		inv[obj.unique_name]=int(inv.get(obj.unique_name,0))+int(obj.quantity)
	var row={"pid":saves().player_id,"count":local_count(item),"coins":local_count("silver_coin"),"inv":inv,"hp":p.get_health(),"alive":p.alive(),"camera":p.cam.current,"ready":Ready.ready(session(),Util.World()),"scene":Util.World().scene_file_path}
	if shop()._shop_items.has(item): row.stock=int(shop()._shop_items[item].limit)
	if multiplayer.is_server(): reports[1]=row
	else: report.rpc_id(1,ticket,row)

func snapshot(label: String,item: String) -> Dictionary:
	sample_id+=1
	reports.clear()
	observe.rpc(sample_id,item)
	if not await until(func():return reports.size()==2,4): return {}
	print("PARTY_RISK ",label," ",JSON.stringify(reports))
	return reports.duplicate(true)

@rpc("authority","call_local","reliable")
func setup_shop(item: String) -> void:
	var p=Util.Player()
	var pos=shop().global_position
	var floor_hit=floor_sample(pos+Vector3(1,1.7,0),4)
	if floor_hit.get("hit",false):
		var v=floor_hit.position
		p.global_position=Vector3(v[0],v[1]+.05,v[2])
		p.velocity=Vector3.ZERO
	shop().update_shop(item,1)

@rpc("authority","call_local","reliable")
func buy(item: String) -> void: wallet().request_purchase(shop(),item)

func purchase() -> bool:
	fault="find item with original price and positive stock"
	var item=""
	for key in shop()._shop_items:
		var entry=shop()._shop_items[key]
		if preload("res://scripts/coop/item_policy.gd").supplies(key) and int(entry.limit)>0 and int(entry.price)>0:
			item=key
			break
	if item=="": return false
	var price=int(shop()._shop_items[item].price)
	# Stage the last shared consumable in the host ledger as well as both UIs.
	# Equipment has personal limits and cannot exercise this race.
	var stock: Dictionary = wallet()._stock(shop(),item)
	stock.remaining=1
	setup_shop.rpc(item)
	wallet().account.credit("private:last-unit",100)
	wallet()._broadcast_balance()
	await delay(.8)
	var before=await snapshot("last_unit_fixture",item)
	if before.is_empty() or before[1].stock!=1 or before[guest].stock!=1: return false
	buy.rpc(item)
	fault="two buyers settle the last unit"
	if not await until(func():return int(shop()._shop_items[item].limit)==0 and not wallet().is_busy(),12): return false
	await delay(.6)
	var after=await snapshot("last_unit_result",item)
	if after.is_empty(): return false
	var wins=0
	for peer in roster:
		if after[peer].stock!=0 or int(stock.remaining)!=0: return false
		var diff=int(after[peer].count)-int(before[peer].count)
		var paid=int(before[peer].coins)-int(after[peer].coins)
		print("RISK_LAST_UNIT peer=",peer," diff=",diff," paid=",paid," price=",price)
		if diff==int(Items.item_table[item].quantity) and paid==price: wins+=1
		elif diff!=0 or paid!=0: return false
	return wins==1 and await save_and_compare(after,item)

func add_gauze() -> bool:
	var inv=Util.Player().inventory_data
	var obj=Items.item_table["gauze"].duplicate()
	return inv.can_pick_up_item_data(obj) and inv.pick_up_item_data(obj)

func handoff() -> int:
	var inv=Util.Player().inventory_data
	for id in inv.item_datas:
		var obj=inv.item_datas[id]
		if obj.unique_name=="gauze":
			var qty=int(obj.quantity)
			session().get_node("ItemGifts").give(obj,inv,id,guest)
			return qty
	return 0

@rpc("authority","call_remote","reliable")
func fill_guest() -> void:
	for i in range(1500):
		if not add_gauze(): break
	print("PARTY_RISK_FULL_BAG ",not Util.Player().inventory_data.can_pick_up_item_data(Items.item_table["gauze"].duplicate()))

func gifts() -> bool:
	var service=session().get_node("ItemGifts")
	fault="register both gift recipients"
	if not await until(func():return service._ready_peers.size()==2,10): return false
	for full in [false,true]:
		if not add_gauze(): return false
		if full:
			fill_guest.rpc_id(guest)
			await delay(.8)
		var before=await snapshot("gift_before_full_"+str(full),"gauze")
		var qty=handoff()
		fault="host transfer submitted full="+str(full)
		if qty<=0 or not service.has_active_transactions(): return false
		if not await until(func():return not service.is_busy(),15): return false
		await delay(.35)
		var after=await snapshot("gift_after_full_"+str(full),"gauze")
		if before.is_empty() or after.is_empty(): return false
		var change=0 if full else qty
		if after[1].count!=before[1].count-change or after[guest].count!=before[guest].count+change: return false
		if full and not await save_and_compare(after,"gauze"): return false
	return true

func save_slot(n: int) -> bool:
	if not await until(func():return session().get_node("SharedItems").ready_for_checkpoint(),12): return false
	var answer=[]
	saves().save(n,func(header,error):answer.assign([header,error]))
	if not await until(func():return not answer.is_empty(),22): return false
	print("PARTY_RISK_SAVE ",n," ",answer)
	return str(answer[1]).is_empty()

func restore(n: int) -> bool:
	var old=weakref(Util.World())
	return saves().load_slot(n) and await until(func():return world_ready() and old.get_ref()!=Util.World(),65)

func same_party(first: Dictionary,second: Dictionary) -> bool:
	if first.size()!=2 or second.size()!=2: return false
	for a in first.values():
		var found=false
		for b in second.values():
			if b.pid==a.pid and b.scene==a.scene and b.ready and b.alive and b.inv==a.inv and is_equal_approx(float(a.hp),float(b.hp)) and a.get("stock")==b.get("stock"): found=true
		if not found: return false
	return true

func save_and_compare(before: Dictionary,item: String) -> bool:
	fault="whole-party save and reload"
	if not await save_slot(4) or not await restore(4): return false
	await delay(.6)
	return same_party(before,await snapshot("restored",item))

@rpc("authority","call_local","reliable")
func death() -> void: Util.Player().die()

func rescue() -> bool:
	var coordinator=session().get_node("RescueCoordinator")
	var p=Util.Player()
	var other=session().get_remote_players()[guest]
	p.global_position=other.global_position+Vector3(.75,.02,0)
	p.velocity=Vector3.ZERO
	if not add_gauze(): return false
	await delay(.5)
	death.rpc_id(guest)
	fault="downed guest visible to host"
	if not await until(func():return coordinator._dead(other),8): return false
	var baseline=local_count("gauze")
	for reason in ["move","injury","finish"]:
		fault="start rescue "+reason
		coordinator.request(guest)
		if not await until(func():return not coordinator._local.is_empty(),5): return false
		var origin=p.global_position
		if reason=="move": p.global_position+=Vector3(.95,0,0)
		if reason=="injury": p.set_health(p.get_health()-1)
		fault="settle rescue "+reason
		if not await until(func():return not coordinator.is_busy(),10): return false
		if reason!="finish":
			if local_count("gauze")!=baseline or not coordinator._dead(other): return false
			p.global_position=origin
			await delay(.4)
		print("PARTY_RISK_RESCUE ",reason," gauze=",local_count("gauze")," target_down=",coordinator._dead(other))
	await delay(.6)
	var rows=await snapshot("revived","gauze")
	return rows.size()==2 and rows[guest].alive and rows[guest].camera and local_count("gauze")==baseline-1

func wipe() -> bool:
	fault="persist checkpoint before both deaths"
	if not await save_slot(4): return false
	var before=await snapshot("pre_wipe","gauze")
	if not add_gauze(): return false
	var old=weakref(Util.World())
	death.rpc()
	fault="wait for original group wipe and checkpoint"
	if not await until(func():return world_ready() and Util.World()!=old.get_ref(),55): return false
	return same_party(before,await snapshot("post_wipe","gauze"))

func truncate_fixture(path: String) -> bool:
	var f=FileAccess.open(path,FileAccess.WRITE)
	if f==null: return false
	f.store_string("{truncated")
	f.close()
	return true

func corruption() -> bool:
	var path=saves().mp_path(4)
	fault="two distinct normal saves"
	if not await save_slot(4): return false
	var before=await snapshot("backup_party","gauze")
	var original=FileAccess.get_sha256(path)
	if not add_gauze() or not await save_slot(4): return false
	if FileAccess.get_sha256(path+".bak")!=original or FileAccess.get_sha256(path)==original: return false
	fault="partial write and corrupted primary fall back to backup"
	if not truncate_fixture(path+".tmp") or not truncate_fixture(path) or not Store.read_one(path).is_empty(): return false
	if not await restore(4) or not same_party(before,await snapshot("backup_restored","gauze")): return false
	var w=Util.World()
	fault="both copies corrupt, reject load without replacing live world"
	return truncate_fixture(path+".bak") and not saves().load_slot(4) and Util.World()==w and world_ready()

@rpc("authority","call_remote","reliable")
func arm_rejoin() -> void: expect_rejoin=true

func disconnect_save() -> bool:
	fault="baseline save"
	if not await save_slot(4): return false
	var before=await snapshot("before_disconnect","gauze")
	var digest=FileAccess.get_sha256(saves().mp_path(4))
	if not add_gauze(): return false
	arm_rejoin.rpc_id(guest)
	await delay(.35)
	var answer=[]
	saves().save(4,func(header,error):answer.assign([header,error]))
	fault="disconnect during active save"
	if not saves().saving(): return false
	multiplayer.multiplayer_peer.disconnect_peer(guest,false)
	if not await until(func():return not answer.is_empty(),20) or str(answer[1]).is_empty(): return false
	print("PARTY_RISK_ABORT ",answer)
	if FileAccess.get_sha256(saves().mp_path(4))!=digest: return false
	fault="original member rejoins under new transport ID"
	return await rejoin_saved_party(before)

func triple() -> void:
	var ok=await triple_camera()
	print("PARTY_RISK_END spectator-three last_check=",fault)
	result.rpc(ok)

func triple_camera() -> bool:
	fault="start fresh three-player tutorial"
	if not get_node("/root/CoopBootstrap").start_campaign("res://scenes/transition/tutorial.tscn"): return false
	if not await until(func():return Util.World()!=null and Ready.ready(session(),Util.World()) and not saves().saving() and session().peers_in_scene().size()==2 and session().get_node("SharedItems").ready_for_checkpoint(),60): return false
	var player=Util.Player()
	var pos=player.global_position
	player.die()
	fault="host sees two living teammates"
	if not await until(func():return player.has_node("CoopSpectator") and player.get_node("CoopSpectator").current and player.get_node("CoopSpectator")._eligible().size()==2,12): return false
	var cam=player.get_node("CoopSpectator")
	var first=cam.target_id
	var event=InputEventKey.new()
	event.keycode=KEY_BRACKETRIGHT
	event.pressed=true
	Input.parse_input_event(event)
	fault="bracket key actually switches to second living player"
	if not await until(func():return cam.target_id!=first and cam.target_id in multiplayer.get_peers(),4): return false
	var second=cam.target_id
	var release=InputEventKey.new()
	release.keycode=KEY_BRACKETRIGHT
	release.pressed=false
	Input.parse_input_event(release)
	death.rpc_id(second)
	fault="automatic fallback after watched player dies"
	if not await until(func():return cam.target_id==first and cam._eligible().size()==1,8): return false
	print("PARTY_RISK_THREE ",first," -> ",second," -> ",cam.target_id)
	return cam.current and player.get_viewport().get_camera_3d()==cam and player._dead and pos.distance_to(player.global_position)<.3

func escrow_disconnect(rescuing: bool) -> bool:
	var p=Util.Player()
	var service=session().get_node("RescueCoordinator" if rescuing else "ItemGifts")
	if not add_gauze() or not await save_slot(4): return false
	var before=await snapshot("escrow_checkpoint","gauze")
	var digest=FileAccess.get_sha256(saves().mp_path(4))
	arm_rejoin.rpc_id(guest)
	await delay(.4)
	fault="observe original escrow debit before cutting receiver transport"
	if rescuing:
		p.global_position=session().get_remote_players()[guest].global_position+Vector3(.75,.02,0)
		p.velocity=Vector3.ZERO
		death.rpc_id(guest)
		if not await until(func():return service._dead(service._player(guest)),8): return false
		get_tree().multiplayer_poll=false
		service.request(guest)
		var deadline=Time.get_ticks_msec()+7500
		while (service._jobs.is_empty() or service._jobs.values()[0].state!="revive") and Time.get_ticks_msec()<deadline:
			await get_tree().process_frame
		if service._paid.is_empty() or service._jobs.is_empty() or service._jobs.values()[0].state!="revive":
			get_tree().multiplayer_poll=true
			return false
	else:
		if not await until(func():return service._ready_peers.size()==2,8): return false
		var moved=handoff()
		if moved!=1 or service._pending.is_empty() or not service._pending.values()[0].held: return false
	if local_count("gauze")!=before[1].count-1:
		get_tree().multiplayer_poll=true
		return false
	print("PARTY_RISK_ESCROW actual sender debit before receiver acknowledgement ",mode)
	multiplayer.multiplayer_peer.disconnect_peer(guest,false)
	get_tree().multiplayer_poll=true
	fault="uncertain transaction requires group recovery"
	if not await until(func():return service.requires_checkpoint(),12): return false
	var rejected=[]
	saves().save(4,func(header,error):rejected.assign([header,error]))
	if rejected.is_empty() or str(rejected[1]).is_empty() or FileAccess.get_sha256(saves().mp_path(4))!=digest: return false
	fault="same receiver rejoins, recover entire party before debit"
	if not await rejoin_saved_party(before): return false
	return not service.requires_checkpoint() and not service.is_busy()

func rejoin_saved_party(before: Dictionary) -> bool:
	if not await until(func():return multiplayer.get_peers().size()==1 and multiplayer.get_peers()[0]!=guest and saves()._join_wait_peers.size()==1 and session().get_node("CampaignAdmission").can_restore_checkpoint(),65): return false
	guest=multiplayer.get_peers()[0]
	roster=[1,guest]
	return await restore(4) and same_party(before,await snapshot("reconnected","gauze"))

@rpc("authority","call_remote","reliable")
func witness_target(ticket: int,path: String,expected: int) -> void:
	var net=Util.World().get_node_or_null(path)
	if net==null: return
	var seen=await until(func():return net.target_peer==expected,3)
	report.rpc_id(1,ticket,{"seen":seen,"target":net.target_peer,"enemy_hp":net.npc._health,"hp":Util.Player().get_health()})

func party_target(path: String,expected: int) -> bool:
	var net=Util.World().get_node(path)
	if not await until(func():return net.target_peer==expected,8): return false
	reports.clear()
	sample_id+=1
	witness_target.rpc_id(guest,sample_id,path,expected)
	if not await until(func():return reports.has(guest),4): return false
	print("PARTY_RISK_AI ",path," host_target=",net.target_peer," guest=",JSON.stringify(reports[guest]))
	return reports[guest].seen and net.target_peer==expected

func standing_point(npc: Node3D,dist: float) -> Variant:
	var forward=Util.get_forward(npc) if npc.angle_radius_flip else -Util.get_forward(npc)
	for angle in [0,18,-18,34,-34]:
		var point=npc.global_position+forward.rotated(Vector3.UP,deg_to_rad(angle))*dist
		var ray=floor_sample(point+Vector3.UP*1.8,4)
		if ray.get("standing_clear",false) and float(ray.normal[1])>.70:
			var xyz=ray.position
			return Vector3(xyz[0],xyz[1]+.06,xyz[2])
	return null

@rpc("authority","call_local","reliable")
func stand(point: Vector3) -> void:
	Util.Player().global_position=point
	Util.Player().velocity=Vector3.ZERO

func enemy_target() -> bool:
	fault="choose an actual hostile on the checkpoint map with two clear standing spots"
	for net in Util.World().find_children("NpcNet","",true,false):
		var npc=net.npc
		if npc==null or not npc.can_process() or not npc.is_visible_in_tree() or npc.friendly or not npc.alive(): continue
		var near_point=standing_point(npc,2.3)
		var far_point=standing_point(npc,5)
		if near_point==null or far_point==null: continue
		var path=str(Util.World().get_path_to(net))
		stand.rpc_id(guest,near_point)
		fault="guest is seen and chosen on both peers"
		if not await party_target(path,guest): return false
		stand(far_point)
		await delay(.3)
		death.rpc_id(guest)
		fault="downed target removed; host and guest agree on living target"
		if not await party_target(path,1): return false
		return session().get_remote_players()[guest].is_dead() and Util.Player().alive()
	return false

func version_roundtrip() -> bool:
	fault="read and rewrite the invited save using this release"
	var before=await snapshot("release_loaded","gauze")
	if not await save_slot(3) or not await restore(3): return false
	await delay(.5)
	return same_party(before,await snapshot("release_resaved","gauze"))
