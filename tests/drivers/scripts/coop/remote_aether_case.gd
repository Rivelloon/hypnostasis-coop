extends "res://scripts/coop/boss_closure_case.gd"
## PRIVATE real original UI callbacks and isolated profiles. Circle symbols,
## nearby placement, inventory seeds and frozen combat are explicit fixtures.
const ROOM := "res://scenes/apartment/apartment1.scn"
var origin_path := ""
var target_path := ""
var clock_seconds := 0.0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	started = Time.get_ticks_msec()
	if not "--remote-aether-test" in OS.get_cmdline_user_args(): set_process(false); return
	case_name = "aether"
	players = 4

func _process(delta: float) -> void:
	clock_seconds += delta
	super(delta)

func quantity(data: InventoryData, item: String) -> int:
	var count := 0
	for entry in data.item_datas.values():
		if entry.unique_name == item: count += int(entry.quantity)
	return count

func transfer(data: InventoryData, item: String) -> void:
	for attempt in range(30):
		var before := quantity(data,item)
		if before==0:return
		for uuid in data.item_datas.keys():
			if data.item_datas[uuid].unique_name==item:
				Util.InventoryStorage().on_inventory_item_shift_clicked(data,uuid)
				break
		if not check(quantity(data,item)<before,"actual transfer reduces source quantity"):return

@rpc("authority", "call_local", "reliable")
func storage_action(code: String, origin: String, target: String, serial: int) -> void:
	var p = Util.Player()
	var idx := int(saves().player_id.get_slice("-", 2))
	var ui = Util.InventoryStorage()
	var page := G.NUM_STORAGE_PAGES - 1
	if code == "setup":
		check(not TransformationCircle.SALT_AUTOSAVE_ENABLED,"upstream salt autosave remains disabled")
		check(not TransformationCircle.SULFUR_SHOP_ENABLED,"upstream sulfur shop remains disabled")
		var a = Util.World().get_node(origin)
		var b = Util.World().get_node(target)
		a.drawn_symbol = TransformationCircle.Symbol.SULFUR
		b.drawn_symbol = TransformationCircle.Symbol.AETHER
		a.set_state(); b.set_state()
		p.global_position = a.global_position + Vector3(0,1,0)
		p.set_physics_process(false)
		for symbol in [TransformationCircle.Symbol.SULFUR,TransformationCircle.Symbol.AETHER]: p.alchemy_symbols[symbol] = true
		p.last_drawn_symbol = TransformationCircle.Symbol.AETHER
		p.set_symbol_level(TransformationCircle.Symbol.AETHER,2)
		p.set_sanity(100)
		clear_dialogue(); p.unfreeze()
	elif code == "seed":
		for id in ["powder_white","powder_black"]:
			check(quantity(p.inventory_data,id)==0,"fresh fixture has no seeded material " + id)
			for count in range(idx + (2 if id=="powder_white" else 3)):
				check(p.inventory_data.pick_up_item_data(Items.item_table[id].duplicate(true)),"fixture legal individual material accepted " + id)
	elif code == "open":
		# 27079425 removed the disabled projection implementation. Exercise the
		# actual authored Aether choice, retaining personal storage semantics.
		Util.World().get_node(target).emit("open_storage")
		await delay(.3)
		check(ui.visible,"authored Aether choice opens actual storage")
		check(ui.player_inventory.get_inventory_data()==p.inventory_data,"storage UI bound to local backpack")
	elif code == "deposit":
		ui._on_tab_pressed(0)
		transfer(p.inventory_data,"powder_white")
		ui._on_tab_pressed(page)
		transfer(p.inventory_data,"powder_black")
		check(quantity(p.inventory_data,"powder_white")==0 and quantity(p.inventory_data,"powder_black")==0,"deposits remove only local backpack materials")
	elif code == "verify":
		ui._on_tab_pressed(0)
		check(ui.storage_inventory.get_inventory_data()==p.storage_inventory_pages[0],"first tab bound to own page")
		check(quantity(p.storage_inventory_pages[0],"powder_white")==idx+2,"own first-page quantity preserved")
		ui._on_tab_pressed(page)
		check(ui.storage_inventory.get_inventory_data()==p.storage_inventory_pages[page],"last tab bound to own page")
		check(quantity(p.storage_inventory_pages[page],"powder_black")==idx+3,"own last-page quantity preserved")
		for i in range(1,page): check(p.storage_inventory_pages[i].item_datas.is_empty(),"unused page stays empty")
	elif code == "hold":
		ui._on_tab_pressed(0)
		var data: InventoryData=p.storage_inventory_pages[0]
		ui.on_inventory_item_clicked(data,data.item_datas.keys()[0],MOUSE_BUTTON_LEFT)
		check(ui.grabbed_item_data!=null,"original storage drag holds actual item outside grids")
		check(saves()._player_part().is_empty(),"late checkpoint capture also refuses held storage item")
	elif code == "return_held":
		ui._return_grabbed_item()
		check(ui.grabbed_item_data==null,"original storage drag returned")
	elif code == "withdraw":
		ui._on_tab_pressed(0); transfer(p.storage_inventory_pages[0],"powder_white")
		ui._on_tab_pressed(page); transfer(p.storage_inventory_pages[page],"powder_black")
		check(quantity(p.inventory_data,"powder_white")==idx+2 and quantity(p.inventory_data,"powder_black")==idx+3,"withdraw returns own quantities without duplication")
		check(p.storage_inventory_pages[0].item_datas.is_empty() and p.storage_inventory_pages[page].item_datas.is_empty(),"withdraw empties only own tested pages")
	elif code == "clock":
		var before := clock_seconds
		var real_before := Time.get_ticks_msec()
		p._try_aether_time_stop()
		await get_tree().create_timer(1.2,true,false,true).timeout
		check(Engine.time_scale==1.0 and not get_tree().paused and not p._aether_time_stopped and p._aether_time_stop_ready_at_msec==0,"Aether II cannot arm stop or cooldown online")
		check(clock_seconds-before>.6 and Time.get_ticks_msec()-real_before>=1000,"local game clock continues while teammates use storage")
	elif code == "close":
		Util.close_external_storage()
		check(not ui.visible and not p.is_frozen(),"closing personal storage restores local controls")
	elif code == "ordinary_inventory":
		p.inventory_viewport.show(); p.toggle_inventory.emit(); p._try_aether_time_stop()
		check(Engine.time_scale==1.0 and not p._aether_time_stopped and p._aether_time_stop_ready_at_msec==0,"normal backpack still has no online time stop after remote storage")
		p.force_close_inventory()
	elif code in ["luna_seed","luna_restore"]:
		# Explicit local relationship fixture on actual authored circle nodes.
		# Two spokes use the same hub; each endpoint must retain its own route.
		var circles: Array=[]
		for n in get_tree().get_nodes_in_group("TransformationCircle"):
			if Util.World().is_ancestor_of(n): circles.append(n)
		circles.sort_custom(func(a,b):return str(a.get_path())<str(b.get_path()))
		if check(circles.size()>=3,"three authored Luna fixture anchors"):
			var hub=circles[2]
			var source=circles[idx%2]
			var other=circles[(idx+1)%2]
			for n in circles.slice(0,3):
				n.drawn_symbol=TransformationCircle.Symbol.LUNA
				n.set_state()
			circles[0].luna_target_main=hub
			circles[1].luna_target_main=hub
			hub.luna_target_main=null
			p.alchemy_symbols[TransformationCircle.Symbol.LUNA]=true
			p.set_physics_process(false)
			clear_dialogue();p.unfreeze()
			if code=="luna_seed":
				print("AETHER_LUNA_FIXTURE actual circle nodes with declared two-spoke relationship; original local callback")
				source.emit("luna_touch")
				await delay(.9)
				check(p.global_position.distance_to(hub.global_position)<.05,"original Luna outbound callback reaches common hub")
			# A different world-wide legacy return may never override personal data.
			hub._luna_target_back=other
			hub._luna_target_back_path=str(other.get_path())
			check(p.coop_luna_return_target(hub)==source and hub._resolve_luna_back_target()==source,"personal Luna return overrides another endpoint legacy route")
			if code=="luna_restore":
				hub.emit("luna_touch")
				await delay(.9)
				check(p.global_position.distance_to(source.global_position)<.05 and not p.is_frozen(),"saved personal Luna return survives cold restore and original return callback")
			check(Engine.time_scale==1.0 and not p._aether_time_stopped,"Luna callbacks never arm online Aether time stop")
	if multiplayer.is_server(): actions["1:"+str(serial)] = not failed
	else: action_ack.rpc_id(1,serial,not failed)

func storage_step(code: String, selected: int = 0) -> bool:
	sample_serial += 1
	var peers: Array = roster if selected==0 else [selected]
	for peer in peers:
		if peer==1: storage_action(code,origin_path,target_path,sample_serial)
		else: storage_action.rpc_id(peer,code,origin_path,target_path,sample_serial)
	check(await until(func():
		for peer in peers:
			if not actions.has(str(peer)+":"+str(sample_serial)):return false
		return true,15),"all storage action callbacks " + code)
	for peer in peers: check(actions.get(str(peer)+":"+str(sample_serial),false),"endpoint storage action " + code)
	return not failed

func run() -> void:
	roster=[1]+Array(multiplayer.get_peers())
	var cold := "--remote-aether-cold" in OS.get_cmdline_user_args()
	if cold:
		if not check(saves().load_slot(3),"cold four-person storage checkpoint accepted"):finish(false);return
		if not check(await until(func():return ready(ROOM),80),"cold party restored"):finish(false);return
		await all_action("freeze")
	else:
		if not check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL),"new isolated campaign"):finish(false);return
		if not check(await until(func():return ready(TUTORIAL),80),"initial checkpoint"):finish(false);return
		if not await enter(ROOM):finish(false);return
	var circles: Array=[]
	for n in get_tree().get_nodes_in_group("TransformationCircle"):
		if Util.World().is_ancestor_of(n):circles.append(str(Util.World().get_path_to(n)))
	if not check(circles.size()>=2,"authored circle anchors"):finish(false);return
	origin_path=circles[0];target_path=circles[1]
	await storage_step("setup")
	if not cold:
		await storage_step("seed")
		await storage_step("open",roster[1])
		await storage_step("clock")
		await storage_step("close",roster[1])
	await storage_step("open")
	await storage_step("clock")
	if not cold:await storage_step("deposit")
	await storage_step("verify")
	if not await save_group(4):finish(false);return # open but idle grid can safely save
	for holder in [1,roster[1]]:
		await storage_step("hold",holder)
		var previous_snapshot: String=saves()._read_body(4).snapshot_id
		var blocked: Array=[]
		saves().save(4,func(_header,error):blocked.assign([error]))
		check(await until(func():return not blocked.is_empty(),20) and str(blocked[0])!="","whole save rejects item held in external storage")
		print("AETHER_HELD_SAVE actor=",holder," result=",blocked)
		check(saves()._read_body(4).snapshot_id==previous_snapshot,"rejected held-item save preserves previous committed checkpoint")
		await storage_step("return_held",holder)

	await storage_step("close")
	if not cold:
		await storage_step("luna_seed")
		if not await save_group(3):finish(false);return
		if not await restore_group(3,ROOM):finish(false);return
		await all_action("freeze")
		await storage_step("setup")
	await storage_step("open")
	await storage_step("verify")
	await storage_step("withdraw")
	await storage_step("close")
	await storage_step("ordinary_inventory")
	await storage_step("luna_restore")
	finish(not failed)
