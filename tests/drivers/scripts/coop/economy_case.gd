extends "res://scripts/coop/full_campaign_material_fixture.gd"
## PRIVATE original engine, original pickups/shop methods and coherent snapshots.
## Declared map/position/inventory stimuli; not earned natural campaign progress.
const Wallet = preload("res://scripts/coop/team_wallet.gd")
var actual_scene := TUTORIAL
var answers: Dictionary = {}
var dismiss_lessons := false
var sample_items: Array = ["painkiller","gauze","weapon_knife","utility_flashlight","accessory_white_feather_ring","attachment_laser_sight","scarab","silver_coin","elixir_green","alchemy_ingredient_mercury","alchemy_ingredient_sulfur","head_hollowed_crown","refreshment_beer","sin","accessory_amber_amulet","ammo_9mm"]

func _ready() -> void:
	process_mode=Node.PROCESS_MODE_ALWAYS
	started=Time.get_ticks_msec()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--economy-case="): case_name=arg.get_slice("=",1)
		elif arg.begins_with("--economy-players="): players=int(arg.get_slice("=",1))
	if case_name.is_empty(): set_process(false); return
	if case_name in ["ring-shops", "all-shops"]:
		sample_items.append_array(["accessory_basalt_ring", "accessory_dark_feather_ring"])
	if case_name == "all-shops": sample_items.append_array(["weapon_deagle", "powder_crimson", "attachment_tactical_light"])
	TranslationServer.set_locale("zh_CN")
	print("ECONOMY_SCOPE original engine actual pickup/shop/checkpoint endpoints; declared location/item stimuli; no cross-PC or natural-route claim")

func _process(delta: float) -> void:
	super(delta)
	if dismiss_lessons and Util.Player()!=null:
		var presenter=session().get_node("TutorialPresenter")
		if not presenter._flashing: clear_dialogue()

func claims() -> Node: return session().get_node("CampaignItems")
func wallet() -> Node: return session().get_node("PurchaseCoordinator")
func shared() -> Node: return session().get_node("SharedItems")
func quiet() -> bool: return ready(actual_scene) and not saves().saving() and not saves().loading() and not claims().is_busy() and not wallet().is_busy() and shared().ready_for_checkpoint() and not saves()._travel_busy()

@rpc("authority","call_local","reliable")
func op(action: String,data: Variant=null) -> void:
	var p=Util.Player()
	match action:
		"alchemy": Util.World().get_node(data.path).handle_interaction()
		"mix":
			var altar=Util.World().get_node(str(data))
			altar.interact(4);altar.interact(2);altar.interact(0)
		"claim": claims().request(Util.World().get_node(data.path),data.kind,data.choice)
		"loot_prepare":
			var npc=Util.World().get_node(str(data))
			npc.take_damage(999999)
		"fixture_roll":
			var npc=Util.World().get_node(str(data))
			npc._pending_loot={"unique_name":"accessory_amber_amulet","count":1};npc._has_pending_loot=true
		"fixture_drop":
			var drop=load(Items.item_table["weapon_knife"].pickup_path).instantiate()
			drop.set_meta("coop_transfer",true)
			Util.World().add_child(drop)
			drop.global_position=p.global_position+Vector3(1,0,0)
		"fixture_event":
			var event=EventItem.new();event.name="EconomyEventFixture";event.method=EventItem.Method.GIVE
			event.item=Items.item_table["ammo_9mm"].duplicate(true);event.item.quantity=7
			event.one_shot=true
			Util.World().add_child(event)
		"vending": Util.World().get_node(str(data)).event_loot.custom_activate()
		"orb": Util.World().get_node(data.path)._apply(data.choice)
		"recipe":
			p.add_note(load("res://resources/notes/recipe_medicine1.tres"))
			Items.unlock_crafting_recipe("recipe_medicine1")
		"emit": Util.World().get_node(data.path).emit(data.action)
		"talk":
			dismiss_lessons=false
			var target=Util.World().get_node(str(data))
			session().get_node("TalkLocks").request(target,func():target.emit("talk"))
		"fixture_npc":
			var entity=load(data.resource).instantiate()
			entity.name=data.name
			if data.has("type"):entity.servant_type=data.type
			if data.has("dialogue"):entity.dialogue=data.dialogue
			Util.World().add_child(entity)
			entity.global_position=data.get("position",p.global_position+Vector3(1,0,0))
		"clear": clear_dialogue()
		"dismiss": dismiss_lessons=true
		"near":
			var target=Util.World().get_node(str(data))
			p.global_position=target.global_position+Vector3(.5,0,.5);p.velocity=Vector3.ZERO
		"pickup": Util.World().get_node(str(data)).interact()
		"buy": wallet().request_purchase(Util.World().get_node(data.path),data.item)
		"shop_floor":
			var floor_body := StaticBody3D.new()
			var collision := CollisionShape3D.new()
			var box := BoxShape3D.new()
			box.size = Vector3(30, 1, 30)
			collision.shape = box
			floor_body.add_child(collision)
			Util.World().add_child(floor_body)
			floor_body.global_position = Vector3(0, 50, 0)
		"place_ring_merchant":
			var location = load(data.scene).instantiate()
			var found: Node
			for candidate in location.find_children("*", "", true, false):
				if wallet()._script_has(candidate, data.script):
					found = candidate
					break
			if check(found != null, "authored merchant in " + str(data.scene)):
				found.get_parent().remove_child(found)
				found.name = data.name
				Util.World().add_child(found)
				found.global_position = data.get("position", p.global_position + Vector3.RIGHT)
			location.free()
		"buy_ring_hud":
			var owner = Util.World().get_node(data.path)
			var shop = owner.get(data.get("event", "event_shop" if data.item == "accessory_basalt_ring" else "_event_shop"))
			clear_dialogue()
			shop.custom_activate()
			await delay(0.6)
			var hud = Util.HUD()
			for index in range(hud.message_shop.get_child_count() - 1):
				var entry = hud.message_shop.get_child(index)
				if entry.item_name == data.item:
					check(entry.limit > 0 and entry.price == data.get("price", 5), "buyer sees available original offer and exact price")
					hud._shop_item_index = index
					hud.input_shop("buy")
					return
			check(false, "ring in authored shop HUD")
		"die": p.set_health(0);p.die()
		"add": p.give_item(str(data))
		"level": p.add_symbol(TransformationCircle.Symbol.SALT);p.set_symbol_level(TransformationCircle.Symbol.SALT,2)
		"attune": p.last_drawn_symbol=int(data)
		"fill":
			for i in range(80):
				var item: Resource=Items.item_table["first_aid_kit"].duplicate(true)
				if not p.inventory_data.can_pick_up_item_data(item): break
				p.inventory_data.pick_up_item_data(item)
			for i in range(100):
				var item: Resource=Items.item_table["powder_white"].duplicate(true)
				item.quantity=255
				if not p.inventory_data.can_pick_up_item_data(item): break
				p.inventory_data.pick_up_item_data(item)
		"room":
			for uuid in p.inventory_data.item_datas.keys():
				var item=p.inventory_data.item_datas[uuid]
				if item.unique_name in ["first_aid_kit","gauze","powder_white"]: p.inventory_data.clear_item_data(item,uuid)
		"grant_event":
			var source=Util.World().get_node(str(data))
			if not source._disabled:
				source.set_callback(func():
					source.set_meta("fixture_completed",int(source.get_meta("fixture_completed",0))+1)
					check(source.get_meta("fixture_completed")==1,"scripted event completion delivered once after confirmation")
				)
				source.activate()
				if not multiplayer.is_server():check(not source._disabled and not source.has_meta("fixture_completed"),"client event does not advance before host response")
			else:
				source.activate()
				check(source.get_meta("fixture_completed",0)==1,"one-shot repeat does not replay completion")
		"local_validate":
			check(claims().valid(claims().serialize_player(),false),"personal ledger validates")
			check(Wallet.valid(wallet().account.serialize()) if multiplayer.is_server() else true,"wallet validates")
		"name":
			var board=session().get_node("Scoreboard")
			board._net_hello.rpc_id(1,"经济测试队友") if not multiplayer.is_server() else board._register(1,"经济测试房主")

func send(peer: int,action: String,data: Variant=null) -> void:
	if peer==1: op(action,data)
	else: op.rpc_id(peer,action,data)

@rpc("authority","call_local","reliable")
func sample(id: int,label: String) -> void:
	var p=Util.Player()
	var counts := {}
	for item in sample_items: counts[item]=p.get_item_count(item)
	if case_name == "all-shops" and label.get_slice("_",1) in ["Butcher","Anima","Owl","Mannequin","Reception"] and (label.begins_with("before_") or label.begins_with("after_")):
		# Host delivery can finish synchronously before the UI cache refreshes.
		# Capture the actual bag at settlement; also require the UI to catch up.
		var goods := {"Butcher":"weapon_deagle","Anima":"powder_crimson","Owl":"gauze","Mannequin":"attachment_tactical_light","Reception":"head_hollowed_crown"}
		var item_name: String = goods[label.get_slice("_",1)]
		var actual: int = p._count_in_bag(item_name)
		var cached: int = counts[item_name]
		if actual != cached:
			await until(func(): return p.get_item_count(item_name) == actual, 1.0)
		print("SHOP_DELIVERY ",label," bag=",actual," immediate=",cached," settled=",p.get_item_count(item_name))
		check(actual == p._count_in_bag(item_name) and p.get_item_count(item_name) == actual, "physical delivery and UI agree " + label)
		counts[item_name] = actual
	var row={"part":saves()._player_part() if case_name=="cold" else {},"pid":saves().player_id,"counts":counts,"dead":p._dead,"claims":claims().serialize_player(),"level":p.get_symbol_level(TransformationCircle.Symbol.SALT),"attune":p.last_drawn_symbol,"wallet":wallet().serialize_campaign() if multiplayer.is_server() else {},"rows":session().get_node("Scoreboard").rows.duplicate(true),"orbs":[p._orb_health_upgrades,p._orb_damage_upgrades,p._orb_stamina_upgrades],"chat":session().get_node("Chat").history.duplicate(true),"recipe":Items.crafting_recipe_notes.get("recipe_medicine1",false),"lessons":session().get_node("TutorialPresenter").serialize_player()}
	print("ECONOMY_SAMPLE ",label," ",JSON.stringify(row))
	if multiplayer.is_server(): reports[1]=row
	else: report.rpc_id(1,id,row)

func snap(label: String) -> Dictionary:
	sample_id+=1;reports.clear();sample.rpc(sample_id,label)
	check(await until(func():return reports.size()==players,8),"all endpoints "+label)
	return reports.duplicate(true)

func ledger_unit() -> void:
	var w=Wallet.new();w.owner_id="a"
	check(w.restore({"version":1,"balance":13,"sequence":5,"credits":{"old":2},"receipts":{},"levels":{}}),"legacy shared wallet accepted")
	for i in players: w.enroll(str(i))
	w.opening_balance=0
	for i in players: check(w.funds(str(i))==13,"legacy remainder copied each original member")
	w.enroll("new");check(w.funds("new")==0,"newcomer cannot replay old money")
	check(not w.credit("old",2),"old income not replayed")
	check(w.credit("income",4),"new world income credited once")
	check(not w.credit("income",4),"income duplicate rejected")
	check(w.reserve("buy",{"pid":"0","cost":5,"kind":"shop","source":"x"}),"individual reserve")
	check(w.funds("0")==12 and w.funds("1")==17,"spending isolated")
	check(w.serialize().is_empty(),"pending money cannot serialize")
	check(w.finish("buy",false) and w.funds("0")==17,"failed purchase refund only buyer")
	check(w.transfer("gift","0","1",3) and not w.transfer("gift","0","1",3),"transfer atomic and duplicate ignored")
	check(w.funds("0")==14 and w.funds("1")==20,"gift conserves sum")
	var data=JSON.parse_string(JSON.stringify(w.serialize()))
	check(Wallet.valid(data),"wallet JSON round-trip valid")
	var other=Wallet.new();other.owner_id="0";check(other.restore(data) and other.funds("0")==14,"restore exact personal balances")

func run() -> void:
	roster=[1]
	for peer in multiplayer.get_peers():roster.append(peer)
	ledger_unit()
	if case_name=="cold": await cold_case();finish(not failed);return
	if not check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL),"start original campaign"):finish(false);return
	if not check(await until(func():return quiet(),85),"initial party checkpoint ready"):finish(false);return
	if case_name=="core": await core_case()
	elif case_name=="shops": await shop_case()
	elif case_name in ["ring-shops", "all-shops"]:
		await ring_shop_case()
		if case_name == "all-shops" and not failed: await other_shop_case()
	elif case_name=="fault": await fault_case()
	elif case_name=="legacy": await legacy_case()
	elif case_name=="personal": await personal_case()
	elif case_name=="loot": await loot_case()
	elif case_name=="sources": await sources_case()
	else: check(false,"known economy case")
	finish(not failed)

func core_case() -> void:
	var pickup: Node
	for node in Util.World().find_children("*","PickUp",true,false):
		if node.item_data.unique_name=="painkiller" and not node.disable_pickup: pickup=node;break
	if not check(pickup!=null,"authored tutorial painkiller source exists"): return
	var path := str(Util.World().get_path_to(pickup))
	var quantity := int(pickup.item_data.quantity)
	var key: String = claims().key(pickup)
	var before=await snap("before_pickup")
	op.rpc("near",path);await delay(.6)
	for peer in roster:
		send(peer,"pickup",path)
		if not check(await until(func():return claims().sources.has(key) and claims().sources[key].claimed.has(saves().player_id_for_peer(peer)),12),"personal claim "+str(peer)):return
		if peer!=roster.back(): check(is_instance_valid(pickup) and not pickup.is_queued_for_deletion(),"source remains for unclaimed members")
	await delay(.4)
	check(Util.World().get_node_or_null(path)==null,"source removed after all claims")
	var after=await snap("all_picked")
	for peer in roster: check(after[peer].counts.painkiller==before[peer].counts.painkiller+quantity,"original quantity once for every member")
	op.rpc("dismiss");await delay(1);op.rpc("clear");await delay(.3)
	wallet()._enroll_members();wallet().account.credit("fixture-world-income",30);wallet()._broadcast_balance()
	await delay(.4)
	var guest: int=roster[1]
	wallet()._gift(1,wallet()._epoch,"fixture-gift",guest,3)
	wallet()._gift(1,wallet()._epoch,"fixture-gift",guest,3)
	await delay(.3)
	check(wallet().personal_balance(1)==27 and wallet().personal_balance(guest)==33,"wire gift replay does not duplicate")
	send(guest,"level");await delay(1)
	var levels=await snap("shared_level")
	for peer in roster: check(levels[peer].level==2,"level II shared")
	send(guest,"attune",TransformationCircle.Symbol.SALT);await delay(.4)
	var tuned=await snap("personal_attune")
	check(tuned[guest].attune==TransformationCircle.Symbol.SALT and tuned[1].attune==levels[1].attune,"attunement stays personal")
	check(await until(quiet,30),"first-use presentations completed before saving")
	op.rpc("clear");await delay(.5)
	if not await save_group(2): return
	var saved=await snap("saved")
	wallet().account.credit("future-income",9);wallet()._broadcast_balance()
	if not await restore_group(2,TUTORIAL): return
	await delay(1)
	var restored=await snap("restored")
	for peer in roster:
		check(restored[peer].counts==saved[peer].counts,"all balances and inventory restored")
		check(restored[peer].claims==saved[peer].claims,"personal claim receipts restored")
	check(not wallet().account.credits.has("future-income"),"abandoned future income rolled back")
	op.rpc("clear");await delay(.4)
	# Entitlement while downed and full bag; same delivery API used by world loot.
	send(guest,"die");await delay(.3)
	shared().authorize_scripted_reward("accessory_white_feather_ring")
	await delay(3)
	var dead_reward=await snap("dead_reward")
	for peer in roster:check(dead_reward[peer].counts.accessory_white_feather_ring==1,"equipment delivered including downed member")
	shared().authorize_scripted_reward("accessory_white_feather_ring");await delay(2.2)
	var duplicate=await snap("duplicate_reward")
	for peer in roster:check(duplicate[peer].counts.accessory_white_feather_ring==1,"repeated progression reward not duplicated")
	if not await restore_group(2,TUTORIAL):return
	send(guest,"fill");await delay(.4)
	shared().authorize_scripted_reward("attachment_laser_sight");await delay(2.3)
	var full=await snap("full_pending")
	check(full[guest].counts.attachment_laser_sight==0,"full bag keeps automatic attachment pending")
	op.rpc("clear");await delay(.3)
	if not await save_group(3):return
	send(guest,"room");await delay(2.4)
	var delivered=await snap("pending_delivered")
	check(delivered[guest].counts.attachment_laser_sight==1,"making space delivers owed attachment once")
	if not await restore_group(3,TUTORIAL):return
	await delay(2.3)
	var cold_pending=await snap("pending_restored")
	check(cold_pending[guest].counts.attachment_laser_sight==0,"rewind retains full bag and pending entitlement")
	send(guest,"room");await delay(2.4)
	var delivered_again=await snap("pending_after_restore")
	check(delivered_again[guest].counts.attachment_laser_sight==1,"restored pending delivered once")
	op.rpc("local_validate")

func shop_case() -> void:
	actual_scene=OWL;_fixture_entry.rpc(OWL)
	if not check(await until(quiet,70),"original owl shop scene ready"): return
	var merchant: Node
	for node in Util.World().find_children("*","",true,false):
		if wallet().manages_shop(node): merchant=node;break
	if not check(merchant!=null,"actual original merchant exists"):return
	var path := str(Util.World().get_path_to(merchant))
	wallet()._enroll_members();wallet().account.credit("fixture-money",40);wallet()._broadcast_balance()
	op.rpc("near",path);await delay(.6)
	var stock=wallet()._stock(merchant,"gauze")
	check(int(stock.remaining)==10*players,"common consumable stock scaled once")
	for peer in roster: send(peer,"buy",{"path":path,"item":"accessory_white_feather_ring"})
	if not check(await until(func():return wallet()._active.is_empty(),15),"all individual equipment purchases settle"):return
	await delay(1)
	var bought=await snap("shop_equipment")
	for peer in roster:
		check(bought[peer].counts.accessory_white_feather_ring==1 and wallet().personal_balance(peer)==35,"personal shop entitlement and personal charge")
	check(not shared()._ledger.is_unlocked("accessory_white_feather_ring"),"shopping never creates team equipment reward")
	var stock_key:String=wallet()._source("shop",path,"accessory_white_feather_ring")
	wallet().account.stocks.erase(stock_key)
	merchant.update_shop("accessory_white_feather_ring",0)
	var legacy_stock=wallet()._stock(merchant,"accessory_white_feather_ring")
	check(int(legacy_stock.base)==1 and legacy_stock.bought.size()==players,"old shared sold-out limit migrates using original offer and payer receipts")
	var guest:int=roster[1]
	send(guest,"buy",{"path":path,"item":"gauze"});await delay(1)
	check(int(stock.remaining)==10*players-1,"one shared stock consumed")
	check(wallet().personal_balance(guest)==34 and wallet().personal_balance(1)==35,"consumable purchase only buyer pays")
	op.rpc("clear");await delay(.6)
	if not await save_group(2): return
	var saved_wallet=JSON.parse_string(JSON.stringify(wallet().serialize_campaign()))
	send(guest,"buy",{"path":path,"item":"gauze"});await delay(1)
	if not await restore_group(2,OWL):return
	await delay(1)
	check(JSON.parse_string(JSON.stringify(wallet().serialize_campaign()))==saved_wallet,"stock and personal money survive complete rewind")
	op.rpc("local_validate")

func ring_shop_case() -> void:
	if case_name == "all-shops": op.rpc("shop_floor")
	wallet()._enroll_members()
	wallet().account.credit("fixture-ring-funds", 20)
	wallet()._broadcast_balance()
	for offer in [
		["res://scenes/sewer/sewer2.tscn", "res://scripts/npc/cultist_acolyte.gd", "accessory_basalt_ring", 15],
		["res://scenes/cave/cave1.tscn", "res://scripts/npc/corvid_male.gd", "accessory_dark_feather_ring", 10],
		["res://scenes/sulfur_pit/sulfur_pit3.tscn", "res://scripts/npc/cultist_acolyte.gd", "accessory_basalt_ring", 10],
	]:
		var scene: String = offer[0]
		var node_name := "RingShop_" + scene.get_file().get_basename()
		var fixture := {"scene":scene, "script":offer[1], "name":node_name}
		if case_name == "all-shops": fixture["position"] = Vector3(-8,51,-4)
		op.rpc("place_ring_merchant", fixture)
		await delay(1.0)
		var merchant = Util.World().get_node_or_null(node_name)
		if not check(merchant != null, "fixture merchant from " + scene): return
		var path := str(Util.World().get_path_to(merchant))
		var purchase := {"path": path, "item": offer[2]}
		op.rpc("near", path)
		await delay(0.7)
		if not scene.contains("sulfur_pit"):
			for peer in roster:
				send(peer, "buy_ring_hud", purchase)
				if case_name == "all-shops":
					if not check(await until(func(): return wallet().personal_balance(peer) == int(offer[3]) and wallet()._active.is_empty(), 12), "individual ring sale settled"): return
			if not check(await until(func(): return wallet()._stock(merchant, offer[2]).bought.size() == players and wallet()._active.is_empty(), 15), "four original HUD purchases settle"): return
		for peer in roster:
			check(wallet()._offer(merchant, "shop", offer[2], peer).is_empty(), "spent personal ring eligibility")
		send(roster.back(), "buy", purchase)
		await delay(0.7)
		var result := await snap("ring_" + scene)
		for peer in roster:
			check(result[peer].counts[offer[2]] == 1 and wallet().personal_balance(peer) == int(offer[3]), "one ring and exact balance per player")
		op.rpc("clear")
		await delay(0.4)

func other_shop_case() -> void:
	wallet().account.credit("fixture-merchant-coins", 30)
	wallet().account.credit("fixture-merchant-scarabs", 10, "scarab")
	wallet()._broadcast_balance()
	var offers := [
		["Butcher", "res://scenes/slaughterhouse/slaughterhouse2.scn", "weapon_deagle", 10],
		["Anima", "res://entities/npc/anima.tscn", "powder_crimson", 1],
		["Owl", "res://entities/npc/owlman.tscn", "gauze", 1],
		["Mannequin", "res://entities/npc/mannequin1.tscn", "attachment_tactical_light", 8],
		["Reception", "res://entities/npc/masked_servant.tscn", "head_hollowed_crown", 5],
	]
	for i in offers.size():
		var offer: Array = offers[i]
		var fixture := {"name":"TestShop" + str(offer[0]), "resource":offer[1], "position":Vector3(i*3-6,51,0)}
		if i == 0:
			fixture["scene"] = offer[1]
			fixture["script"] = "res://scripts/npc/butcher_friendly.gd"
			op.rpc("place_ring_merchant", fixture)
		else:
			if i == 3: fixture["dialogue"] = 2
			if i == 4: fixture["type"] = "receptionist"
			op.rpc("fixture_npc", fixture)
		await delay(0.9)
		var merchant = Util.World().get_node_or_null(fixture.name)
		if not check(merchant != null, "original seller " + str(offer[0])): return
		var path := str(Util.World().get_path_to(merchant))
		op.rpc("near", path)
		await delay(0.5)
		for item in wallet()._shop_items(merchant):
			if not check(not wallet()._offer(merchant, "shop", item, 1).is_empty(), "catalog entry " + str(offer[0]) + " " + item): return
		var before := await snap("before_" + str(offer[0]))
		var buyers: Array = roster if i == 0 else [roster[i % roster.size()]]
		var currency := "scarab" if i == 4 else "silver_coin"
		var balances := {}
		for peer in roster: balances[peer] = wallet().account.funds(wallet()._pid(peer), currency)
		for peer in buyers:
			send(peer, "buy_ring_hud", {"path":path, "item":offer[2], "price":offer[3], "event":"event_shop_receptionist" if i == 4 else "_event_shop"})
			if not check(await until(func():return wallet().account.funds(wallet()._pid(peer), currency) == balances[peer]-offer[3] and wallet()._active.is_empty(), 12), "settled purchase " + str(offer[0])): return
		var after := await snap("after_" + str(offer[0]))
		for peer in roster:
			var gained := 1 if peer in buyers else 0
			check(after[peer].counts[offer[2]] == before[peer].counts[offer[2]]+gained, "exact delivery " + str(offer[0]))
			check(wallet().account.funds(wallet()._pid(peer), currency) == balances[peer]-gained*offer[3], "exact personal cost " + str(offer[0]))
			if i == 0: check(wallet()._offer(merchant, "shop", offer[2], peer).is_empty(), "pistol cannot be purchased twice")
		op.rpc("clear")
		await delay(0.3)

func fault_case() -> void:
	var node=claims()
	var old := {}
	for property in node.get_property_list():
		if int(property.usage)&PROPERTY_USAGE_SCRIPT_VARIABLE: old[property.name]=node.get(property.name)
	node.set_script(preload("res://scripts/coop/economy_fault_claims.gd"))
	for key in old: node.set(key,old[key])
	op.rpc("dismiss")
	var path := "pills"
	var guest:int=roster[1]
	op.rpc("near",path);await delay(.6)
	op.rpc("clear");await delay(.2)
	if not await save_group(2):return
	var before=await snap("before_fault")
	node.drop_delivery=true
	send(guest,"pickup",path)
	await delay(1)
	check(not claims().pending.is_empty(),"host retains uncertain in-flight delivery")
	if not await save_group(3,true):return
	check(await until(func():return claims().requires_checkpoint(),14),"lost ACK requires checkpoint; no free retry")
	node.drop_delivery=false
	if not await restore_group(2,TUTORIAL):return
	var after=await snap("fault_recovered")
	for peer in roster:check(after[peer].counts==before[peer].counts and after[peer].claims==before[peer].claims,"unknown delivery rolls back whole inventory and receipt")
	if not check(await until(quiet,15),"restored reward generation fully accepted before new pickup"):return
	op.rpc("near",path);await delay(.5);send(guest,"pickup",path)
	check(await until(func():return not claims().is_busy() and not claims().sources.is_empty(),8),"retry succeeds after coherent restore")

func legacy_case() -> void:
	wallet()._enroll_members();wallet().account.credit("legacy-origin",17);wallet()._broadcast_balance();await delay(.3)
	if not await save_group(2):return
	var store=preload("res://scripts/coop/checkpoint_store.gd")
	var body:Dictionary=store.read(saves().mp_path(2))
	body.team_wallet={"version":1,"balance":17,"sequence":1,"credits":{"legacy-origin":17},"receipts":{},"levels":{},"campaign_id":body.reward_ledger.campaign_id}
	body.reward_ledger.erase("economy")
	for pid in body.players: body.players[pid].receipts.erase("economy")
	check(store.write(saves().mp_path(2),body),"declared legacy-version fixture written with valid checksum and previous backup")
	if not await restore_group(2,TUTORIAL):return
	await delay(.5)
	var first=await snap("legacy_migrated")
	for peer in roster:check(first[peer].counts.silver_coin==17,"legacy remainder copied by real group-load path")
	check(not wallet().account.credit("legacy-origin",17),"legacy income ledger retained")
	wallet()._gift(1,wallet()._epoch,"after-migration",roster[1],4);await delay(.4)
	if not await save_group(3):return
	if not await restore_group(3,TUTORIAL):return
	await delay(.5)
	check(wallet().personal_balance(1)==13 and wallet().personal_balance(roster[1])==21,"new-format reload does not repeat migration")
	check(not store.read_one(saves().mp_path(2)+".bak").is_empty(),"previous checkpoint backup retained")

func personal_case() -> void:
	var Policy=preload("res://scripts/coop/item_policy.gd")
	for item in ["epinephrine","solution_medical","syringe","throwable_glass_shards"]:
		check(Policy.supplies(item) and not Policy.equipment(item),"actual resource type prevents false gear grant "+item)
	op.rpc("dismiss")
	actual_scene=SEWER;_fixture_entry.rpc(SEWER)
	if not check(await until(quiet,75),"authored alchemy area ready"):return
	var altar:Node
	for node in Util.World().find_children("*","",true,false):
		if node.get_script()!=null and node.get_script().resource_path=="res://scripts/mp/world/prop_alchemy_altar_mp.gd":altar=node;break
	if not check(altar!=null,"actual original alchemy table exists"):return
	var path:=str(Util.World().get_path_to(altar))
	var source:String=claims().key(altar)+"|alchemy"
	var guest:int=roster[1]
	op.rpc("near",path);await delay(.4)
	send(guest,"add","alchemy_ingredient_mercury");send(guest,"add","alchemy_ingredient_sulfur");await delay(.3)
	send(guest,"alchemy",{"path":path});await delay(.5)
	send(guest,"alchemy",{"path":path});await delay(.5)
	var installed=await snap("personal_installed")
	check(installed[guest].claims.personal.get(source,[])==[true,false,true,false,true],"guest installs own catalysts")
	check(not installed[1].claims.personal.has(source) or installed[1].claims.personal[source]==[false,false,true,false,false],"host has no free teammate catalysts")
	send(guest,"mix",path);await delay(1.5)
	var brewed=await snap("personal_brewed")
	check(brewed[guest].counts.elixir_green==1 and brewed[1].counts.elixir_green==0,"original recipe gives product only crafter")
	op.rpc("clear");await delay(.5)
	if not await save_group(2):return
	if not await restore_group(2,SEWER):return
	await delay(.6)
	var readback=await snap("alchemy_restored")
	for peer in roster:check(readback[peer].claims==brewed[peer].claims,"personal installations restore independently")
	# Declared original entity fixture: same real script, named provenance.
	op.rpc("fixture_npc",{"resource":"res://entities/dark_orb.tscn","name":"EconomyOrbFixture"});await delay(.5)
	op.rpc("near","EconomyOrbFixture");await delay(.3)
	send(guest,"orb",{"path":"EconomyOrbFixture","choice":"damage"});await delay(.6)
	var first_orb=await snap("guest_orb_only")
	check(first_orb[1].counts.sin==0 and first_orb[guest].counts.sin==1,"orb burden inventory remains personal")
	send(1,"orb",{"path":"EconomyOrbFixture","choice":"health"});await delay(.6)
	var orbs=await snap("personal_orbs")
	check(orbs[1].orbs==[1,0,0] and orbs[guest].orbs==[0,1,0],"same orb accepts independent first choices")
	send(guest,"orb",{"path":"EconomyOrbFixture","choice":"stamina"});await delay(.4)
	var repeated=await snap("orb_repeat")
	check(repeated[guest].orbs==orbs[guest].orbs,"same source cannot grant another orb choice")
	send(guest,"recipe");await delay(2)
	var learned=await snap("recipe_shared")
	for peer in roster:check(learned[peer].recipe,"recipe knowledge shared")
	check(session().get_node("TutorialPresenter").catalog.has("recipe:recipe_medicine1"),"remote recipe introduction queued with individual continue")
	op.rpc("fixture_npc",{"resource":"res://entities/npc/masked_servant.tscn","name":"EconomyReceptionFixture","type":"receptionist"});await delay(.6)
	wallet()._enroll_members();wallet().account.credit("scarab-fixture",8,"scarab");wallet()._broadcast_balance()
	op.rpc("near","EconomyReceptionFixture");await delay(.5)
	for peer in roster:send(peer,"buy",{"path":"EconomyReceptionFixture","item":"head_hollowed_crown"});await delay(.8)
	var crowns=await snap("scarab_shop")
	for peer in roster:check(crowns[peer].counts.head_hollowed_crown==1 and crowns[peer].counts.scarab==3,"scarab shop personal equipment and personal cost")
	op.rpc("clear");await delay(.7)
	send(guest,"talk","EconomyReceptionFixture");await delay(1.5)
	var dialogue=await snap("npc_live_chat")
	for peer in roster:
		var npc_lines=dialogue[peer].chat.filter(func(row):return str(row.name).ends_with(" · NPC"))
		check(not npc_lines.is_empty(),"NPC named dialogue mirrored to all chat panels")
	op.rpc("dismiss");op.rpc("clear");await delay(.7)
	op.rpc("local_validate")

func loot_case() -> void:
	op.rpc("dismiss")
	op.rpc("fixture_npc",{"resource":"res://entities/props_dynamic/electronics/vending_machine.tscn","name":"EconomyVendingFixture"});await delay(.7)
	op.rpc("near","EconomyVendingFixture");await delay(.4)
	var machine=Util.World().get_node("EconomyVendingFixture")
	for round in 2:
		var source:String=claims().key(machine)+"|vending:"+str(machine._num_items)
		for peer in roster:
			send(peer,"vending","EconomyVendingFixture")
			if not check(await until(func():return claims().sources.has(source) and claims().sources[source].claimed.has(saves().player_id_for_peer(peer)) and not claims().is_busy(),8),"original vending round personal claim"):return
		check(machine._num_items==1-round,"vending stock decrements once after whole party")
	check(claims().sources.size()==2,"two original vending rolls persist exactly once")
	op.rpc("fixture_npc",{"resource":"res://entities/npc/brute.tscn","name":"EconomyCorpseFixture"});await delay(.7)
	var corpse=Util.World().get_node("EconomyCorpseFixture")
	send(1,"loot_prepare","EconomyCorpseFixture");await delay(1.5)
	op.rpc("near","EconomyCorpseFixture");await delay(.4)
	if not check(corpse._health<=0 and corpse._loot_hitbox!=null,"declared original corpse fixture ready"):return
	for round in 3:
		var source:String=claims().key(corpse)+"|corpse:"+str(corpse._looted_times_remaining)
		for peer in roster:
			send(peer,"claim",{"path":"EconomyCorpseFixture","kind":"corpse","choice":corpse._loot_hitbox.npc_name})
			if not check(await until(func():return claims().sources.has(source) and claims().sources[source].claimed.has(saves().player_id_for_peer(peer)) and not claims().is_busy(),8),"original corpse round personal claim"):return
		await delay(.3)
		check(corpse._looted_times_remaining==2-round,"original corpse retains all authored loot rounds")
	check(claims().valid(claims().serialize_campaign(),true),"vending and corpse source records validate")
	op.rpc("clear");await delay(.6)
	if not await save_group(2):return
	var state=JSON.parse_string(JSON.stringify(claims().serialize_campaign()))
	if not await restore_group(2,TUTORIAL):return
	check(JSON.parse_string(JSON.stringify(claims().serialize_campaign()))==state,"random rolls and all source receipts survive complete restore")
	op.rpc("local_validate")

func same_json(a: Variant,b: Variant) -> bool:
	return JSON.parse_string(JSON.stringify(a))==JSON.parse_string(JSON.stringify(b))

func cold_case() -> void:
	var body:Dictionary=saves()._read_body(3)
	if not check(not body.is_empty(),"cold process recognizes exact prior full checkpoint"):return
	actual_scene=body.scene
	if not check(saves().load_slot(3),"cold group load accepted"):return
	if not check(await until(quiet,85),"cold group release completes"):return
	var fresh=await snap("cold_restored")
	var compare=preload("res://scripts/coop/sewer_slot3_case.gd").new()
	for peer in roster:
		var pid:String=saves().player_id_for_peer(peer)
		var expected:Dictionary=body.players[pid]
		var live:Dictionary=fresh[peer].part
		check(same_json(compare.item_rows(live.files),compare.item_rows(expected.files)),"cold complete inventory and storage exact")
		check(same_json(live.receipts,expected.receipts),"cold complete personal reward and economy receipts exact")
		check(same_json(live.wallet_receipts,expected.wallet_receipts),"cold personal transaction receipts exact")
		check(same_json(live.narrative,expected.narrative),"cold reading history exact")
		check(fresh[peer].counts.silver_coin==int(body.team_wallet.balances[pid]),"cold individual purse exact")
	check(same_json(wallet().serialize_campaign(),body.team_wallet),"cold host currency shop and transfer ledgers exact")
	check(same_json(claims().serialize_campaign(),body.reward_ledger.economy),"cold full world source ledger exact")
	compare.free()

func sources_case() -> void:
	op.rpc("dismiss")
	var guest:int=roster[1]
	op.rpc("fixture_event");await delay(.8)
	var before=await snap("script_before")
	send(guest,"grant_event","EconomyEventFixture");await delay(2.5)
	var reward=await snap("script_received")
	for peer in roster:check(reward[peer].counts.ammo_9mm==before[peer].counts.ammo_9mm+7,"guest original EventItem grants original quantity to each")
	send(guest,"grant_event","EconomyEventFixture");await delay(1.5)
	var duplicate=await snap("script_duplicate")
	for peer in roster:check(duplicate[peer].counts.ammo_9mm==reward[peer].counts.ammo_9mm,"script reward receipt prevents repeat grant")
	send(1,"add","weapon_knife");await delay(.3)
	send(1,"fixture_drop");await delay(1)
	var drop:Node
	for node in Util.World().find_children("NetDrop_*","PickUp",true,false):
		if node.item_data.unique_name=="weapon_knife":drop=node;break
	if not check(drop!=null,"declared player-transfer source exists"):return
	var path:=str(Util.World().get_path_to(drop))
	op.rpc("near",path);await delay(.3)
	send(1,"pickup",path);await delay(.4)
	check(is_instance_valid(drop) and not drop.is_queued_for_deletion(),"owned weapon cannot destroy another player's dropped copy")
	send(guest,"pickup",path);await delay(.8)
	var received=await snap("transfer_received")
	check(received[1].counts.weapon_knife==1 and received[guest].counts.weapon_knife==1,"transferred weapon gives exactly one recipient copy")
	check(not shared()._ledger.is_unlocked("weapon_knife"),"player drop never creates a world equipment entitlement")
	op.rpc("fixture_npc",{"resource":"res://entities/npc/brute.tscn","name":"EconomyEquipmentCorpse"});await delay(.7)
	send(1,"loot_prepare","EconomyEquipmentCorpse");await delay(1.2)
	send(1,"fixture_roll","EconomyEquipmentCorpse");await delay(.3)
	var corpse=Util.World().get_node("EconomyEquipmentCorpse")
	op.rpc("near","EconomyEquipmentCorpse");await delay(.4)
	var source:String=claims().key(corpse)+"|corpse:"+str(corpse._looted_times_remaining)
	send(guest,"claim",{"path":"EconomyEquipmentCorpse","kind":"corpse","choice":corpse._loot_hitbox.npc_name});await delay(2.5)
	var equipment=await snap("corpse_equipment")
	for peer in roster:check(equipment[peer].counts.accessory_amber_amulet==1,"equipment corpse grants exactly one copy to each member")
	check(claims().sources[source].claimed.size()==players,"equipment source is settled for all; no second ordinary claim")
	op.rpc("local_validate")
