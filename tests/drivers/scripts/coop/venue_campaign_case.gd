extends "res://scripts/coop/sulfur_campaign_case.gd"
## Private two-player route. All entry, inventory and qualification changes are game actions.
const VENUE := "res://scenes/venue/venue1.scn"
const OWL := "res://scenes/owl_room/owl_room.tscn"
const LIBRARY := "res://scenes/venue/venue1_library.scn"
const LOUNGE := "res://scenes/venue/venue1_lounge.scn"
const CHAPEL := "res://scenes/venue/venue1_chapel.scn"
const ABYSS := "res://scenes/abyss/abyss1.tscn"
const STAGES := ["C","front","owl","invited","admitted","library","wrath","rings","sorrow","eligible","abyss"]
const MAPS := [C,VENUE,OWL,OWL,VENUE,LIBRARY,LIBRARY,LIBRARY,VENUE,CHAPEL,ABYSS]
const SLOTS := [0,1,2,3,4,0,1,2,3,1,3]
@onready var story=get_node("/root/VenueStoryFixture")
@onready var rings=get_node("/root/VenuePuzzleFixture")
@onready var wrath=get_node("/root/LibraryWrathFixture")

func run() -> void:
	guest=multiplayer.get_peers()[0]
	roster=[1,guest]
	configure.rpc(guest)
	var start="C"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--venue-from="): start=arg.get_slice("=",1)
	var ok=await campaign(start)
	done.rpc(ok,stage,failure)

@rpc("authority","call_local","reliable")
func configure(other: int) -> void:
	checkpoint_prefix="2B_"
	enable_vote()
	for helper in [story,rings]:
		helper.began=true
		helper.players=2
		helper.roster=[1,other]
	rings.mode="rings"
	story.mode="chapel-earned"
	story.born=Time.get_ticks_msec()
	story.set_process(true)
	story.enable_travel_vote()
	wrath.began=true
	wrath.guest=other

@rpc("authority","call_local","reliable")
func observe_library(on: bool) -> void:
	wrath.born=Time.get_ticks_msec()
	wrath.set_process(on)
	if on: wrath.watch()

@rpc("authority","call_local","reliable")
func done(ok: bool,section: String,detail: String) -> void:
	finished=true
	print("VENUE_CAMPAIGN ", "PASS" if ok else "STOP"," ",section," ",detail)
	await delay(.3)
	get_tree().quit(0 if ok else 2)

func mark(label: String) -> bool:
	return await checkpoint(label,SLOTS[STAGES.find(label)])

func both(op: String,arg: String="") -> bool:
	for peer in [guest,1]:
		if op in ["contraband_check","enter_gate"]:
			var path = str(doorman().get_path())
			var locks = session().get_node("TalkLocks")
			if not await until(func():return not locks._locks.has(path),8):
				failure="previous doorman conversation still held"
				return false
		if not await task(peer,op,arg): return false
	return true

func campaign(start: String) -> bool:
	var idx=STAGES.find(start)
	if idx<0: return false
	stage="restore_"+start
	if not saves().load_slot(SLOTS[idx]) or not await until(func():return ready(MAPS[idx]) and not saves().loading(),85): return false
	print("VENUE_RESTORE ",start," ",MAPS[idx])
	if idx==0:
		if not await travel_to(VENUE) or not await mark("front"): return false
	if idx<=1:
		stage="invitation_refused"
		if not await both("front_check"): return false
		if not await travel_to(C) or not await travel_to(LOWER): return false
		stage="visit_owl"
		if not await task(guest,"door",DOORS+"DoorOwl") or not await until(func():return ready(OWL),55): return false
		if not await mark("owl"): return false
	if idx<=2:
		stage="request_invitation"
		if not await task(guest,"request_invite",""): return false
		# Invitations use the shared keychain. Wait for the inventory receipt before opening another dialogue.
		if not await until(func():return p_has_invitation() and saves()._shared().ready_for_checkpoint(),5):
			if not await task(1,"request_invite",""): return false
		if not await both("has_invite") or not await mark("invited"): return false
		return true # Prove the return door survives a full restart.
	if idx<=3:
		stage="return_from_owl"
		if not await both("owl_return_ready"): return false
		if not await task(guest,"door","ViewportContainer/Viewport/NavigationRegion3D/Door") or not await until(func():return ready(LOWER),55): return false
		if not await travel_to(C) or not await travel_to(VENUE): return false
		stage="venue_entry"
		if not await both("contraband_check") or not await both("store_gear") or not await both("enter_gate") or not await mark("admitted"): return false
	if idx<=4:
		if not await travel_to(LIBRARY) or not await mark("library"): return false
	if idx<=5:
		stage="wrath_trigger"
		observe_library.rpc(true)
		await delay(.35)
		if not await wrath.check_original_trigger(): return false
		observe_library.rpc(false)
		if not await mark("wrath"): return false
	if idx<=6:
		stage="ring_handover"
		if not await until(rings.handshaken,15) or not await rings.run_rings() or not await mark("rings"): return false
	if idx<=7:
		if not await travel_to(VENUE) or not await travel_to(LOUNGE): return false
		story.expect_destination.rpc(LOUNGE)
		stage="sorrow_questions"
		if not await story.sorrow_run() or not await mark("sorrow"): return false
	if idx<=8:
		stage="chapel_qualification"
		story.expect_destination.rpc(VENUE)
		if not await story.earn_eight() or not await mark("eligible"): return false
		return true # a separate pair of processes must load this exact checkpoint
	if idx==9:
		stage="eligible_cold"
		story.expect_destination.rpc(CHAPEL)
		if not await until(story.handshaken,15) or not await story.collect("cold_eligible"): return false
		for row in story.reports.values():
			if not row.chapel.eligible or row.chapel.incense!=8: return false
		stage="trial_and_descent"
		if not await story.play_chapel() or not await mark("abyss"): return false
	return await both("abyss_ready")

func doorman() -> Node:
	return Util.World().get_node("NPCs/Normal/masked_servant_entrance")

func use_source(n: Node) -> bool:
	var button: Node3D
	for c in n.find_children("*","",true,false):
		if c is TriggerButton and c.target==n and c.can_process(): button=c; break
	if button==null: return false
	return await use_button(button)

func use_button(button: Node3D) -> bool:
	if not approach_resource(button): return false
	await delay(.4)
	if not button.can_process() or Util.Player().is_frozen(): return false
	button.interact()
	await delay(.2)
	return true

func finish_reader() -> bool:
	return await story.finish_messages()

func guard_result(op: String) -> bool:
	var n=doorman()
	var p=Util.Player()
	var held=p.has_item("invitation")
	if op=="front_check" and held or op!="front_check" and not held: return false
	if op=="contraband_check" and not p.has_any_weapon() and not p.has_any_throwable(): return false
	if not await use_source(n): return false
	if op=="front_check":
		var choice=await story.advance_to_choice()
		return choice and await story.choose_original(2) and not n._has_properly_talked_to_player
	if not await finish_reader(): return false
	if op=="contraband_check": return not n._has_properly_talked_to_player
	return await until(func():return n._has_properly_talked_to_player and not p.is_frozen() and p.global_position.distance_to(n.door_man_position_enter_ref.global_position)<1.8,5)

func p_has_invitation() -> bool:
	return Util.Player().has_item("invitation")

func request_invite() -> bool:
	var w=Util.World()
	var p=Util.Player()
	if p.has_item("invitation"): return true
	var n=w.get_node("NPCs/owlman")
	if not await until(func():return w._coop_phase._mode!="" and not w._coop_phase.is_busy() and not p.is_frozen(),15): return false
	print("VENUE_OWL active=",n.can_process()," visited=",n._cond("venue")," effigy=",n._cond("idol")," group=",w._coop_phase._mode)
	if not w.owl_interact.can_process() or not n.can_process(): return false
	for attempt in range(5):
		if not await use_button(w.owl_interact): return false
		var hud=Util.HUD()
		print("VENUE_OWL_DIALOG reading=",p.is_reading_messages()," choices=",hud._choice_events.size()," invite_option=",hud._choice_events.has(n._event_invitation)," msg=",hud.simple_message.text)
		if hud._choice_events.has(n._event_invitation):
			if not await original_choice(n._event_invitation): return false
			await delay(.3)
			if not await finish_reader(): return false
			return await until(func():return p.has_item("invitation"),3)
		if not await finish_reader(): return false
		await delay(.35)
	return false

func store_gear() -> bool:
	var p=Util.Player()
	var closet=Util.World().get_node("StorageCloset")
	if not approach(closet): return false
	closet.emit("1")
	var ui=closet.inventory_storage
	if not ui.is_visible_in_tree(): return false
	var ids=p.inventory_data.item_datas.keys().duplicate()
	for id in ids:
		var item=p.inventory_data.item_datas.get(id)
		if item==null: continue
		if item is InventoryItemDataWeapon or item.unique_name.begins_with("throwable_") or item.unique_name in ["scrap_metal","gas_canister","refreshment_vodka","refreshment_whiskey"]:
			ui.on_inventory_item_shift_clicked(p.inventory_data,id)
			await delay(.12)
	closet.emit("0")
	return not p.has_any_weapon() and not p.has_any_throwable() and not ui.visible

@rpc("authority","call_remote","reliable")
func perform(id: int,op: String,arg: String) -> void:
	var ok=false
	match op:
		"front_check","contraband_check","enter_gate": ok=await guard_result(op)
		"owl_return_ready":
			var w=Util.World()
			ok=await until(func():return w._coop_phase._mode!="" and not w._coop_phase.is_busy() and not w.door.is_locked and not w.door.is_blocked,15)
			ok=ok and Util.door_owl_return_scene_path==LOWER and Util.door_owl_return_door_path=="/root/World/"+DOORS+"DoorOwl"
		"has_invite": ok=p_has_invitation()
		"request_invite": ok=await request_invite()
		"store_gear": ok=await store_gear()
		"abyss_ready": ok=ready(ABYSS) and Util.Player().alive() and not Util.Player().is_frozen()
		_: await super(id,op,arg); return
	print("VENUE_ACTION ",op," ",ok)
	if multiplayer.is_server(): responses[id]=ok
	else: reply.rpc_id(1,id,ok)

