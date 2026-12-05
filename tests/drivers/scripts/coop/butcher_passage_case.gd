extends "res://scripts/coop/full_campaign_material_fixture.gd"

const SCENE := "res://scenes/slaughterhouse/slaughterhouse3.scn"
const GUARD := "ViewportContainer/Viewport/NavigationRegion3D/slaughterhouse3/butcher_guard"
var moved := false
var denied := false

func _ready() -> void:
	if "--butcher-passage-four" not in OS.get_cmdline_user_args():
		set_process(false)
		return
	players = 4
	started = Time.get_ticks_msec()

func guard() -> Node3D: return Util.World().get_node(GUARD)

@rpc("authority","call_local","reliable")
func at_door() -> void:
	clear_dialogue()
	var p := Util.Player()
	p.global_position = guard().global_position + Vector3.RIGHT * 1.8
	p.velocity = Vector3.ZERO
	moved = false
	denied = false

@rpc("authority","call_local","reliable")
func use_door(mode: String) -> void:
	var p := Util.Player()
	var g := guard()
	var button = g.get_node("StaticBody3D")
	if mode in ["mask","approve"]:
		var item := "head_butcher_mask" if mode == "mask" else "body_butcher_apron"
		if not p.has_item(item):
			if not check(p.give_item(item), "costume fixture fits inventory"): return
		if not check(await until(func(): return p.has_item(item),2), "original item check sees costume"): return
	if mode == "follow":
		# Older checkpoints saved the button with inherited process mode.
		var legacy := {}
		FS.save_default(button,legacy)
		button.save_vars(legacy)
		legacy.process_mode = Node.PROCESS_MODE_INHERIT
		FS.load_default(button,legacy)
		button.load_vars(legacy)
		if not check(not (p.has_item("head_butcher_mask") and p.has_item("body_butcher_apron")), "follower lacks full costume"): return
	button.interact()
	if mode != "follow":
		if not check(await until(func():return p.is_reading_messages() and not p.hud.messages.is_empty(),2), "original dialogue visible"): return
		print("GATE_DIALOGUE ",mode," ",p.hud.messages)
		denied = p.is_reading_messages() and g.visible
		for i in 12:
			if not p.is_reading_messages(): break
			p.hud.simple_message.visible_ratio = 1.0
			p.hud.next_message()
			await delay(0.15)
	await delay(1.0)
	moved = p.global_position.distance_to(g.global_position) < 0.8 and not p.is_frozen()

@rpc("authority","call_local","reliable")
func observe(id: int) -> void:
	var g := guard()
	var button = g.get_node("StaticBody3D")
	var shape = button.get_node("CollisionShape3D")
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape.shape
	q.transform = shape.global_transform
	q.collision_mask = button.collision_layer
	var reachable := false
	for hit in g.get_world_3d().direct_space_state.intersect_shape(q,64):
		if hit.collider == button: reachable = true
	var row := {"away":not g.visible and g.process_mode == Node.PROCESS_MODE_DISABLED,
		"collider":reachable, "moved":moved, "denied":denied}
	if multiplayer.is_server(): reports[1] = row
	else: report.rpc_id(1,id,row)

func snapshot() -> Dictionary:
	sample_id += 1
	reports.clear()
	observe.rpc(sample_id)
	check(await until(func():return reports.size()==4,5), "four observations")
	print("GATE_OBSERVATIONS ",reports)
	return reports.duplicate(true)

func press(peer: int, mode: String) -> void:
	use_door.rpc_id(peer,mode)
	await delay(5.0)

func run() -> void:
	roster = [1]
	roster.append_array(multiplayer.get_peers())
	if not check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL),"tutorial start"): finish(false); return
	if not check(await until(func():return ready(TUTORIAL),75),"tutorial checkpoint"): finish(false); return
	_fixture_entry.rpc(SCENE)
	if not check(await until(func():return ready(SCENE),75),"original guard map"): finish(false); return
	if not check(await until(func():return session().get_node("SharedItems").ready_for_checkpoint(),20),"equipment sync settled"): finish(false); return
	if not await save_group(2): finish(false); return
	for opener in [roster[1],1]:
		at_door.rpc()
		await delay(0.6)
		await press(opener,"mask")
		var refused := await snapshot()
		if not check(refused[opener].denied and not refused[opener].away and not refused[opener].moved,"mask alone refused"): finish(false); return
		await press(opener,"approve")
		var opened := await snapshot()
		for row in opened.values():
			if not check(row.away and row.collider,"guard dismissed and physical use collider remains"): finish(false); return
		if not check(opened[opener].moved,"disguised first entrant crossed"): finish(false); return
		if not check(await until(func():return session().get_node("SharedItems").ready_for_checkpoint(),20),"admitted state settled"): finish(false); return
		if not await save_group(3): finish(false); return
		if not await restore_group(3,SCENE): finish(false); return
		at_door.rpc()
		await delay(0.7)
		var restored := await snapshot()
		for row in restored.values():
			if not check(row.away and row.collider,"saved admission retained on reload"): finish(false); return
		for peer in roster:
			if peer != opener: use_door.rpc_id(peer,"follow")
		await delay(1.8)
		var crossed := await snapshot()
		for peer in roster:
			if peer != opener and not check(crossed[peer].moved,"teammate without costume crossed and regained control"): finish(false); return
		if opener != 1 and not await restore_group(2,SCENE): finish(false); return
	finish(not failed)
