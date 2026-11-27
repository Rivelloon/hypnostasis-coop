extends "res://scripts/coop/encounter_mechanisms.gd"

var watch_spell := false
var spell_refs := []
var haunt_watch := false
var haunt_victim := false
var saw_grab := false
var capture_peer := 0
var current_lead := 0
var last_haunt := []
var last_tenth := 0

func on_entity_added(node: Node) -> void:
	super(node)
	if watch_spell and node is Node3D and node.scene_file_path.ends_with("projectile_cultist_ground_flame.tscn"):
		measure_flame_floor.call_deferred(weakref(node))
	if not watch_spell or not node is Node3D or not node.has_meta("mp_id"): return
	var asset = node.scene_file_path.get_file()
	if not asset.begins_with("projectile_cultist_"): return
	var ref = weakref(node)
	spell_refs.append(ref)
	if multiplayer.is_server() and audit_phase=="single flame" and "--vicar-intercept" in OS.get_cmdline_user_args():
		cross_flame.call_deferred(ref)
	var id = str(node.get_meta("mp_id"))
	stamp("spell birth",[id,asset,node.get_meta("mp_target_peer"),str(node.get_script().resource_path)])
	node.tree_exiting.connect(spell_left.bind(ref,id))
	for body in [node]+node.find_children("*","Area3D",true,false):
		if body.has_signal("body_entered"): body.body_entered.connect(spell_contact.bind(ref,id))

func measure_flame_floor(ref: WeakRef) -> void:
	var fire=ref.get_ref()
	if is_instance_valid(fire):stamp("spell floor",str(fire.global_position))

# At a known distance ahead of a real shot, put the chosen participant's
# capsule across the flight path; keep terrain, impact and damage unmodified.
func cross_flame(ref: WeakRef) -> void:
	for frame in 6:
		await get_tree().physics_frame
		var shot=ref.get_ref()
		if not is_instance_valid(shot):return
		if shot.linear_velocity.length()<.5:continue
		var direction=shot.linear_velocity.normalized()
		var ahead=shot.global_position+direction*2.2
		var at=ahead-Vector3.UP
		var peer=int(shot.get_meta("mp_target_peer"))
		stamp("intercept station",[peer,str(shot.global_position),str(direction),str(at),shot.collision_mask,Util.Player().collision_layer])
		place(peer,at)
		return

func spell_contact(body: Node,ref: WeakRef,id: String) -> void:
	var shot = ref.get_ref()
	if is_instance_valid(shot):
		stamp("spell contact",[id,str(shot.global_position),str(body.get_path()) if body.is_inside_tree() else str(body.name),body==Util.Player()])

func spell_left(ref: WeakRef,id: String) -> void:
	var shot = ref.get_ref()
	if is_instance_valid(shot):
		stamp("spell end",[id,str(shot.global_position),Util.Player().get_health()])

func _physics_process(delta: float) -> void:
	super(delta)
	if label.is_empty() or not is_instance_valid(observed): return
	var player = Util.Player()
	if not is_instance_valid(player): return
	if haunt_watch:
		var a = observed
		# Danger windows follow each local player. Only the designated victim turns.
		var offset = a.global_position-player.global_position
		offset.y=0
		if offset.length_squared()>.00001 and a._danger_timer>0 and player.alive() and not player.is_frozen():
			player.eye.look_at(player.eye.global_position+offset*(1 if haunt_victim else -1),Vector3.UP)
		var state=[a._active,a.can_process(),a.passive,a._harmless_window,a._danger_timer>0,a._can_catch_player(),a._is_player_looking_at_self(),a._dead,player.is_frozen(),player.alive(),player.in_focus(),Util.FL_GODMODE]
		if state!=last_haunt:
			stamp("haunt state",[state,a._look_timer,a.look_grace_time,a._sound_timer,str(player.global_position)])
			last_haunt=state
		if a._dead and not saw_grab:
			saw_grab=true
			if haunt_victim and "--capture-input" in OS.get_cmdline_user_args():
				if multiplayer.is_server():capture_peer=1
				else:notify_capture.rpc_id(1)
	if watch_spell and Time.get_ticks_msec()>=last_tenth:
		last_tenth=Time.get_ticks_msec()+60
		for ref in spell_refs.duplicate():
			var shot=ref.get_ref()
			if not is_instance_valid(shot):spell_refs.erase(ref);continue
			var other=session().get_remote_players().values()
			if other.size()==1:stamp("spell flight",[shot.get_meta("mp_id"),str(shot.global_position),str(player.global_position),str(other[0].global_position)])

@rpc("authority","call_local","reliable")
func watch_haunt(victim: int) -> void:
	haunt_victim = multiplayer.get_unique_id()==victim
	haunt_watch=true
	saw_grab=false
	last_haunt=[]

@rpc("any_peer","call_remote","reliable")
func notify_capture() -> void:
	if multiplayer.is_server() and multiplayer.get_remote_sender_id()==current_lead:
		capture_peer=current_lead

@rpc("authority","call_local","reliable")
func normal_input() -> void:
	var player=Util.Player()
	position_at(null)
	var initial=player.global_position
	var direction="left" if audit_phase=="input after lethal hit" else "right"
	Input.action_press(direction)
	await delay(.5)
	Input.action_release(direction)
	stamp("survivor input",[player.alive(),player.is_frozen(),initial.distance_to(player.global_position),str(initial),str(player.global_position),Util.World().scene_file_path])

@rpc("authority","call_local","reliable")
func quiet_caster(path: String) -> void:
	var a=Util.World().get_node(path)
	a.set_physics_process(false)
	a.anim_tree.active=false
	watch_spell=true

func trial(raw: String) -> void:
	var kind=raw.get_slice(":",0)
	var lead=1 if "--gap-host" in OS.get_cmdline_user_args() else guest
	var other=guest if lead==1 else 1
	var key=raw+(":host" if lead==1 else ":guest")
	if not await restore_branch():block(key,"restore");return
	var a=original_instance(kind)
	if not is_instance_valid(a):block(key,"actor absent");return
	var path=str(Util.World().get_path_to(a))
	begin_window.rpc(key,path)
	shield_others.rpc(path)
	branch_health.rpc()
	var near=point_for(a,2)
	if near==null:near=a.global_position+Vector3.RIGHT*2
	match kind:
		"dolores_haunt":
			serial+=1
			paired_ready.clear()
			ready_for_action.rpc(serial)
			await until(func():return paired_ready.size()==2,12)
			stamp("haunt entry",[path,a._active,a.can_process(),a.passive,paired_ready])
			current_lead=lead
			if "--capture-input" in OS.get_cmdline_user_args() and not "--haunt-entry-stations" in OS.get_cmdline_user_args():
				var safe_floor=find_stage()
				if safe_floor!=null:
					place(other,safe_floor)
					place(lead,safe_floor+Vector3.UP*2)
			watch_haunt.rpc(lead)
			if "--capture-input" in OS.get_cmdline_user_args():
				if not await until(func():return capture_peer==lead,26):
					block(key,"dangerous contact not observed");close_or_depart();return
				phase.rpc("input during capture")
				if other==1:await normal_input()
				else:normal_input.rpc_id(other)
				await delay(3.3)
				phase.rpc("input after lethal hit")
			else:await delay(28)
			if other==1:await normal_input()
			else:normal_input.rpc_id(other)
			await delay(.8)
		"abomination":
			var far=point_for(a,8)
			if far==null:far=near+Vector3.RIGHT*6
			place(other,far+Vector3.UP*20)
			place(lead,far)
			a.net.notice(lead)
			var running=await until(func():return a.net.target_peer==lead and a.state_machine.get_current_node()=="run",14)
			if running:
				var side=(far-a.global_position).normalized().rotated(Vector3.UP,PI*.48)
				var side_floor=floor_near(a.global_position+side*4)
				if side_floor==null:side_floor=near
				phase.rpc("side exchange")
				place(other,side_floor)
				place(lead,far+Vector3.UP*20)
				a.net.notice(other)
				await delay(4)
			else:block(key,"run before exchange absent")
		"vicar":
			var family=raw.get_slice(":",1)
			var at=point_for(a,4.5)
			if at==null:at=near
			if "--vicar-open-line" in OS.get_cmdline_user_args():
				var muzzle = a.range_attack_entity_start_node.global_position
				for step in 16:
					var axis = Vector3.RIGHT.rotated(Vector3.UP,step*TAU/16)
					var point = muzzle + axis*2.6
					if not Util.trace_line(muzzle,axis,a.get_world_3d().direct_space_state,3.1,1).hit:
						at = point-Vector3.UP*1.0
						break
			place(lead,at)
			place(other,at+Vector3.RIGHT*7+Vector3.UP*2)
			a.net.notice(lead)
			if await until(func():return a.net.target_peer==lead,6):
				quiet_caster.rpc(path)
				# Let existing casts finish, then tag one use of the original firing path.
				await delay(7)
				branch_health.rpc()
				var cast={"swarm":[a._spell_swarm,0,0,NPCBase.RangeAttackAimMode.CUSTOM],"flame":[a._spell_flame,300,1,0],"spiral":[a._spell_spiral,100,0,0]}[family]
				a.range_attack_entity=cast[0]
				phase.rpc("single "+family)
				stamp("cast lock",[lead,a.net.target_peer,str(a.range_attack_entity_start_node.global_position),str(a.net.target.global_position),a._in_flinch(),a.dead()])
				a.range_attack(2,cast[1],cast[2],cast[3])
				await delay(9)
			else:block(key,"spell lock absent")
	close_or_depart()

