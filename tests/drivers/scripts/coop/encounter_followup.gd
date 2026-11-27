extends "res://scripts/coop/monster_recheck_extra.gd"

# Filter out transient prewarm nodes. Observe bodies still in the world a frame later.
var live_shots := {}
var active_watch := ""
var next_contact_timing := 0

func trace_child(ref: WeakRef,key: String,asset: String,ordinal: int) -> void:
	super(ref,key,asset,ordinal)
	await get_tree().physics_frame
	var shot=ref.get_ref()
	if key==label and is_instance_valid(shot) and shot.is_inside_tree():
		live_shots[asset]=ref

func _physics_process(delta: float) -> void:
	super(delta)
	if label.is_empty() or not is_instance_valid(observed) or Time.get_ticks_msec()<next_contact_timing:return
	next_contact_timing=Time.get_ticks_msec()+150
	var a=observed
	var p=Util.Player()
	var actor_net=a.get_node_or_null("NpcNet")
	var target=actor_net.target_peer if actor_net else 0
	var body=actor_net.players().get(target) if actor_net else null
	var aim=Util.get_forward(a).dot(a.global_position.direction_to(body.global_position)) if is_instance_valid(body) else null
	stamp("contact timing",[a.get("_flinch_serial"),a.get("_has_landed"),a.get("_grabbed_player"),a.get("_has_burst"),a.get("_attack_gen"),a.get("_is_stage_two"),p.is_invincible(),p.is_frozen(),target,aim])
	if active_watch==label and a.has_method("_is_player_looking_at_self"):
		p.eye.look_at(a.global_position+Vector3.UP*.8)
		stamp("danger gates",[a.get("passive"),a.get("_harmless_window"),a._can_catch_player(),a._is_player_looking_at_self()])

@rpc("authority","call_local","reliable")
func local_gaze() -> void:
	active_watch=label

@rpc("authority","call_local","reliable")
func native_bleeding() -> void:
	Util.Player().set_status_effect(G.StatusEffect.BLEEDING,true)

func near_opposite(a: Node, point: Vector3) -> Vector3:
	return a.global_position + (a.global_position-point)*.85

func test_action(a: Node,id: String,lead: int,other: int,near: Vector3,path: String) -> void:
	var far=point_for(a,7)
	if far==null:far=near+Vector3.RIGHT*7
	match id:
		"butcher_rabbit","ghoul_female","writhe","butcher","creation","cure","hatred","folded","cradle","hollow","duality","abomination","dark_beast","surgeon":
			if id=="dark_beast" and not a._fight_started:a.emit("start")
			if id=="butcher":
				if lead==1:native_bleeding()
				else:native_bleeding.rpc_id(lead)
			place(other,far+Vector3.UP*14)
			place(lead,far if id in ["abomination","writhe","hollow","duality"] else near)
			await delay(.45)
			var net=a.get_node_or_null("NpcNet")
			if not net:block(label,"no network selector");return
			if id!="folded":net.notice(lead)
			if not await until(func():return is_instance_valid(a) and net.target_peer==lead,5):block(label,"specified natural target not acquired");return
			var ok=true
			if id in ["creation","cure","hatred","butcher_rabbit"]:
				var clips={"creation":"abnormal_attack2","cure":"attack_multiple","hatred":"attack_wide","butcher_rabbit":"attack_chainsaw"}
				ok=await start_clip(a,clips[id])
			elif id=="hollow" or id=="duality":
				var asset="projectile_hollow_orb" if id=="hollow" else "projectile_fear_ball"
				if id=="duality":await start_clip(a,"attack_sorcery")
				ok=await until(func():return live_shots.has(asset) and is_instance_valid(live_shots[asset].get_ref()) and live_shots[asset].get_ref().has_meta("mp_id"),9)
			elif id=="writhe":
				ok=await until(func():return is_instance_valid(a) and a._grabbed_player,15)
			elif id=="abomination":
				ok=await until(func():return is_instance_valid(a) and str(a.state_machine.get_current_node())=="run",8)
			elif id=="cradle":
				place(lead,a.global_position+Util.get_forward(a)*1.3)
				ok=await until(func():return is_instance_valid(a) and a._has_burst,5)
			elif id=="dark_beast":
				ok=await until(func():return is_instance_valid(a) and not a._invulnerable,12)
				if ok:ok=await start_clip(a,"attack_shockwave")
			else:await delay(.7)
			if not ok:block(label,"original action or live numbered projectile missing before exchange");return
			stamp("exchange",[lead,other,str(a.state_machine.get_current_node()),net.target_peer,str(a.global_position)])
			place(other,near)
			if id in ["butcher_rabbit","ghoul_female","writhe","cure","hollow","folded"]:
				if lead==guest:
					depart.rpc_id(guest)
					await until(func():return not multiplayer.get_peers().has(guest),3)
					leaving=multiplayer.get_peers().is_empty()
				else:death()
			else:place(lead,near_opposite(a,near) if id in ["hatred","creation","duality"] else far)
			await delay(6)
		"froggy":
			var stand_at=gun_station(a)
			if stand_at==null:block(label,"native gun ray has no target");return
			place(other,far);place(lead,stand_at)
			await delay(.4)
			peer_event(lead,path,"weapon")
			await delay(3)
		"stasis_trap":
			var muzzle=a.range_attack_entity_start_node
			if not muzzle:block(label,"no original muzzle");return
			var base=muzzle.global_position-Vector3.UP*.85
			place(lead,base+Util.get_forward(a)*2);place(other,base+Util.get_forward(a)*4)
			await delay(.6)
			stamp("one host dispatch",children_seen.duplicate())
			a.emit("fire")
			await delay(2)
		"rotten":
			var parent=a.get_parent()
			var areas=parent.find_children("*","CollisionShape3D",true,false).filter(func(s):return s.get_parent() is Area3D and not a.is_ancestor_of(s) and not s.disabled)
			if not a.hanging or areas.is_empty():block(label,"original drop sensor not available");return
			position_at.rpc(areas[0].global_position)
			if not await until(func():return is_instance_valid(a) and a._has_landed,5):block(label,"fall did not finish");return
			var ground=point_for(a,1.3)
			if ground==null:block(label,"no visible station after landing");return
			place(lead,ground);place(other,ground+Vector3.RIGHT*.4)
			await delay(4)
		"masked":
			stamp("gambling actor",[path,a.get("personality"),a.get("mode"),a.get("type")])
			place(lead,near);place(other,near+Vector3.RIGHT*.4)
			await delay(.5)
			if lead==1:eye_contact(path)
			else:eye_contact.rpc_id(lead,path)
			await delay(.35)
			if other==1:eye_contact(path)
			else:eye_contact.rpc_id(other,path)
			await delay(2)
		"dolores_haunt":
			place(lead,near);place(other,far)
			if lead==1:local_gaze()
			else:local_gaze.rpc_id(lead)
			await delay(9)
		"hanged","butcher_bear","mannequin7","mishap","alcoholic","negative","negative2","vicar","anemone","cultist","rupture","butcher_frog":
			await remaining(a,id,lead,other,near,far,path)

func remaining(a: Node,id: String,lead: int,other: int,near: Vector3,far: Vector3,path: String) -> void:
	match id:
		"hanged":
			for n in actors_for(id):
				stamp("authored drop",[str(Util.World().get_path_to(n)),str(n.get("drop_reference")),n.is_visible_in_tree(),n.can_process()])
				if n.get("drop_reference"):
					place(lead,n.drop_reference.global_position);place(other,far)
					await delay(4)
		"mannequin7":
			Util.World()._release_mannequins()
			for n in actors_for(id):stamp("after original release",[str(Util.World().get_path_to(n)),n.can_process(),n._held,n._inactive_timer])
			place(lead,near);place(other,far);await delay(9)
		"butcher_bear":
			stamp("arena roster",[actors_for("butcher").size(),actors_for("butcher_bear").size(),actors_for("butcher_frog").size(),actors_for("butcher_rabbit").size()])
		"mishap":
			for n in actors_for(id):
				stamp("fall state",[str(Util.World().get_path_to(n)),str(n.global_position),n.get("is_spawned_from_rupture"),n.is_on_floor(),str(n.get("velocity"))])
			await super.special_case(a,id,lead,other,near,path)
		"alcoholic":
			for n in actors_for(id):
				stamp("weapon census",[str(Util.World().get_path_to(n)),n.weapon_type])
				if int(n.weapon_type)==1:
					var pair=cast_pair(n)
					if pair.size()!=2:continue
					place(lead,pair[0]);place(other,pair[1]);n.net.notice(lead)
					await start_clip(n,"throw");await delay(4);return
			block(label,"no original brick thrower with two clear stations")
		"negative":
			for node in a.find_children("*","AnimationPlayer",true,false):
				for anim_name in node.get_animation_list():
					var anim=node.get_animation(anim_name)
					for t in anim.get_track_count():
						if anim.track_get_type(t)!=Animation.TYPE_METHOD:continue
						for idx in anim.track_get_key_count(t):
							var method=anim.method_track_get_name(t,idx)
							if str(method).contains("flame"):stamp("authored flame track",[anim_name,str(anim.track_get_path(t)),str(method),str(anim.method_track_get_params(t,idx))])
			place(lead,near);place(other,far);a.net.notice(lead)
			await delay(6)
		"negative2":
			place(lead,near);place(other,far)
			await delay(1.5);place(other,near);place(lead,far);await delay(3)
		"vicar":
			place(lead,near);place(other,far)
			# Use the native alchemy start callback after the two players are in place.
			for i in 3:
				if not is_instance_valid(a) or a.dead():return
				a._minimum_attack_interval=0
				a._on_animation_start("attack_alchemy")
				stamp("alchemy callback",[i,a.net.target_peer])
				await delay(4)
		"anemone":
			await super.special_case(a,id,lead,other,near,path)
		"cultist":
			var key="SourceExitEye"
			var p=a.global_position+Vector3.UP
			a._mp_spawn_blood_eye(key,p,lead);session().scene_rpc(a,"_net_blood_eye",[key,p,lead])
			await delay(.5)
			if not Util.World().has_node(key):block(label,"eye never live");return
			place(lead,p);place(other,far)
			remove_caster.rpc(path)
			await delay(3)
			stamp("after caster removed",[Util.World().has_node(path),Util.World().has_node(key)])
		"rupture":
			await shooting(a,id,"attack_laser",lead,other,near)
			await delay(5)
			for n in actors_for("mishap"):
				var net=n.get_node_or_null("NpcNet")
				stamp("summon after landing",[str(n.name),net.target_peer if net else 0,n.get("is_spawned_from_rupture")])
		"butcher_frog":
			await danger_zone(a,id,lead,other,near)

@rpc("authority","call_local","reliable")
func remove_caster(path: String) -> void:
	var caster=Util.World().get_node_or_null(path)
	if caster:caster.queue_free()

func special_case(a: Node,id: String,lead: int,other: int,near: Vector3,path: String) -> void:
	live_shots.clear()
	if id=="torcher":
		await super(a,id,lead,other,near,path)
		return
	if id=="negative2" and ":arm" in label:
		var index=0 if ":armR:" in label else 1
		halt_brain.rpc(path)
		place(other,a.global_position+Vector3.RIGHT*12)
		if lead==1:follow_arm(path,index)
		else:follow_arm.rpc_id(lead,path,index)
		await delay(.8)
		stamp("arm owner",[index,lead])
		a._register_attack2_hit()
		await delay(1.7)
		follow_arm.rpc(path,-1)
		return
	if id=="dolores_haunt" and a.passive:block(label,"selected haunt is passive");return
	await test_action(a,id,lead,other,near,path)
