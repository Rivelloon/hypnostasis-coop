extends "res://scripts/coop/economy_case.gd"
## PRIVATE: actual source, corpse-transfer and quest endpoints. Declared scene,
## inventory, death countdown and revival fixtures, not a natural playthrough.
var altar_reply:Array=[]

func _ready() -> void:
	if not Array(OS.get_cmdline_user_args()).any(func(arg):return str(arg).begins_with("--party-loot-case=")):
		set_process(false);return
	super()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--party-loot-case="): case_name=arg.get_slice("=",1)
		elif arg.begins_with("--party-loot-players="): players=int(arg.get_slice("=",1))
	if case_name.is_empty(): return
	set_process(true)
	sample_items.append("elixir_red")
	sample_items.append("weapon_g17")
	print("PARTY_LOOT_SCOPE original endpoints, declared map/item/death countdown/revival fixtures; no cross-PC claim")

func gifts() -> Node: return session().get_node("ItemGifts")
func life() -> Node: return session().get_node("PartyLife")

@rpc("authority","call_local","reliable")
func near_target() -> void:
	if npc()!=null: check(floor_near(npc()),"original floor near quest NPC")

@rpc("authority","call_local","reliable")
func act(action: String,data: Variant=null) -> void:
	var p=Util.Player()
	match action:
		"equipped_weapon_fixture":
			p.give_item("weapon_g17")
			for item in p.inventory_data.item_datas.values():
				if item.unique_name=="weapon_g17":
					item.clip_size=7;item.attachments.assign(["attachment_laser_sight","",""])
					p.equip_weapon(1,item,false)
		"altar_fixture":
			var circle=load("res://entities/transformation_circle.tscn").instantiate()
			circle.set_script(preload("res://scripts/mp/world/transformation_circle_mp.gd"))
			circle.name="PartyLootAltarFixture";Util.World().add_child(circle);circle.global_position=data
		"draw_altar":
			p.give_item("powder_crimson")
			Util.World().get_node("PartyLootAltarFixture").draw_symbol(TransformationCircle.Symbol.VERDIGRIS)
		"altar_save":
			clear_dialogue()
			if p.hud.save_screen.visible:p.hud.save_screen._on_button_pressed()
			saves().save(int(data),func(h,e):
				if multiplayer.is_server():altar_reply=[h,e]
				else: altar_result.rpc_id(1,[h,e])
			,"PartyLootAltarFixture")
		"near_peer":
			var target=life().player_for(int(data))
			if target!=null: p.global_position=target.global_position+Vector3(.65,0,.65);p.velocity=Vector3.ZERO
		"away": p.global_position+=Vector3(20,0,0);p.velocity=Vector3.ZERO
		"search":
			dismiss_lessons=false
			var remote=session().get_remote_players().get(int(data))
			if remote!=null: remote._revive_body.interact()
		"corpse_menu_choice":
			var hud = p.hud
			var choice := int(data)
			for i in range(choice): hud.next_choice(true)
			hud.confirm_choice()
		"corpse_escape":
			var key := InputEventKey.new()
			key.keycode = KEY_ESCAPE
			key.physical_keycode = KEY_ESCAPE
			key.pressed = true
			Input.parse_input_event(key)
			Input.flush_buffered_events()
			# Keep the physical key down through the player's polling tick.
			await delay(.10)
			var release := key.duplicate() as InputEventKey
			release.pressed = false
			Input.parse_input_event(release)
			Input.flush_buffered_events()
		"take": gifts().corpse_take(int(data.owner),str(data.uuid),str(data.hash))
		"gift":
			for uuid in p.inventory_data.item_datas:
				var item=p.inventory_data.item_datas[uuid]
				if item.unique_name==data.item: gifts().give(item,p.inventory_data,uuid,int(data.to));break
		"revive_fixture": session()._revive_local(p);p.set_health(50);clear_dialogue()
		"orb_saved": claims().request_saved_orb(data.source,data.choice)
		"orb_menu":
			dismiss_lessons=false
			claims().show_pending_orb()
		"select_orb":
			clear_dialogue()
			claims()._orb_events[int(data)].activate()
		"task":
			clear_dialogue();npc().emit("give_elixir")
		"clear":
			gifts()._corpse_opened=false;clear_dialogue();dismiss_lessons=true

func tell(peer: int,action: String,data: Variant=null) -> void:
	if peer==1: act(action,data)
	else: act.rpc_id(peer,action,data)

@rpc("any_peer","call_remote","reliable")
func altar_result(reply: Array) -> void:
	if multiplayer.is_server() and multiplayer.get_remote_sender_id() in roster: altar_reply=reply

func save_at_altar(actor: int,slot: int) -> bool:
	var p=life().player_for(actor)
	act.rpc("altar_fixture",p.global_position)
	await delay(.5)
	tell(actor,"draw_altar");await delay(2.5)
	act.rpc("clear");await delay(.6)
	altar_reply.clear();tell(actor,"altar_save",slot)
	if not check(await until(func():return not altar_reply.is_empty(),30),"real altar save callback"):return false
	if not check(str(altar_reply[1])=="","Verdigris party save commits and revives: "+str(altar_reply)):return false
	# Successful altar saving initiates its own whole-party reload before its
	# callback. Wait for that real revival barrier instead of requesting two loads.
	await delay(.3)
	return check(await until(func():return quiet() and not life().any_dead(),60),"altar automatic reload and revival barrier complete")

@rpc("authority","call_local","reliable")
func probe(id: int,label: String) -> void:
	var p=Util.Player(); var items:Array=[];var marks:Array=[];var counts:Dictionary={}
	for uuid in p.inventory_data.item_datas:
		var item=p.inventory_data.item_datas[uuid]
		items.append({"uuid":str(uuid),"item":item.unique_name,"count":int(item.quantity),"hash":gifts()._hash(gifts().pack(item)),"packed":gifts().pack(item)})
	for item in sample_items: counts[item]=p.get_item_count(item)
	for n in Util.World().find_children("CoopClaimedLabel","",true,false): marks.append(str(n.get_parent().get_path()))
	var row:Dictionary={"pid":saves().player_id,"items":items,"counts":counts,"dead":p._dead,"final":life().is_dead(multiplayer.get_unique_id()),"claims":claims().serialize_player(),"orbs":[p._orb_health_upgrades,p._orb_damage_upgrades,p._orb_stamina_upgrades],"offers":claims()._pending_orbs.duplicate(),"marks":marks,"search_rows":gifts()._corpse_rows.duplicate(true),"search_open":gifts()._corpse_opened,"reading":p.is_reading_messages(),"gift_busy":gifts().is_busy(),"recovery":gifts().requires_checkpoint()}
	row.weapon_slots=[]
	row.corpse_labels = []
	if p.hud.message_container.visible:
		for i in range(p.hud.message_choices_containers.size()):
			if p.hud.message_choices_containers[i].visible:
				row.corpse_labels.append(p.hud.message_choices_text[i].text)
	row.paused = get_tree().paused or p.hud.esc_menu.visible
	for item in p.weapon_slots_item_data: row.weapon_slots.append(item.unique_name if item!=null else "")
	if npc()!=null and npc().has_method("coop_state"): row.npc=npc().coop_state()
	print("PARTY_LOOT_SAMPLE ",label," ",JSON.stringify(row))
	if multiplayer.is_server(): reports[1]=row
	else: report.rpc_id(1,id,row)

func capture(label: String) -> Dictionary:
	sample_id+=1;reports.clear();probe.rpc(sample_id,label)
	check(await until(func():return reports.size()==players,8),"all endpoints "+label)
	return reports.duplicate(true)

func run() -> void:
	roster=[1];roster.append_array(multiplayer.get_peers())
	if not check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL),"start original campaign"):finish(false);return
	if not check(await until(quiet,85),"initial checkpoint ready"):finish(false);return
	op.rpc("dismiss")
	if case_name=="rounds": await round_case()
	elif case_name=="orb": await orb_case()
	elif case_name in ["corpse","corpse_host"]: await corpse_case()
	elif case_name == "corpse_cancel": await corpse_cancel_case()
	else: check(false,"known followup case")
	finish(not failed)

func round_case() -> void:
	var guest:int=roster[1]
	var pickup:Node
	for n in Util.World().find_children("*","PickUp",true,false):
		if n.item_data.unique_name=="painkiller": pickup=n;break
	if not check(pickup!=null,"authored tutorial pickup exists"):return
	var path:String=str(Util.World().get_path_to(pickup))
	op.rpc("near",path);await delay(.5);send(guest,"pickup",path);await delay(1.2)
	var visible=await capture("claimed_marker")
	check(visible[guest].marks.size()==1 and visible[1].marks.is_empty(),"only collector has claimed label")
	op.rpc("fixture_npc",{"resource":"res://entities/props_dynamic/electronics/vending_machine.tscn","name":"EconomyVendingFixture"});await delay(.5)
	op.rpc("near","EconomyVendingFixture");await delay(.5)
	var machine=Util.World().get_node("EconomyVendingFixture")
	for peer in [guest,1]:
		for number in [2,1]:
			var source:String=claims().key(machine)+"|vending:"+str(number)
			send(peer,"vending","EconomyVendingFixture")
			if not check(await until(func():return claims().sources.has(source) and claims().sources[source].claimed.has(saves().player_id_for_peer(peer)) and not claims().is_busy(),8),"member independently advances vending round "+str(number)):return
		if peer==guest: check(machine._num_items==2,"other member still has both rounds")
	check(machine._num_items==0,"all vending shares exhausted")
	op.rpc("fixture_npc",{"resource":"res://entities/npc/brute.tscn","name":"EconomyCorpseFixture"});await delay(.5)
	send(1,"loot_prepare","EconomyCorpseFixture");await delay(1.5)
	op.rpc("near","EconomyCorpseFixture");await delay(.5)
	var corpse=Util.World().get_node("EconomyCorpseFixture")
	for peer in [guest,1]:
		for number in [3,2,1]:
			var source:String=claims().key(corpse)+"|corpse:"+str(number)
			send(peer,"claim",{"path":"EconomyCorpseFixture","kind":"corpse","choice":corpse._loot_hitbox.npc_name})
			if not check(await until(func():return claims().sources.has(source) and claims().sources[source].claimed.has(saves().player_id_for_peer(peer)) and not claims().is_busy(),8),"member independently advances original corpse round "+str(number)):return
		if peer==guest: check(corpse._looted_times_remaining==3,"host has all original corpse rounds remaining")
	check(corpse._looted_times_remaining==0,"all corpse shares exhausted")
	act.rpc("clear");await delay(1.5)
	if not await save_group(2):return
	var before=JSON.parse_string(JSON.stringify(claims().serialize_campaign()))
	if not await restore_group(2,TUTORIAL):return
	await delay(1.3)
	check(same_json(before,claims().serialize_campaign()),"individual rounds and fixed random results saved")
	var loaded=await capture("markers_restored")
	check(loaded[guest].marks.size()==1 and loaded[1].marks.is_empty(),"personal claimed mark restored")

func make_dead(peer: int) -> bool:
	send(peer,"die")
	if not await until(func():return life().states.has(life().pid(peer)),5):return check(false,"downed state registered")
	# Explicit fixture compresses the real 60-second countdown, no quest flags.
	life().states[life().pid(peer)].left=0.0
	return check(await until(func():return life().is_dead(peer),5),"original bleedout becomes final death")

func orb_case() -> void:
	var guest:int=roster[1]
	op.rpc("fixture_npc",{"resource":"res://entities/dark_orb.tscn","name":"EconomyOrbFixture"});await delay(.5)
	op.rpc("near","EconomyOrbFixture");await delay(.5)
	if not await make_dead(guest):return
	var source:String=claims().key(Util.World().get_node("EconomyOrbFixture"))
	send(1,"orb",{"path":"EconomyOrbFixture","choice":"health"});await delay(2)
	act.rpc("clear");await delay(.5)
	var dead=await capture("dead_orb_retained")
	check(source in dead[guest].offers and dead[guest].orbs==[0,0,0],"dead member retains choice without automatic upgrade")
	if not await save_at_altar(1,2):return
	if not await restore_group(2,TUTORIAL):return
	await delay(1.5)
	var before_warp=await capture("orb_after_altar_reload")
	check(before_warp[1].orbs==[1,0,0],"original host upgrade survives real altar save and full reload")
	# This existing placement helper deliberately skips original scene saving;
	# it is not a natural transition or proof of cross-map personal stat carry.
	actual_scene=SEWER;_fixture_entry.rpc(SEWER)
	if not check(await until(quiet,75),"different original map loaded"):return
	await delay(1.2)
	tell(guest,"orb_menu");await delay(.5)
	var menu=await capture("pending_choice_ui")
	check(menu[guest].reading and source in menu[guest].offers,"pending orb opens original choice UI on another map")
	tell(guest,"select_orb",1);await delay(1.2);act.rpc("clear")
	var chosen=await capture("orb_chosen")
	check(chosen[guest].orbs==[0,1,0] and chosen[guest].counts.sin==1,"original personal choice and burden applied once")
	check(chosen[1].orbs==menu[1].orbs,"guest pending choice leaves host stats unchanged")
	tell(guest,"orb_saved",{"source":source,"choice":"health"});await delay(.5)
	if not await save_group(3):return
	if not await restore_group(3,SEWER):return
	var restored=await capture("orb_restored")
	check(restored[guest].orbs==[0,1,0] and restored[guest].offers.is_empty(),"claimed pending orb cannot replay after load")

func corpse_cancel_case() -> void:
	# First a host searches a guest, then a surviving guest searches the host.
	for peers in [[1,roster[1]],[roster[2],1]]:
		var actor: int = peers[0]
		var owner: int = peers[1]
		for item in ["powder_white","powder_crimson","powder_green","powder_black","gauze","painkiller"]:
			send(owner,"add",item)
		await delay(.5)
		if not await make_dead(owner): return
		tell(actor,"near_peer",owner)
		await delay(.7)
		var before = await capture("before_search")
		tell(actor,"search",owner)
		await delay(1)
		var first = await capture("first_page")
		if not check(first[actor].search_rows.size() >= 5 and first[actor].corpse_labels.size() == 4, "full corpse opens a bounded original HUD page"): return
		if not check(first[actor].corpse_labels[0] in ["取消","Cancel"], "default action is cancel"): return
		tell(actor,"corpse_menu_choice",3)
		await delay(.7)
		var middle = await capture("middle_page")
		if not check(middle[actor].corpse_labels.size() == 5 and middle[actor].corpse_labels[0] in ["取消","Cancel"], "middle page fits both directions and cancel"): return
		tell(actor,"corpse_escape")
		await delay(.5)
		var left = await capture("escape_closed")
		if not check(not left[actor].search_open and not left[actor].reading and not left[actor].paused, "physical Escape releases the player without opening pause"): return
		tell(actor,"search",owner)
		await delay(.8)
		var reopened = await capture("can_search_again")
		if not check(reopened[actor].corpse_labels == first[actor].corpse_labels and same_json(reopened[actor].search_rows,first[actor].search_rows), "reopened first page contains the original corpse items"): return
		tell(actor,"corpse_menu_choice",0)
		await delay(.5)
		var closed = await capture("confirmed_cancel")
		if not check(not closed[actor].search_open and not closed[actor].reading and not closed[actor].paused, "HUD cancel releases the player"): return
		for peer in roster:
			if not check(not closed[peer].gift_busy and same_json(closed[peer].items,before[peer].items) and closed[peer].weapon_slots == before[peer].weapon_slots, "two cancels leave every bag and weapon slot intact"): return
		tell(actor,"search",owner)
		await delay(.8)
		var first_item: Dictionary = reopened[actor].search_rows[0]
		tell(actor,"corpse_menu_choice",1)
		await delay(1.3)
		if not check(await until(func(): return not gifts().is_busy(),12), "explicit item transfer settles"): return
		var picked = await capture("explicit_hud_take")
		for peer in roster:
			var delta := int(first_item.count) if peer == actor else (-int(first_item.count) if peer == owner else 0)
			if not check(_item_quantity(picked[peer].items,first_item.item) == _item_quantity(before[peer].items,first_item.item) + delta, "only confirmed HUD item moves from owner to searcher"): return

func _item_quantity(items: Array, item_name: String) -> int:
	var count := 0
	for row in items:
		if row.item == item_name: count += int(row.count)
	return count

func corpse_case() -> void:
	actual_scene=SEWER;_fixture_entry.rpc(SEWER)
	if not check(await until(quiet,75),"actual quest area ready"):return
	if not check(await until(func():return npc()!=null and npc()._coop_service._ready_peers.size()==players,20),"original acolyte transaction ready"):return
	near_target.rpc();await delay(.6);npc().emit("talk");await delay(.5)
	clear_dialogue();npc().emit("fade_and_teleport")
	if not check(await until(func():return npc()._is_at_permanent_location() and not npc().is_busy(),20),"original NPC relocates"):return
	act.rpc("clear");near_target.rpc();await delay(.7)
	var owner:int=1 if case_name=="corpse_host" else roster[1]
	var actor:int=roster[1] if owner==1 else 1
	send(owner,"add","elixir_red");tell(owner,"equipped_weapon_fixture");await delay(.4)
	if not await make_dead(owner):return
	tell(actor,"near_peer",owner);await delay(.7)
	tell(actor,"search",owner);await delay(.7)
	var opened=await capture("corpse_search_ui")
	check(opened[actor].search_open and opened[actor].reading,"real dead-team interaction opens inventory choices")
	var selected:Dictionary={}
	var weapon_row:Dictionary={}
	for row in opened[actor].search_rows:
		if row.item=="elixir_red": selected=row
		if row.item=="weapon_g17": weapon_row=row
	if not check(not selected.is_empty(),"actual quest item listed on corpse"):return
	if not check(not weapon_row.is_empty(),"equipped gun is searchable without cloning equipment"):return
	act.rpc("clear");send(actor,"fill");await delay(.6)
	var take:Dictionary={"owner":owner,"uuid":selected.uuid,"hash":selected.hash}
	tell(actor,"take",take);await delay(2)
	var full=await capture("corpse_full_refund")
	check(full[owner].counts.elixir_red==1 and full[actor].counts.elixir_red==0,"full bag leaves single quest item with dead owner")
	var weapon_take:Dictionary={"owner":owner,"uuid":weapon_row.uuid,"hash":weapon_row.hash}
	tell(actor,"take",weapon_take);await delay(2)
	var weapon_refund=await capture("corpse_weapon_refund")
	check(weapon_refund[owner].counts.weapon_g17==1 and weapon_refund[owner].weapon_slots[0]=="weapon_g17","failed gun handoff restores original equipped slot")
	send(actor,"room");await delay(.6)
	tell(actor,"away");await delay(.4);tell(actor,"take",take);await delay(.4)
	var distant=await capture("corpse_range_rejected")
	check(distant[owner].counts.elixir_red==1,"distant corpse request cannot take inventory")
	tell(actor,"near_peer",owner)
	if players>2: tell(roster[2],"near_peer",owner)
	await delay(.6)
	tell(actor,"take",take)
	if players>2:
		var competitor:int=roster[2]
		tell(competitor,"take",take)
	await delay(.4)
	if not check(await until(func():return not gifts().is_busy(),12),"corpse transfer finishes"):return
	await delay(1.0)
	var taken=await capture("corpse_taken_once")
	var total:=0;var holder:=0
	for peer in roster:
		total+=int(taken[peer].counts.elixir_red)
		if taken[peer].counts.elixir_red==1: holder=peer
	if not check(total==1 and holder!=owner and holder!=0,"competing searches move exactly one object"):return
	tell(actor,"take",take);await delay(.4)
	# Refund insertion may assign a new inventory UUID; reopen the actual view.
	tell(actor,"search",owner);await delay(.5)
	var refreshed=await capture("corpse_weapon_refresh")
	for row in refreshed[actor].search_rows:
		if row.item=="weapon_g17":weapon_take={"owner":owner,"uuid":row.uuid,"hash":row.hash}
	act.rpc("clear");tell(actor,"take",weapon_take);await delay(2)
	var gun=await capture("corpse_weapon_taken")
	check(gun[owner].counts.weapon_g17==0 and gun[owner].weapon_slots[0]=="" and gun[actor].counts.weapon_g17==1,"gun moves and dead player's weapon slot is cleared")
	for item in gun[actor].items:
		if item.item=="weapon_g17":check(item.packed.props.clip_size==7 and item.packed.props.attachments[0]=="attachment_laser_sight","loaded ammo and attachment survive exact transfer")
	for peer in roster:
		if peer!=actor:check(gun[peer].counts.weapon_g17==0,"corpse gun does not unlock copies for teammates")
	act.rpc("clear");await delay(.7)
	if not await save_at_altar(actor,2):return
	if not await restore_group(2,SEWER):return
	await delay(1)
	var restored=await capture("corpse_transfer_restored")
	check(restored[owner].counts.elixir_red==0 and restored[holder].counts.elixir_red==1,"whole checkpoint preserves changed ownership")
	var revived=await capture("corpse_revived")
	check(not revived[owner].dead and revived[owner].counts.elixir_red==0,"revival does not recreate transferred item")
	check(revived[owner].counts.weapon_g17==0 and revived[owner].weapon_slots[0]=="" and revived[actor].counts.weapon_g17==1,"revival and reload do not restore ghost equipped weapon")
	check(not gifts()._corpse_pair(actor,owner),"living player cannot be searched as corpse")
	# Two further handoffs, then a different person submits the original task.
	var next:int=owner
	tell(holder,"gift",{"item":"elixir_red","to":next});await delay(2)
	tell(next,"gift",{"item":"elixir_red","to":actor});await delay(2)
	near_target.rpc();act.rpc("clear");await delay(.7)
	tell(actor,"task")
	if not check(await until(func():return npc()._has_consumed_red_elixir and not npc()._coop_service.is_busy(),25),"original NPC accepts quest item after corpse search and handoffs"):return
	act.rpc("clear");await delay(.5)
	var submitted=await capture("task_submitted")
	for peer in roster:
		check(submitted[peer].counts.elixir_red==0 and submitted[peer].npc._has_consumed_red_elixir,"one consumed item and team NPC completion")
	if not await save_group(3):return
	if not await restore_group(3,SEWER):return
	var final=await capture("task_restored")
	for peer in roster:check(final[peer].counts.elixir_red==0 and final[peer].npc._has_consumed_red_elixir,"NPC completion survives reload without resurrected item")
