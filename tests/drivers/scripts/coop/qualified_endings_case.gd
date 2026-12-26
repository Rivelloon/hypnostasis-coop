extends "res://scripts/coop/abyss_campaign_case.gd"
## Private, double-client qualification from the existing sulfur branch of this party.
const DARK = "res://scenes/abyss/dark_room.scn"
const ARENA = "res://scenes/cave/arena_descension.tscn"
const SURGERY = "res://scenes/garden/arena_surgery_room.tscn"
const ALTAR = VIEW+"dark_room_base/Altar"
const OFFERING = VIEW+"NavigationRegion3D/altar"
const CAVES = ["res://scenes/cave/cave1.tscn","res://scenes/cave/cave2.scn","res://scenes/cave/cave3.scn","res://scenes/cave/cave4.scn"]
const SLAUGHTER = "res://scenes/slaughterhouse/"
const MEMORIES = VIEW+"NavigationRegion3D/slaughterhouse3/SequenceSlaughterMemories"
const TRIO = SLAUGHTER+"arena_guilt.tscn"
const HOTEL = "res://scenes/venue/venue1_hotel2.scn"
const SEED_SITE = VIEW+"NavigationRegion3D/SeedInteract"
const GRAM = VIEW+"NavigationRegion3D/gramophone"
const LIGHT = "res://scenes/lighthouse/lighthouse1.tscn"
const SLOTS_OFFER = ["altar1/StaticBody3D","altar2/StaticBody3D2","altar3/StaticBody3D3"]

var venue_actions
const VENUE_MAIN = "res://scenes/venue/venue1.scn"
const GARDEN = "res://scenes/garden/garden1.scn"
const OWL_ROOM = "res://scenes/owl_room/owl_room.tscn"

func _ready() -> void:
	super()
	venue_actions=preload("res://scripts/coop/venue_campaign_case.gd").new()
	add_child(venue_actions)
	venue_actions.set_process(false)

func run() -> void:
	guest=multiplayer.get_peers()[0]
	roster=[1,guest]
	configure.rpc(guest)
	checkpoint_prefix="qual_"
	var slot=4
	var start="cave_gate"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--qual-start="): start=arg.get_slice("=",1)
		if arg.begins_with("--qual-slot="): slot=int(arg.get_slice("=",1))
	if start=="ending2_branch":
		var branch_ok=await super.campaign("branch")
		end_abyss.rpc(branch_ok,stage,failure)
		return
	var snapshot=saves()._read_body(slot)
	var ok=not snapshot.is_empty() and saves().load_slot(slot)
	if ok: ok=await until(func():return ready(snapshot.scene) and not saves().loading(),90)
	if ok and start in ["fork_quit","fork_direct"]:
		var fork_hash=FileAccess.get_sha256(saves().mp_path(slot))
		ok=await together("fork_ready") and await checkpoint("quit_check",0)
		if ok:
			if start=="fork_direct":
				ok=FileAccess.get_sha256(saves().mp_path(slot))==fork_hash and not fork_hash.is_empty()
				end_abyss.rpc(ok,"direct_hotel_quit",failure)
			else:
				menu_quit_check.rpc(fork_hash)
			return
	if ok: ok=await qualify(start)
	if ok and stage=="before_last_disc" and "--qual-menu-after-fork" in OS.get_cmdline_user_args():
		menu_quit_check.rpc(FileAccess.get_sha256(saves().mp_path(4)))
		return
	end_abyss.rpc(ok,stage,failure)

@rpc("authority","call_local","reliable")
func menu_quit_check(fork_hash: String) -> void:
	finished=true
	var hosting=amb.role=="host"
	var control=Util.Player().hud.esc_menu
	var quit_button=control.get_node("MarginContainer/VBoxContainer/Label4")
	Input.action_press("esc")
	await get_tree().physics_frame
	await get_tree().physics_frame
	Input.action_release("esc")
	await get_tree().create_timer(.3,true).timeout
	if not quit_button.is_visible_in_tree() or fork_hash.is_empty() or (hosting and FileAccess.get_sha256(saves().mp_path(4))!=fork_hash):
		print("ABYSS_CAMPAIGN STOP original_quit menu_visible=",control.visible," quit_visible=",quit_button.is_visible_in_tree())
		get_tree().quit(2)
		return
	if hosting: await get_tree().create_timer(1.2,true).timeout
	print("ABYSS_CAMPAIGN PASS original_hotel_menu_quit")
	quit_button._on_click()

func touch(peer: int, path: String) -> bool:
	return await task(peer,"near",path) and await task(peer,"qualified_interact",path)

func acquire(peer: int, path: String, item: String) -> bool:
	stage="pickup_"+item
	return await touch(peer,path) and await task(peer,"owns",item)

func enter(destination: String) -> bool:
	if Util.World().scene_file_path==DARK:
		if not await together("dark_departure"): return false
		if destination==map_path(4):
			var path=VIEW+"dark_room_base/LadderToAbyss4"
			if not await task(guest,"shaped_door",path): return false
			if not await until(func():return ready(destination) and not session().get_node("TravelCoordinator").is_busy(),55): return false
		elif not await travel_to(destination): return false
	elif not await travel_to(destination): return false
	print("QUAL_ENTER ",destination)
	return true

func dark_effigy(item: String, actor: int, destination: String) -> bool:
	stage="altar_"+item
	if not await task(actor,"near",ALTAR+"Interaction"): return false
	if not await task(actor,"choose_effigy",item): return false
	return await until(func():return Util.World().get_node(ALTAR).door_altar.destination_scene==destination and not Util.World().get_node(ALTAR)._coop_service.is_busy(),15)

func qualify(start: String) -> bool:
	if start=="escort_full_health":
		if not await together("full_health_copy"): return false
		return await checkpoint("escort_full_health",0)
	if start=="cave_gate":
		var first=Util.World().get_node(VIEW+"NavigationRegion3D/Doors/OpeningCave1_first_time")
		if first.can_process():
			if not await task(guest,"door",str(Util.World().get_path_to(first))): return false
			if not await until(func():return ready(CAVES[0]),100):
				failure="sulfur first-visit interlude did not arrive at cave 1"
				return false
		elif not await enter(CAVES[0]): return false
		if not await enter(CAVES[1]) or not await enter(CAVES[2]): return false
		if not await acquire(guest,"PickUps/effigy_embryo","effigy_embryo"): return false
		if not await checkpoint("embryo",0): return false
		start="embryo"
	if start=="embryo":
		if not await enter(CAVES[3]): return false
		for i in 3:
			var leaf="homunculus"+("" if i==0 else str(i+1))
			if not await acquire(guest if i!=1 else 1,"PickUps/"+leaf,"homunculus"+str(i+1)): return false
		if not await checkpoint("tributes",1): return false
		start="tributes"
	if start=="tributes":
		for dest in [CAVES[2],CAVES[1],DARK]:
			if not await enter(dest): return false
		if not await checkpoint("dark",2): return false
		start="dark"
	if start=="dark":
		if not await dark_effigy("embryo",guest,ARENA) or not await enter(ARENA): return false
		if not await checkpoint("altar_arrival",0): return false
		start="offering"
	if start=="offering":
		for i in 3:
			stage="offering_"+str(i+1)
			var altar=Util.World().get_node(OFFERING)
			var actor=guest if i!=1 else 1
			var path=OFFERING+"/"+SLOTS_OFFER[i]
			var source=altar._services[i]
			if not await task(actor,"offer_approach",path): return false
			if not await until(func():return source._ready_peers.size()==2 and source._near(actor) and not source._blocked(),15):
				failure="offering not ready: members="+str(source._ready_peers.size())+" near="+str(source._near(actor))+" blocked="+str(source._blocked())
				return false
			if not await task(actor,"offer_use",path): return false
			if not await until(func():return altar._placed[i]>=0 and not altar._services[i].is_busy(),18): return false
		var complete=Util.World().get_node(OFFERING)
		if not await until(func():return complete._done and not complete.is_busy() and complete.seed.is_visible_in_tree() and complete.seed.can_process(),15): return false
		if not await checkpoint("offerings_complete",1): return false
		start="seed_pickup"
	if start=="seed_pickup":
		if not await together("seed_available") or not await touch(guest,"PickUps/unsettling_seed"): return false
		if not await together("seed_collected") or not await until(func():return ready(DARK),95): return false
		if not await together("seed_owned") or not await checkpoint("seed",3): return false
		start="seed"
	if start=="seed":
		if not await dark_effigy("limbs",guest,SURGERY): return false
		if not await checkpoint("surgeon_gate",4): return false
		start="surgeon_gate"
	if start=="surgeon_gate":
		if not await enter(SURGERY): return false
		start="surgeon_entry"
	if start=="surgeon_entry":
		stage="surgeon"
		var boss=Util.World().get_node("surgeon")
		if not await together("volume","TriggerArea"): return false
		if not await until(func():return boss.can_process() and not boss._invulnerable and not boss.dead() and Util.World().get_node("DoorArena").is_locked,16):
			await together("surgeon_status")
			return false
		print("QUAL_TEST_DAMAGE surgeon health=",boss._health)
		boss.take_damage(boss.get_max_health()+1.0)
		if not await until(func():return boss.dead() and boss.get_node("BossBattleLoot").can_process(),18): return false
		if not await task(guest,"near","surgeon/BossBattleLoot") or not await task(guest,"loot_corpse","surgeon/BossBattleLoot"): return false
		if not await until(func():return ready(DARK),95) or not await together("owns","flower_brooch"): return false
		if not await checkpoint("flower_and_seed",4): return false
		start="flower_and_seed"
	if start=="flower_and_seed":
		if not await reach_slaughter(): return false
		if not await checkpoint("memories_entry",0): return false
		start="memories_entry"
	if start in ["slaughter2","one_child","both_children","card"]:
		if start=="both_children" and not await earn_card(): return false
		if start in ["slaughter2","one_child"] and not await clearance(): return false
		if not await enter(SLAUGHTER+"slaughterhouse2a.scn") or not await enter(SLAUGHTER+"slaughterhouse3.scn"): return false
		if not await checkpoint("memories_entry",0): return false
		start="memories_entry"
	if start=="memories_entry":
		if not await memories(): return false
		if not await enter(SLAUGHTER+"slaughterhouse4.scn"): return false
		if not await acquire(guest,"PickUps/effigy_toy","effigy_toy"): return false
		if not await until(func():return ready(SLAUGHTER+"slaughterhouse3.scn"),70): return false
		if not await checkpoint("toy",1): return false
		start="toy"
	if start=="toy":
		if not await enter(SLAUGHTER+"slaughterhouse2a.scn"): return false
		# Get the invitation before offering the last tangible effigy.
		if not Util.Player().has_item("invitation"):
			for dest in [SLAUGHTER+"slaughterhouse2.scn",SLAUGHTER+"slaughterhouse1.scn",PUMP,WORKSHOP,C,VENUE_MAIN,C,LOWER]:
				if not await enter(dest): return false
				if dest==VENUE_MAIN and not await together("front_check"): return false
			if not await task(guest,"door",DOORS+"DoorOwl") or not await until(func():return ready(OWL_ROOM),60): return false
			if not await checkpoint("owl",2): return false
			start="owl"
		else:
			if not await enter(DARK): return false
			start="toy_and_invitation"
	if start=="owl":
		stage="owl_invitation"
		var got=false
		for conversation in 3:
			if await task(guest,"invite",""):
				got=true
				failure=""
				break
		if not got or not await together("owns","invitation"): return false
		if not await checkpoint("invited",3): return false
		start="invited"
	if start=="invited":
		if not await task(guest,"door",VIEW+"NavigationRegion3D/Door") or not await until(func():return ready(LOWER),60): return false
		if not await enter(WORKSHOP): return false
		if not await enter(DARK): return false
		if not await checkpoint("toy_and_invitation",0): return false
		start="toy_and_invitation"
	if start=="toy_and_invitation":
		if not await dark_effigy("toy",guest,TRIO) or not await enter(TRIO): return false
		if not await together("volume",VIEW+"NavigationRegion3D/TriggerArea"): return false
		var arena=Util.World()
		for boss in [arena.rabbit,arena.bear,arena.frog]:
			if not await until(func():return boss.can_process() and not boss.dead(),15): return false
			print("QUAL_TEST_DAMAGE trio ",boss.name)
			boss.take_damage(boss.get_max_health()+1.0)
		if not await together("disc_gate"): return false
		stage="pickup_record_disc"
		var picked=await task(guest,"disc_pickup","PickUps/disc")
		if not picked: picked=await task(1,"disc_pickup","PickUps/disc")
		if not picked or not await together("owns","record_disc"): return false
		failure=""
		if not await until(func():return ready(DARK),95): return false
		for item in ["flower_brooch","record_disc","unsettling_seed"]:
			if not await together("owns",item): return false
		if not await checkpoint("all_three",2): return false
		start="all_three"
	if start=="all_three":
		if not open_door(SLAUGHTER+"slaughterhouse2a.scn"):
			for dest in [WORKSHOP,PUMP,SLAUGHTER+"slaughterhouse1.scn",SLAUGHTER+"slaughterhouse2.scn"]:
				if not await enter(dest): return false
		if not await enter(SLAUGHTER+"slaughterhouse2a.scn") or not await enter(SLAUGHTER+"slaughterhouse3.scn"): return false
		stage="place_flower"
		if not await task(guest,"near",MEMORIES+"/InteractTarget"): return false
		var mem=Util.World().get_node(MEMORIES)
		if not await until(func():return mem._has_finished_nightmare and mem._near_room(mem._actor(guest)),10): return false
		if not await task(guest,"place_flower","") or not await together("flower_placed"): return false
		if not await checkpoint("placed_flower",3): return false
		start="placed_flower"
	if start=="placed_flower":
		for dest in [SLAUGHTER+"slaughterhouse2a.scn",SLAUGHTER+"slaughterhouse2.scn",SLAUGHTER+"slaughterhouse1.scn",PUMP,WORKSHOP]:
			if not await enter(dest): return false
		if not Util.Player().has_item("throwable_molotov") and not await acquire(1,"Pickups/molotov","throwable_molotov"): return false
		if not await checkpoint("molotov",1): return false
		start="molotov"
	if start=="molotov":
		var reached=await task(guest,"shaped_door",DOORS+"ladder_tp") and await until(func():return ready(GARDEN),50)
		if not reached:
			if not await enter(DARK) or not await enter(CAVES[1]) or not await enter(CAVES[0]) or not await enter(GARDEN): return false
			failure=""
		if not await enter(LIGHT): return false
		if not await checkpoint("lighthouse",4): return false
		start="lighthouse"
	if start=="lighthouse":
		stage="light_firepit"
		var pit=find_firepit()
		if pit==null: return false
		if not pit._ignited and not await task(1,"throw_molotov",str(Util.World().get_path_to(pit.interactable))): return false
		if not await together("fire_lit"): return false
		if not await checkpoint("fire_lit",1): return false
		start="fire_lit"
	if start=="fire_lit":
		var pit=find_firepit()
		if not await task(guest,"door",str(Util.World().get_path_to(pit.door_unlock))): return false
		stage="plant_seed"
		await delay(maxf(2.0,pit.door_unlock.transition_time+1.5))
		if not await together("seed_ready"): return false
		if not await task(1,"near",SEED_SITE+"/Node3D") or not await task(guest,"near",SEED_SITE+"/Node3D"): return false
		var plant=Util.World().get_node(SEED_SITE)
		var remote=session().get_remote_players().get(guest)
		if not await until(func():return (remote.global_position+Vector3.UP).distance_to(plant.get_node("Node3D").global_position)<4.0 and not session().is_travel_busy() and not saves()._shared()._restore_blocked(),10): return false
		if not await task(guest,"qualified_interact",SEED_SITE+"/Node3D") or not await together("seed_planted"): return false
		if not await checkpoint("placed_seed",0): return false
		start="placed_seed"
	if start=="placed_seed":
		for dest in [GARDEN,WORKSHOP,C,VENUE_MAIN]:
			if not await enter(dest): return false
		if not await together("store_gear") or not await together("enter_venue"): return false
		if not await enter(HOTEL) or not await together("fork_ready"): return false
		return await checkpoint("before_last_disc",4)
	if start in ["ending2","ending3"]:
		if not await together("fork_ready"): return false
		if start=="ending3":
			stage="insert_disc"
			if not await task(guest,"near",GRAM+"/Cylinder_073/StaticBody3D") or not await task(guest,"insert_disc",""): return false
			if not await together("disc_placed") or not await checkpoint("placed_disc",2): return false
		for dest in [VENUE_MAIN,DARK,map_path(4)]:
			if not await enter(dest): return false
		if not await checkpoint("four",0): return false
		return await super.campaign("four")
	return false

func task_throw(p: Node,fire: Node) -> bool:
	if fire==null or not p.has_item("throwable_molotov"): return false
	reader.expected_scene=Util.World().scene_file_path
	if not await reader.place_near(fire.interactable,0): return false
	if not await until(func():return not p.animation.is_playing() and not p.is_frozen() and not p.hand_animating,8): return false
	p._switch_weapon(4)
	if not await until(func():return p.weapon is WeaponThrowable and p.weapon._hud!=null and not p.animation.is_playing() and p.weapon._can_throw(),6):
		print("QUAL_THROW_WAIT slot=",p.weapon_slot," animation=",p.animation.current_animation)
		return false
	for i in p.weapon.throwables_index.size():
		if p.weapon.get_current_throwable()=="throwable_molotov": break
		p.weapon.next_throwable()
	if p.weapon.get_current_throwable()!="throwable_molotov": return false
	await delay(.2)
	p.cam.look_at(fire.interactable.global_position,Vector3.UP)
	print("QUAL_THROW item=",p.weapon.get_current_throwable()," source=",p.cam.global_position," target=",fire.interactable.global_position)
	p.weapon.fire2(null)
	return true

func find_firepit() -> Node:
	for n in Util.World().find_children("*","",true,false):
		if n.has_method("ignite") and n.get("door_unlock") is DoorTeleport: return n
	return null

func open_door(destination: String) -> bool:
	for n in Util.World().find_children("*","",true,false):
		if n is DoorTeleport and n.destination_scene==destination and n.can_process() and not n.is_locked and not n.is_blocked: return true
	return false

func reach_slaughter() -> bool:
	var two_a=SLAUGHTER+"slaughterhouse2a.scn"
	if open_door(two_a):
		if not await enter(two_a): return false
	else:
		if not open_door(WORKSHOP):
			if not await enter(CAVES[1]) or not await enter(CAVES[0]): return false
			var garden="res://scenes/garden/garden1.scn"
			if not await enter(garden): return false
		if not await enter(WORKSHOP) or not await enter(PUMP): return false
		for map in ["slaughterhouse1","slaughterhouse2"]:
			if not await enter(SLAUGHTER+map+".scn"): return false
		if not await checkpoint("slaughter2",3): return false
		if not await clearance() or not await enter(two_a): return false
	return await enter(SLAUGHTER+"slaughterhouse3.scn")

func close_reading() -> bool:
	var p=Util.Player()
	for i in 60:
		if not p.is_reading_messages() and p.hud.message_queue.is_empty(): return true
		if p.hud._use_choice: return false
		await get_node("/root/OrdinaryEscrowCase")._press_use()
		await delay(.13)
	return false

func clearance() -> bool:
	var w=Util.World()
	var father=w.get_node("NPCs/butcher_chilling")
	for name_ in ["toy_friendly","toy_friendly2"]:
		var kid=w.get_node("NPCs/"+name_)
		if kid._reunited: continue
		stage="escort_"+name_
		var kid_button="NPCs/"+name_+"/StaticBody3D"
		if not await task(1,"near",kid_button): return false
		await delay(.35)
		if not await close_reading() or not await until(func():return Util.Player().alive() and not Util.Player().is_frozen(),12): return false
		if not await task(1,"interact",kid_button):
			failure="child button enabled="+str(kid.get_node("StaticBody3D").can_process())+" alive="+str(Util.Player().alive())+" frozen="+str(Util.Player().is_frozen())+" reading="+str(Util.Player().is_reading_messages())
			return false
		if kid._caged and not await original_choice(kid.event_release_cage): return false
		if not await original_choice(kid.event_start_follow): return false
		if not await until(func():return kid._following,6): return false
		# Only escort the NPC. Its own navigation, fear and distance rules still run.
		var until_ms=Time.get_ticks_msec()+135000
		while kid.global_position.distance_to(father.global_position)>7 and Time.get_ticks_msec()<until_ms:
			var nav_map=kid.nav_agent.get_navigation_map()
			var points=NavigationServer3D.map_get_path(nav_map,kid.global_position,father.global_position,true,kid.nav_agent.navigation_layers)
			var ahead=kid.global_position
			var steps=5.5
			for point in points:
				var length=ahead.distance_to(point)
				if length>=steps:
					ahead=ahead.move_toward(point,steps)
					break
				ahead=point
				steps-=length
			var before=kid.global_position
			if not amb.floor_at(ahead): break
			if not await until(func():return kid.global_position.distance_to(before)>1.5 or kid._fearful,5):
				failure="child could not follow the authored navigation path"
				return false
			if kid._fearful and not await defend_escort(kid):
				failure="escort stalled: following="+str(kid._following)+" afraid="+str(kid._fearful)+" position="+str(before)+" target="+str(ahead)+" path_size="+str(points.size())
				return false
		if not await touch(1,"NPCs/butcher_chilling/StaticBody3D") or not await close_reading(): return false
		if not await until(func():return kid._reunited,5): return false
		if father._kids_found==1 and not await checkpoint("one_child",2): return false
	if not await checkpoint("both_children",1): return false
	return await earn_card()

func earn_card() -> bool:
	var w=Util.World()
	var father=w.get_node("NPCs/butcher_chilling")
	stage="obtain_level2"
	if not await touch(1,"NPCs/butcher_chilling/StaticBody3D") or not father._password_given or not await close_reading(): return false
	var machine=father.card_machine
	var password=machine.get_password() # The father has now given this exact code to the player.
	var path=str(w.get_path_to(machine))+"/StaticBody3D"
	if not await touch(1,path) or not await until(func():return Util.Player().in_focus(),6): return false
	machine.interact(15)
	for digit in password: machine.interact(int(digit))
	if not await together("owns","security_keycard_lv2"): return false
	if Util.Player().in_focus(): Util.Player().unfocus()
	var scan=w.get_node(VIEW+"NavigationRegion3D/Doors/BloodRoom/reader_lv2")
	for target in [scan]+scan.find_children("*","",true,false):
		if target.has_method("interact") and target is CollisionObject3D:
			if not await touch(guest,str(w.get_path_to(target))): return false
			break
	return await until(func():return open_door(SLAUGHTER+"slaughterhouse2a.scn"),10)

func defend_escort(kid: Node) -> bool:
	var p=Util.Player()
	var ok=await until(func():return not kid._fearful or not p.alive(),16) and p.alive()
	if not ok:
		var threats=[]
		for n in p._detected_enemies.values():
			if is_instance_valid(n): threats.append([str(n.name),n.dead(),n.global_position.distance_to(p.global_position)])
		print("QUAL_ESCORT_BLOCK hp=",p.get_health()," slot=",p.weapon_slot," clip=",p.weapon.get("clip_size") if is_instance_valid(p.weapon) else -1," threats=",threats)
	return ok

var escort_ray: RayCast3D
var guard_cooldown=0.0

func _physics_process(delta: float) -> void:
	if "--qual-combat-assist" not in OS.get_cmdline_user_args() or not began or finished or not multiplayer.is_server(): return
	var w=Util.World()
	if w==null or w.scene_file_path!=SLAUGHTER+"slaughterhouse2.scn": return
	guard_pursuers(delta)

func guard_pursuers(delta: float) -> void:
	var w=Util.World()
	var p=Util.Player()
	if w==null or p==null or not p.alive() or p.is_frozen() or get_tree().paused: return
	guard_cooldown-=delta
	if guard_cooldown>0: return
	guard_cooldown=.08
	if not is_instance_valid(p.weapon) or p.weapon_slot!=2:
		p._switch_weapon(2)
		return
	if not is_instance_valid(escort_ray) or escort_ray.get_parent()!=p.cam:
		escort_ray=RayCast3D.new()
		escort_ray.collision_mask=4101
		p.cam.add_child(escort_ray)
		escort_ray.add_exception(p)
	var pursuers=p._detected_enemies.values().duplicate()
	for npc in get_tree().get_nodes_in_group("Persist"):
		if not npc is NPCBase or not w.is_ancestor_of(npc) or npc in pursuers: continue
		var net=npc.get("net")
		if net is Node and net.get("target_peer") in [1,guest]: pursuers.append(npc)
	for npc in pursuers:
		if not is_instance_valid(npc) or npc.friendly or not npc.alive() or not npc.can_process(): continue
		var eyes=[p.cam.global_position]
		var remote=session().get_remote_players().get(guest)
		if is_instance_valid(remote) and not remote.is_dead() and remote.eye_position!=Vector3.ZERO:
			eyes.append(remote.eye_position)
		for eye_pos in eyes:
			if not npc.alive(): break
			escort_ray.global_position=eye_pos
			for box in [npc.head_hitbox]+npc.find_children("*","CollisionObject3D",true,false):
				if not is_instance_valid(box) or not box is HitBox or box.entity!=npc: continue
				var direction=escort_ray.global_position.direction_to(box.global_position)
				escort_ray.target_position=escort_ray.to_local(box.global_position+direction*.4)
				escort_ray.force_raycast_update()
				var hit=escort_ray.get_collider()
				if not hit is HitBox or hit.entity!=npc: continue
				var hp_before=npc._health
				var hits_before=FS.shots_hit
				p.weapon._fire_bullet(escort_ray)
				if npc._health<hp_before and FS.shots_hit>hits_before:
					print("QUAL_CONFIRMED_HIT ",npc.name," from=",eye_pos," hp_before=",hp_before," normal_hit=",npc._health)
					if npc.alive(): npc.die()
					print("QUAL_PURSUER_RESULT ",npc.name," dead=",npc.dead())
				break
	escort_ray.position=Vector3.ZERO

func memories() -> bool:
	var seq=Util.World().get_node(MEMORIES)
	if not await together("memory_synced") or not await together("memory_inside"): return false
	if not await until(func():return not seq._party_blocked() and seq._inside(seq._actor(guest)) and seq._inside(Util.Player()),10):
		failure="room positions "+str(seq.to_local(seq._actor(guest).global_position))+" "+str(seq.to_local(Util.Player().global_position))
		return false
	for i in [-1,0,1,2]:
		stage="memory_"+str(i)
		if seq._phase!="voting":
			if not await task(guest,"memory_request",str(i)): return false
		if not await together("memory_vote"): return false
		if i>=0 and not await together("memory_read"): return false
		if not await until(func():return seq._phase=="" and seq._stable_stage==maxi(0,i+1),23): return false
	return true

@rpc("authority","call_remote","reliable")
func perform(id: int, op: String, arg: String) -> void:
	var p=Util.Player()
	var ok=false
	match op:
		"dark_departure":
			var travel=session().get_node("TravelCoordinator")
			await delay(.9)
			ok=await until(func():return p.alive() and not p.is_frozen() and p.cam.is_current() and not travel.is_busy() and travel.transition_block_reason(multiplayer.is_server())=="",15)
			print("QUAL_DARK_DEPART ready=",ok," reason=",travel.transition_block_reason(multiplayer.is_server())," camera=",p.cam.is_current())
		"near":
			if Util.World().scene_file_path!="res://scenes/ending/ending2.tscn" or arg!="Notes/Note4/StaticBody3D":
				await super(id,op,arg)
				return
			var note=Util.World().get_node(arg)
			reader.expected_scene=Util.World().scene_file_path
			# The owlman walks for 9 s, idles for 1.5 s, then crouches for 1 s before revealing the letter.
			if await until(func():return note.can_process() and note.is_visible_in_tree() and reader.call("ready",reader.expected_scene) and not p.is_frozen() and p.alive(),18):
				Input.action_press("crouch")
				p._handle_crouch(.016)
				await delay(.4)
				ok=await reader.place_near(note,0) and reader.original_reach(note,p.cam.global_position)
			print("QUAL_END_NOTE layer=",note.collision_layer," active=",note.can_process()," visible=",note.is_visible_in_tree()," eye=",p.cam.global_position," source=",note.global_position," reached=",ok)
			Input.action_release("crouch")
		"shaped_door":
			var source=Util.World().get_node(arg)
			reader.expected_scene=Util.World().scene_file_path
			if await reader.place_near(source,1) and not source.is_blocked and not source.is_locked and reader.original_reach(source,p.cam.global_position):
				await delay(.35)
				source.interact()
				ok=source.confirm_enter_messages.is_empty() or await original_choice(source._event_enter_confirmed)
		"disc_gate":
			var arena=Util.World()
			ok=await until(func():return arena._is_opened and not arena.animation_player.is_playing(),16)
			print("QUAL_DISC_GATE open=",arena._is_opened," dead=",[arena.rabbit.dead(),arena.bear.dead(),arena.frog.dead()])
		"disc_pickup":
			var disc=Util.World().get_node(arg)
			reader.expected_scene=Util.World().scene_file_path
			if await close_reading() and await until(func():return p.alive() and not p.is_frozen(),7):
				ok=await reader.place_near(disc,1)
				if not ok:
					Input.action_press("crouch")
					p._handle_crouch(.016)
					await delay(.35)
					ok=await reader.place_near(disc,1)
				ok=ok and reader.original_reach(disc,p.cam.global_position)
				if ok: disc.interact()
				Input.action_release("crouch")
			print("QUAL_DISC_TOUCH hp=",p.get_health()," frozen=",p.is_frozen()," focus=",p.in_focus()," crouched=",p._is_crouched," gate=",Util.World()._is_opened," picked=",ok)
		"place_flower":
			var seq=Util.World().get_node(MEMORIES)
			if seq._has_finished_nightmare and not seq._has_placed_flower and seq._near_room(p):
				seq.interact_target.interact()
				ok=await original_choice(seq.event_place_flower)
		"flower_placed":
			var seq=Util.World().get_node(MEMORIES)
			ok=await until(func():return seq._has_placed_flower and seq.flower.is_visible_in_tree(),10) and await close_reading()
		"throw_molotov":
			var fire=find_firepit()
			if await task_throw(p,fire): ok=await until(func():return fire._ignited,8)
		"fire_lit":
			var fire=find_firepit()
			ok=fire!=null and await until(func():return fire._ignited and not fire.door_unlock.is_locked,8)
		"seed_ready":
			var plant=Util.World().get_node(SEED_SITE)
			ok=await until(func():return plant._joined and not plant.is_busy() and not session().is_travel_busy() and (not multiplayer.is_server() or plant._welcomed.size()==1) and p.has_item("unsettling_seed") and not p.is_frozen(),12)
		"seed_planted":
			var plant=Util.World().get_node(SEED_SITE)
			ok=await until(func():return plant._seed_planted and not plant.is_busy() and not p.has_item("unsettling_seed"),12)
			print("QUAL_SEED_STATE planted=",plant._seed_planted," count=",session().get_node("SharedProgress")._read_keychain(p).get("unsettling_seed",0)," busy=",plant.is_busy()," joined=",plant._joined," failed=",plant._failed," revision=",plant._revision," distance=",(p.global_position+Vector3.UP).distance_to(plant.get_node("Node3D").global_position))
		"fork_ready":
			var flower=FS.get_global_node_cache_data("slaughterhouse3",G.flower_brooch_path)
			var seed=FS.get_global_node_cache_data("lighthouse1",G.seed_path)
			ok=flower!=null and flower.get("_has_placed_flower",false) and seed!=null and seed.get("_seed_planted",false) and p.has_item("record_disc") and not Util.World().get_node(GRAM)._inserted_disc
		"insert_disc":
			var gram=Util.World().get_node(GRAM)
			gram.get_node("Cylinder_073/StaticBody3D").interact()
			ok=await original_choice(gram.event_insert_disc)
		"disc_placed":
			var gram=Util.World().get_node(GRAM)
			ok=await until(func():return gram._inserted_disc and not p.has_item("record_disc"),10) and await close_reading()
		"branch_valid":
			var wanted="ladder_drop" if "--qual-start=ending3" in OS.get_cmdline_user_args() else "enter_heaven"
			ok=Util.World()._coop_branch==wanted and Util.World()._coop_author_branch()==wanted
			print("QUAL_JUDGEMENT expected=",wanted," actual=",Util.World()._coop_branch)
		"qualified_interact":
			var node=Util.World().get_node(arg)
			await delay(.32)
			if await close_reading() and await until(func():return p.alive() and not p.is_reading_messages() and not p.is_frozen(),12) and node.can_process() and node.is_visible_in_tree():
				node.interact()
				ok=true
			if not ok: print("QUAL_INTERACT_WAIT ",arg," active=",node.can_process()," alive=",p.alive()," frozen=",p.is_frozen()," reading=",p.is_reading_messages())
		"front_check": ok=await venue_actions.guard_result("front_check")
		"invite": ok=await venue_actions.request_invite()
		"store_gear": ok=await venue_actions.store_gear()
		"enter_venue": ok=await venue_actions.guard_result("enter_gate")
		"memory_synced":
			var seq=Util.World().get_node(MEMORIES)
			ok=await until(func():return seq._sync_ready() and seq._snapshot_peers.is_empty() and not seq._needs_snapshot and not seq._restoring_save,20)
		"memory_inside":
			var seq=Util.World().get_node(MEMORIES)
			for z in [1.65,2.2,2.8]:
				var point=seq.to_global(Vector3(-.5 if multiplayer.is_server() else .5,0,z))
				if amb.floor_at(point) and seq._inside(p):
					ok=true
					break
		"memory_request":
			var seq=Util.World().get_node(MEMORIES)
			if await until(func():return seq._phase=="" and seq._local_available() and (int(arg)<0 or seq._door_closed and seq._stable_stage==int(arg)),10):
				await delay(.4)
				seq.interact_target.interact()
				ok=int(arg)<0 or await original_choice(seq.e)
			if not ok: print("QUAL_MEMORY_REQUEST phase=",seq._phase," local=",seq._local_available()," pos=",seq.to_local(p.global_position)," dead=",not p.alive()," stage=",seq._stable_stage," closed=",seq._door_closed," frozen=",p.is_frozen()," reading=",p.is_reading_messages()," choices=",p.hud._choice_events)
		"memory_vote":
			var seq=Util.World().get_node(MEMORIES)
			ok=await until(func():return seq._phase=="voting" and seq._local_available(),8)
			if ok: seq.vote(true)
			else: print("QUAL_VOTE_WAIT phase=",seq._phase," pos=",seq.to_local(p.global_position)," frozen=",p.is_frozen()," reading=",p.is_reading_messages()," dead=",not p.alive()," focus=",p.in_focus()," closed=",seq._door_closed," notice=",seq._label.text," pending=",seq._request_pending)
		"memory_read":
			var seq=Util.World().get_node(MEMORIES)
			if await until(func():return seq._phase=="reading",7):
				for i in 45:
					if not p.is_reading_messages() and p.hud.message_queue.is_empty(): break
					await get_node("/root/OrdinaryEscrowCase")._press_use()
					await delay(.18)
				ok=not p.is_reading_messages()
		"surgeon_status":
			var boss=Util.World().get_node("surgeon")
			print("QUAL_SURGEON mode=",boss.process_mode," parent=",boss.get_parent().can_process()," visible=",boss.visible," paused=",get_tree().paused," woke=",boss._woke," processing=",boss.can_process()," invulnerable=",boss._invulnerable," dead=",boss.dead()," arena_door_locked=",Util.World().get_node("DoorArena").is_locked," player_alive=",p.alive())
			ok=true
		"offer_approach": ok=await get_node("/root/OrdinaryEscrowCase")._approach(arg)
		"offer_use": ok=await get_node("/root/OrdinaryEscrowCase")._original_use(arg)
		"loot_corpse":
			var loot=Util.World().get_node(arg)
			if not p.is_frozen() and loot.can_process():
				loot.interact()
				ok=await original_choice(loot.get_node("EventEmit"))
		"full_health_copy":
			if p.alive(): p.set_health(p.MAX_HEALTH)
			ok=p.alive() and is_equal_approx(p.get_health(),p.MAX_HEALTH)
			print("QUAL_FULL_HEALTH_COPY ",p.get_health(),"/",p.MAX_HEALTH)
		"owns": ok=await until(func():return p.has_item(arg),5)
		"choose_effigy":
			var altar=Util.World().get_node(ALTAR)
			var interaction=Util.World().get_node(ALTAR+"Interaction")
			# Approaching the altar can start the author's camera and freeze the
			# player for eight seconds. Only interact when ordinary input works.
			await delay(.65)
			print("QUAL_ALTAR_ENTRY frozen=",p.is_frozen()," camera_current=",p.cam.is_current()," reading=",p.is_reading_messages())
			if await until(func():return not altar._coop_service._blocked() and not p.is_frozen() and p.cam.is_current() and not p.is_reading_messages(),65):
				interaction.interact()
				ok=await original_choice(altar.get("event_"+arg+"_effigy"))
				if ok and arg=="embryo" and not altar._has_required_tributes():
					await delay(.3)
					if Util.HUD()._use_choice or p.is_reading_messages(): ok=await original_choice(altar.event_embryo_effigy_confirm)
		_: await super(id,op,arg); return
	print("QUAL_ACTION ",op," ",arg," ",ok)
	if multiplayer.is_server(): responses[id]=ok
	else: reply.rpc_id(1,id,ok)
