extends "res://scripts/coop/party_loot_case.gd"
## Four real LAN participants, original corpse prompt, altar, and inventory menus.
const GUN := "weapon_g17"
const MELEE := "weapon_mallet"
const VEST := "body_kevlar_vest"
const RING := "accessory_basalt_ring"

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	started = Time.get_ticks_msec()
	if "--equipment-gifts-four" not in OS.get_cmdline_user_args():
		set_process(false)
		return
	players = 4
	case_name = "equipment-gifts"
	sample_items.append_array([GUN, MELEE, VEST, RING])

@rpc("authority", "call_local", "reliable")
func menu_gift(to: int, name_id: String, from_slot: bool) -> void:
	var p := Util.Player()
	var item: InventoryItemData
	for candidate in p.inventory_data.item_datas.values():
		if candidate.unique_name == name_id:
			item = candidate
			break
	if not check(item != null, "sender has " + name_id): return
	clear_dialogue()
	if not p.inventory_viewport.visible:
		p.inventory_viewport.show()
		p.toggle_inventory.emit()
	var right := InputEventMouseButton.new()
	right.button_index = MOUSE_BUTTON_RIGHT
	right.pressed = true
	if from_slot:
		var callback: String
		if item is InventoryItemDataWeapon:
			callback = "_on_weapon_slot%d_gui_input" % item.equip_slot
		else:
			callback = ["", "_on_equipment_head_gui_input", "_on_equipment_body_gui_input", "_on_equipment_accessory_gui_input", "_on_equipment_utility_gui_input"][item.equip_slot]
		var clicked := false
		for connection in p.inventory.get_incoming_connections():
			if connection.callable.get_method() == callback and connection.signal.get_name() == &"gui_input":
				connection.signal.emit(right)
				clicked = true
				break
		if not check(clicked, "right-click connected equipped slot " + name_id): return
	else:
		p.inventory_data.inventory_item_clicked.emit(p.inventory_data, item.get_instance_id(), MOUSE_BUTTON_RIGHT)
	var menu = p.inventory_control.item_menu
	if not check(is_instance_valid(menu) and menu.get("give_menu") != null and menu.item_data == item, "original item menu owns selected " + name_id): return
	var give_index := -1
	for index in menu.item_menu.item_count:
		if menu.item_menu.get_item_text(index) == "Give": give_index = index
	if not check(give_index >= 0, "give row available for " + name_id): return
	menu.item_menu.item_clicked.emit(give_index, Vector2.ZERO, MOUSE_BUTTON_LEFT)
	for index in menu._targets.size():
		if menu._targets[index].id == to:
			menu.give_menu.item_clicked.emit(index, Vector2.ZERO, MOUSE_BUTTON_LEFT)
			p.force_close_inventory()
			return
	check(false, "receiver listed in menu")

func hand_over(sender: int, receiver: int, name_id: String, from_slot: bool) -> void:
	if sender == 1: menu_gift(receiver, name_id, from_slot)
	else: menu_gift.rpc_id(sender, receiver, name_id, from_slot)
	await delay(1)
	check(await until(func(): return not gifts().is_busy(), 15), "handoff completes " + name_id)

func item_row(state: Dictionary, peer: int, name_id: String) -> Dictionary:
	for entry in state[peer].items:
		if entry.item == name_id: return entry
	return {}

@rpc("authority", "call_local", "reliable")
func spare_pistol() -> void:
	var p := Util.Player()
	p.give_item(GUN)
	for item in p.inventory_data.item_datas.values():
		if item.unique_name == GUN:
			item.clip_size = 3

func check_two_pistols(state: Dictionary, peer: int) -> void:
	var magazines := []
	for row in state[peer].items:
		if row.item == GUN: magazines.append(int(row.packed.props.clip_size))
	magazines.sort()
	check(magazines == [3, 7] and state[peer].weapon_slots.count(GUN) == 1, "both magazines retained with only one G17 in the loadout")

@rpc("authority", "call_remote", "reliable")
func restore_travel_inventory() -> void:
	# Exercise normal travel's cache writer and the original engine's reader.
	# Keep the four peers in the tutorial, so no forced-map shortcut is needed.
	Util.save_transition_player_state()
	FS.load_player_state()

func run() -> void:
	roster = [1]
	roster.append_array(multiplayer.get_peers())
	if not check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL), "start original campaign"): finish(false); return
	if not check(await until(quiet, 85), "first common checkpoint ready"): finish(false); return
	var ok := await equipment_case()
	finish(ok and not failed)

func equipment_case() -> bool:
	var owner: int = roster[1]
	var looter := 1
	var tailor: int = roster[2]
	var jeweler: int = roster[3]
	op.rpc("dismiss")
	tell(owner, "equipped_weapon_fixture")
	await delay(0.5)
	if not await make_dead(owner): return false
	tell(looter, "near_peer", owner)
	await delay(0.6)
	tell(looter, "search", owner)
	await delay(0.6)
	var opened := await capture("search_equipped_gun")
	var listed: Dictionary = {}
	for row in opened[looter].search_rows:
		if row.item == GUN: listed = row
	if not check(not listed.is_empty(), "loaded G17 present in real corpse menu"): return false
	for i in gifts()._corpse_rows.size():
		if gifts()._corpse_rows[i].uuid == listed.uuid:
			# The corpse fixture contains one weapon and no more than one menu page.
			tell(looter, "take", {"owner":owner, "uuid":listed.uuid, "hash":listed.hash})
			break
	await delay(1.2)
	act.rpc("clear")
	var taken := await capture("loaded_gun_transferred")
	if not check(taken[owner].counts[GUN] == 0 and taken[looter].counts[GUN] == 1, "exactly one gun moved from dead owner"): return false
	if not await save_at_altar(looter, 2): return false
	if not check(await until(func():return gifts()._ready_peers.size() == players, 12), "all revived gift endpoints ready"): return false
	send(owner, "fill")
	await delay(0.5)
	await hand_over(looter, owner, GUN, false)
	var full := await capture("living_owner_full")
	if not check(full[owner].counts[GUN] == 0 and full[looter].counts[GUN] == 1 and GUN in full[looter].weapon_slots, "full bag refunds equipped corpse gun to same living sender"): return false
	send(owner, "room")
	await delay(0.4)
	await hand_over(looter, owner, GUN, true)
	var returned := await capture("gun_returned_to_owner")
	if not check(returned[owner].counts[GUN] == 1 and returned[looter].counts[GUN] == 0 and GUN not in returned[looter].weapon_slots, "real worn-slot menu returns gun after resurrection"): return false
	var gun: Dictionary = item_row(returned, owner, GUN).packed.props
	check(gun.clip_size == 7 and gun.attachments[0] == "attachment_laser_sight", "magazine and mounted laser survive corpse, checkpoint and return")
	spare_pistol()
	await hand_over(looter, owner, GUN, false)
	check_two_pistols(await capture("second_loaded_pistol"), owner)
	send(looter, "add", MELEE)
	send(tailor, "add", VEST)
	send(jeweler, "add", RING)
	await delay(0.5)
	await hand_over(looter, owner, MELEE, false)
	await hand_over(tailor, jeweler, VEST, true)
	await hand_over(jeweler, looter, RING, true)
	var after := await capture("all_equipment_returned")
	check(after[owner].counts[MELEE] == 1 and after[looter].counts[MELEE] == 0, "melee weapon changes hands")
	check(after[jeweler].counts[VEST] == 1 and after[tailor].counts[VEST] == 0, "worn armour changes hands")
	check(after[looter].counts[RING] == 1 and after[jeweler].counts[RING] == 0, "worn ring changes hands")
	if not await save_group(3): return false
	if not await restore_group(3, TUTORIAL): return false
	var saved := await capture("equipment_after_reload")
	check_two_pistols(saved, owner)
	restore_travel_inventory.rpc_id(owner)
	await delay(0.4)
	var travel := await capture("equipment_after_travel_state")
	check_two_pistols(travel, owner)
	for entry in travel[owner].items:
		if entry.item == GUN:
			check((entry.packed.props.attachments[0] == "attachment_laser_sight") == (int(entry.packed.props.clip_size) == 7), "each travelling pistol retains its own attachments")
	for peer in roster:
		for gear in [GUN, MELEE, VEST, RING]:
			check(after[peer].counts[gear] == saved[peer].counts[gear], "checkpoint retains holder " + gear)
	return not failed
