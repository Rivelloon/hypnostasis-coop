extends "res://scripts/coop/monster_event_case.gd"
## Wait for the condition before intervening. Each run is a fresh private copy.
@rpc("authority","call_local","reliable")
func disconnect_endpoint() -> void:
	event("disconnect_endpoint",multiplayer.get_unique_id())
	print("CONTACT_COLLECTION_FINISHED")
	get_tree().quit()

func selection(a: Node) -> Array:
	var net=a.get_node_or_null("NpcNet")
	return [path_of(a),role_id(net.target_peer) if net else null,str(a.global_position),a.get("_grabbed_player"),a.get("_has_leaped"),a.get("_exploding"),a.get("_exploded"),a.get("_flinch_serial"),a.get("_attack_gen")]

func samples(tag: String, list: Array) -> void:
	var rows=[]
	for a in list:
		if is_instance_valid(a):rows.append(selection(a))
	event(tag,rows)

func conditional() -> void:
	var id=suite
	var lead=1 if "--gap-host" in OS.get_cmdline_user_args() else guest
	var other=guest if lead==1 else 1
	if id in ["despair","cultist"]:
		build_stage.rpc()
		if not await fresh(id):return
		natural_burn_clock.rpc()
		var parent=specimen
		var net=parent.get_node("NpcNet")
		station_peer(guest,ORIGIN+Vector3(0,0,3))
		station_peer(1,ORIGIN+Vector3(12,0,7))
		await delay(.5)
		net.notice(guest)
		net._pick_target(3)
		net._host_sync(.2)
		if net.target_peer!=guest:event("condition_block","caster failed to lock guest");return
		var children=[]
		if id=="despair":
			for i in 2:
				parent._spawn_shadow_figure()
				await delay(.55)
			for c in parent._active_shadows:
				if is_instance_valid(c):children.append(c)
		else:
			var tag="GapEye"
			parent._mp_spawn_blood_eye(tag,ORIGIN+Vector3(0,2,1),guest)
			session().scene_rpc(parent,"_net_blood_eye",[tag,ORIGIN+Vector3(0,2,1),guest])
			await delay(.7)
			var eye=Util.World().get_node_or_null(tag)
			if eye:children.append(eye)
		if children.is_empty():event("condition_block","no spawned children");return
		var group=[parent]+children
		for a in group:await both("before_drop",a)
		disconnect_endpoint.rpc_id(guest)
		await until(func():return not multiplayer.get_peers().has(guest),4)
		roster.erase(guest)
		station_peer(1,ORIGIN+Vector3(0,0,3))
		for i in 5:
			await delay(.6)
			if is_instance_valid(parent):
				net._pick_target(.6)
				for child in children:
					if is_instance_valid(child) and child.get_node_or_null("NpcNet"):child.get_node("NpcNet")._pick_target(.6)
			for a in group:
				if is_instance_valid(a):await both("after_drop_"+str(i),a)
		return
	var a=target_for(id)
	if id=="hanged":
		for candidate in actors_for(id):
			if candidate.get("drop_reference")!=null:
				a=candidate;break
	if not a:event("condition_block",[id,"original actor unavailable"]);return
	var near=point_for(a,1.25)
	var far=point_for(a,7)
	if id=="hanged" and a.get("drop_reference")!=null:
		near=floor_at(a.drop_reference.global_position,4)
	if near==null or far==null:event("condition_block",[id,"two clear stations unavailable"]);return
	var path=path_of(a)
	watch_original.rpc(path)
	station_peer(other,far)
	if id=="mishap" or id=="butcher_bear":
		var group=actors_for("mishap" if id=="mishap" else "butcher")
		var partner=null
		for b in group:
			if b!=a and b.can_process() and b.is_visible_in_tree():partner=b;break
		if not partner:event("condition_block",[id,"second active actor unavailable"]);return
		var second=point_for(partner,2)
		if second==null:return
		station_peer(lead,near)
		station_peer(other,second)
		for i in 5:
			await delay(.6)
			if is_instance_valid(a) and is_instance_valid(partner):
				await both("parallel_first",a)
				await both("parallel_second",partner)
		return
	station_peer(lead,near)
	if id=="trauma" or id=="writhe":
		var prop="_exploding" if id=="trauma" else "_grabbed_player"
		if not await until(func():return is_instance_valid(a) and a.get(prop)==true,6):
			event("condition_block",[id,"natural "+prop+" never became true"]);return
		samples("condition_reached",[a])
		if id=="writhe" and lead==guest:
			disconnect_endpoint.rpc_id(guest)
			await until(func():return not multiplayer.get_peers().has(guest),3)
			roster.erase(guest)
		elif id=="trauma":
			if lead==1:death()
			else:death.rpc_id(lead)
		station_peer(other,near)
	elif id=="dark_beast":
		if not a._fight_started:a.emit("start")
		if not await until(func():return a._fight_started and not a._invulnerable,16):
			event("condition_block","fight startup");return
		await both("fight_begun",a)
		station_peer(lead,far)
		station_peer(other,near)
	elif id=="hanged":
		if a.get("drop_reference")==null:event("condition_block","this instance has no ambush drop reference");return
		var before=await both("before_ambush",a)
		event("ambush_state",[path,a.can_process(),a.is_visible_in_tree(),str(a.drop_reference.global_position)])
	elif id=="stasis_trap":
		scene_actor_event.rpc(path,"fire")
		await delay(.25)
		station_peer(other,near)
	for i in 8:
		await delay(.36)
		if is_instance_valid(a):
			samples("condition_after",[a])
			await both("after_"+str(i),a)

func run() -> void:
	assign_roster()
	if await restore_branch():await conditional()
	else:event("condition_block","restore")
	if multiplayer.get_peers().is_empty():completed()
	else:completed.rpc()

