extends "res://scripts/coop/party_risk_case.gd"
## One natural wind-up per case. Only the two test players' positions are staged.
var arena
var watched: Node
var trace: Array = []
var previous: Array = []
var last_sample_ms := 0
var guest_rows: Array = []
var crossed_at := 0.0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	born = Time.get_ticks_msec()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--attack-window="): mode = arg.get_slice("=", 1)
	if mode == "wrath":
		arena = preload("res://scripts/coop/abyss_campaign_case.gd").new()
		arena.name = "Arena"
		add_child(arena)
		arena.set_process(false)

func _process(delta: float) -> void:
	super(delta)
	if not is_instance_valid(watched) or finished: return
	var npc = watched.npc
	var local = Util.Player()
	var remote = session().get_remote_players().values()
	if remote.size() != 1 or not is_instance_valid(npc) or local == null: return
	var state = [str(npc.state_machine.get_current_node()), watched.target_peer, local.get_health(), watched._attack_target_peer]
	var now = Time.get_ticks_msec()
	if state == previous and now-last_sample_ms < 75: return
	previous = state
	last_sample_ms = now
	var row = [Time.get_unix_time_from_system(),state[0],state[1],state[2],state[3],npc.global_position.distance_to(local.global_position),npc.global_position.distance_to(remote[0].global_position),npc.global_rotation.y]
	if mode=="wrath":
		row.append(npc.melee_area.get_overlapping_bodies().has(local))
		row.append(npc._player_in_close_melee_proximity())
	trace.append(row)
	print("ATTACK_SAMPLE ",JSON.stringify(row))

@rpc("authority","call_local","reliable")
func watch(path: String) -> void:
	watched = Util.World().get_node_or_null(NodePath(path))
	trace.clear()
	print("ATTACK_WATCH ",path," peer=",multiplayer.get_unique_id()," valid=",is_instance_valid(watched))

@rpc("authority","call_remote","reliable")
func send_rows() -> void:
	receive_rows.rpc_id(1,trace)

@rpc("any_peer","call_remote","reliable")
func receive_rows(rows: Array) -> void:
	if multiplayer.is_server() and multiplayer.get_remote_sender_id()==guest: guest_rows=rows

func run() -> void:
	guest = multiplayer.get_peers()[0]
	roster = [1,guest]
	var number = 4 if mode=="wrath" else 1
	var scene = "res://scenes/abyss/abyss%d.tscn" % number
	var ok = saves().load_slot(0 if mode=="wrath" else 3) and await until(func():return ready(scene) and not saves().loading(),65)
	if ok and mode=="wrath":
		fault = "original arena vote and encounter"
		arena.guest = guest
		arena.roster = roster
		arena.configure.rpc(guest)
		ok = await arena.press_switch(arena.VIEW+"abyss_button") and await arena.judge_action("arena") and await arena.together("arena_active")
	if ok:
		var net
		if mode=="wrath":
			net = Util.World().wrath.get_node_or_null("NpcNet")
		else:
			for candidate in Util.World().find_children("NpcNet","",true,false):
				var mob=candidate.npc
				if mob!=null and "ghoul" in str(mob.name).to_lower() and mob.can_process() and mob.is_visible_in_tree() and mob.alive() and not mob.friendly:
					net=candidate
					break
		fault="find living encounter actor"
		if net==null: ok=false
		elif mode=="wrath": ok=await sword_encounter(net)
		else: ok=await encounter(net)
	print("ATTACK_END ",mode," ",fault," crossed=",crossed_at)
	result.rpc(ok)

func encounter(net: Node) -> bool:
	var npc=net.npc
	var path=str(Util.World().get_path_to(net))
	fault="walkable bait position"
	var point=standing_point(npc,1.15)
	if point==null: return false
	watch.rpc(path)
	await delay(.35)
	stand.rpc_id(guest,point)
	fault="first original wind-up aimed at guest"
	if not await until(func():return net._attack_target_peer==guest and net._attack_target_remaining>.13,12): return false
	var actor=session().get_remote_players()[guest]
	var delta_to_guest=actor.global_position-npc.global_position
	delta_to_guest.y=0
	var offset=delta_to_guest.normalized().rotated(Vector3.UP,.35)*minf(.60,delta_to_guest.length()*.55)
	var floor_hit=floor_sample(npc.global_position+offset+Vector3.UP*1.6,3.5)
	fault="clear floor for approaching host"
	if not floor_hit.get("standing_clear",false) or floor_hit.normal[1]<.70: return false
	var xyz=floor_hit.position
	var before=npc.global_position.distance_to(Util.Player().global_position)
	stand(Vector3(xyz[0],xyz[1]+.04,xyz[2]))
	var host_d=npc.global_position.distance_to(Util.Player().global_position)
	var guest_d=npc.global_position.distance_to(actor.global_position)
	crossed_at=Time.get_unix_time_from_system()
	print("ATTACK_CROSS ",JSON.stringify([crossed_at,str(npc.state_machine.get_current_node()),net.target_peer,net._attack_target_remaining,before,host_d,guest_d]))
	fault="host overtakes guest during wind-up"
	if before<=guest_d or host_d>=guest_d or net.target_peer!=guest: return false
	await delay(1.65)
	send_rows.rpc_id(guest)
	fault="two endpoint traces available for hit attribution"
	return await until(func():return not guest_rows.is_empty() and not trace.is_empty(),4)

@rpc("authority","call_remote","reliable")
func step_inside(point: Vector3) -> void:
	var npc=watched.npc
	print("ATTACK_GUEST_STEP ",JSON.stringify([Time.get_unix_time_from_system(),str(npc.state_machine.get_current_node()),watched.target_peer,Util.Player().get_health(),npc.global_position.distance_to(Util.Player().global_position)]))
	stand(point)

func sword_encounter(net: Node) -> bool:
	var npc=net.npc
	var near=standing_point(npc,1.55)
	var far=standing_point(npc,7.0)
	fault="walkable sword setup"
	if near==null or far==null: return false
	watch.rpc(str(Util.World().get_path_to(net)))
	stand.rpc_id(guest,far)
	stand(near)
	fault="Wrath starts a weapon swing facing host"
	if not await until(func():return net.target_peer==1 and str(npc.state_machine.get_current_node()) in ["attack_weapon1","attack_weapon2","attack_weapon3"],10): return false
	var delta_to_host=Util.Player().global_position-npc.global_position
	delta_to_host.y=0
	var offset=delta_to_host.normalized().rotated(Vector3.UP,.30)*minf(.65,delta_to_host.length()*.6)
	var floor_hit=floor_sample(npc.global_position+offset+Vector3.UP*1.6,3.5)
	fault="walkable sword approach"
	if not floor_hit.get("standing_clear",false) or floor_hit.normal[1]<.70: return false
	var xyz=floor_hit.position
	crossed_at=Time.get_unix_time_from_system()
	print("ATTACK_SWORD ",JSON.stringify([crossed_at,str(npc.state_machine.get_current_node()),net.target_peer,Util.Player().get_health()]))
	step_inside.rpc_id(guest,Vector3(xyz[0],xyz[1]+.04,xyz[2]))
	await delay(1.6)
	send_rows.rpc_id(guest)
	fault="two sword traces for area/proximity and damage adjudication"
	return await until(func():return not guest_rows.is_empty() and not trace.is_empty(),4)
