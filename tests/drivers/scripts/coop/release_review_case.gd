extends "res://scripts/coop/altar_revival_case.gd"
## PRIVATE release review. Real save/load, natural owl doors and rescue APIs;
## declared inventory/status/death fixtures, no natural playthrough claim.
const Validation = preload("res://scripts/coop/checkpoint_validation.gd")
var audit_rows: Dictionary = {}

func _ready() -> void:
	process_mode=Node.PROCESS_MODE_ALWAYS
	started=Time.get_ticks_msec()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--release-review-case="):case_name=arg.get_slice("=",1)
		elif arg.begins_with("--release-review-players="):players=int(arg.get_slice("=",1))
	if case_name.is_empty():set_process(false);return
	TranslationServer.set_locale("zh_CN")
	print("RELEASE_REVIEW_SCOPE actual multiplayer checkpoint, original doors/circle/rescue; declared placement, items, personal states and corruption; headless, not cross-PC or natural campaign")

func _process(delta: float) -> void:
	super(delta)
	if auto_vote and session()!=null and session().is_online() and Util.Player()!=null:
		var travel=session().get_node("TravelCoordinator")
		if travel._phase=="voting" and not travel._local_voted and not life().is_dead(multiplayer.get_unique_id()):travel.vote(true)

@rpc("authority","call_local","reliable")
func audit_action(action: String,index: int=0) -> void:
	var p=Util.Player()
	match action:
		"tilt":
			p.rotation.x=.35;p.rotation.z=.8
			p.eye.rotation.x=.4;p.eye.rotation.z=1.1
		"seed":
			p.last_drawn_symbol=[TransformationCircle.Symbol.AETHER,TransformationCircle.Symbol.SULFUR,TransformationCircle.Symbol.SALT,TransformationCircle.Symbol.LUNA][index]
			p.set_symbol_level(p.last_drawn_symbol,2)
			for i in index+1:p.apply_orb_upgrade("health")
			p.set_health(65+index);p.set_sanity(85-index*12)
			p._psychosis_level=index%2;p._psychosis_wearoff_timer=200+index
			p._psychosis_apply_timer=100
			p.set_status_effect(G.StatusEffect.DEPRESSION,index%2==1)
			p.set_nootropics();p.grant_ailment_immunity(G.StatusEffect.POISONED,200+index)
			p.add_note(load("res://resources/notes/recipe_medicine1.tres"))
			p.give_item("weapon_knife");p.give_item("ammo_9mm")
			Util.open_external_storage()
			for i in index+2:
				check(p.storage_inventory_data.pick_up_item_data(Items.item_table.gauze.duplicate()),"nonempty personal storage")
			for page in range(1,p.storage_inventory_pages.size()):
				# Original empty pages acquire their grid through the tab UI.
				# Do not insert into an uninitialized InventoryData fixture.
				Util.InventoryStorage().tab_buttons[page].emit_signal("pressed")
				var stored=Items.item_table.ammo_9mm.duplicate(true);stored.quantity=page+index+1
				check(p.storage_inventory_pages[page].pick_up_item_data(stored),"original storage page populated "+str(page))
			Util.InventoryStorage().tab_buttons[0].emit_signal("pressed")
			Util.close_external_storage()
		"mutate":
			p.set_health(20);p.set_sanity(90);p.last_drawn_symbol=TransformationCircle.Symbol.NONE
			p._psychosis_level=0;p._nootropics_wear_off_timer=0;p._ailment_immunity.clear()
			p.set_status_effect(G.StatusEffect.DEPRESSION,false);p.give_item("gauze")
		"capture":
			var part=saves()._player_part()
			var row={"part":part,"dead":p._dead,"hp":p.get_health(),"rotation":[p.rotation.x,p.rotation.z,p.eye.rotation.x,p.eye.rotation.z],"wallet":p.get_item_count("silver_coin"),"scarabs":p.get_item_count("scarab")}
			if multiplayer.is_server():audit_rows[1]=row
			else:audit_reply.rpc_id(1,row)

@rpc("any_peer","call_remote","reliable")
func audit_reply(row: Dictionary) -> void:
	if multiplayer.is_server():audit_rows[multiplayer.get_remote_sender_id()]=row

func collect() -> Dictionary:
	audit_rows.clear();audit_action.rpc("capture")
	check(await until(func():return audit_rows.size()==players,12),"complete independent personal captures")
	return audit_rows.duplicate(true)

func run() -> void:
	roster=[1]
	for peer in multiplayer.get_peers():roster.append(peer)
	guest=roster[1]
	if case_name=="cold":
		var expected=saves()._read_body(3)
		if check(not expected.is_empty(),"cold previous composite checkpoint exists"):
			current_scene=expected.scene
			if check(saves().load_slot(3),"cold real group load accepted") and check(await until(settled,85),"cold entire cohort released"):await verify_body(expected)
		finish(not failed);return
	if not check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL),"new review party"):finish(false);return
	if not check(await until(func():return ready(TUTORIAL),80),"opening checkpoint ready"):finish(false);return
	current_scene=DARK;_fixture_entry.rpc(DARK)
	if not check(await until(settled,70),"declared original dark-room ready"):finish(false);return
	command.rpc("setup");await delay(.5)
	if case_name=="lifecycle":await lifecycle()
	elif case_name=="full":await composite()
	else:check(false,"known review case")
	finish(not failed)

func lifecycle() -> void:
	if not await setup_circle():return
	if not await down([guest]):return
	control.rpc("vote");ctrl(1,"near",OWL_DOOR);send(1,"add","token_owl");await delay(.6)
	ctrl(1,"door",OWL_DOOR)
	if not check(await until(func():return not owl_door().is_locked and not owl_door().is_busy(),20),"actual owl token unlock"):return
	clear_dialogue.rpc();await delay(.4);ctrl(1,"door",OWL_DOOR);current_scene=OWL
	if not check(await until(settled,70),"real voted door carries downed guest"):return
	check(life().can_rescue(guest),"downed guest remains rescuable after travel")
	await place_rescuers();rescue().request(guest)
	if not check(await until(func():return not rescue()._dead(rescue()._player(guest)) and not rescue().is_busy(),12),"post-travel gauze rescue"):return
	await delay(2)
	var rows=await collect();check(not rows[guest].dead and rows[guest].hp==10,"travel death flag cannot down rescued guest again")
	# Reverse authority through the natural return door.
	if not await down([1]):return
	var back="ViewportContainer/Viewport/NavigationRegion3D/Door"
	clear_dialogue.rpc();ctrl(guest,"near",back);await delay(.4);ctrl(guest,"door",back);current_scene=DARK
	if not check(await until(settled,70),"living guest leads downed host through return door"):return
	await place_rescuers();send(guest,"rescue",1)
	if not check(await until(func():return not Util.Player()._dead and not rescue().is_busy(),12),"post-travel guest rescues host"):return
	await delay(2);check(not Util.Player()._dead and Util.Player().get_health()==10,"host stays rescued")
	control.rpc("near",circle_path);await delay(.5)
	if not await down([guest]):return
	audit_action.rpc_id(guest,"tilt");await delay(.2)
	if not await ui_revive(1):return
	rows=await collect()
	check(not rows[guest].dead and rows[guest].hp==50,"copper saved downed guest at half HP")
	for angle in rows[guest].rotation:check(absf(float(angle))<.01,"copper revival clears body and eye tilt")
	if await restore_now(2):
		rows=await collect()
		for angle in rows[guest].rotation:check(absf(float(angle))<.01,"repeat load retains upright revival")

func composite() -> void:
	for i in roster.size():
		if roster[i]==1:audit_action("seed",i)
		else:audit_action.rpc_id(roster[i],"seed",i)
	var wallet=session().get_node("PurchaseCoordinator")
	wallet._enroll_members();wallet.account.credit("release-review-world-income",23)
	check(wallet.account.transfer("review-gift",saves().player_id,saves().player_id_for_peer(guest),4),"distinct personal wallets")
	wallet.account.credit("release-review-scarab-income",7,"scarab")
	check(wallet.account.transfer("review-scarab-gift",saves().player_id_for_peer(guest),saves().player_id,2,"scarab"),"distinct personal scarab purses")
	wallet._broadcast_balance()
	session().get_node("SharedItems").authorize_scripted_reward("accessory_white_feather_ring")
	await delay(3);clear_dialogue.rpc();await delay(.5)
	if not await save_now(3):return
	var expected=saves()._read_body(3)
	check(expected.players.size()==players,"every stable identity in checkpoint")
	# Validate source file completeness before a new checkpoint can be committed.
	var files=saves()._stock_save()
	check(Validation.captured_files(files,Util.Player()),"complete original frozen files accepted")
	var broken=files.duplicate(true);broken.inventory="{\"found_symbols\":\"\"}\n"
	check(not Validation.captured_files(broken,Util.Player()),"valid-JSON truncated inventory rejected")
	broken=files.duplicate(true);broken.storage0=""
	check(not Validation.captured_files(broken,Util.Player()),"missing nonempty personal storage rejected")
	for cycle in 2:
		audit_action.rpc("mutate");await delay(.4)
		if not await restore_now(3):return
		await verify_body(expected)
	# A checksum-correct but invalid visited-map extension must be rejected
	# before touching the current world; preserve the earlier valid backup.
	var path=saves().mp_path(3)
	check(Store.write(path,expected,saves()._valid_body),"create known-good backup")
	var invalid=expected.duplicate(true)
	var lines=str(invalid.host.data).split("\n")
	var worlds:Dictionary=JSON.parse_string(lines[3])
	worlds["res://scenes/review_unvisited.scn"]={"state":[{"coop_pressure":{"version":1,"members":99}}]}
	lines[3]=JSON.stringify(worlds);invalid.host.data="\n".join(lines)
	check(not saves()._valid_body(invalid),"visited-map malformed extension rejected before load")
	check(Store.write(path,invalid),"private checksum-valid corruption stimulus")
	var backup_digest=FileAccess.get_sha256(path+".bak")
	check(Validation.same(saves()._read_body(3),expected),"logical corruption uses known-good backup")
	check(Store.write(path,expected,saves()._valid_body),"new valid save after backup recovery")
	check(FileAccess.get_sha256(path+".bak")==backup_digest,"invalid primary never displaces valid backup")
	check(not Store.write(path,invalid,saves()._valid_body),"invalid new body cannot be committed")
	if await restore_now(3):await verify_body(expected)

func verify_body(body: Dictionary) -> void:
	var rows=await collect()
	for peer in rows:
		var expected:Dictionary=body.players[saves().player_id_for_peer(peer)]
		var actual:Dictionary=rows[peer].part
		check(not actual.is_empty(),"restored personal capture valid")
		if actual.is_empty():continue
		check(canonical_files(actual.files)==canonical_files(expected.files),"all inventory/storage/notes/attachments fields restored by identity")
		for key in ["receipts","wallet_receipts","narrative"]:check(Validation.same(actual[key],expected[key]),"complete personal "+key)
		for key in ["last_drawn_symbol","_orb_health_upgrades","_orb_damage_upgrades","_orb_stamina_upgrades"]:
			check(expected.player.has(key) and Validation.same(actual.player.get(key),expected.player[key]),"personal stat restored "+key)
		var a=actual.player.coop_personal_effects;var b=expected.player.coop_personal_effects
		for key in ["psychosis","depression"]:check(a[key]==b[key],"own mental state "+key)
		for key in ["_psychosis_wearoff_timer","_nootropics_wear_off_timer"]:
			check(float(a[key])<=float(b[key])+.5 and float(a[key])>float(b[key])-20,"remaining personal effect timer "+key)
		check(a.immunity.keys()==b.immunity.keys(),"personal immunity identities preserved")
		check(rows[peer].wallet==int(body.team_wallet.balances[saves().player_id_for_peer(peer)]),"exact individual wallet")
		check(rows[peer].scarabs==int(body.team_wallet.scarabs[saves().player_id_for_peer(peer)]),"exact individual scarab purse")
	check(Validation.same(session().get_node("PurchaseCoordinator").serialize_campaign(),body.team_wallet),"whole income transfer shop ledger restored")
	check(Validation.same(session().get_node("SharedItems").serialize_ledger(),body.reward_ledger),"whole reward and personal source ledgers restored")
