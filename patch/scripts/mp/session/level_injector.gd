







extends Node

const MPScripts: = preload("res://scripts/mp/session/mp_scripts.gd")

const SYNC_NODES: = {
	"CoopEnemyPressure": "res://scripts/coop/enemy_pressure.gd",
	"NetPickups": "res://scripts/mp/world/net_pickups.gd", 
	"NetThrowables": "res://scripts/mp/world/net_throwables.gd", 
	"NetWeapons": "res://scripts/mp/world/net_weapons.gd", 
	"NetWorldState": "res://scripts/mp/world/net_world_state.gd", 
	"NetSounds": "res://scripts/mp/world/net_sounds.gd", 
}

const SWAPS: = {
	"res://scripts/props/prop_vending_machine.gd":"res://scripts/coop/personal_vending.gd",
	"res://scripts/props/prop_alchemy_resource.gd":"res://scripts/coop/personal_alchemy_resource.gd",
	"res://scripts/dark_orb.gd": "res://scripts/coop/personal_dark_orb.gd",
	"res://scripts/npc/anemone.gd": "res://scripts/mp/npc/anemone_hand_coop.gd",
	"res://scripts/npc/hanged.gd": "res://scripts/mp/npc/hanged_ambush_coop.gd",
	"res://scripts/npc/abomination.gd": "res://scripts/mp/npc/abomination_tentacles_coop.gd",
	"res://scripts/npc/cultist_blood_eye.gd": "res://scripts/mp/npc/blood_eye_target_coop.gd",
	"res://scripts/npc/projectile/projectile_hollow_orb.gd": "res://scripts/mp/npc/hollow_orb_target_coop.gd",
	"res://entities/npc/negative2.gd": "res://scripts/mp/npc/negative2_coop.gd",
	"res://scripts/npc/torcher.gd": "res://scripts/mp/npc/torcher_coop.gd",
	"res://scripts/npc/froggy.gd": "res://scripts/mp/npc/froggy_coop.gd",
	"res://scripts/npc/projectile/projectile_rupture_spit.gd": "res://scripts/mp/npc/projectile_rupture_spit_coop.gd",
	"res://scripts/npc/giant.gd": "res://scripts/mp/npc/giant_coop.gd",
	"res://scripts/npc/masked_jester.gd": "res://scripts/mp/npc/masked_jester_coop.gd",
	"res://scripts/props/prop_lighthouse_seed.gd": "res://scripts/mp/world/prop_lighthouse_seed_mp.gd",
	"res://scripts/npc/cultist_acolyte.gd": "res://scripts/mp/world/cultist_acolyte_mp.gd",
	"res://scripts/npc/masked_servant.gd": "res://scripts/mp/world/masked_servant_mp.gd",
	"res://scripts/npc/masked_sorrow.gd": "res://scripts/mp/world/masked_sorrow_mp.gd",
	"res://scripts/npc/masked_fear.gd": "res://scripts/mp/world/masked_fear_mp.gd",
	"res://scripts/npc/masked_wrath.gd": "res://scripts/mp/world/venue_wrath_mp.gd",
	"res://scripts/props/prop_puzzle_psyche.gd": "res://scripts/mp/world/prop_puzzle_psyche_mp.gd",
	"res://scripts/props/prop_contraption_occult_spin.gd": "res://scripts/mp/world/prop_contraption_occult_spin_mp.gd",
	"res://scripts/sequence/sequence_chapel.gd": "res://scripts/mp/world/sequence_chapel_mp.gd",
	"res://scripts/props/prop_incense.gd": "res://scripts/mp/world/prop_incense_mp.gd",
	"res://scripts/puzzle_incense.gd": "res://scripts/mp/world/puzzle_incense_mp.gd",
	"res://scripts/props/prop_vertical_platform.gd": "res://scripts/mp/world/prop_vertical_platform_mp.gd",
	"res://scripts/props/prop_puzzle_stele_control.gd": "res://scripts/mp/world/prop_puzzle_stele_control_mp.gd",
	"res://scripts/props/prop_puzzle_stele.gd": "res://scripts/mp/world/prop_puzzle_stele_mp.gd",
	"res://scripts/valve_control.gd": "res://scripts/mp/world/valve_control_mp.gd",
	"res://scripts/props/prop_antique_chest.gd": "res://scripts/mp/world/prop_antique_chest_mp.gd",
	"res://scripts/props/prop_alchemy_altar.gd": "res://scripts/mp/world/prop_alchemy_altar_mp.gd",
	"res://scripts/props/prop_water_level_machine.gd": "res://scripts/mp/world/prop_water_level_machine_mp.gd",
	"res://scripts/sequence/sequence_abyss_truth.gd": "res://scripts/mp/world/sequence_abyss_truth_mp.gd",
	"res://scripts/props/prop_laptop.gd": "res://scripts/mp/world/prop_laptop_mp.gd",
	"res://scripts/sequence/sequence_blame.gd": "res://scripts/mp/world/sequence_blame_mp.gd",
	"res://scripts/pickup.gd": "res://scripts/mp/world/pickup_mp.gd", 
	"res://scripts/breakable.gd": "res://scripts/mp/world/breakable_mp.gd", 
	"res://scripts/breakable_static.gd": "res://scripts/mp/world/breakable_static_mp.gd", 
	"res://scripts/transformation_circle.gd": "res://scripts/mp/world/transformation_circle_mp.gd", 
	"res://scripts/puzzle_stasis.gd": "res://scripts/mp/world/puzzle_stasis_mp.gd", 
	"res://scripts/props/prop_elevator.gd": "res://scripts/mp/world/elevator_mp.gd", 
	"res://scripts/door_transform.gd": "res://scripts/mp/world/door_transform_mp.gd", 
	"res://scripts/door_double.gd": "res://scripts/mp/world/door_double_mp.gd", 
	"res://scripts/lock_card_reader.gd": "res://scripts/mp/world/lock_card_reader_mp.gd", 
	"res://scripts/triggers/trigger_button_toggle.gd": "res://scripts/mp/world/trigger_button_toggle_mp.gd", 
	"res://scripts/props/prop_tv.gd": "res://scripts/mp/world/prop_tv_mp.gd", 
	"res://scripts/props/iron_maiden.gd": "res://scripts/mp/world/iron_maiden_mp.gd", 
	"res://scripts/props/prop_bhop_rock.gd": "res://scripts/mp/world/prop_bhop_rock_mp.gd", 
	"res://scripts/props/prop_balloon.gd": "res://scripts/mp/world/prop_balloon_mp.gd", 
	"res://scripts/props/prop_parking_generator.gd": "res://scripts/mp/world/prop_parking_generator_mp.gd", 
	"res://scripts/props/prop_parking_spikes.gd": "res://scripts/mp/world/prop_parking_spikes_mp.gd", 

	"res://scripts/props/prop_membrane_block_core.gd": "res://scripts/mp/world/prop_membrane_block_core_mp.gd", 

	"res://scripts/npc/stasis.gd": "res://scripts/mp/world/stasis_mp.gd", 
	"res://scripts/npc/stasis_trap.gd": "res://scripts/mp/world/stasis_trap_coop.gd",

	"res://scripts/props/prop_offering_altar.gd": "res://scripts/mp/world/prop_offering_altar_mp.gd", 

	"res://scripts/sequence/sequence_slaughter_memories.gd": "res://scripts/mp/world/sequence_slaughter_memories_mp.gd", 

	"res://scripts/triggers/trigger_button.gd": "res://scripts/mp/world/trigger_button_mp.gd", 

	"res://scripts/door_teleport.gd": "res://scripts/mp/world/door_teleport_mp.gd", 
	"res://scripts/door_greed.gd": "res://scripts/mp/world/door_greed_mp.gd", 
	"res://scripts/door_teleport_owl.gd": "res://scripts/mp/world/door_teleport_owl_mp.gd", 
	"res://scripts/door_teleport_void.gd": "res://scripts/mp/world/door_teleport_void_mp.gd", 

	"res://scripts/vgui/saving/save_menu.gd": "res://scripts/mp/ui/save_menu_mp.gd", 
	"res://scripts/vgui/saving/save_slot.gd": "res://scripts/mp/ui/save_slot_mp.gd", 
	"res://scripts/vgui/saving/load_menu.gd": "res://scripts/mp/ui/load_menu_mp.gd", 
	"res://scripts/vgui/saving/load_override_menu.gd": "res://scripts/mp/ui/load_override_menu_mp.gd", 
}




const PULL_TRIGGER_SCRIPT: = "res://scripts/mp/world/trigger_area_pull_mp.gd"
const PULL_TRIGGERS: = {

	"res://scenes/parking_lot/parking_lot3.scn": ["TriggerAreaWallup"], 

	"res://scenes/mp/mp_level_test.tscn": ["TriggerAreaPullTest"], 
}

var _level: Node
var _swapped: = 0





const UI_SWAPS: = [
	"res://scripts/vgui/saving/save_menu.gd", 
	"res://scripts/vgui/saving/save_slot.gd", 
	"res://scripts/vgui/saving/load_menu.gd", 
	"res://scripts/vgui/saving/load_override_menu.gd", 
]

func _ready() -> void :
	get_tree().node_added.connect(_on_node_added)
	_swap_running_level_ui.call_deferred()

func _swap_running_level_ui() -> void :
	var level: = get_tree().current_scene
	if level == null or level == _level:
		return
	var n: = 0
	for c in level.find_children("*", "Control", true, false):
		var s: Script = c.get_script()
		if s and s.resource_path in UI_SWAPS:
			MPScripts.swap_script(c, load(SWAPS[s.resource_path]))
			n += 1
	print("LevelInjector: %d save/load screen scripts swapped in the running %s" % [n, level.scene_file_path.get_file()])


	if _level == null and level is Scene:
		_level = level




const ANYWHERE_SWAPS: = {
	"res://scripts/vgui/inventory/inventory_player.gd": "res://scripts/mp/ui/inventory_player_mp.gd",
	"res://scripts/vgui/inventory/inventory_item_menu.gd": "res://scripts/mp/ui/inventory_item_menu_mp.gd", 
	"res://scripts/vgui/inventory/inventory_control.gd": "res://scripts/mp/ui/inventory_control_mp.gd", 
}

func _on_node_added(n: Node) -> void :
	var s: Script = n.get_script()
	if s and ANYWHERE_SWAPS.has(s.resource_path) and not n.is_node_ready():
		MPScripts.swap_script(n, load(ANYWHERE_SWAPS[s.resource_path]))
		return
	if n.get_parent() == get_tree().root:
		if n is Scene:
			_level = n
			_swapped = 0
			_add_sync_nodes(n)
			n.ready.connect( func(): print("LevelInjector: %s ready, %d scripts swapped" % [n.scene_file_path.get_file(), _swapped]), CONNECT_ONE_SHOT)
		return
	if _level == null or n.is_node_ready() or not _level.is_ancestor_of(n):
		return
	var mp: = _mp_script_for(n)
	if mp:
		MPScripts.swap_script(n, mp)
		_swapped += 1

func _mp_script_for(n: Node) -> Script:
	var s: Script = n.get_script()
	if n.has_meta("mp_id") and n.has_meta("mp_net"):
		var source = n.get_meta("mp_net")
		if source.online() and preload("res://scripts/coop/source_identity.gd").has(source.npc, "res://scripts/mp/npc/vicar_mp.gd"):
			match n.scene_file_path:
				"res://entities/npc/projectile/projectile_cultist_swarm.tscn":
					return preload("res://scripts/mp/npc/vicar_swarm_coop.gd")
				"res://entities/npc/projectile/projectile_cultist_flame.tscn", "res://entities/npc/projectile/projectile_cultist_black_spiral.tscn":
					return preload("res://scripts/mp/npc/vicar_bolt_coop.gd")
	if n.has_meta("mp_net") and n.scene_file_path in ["res://entities/npc/projectile/projectile_dysmorphia_spit.tscn", "res://entities/npc/projectile/projectile_stasis_spit.tscn"]:
		return load("res://scripts/mp/npc/direct_spit_coop.gd")
	if n.scene_file_path == "res://entities/npc/projectile/projectile_frog_spit_large.tscn" and n.has_meta("mp_net"):
		return load("res://scripts/mp/npc/frog_spit_coop.gd")
	# Only the authored cave1 introduction. EventProperties adds its plain
	# targets to Persist at ready time, so handle those before the null guard.
	if _level.scene_file_path == "res://scenes/cave/cave1.tscn":
		var intro_path := String(_level.get_path_to(n))
		if s == null and n is Node3D and intro_path in ["NPCs/cultists_squad", "ViewportContainer/Viewport/crane"]:
			return load("res://scripts/mp/world/cave1_intro_spatial_mp.gd")
		if s != null:
			if intro_path == "NPCs/TriggerArea" and s.resource_path == "res://scripts/triggers/trigger_area.gd":
				return load("res://scripts/mp/world/cave1_intro_trigger_mp.gd")
			if intro_path == "NPCs/AnimationPlayerFall" and s.resource_path == "res://scripts/animation_player_dynamic.gd":
				return load("res://scripts/mp/world/cave1_intro_fall_mp.gd")
			if intro_path == "NPCs/dolores" and s.resource_path == "res://scripts/npc/dolores.gd":
				return load("res://scripts/mp/world/cave1_intro_dolores_mp.gd")
	# Persistent reward sources must exist before FS reads their receipts.
	var reward_adapter = preload("res://scripts/coop/reward_sources.gd").adapter(s)
	if reward_adapter != null:
		return reward_adapter
	if s == null:
		return null
	if _level.scene_file_path == "res://scenes/garden/arena_surgery_room.tscn" and s.resource_path == "res://scripts/npc/surgeon.gd" and str(_level.get_path_to(n)) == "surgeon":
		return load("res://scripts/mp/npc/surgeon_arena_mp.gd")
	if _level.scene_file_path == "res://scenes/garden/garden1.scn" and s.resource_path == "res://scripts/triggers/trigger_interact.gd":
		if String(_level.get_path_to(n)) in ["NPCs/corpse_interact1", "NPCs/corpse_interact9", "NPCs/corpse_interact10"]:
			return load("res://scripts/mp/world/garden_corpse_interact_mp.gd")
	# The authored adjustable antique clock focuses its child Focus node.
	if s.resource_path == "res://scripts/clock.gd" and n.has_node("Focus") and n.has_node("Interactable/EventFocus"):
		if n.get_node("Interactable/EventFocus").target == n.get_node("Focus"):
			return load("res://scripts/mp/world/clock_mp.gd")
	# Only the two authored rope installations. The third existing descent
	# and unrelated RopeAccessDescent instances retain their original behavior.
	if s.resource_path == "res://scripts/rope_access_descent.gd" and _level.scene_file_path == "res://scenes/garden/garden1.scn" and String(_level.get_path_to(n)) in ["WellInteract1", "WellInteract2"]:
		return load("res://scripts/mp/world/rope_access_descent_mp.gd")
	# Only the authored sewer2a four-second Dolores camera trigger.
	if s.resource_path == "res://scripts/triggers/trigger_area.gd" and _level.scene_file_path in ["res://scenes/sewer/sewer2a.tscn", "res://scenes/sewer/sewer2a.scn"] and String(_level.get_path_to(n)) == "NPCs/TriggerArea3":
		return load("res://scripts/mp/world/sewer2a_camera_adapter.gd")
	if s.resource_path == "res://scripts/button_3d_spin.gd" and n.emit_target != null and n.emit_target.has_method("coop_can_spin") and n.emit_target.get_script().resource_path == "res://scripts/mp/world/prop_contraption_occult_spin_mp.gd":
		return load("res://scripts/mp/world/occult_ring_mp.gd")
	# Living green-elixir recipient only; sewer3's dead namesake stays original.
	if s.resource_path == "res://scripts/npc/afflicted.gd" and _level.scene_file_path in ["res://scenes/sewer/sewer1.tscn", "res://scenes/sewer/sewer1.scn"] and String(_level.get_path_to(n)) == "NPCs/afflicted" and n.pose != "dead" and not n.disable_interact and is_instance_valid(n.hidden_wall) and n.hidden_wall == _level.get_node_or_null("ViewportContainer/Viewport/NavigationRegion3D/Map/sewer_straight6/hidden2"):
		return load("res://scripts/mp/world/afflicted_mp.gd")
	if n is TriggerArea and String(_level.get_path_to(n)) in PULL_TRIGGERS.get(_level.scene_file_path, []):
		return load(PULL_TRIGGER_SCRIPT)
	# Only authored ValveControl children; unrelated venue spins stay original.
	if s.resource_path == "res://scripts/button_3d_spin.gd" and n.get_parent() is ValveControl:
		return load("res://scripts/mp/world/valve_spin_mp.gd")
	# Only this authored command-platform connection; other pressure-plate
	# puzzles keep their original or existing generic synchronization path.
	if s.resource_path == "res://scripts/props/prop_pressure_plate.gd" and n.target != null:
		var target_script: Script = n.target.get_script()
		while target_script != null:
			if target_script.resource_path == "res://scripts/props/prop_vertical_platform.gd":
				return load("res://scripts/mp/world/prop_pressure_plate_platform_mp.gd")
			target_script = target_script.get_base_script()
	# Only the two authored abyss2 ambush triggers and their release roots.
	# Serialize original enter/release chains together; no global emit whitelist.
	if _level.scene_file_path == "res://scenes/abyss/abyss2.tscn":
		var local_path = String(_level.get_path_to(n))
		if s.resource_path == "res://scripts/triggers/trigger_area.gd" and local_path in ["ViewportContainer/Viewport/TriggerAreaLeft", "ViewportContainer/Viewport/TriggerAreaRight"]:
			return load("res://scripts/mp/world/abyss2_ambush_trigger_mp.gd")
		if s.resource_path == "res://scripts/events/event_emit.gd" and local_path in ["ViewportContainer/Viewport/NavigationRegion3D/Map/abyss2/abyss_button_left/EventDisableAmbush", "ViewportContainer/Viewport/NavigationRegion3D/Map/abyss2/abyss_button_right/EventDisableAmbush"]:
			return load("res://scripts/mp/world/abyss2_release_event_mp.gd")
	# The original guard disables its entire subtree after admitting one player.
	if s.resource_path == "res://scripts/triggers/trigger_button.gd" and preload("res://scripts/coop/source_identity.gd").has(n.get_parent(), "res://scripts/npc/butcher_gatekeeper.gd"):
		return preload("res://scripts/mp/world/butcher_passage_button.gd")
	if SWAPS.has(s.resource_path):
		return load(SWAPS[s.resource_path])
	return MPScripts.npc_mp_script_for(n)



func _add_sync_nodes(level: Node) -> void :
	var have: = {}
	for c in level.get_children():
		var s: Script = c.get_script()
		if s:
			have[s.resource_path] = true
			if s.resource_path == SYNC_NODES["NetThrowables"]:
				MPScripts.swap_script(c, load("res://scripts/coop/team_throwables.gd"))
	var i: = 0
	for node_name in SYNC_NODES:
		var path: String = SYNC_NODES[node_name]
		if have.has(path):
			continue
		if node_name == "NetThrowables":
			path = "res://scripts/coop/team_throwables.gd"
		var node: Node = (load(path) as GDScript).new()
		node.name = node_name
		level.add_child(node)
		level.move_child(node, i)
		i += 1
	if i > 0:
		print("LevelInjector: added %d sync nodes to %s" % [i, level.scene_file_path.get_file()])
