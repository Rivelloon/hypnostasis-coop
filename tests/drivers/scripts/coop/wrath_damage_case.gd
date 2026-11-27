extends "res://scripts/coop/target_field_gaps.gd"
## Private two-endpoint trials. Product callbacks deliver every hit.
var trial := ""
var watching := false
var boss: Node3D
var stations := []
var keep_near := false
var last_pose := ""

func _ready() -> void:
	super()
	get_tree().node_added.connect(track_entity)

func _process(delta: float) -> void:
	super(delta)
	if not watching: return
	var p=Util.Player()
	if is_instance_valid(p) and p.alive() and p.get_health()<p.MAX_HEALTH:
		p.set_health(p.MAX_HEALTH)
	if not trial.is_empty() and is_instance_valid(boss):
		var pose=String(boss.state_machine.get_current_node())
		if pose!=last_pose:
			last_pose=pose
			probe("pose",[pose,str(boss.global_position)])

func probe(kind: String, data: Array) -> void:
	print("WRATH_MEASURE ",JSON.stringify([trial,kind,Engine.get_physics_frames(),data]))

func track_entity(n: Node) -> void:
	if trial.is_empty() or not n is Node3D: return
	var path=n.scene_file_path.get_file().get_basename()
	if path not in ["projectile_holy_sword","particle_flame_pillar","particle_flame_pillar_prespawn"]:return
	watch_area.call_deferred(weakref(n),trial,path)

func watch_area(ref: WeakRef, tag: String, kind: String) -> void:
	var n=ref.get_ref()
	if not is_instance_valid(n) or tag!=trial: return
	var area=n.find_child("TriggerAreaHurt",true,false)
	probe("spawn",[kind,String(n.name),str(n.global_position),n.get_meta("mp_target_peer",0)])
	if area!=null:
		var collision=area.find_children("*","CollisionShape3D",true,false)
		var radius=collision[0].shape.get("radius") if not collision.is_empty() else null
		probe("area",[kind,String(n.name),area.damage,area.hurt_interval,area.damage_type,radius])
		area.body_entered.connect(observed_entry.bind(tag,kind,String(n.name)))
		area.body_exited.connect(observed_exit.bind(tag,kind,String(n.name)))

func observed_entry(body: Node, tag: String, kind: String, id: String) -> void:
	if trial==tag and body==Util.Player():
		probe("enter",[kind,id,str(body.global_position),body.get_health()])

func observed_exit(body: Node, tag: String, kind: String, id: String) -> void:
	if trial==tag and body==Util.Player():probe("exit",[kind,id])

@rpc("authority","call_local","reliable")
func prepare_arena(path: String) -> void:
	boss=Util.World().get_node(path)
	watching=true
	Util.FL_GODMODE=false
	for net_node in Util.World().find_children("NpcNet","",true,false):
		var actor=net_node.get_parent()
		if actor!=boss: actor.process_mode=Node.PROCESS_MODE_DISABLED
	branch_health()

@rpc("authority","call_local","reliable")
func sample_period(tag: String, point: Vector3) -> void:
	trial=tag
	keep_near=false
	last_pose=""
	station_at(point)
	var p=Util.Player()
	for effect in G.StatusEffect.values():
		if p.has_status_effect(effect): p.cure_status_effect(effect)
	p.set_meta("wrath_measure",tag)
	branch_health()
	probe("begin",[str(point),p.get_health(),p.alive(),p.is_invincible(),boss._is_stage_two])

@rpc("authority","call_local","reliable")
func end_period() -> void:
	probe("end",[Util.Player().get_health(),Util.Player().alive(),str(boss.global_position),str(Util.Player().global_position)])
	Util.Player().remove_meta("wrath_measure")
	trial=""
	keep_near=false

func begin_for(peer: int,tag: String,point: Vector3) -> void:
	if peer==1:sample_period(tag,point)
	else:sample_period.rpc_id(peer,tag,point)

@rpc("authority","call_local","reliable")
func follow_hitbox(enabled: bool) -> void:
	keep_near=enabled

func _physics_process(delta: float) -> void:
	if keep_near and is_instance_valid(boss):
		# Stand within the original close-melee volume for the whole damage window.
		station=boss.global_position+Vector3.UP*.06+boss.global_basis.z.normalized()*.6
	super(delta)

func trace_sync(net: Node,tag: String) -> void:
	while trial==tag and is_instance_valid(net):
		net._host_sync(.15)
		await delay(.09)

func clean_effects() -> void:
	for node in Util.World().get_children():
		if node.scene_file_path.get_file().get_basename() in ["projectile_holy_sword","particle_flame_pillar","particle_flame_pillar_prespawn"]:
			node.queue_free()

@rpc("authority","call_local","reliable")
func reset_window() -> void:
	clean_effects()
	if multiplayer.is_server(): boss.state_machine.start("idle_weapon",true)

func one_move(move: String, victim: int) -> void:
	# Drain earlier authored timers with both players outside every hit box.
	for i in roster.size(): station_peer(roster[i],stations[0]+Vector3(i*6,16,20))
	reset_window.rpc()
	await delay(4.5)
	reset_window.rpc()
	boss.global_position=stations[0]
	boss.global_rotation.y=0.0
	boss._velocity_override=Vector3.ZERO
	var net=boss.get_node("NpcNet")
	net._host_sync(.2)
	var other=guest if victim==1 else 1
	var tag="%s/%s/%s"%[suite,move,role_id(victim)]
	var contact=stations[1]
	var outside=stations[2]
	if move not in ["attack_summon","spell_teleport"]:
		outside=stations[0]+Vector3(14,0,14)
	if move=="attack_ground":
		var pits=Util.World().get_node("FlamePits").get_children()
		var pit=pits[0]
		for node in pits:
			if node.global_position.distance_to(stations[0])<pit.global_position.distance_to(stations[0]):
				pit=node
		contact=pit.global_position+Vector3.UP*.05
		outside=boss.global_position+Vector3.UP*18
	begin_for(victim,tag,contact)
	begin_for(other,tag,outside)
	await delay(.35)
	# Select the intended participant for this independent attack.
	net.target=peer_body(victim)
	net.target_peer=victim
	net._host_sync(.2)
	trace_sync(net,tag)
	if move in ["attack_weapon1","attack_weapon2","attack_weapon3","attack_excalibur","hyper_attack"]:
		if victim==1:follow_hitbox(true)
		else:follow_hitbox.rpc_id(guest,true)
	await delay(.25)
	probe("request",[move,role_id(net.target_peer),str(contact),str(outside)])
	if move=="spell_teleport":
		boss._do_spell_teleport()
	elif move=="hyper_attack":
		boss.hyper_attack()
	elif move=="intercept":
		boss.state_machine.start("attack_summon",true)
		await delay(1.85)
		var swords=Util.World().get_children().filter(func(n):return n.scene_file_path.ends_with("/projectile_holy_sword.tscn"))
		if swords.size()==3:
			var front: Vector3=swords[0].global_position.lerp(contact,.76)
			front.y=contact.y
			station_peer(other,front)
			probe("interposer",[str(front),str(contact),str(swords[0].global_position)])
	elif move=="excalibur_fire":
		boss.state_machine.start("attack_excalibur",true)
		await delay(2.75)
		var previews=Util.World().get_children().filter(func(n):return n.scene_file_path.ends_with("/particle_flame_pillar_prespawn.tscn"))
		if previews.size()==5:
			station_peer(victim,previews[2].global_position+Vector3.UP*.05)
		probe("line_previews",[previews.size()])
	else:
		boss.state_machine.start(move,true)
	var duration={"attack_summon":6.5,"intercept":5.0,"attack_ground":5.0,"attack_excalibur":2.85,"excalibur_fire":2.45,"hyper_attack":1.3,"spell_teleport":3.6}.get(move,1.35)
	await delay(duration)
	await both(tag,boss)
	end_period.rpc()
	await delay(.18)

func run() -> void:
	assign_roster()
	if not await restore_branch():
		event("setup_failed",[suite,"restore"])
		completed.rpc()
		return
	home_world=Util.World()
	boss=target_for("masked_wrath")
	prepare_arena.rpc(path_of(boss))
	await delay(.4)
	stations=arena_stations(boss)
	if stations.size()!=3:
		event("setup_failed",[suite,"floor"])
		completed.rpc()
		return
	for i in roster.size(): station_peer(roster[i],stations[0]+Vector3(i*6,0,20))
	if suite not in ["wrath-sword","wrath-intercept"]:
		boss.take_damage(ceili(boss._health)+1,1,true)
		await until(func():return boss._is_stage_two and not boss._in_transform,18)
		await delay(.7)
		var rows=await both("wrath_phase",boss)
		if rows.size()!=2 or not rows[1]._is_stage_two or not rows[2]._is_stage_two:
			event("setup_failed",[suite,"stage two"])
			completed.rpc()
			return
	boss.set_physics_process(false)
	# Ignore casts the boss began during its real phase transition.
	for i in roster.size(): station_peer(roster[i],stations[0]+Vector3(i*6,18,18))
	reset_window.rpc()
	await delay(6)
	var moves={"wrath-sword":["attack_summon"],"wrath-intercept":["intercept"],"archangel-blades":["attack_weapon1","attack_weapon2","attack_weapon3","attack_excalibur"],"archangel-magic":["attack_summon","attack_ground","excalibur_fire","spell_teleport","hyper_attack"]}[suite]
	for move in moves:
		for victim in roster:await one_move(move,victim)
	release_positions.rpc()
	fix_pass.rpc("Wrath damage collection "+suite)
	completed.rpc()
