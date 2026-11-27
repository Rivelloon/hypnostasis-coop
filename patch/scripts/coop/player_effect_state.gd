extends RefCounted
## Personal checkpoint state. Never broadcast these timers as world state.
## Older saves omit this extension and use the original fresh-player defaults.
const TIMERS = {
	"_sanity_decrease_cooldown": 0.0,
	"_psychosis_wearoff_timer": 0.0, # Resolved from the original constant below.
	"_psychosis_apply_timer": 0.0,
	"_nootropics_wear_off_timer": 0.0,
	"_sulfur_cloak_invuln_time": 0.0,
	"_infused_gauze_regen_timer": 0.0,
	"_infused_gauze_regen_cooldown": 0.0,
	"_infused_gauze_regen_tick": 1.0,
}

static func online(p: Node) -> bool:
	var session = p.get_node_or_null("/root/MPSession")
	return session != null and session.is_online()

static func capture(p: Node) -> Dictionary:
	var data = {"version": 1, "psychosis": p._psychosis_level, "depression": p._is_depressed, "immunity": {}}
	for key in TIMERS: data[key] = p.get(key)
	for ailment in p._ailment_immunity:
		data.immunity[str(ailment)] = p._ailment_immunity[ailment]
	return data

static func number(value: Variant, fallback: float) -> float:
	if not (value is int or value is float) or not is_finite(float(value)): return fallback
	return clampf(float(value), 0.0, 3600.0)

static func restore(p: Node, value: Variant) -> void:
	var data: Dictionary = value if value is Dictionary and value.get("version") == 1 else {}
	for key in TIMERS:
		var fallback: float = p.PSYCHOSIS_WEAROFF_INTERVAL if key == "_psychosis_wearoff_timer" else TIMERS[key]
		if key == "_psychosis_apply_timer": fallback = p.PSYCHOSIS_APPLY_COOLDOWN
		p.set(key, number(data.get(key), fallback))
	p._psychosis_level = clampi(int(number(data.get("psychosis"), 0.0)), 0, p.PSYCHOSIS_MAX_LEVEL)
	p.hud.set_status_effect(G.StatusEffect.PSYCHOSIS, p._psychosis_level > 0)
	# Restore exact state, not a fresh application roll against equipment or
	# immunity left over from the future being rewound.
	p._is_affected_by_nootropics_shot = p._nootropics_wear_off_timer > 0
	p.hud.set_status_effect(G.StatusEffect.SHOT_NOOTROPICS, p._is_affected_by_nootropics_shot)
	p._is_depressed = data.get("depression", false) == true
	p.hud.set_status_effect(G.StatusEffect.DEPRESSION, p._is_depressed)
	if p._is_depressed: p.hud.whiteout_status_bars()
	else: p.hud.clear_status_bars_whiteout()
	p._ailment_immunity.clear()
	var immunity: Variant = data.get("immunity", {})
	if immunity is Dictionary:
		for key in immunity:
			if not str(key).is_valid_int(): continue
			var ailment: int = int(key)
			if not ailment in G.StatusEffect.values(): continue
			var remaining = number(immunity[key], 0.0)
			if remaining > 0: p._ailment_immunity[ailment] = remaining
	# Screen-only phenomena are regenerated from the restored personal sanity.
	p._text_glitch_active = false
	p._text_glitch_timer = 0.0
	p._inventory_open_duration = 0.0
	for effect in p.hallucination_effects: effect.hide()
