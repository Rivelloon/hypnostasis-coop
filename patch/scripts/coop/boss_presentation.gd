extends RefCounted
## Presentation only: never call damage, die, stage transitions or reward code.
const Identity = preload("res://scripts/coop/source_identity.gd")
const GROUP := "CoopBossPresentation"
const TYPES := {
	"abomination": ["Abomination", 0],
	"butcher_rabbit": ["Rabbit", 0],
	"butcher": ["Bear", 1],
	"butcher_frog": ["Frog", 2],
	"dark_beast": ["Dark Beast", 0],
	"masked_wrath": ["Wrath", 0],
	"surgeon": ["Surgeon", 0],
	"vicar": ["Vicar", 0],
}

static func kind(npc: Node) -> String:
	for type in TYPES:
		if Identity.has(npc, "res://scripts/npc/" + type + ".gd"): return type
	return ""

static func refresh(npc: Node, activate: bool = false) -> bool:
	var type := kind(npc)
	if type == "": return false
	if not npc.is_inside_tree() or not is_instance_valid(Util.World()) or not Util.World().is_ancestor_of(npc): return true
	var hud = Util.HUD()
	if not is_instance_valid(hud) or not is_instance_valid(hud.boss_healthbar): return true
	var trio := type in ["butcher", "butcher_rabbit", "butcher_frog"]
	if (trio or type == "masked_wrath") and not npc.in_boss_arena: return true
	if type == "surgeon" and not npc.should_use_health_bar: return true
	var names: Array[String] = [str(TYPES[type][0])]
	if trio: names.assign(["Rabbit", "Bear", "Frog"])
	elif type == "masked_wrath" and npc._is_stage_two: names.assign(["Archangel"])
	var bar = hud.boss_healthbar
	# Only an explicit authored engagement/snapshot may show a new encounter.
	if activate and not npc.dead() and npc.alive():
		if not bar.visible or bar.boss_name[0] != names[0] or bar.health_bar_count != names.size():
			hud.enable_boss_healthbar(true, names)
	var owns: bool = bar.health_bar_count == names.size() and bar.boss_name[0] == names[0]
	if type == "masked_wrath": owns = bar.health_bar_count == 1 and bar.boss_name[0] in ["Wrath", "Archangel"]
	if not owns: return true
	if trio:
		# initialize() resets all three bars: restore every known sibling, including
		# those already dead, when a surviving boss sends its bar snapshot.
		for network in npc.get_tree().get_nodes_in_group(GROUP):
			var other = network.npc
			if not is_instance_valid(other) or not Util.World().is_ancestor_of(other): continue
			var other_type := kind(other)
			if other_type not in ["butcher", "butcher_rabbit", "butcher_frog"] or not other.in_boss_arena: continue
			_set_health(hud, other, int(TYPES[other_type][1]))
		if bar.value[0] <= 0 and bar.value[1] <= 0 and bar.value[2] <= 0: bar.hide()
	else:
		_set_health(hud, npc, 0)
		if npc.dead(): bar.hide()
	return true

static func _set_health(hud: Node, npc: Node, index: int) -> void:
	# Authored save restoration can retain positive internal health on a corpse.
	var health: float = 0.0 if npc.dead() else maxf(0.0, float(npc._health))
	hud.set_boss_health(health, maxf(1.0, float(npc.get_max_health())), index)
	if health <= 0: hud.boss_healthbar.health_bars[index].hide()
	else: hud.boss_healthbar.health_bars[index].show()
