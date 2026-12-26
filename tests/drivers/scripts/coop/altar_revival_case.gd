extends "res://scripts/coop/party_recovery_closure.gd"
## PRIVATE: real map/circle/UI/save/load; declared item, position and death stimuli.
var circle_path := ""
var metrics: Dictionary = {}

func _ready() -> void:
	process_mode=Node.PROCESS_MODE_ALWAYS
	started=Time.get_ticks_msec()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--altar-case="): case_name=arg.get_slice("=",1)
		elif arg.begins_with("--altar-players="): players=int(arg.get_slice("=",1))
	if case_name.is_empty(): set_process(false);return
	TranslationServer.set_locale("zh_CN")
	print("ALTAR_SCOPE original tutorial then declared dark-room; original circle draw/save UI and door callbacks; inventory/death/position stimuli; timeout case waits real 60s, other cases accelerate private down clock; no natural playthrough or visual/Steam claim")

func _process(delta: float) -> void:
	super(delta)
	if auto_vote and session()!=null and session().is_online() and Util.Player()!=null and not Util.Player()._dead:
		var travel=session().get_node("TravelCoordinator")
		if travel._phase=="voting" and not travel._local_voted: travel.vote(true)

func floor_near(source: Node3D) -> bool:
	# Door origins can lie inside their opaque frame. This fixture exercises
	# the semantic callback, not aiming: require floor + a clear real capsule,
	# without mistaking the door's own geometry for an inaccessible NPC.
	var p = Util.Player()
	var collider = p.get_node("CollisionShape3D") as CollisionShape3D
	var space = p.get_world_3d().direct_space_state
	var local_shape = p.global_transform.affine_inverse() * collider.global_transform
	for radius in [.55,.85,1.2,1.8,2.4,3.0]:
		for step in range(24):
			var angle = TAU * float(step)/24.0
			var point = source.global_position + Vector3(cos(angle)*radius,0,sin(angle)*radius)
			var ray = PhysicsRayQueryParameters3D.create(point+Vector3.UP*2,point-Vector3.UP*4,32769)
			ray.exclude = [p.get_rid()]
			var hit = space.intersect_ray(ray)
			if hit.is_empty() or hit.normal.y < .7: continue
			var foot: Vector3 = hit.position + Vector3.UP*.06
			if foot.distance_to(source.global_position) > 4.0: continue
			var shape = PhysicsShapeQueryParameters3D.new()
			shape.shape = collider.shape
			shape.transform = Transform3D(p.global_basis,foot) * local_shape
			shape.collision_mask = p.collision_mask
			shape.exclude = [p.get_rid()]
			shape.margin = .01
			if not space.intersect_shape(shape,8).is_empty(): continue
			p.global_position = foot; p.velocity = Vector3.ZERO
			p._peak_fall_velocity_y = 0.0; p._airborne_velocity_y = 0.0; p._is_airborne = false
			print("ROUTE_FLOOR_FIXTURE ",role," ",foot," collider=",hit.collider.get_path())
			return true
	operation_error = "no original floor and clear standing capsule near "+str(source.get_path())
	return false

func life() -> Node: return session().get_node("PartyLife")
func circle() -> Node: return Util.World().get_node_or_null(circle_path)

@rpc("authority","call_local","reliable")
func control(action: String,data: Variant=null) -> void:
	var p=Util.Player()
	match action:
		"erase_setup":
			var coat = Items.item_table["body_paramedic_coat"].duplicate()
			check(coat.set_pocket_item("painkiller") == "", "assign coat pocket")
			var saved := FS._item_save_dict(1, coat)
			check(FS.load_inventory_item_from_data(saved).pocket_item == "painkiller", "coat pocket serializes")
			saved.erase("pocket_item")
			check(FS.load_inventory_item_from_data(saved).pocket_item == "", "legacy coat data defaults empty")
			check(p.give_item("tear_drop"), "tear fits in inventory")
			await get_tree().process_frame
			await get_tree().process_frame
			check(circle().can_erase(), "drawn circle can be erased")
		"erase_try":
			clear_dialogue()
			circle().emit("erase")
			clear_dialogue()
			circle().emit("erase_confirm")
		"erase_check":
			check(circle().drawn_symbol == TransformationCircle.Symbol.NONE, "shared symbol cleared")
			check(p.has_item("tear_drop") == bool(data), "tear charged only to actor")
			if p.has_item("tear_drop"): p.remove_item("tear_drop")
			clear_dialogue()
		"prompt":
			clear_dialogue()
			# Use the same menu callback as the pre-fix reproduction. Do not
			# open and dismiss the entire touch menu in the same frame.
			circle().emit("erase")
			await delay(.35)
			check(p.is_reading_messages() and circle().event_erase_confirm in p.hud._choice_events, "original erase confirmation open")
		"confirm_hud":
			if not check(p.is_reading_messages() and circle().event_erase_confirm in p.hud._choice_events, "confirmation still open"): return
			for i in p.hud._choice_events.size():
				if p.hud._message_choice_idx == p.hud._choice_events.find(circle().event_erase_confirm): break
				p.hud.next_choice(true)
			await get_node("/root/OrdinaryEscrowCase")._press_use()
		"circle_read":
			var row = [int(circle().drawn_symbol), p._count_in_bag("tear_drop"), circle().is_busy(), circle()._circle_revision, p._count_in_bag("powder_crimson"), int(p.last_drawn_symbol)]
			print("CIRCLE_SAMPLE ",data," ",row)
			if multiplayer.is_server(): circle_samples[1] = row
			else: circle_reply.rpc_id(1,row)
		"erase_current":
			circle().erase_symbol()
		"no_powder":
			p.remove_item("powder_crimson")
			await delay(.25)
			if not check(p._count_in_bag("powder_crimson") == 0,"empty powder prerequisite"): return
			circle().draw_symbol(TransformationCircle.Symbol.SALT)
		"drop_drawing":
			# Stop polling after sending a real request, before the grant arrives.
			get_tree().multiplayer_poll = false
			circle().draw_symbol(TransformationCircle.Symbol.SALT)
			multiplayer.multiplayer_peer.poll()
			await delay(1.0)
			multiplayer.multiplayer_peer.close()
			await delay(.3)
			print("MATERIAL_FINAL guest disconnected intentionally")
			get_tree().quit(0)
		"afflict":
			p.set_sanity(67)
			p.set_stimulant()
			p.set_nootropics()
			p._psychosis_apply_timer = 0.0
			for effect in TransformationCircle.SALT_AILMENTS + TransformationCircle.SULFUR_AILMENTS:
				p.set_status_effect(effect,true,30.0)
				check(p.has_status_effect(effect),"applied " + str(effect))
			p._slow_multiplier = .3
			p.set_health(0)
			p.die()
		"untouched":
			p.set_status_effect(G.StatusEffect.MUTILATED)
			p.set_status_effect(G.StatusEffect.DEPRESSION)
		"verify_effects":
			var count := 0
			for effect in TransformationCircle.SALT_AILMENTS + TransformationCircle.SULFUR_AILMENTS:
				if p.has_status_effect(effect): count += 1
			print("REVIVAL_EFFECTS ",data," ailments=",count," hp=",p.get_health(),"/",p.MAX_HEALTH," stamina_cap=",p.MAX_STAMINA," sanity=",p.get_sanity()," lock=",p._paralysis_duration," slow=",p._slow_multiplier," boosts=",p._is_affected_by_stimulant_shot,"/",p._is_affected_by_nootropics_shot)
			if data == "untouched":
				check(not p._dead and p._is_mutilated and p._is_depressed,"survivor keeps original debuffs")
			elif data == "blocked":
				check(p._dead and count == 10 and p.get_health() == 0,"failed or cancelled revival leaves debuffs")
			else:
				check(not p._dead and count == 0,"revival removes all ten debuffs")
				check(p._paralysis_duration <= 0 and is_equal_approx(p._slow_multiplier,1.0),"movement lock and slow cleared")
				check(p.MAX_HEALTH == p.get_base_max_health() and p.MAX_STAMINA == p.get_base_max_stamina(),"both caps restored")
				check(is_equal_approx(p.get_health(),float(data)),"original revival HP with clean cap")
				check(p._is_affected_by_stimulant_shot and p._is_affected_by_nootropics_shot,"both positive shots retained")
				check(p.get_sanity() <= 67 and p.get_sanity() >= 60,"sanity not refilled")
				check(p._ailment_immunity.is_empty(),"no free immunity")
		"kit":
			var coat = Items.item_table["body_paramedic_coat"].duplicate()
			check(coat.set_pocket_item("painkiller") == "", "set coat pocket")
			check(p.inventory_data.pick_up_item_data(coat) and p.equip_equipment(coat),"wear medical coat")
			check(p.give_item("painkiller"),"medicine in bag")
			check(p.give_item("powder_crimson"),"powder in bag")
			p.set_health(40)
			p.alchemy_symbols[TransformationCircle.Symbol.SALT] = true
		"arm":
			check(p.give_item("weapon_g17"),"pistol for holster interruption")
			for item in p.inventory_data.item_datas.values():
				if item.unique_name == "weapon_g17": p.equip_weapon(1,item)
		"pocket_use":
			clear_dialogue()
			p._use_pocket_item()
			if data == "armed":
				check(p._is_redrawing_weapon and p._pocket_pending_item != "", "holster started with pending medicine")
			else:
				check(p._pocket_holding, "real pocket take-out started")
			if data:
				p.set_health(0)
				p.die()
		"salt_use":
			clear_dialogue()
			circle().draw_symbol(TransformationCircle.Symbol.SALT)
			if not check(await until(func(): return circle().drawn_symbol == TransformationCircle.Symbol.SALT,1),"salt draw started"): return
			p.set_health(0)
			p.die()
		"kit_check":
			var amount: int = p._count_in_bag("painkiller")
			print("KIT_SAMPLE ",data," dead=",p._dead," hp=",p.get_health()," medicine=",amount," powder=",p._count_in_bag("powder_crimson")," reading=",p.is_reading_messages()," holding=",p._pocket_holding)
			if data == "living":
				check(not p._dead and amount == 0 and not p._pocket_holding,"living player consumed exactly one dose")
			elif data in ["armed","pocket"]:
				check(not p.hand_animating and not p._is_redrawing_weapon and p._pocket_pending_item == "", "no orphaned hand action")
				check(p._dead and amount == 1 and not p._pocket_holding,"death before use preserves dose and releases hand")
				check(p.get_health() == 0,"no pocket healing after death")
			else:
				check(p._dead and p.get_health() == 0 and not p.is_reading_messages(),"no salt healing or messages after death")
				check(p._count_in_bag("powder_crimson") == 0,"paid salt still drawn")
			check(circle().drawn_symbol == TransformationCircle.Symbol.SALT and not circle().is_busy(),"shared salt remains")
		"seed_choices":
			p.alchemy_symbols[TransformationCircle.Symbol.AETHER] = true
			p.alchemy_symbols[TransformationCircle.Symbol.VERDIGRIS] = true
			for item in ["tear_drop","tear_drop","powder_crimson","powder_crimson"]:
				check(p.give_item(item),"selection fixture " + item)
			p.last_drawn_symbol = TransformationCircle.Symbol.AETHER
		"open_choices":
			clear_dialogue()
			circle().emit("touch")
			await delay(.65)
			var events = p.hud._choice_events
			if not check(events.has(circle().event_draw),"real draw choice offered"): return
			for i in events.size():
				if p.hud._message_choice_idx == events.find(circle().event_draw): break
				p.hud.next_choice(true)
			await get_node("/root/OrdinaryEscrowCase")._press_use()
			await delay(.5)
			check(p._interacting_transformation_circle == circle() and p.hud.message_symbol_selections.visible,"symbol picker open")
		"pick":
			var hud = p.hud
			if not check(p._interacting_transformation_circle == circle() and hud.message_symbol_selections.visible,"picker still open"): return
			for i in hud.active_symbols_selections.size():
				if hud.active_symbols_selections[i].name == data:
					hud.selected_symbol_index = i
					await get_node("/root/OrdinaryEscrowCase")._press_use()
					return
			check(false,"missing choice " + str(data))
		"dismiss":
			clear_dialogue()
			await delay(.4)
			if p.hud.save_screen.visible: p.hud.save_screen._on_button_pressed()
		"verify_choice":
			var saved := {}
			circle().save_vars(saved)
			var visible_count := 0
			for key in circle().symbols:
				if circle().symbols[key].visible:
					visible_count += 1
					check(key == data.symbol,"matching visible texture")
			check(visible_count == int(data.symbol != 0) and saved.get("drawn_symbol",-1) == data.symbol,"texture and serialized symbol agree")
			check(p._interacting_transformation_circle == null and not p.hud.message_symbol_selections.visible,"picker closed")
			check(p._count_in_bag("powder_crimson") == data.powder and p.last_drawn_symbol == data.last,"only successful drawer paid and attuned")
			check(not p.is_frozen() and not p.is_reading_messages(),"controls released")
		"circle": circle_path=str(data)
		"near": check(floor_near(Util.World().get_node(str(data))),"actual floor/capsule near "+str(data))
		"hp": p.set_health(float(data))
		"upgrade":
			print("ALTAR_FIXTURE original health upgrades with declared Verdigris attunement")
			p.last_drawn_symbol=TransformationCircle.Symbol.VERDIGRIS
			p.apply_orb_upgrade("health");p.apply_orb_upgrade("health")
		"vote": auto_vote=true
		"door": Util.World().get_node(str(data)).interact()
		"confirm": clear_dialogue();Util.World().get_node(str(data)).emit("enter_confirmed")
		"ui_save":
			clear_dialogue()
			circle().emit("save_game")
			check(p.hud.save_screen.visible and saves().altar_source_path()==circle_path,"real Verdigris UI retains source")
			p.hud.save_screen.save_buttons[int(data)].save_data()
		"sample":
			for peer in session().get_remote_players():
				var remote=session().get_remote_players()[peer]
				if life().is_dead(peer):check(remote._label.text.ends_with("死亡") and remote._revive_body.collision_layer==remote.INTERACT_LAYER,"final death teammate label and corpse-search hotspot")
			var row={"hp":p.get_health(),"cap":p.MAX_HEALTH,"dead":p._dead,"final":life().is_dead(multiplayer.get_unique_id()),"pos":p.global_position,"scene":Util.World().scene_file_path,"collision":p.collision_mask,"processing":p.is_processing(),"paused":get_tree().paused,"recovery":saves().requires_checkpoint()}
			print("ALTAR_LIFE_SAMPLE ",JSON.stringify(row))
			if multiplayer.is_server(): metrics[1]=row
			else: life_reply.rpc_id(1,row)

func ctrl(peer: int,action: String,data: Variant=null) -> void:
	if peer==1: control(action,data)
	else: control.rpc_id(peer,action,data)

@rpc("any_peer","call_remote","reliable")
func life_reply(row: Dictionary) -> void:
	if multiplayer.is_server():metrics[multiplayer.get_remote_sender_id()]=row

func measure() -> Dictionary:
	metrics.clear();control.rpc("sample")
	check(await until(func():return metrics.size()==players,7),"all life samples")
	return metrics.duplicate(true)

func expire(peers: Array) -> bool:
	for peer in peers: send(peer,"die")
	if not check(await until(func():
		for peer in peers:
			if not life().states.has(life().pid(peer)):return false
		return true,5),"host observed downed identities"):return false
	print("ALTAR_FIXTURE accelerate down clocks only; production is 60 seconds")
	for peer in peers:life().states[life().pid(peer)].left=0.01
	if not check(await until(func():
		for peer in peers:
			if not life().is_dead(peer):return false
		return true,5),"expired identities final dead"):return false
	await delay(.7)
	return true

func setup_circle() -> bool:
	var target: Node
	for n in get_tree().get_nodes_in_group("TransformationCircle"):
		if n.drawn_symbol==TransformationCircle.Symbol.VERDIGRIS:target=n;break
		if n.drawn_symbol==TransformationCircle.Symbol.NONE:target=n
	if not check(target!=null,"original dark-room circle exists"):return false
	circle_path=str(Util.World().get_path_to(target));control.rpc("circle",circle_path)
	control.rpc("near",circle_path);await delay(.5)
	if target.drawn_symbol==TransformationCircle.Symbol.NONE:
		Util.Player().give_item("powder_crimson")
		target.draw_symbol(TransformationCircle.Symbol.VERDIGRIS)
		await delay(2.2)
	clear_dialogue.rpc();await delay(.3)
	if Util.HUD().save_screen.visible:Util.HUD().save_screen._on_button_pressed()
	await delay(.3)
	return check(target.drawn_symbol==TransformationCircle.Symbol.VERDIGRIS and not life().altar_context(1,circle_path).is_empty(),"real drawn Verdigris validated")

func run() -> void:
	roster=[1]
	for peer in multiplayer.get_peers():roster.append(peer)
	guest=roster[1]
	if "--circle-selection-cold" in OS.get_cmdline_user_args():
		current_scene = DARK
		if not check(saves().load_slot(3),"cold slot 3 accepted"): finish(false);return
		if not check(await until(settled,80),"cold four-person restore"): finish(false);return
		control.rpc("circle","ViewportContainer/Viewport/dark_room_base/TransformationCircle2")
		await delay(.6)
		await verify_selection(true)
		finish(not failed)
		return
	if not check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL),"new tutorial party"):finish(false);return
	if not check(await until(func():return ready(TUTORIAL),70),"opening checkpoint ready"):finish(false);return
	current_scene=DARK;_fixture_entry.rpc(DARK)
	if not check(await until(settled,60),"declared dark-room ready"):finish(false);return
	command.rpc("setup");await delay(.5)
	if "--interrupted-actions" in OS.get_cmdline_user_args():
		control.rpc("circle","ViewportContainer/Viewport/dark_room_base/TransformationCircle2")
		control.rpc("near",circle_path)
		control.rpc("kit")
		await delay(1.1)
		if not await save_now(1):finish(false);return
		ctrl(guest,"arm")
		await delay(1.65)
		ctrl(1,"pocket_use","pocket")
		ctrl(guest,"pocket_use","armed")
		ctrl(roster[2],"pocket_use","")
		ctrl(roster[3],"salt_use")
		await delay(3.2)
		for peer in roster:
			ctrl(peer,"kit_check","living" if peer == roster[2] else ("salt" if peer == roster[3] else ("armed" if peer == guest else "pocket")))
		await delay(.6)
		finish(not failed)
		return
	if not await setup_circle():finish(false);return
	if "--circle-selection" in OS.get_cmdline_user_args():
		await selection_race()
		finish(not failed)
		return
	if "--circle-race" in OS.get_cmdline_user_args():
		await circle_race()
		finish(not failed)
		return
	if "--check-erase" in OS.get_cmdline_user_args():
		control.rpc("erase_setup")
		await delay(.5)
		ctrl(guest, "erase_try")
		await delay(1.9)
		for peer in roster: ctrl(peer, "erase_check", peer != guest)
		await delay(.4)
		if not await setup_circle():finish(false);return
	if case_name in ["altar","downed","cleanse"]:ctrl(roster.back(),"upgrade");await delay(.4)
	control.rpc("hp",73);await delay(.4)
	if not await save_now(1):finish(false);return
	baseline=await snap("altar_baseline")
	match case_name:
		"cleanse":await cleanse_case()
		"timer":await timer_case()
		"altar":await altar_case()
		"failure":await failure_case()
		"travel":await travel_case()
		"downed":await downed_case()
		"downed_failure":await downed_failure_case()
	finish(not failed)

func down(peers: Array) -> bool:
	for peer in peers:
		ctrl(peer,"hp",0)
		send(peer,"die")
	return check(await until(func():
		for peer in peers:
			if life().states.get(life().pid(peer), {}).get("phase", "") != "down" or not life().can_rescue(peer):return false
		return true,5),"countdown running and still rescuable")

func downed_case() -> void:
	var original=await measure()
	# One final-dead and two actively downed guests, including upgraded max HP.
	if not await expire([guest]):return
	if not await down(roster.slice(2)):return
	var reply: Array=[];saves().save(2,func(h,e):reply.assign([h,e]))
	check(not reply.is_empty() and reply[1]=="down","ordinary save still rejects downed party")
	if not await ui_revive(1):return
	await verify_revived(baseline,roster.slice(1),original)
	var saved=await snap("mixed_revival_saved")
	if await restore_now(2):same(saved,await snap("mixed_revival_reloaded"))
	# Reverse authority: downed host and upgraded guest, living guest operates UI.
	original=await measure()
	var before=await snap("guest_initiated_before")
	if not await down([1,roster.back()]):return
	ctrl(guest,"near",circle_path);await delay(.4)
	if await ui_revive(guest):await verify_revived(before,[1,roster.back()],original)

func downed_failure_case() -> void:
	var original=await measure()
	if not await down([guest]):return
	await delay(3)
	var path=saves().mp_path(1);var digest=FileAccess.get_sha256(path)
	for fault in ["write","freeze","part"]:
		var left=float(life().states[life().pid(guest)].left)
		if fault=="write":DirAccess.make_dir_absolute(path+".tmp")
		else:send(guest,"save_fault",{fault:1});await delay(.1)
		var reply: Array=[];saves().save(1,func(h,e):reply.assign([h,e]),circle_path)
		check(await until(func():return not reply.is_empty(),12) and not str(reply[1]).is_empty(),"downed save fault rejected "+fault)
		if fault=="write":DirAccess.remove_absolute(path+".tmp")
		command.rpc("clear_faults");await delay(.1)
		check(FileAccess.get_sha256(path)==digest and life().can_rescue(guest),"failed save keeps old checkpoint and downed phase "+fault)
		check(float(life().states[life().pid(guest)].left)<=left,"failed save never resets countdown "+fault)
		var rows=await measure();check(rows[guest].dead and rows[guest].hp==0,"failed save never grants live HP "+fault)
	var left=float(life().states[life().pid(guest)].left)
	await delay(1)
	check(float(life().states[life().pid(guest)].left)<left,"countdown resumes after failed save")
	if await ui_revive(1):await verify_revived(baseline,[guest],original)

func timer_case() -> void:
	await place_rescuers();send(guest,"die");await delay(.6)
	check(life().can_rescue(guest) and not life().is_dead(guest),"initial death remains rescuable")
	rescue().request(guest)
	if not check(await until(func():return not rescue()._dead(rescue()._player(guest)) and not rescue().is_busy(),12),"gauze rescue inside window"):return
	check(item_count("gauze")==2,"field rescue costs one gauze")
	send(guest,"die")
	if not check(await until(func():return life().states.has(life().pid(guest)),5),"second downed window starts"):return
	var began_at=Time.get_ticks_msec()
	await delay(4)
	check(not life().is_dead(guest) and float(life().states[life().pid(guest)].left)>50,"not prematurely final dead")
	if not check(await until(func():return life().is_dead(guest),65),"real 60 second bleedout"):return
	var elapsed=(Time.get_ticks_msec()-began_at)/1000.0
	check(elapsed>=58 and elapsed<68,"real timer elapsed "+str(elapsed))
	var count=item_count("gauze");rescue().request(guest);await delay(4)
	check(life().is_dead(guest) and item_count("gauze")==count and not rescue().is_busy(),"expired death rejects gauze without charge")
	var rows=await measure();check(rows[guest].dead and rows[guest].hp==0,"client final death remains zero HP")

func verify_revived(before: Dictionary,dead_peers: Array,old_life: Dictionary) -> void:
	var after=await snap("revived")
	var now=await measure()
	for peer in roster:
		var id=saves().player_id_for_peer(peer)
		var expected=float(old_life[peer].cap)*.5 if peer in dead_peers else float(old_life[peer].hp)
		check(not now[peer].dead and not now[peer].final and is_equal_approx(float(now[peer].hp),expected),"identity "+str(peer)+" expected HP "+str(expected))
		check(int(now[peer].collision)!=0 and now[peer].processing,"revived body processes and collides "+str(peer))
		check(canonical_files(before[id].files)==canonical_files(after[id].files) and before[id].inv==after[id].inv and before[id].receipts==after[id].receipts and before[id].wallet_receipts==after[id].wallet_receipts,"inventory and receipts unchanged "+str(peer))
		if peer in dead_peers:check(now[peer].pos.distance_to(now[1 if 1 not in dead_peers else guest].pos)<6,"revived near survivor")

func ui_revive(actor: int,slot: int=2) -> bool:
	var old=Util.World().get_instance_id()
	ctrl(actor,"ui_save",slot)
	return check(await until(func():return Util.World()!=null and Util.World().get_instance_id()!=old and settled(),70),"real circle SaveSlot committed and whole party restored")

func altar_case() -> void:
	var original=await measure()
	var dead_peers=roster.slice(1)
	if not await expire(dead_peers):return
	var reply: Array=[];saves().save(2,func(h,e):reply.assign([h,e]))
	check(not reply.is_empty() and reply[1]=="down","ordinary save does not revive")
	reply.clear();saves().save(2,func(h,e):reply.assign([h,e]),"not_a_circle")
	check(not reply.is_empty() and reply[1]=="altar_unavailable","invalid circle cannot grant revival")
	if not await ui_revive(1):return
	await verify_revived(baseline,dead_peers,original)
	var restored=await snap("repeat_baseline")
	control( "hp",31)
	control("ui_save",3)
	check(await until(func():return saves().last_slot==3 and settled(),15),"second circle save without final-dead is ordinary save")
	check(Util.Player().get_health()==31,"living player receives no repeat free heal")
	if await restore_now(2):same(restored,await snap("revival_checkpoint_repeat"))

func failure_case() -> void:
	var original=await measure()
	if not await expire([guest]):return
	var path=saves().mp_path(1);var digest=FileAccess.get_sha256(path)
	DirAccess.make_dir_absolute(path+".tmp")
	var reply: Array=[];saves().save(1,func(h,e):reply.assign([h,e]),circle_path)
	check(await until(func():return not reply.is_empty(),12) and reply[1]=="write_failed" and FileAccess.get_sha256(path)==digest,"real write failure preserves previous checkpoint")
	DirAccess.remove_absolute(path+".tmp")
	check(life().is_dead(guest) and not saves().loading(),"failed write never revives anyone")
	for fault in ["freeze","part"]:
		send(guest,"save_fault",{fault:1});await delay(.1);reply.clear()
		saves().save(1,func(h,e):reply.assign([h,e]),circle_path)
		check(await until(func():return not reply.is_empty(),12) and not str(reply[1]).is_empty() and FileAccess.get_sha256(path)==digest and life().is_dead(guest),"lost "+fault+" leaves dead party and old checkpoint")
	command.rpc("clear_faults");await delay(.1)
	var before_world=Util.World()
	saves().faults={"prepared":-1}
	control("ui_save",2)
	if not check(await until(func():return saves().requires_checkpoint() and not saves().loading() and saves().last_slot==2,15),"durable revival preparation failure retains recovery responsibility"):return
	await delay(.3)
	check(Util.World()==before_world and life().is_dead(guest),"failed preparation does not replace world or revive live actors")
	var held=await measure()
	for row in held.values():check(row.paused and row.recovery,"all peers held after revival preparation failure")
	command.rpc("clear_faults");await delay(.1)
	if not await recover_ui():return
	await verify_revived(baseline,[guest],original)
	if not await expire([guest]):return
	saves().faults={"restored":-1}
	control("ui_save",2)
	if not check(await until(func():return saves()._local_load_ready and not saves()._load_preparing and not saves()._load_waiting.is_empty(),45),"revival committed but completion ACK withheld"):return
	var committed=saves()._read_body(2)
	check(float(committed.players[saves().player_id_for_peer(guest)].player._health)==50,"durable revival checkpoint contains 50 percent HP")
	print("ALTAR_FIXTURE expire post-commit 180-second wait")
	saves()._load_deadline=Time.get_ticks_msec()-1
	check(await until(func():return saves().requires_checkpoint() and not saves().loading(),5) and get_tree().paused,"incomplete restore held for recovery")
	command.rpc("clear_faults");await delay(.2)
	if await recover_ui():await verify_revived(baseline,[guest],original)

func travel_case() -> void:
	var original=await measure()
	var dead_peers=[1,roster.back()]
	if not await expire(dead_peers):return
	control.rpc("vote")
	ctrl(guest,"near",OWL_DOOR);send(guest,"add","token_owl");await delay(.7)
	ctrl(guest,"door",OWL_DOOR)
	if not check(await until(func():return not owl_door().is_locked and not owl_door().is_busy(),20),"guest original token unlock while host dead"):return
	clear_dialogue.rpc();await delay(.4);ctrl(guest,"door",OWL_DOOR)
	current_scene=OWL
	if not check(await until(settled,70),"living guest leads dead host and teammate through original owl door"):return
	var rows=await measure()
	for peer in dead_peers:check(rows[peer].dead and rows[peer].final and rows[peer].hp==0,"travel does not revive dead "+str(peer))
	var back="ViewportContainer/Viewport/NavigationRegion3D/Door"
	if not check(await until(func():return not saves()._travel_busy(),20),"original owl scene phase settled"):return
	clear_dialogue.rpc();ctrl(guest,"near",back);await delay(.3);ctrl(guest,"door",back)
	current_scene=DARK
	if not check(await until(settled,70),"dead party returns to original dark room"):return
	ctrl(guest,"near",circle_path);await delay(.5)
	var before=await snap("pre_altar_after_travel")
	if await ui_revive(guest):await verify_revived(before,dead_peers,original)

var circle_samples := {}

@rpc("any_peer", "call_remote", "reliable")
func circle_reply(row: Array) -> void:
	if multiplayer.is_server(): circle_samples[multiplayer.get_remote_sender_id()] = row

func expect_circle(stage: String, symbol: int, remaining: int, keep: int = 0) -> void:
	circle_samples.clear()
	control.rpc("circle_read", stage)
	if not check(await until(func(): return circle_samples.size() == players, 5), stage + " replies"): return
	var total := 0
	for peer in roster:
		var row = circle_samples[peer]
		check(row[0] == symbol and not row[2] and row[3] == circle()._circle_revision, stage + " shared revision and no pending claim")
		if peer == keep: check(row[1] == 1, stage + " preserved stale actor's tear")
		total += int(row[1])
	check(total == remaining, stage + " team tear count " + str(total))

func circle_race() -> void:
	control.rpc("erase_setup")
	await delay(.5)
	# Three open prompts for the initial symbol. Only the first one is current.
	for actor in [guest, roster[2], roster[3]]: ctrl(actor,"prompt")
	await delay(1.3)
	ctrl(guest,"confirm_hud")
	await delay(2.2)
	await expect_circle("guest erased",0,3)
	Util.Player().give_item("powder_crimson")
	await delay(.35)
	circle().draw_symbol(TransformationCircle.Symbol.AETHER)
	await delay(2.2)
	clear_dialogue()
	ctrl(roster[2],"confirm_hud")
	await delay(1.4)
	await expect_circle("replacement survived",2,3,roster[2])
	control("prompt")
	await delay(1.1)
	control("confirm_hud")
	await delay(2.1)
	await expect_circle("host erased",0,2)
	Util.Player().give_item("powder_crimson")
	await delay(.35)
	circle().draw_symbol(TransformationCircle.Symbol.VERDIGRIS)
	await delay(2.2)
	clear_dialogue()
	ctrl(roster[3],"confirm_hud")
	await delay(1.4)
	await expect_circle("same symbol redrawn",1,2,roster[3])
	for actor in [roster[2],roster[3]]: ctrl(actor,"prompt")
	await delay(1.2)
	for actor in [roster[2],roster[3]]: ctrl(actor,"confirm_hud")
	await delay(2.2)
	await expect_circle("simultaneous erase",0,1)

func verify_selection(cold: bool) -> void:
	await expect_circle("cold selection" if cold else "cancel selection",1,7)
	if circle_samples.size() != 4: return
	var winners := 0
	for actor in roster:
		# Peer IDs change after restart. Check each pair and the total.
		var winner: bool = circle_samples[actor][4] == 1 if cold else actor == roster[3]
		if winner: winners += 1
		ctrl(actor,"verify_choice",{"symbol":1,"powder":1 if winner else 2,"last":1 if winner else 2})
	check(winners == 1, "exactly one drawer")
	await delay(.6)

func selection_race() -> void:
	if not check(circle_path == "ViewportContainer/Viewport/dark_room_base/TransformationCircle2","authored blank circle anchor"): return
	control.rpc("seed_choices")
	await delay(.65)
	circle().erase_symbol()
	await delay(1.7)
	clear_dialogue()
	await delay(.5)
	if not await save_now(1): return
	for actor in roster: ctrl(actor,"open_choices")
	await delay(2.0)
	ctrl(roster[3],"pick","VERDIGRIS")
	await delay(2.6)
	ctrl(roster[3],"dismiss")
	await delay(.9)
	ctrl(1,"pick","Cancel")
	ctrl(roster[2],"pick","VERDIGRIS")
	await delay(.8)
	ctrl(guest,"pick","Cancel")
	await delay(.8)
	control.rpc("dismiss")
	await delay(.8)
	await verify_selection(false)
	if failed or not await save_now(3): return
	# Blank -> filled -> blank must also invalidate a prior selection.
	circle().erase_symbol()
	await delay(1.8)
	control.rpc("dismiss")
	await delay(.7)
	ctrl(guest,"open_choices")
	ctrl(1,"open_choices")
	await delay(2)
	ctrl(1,"pick","VERDIGRIS")
	await delay(2.6)
	ctrl(1,"dismiss")
	await delay(.9)
	ctrl(roster[2],"erase_current")
	await delay(2.0)
	ctrl(guest,"pick","VERDIGRIS")
	await delay(.9)
	control.rpc("dismiss")
	await delay(.9)
	await expect_circle("stale blank after redraw",0,5)
	ctrl(guest,"verify_choice",{"symbol":0,"powder":2,"last":2})
	await delay(.6)
	ctrl(roster[3],"no_powder")
	await delay(.8)
	await expect_circle("no free draw",0,5)
	var departing: int = roster[2]
	ctrl(departing,"drop_drawing")
	check(await until(func(): return circle()._claimed_by == departing,2),"real pending draw claim")
	check(await until(func(): return departing not in multiplayer.get_peers(),15),"drawing client disconnected")
	check(not circle().is_busy() and circle().drawn_symbol == 0,"unpaid draw released without mutation")

func afflict_and_down(peer: int) -> bool:
	ctrl(peer,"afflict")
	return check(await until(func(): return life().can_rescue(peer) and rescue()._dead(rescue()._player(peer)),5),"downed actor with debuffs")

func cleanse_case() -> void:
	await place_rescuers()
	for target in [guest,1]:
		var helper: int = 1 if target == guest else guest
		if not await afflict_and_down(target): return
		await delay(.5)
		if helper == 1:
			rescue().request(target)
			if not check(not rescue()._local.is_empty(),"gauze channel started"): return
			rescue().cancel_local()
			if not check(await until(func(): return not rescue().is_busy(),5) and item_count("gauze")==3,"cancelled without charge"): return
			ctrl(target,"verify_effects","blocked")
			await delay(.4)
		send(helper,"rescue",target)
		if not check(await until(func(): return not rescue()._dead(rescue()._player(target)) and not rescue().is_busy(),13),"gauze revive completed"): return
		await delay(1.2)
		ctrl(target,"verify_effects",10)
		await delay(.4)
	if not await save_now(2): return
	ctrl(roster[2],"untouched")
	ctrl(guest,"near",circle_path)
	await delay(.6)
	if not await afflict_and_down(1) or not await afflict_and_down(roster.back()): return
	if not await expire([roster.back()]): return
	var path: String = saves().mp_path(2)
	var digest := FileAccess.get_sha256(path)
	if not check(DirAccess.make_dir_absolute(path+".tmp") == OK,"isolated write failure fixture"): return
	# The saving actor must be alive. Use the guest's normal UI here too.
	ctrl(guest,"ui_save",2)
	await delay(3.5)
	DirAccess.remove_absolute(path+".tmp")
	check(not saves().saving() and not saves().loading() and FileAccess.get_sha256(path)==digest,"failed altar write preserves previous slot")
	for actor in [1,roster.back()]: ctrl(actor,"verify_effects","blocked")
	await delay(.5)
	ctrl(guest,"dismiss")
	await delay(1)
	if not await ui_revive(guest,3): return
	for attempt in range(2):
		if attempt == 1 and not await restore_now(3):return
		await delay(1.2)
		ctrl(1,"verify_effects",50)
		ctrl(roster.back(),"verify_effects",55)
		ctrl(roster[2],"verify_effects","untouched")
		await delay(.6)
