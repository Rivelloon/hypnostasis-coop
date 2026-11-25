extends "res://scripts/coop/full_campaign_material_fixture.gd"
## PRIVATE original lighthouse stage fixture; no gameplay flags or NPC changes.
const LIGHTHOUSE := "res://scenes/lighthouse/lighthouse1.tscn"
const SEED_PATH := "ViewportContainer/Viewport/NavigationRegion3D/SeedInteract"
var seed_variant := "grow"
var grow_entries := 0
func _ready() -> void:
	process_mode=Node.PROCESS_MODE_ALWAYS
	started=Time.get_ticks_msec()
	var enabled=false
	for arg in OS.get_cmdline_user_args():
		if arg=="--late-case=lighthouse": enabled=true
		elif arg.begins_with("--late-players="): players=int(arg.get_slice("=",1))
		elif arg.begins_with("--seed-variant="): seed_variant=arg.get_slice("=",1)
	if not enabled: set_process(false); return
	case_name="lighthouse"
	print("LIGHTHOUSE_SCOPE ISOLATED_STAGE_FIXTURE real tutorial checkpoint then declared map/item/floor fixtures; not earned seed or natural travel")
func seed_node() -> Node: return Util.World().get_node(SEED_PATH)
func check(ok: bool,label: String) -> bool:
	print("LIGHTHOUSE_CHECK ","PASS " if ok else "FAIL ",role," ",label)
	failed=failed or not ok
	return ok
func save_open() -> bool:
	return not saves().saving() and not saves().loading() and not saves()._travel_busy() and not saves()._anyone_arriving() and not saves()._inventory_busy() and session().get_node("SharedItems").ready_for_checkpoint()
@rpc("authority","call_local","reliable")
func seed_place(kind: String) -> void:
	var source=seed_node().get_node("Node3D" if kind=="plant" else "TriggerArea/CollisionShape3D")
	var ok=floor_near(source)
	if ok and kind=="grow":
		var local=source.to_local(Util.Player().global_position+Vector3.UP)
		var half=source.shape.size*.5
		if abs(local.x)>half.x or abs(local.y)>half.y or abs(local.z)>half.z: operation_error="grow fixture floor lies outside original Area"
	print("LIGHTHOUSE_PLACEMENT_ACK ",role," kind=",kind," ok=",ok," error=",operation_error)
@rpc("authority","call_local","reliable")
func watch_growth() -> void:
	seed_node().get_node("TriggerArea").body_entered.connect(_seed_body)
func _seed_body(body: Node3D) -> void:
	if body==Util.Player(): grow_entries+=1
@rpc("authority","call_local","reliable")
func seed_press() -> void:
	if operation_error!="": return
	seed_node().get_node("Node3D").interact()
@rpc("authority","call_local","reliable")
func sample(id: int,label: String) -> void:
	var n=seed_node()
	var row={"role":role,"operation_error":operation_error,"dead":not Util.Player().alive(),"scene":Util.World().scene_file_path,"planted":n._seed_planted,"seed_visible":n.seed.visible,"grown":n.tree.visible,"tree_process":n.tree.process_mode,"seed_count":int(session().get_node("SharedProgress")._read_keychain(Util.Player()).get("unsettling_seed",0)),"busy":n.is_busy(),"failed":n.requires_checkpoint(),"revision":n._revision,"grow_entries":grow_entries,"reading":Util.Player().is_reading_messages()}
	var file=FileAccess.open("user://lighthouse_"+label+".json",FileAccess.WRITE)
	file.store_string(JSON.stringify(row));file.close()
	print("LIGHTHOUSE_SAMPLE ",label," ",JSON.stringify(row))
	if multiplayer.is_server(): reports[1]=row
	else: report.rpc_id(1,id,row)
func run() -> void:
	roster=[1]
	for peer in multiplayer.get_peers(): roster.append(peer)
	if not check(seed_variant in ["grow","restore_planted"],"known bounded stage case"): finish(false); return
	if not check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL),"normal tutorial bootstrap"): finish(false); return
	if not check(await until(func():return ready(TUTORIAL),80),"real tutorial initial checkpoint"): finish(false); return
	_fixture_entry.rpc(LIGHTHOUSE)
	if not check(await until(func():return ready(LIGHTHOUSE) and seed_node()._joined and seed_node()._welcomed.size()==players-1,80),"all lighthouse source handshakes"): finish(false); return
	seed_place.rpc("plant"); await delay(.1)
	if not await collect("initial_placement"): finish(false); return
	for row in reports.values():
		if not check(not row.planted and not row.grown and row.seed_count==0,"fresh original unplanted stage"): finish(false); return
	# Ordinary item API fixture; one shared key, not one per player.
	give_fixture("unsettling_seed")
	if not check(await until(save_open,20),"checkpoint delivery admission settled"): finish(false); return
	await delay(.5)
	if not await collect("one_shared_seed"): finish(false); return
	for row in reports.values():
		if not check(row.seed_count==1,"exactly one shared keychain seed projected"): finish(false); return
	seed_press.rpc()
	if not check(await until(func():return seed_node()._seed_planted and not seed_node().is_busy(),15),"one host removal and all exact-keycount commit ACKs"): finish(false); return
	clear_dialogue.rpc();await delay(.1)
	if not await collect("planted_not_grown"): finish(false); return
	for row in reports.values():
		if not check(row.planted and row.seed_visible and not row.grown and row.seed_count==0 and row.revision==1,"original live plant is distinct from tree growth; only one shared seed consumed"): finish(false); return
	if seed_variant=="grow":
		watch_growth.rpc();seed_place.rpc("grow");await delay(.2)
		if not await collect("grow_body_placement"): finish(false); return
		if not check(await until(func():return seed_node().tree.visible and not seed_node().is_busy(),15),"actual original lower Area grows the tree"): finish(false); return
		if not await collect("grown"): finish(false); return
		var entries=0
		for row in reports.values():
			entries+=int(row.grow_entries)
			if not check(row.grown and row.revision==2 and row.seed_count==0,"one shared growth stage without another consumption"): finish(false); return
		if not check(entries>0,"real body_entered observed; no direct grow command"): finish(false); return
	if not check(await until(save_open,20),"complete original save guards ready"): finish(false); return
	if not await save_group(1): finish(false); return
	if not await restore_group(1,LIGHTHOUSE): finish(false); return
	if not check(await until(func():return seed_node()._joined and seed_node()._welcomed.size()==players-1 and not seed_node().is_busy(),20),"restored source cohort handshake"): finish(false); return
	if not await collect("whole_restored"): finish(false); return
	for row in reports.values():
		if not check(row.planted and row.seed_visible and row.grown and row.seed_count==0,"original planted persistence restores grown tree, never restores spent seed"): finish(false); return
	finish(not failed)
@rpc("authority","call_local","reliable")
func _finish(ok: bool) -> void:
	if finished:return
	finished=true
	print("LIGHTHOUSE_FINAL ",role," ",ok and not failed)
	await delay(.5)
	get_tree().quit(0 if ok and not failed else 2)
