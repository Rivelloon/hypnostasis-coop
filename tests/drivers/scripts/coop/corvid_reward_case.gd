extends "res://scripts/coop/full_campaign_material_fixture.gd"
## PRIVATE: original apartment NPC exchange callback and original spawned pickup.
## Only map placement and the eye input are fixtures; no quest completion writes.
const APARTMENT := "res://scenes/apartment/apartment1.scn"
const EYE := "corvid_eyeball"
const TABLET := "small_tablet_corvid"
var rows: Dictionary = {}

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	started = Time.get_ticks_msec()
	if not "--corvid-reward-test" in OS.get_cmdline_user_args(): set_process(false); return
	case_name = "corvid_reward"
	players = 3

func corvid() -> Node: return Util.World().get_node("NPCs/crow_male")
func reward() -> Node: return corvid().event_give_eyeball
func drops() -> Array:
	var out: Array = []
	for node in Util.World().find_children("*", "Node3D", true, false):
		if node is PickUp and not node.is_queued_for_deletion() and node.item_data != null and node.item_data.unique_name == TABLET: out.append(node)
	return out
func settled() -> bool:
	return ready(APARTMENT) and not saves().saving() and not saves().loading() and not saves()._inventory_busy() and session().get_node("SharedItems").ready_for_checkpoint()
func send(peer: int, action: String) -> void:
	if peer == 1: act(action)
	else: act.rpc_id(peer, action)

@rpc("authority", "call_local", "reliable")
func act(action: String) -> void:
	match action:
		"exchange":
			if not check(Util.Player().give_item(EYE), "fixture eye added to actual inventory"): return
			if not check(await until(func():return Util.Player().has_item(EYE), 5), "original inventory lookup sees eye before talk"): return
			# Enter the authored focus/dialogue first: its terminal show_eye
			# callback assumes a valid focus object when it calls Player.unfocus.
			corvid().emit("interact")
			# Advance queued pickup/tutorial messages before ending the exchange.
			for page in range(100):
				await delay(.1)
				var hud = Util.HUD()
				if hud._event_message_end == reward():
					print("CORVID_DIALOGUE_CALLBACK: original exchange active")
					hud.end_multiple_messages()
					return
				if hud.messages.size() > 0 and not hud._use_choice: hud.next_message()
			print("CORVID_DIALOGUE_DIAGNOSTIC ", JSON.stringify({"eye":item_count(EYE),"has_eye":Util.Player().has_item(EYE),"reading":Util.Player().is_reading_messages(),"messages":Util.HUD().messages,"queue":Util.HUD().message_queue.size(),"choice":Util.HUD()._use_choice,"end_event":str(Util.HUD()._event_message_end),"expected":str(reward())}))
			check(false, "authored exchange dialogue reached HUD")
		"retry": reward().custom_activate()
		"near":
			if drops().size() == 1:
				Util.Player().global_position = drops()[0].global_position + Vector3(0,0,.6)
				Util.Player().velocity = Vector3.ZERO
		"collect":
			if drops().size() == 1: drops()[0].interact()

@rpc("authority", "call_local", "reliable")
func inspect_reward() -> void:
	var data := {"drops":drops().size(), "eye":item_count(EYE), "tablet":item_count(TABLET), "given":corvid()._has_given_corvid_eyeball, "spawned":reward()._coop_corvid_reward_spawned, "busy":reward().is_busy()}
	if multiplayer.is_server(): rows[1] = data
	else: report_reward.rpc_id(1, data)

@rpc("any_peer", "call_remote", "reliable")
func report_reward(data: Dictionary) -> void:
	if multiplayer.is_server() and multiplayer.get_remote_sender_id() in roster: rows[multiplayer.get_remote_sender_id()] = data

func gather(label: String) -> bool:
	rows.clear(); inspect_reward.rpc()
	var ok = await until(func(): return rows.size() == players, 6)
	print("CORVID_REWARD_SNAPSHOT ", label, " ", JSON.stringify(rows))
	return check(ok, "all endpoint reward states " + label)

func run() -> void:
	roster = [1]
	for peer in multiplayer.get_peers(): roster.append(peer)
	if not check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL), "new tutorial checkpoint"): finish(false); return
	if not check(await until(func():return ready(TUTORIAL), 70), "tutorial ready"): finish(false); return
	_fixture_entry.rpc(APARTMENT)
	if not check(await until(settled, 70), "original apartment ready"): finish(false); return
	if not await save_group(0): finish(false); return
	for donor in [int(roster[1]), 1]:
		if donor == 1 and not await restore_group(0, APARTMENT): finish(false); return
		if not check(await until(settled,20),"post-load narrative and reward readiness before interaction"):finish(false);return
		send(donor, "exchange")
		if not check(await until(func():return drops().size()==1 and corvid()._has_given_corvid_eyeball and settled(), 15), "original exchange creates tablet once donor="+str(donor)):
			await gather("failed_exchange")
			var tx=reward().get_node("CoopRewardTransaction")
			print("CORVID_TX_DIAGNOSTIC ",JSON.stringify({"context":tx.context(),"local":tx._local,"job":tx._job,"failed":tx._failed}))
			for service in get_tree().get_nodes_in_group("CoopInventoryTransactions")+get_tree().get_nodes_in_group("CoopNarrativeSequences"):
				if service.has_method("is_busy") and service.is_busy():print("CORVID_BUSY_SERVICE ",service.get_path())
			finish(false);return
		await delay(1)
		if not await gather("spawned_"+str(donor)): finish(false); return
		for peer in roster: check(rows[peer].drops==1 and not rows[peer].busy and rows[peer].given, "tablet and committed NPC state visible to endpoint "+str(peer))
		check(rows[donor].eye==0, "donor eye removed by original callback")
		act.rpc("retry"); await delay(1)
		check(drops().size()==1, "simultaneous retries do not multiply unique reward")
		if not await save_group(1) or not await restore_group(1, APARTMENT): finish(false); return
		act.rpc("retry"); await delay(1)
		check(drops().size()==1 and reward()._coop_corvid_reward_spawned, "spawn receipt and one world pickup survive load")
		send(int(roster[2]), "near"); await delay(.8); send(int(roster[2]), "collect"); await delay(1.5)
		if not await gather("collected_"+str(donor)): finish(false); return
		var count := 0
		for peer in roster: count += int(rows[peer].tablet)
		check(count==1 and drops().is_empty(), "one teammate collects the unique physical tablet")
		if not await save_group(2) or not await restore_group(2, APARTMENT): finish(false); return
		act.rpc("retry"); await delay(1)
		if not await gather("reload_collected_"+str(donor)): finish(false); return
		count=0
		for peer in roster: count += int(rows[peer].tablet)
		check(count==1 and drops().is_empty(), "collected reward does not respawn after load/retry")
	finish(not failed)
