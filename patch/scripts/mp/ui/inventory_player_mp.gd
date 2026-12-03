extends "res://scripts/vgui/inventory/inventory_player.gd"

func _symbol_upgrade_line(symbol: TransformationCircle.Symbol) -> String:
	var session = get_node_or_null("/root/MPSession")
	if symbol == TransformationCircle.Symbol.AETHER and session != null and session.is_online() and Util.Player().get_symbol_level(symbol) >= Util.Player().AETHER_TIME_STOP_UPGRADE_LEVEL:
		return "多人模式不启用背包时停；以太的其他效果不变。" if TranslationServer.get_locale().begins_with("zh") else "Inventory time stop is disabled in co-op. Other Aether effects are unchanged."
	return super(symbol)

# Worn head/body/accessory items have no grid cell; accept right-click on
# the original equipment slot and reuse the ordinary inventory context menu.
func _open_equipped_menu(event: InputEvent, item: InventoryItemData) -> bool:
	if not event is InputEventMouseButton or not event.pressed or event.button_index != MOUSE_BUTTON_RIGHT or item == null:
		return false
	var session := get_node_or_null("/root/MPSession")
	var p := Util.Player()
	if session == null or not session.is_online() or p.inventory_control.grabbed_item_data != null:
		return false
	var uuid := item.get_instance_id()
	if p.inventory_data.item_datas.get(uuid) != item:
		return false
	p.inventory_control.on_inventory_item_clicked(p.inventory_data, uuid, MOUSE_BUTTON_RIGHT)
	accept_event()
	return true

func _on_weapon_slot1_gui_input(event: InputEvent) -> void:
	if not _open_equipped_menu(event, weapon_item_datas[0]):
		super(event)

func _on_weapon_slot2_gui_input(event: InputEvent) -> void:
	if not _open_equipped_menu(event, weapon_item_datas[1]):
		super(event)

func _on_weapon_slot3_gui_input(event: InputEvent) -> void:
	if not _open_equipped_menu(event, weapon_item_datas[2]):
		super(event)

func _on_equipment_head_gui_input(event: InputEvent) -> void:
	if not _open_equipped_menu(event, equipment_item_datas[0]):
		super(event)

func _on_equipment_body_gui_input(event: InputEvent) -> void:
	if not _open_equipped_menu(event, equipment_item_datas[1]):
		super(event)

func _on_equipment_accessory_gui_input(event: InputEvent) -> void:
	if not _open_equipped_menu(event, equipment_item_datas[2]):
		super(event)

func _on_equipment_utility_gui_input(event: InputEvent) -> void:
	if not _open_equipped_menu(event, equipment_item_datas[3]):
		super(event)
