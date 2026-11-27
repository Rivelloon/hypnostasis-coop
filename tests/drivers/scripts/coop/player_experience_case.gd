extends "res://scripts/coop/full_campaign_material_fixture.gd"
## Private four-endpoint UI/pose checks. Named inventory, map and visual actor
## fixtures; no claim of Windows IME, human visual quality or cross-PC latency.
const UI = preload("res://scripts/coop/ui_input_guard.gd")
const Remote = preload("res://scripts/mp/session/remote_player.gd")
const Lobby = preload("res://scripts/mp/ui/lobby_panel.gd")
const SaveUI = preload("res://scripts/mp/ui/save_slot_mp.gd")
var suites: Dictionary = {}
var observed: Dictionary = {}
var monitoring := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	started = Time.get_ticks_msec()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--experience-case="): case_name = arg.get_slice("=",1)
		elif arg.begins_with("--experience-players="): players = int(arg.get_slice("=",1))
	if case_name == "": set_process(false)
	TranslationServer.set_locale("zh_CN")

func check(ok: bool, label: String) -> bool:
	print("EXPERIENCE_CHECK ", "PASS " if ok else "FAIL ",role," ",label)
	failed = failed or not ok
	return ok

func _process(delta: float) -> void:
	super(delta)
	if not monitoring or session() == null: return
	for id in session().get_remote_players():
		var r = session().get_remote_players()[id]
		if not is_instance_valid(r) or not r.visible or r._model == null: continue
		if not observed.has(id): observed[id] = {}
		if r._model._reloading: observed[id]["reload"] = true
		if r._model._hurt: observed[id]["hurt"] = true
		if r._collision_crouched and r._crouch_amount_target == 1.0: observed[id]["crouch"] = true

@rpc("any_peer", "call_remote", "reliable")
func suite_done(name_value: String, ok: bool) -> void:
	if multiplayer.is_server(): suites[str(multiplayer.get_remote_sender_id())+":"+name_value] = ok

func done(name_value: String) -> void:
	if multiplayer.is_server(): suites["1:"+name_value] = not failed
	else: suite_done.rpc_id(1,name_value,not failed)

func wait_suite(name_value: String) -> bool:
	var complete = func():
		for id in roster:
			if not suites.has(str(id)+":"+name_value): return false
		return true
	if not check(await until(complete,40),"all endpoints completed "+name_value): return false
	for id in roster:
		if not check(bool(suites[str(id)+":"+name_value]),"endpoint suite "+str(id)+" "+name_value): return false
	return true

@rpc("authority", "call_local", "reliable")
func lobby_suite() -> void:
	Lobby.open(get_tree())
	await delay(.3)
	var panel = get_tree().root.get_node(Lobby.NODE_NAME)
	var old_size = get_window().size
	for bounds in [Vector2i(1280,720),Vector2i(1920,1080),Vector2i(1024,768)]:
		get_window().size = bounds
		panel._rescale(panel._scaling())
		await delay(.25)
		panel._window.position = Vector2(-3000,3000)
		panel._clamp_window()
		var rect = panel._window.get_global_rect()
		var visible_rect = panel.get_viewport().get_visible_rect()
		check(visible_rect.encloses(rect),"lobby fits "+str(bounds)+" actual="+str(rect)+" viewport="+str(visible_rect))
		check(panel._status.get_theme_font("font") == UI.font(),"lobby CJK font survives rebuild")
	var long_row = panel._person_row(0,"超长中文队友名字重复重复重复重复重复重复重复", "(host, you)")
	panel._players.add_child(long_row)
	panel._localize_controls(panel._window)
	await delay(.1)
	check(long_row.get_child(1).clip_text,"long player name is clipped")
	get_window().size = old_size
	panel._close()
	await delay(.2)
	done("lobby")

@rpc("authority", "call_local", "reliable")
func endpoint_suite() -> void:
	var p = Util.Player()
	var chat = session().get_node("Chat/Panel")
	check(await until(func():return chat._can_open(),10),"chat can open after arrival")
	var bindings = InputMap.action_get_events("use").size()
	chat.open_chat()
	await delay(.1)
	check(chat._open and UI.text_entry_active(get_tree()),"typing owns global shortcut focus")
	chat._send_key(KEY_W,"w")
	await delay(.12)
	check(not Input.is_action_pressed("forward"),"typing W does not move")
	chat._f = .8; chat._apply_scale()
	check(chat._field.get_theme_font("font") == UI.font(),"chat CJK font survives scale")
	chat._field.text = "四人中文测试" + str(multiplayer.get_unique_id())
	chat._send_key(KEY_ENTER,"")
	await delay(.25)
	check(not chat._open and InputMap.action_get_events("use").size()==bindings,"send restores bindings")
	chat.open_chat(); await delay(.05)
	chat._field.text = "取消内容"
	chat._send_key(KEY_ESCAPE,"")
	await delay(.1)
	check(not chat._open and not p.hud.esc_menu.visible,"cancel does not also open Esc menu")
	var edit := TextEdit.new()
	get_tree().root.add_child(edit)
	edit.grab_focus()
	await delay(.05)
	check(UI.text_entry_active(get_tree()),"multiline text entry blocks raw shortcuts")
	edit.release_focus(); edit.queue_free()
	for error in ["down","arriving","unsupported_scene","busy","inventory_busy","equipment_pending","unidentified_player","disconnected","timeout"]:
		check(not SaveUI.save_error_message(error).is_empty() and not SaveUI.save_error_message(error).contains("MP_"),"usable save reason "+error)
	var actor = Remote.new()
	actor.setup(999999)
	session().add_child(actor)
	actor.push_state(p.global_position+Vector3(2,0,0),p.global_position+Vector3(2,1.955,0),0,0)
	check(actor._model._skeleton != null and actor._model._fallback == null,"authored visual rig loaded")
	check(actor._model.find_children("*","CollisionObject3D",true,false).is_empty(),"donor art introduces no gameplay collisions")
	check((p.collision_mask & actor.NPC_BLOCKER_LAYER)==0,"teammate NPC blocker cannot block player movement")
	for data in Items.item_table.values():
		if data is InventoryItemDataWeapon and not data.pickup_path.is_empty():
			actor.set_held(data.pickup_path)
			actor.set_arms(Remote.ARMS_AIM|Remote.ARMS_RELOAD)
			actor._model._apply_pose(.02)
			check(actor._holder.global_transform.is_finite(),"finite grip "+data.unique_name)
	actor.set_arms(Remote.ARMS_CROUCH|Remote.ARMS_HURT)
	actor.push_state(p.global_position,p.global_position+Vector3.UP*1.9,0,0)
	check(actor._crouch_amount_target==1 and actor.capsule_height()==Remote.CROUCH_CAPSULE_HEIGHT,"crouch flag wins over eye height")
	actor.set_dead(true)
	check(actor._revive_body.collision_layer==8 and actor.get_node("NpcBlocker").collision_layer==0,"downed avatar only exposes rescue target")
	actor.set_present(false)
	check(not actor.visible and actor._revive_body.collision_layer==0 and actor._last_state_ms==-1,"absent player clears collisions and stale motion")
	actor.set_dead(false);actor.set_present(true)
	actor.push_state(p.global_position,p.global_position+Vector3.UP*1.955,0,0)
	actor.push_state(p.global_position+Vector3(15,0,0),p.global_position+Vector3(15,1.955,0),0,0)
	check(actor.global_position.distance_to(p.global_position+Vector3(15,0,0))<.01,"teleport snaps instead of sweeping through scene")
	actor.queue_free()
	await delay(.2)
	done("endpoint")

@rpc("authority", "call_local", "reliable")
func live_actions() -> void:
	monitoring = true
	var p = Util.Player()
	print("EXPERIENCE_FIXTURE give weapon_g17/ammo_9mm, set magazine one round below capacity, one health-point stimulus; no combat balance claim")
	p.give_item("weapon_g17");p.give_item("ammo_9mm")
	for item in p.inventory_data.item_datas.values():
		if item.unique_name=="weapon_g17": p.equip_weapon(2,item,true);break
	await delay(1.5)
	var w = p.weapon
	check(w == p.weapon_glock17,"actual Glock equipped")
	w.set_clip1(maxi(0,w.get_max_clip_size()-1))
	w.reload()
	Input.action_press("crouch")
	await delay(.5)
	p.set_health(p.get_health()-1)
	await delay(2.8)
	Input.action_release("crouch")
	await delay(.5)
	done("actions")

@rpc("authority", "call_local", "reliable")
func live_verify() -> void:
	for id in session().get_remote_players():
		var seen: Dictionary = observed.get(id,{})
		check(seen.get("reload",false) and seen.get("hurt",false) and seen.get("crouch",false),"live remote pose "+str(id)+" "+str(seen))
	print("EXPERIENCE_CHAT_HISTORY ", JSON.stringify(session().get_node("Chat").history))
	var lines = session().get_node("Chat").history.filter(func(l):return l.kind==0 and l.text.begins_with("四人中文测试"))
	check(lines.size()==players,"all distinct chat senders delivered")
	monitoring = false
	done("live")

@rpc("authority", "call_local", "reliable")
func spectator_suite() -> void:
	var p = Util.Player()
	var foot: Vector3 = p.global_position
	p.die()
	if not check(await until(func():return p.has_node("CoopSpectator") and p.get_node("CoopSpectator").current,10),"original downed flow enters spectator"):
		done("spectator");return
	var camera = p.get_node("CoopSpectator")
	var first: int = camera.target_id
	get_tree().paused = true
	camera._physics_process(.02)
	check(camera.current,"pause keeps spectator camera instead of jumping to corpse")
	get_tree().paused = false
	var edit := TextEdit.new()
	get_tree().root.add_child(edit);edit.grab_focus();await delay(.05)
	var event := InputEventKey.new()
	event.keycode = KEY_BRACKETRIGHT;event.pressed = true
	camera._input(event)
	check(camera.target_id==first,"spectator shortcut does not steal multiline input")
	edit.release_focus();edit.queue_free();await delay(.05)
	camera._input(event)
	check(camera.target_id!=first or players==2,"spectator switches among valid live teammates")
	check(p.global_position.distance_to(foot)<.2,"spectator does not move the downed body")
	var victim = session().get_remote_players()[camera.target_id]
	victim.set_present(false)
	await delay(.1)
	check(not camera._eligible().has(victim.peer_id),"absent target excluded from spectator")
	victim.set_present(true)
	print("EXPERIENCE_FIXTURE call original local revival completion for camera return; rescue cost is covered separately")
	session()._revive_local(p)
	await delay(.4)
	check(p.cam.current and not p.has_node("CoopSpectator"),"revival returns original camera and removes spectator")
	done("spectator")

func run() -> void:
	roster = [1]
	for id in multiplayer.get_peers(): roster.append(id)
	if case_name == "interaction":
		await run_interactions()
		return
	lobby_suite.rpc()
	if not await wait_suite("lobby"): finish(false);return
	if not check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL),"tutorial initial checkpoint"):finish(false);return
	if not check(await until(func():return ready(TUTORIAL),80),"tutorial ready"):finish(false);return
	_fixture_entry.rpc(DARK)
	if not check(await until(func():return ready(DARK),80),"dark room original scene ready"):finish(false);return
	await delay(1)
	endpoint_suite.rpc()
	if not await wait_suite("endpoint"):finish(false);return
	live_actions.rpc()
	if not await wait_suite("actions"):finish(false);return
	live_verify.rpc()
	if not await wait_suite("live"):finish(false);return
	var spectator_id: int = roster.back()
	spectator_suite.rpc_id(spectator_id)
	if not check(await until(func():return suites.has(str(spectator_id)+":spectator"),25),"spectator endpoint completed"):finish(false);return
	check(bool(suites[str(spectator_id)+":spectator"]),"spectator endpoint accepted")
	finish(not failed)

@rpc("authority", "call_local", "reliable")
func merchant_action(action: String, delay_close: bool = false) -> void:
	var p = Util.Player()
	var merchant = Util.World().get_node("NPCs/owlman")
	var hud = p.hud
	match action:
		"talk":
			merchant.emit("interact")
			await delay(.2)
			check(p.is_reading_messages(),"each endpoint owns original NPC conversation")
			check(not session().get_node("Chat/Panel")._can_open(),"chat does not steal NPC conversation")
			if not delay_close: hud.end_multiple_messages()
		"check_reading":
			check(p.is_reading_messages(),"another player closing dialogue does not close this reader")
			hud.end_multiple_messages()
		"shop":
			merchant._event_shop.custom_activate()
			await delay(.15)
			check(hud.is_shop_open(),"original merchant opens personal shop UI")
			check(hud.message_shop.get_child_count()==merchant._shop_items.size()+1,"shop rows have no stale duplicates")
			if not delay_close:
				hud._shop_item_index = hud.message_shop.get_child_count()-1
				hud.input_shop("buy")
				check(not hud.is_shop_open(),"original shop exit closes only local UI")
		"check_shop":
			check(hud.is_shop_open(),"another player exiting shop does not close this shop")
			hud._shop_item_index = hud.message_shop.get_child_count()-1
			hud.input_shop("buy")
			check(not hud.is_shop_open(),"remaining shopper can exit normally")
		"repeat":
			for i in range(3):
				merchant._event_shop.custom_activate()
				check(hud.message_shop.get_child_count()==merchant._shop_items.size()+1,"reopened shop row count "+str(i))
				hud._shop_item_index=hud.message_shop.get_child_count()-1
				hud.input_shop("buy")
			check(not p.should_enable_mouse() and not p.is_reading_messages(),"shop leaves no stuck input mode")
	done(action)

func run_interactions() -> void:
	if not check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL),"interaction tutorial bootstrap"): finish(false);return
	if not check(await until(func():return ready(TUTORIAL),80),"interaction tutorial checkpoint ready"):finish(false);return
	_fixture_entry.rpc(OWL)
	if not check(await until(func():return ready(OWL),80),"original merchant map ready"):finish(false);return
	await delay(1)
	var reader: int = roster.back()
	for id in roster:
		if id==1: merchant_action("talk",false)
		else: merchant_action.rpc_id(id,"talk",id==reader)
	if not await wait_suite("talk"):finish(false);return
	merchant_action.rpc_id(reader,"check_reading")
	if not check(await until(func():return suites.has(str(reader)+":check_reading"),5),"reader report"):finish(false);return
	check(bool(suites[str(reader)+":check_reading"]),"reader isolation")
	for id in roster:
		if id==1: merchant_action("shop",false)
		else: merchant_action.rpc_id(id,"shop",id==reader)
	if not await wait_suite("shop"):finish(false);return
	merchant_action.rpc_id(reader,"check_shop")
	if not check(await until(func():return suites.has(str(reader)+":check_shop"),5),"shopper report"):finish(false);return
	check(bool(suites[str(reader)+":check_shop"]),"shopper isolation")
	merchant_action.rpc("repeat")
	if not await wait_suite("repeat"):finish(false);return
	finish(not failed)
