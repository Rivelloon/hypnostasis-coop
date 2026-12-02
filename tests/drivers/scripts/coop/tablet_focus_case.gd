extends "res://scripts/coop/full_campaign_material_fixture.gd"
## PRIVATE: actual apartment door and insertion callbacks. Map, tablets and
## nearby placement are explicit fixtures; never writes puzzle completion.
const APARTMENT := "res://scenes/apartment/apartment1.scn"
const DOOR := "ViewportContainer/Viewport/door304_pivot/door304"
var rows: Dictionary = {}
var done: Dictionary = {}
var focus_exits := 0

func on_unfocus() -> void:
	focus_exits += 1
	# Reentrant authored cleanup must not recurse or run twice.
	Util.Player().unfocus()

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	started = Time.get_ticks_msec()
	if not "--tablet-focus-test" in OS.get_cmdline_user_args(): set_process(false); return
	case_name = "tablet_focus"
	players = 3

func door() -> Node: return Util.World().get_node(DOOR)
func settled() -> bool:
	return ready(APARTMENT) and not saves().saving() and not saves().loading() and not saves()._inventory_busy() and session().get_node("SharedItems").ready_for_checkpoint()
func send(peer: int, action: String, arg: String = "") -> void:
	done.erase(peer)
	if peer == 1: act(action, arg)
	else: act.rpc_id(peer, action, arg)

@rpc("authority", "call_local", "reliable")
func act(action: String, arg: String) -> void:
	var p = Util.Player()
	match action:
		"equip":
			check(p.give_item("utility_flashlight"),"fixture flashlight supplied")
			check(p.give_item("weapon_knife"),"fixture knife supplied")
			for item in p.inventory_data.item_datas.values():
				if item.unique_name=="utility_flashlight": p.equip_equipment(item)
				if item.unique_name=="weapon_knife": p.equip_weapon(1,item,true)
			await delay(1.5)
			check(p.alive() and p.eye.visible and p.weapon!=null,"living player with visible equipment before insertion")
		"utility":
			var previous: bool = p.is_utility_on
			print("TABLET_UTILITY_BEFORE ",JSON.stringify({"on":previous,"equipment":str(p.equipment_slots_item_data[3]),"mode":p.process_mode,"ready":p._is_ready,"reading":p.is_reading_messages(),"focus":p.in_focus(),"weapon":str(p.weapon),"salt_autosave_enabled":TransformationCircle.SALT_AUTOSAVE_ENABLED}))
			var press=InputEventAction.new(); press.action="utility"; press.pressed=true
			Input.parse_input_event(press)
			for frame in range(4): await get_tree().process_frame
			var release=InputEventAction.new(); release.action="utility"; release.pressed=false
			Input.parse_input_event(release)
			for frame in range(2): await get_tree().process_frame
			print("TABLET_UTILITY_AFTER ",JSON.stringify({"on":p.is_utility_on,"equipment":str(p.equipment_slots_item_data[3]),"reading":p.is_reading_messages(),"focus":p.in_focus()}))
			check(p.is_utility_on!=previous,"actual utility input toggles equipment")
			check(p.eye.visible and p.flashlight.is_visible_in_tree()==p.is_utility_on,"light visibility matches active equipment after input")
			check(p.weapon!=null and p.weapon.is_visible_in_tree(),"equipped tool visible after focus completion")
		"lifecycle":
			var anchor = Node3D.new(); add_child(anchor)
			anchor.global_transform=p.cam.global_transform
			var before=p.cam.transform
			var count=focus_exits
			p.focus(anchor); p.focus(anchor)
			await delay(.2)
			check(p.in_focus() and not p.eye.visible,"valid focus retained; duplicate begin does not reset camera baseline")
			anchor.queue_free(); await delay(.3)
			check(not p.in_focus() and p.eye.visible and not p._focus_env_active and focus_exits==count+1,"removed anchor releases once including reentrant hook")
			check(p.cam.position.is_equal_approx(before.origin),"focus camera local position restored")
			p.unfocus(); check(focus_exits==count+1,"repeated end is harmless")
			var a=Node3D.new(); var b=Node3D.new(); add_child(a); add_child(b)
			a.global_transform=p.cam.global_transform; b.global_transform=a.global_transform
			p.focus(a); p.focus(b); a.queue_free(); await delay(.2)
			check(p._focus_object==b and not p.eye.visible,"old target removal cannot cancel replacement focus")
			# Independent ownership: focus cleanup must not clear a legitimate
			# freeze or an active multi-page reading state.
			p.freeze(); p.set_reading_messages(true)
			remove_child(b); await delay(.1)
			check(p.is_frozen() and p.is_reading_messages() and p.eye.visible,"detached focus preserves independent freeze and reading")
			p.set_reading_messages(false); p.unfreeze(); b.free(); await delay(.2)
		"give":
			check(p.give_item(arg), "fixture tablet supplied")
			await until(func(): return p.has_item(arg), 5)
		"insert":
			# Invoke the authored door semantic entry, retaining the safe spawn.
			# This fixture does not claim natural route or crosshair acquisition.
			print("TABLET_BEFORE ", JSON.stringify({"focus":door().lock.focus,"auto":door().lock.auto_interact,"ref":str(door().lock_focus_ref),"unlock_event":str(door().unlock_event)}))
			door().interact()
			print("TABLET_IMMEDIATE ",JSON.stringify({"focused":p.in_focus(),"eye_visible":p.eye.visible,"dead":p._dead,"focus_ref":str(door().lock_focus_ref.get_path()) if is_instance_valid(door().lock_focus_ref) else "deleted"}))
			await delay(1)
		"leave":
			# The same authored use route as pressing E while focused.
			p._use()
			await delay(.25)
		"inspect":
			var row = {"locked":door().is_locked,"focused":p.in_focus(),"focus_valid":is_instance_valid(p._focus_object),"eye_visible":p.eye.visible,"focus_env":p._focus_env_active,"dead":p._dead,"frozen":p.is_frozen(),"reading":p.is_reading_messages(),"cam_current":p.cam.current,"inventory":p._is_inventory_open(),"tablets":item_count("small_tablet_rabbit")+item_count("small_tablet_bear")+item_count("small_tablet_corvid")}
			if multiplayer.is_server(): rows[1] = row
			else: report_state.rpc_id(1,row)
	if multiplayer.is_server(): done[1] = true
	else: report_done.rpc_id(1)

@rpc("any_peer", "call_remote", "reliable")
func report_done() -> void: done[multiplayer.get_remote_sender_id()] = true
@rpc("any_peer", "call_remote", "reliable")
func report_state(row: Dictionary) -> void: rows[multiplayer.get_remote_sender_id()] = row

func step(peer: int, action: String, arg: String = "") -> bool:
	send(peer,action,arg)
	return check(await until(func():return done.has(peer),8), action + " completes")
func gather(label: String) -> bool:
	rows.clear()
	for peer in roster: send(peer,"inspect")
	var ok = await until(func():return rows.size()==players,5)
	print("TABLET_STATE ", label, " ", JSON.stringify(rows))
	return check(ok,"all endpoint states "+label)

func run() -> void:
	roster=[1]
	for peer in multiplayer.get_peers(): roster.append(peer)
	if "--tablet-focus-cold" in OS.get_cmdline_user_args():
		var cold_body: Dictionary = preload("res://scripts/coop/checkpoint_store.gd").read_one(saves().mp_path(2))
		print("COLD_DIAGNOSTIC ", JSON.stringify({"body_valid":saves()._valid_body(cold_body),"saved_version":cold_body.get("game_version"),"version":FS.get_version_tag(),"host":saves()._is_host(),"saving":saves().saving(),"loading":saves().loading(),"travel":saves()._travel_busy(true),"transition":str(session().get("_net_transition")),"barrier":saves()._barrier_waiting(),"player_ids":saves()._peer_ids}))
		if not check(saves().load_slot(2),"old-product unlocked checkpoint accepted"):finish(false);return
		if not check(await until(settled,80),"old-product three players cold restored"):finish(false);return
		await gather("old_product_cold")
		for row in rows.values():check(not row.locked and not row.focused and row.eye_visible and not row.dead and row.tablets==0,"old unlocked save keeps progress and restores presentation")
		for peer in roster:
			await step(peer,"equip")
			await step(peer,"utility")
		finish(not failed);return
	if not check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL),"new campaign"): finish(false); return
	if not check(await until(func():return ready(TUTORIAL),80),"initial checkpoint"): finish(false); return
	_fixture_entry.rpc(APARTMENT)
	if not check(await until(settled,80),"apartment ready"): finish(false); return
	for peer in roster:
		if not await step(peer,"equip"): finish(false); return
	if not await save_group(1): finish(false); return
	for final_peer in [roster[2],1]:
		if final_peer==1:
			if not await restore_group(1,APARTMENT): finish(false); return
			if not check(await until(settled,30),"restored reward generation"): finish(false); return
		var order: Array = roster.duplicate(); order.erase(final_peer); order.append(final_peer)
		var items=["small_tablet_rabbit","small_tablet_corvid","small_tablet_bear"]
		for i in range(3):
			if not await step(order[i],"give",items[i]): finish(false); return
			await delay(.3)
			if not await step(order[i],"insert"): finish(false); return
			if i<2:
				if not await step(order[i],"leave"): finish(false); return
		await gather("final_insert_"+str(final_peer))
		for row in rows.values(): check(not row.locked,"door unlocked on all peers")
		for row in rows.values(): check(row.eye_visible and not row.focus_env and not row.dead,"completed focus restores held models and lights")
		await step(final_peer,"utility")
		# Try exiting normally too; a deleted target must never trap controls.
		if rows[final_peer].focused:
			await step(final_peer,"leave")
		await gather("after_exit_"+str(final_peer))
		for row in rows.values(): check(not row.focused and not row.frozen and not row.reading and row.cam_current and row.tablets==0,"controls released, tablets consumed once")
		if failed: finish(false); return
		if not await save_group(2): finish(false); return
		if not await restore_group(2,APARTMENT): finish(false); return
		if not check(await until(settled,30),"unlocked save restored"): finish(false); return
		await gather("restored_unlocked")
		for row in rows.values(): check(not row.locked and not row.focused and row.tablets==0,"unlocked checkpoint without stale focus or refunds")
	for peer in roster:
		if not await step(peer,"lifecycle"): finish(false); return
	finish(not failed)
