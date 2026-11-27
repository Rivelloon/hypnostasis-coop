extends "res://scripts/coop/party_recovery_closure.gd"
## PRIVATE: original Player, UI, upgrade callback, saves and targeted RPCs.
## Explicit symbol/item/status stimuli; not earned upgrades or visual acceptance.
const Effects = preload("res://scripts/coop/player_effect_state.gd")
var own_baseline: Dictionary = {}
var index := 0
var serial := 0
var replies: Dictionary = {}

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	started = Time.get_ticks_msec()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--abilities-case="): case_name = arg.get_slice("=",1)
		elif arg.begins_with("--abilities-players="): players = int(arg.get_slice("=",1))
	if case_name.is_empty(): set_process(false); return
	TranslationServer.set_locale("zh_CN")
	print("ABILITIES_SCOPE original engine, isolated tutorial; declared symbols, equipment and statuses; actual personal checkpoint/RPC/UI paths; no AI/balance/visual claim")

func delay(t: float) -> void:
	await get_tree().create_timer(t,true,false,true).timeout

func _process(delta: float) -> void:
	if case_name == "offline":
		if not began and Util.is_in_main_menu() and session() != null:
			began = true; offline.call_deferred()
		return
	super(delta)

func action_all(action: String) -> bool:
	serial += 1; replies.clear()
	for i in range(roster.size()):
		if roster[i] == 1: operation(serial,action,i)
		else: operation.rpc_id(roster[i],serial,action,i)
	if not check(await until(func():return replies.size()==players,30),"all endpoints completed "+action): return false
	return check(replies.values().all(func(ok):return ok),"all endpoint assertions "+action)

@rpc("any_peer","call_remote","reliable")
func ack(ticket: int,ok: bool) -> void:
	if multiplayer.is_server() and ticket==serial: replies[multiplayer.get_remote_sender_id()] = ok

@rpc("authority","call_local","reliable")
func operation(ticket: int,action: String,member_index: int) -> void:
	index = member_index
	var p = Util.Player()
	match action:
		"upgrade_setup":
			p.set_symbol_level(TransformationCircle.Symbol.AETHER,1)
			var upgrade=load("res://scripts/triggers/trigger_interact_symbol_upgrade.gd").new()
			upgrade.name="PersonalUpgradeFixture"
			upgrade.symbol=TransformationCircle.Symbol.AETHER
			Util.World().add_child(upgrade)
			# Authored nodes exist before NetWorldState's ready scan. This declared
			# late-added original node is attached to that exact hook explicitly.
			var world_sync=Util.World().get_node("NetWorldState")
			world_sync._hook_event(upgrade._upgrade_event)
			check(world_sync._local_only(upgrade._upgrade_event),"original upgrade callback classified as personal")
		"upgrade_fire":
			if index==1:
				Util.World().get_node("PersonalUpgradeFixture")._upgrade_event.activate()
				check(await until(func():return not p.is_frozen(),12),"initiator original upgrade animation finished")
				clear_dialogue()
		"upgrade_verify":
			check(p.get_symbol_level(TransformationCircle.Symbol.AETHER)==(2 if index==1 else 1),"only initiating guest receives upgrade")
			check(not p.is_frozen() and not p.is_reading_messages(),"upgrade does not seize teammate controls")
			Util.World().get_node("PersonalUpgradeFixture").queue_free()
		"read_expected":
			own_baseline=JSON.parse_string(FileAccess.get_file_as_string("user://abilities_expected.json"))
			check(not own_baseline.is_empty(),"original identity expected state read from its own profile")
		"stats": await stats()
		"setup":
			p.last_drawn_symbol = [TransformationCircle.Symbol.AETHER,TransformationCircle.Symbol.SULFUR,TransformationCircle.Symbol.SALT,TransformationCircle.Symbol.LUNA][index]
			p.set_symbol_level(p.last_drawn_symbol,2)
			p.set_sanity([93,67,44,18][index])
			p._sanity_decrease_cooldown = 0.0
			p._psychosis_level = index % 2
			p._psychosis_wearoff_timer = 50.0 + index
			p._psychosis_apply_timer = 8.0
			p.set_status_effect(G.StatusEffect.DEPRESSION,index%2==1)
			p.set_nootropics()
			p.grant_ailment_immunity(G.StatusEffect.POISONED,40.0+index)
			p.set_infused_gauze_regen()
			p._sulfur_cloak_survive_cooldown = 100.0 + index
			p.set_health(75)
			await delay(.3)
			own_baseline = {"sanity":p.get_sanity(),"symbol":int(p.last_drawn_symbol),"effects":Effects.capture(p)}
			var expected_file=FileAccess.open("user://abilities_expected.json",FileAccess.WRITE)
			expected_file.store_string(JSON.stringify(own_baseline));expected_file.close()
			print("ABILITIES_PERSONAL_BASELINE ",index," ",JSON.stringify(own_baseline))
			check(p.hallucinations.visible == (p.get_sanity()<=G.SANITY_MODERATE_MADNESS_THRESHOLD),"personal sanity controls hallucination layer")
		"mutate":
			p.set_sanity(80); p.set_sedative(); p._nootropics_wear_off_timer=0
			p.set_status_effect(G.StatusEffect.DEPRESSION,false)
			p._ailment_immunity.clear();p._infused_gauze_regen_timer=0
			p.last_drawn_symbol=TransformationCircle.Symbol.NONE
		"verify":
			check(p.get_sanity()==own_baseline.sanity,"checkpoint preserves own sanity")
			check(int(p.last_drawn_symbol)==own_baseline.symbol and p.get_symbol_level(p.last_drawn_symbol)==2,"own attunement and upgrade restored")
			check(p._psychosis_level==int(own_baseline.effects.psychosis),"own psychosis restored")
			check(p._is_depressed==own_baseline.effects.depression,"own depression and HUD restored")
			check(p._is_affected_by_nootropics_shot and p._nootropics_wear_off_timer>0,"nootropics remains active")
			check(p._ailment_immunity.get(G.StatusEffect.POISONED,0)>0,"immunity remains active")
			check(p._infused_gauze_regen_timer>0,"remaining regeneration retained")
			for key in ["_psychosis_wearoff_timer","_nootropics_wear_off_timer"]:
				check(float(p.get(key))<=float(own_baseline.effects[key])+.2 and float(p.get(key))>float(own_baseline.effects[key])-15,"timer retains remaining duration "+key)
			check(Engine.time_scale==1.0 and not p._aether_time_stopped and not p.is_frozen(),"restore leaves normal clock and controls")
			print("ABILITIES_PERSONAL_RESTORED ",index," ",JSON.stringify(Effects.capture(p)))
		"legacy":
			var data={};p.save_vars(data);data.erase("coop_personal_effects")
			p.load_vars(data)
			check(p.get_sanity()==own_baseline.sanity and p.get_symbol_level(p.last_drawn_symbol)==2,"legacy save retains original sanity/symbol fields")
			check(p._psychosis_level==0 and not p._is_affected_by_nootropics_shot and p._ailment_immunity.is_empty(),"legacy missing extension has fresh defaults, no future timers")
			check(not p._is_depressed,"legacy missing depression resets future state")
			Effects.restore(p,{"version":1,"psychosis":"bad","immunity":[],"_nootropics_wear_off_timer":"bad"})
			check(p._psychosis_level==0 and not p._is_affected_by_nootropics_shot,"malformed optional state cannot poison runtime")
		"target_baseline":
			p.set_sanity(90);p.set_health(80);p._psychosis_level=0;p._psychosis_apply_timer=0
			p._sulfur_cloak_invuln_time=0;p.last_drawn_symbol=TransformationCircle.Symbol.NONE
			p._infused_gauze_regen_timer=0;p._ailment_immunity.clear()
		"target_verify":
			check(p.get_sanity()==(83 if index==1 else 90),"targeted sanity affects recipient only")
			check(p._psychosis_level==(1 if index==1 else 0),"targeted psychosis affects recipient only")
			check(p.get_health()==(75 if index==1 else 80),"targeted damage affects recipient only")
		"visual":
			var hp=p.get_health();p.hallucinate()
			check(p.hallucination_effects.any(func(n):return n.visible),"original local hallucination activates")
			await delay(.7)
			check(p.hallucination_effects.all(func(n):return not n.visible) and p.get_health()==hp,"visual-only hallucination expires without damage")
	if multiplayer.is_server(): replies[1]=not failed
	else: ack.rpc_id(1,ticket,not failed)

func stats() -> void:
	var p=Util.Player()
	clear_dialogue();p.unfreeze();p.set_sanity(100)
	p.last_drawn_symbol=TransformationCircle.Symbol.NONE
	var speed: float=p.get_move_speed()
	p.last_drawn_symbol=TransformationCircle.Symbol.AETHER
	p.set_symbol_level(TransformationCircle.Symbol.AETHER,2)
	check(is_equal_approx(p.get_move_speed(),speed*(1.0+p.get_free_inventory_space_ratio()*.12)),"Aether free-slot speed preserved")
	check(p.inventory.get_script().resource_path=="res://scripts/mp/ui/inventory_player_mp.gd","original inventory instance uses coop description")
	check(p.inventory._symbol_upgrade_line(TransformationCircle.Symbol.AETHER).contains("不启用"),"Chinese disabled time-stop description")
	for attempt in range(3):
		p.inventory_viewport.show();p.toggle_inventory.emit();p._try_aether_time_stop()
		check(Engine.time_scale==1.0 and not p._aether_time_stopped and p._aether_time_stop_ready_at_msec==0,"online time stop never arms or consumes cooldown")
		p.force_close_inventory()
	# Exercise the actual upgrade event callback; the source is a declared node,
	# not a claim to have reached its campaign location.
	var upgrade=load("res://scripts/triggers/trigger_interact_symbol_upgrade.gd").new()
	upgrade.symbol=TransformationCircle.Symbol.AETHER
	Util.World().add_child(upgrade)
	p.set_symbol_level(TransformationCircle.Symbol.AETHER,1)
	upgrade._upgrade()
	check(await until(func():return not p.is_frozen(),12),"original upgrade animation releases player")
	clear_dialogue();upgrade.queue_free()
	check(p.get_symbol_level(TransformationCircle.Symbol.AETHER)==2,"Aether upgrade flow still records level two")
	var cloak=Items.item_table.body_crimson_cloak.duplicate()
	p.equip_equipment(cloak)
	check(p.has_attuned_cloak(TransformationCircle.Symbol.AETHER),"actual cloak equipped")
	p._slow_multiplier=1.0;p.set_health(100);p.take_damage(1,.4,G.DamageType.NONE,G.DamageSource.OTHER,false)
	check(p._slow_multiplier==1.0,"Aether cloak retains hit-slow immunity")
	p.last_drawn_symbol=TransformationCircle.Symbol.NONE
	p.take_damage(1,.4,G.DamageType.NONE,G.DamageSource.OTHER,false)
	check(is_equal_approx(p._slow_multiplier,.4),"ordinary hit slow still applies without Aether")
	p._slow_multiplier=1.0
	p.last_drawn_symbol=TransformationCircle.Symbol.SULFUR;p.set_symbol_level(p.last_drawn_symbol,2)
	p.set_sanity(100)
	check(p.get_food_sanity_restore(10)==13 and is_equal_approx(p.get_attack_damage_multiplier(),1.1),"Sulfur food and upgraded damage preserved")
	var sane_damage: float=p.on_damage_taken(10,G.DamageType.NONE)
	p.set_sanity(50)
	check(is_equal_approx(p.get_attack_damage_multiplier(),1.0) and sane_damage<p.on_damage_taken(10,G.DamageType.NONE),"Sulfur sanity threshold still gates damage and resistance")
	p.set_sanity(100);p._sulfur_cloak_survive_cooldown=0
	check(p._try_sulfur_cloak_survive(100,G.DamageSource.ENEMY) and p.get_health()==1 and p.get_sanity()==60,"Sulfur cloak spends personal sanity to survive")
	check(not p._try_sulfur_cloak_survive(100,G.DamageSource.ENEMY),"Sulfur survival cooldown prevents repetition")
	p._sulfur_cloak_invuln_time=0;clear_dialogue()
	p.last_drawn_symbol=TransformationCircle.Symbol.SALT;p.set_symbol_level(p.last_drawn_symbol,2);p.set_health(40)
	p.grant_melee_lifesteal(20,true)
	check(is_equal_approx(p.get_health(),44.5) and is_equal_approx(p.get_throwable_impact_multiplier(),1.3),"Salt critical lifesteal and throwable multiplier preserved")
	p.last_drawn_symbol=TransformationCircle.Symbol.LUNA;p.set_symbol_level(p.last_drawn_symbol,1)
	var stealth: float=p.get_stealth_factor()
	p.set_symbol_level(p.last_drawn_symbol,2)
	check(is_equal_approx(p.get_stealth_factor(),stealth*.75),"Luna upgraded detection coefficient preserved")
	p.last_drawn_symbol=TransformationCircle.Symbol.VERDIGRIS
	p.apply_orb_upgrade("health");p.apply_orb_upgrade("stamina");p.apply_orb_upgrade("damage")
	check(p.MAX_HEALTH==105 and p.MAX_STAMINA==105 and is_equal_approx(p.get_attack_damage_multiplier(),1.04),"Verdigris original orb benefits preserved")
	p.last_drawn_symbol=TransformationCircle.Symbol.NONE;p.sync_orb_stat_caps()
	check(p.MAX_HEALTH==100 and p.MAX_STAMINA==100,"attunement change updates personal stat caps")
	p.set_health(80);p.set_sanity(90)

func run() -> void:
	roster=[1]
	for peer in multiplayer.get_peers():roster.append(peer)
	if case_name=="cold":
		current_scene=TUTORIAL
		if not check(saves().load_slot(2),"cold process accepts previous complete checkpoint"):finish(false);return
		if not check(await until(settled,75),"cold party restored"):finish(false);return
		if not await action_all("read_expected") or not await action_all("verify"):finish(false);return
		finish(not failed);return
	if not check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL),"new tutorial party"):finish(false);return
	if not check(await until(func():return ready(TUTORIAL),70),"initial checkpoint ready"):finish(false);return
	current_scene=TUTORIAL
	if not await action_all("upgrade_setup") or not await action_all("upgrade_fire") or not await action_all("upgrade_verify"):finish(false);return
	if not await action_all("stats"):finish(false);return
	if not await action_all("target_baseline"):finish(false);return
	session().player_call(roster[1],"add_sanity",[-7])
	session().player_call(roster[1],"force_add_psychosis",[])
	session().player_call(roster[1],"take_damage",[5,1,G.DamageType.NONE,G.DamageSource.OTHER,false])
	await delay(.5)
	if not await action_all("target_verify") or not await action_all("visual"):finish(false);return
	if not await action_all("setup") or not await save_now(2):finish(false);return
	if not await action_all("mutate") or not await restore_now(2):finish(false);return
	if not await action_all("verify"):finish(false);return
	if not await restore_now(2) or not await action_all("verify"):finish(false);return
	if not await action_all("legacy"):finish(false);return
	finish(not failed)

func offline() -> void:
	role="offline"
	FS.reset_game_state();Util.change_to_scene(TUTORIAL,"",true)
	if not check(await until(func():return Util.Player()!=null and Util.Player()._is_ready,60),"offline original player ready"): _finish(false);return
	var p=Util.Player()
	p.last_drawn_symbol=TransformationCircle.Symbol.AETHER;p.set_symbol_level(p.last_drawn_symbol,2)
	p.inventory_viewport.show();p.toggle_inventory.emit();p._try_aether_time_stop()
	check(p._aether_time_stopped and Engine.time_scale==.001,"offline time stop retained")
	check(not p.inventory._symbol_upgrade_line(p.last_drawn_symbol).contains("不启用"),"offline original description retained")
	await delay(.2);p.force_close_inventory();await delay(.2)
	check(not p._aether_time_stopped and Engine.time_scale==1.0,"closing inventory ends offline stop")
	p._aether_time_stop_ready_at_msec=0
	p.inventory_viewport.show();p.toggle_inventory.emit();p._try_aether_time_stop()
	await delay(5.3)
	check(not p._aether_time_stopped and Engine.time_scale==1.0,"offline five real-second expiry retained")
	p.force_close_inventory()
	_finish(not failed)
