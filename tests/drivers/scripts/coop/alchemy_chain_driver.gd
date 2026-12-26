extends "res://scripts/coop/camera_opening_driver.gd"
## PRIVATE original control chain; no production flag/commit/HP/AI writes.
const MAP := "res://scenes/sewer/sewer2.tscn"
const TABLE := "ViewportContainer/Viewport/NavigationRegion3D/Map/sewer2_room1/alchemy_table"
const BLOOD := "ViewportContainer/Viewport/NavigationRegion3D/Map/sewer2_room1/sacrificial_altar"
const GOODS := ["alchemy_ingredient_sulfur","alchemy_ingredient_blood","alchemy_ingredient_vitriol","alchemy_ingredient_gold","alchemy_ingredient_mercury","elixir_red","elixir_green"]
var _enabled := false
var _guest := 0
var _serial := 0
var _answers := {}
var _rows := {}
var _blood_before := -1.0
var _blood_after := -1.0
var _third_ms := 0

func _ready() -> void:
	super()
	_enabled = "--alchemy-case=original-chain" in OS.get_cmdline_user_args()
	if not _enabled: set_process(false)

func _defend() -> void: pass
func _table() -> Node: return Util.World().get_node(TABLE)
func _service() -> Node: return get_node_or_null("/root/CoopAlchemyInstallation")

func _process(_delta: float) -> void:
	if not _enabled or _finished: return
	if Time.get_ticks_msec()-_born > 420000:
		print("ALCHEMY_CHAIN_TIMEOUT"); _finished=true; get_tree().quit(3); return
	if not _started and _session()!=null and _session().is_online() and multiplayer.is_server() and Util.is_in_main_menu():
		if multiplayer.get_peers().size()==1 and _saves()._peer_ids.size()==1 and not _session().get_node("CampaignAdmission").connection_pending():
			_started=true; _run_chain.call_deferred()

func _ready_service() -> bool:
	return _service()!=null and _service().source()==_table() and not _service()._epoch.is_empty() and _service()._ready_peers.has(_guest)

func _settled() -> bool:
	return _ready_service() and not _service().is_busy() and not _service().requires_checkpoint()

func _run_chain() -> void:
	print("ALCHEMY_CHAIN_SCOPE scene_and_near_position_fixture=true gold_sulfur_mercury_inventory_fixture=true blood_original_altar=true no_Vicar_or_material_route_claim=true no_HP_AI_service_terminal_writes=true no_aim_claim=true")
	if not _check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL),"real tutorial bootstrap accepted"): _finish.rpc(false); return
	if not _check(await _await_scene_ready(TUTORIAL),"real tutorial loaded"): _finish.rpc(false); return
	if not _check(await _until(func():return not get_node("/root/CoopBootstrap")._need_initial_checkpoint and not _saves().saving(),80),"host actual initial checkpoint completed"): _finish.rpc(false); return
	_alchemy_entry.rpc()
	if not _check(await _await_scene_ready(MAP),"both original sewer2 scene ready"): _finish.rpc(false); return
	_guest=multiplayer.get_peers()[0]
	if not _check(await _until(_ready_service,20),"table real service hello ACK ready"): _finish.rpc(false); return
	await _chain()
	_finish.rpc(not _failed)

@rpc("authority","call_local","reliable")
func _alchemy_entry() -> void:
	print("ALCHEMY_DECLARED_SCENE_FIXTURE tutorial initial complete checkpoint -> original sewer2; no natural route claim")
	Util.change_to_scene(MAP,"",true)

func _chain() -> void:
	await _party("initial")
	if _failed: return
	for row in _rows.values(): _check(row.available==[false,false,true,false,false] and row.items.elixir_red==0 and row.items.elixir_green==0,"original default vitriol only; no potion fixture")
	var host_health: float = _rows[1].health
	if _failed or not await _command(_guest,"blood",[]): return
	await _party("original_blood")
	if _failed: return
	_check(_rows[_guest].items.alchemy_ingredient_blood==1 and _rows[1].items.alchemy_ingredient_blood==0,"only real blood donor gained original reagent")
	_check(_rows[_guest].blood_before-_rows[_guest].blood_after>=10 and _rows[_guest].blood_after>0 and _rows[1].health==host_health,"author delayed blood damage charged donor only; possible original bleed retained")
	# Gold must be the next missing carried material on both peers for the same-slot race.
	# Blood stays on guest initially, so first install it through its real control.
	if _failed or not await _command(_guest,"approach",[]): return
	if not await _command(_guest,"use",[]): return
	if not _check(await _until(func():return _settled() and _table()._ingredient_availability[1],15),"real blood permanently installed"): return
	if not await _command(_guest,"close",[]): return
	for peer in [1,_guest]:
		if not await _command(peer,"items",["alchemy_ingredient_gold"]): return
		if not await _command(peer,"approach",[]): return
	if not _check(await _until(func():return _service()._near(1) and _service()._near(_guest),8),"host observes both real actors within table range"): return
	_alchemy_use.rpc()
	if not _check(await _until(func():return _settled() and _table()._ingredient_availability[3],15),"same original table gold contention settled"): return
	await _delay(.5); await _party("gold_contest")
	if _failed: return
	_check(_total("alchemy_ingredient_gold")==1 and _total("alchemy_ingredient_blood")==0,"two real gold Resources produce one shared install and retain one; blood spent once")
	for row in _rows.values(): _check(row.available==[false,true,true,true,false] and row.revision==2,"only blood and one gold installed across peers")
	for peer in [1,_guest]:
		if not await _command(peer,"close",[]): return
	if _failed or not await _checkpoint(1,"original blood and contested gold partial installation"): return
	if not await _reload(1,"partial_restore"): return
	if not await _command(1,"items",["alchemy_ingredient_sulfur"]): return
	if not await _command(_guest,"items",["alchemy_ingredient_mercury"]): return
	for peer in [1,_guest]:
		if not await _command(peer,"approach",[]): return
	if not _check(await _until(func():return _service()._near(1) and _service()._near(_guest),8),"both table actors replicated after restore"): return
	_alchemy_use.rpc()
	await _delay(1.0)
	if not _check(await _until(_settled,15),"different missing-material contenders settled"): return
	await _party("different_contest")
	if _failed: return
	for kind in [0,4]:
		for row in _rows.values(): _check(_total(GOODS[kind])+int(row.available[kind])==1,"each contender retained or installed exactly once kind="+str(kind))
	# Retrying a losing contender is an original interaction, never a forced commit.
	for peer in [1,_guest]:
		if not await _command(peer,"close",[]): return
		if not await _command(peer,"install_if_missing",[]): return
		if not _check(await _until(_settled,15),"original remaining-material retry settled"): return
		if not await _command(peer,"close",[]): return
	await _party("all_installed")
	if _failed: return
	for row in _rows.values(): _check(row.available==[true,true,true,true,true] and row.revision==4,"all four original missing slots committed once")
	_check(_total("alchemy_ingredient_sulfur")==0 and _total("alchemy_ingredient_mercury")==0 and _total("alchemy_ingredient_blood")==0 and _total("alchemy_ingredient_gold")==1,"permanent installation exact inventory budget")
	if _failed: return
	# Both players remain in the same original apparatus focus at once.
	for peer in [1,_guest]:
		if not await _command(peer,"focus",[]): return
	if not await _command(1,"press",["Gold","Blood"]): return
	if not await _command(_guest,"press",["Mercury","Vitriol"]): return
	await _party("independent_two_buttons")
	if _failed: return
	_check(_rows[1].pressed==[3,1] and _rows[_guest].pressed==[4,2] and _rows[1].focused and _rows[_guest].focused,"two original simultaneous personal mixtures stay independent")
	_check(_total("elixir_red")==0 and _total("elixir_green")==0,"two buttons grant no premature reward")
	if _failed: return
	_alchemy_final_button.rpc()
	await _delay(.2); await _party("reward_pending")
	if _failed: return
	for row in _rows.values():
		if not _check(row.third_elapsed_ms>=0 and row.third_elapsed_ms<900,"private early observation arrived before reward deadline peer="+str(row.peer)):
			print("ALCHEMY_TIMING_FIXTURE_MISSED peer=",row.peer," elapsed_ms=",row.third_elapsed_ms," no_premature_reward_diagnosis=true"); return
	_check(_total("elixir_red")==0 and _total("elixir_green")==0,"author one-second reward timer has not been bypassed")
	await _delay(1.15); await _party("original_elixirs")
	if _failed: return
	_check(_rows[1].items.elixir_red==1 and _rows[1].items.elixir_green==0 and _rows[_guest].items.elixir_green==1 and _rows[_guest].items.elixir_red==0,"original red belongs only to host and green only to guest")
	for peer in [1,_guest]:
		if not await _command(peer,"close",[]): return
		if not await _command(peer,"focus",[]): return
		if not await _command(peer,"press",["Gold","Blood"] if peer==1 else ["Mercury","Vitriol"]): return
	await _party("already_have")
	if _failed: return
	for row in _rows.values(): _check(row.pressed.is_empty() and row.reading,"original duplicate-elixir guard resets mixture and opens personal message")
	_check(_total("elixir_red")==1 and _total("elixir_green")==1,"repeat recipe cannot duplicate already-held elixir")
	for peer in [1,_guest]:
		if not await _command(peer,"close",[]): return
	await _party("completed")
	if _failed or not await _checkpoint(2,"all permanent ingredients and original personal red/green results"): return
	if not await _reload(2,"complete_restore"): return
	print("ALCHEMY_ORIGINAL_CHAIN_COMPLETE original_blood_damage=true concurrent_install=true personal_red_green=true whole_partial_and_complete_restore=true")

func _count(name: String) -> int:
	var total:=0
	for item in Util.Player().inventory_data.item_datas.values():
		if item!=null and str(item.unique_name)==name: total+=1
	return total

func _total(name: String) -> int:
	var total:=0
	for row in _rows.values(): total+=int(row.items[name])
	return total

func _observation() -> Dictionary:
	var p=Util.Player(); var inventory:={}
	for name in GOODS: inventory[name]=_count(name)
	return {"peer":multiplayer.get_unique_id(),"items":inventory,"health":p.get_health(),"alive":p.alive(),"reading":p.is_reading_messages(),"focused":p.in_focus(),"frozen":p.is_frozen(),"available":_table()._ingredient_availability.duplicate(),"pressed":_table()._pressed_ingredients.duplicate(),"revision":_table().get("_coop_revision"),"busy":_table().is_busy(),"recovery":_service().requires_checkpoint() if _service()!=null else false,"held":_service()._held.size() if _service()!=null else 0,"blood_before":_blood_before,"blood_after":_blood_after,"third_elapsed_ms":Time.get_ticks_msec()-_third_ms if _third_ms>0 else -1,"position":p.global_position}

func _close_original() -> bool:
	var p=Util.Player(); var hud=Util.HUD()
	for step in range(8):
		if not p.is_reading_messages(): break
		if hud._use_choice: return false
		hud.next_message(); await _delay(.15)
	if p.in_focus(): p.unfocus()
	return not p.is_reading_messages() and not p.in_focus()

func _use_table() -> bool:
	var p=Util.Player(); var control=_table().get_node("StaticBody3D")
	var ok: bool=p.alive() and not p.is_frozen() and not p.is_reading_messages() and not p.in_focus() and control.can_process() and Util.World().is_ancestor_of(p) and p.global_position.distance_to(control.global_position)<3.0
	print("ALCHEMY_ORIGINAL_TABLE_INTERACT eligible=",ok," distance=",p.global_position.distance_to(control.global_position)," no_aim_claim=true")
	if ok: control.interact()
	return ok

@rpc("authority","call_local","reliable")
func _alchemy_use() -> void:
	_check(_use_table(),"original simultaneous table control accepted local preconditions")

@rpc("authority","call_local","reliable")
func _alchemy_final_button() -> void:
	var control=_table().get_node("Sulfur")
	var ok: bool=Util.Player().alive() and Util.Player().in_focus() and control.can_process() and _table()._pressed_ingredients.size()==2
	if _check(ok,"original third enabled Button3D ready"):
		_third_ms=Time.get_ticks_msec(); control.press(); print("ALCHEMY_ORIGINAL_THIRD_BUTTON at_ms=",_third_ms)

func _command(peer: int,command: String,args: Array) -> bool:
	_serial+=1; var serial:=_serial
	if peer==1: _execute(serial,command,args)
	else: _execute.rpc_id(peer,serial,command,args)
	if not _check(await _until(func():return _answers.has(serial),20),"alchemy private command returned "+command): return false
	return _check(bool(_answers[serial]),"alchemy original/declared operation "+command)

@rpc("authority","call_remote","reliable")
func _execute(serial: int,command: String,args: Array) -> void:
	var ok:=false; var p=Util.Player(); var hud=Util.HUD()
	match command:
		"items":
			ok=true
			for name in args:
				if name not in ["alchemy_ingredient_gold","alchemy_ingredient_sulfur","alchemy_ingredient_mercury"] or _count(name)!=0: ok=false; break
				var item=load("res://resources/items/"+name+".tres").duplicate(true)
				ok=p.inventory_data.pick_up_item_data(item) and _count(name)==1
				print("ALCHEMY_DECLARED_ITEM_FIXTURE item=",name," category=",item.item_category," ResourceID=",item.get_instance_id()," natural_acquisition=false")
				if not ok: break
		"approach":
			ok=await _close_original() and _floor_place(_table().get_node("StaticBody3D"),true)
			await _delay(.3)
		"close": ok=await _close_original()
		"use": ok=_use_table(); await _delay(.4)
		"install_if_missing":
			ok=true
			for kind in range(5):
				if not _table()._ingredient_availability[kind] and _count(GOODS[kind])>0:
					ok=_use_table(); await _delay(.6); break
		"focus":
			ok=_use_table()
			if ok: ok=await _until(func():return p.in_focus(),3)
		"press":
			# Read the local first-use instructions without leaving the bench.
			for step in range(24):
				if not p.is_reading_messages() or hud._use_choice: break
				hud.next_message()
				await _delay(.15)
			ok=p.alive() and p.in_focus() and not p.is_reading_messages()
			for name in args:
				if not ok: break
				var control=_table().get_node(name)
				ok=control is Button3D and control.can_process() and control.trigger==_table()
				if ok: control.press(); await _delay(.12)
		"blood":
			var source=Util.World().get_node(BLOOD)
			var control=source.get_node("Cylinder_213/StaticBody3D")
			ok=_count("alchemy_ingredient_blood")==0 and _floor_place(control,true)
			await _delay(.3)
			ok=ok and p.alive() and p.global_position.distance_to(control.global_position)<3.0 and control.can_process()
			if ok:
				control.interact(); await _delay(.2)
				for step in range(8):
					if hud.messages.size()<=1: break
					hud.next_message(); await _delay(.15)
				ok=p.is_reading_messages() and hud._use_choice and hud._choice_events.has(source.event_sacrifice)
				if ok:
					for step in range(3):
						if hud._message_choice_idx==0: break
						hud.next_choice(true); await _delay(.1)
					ok=hud._message_choice_idx==0
					if ok:
						_blood_before=p.get_health(); hud.confirm_choice()
						ok=await _until(func():return _count("alchemy_ingredient_blood")==1 and not p.is_frozen(),5)
						_blood_after=p.get_health()
						print("ALCHEMY_ORIGINAL_BLOOD_DAMAGE before=",_blood_before," after=",_blood_after," no_health_write=true")
	print("ALCHEMY_OPERATION ",command," ok=",ok," state=",JSON.stringify(_observation()))
	if multiplayer.is_server(): _answers[serial]=ok
	else: _answer.rpc_id(1,serial,ok)

@rpc("any_peer","call_remote","reliable")
func _answer(serial: int,ok: bool) -> void:
	if multiplayer.is_server(): _answers[serial]=ok

func _party(label: String) -> void:
	_serial+=1; _rows.clear(); _observe.rpc(_serial,label)
	_check(await _until(func():return _rows.size()==2,6),"both alchemy observations "+label)
	for row in _rows.values(): _check(row.alive and not row.recovery and not row.get("fixture_failed",false),"living original actor and no protocol recovery "+str(row.peer))

@rpc("authority","call_local","reliable")
func _observe(serial: int,label: String) -> void:
	var row:=_observation(); row["fixture_failed"]=_failed
	print("ALCHEMY_CHAIN_SAMPLE ",label," ",JSON.stringify(row))
	var file=FileAccess.open("user://ALCHEMY_CHAIN_"+label+".json",FileAccess.WRITE); file.store_string(JSON.stringify(row,"  "))
	if multiplayer.is_server(): _rows[1]=row
	else: _observed.rpc_id(1,serial,row)
	if DisplayServer.get_name()!="headless":
		await RenderingServer.frame_post_draw
		if Util.Player()!=null: Util.Player().get_viewport().get_texture().get_image().save_png("user://ALCHEMY_CHAIN_"+label+".png")

@rpc("any_peer","call_remote","reliable")
func _observed(serial: int,row: Dictionary) -> void:
	if multiplayer.is_server() and serial==_serial: _rows[multiplayer.get_remote_sender_id()]=row

func _checkpoint(slot: int,reason: String) -> bool:
	if not _check(await _until(func():return _settled() and _session().get_node("SharedItems").ready_for_checkpoint(),20),"alchemy inventory checkpoint handshake ready"): return false
	return await _save(slot,reason)

func _reload(slot: int,label: String) -> bool:
	await _party("before_"+label)
	if _failed: return false
	var before: Dictionary=_rows.duplicate(true)
	if not _check(_saves().load_slot(slot),"actual whole alchemy checkpoint accepted"): return false
	if not _check(await _await_scene_ready(MAP) and await _until(_ready_service,20),"whole alchemy checkpoint and service rebound"): return false
	await _delay(1.3); await _party(label)
	if _failed: return false
	for peer in _rows:
		var row: Dictionary=_rows[peer]; var old: Dictionary=before[peer]
		_check(row.items==old.items and row.available==old.available and row.revision==old.revision,"whole checkpoint retains original items and permanent installation peer="+str(peer))
		_check(not row.busy and row.held==0 and not row.reading and not row.focused and row.pressed.is_empty(),"restore does not replay personal mixing or payment peer="+str(peer))
	return not _failed
