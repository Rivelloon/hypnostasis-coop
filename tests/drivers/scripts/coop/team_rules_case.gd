extends "res://scripts/coop/contact_detail.gd"

var team_reports := {}
var step := 0
var ok := true
const Lobby = preload("res://scripts/mp/ui/lobby_panel.gd")

@rpc("authority","call_local","reliable")
func lobby_check() -> void:
	Lobby.open(get_tree())
	await delay(.2)
	var menu = get_tree().root.get_node(Lobby.NODE_NAME)
	var check = menu._team_rule
	var host := multiplayer.is_server()
	print("TEAM_MENU ", [check.visible, check.disabled, host])
	if not check.visible or check.disabled == host: print("TEAM_FAIL menu")
	if host:
		check.button_pressed = true
		check.button_pressed = false
	menu._close()

@rpc("authority","call_local","reliable")
func type_line(send: bool) -> void:
	var panel = session().get_node("Chat/Panel")
	panel._send_key(panel._chat_key(), "")
	await delay(.2)
	if not panel._open:
		print("TEAM_FAIL chat did not open")
		return
	panel._send_key(KEY_W, "w")
	await delay(.12)
	if Input.is_action_pressed("forward"): print("TEAM_FAIL moved while typing")
	panel._field.text = ""
	panel._field.insert_text_at_caret(("房主" if multiplayer.is_server() else "队友") if send else "取消")
	panel._send_key(KEY_ENTER if send else KEY_ESCAPE, "")
	await delay(.2)
	if panel._open or InputMap.action_get_events("use").is_empty(): print("TEAM_FAIL input restoration")

func aim_at_teammate() -> void:
	var p = Util.Player()
	var r = session().get_remote_players().values()[0]
	var dir: Vector3 = (r.global_position + Vector3.UP * 1.2 - p.raycast.global_position).normalized()
	p.eye.global_rotation.y = atan2(-dir.x,-dir.z)
	p.cam.rotation.x = asin(dir.y)
	await get_tree().physics_frame
	p.raycast.force_raycast_update()

@rpc("authority","call_local","reliable")
func knife() -> void:
	await aim_at_teammate()
	var p = Util.Player()
	# Trigger the authored knife contact frame; the ray and its damage run normally.
	p.weapon_knife.hit_check(p.raycast, p.weapon_knife.dmg)

@rpc("authority","call_local","reliable")
func shot() -> void:
	await aim_at_teammate()
	var p = Util.Player()
	var w = p.get_active_weapon()
	if w == null: print("TEAM_FAIL unarmed"); return
	var before: int = w.clip1()
	Input.action_press("fire1")
	await get_tree().physics_frame
	await get_tree().physics_frame
	Input.action_release("fire1")
	await delay(.35)
	print("TEAM_ROUND ", [before, w.clip1()])
	if w.clip1() != before-1: print("TEAM_FAIL no round fired")

@rpc("authority","call_local","reliable")
func bomb() -> void:
	await place_bomb(false)

@rpc("authority","call_local","reliable")
func nail() -> void:
	await place_bomb(true)

func place_bomb(is_nail: bool) -> void:
	var leaf := "throwable_nail_bomb" if is_nail else "throwable_pipe_bomb"
	var b = load("res://entities/throwables/" + leaf + ".tscn").instantiate()
	var r = session().get_remote_players().values()[0]
	var to_shooter: Vector3 = (Util.Player().global_position - r.global_position).normalized()
	var pos: Vector3 = r.global_position + Vector3.UP*.5 + to_shooter*1.1
	b.freeze = true
	b.position = Util.World().to_local(pos) if Util.World() is Node3D else pos
	Util.World().add_child(b)
	b.global_position = pos
	await delay(.8)
	if is_nail: b.draw_particles()
	else: b.detonate()

@rpc("authority","call_local","reliable")
func measure(ticket: int) -> void:
	var chat = session().get_node("Chat")
	var lines := []
	for entry in chat.history:
		if entry.kind == chat.Kind.SAY: lines.append([entry.id,entry.text])
	var data = [Util.Player().get_health(), session().friendly_fire, lines]
	if multiplayer.is_server(): team_reports[1] = data
	else: reply.rpc_id(1,ticket,data)

@rpc("any_peer","call_remote","reliable")
func reply(ticket: int, data: Array) -> void:
	if ticket == step and multiplayer.get_remote_sender_id() == guest: team_reports[guest] = data

func team_sample() -> Dictionary:
	step += 1
	team_reports.clear()
	measure.rpc(step)
	await until(func():return team_reports.size()==2,3)
	return team_reports.duplicate(true)

func run() -> void:
	guest=multiplayer.get_peers()[0]
	roster=[1,guest]
	lobby_check.rpc()
	await delay(.8)
	if not await restore_branch(): print("TEAM_FAIL restore"); completed.rpc(); return
	serial+=1
	ready_for_action.rpc(serial)
	await until(func():return paired_ready.size()==2,12)
	var extra := "--team-extra" in OS.get_cmdline_user_args()
	var nail_only := "--team-nail" in OS.get_cmdline_user_args()
	var pos=point_for(Util.Player(),1.12 if extra and not nail_only else 3.6)
	if pos==null: print("TEAM_FAIL positions"); completed.rpc(); return
	stand.rpc_id(guest,pos)
	await delay(.8)
	var direct_only := "--team-direct" in OS.get_cmdline_user_args()
	if not extra and not direct_only:
		type_line(true)
		await delay(.9)
		type_line.rpc_id(guest,true)
		await delay(.9)
		type_line.rpc_id(guest,false)
		await delay(.9)
		var initial=await team_sample()
		var expected=[[1,"房主"],[guest,"队友"]]
		for role in roster:
			if initial.get(role,[]).size()!=3 or initial[role][2]!=expected or initial[role][1]: ok=false
		print("TEAM_CHAT ",JSON.stringify(initial))
	var weapons := ["knife","nail"] if extra else ["shot","bomb"]
	if nail_only: weapons = ["nail"]
	if direct_only: weapons = ["shot","knife"]
	for kind in weapons:
		if direct_only and kind == "knife":
			var knife_floor = point_for(Util.Player(), 1.12)
			if knife_floor == null: print("TEAM_FAIL no knife lane"); break
			stand.rpc_id(guest,knife_floor)
			await delay(.8)
		if kind == "nail" and not nail_only:
			var clear_floor=point_for(Util.Player(),3.6)
			if clear_floor==null: print("TEAM_FAIL no bomb lane"); break
			stand.rpc_id(guest,clear_floor)
			await delay(.8)
		for enabled in [false,true]:
			session().set_friendly_fire(enabled)
			await delay(.45)
			for shooter in roster:
				branch_health.rpc()
				await delay(.25)
				var before=await team_sample()
				if shooter==1:call(kind)
				else:rpc_id(shooter,kind)
				await delay(1.7)
				var after=await team_sample()
				var victim=guest if shooter==1 else 1
				var lost: float = before[victim][0]-after[victim][0]
				print("TEAM_HIT ",JSON.stringify([kind,enabled,shooter==1,before[victim][0],after[victim][0],lost]))
				if after[victim][1]!=enabled or (lost>0)!=enabled: ok=false
	session().set_friendly_fire(false)
	if ok: accepted.rpc()
	else: print("TEAM_FAIL assertions")
	completed.rpc()

@rpc("authority","call_local","reliable")
func accepted() -> void:
	print("TEAM_RULES_ACCEPTED")
