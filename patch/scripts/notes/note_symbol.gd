extends Note

@export var symbol: TransformationCircle.Symbol

func interact():
	var presenter = get_node_or_null("/root/MPSession/TutorialPresenter")
	if presenter != null and presenter.share_symbol(self): return
	var symbol_key: String = TransformationCircle.Symbol.keys()[symbol].to_lower()
	var symbol_name: String = L10n.tr_msg("tc_symbol_name_" + symbol_key)
	if Util.Player().alchemy_symbols.has(symbol):
		var font_size: float = max(25, 30 * Util.get_ui_scaling_factor())
		var icon_tag: String = "[color=#FF0000][img=" + str(font_size) + "]res://resources/textures/alchemy/symbol_" + symbol_key + ".png[/img] " + symbol_name + "[/color]"
		Util.simple_message(L10n.tr_msg("tc_discovered_already") % icon_tag)
		return
	Util.play_sound(pickup_sound)
	Util.Player().add_symbol(symbol)
	Util.Player().freeze()
	Util.Player().hud.flash_symbol(symbol, func():
		Util.Player().hud.flash_symbol_tree(symbol, func():
			Util.Player().unfreeze()
			var font_size: float = max(25, 30 * Util.get_ui_scaling_factor())
			var icon_tag: String = "[color=#FF0000][img=" + str(font_size) + "]res://resources/textures/alchemy/symbol_" + symbol_key + ".png[/img] " + symbol_name + "[/color]"
			var messages: Array[String] = [L10n.tr_msg("tc_discovered") % icon_tag, L10n.tr_msg("tc_discovered_learned")]
			Util.multiple_messages(messages)
		)
	)
