extends "res://scripts/vgui/inventory/inventory_player.gd"

func _symbol_upgrade_line(symbol: TransformationCircle.Symbol) -> String:
	var session = get_node_or_null("/root/MPSession")
	if symbol == TransformationCircle.Symbol.AETHER and session != null and session.is_online() and Util.Player().get_symbol_level(symbol) >= Util.Player().AETHER_TIME_STOP_UPGRADE_LEVEL:
		return "多人模式不启用背包时停；以太的其他效果不变。" if TranslationServer.get_locale().begins_with("zh") else "Inventory time stop is disabled in co-op. Other Aether effects are unchanged."
	return super(symbol)
