extends "res://scripts/coop/sewer_boundary_probe.gd"
## Private continuation from the B -> C save. Original interact controls only.
const PIT2 := "res://scenes/sulfur_pit/sulfur_pit2.tscn"
const PIT3 := "res://scenes/sulfur_pit/sulfur_pit3.tscn"
const WORKSHOP := "res://scenes/sewer/sewer2.tscn"
const PUMP := "res://scenes/sewer/sewer1.tscn"
const TEST_VICAR_DEATH := "--test-vicar-death"
var arena_entered := false
var guest: int
var checkpoint_prefix := "2A_"
var stage := "restore_C"
var serial := 0
var responses := {}
var failure := ""
@onready var alchemy = get_node("/root/AlchemyChainCase")

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	born = Time.get_ticks_msec()

func run() -> void:
	guest = multiplayer.get_peers()[0]
	alchemy._guest = guest
	roster = [1, guest]
	enable_vote.rpc()
	var passed := await route()
	end_run.rpc(passed, stage, failure)

@rpc("authority", "call_local", "reliable")
func end_run(passed: bool, section: String, detail: String) -> void:
	finished = true
	Input.action_release("fire1")
	print("SULFUR_CHAIN ", "PASS" if passed else "STOP", " ", section, " ", detail)
	await delay(0.3)
	get_tree().quit(0 if passed else 2)

func route() -> bool:
	var start := "C"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--sulfur-start="): start=arg.get_slice("=",1)
	var steps := ["C","before_vicar","vicar_defeated","sulfur_mined","materials_ready","both_elixirs","green_wall","red_invitation"]
	var idx := steps.find("both_elixirs" if start=="isolated_brewed_slot2" else start)
	if start=="full_health_vicar": idx=1
	if start=="sewer_materials": idx=3
	if start=="before_cave_gate": idx=7
	if idx<0: return false
	var scenes := [C,PIT2,PIT2,SULFUR,WORKSHOP,WORKSHOP,PUMP,PIT3]
	var slots := [0,2,4,4,2,1,2,4]
	if start=="sewer_materials":
		scenes[idx]=LOWER
		slots[idx]=0
	if start in ["full_health_vicar","before_cave_gate"]: slots[idx]=3
	stage="restore_"+start
	if not saves().load_slot(2 if start=="isolated_brewed_slot2" else slots[idx]) or not await until(func():return ready(scenes[idx]) and not saves().loading(),85): return false
	print("SULFUR_RESTORED ",start," ",scenes[idx])
	if start=="full_health_vicar":
		for peer in [1,guest]:
			if not await task(peer,"full_health",""): return false
	if idx==0:
		if not await travel_to(SULFUR) or not await checkpoint("first_mine_entry",1) or not await mine_state(false): return false
		if not await travel_to(PIT2) or not await checkpoint("before_vicar",2): return false
	if idx<=1:
		stage="original_vicar_encounter"
		var boss=Util.World().get_node("NPCs/bosssquad/vicar")
		if not boss.alive(): return false
		enter_arena.rpc()
		if TEST_VICAR_DEATH in OS.get_cmdline_user_args():
			for peer in [1,guest]:
				if not await task(peer,"arena_ready",""): return false
			print("SULFUR_TEST_DEATH host triggered original Vicar.die; hp=",boss._health)
			boss.die()
			for peer in [1,guest]:
				if not await task(peer,"vicar_dead",""): return false
		if not await until(func():return boss.dead() or not Util.Player().alive(),85) or not boss.dead():
			failure="encounter ended; boss_hp="+str(boss._health)+" host_hp="+str(Util.Player().get_health())
			return false
		if not await checkpoint("vicar_defeated",4): return false
	if idx<=2:
		if not await travel_to(SULFUR) or not await mine_state(true): return false
		if not await task(guest,"gather","mine") or not await checkpoint("sulfur_mined",4): return false
	if idx<=3:
		# Both recipes now require individually installed sulfur. The guest
		# already mined it before this checkpoint. Use the same original vein.
		if start!="sewer_materials" and not await task(1,"gather","mine"): return false
		if start!="sewer_materials" and not await travel_to(LOWER): return false
		if not await travel_to(WORKSHOP): return false
		if not await task(1,"gather","gold"): return false
		stage="blood_altar_host"
		if Util.Player().get_health()<=10 or not await alchemy._command(1,"blood",[]): return false
		if not await travel_to(PUMP) or not await task(guest,"gather","mercury"): return false
		if not await travel_to(WORKSHOP): return false
		if start=="sewer_materials":
			for peer in [1,guest]:
				if not await task(peer,"materials_result",""): return false
			return await checkpoint("gold_blood_mercury",3)
		if not await checkpoint("materials_ready",2): return false
	if idx<=4:
		if not await brew() or not await checkpoint("both_elixirs",1): return false
	if idx<=5:
		if not await travel_to(PUMP): return false
		stage="green_delivery"
		if not await task(guest,"green",""): return false
		for peer in [1,guest]:
			if not await task(peer,"green_result",""): return false
		if not await checkpoint("green_wall",2): return false
	if idx<=6:
		if not await travel_to(WORKSHOP) or not await task(1,"red",""): return false
		if not await until(func():return ready(PIT3),65): return false
		if not await checkpoint("before_cave_gate",3): return false
	if idx<=6 or start=="before_cave_gate":
		stage="cave_gate"
		if not await task(1,"gate","") or not await checkpoint("red_invitation",4): return false
	return await task(1,"terminal","") and await task(guest,"terminal","")

func checkpoint(label: String, slot_number: int) -> bool:
	stage = label
	if not await until(func():return not saves()._travel_busy() and saves()._shared().ready_for_checkpoint() and not saves()._inventory_busy(),20): return false
	var result := []
	saves().save(slot_number,func(header,error):result.assign([header,error]))
	if not await until(func():return not result.is_empty(),25) or str(result[1])!="": return false
	var body: Dictionary = saves()._read_body(slot_number)
	if body.get("scene") != Util.World().scene_file_path or body.get("players",{}).size()!=2: return false
	var src := ProjectSettings.globalize_path("user://mp_save%d.save" % slot_number)
	var dest := ProjectSettings.globalize_path("user://%s%s.save" % [checkpoint_prefix,label])
	if FileAccess.file_exists(dest):
		dest=dest.get_basename()+"_"+FileAccess.get_sha256(src).left(12)+".save"
	if not FileAccess.file_exists(dest) and DirAccess.copy_absolute(src,dest)!=OK: return false
	if FileAccess.get_sha256(dest)!=FileAccess.get_sha256(src): return false
	print("SULFUR_CHECKPOINT ",label," slot=",slot_number," sha256=",FileAccess.get_sha256(dest))
	return true

func mine_state(open: bool) -> bool:
	stage = "mine_open" if open else "mine_locked"
	await delay(0.6)
	if not await collect(stage,false): return false
	for row in reports.values():
		if bool(row.vicar_defeated)!=open or row.get("pickaxes",{}).size()!=12: return false
		for enabled in row.pickaxes.values():
			if enabled != open: return false
		if row.get("mine_barrier",{}).get("visible",open)==open: return false
	return true

func travel_to(destination: String) -> bool:
	stage = "door_to_" + destination.get_file()
	var selected: Node
	for node in Util.World().find_children("*","",true,false):
		if node is DoorTeleport and node.destination_scene==destination and node.can_process() and not node.is_blocked and not node.is_locked:
			if selected==null or node.global_position.distance_to(Util.Player().global_position)<selected.global_position.distance_to(Util.Player().global_position): selected=node
	if selected==null:
		failure = "no eligible authored door to "+destination
		return false
	for peer in [1, guest]:
		if not await task(peer,"finish_lessons",""): return false
	if not await task(guest,"door",str(Util.World().get_path_to(selected))): return false
	return await until(func():return ready(destination) and not session().get_node("TravelCoordinator").is_busy(),55)

func task(peer: int, operation: String, arg: String) -> bool:
	serial+=1
	var id := serial
	if peer==1: perform(id,operation,arg)
	else: perform.rpc_id(peer,id,operation,arg)
	if not await until(func():return responses.has(id),22):
		failure="no response: "+operation+" "+arg
		return false
	if not responses[id]: failure="interaction stopped: "+operation+" "+arg
	return responses[id]

# Resource meshes can have an interaction box several metres above or below
# their pivot. Sample the ground around the box and require clear line of use.
func approach_resource(button: Node3D) -> bool:
	var p=Util.Player()
	for shape in button.get_children():
		if not shape is CollisionShape3D or not shape.shape is BoxShape3D or shape.disabled: continue
		var half:Vector3=shape.shape.size*.5
		var center:Vector3=shape.global_position
		var nearest:=INF
		var fits:=0
		for height in [0.35,1.35,-1.0,half.y+2.0]:
			for distance in [1.25,1.75,2.15,2.6,3.1,.8]:
				for step in range(16):
					var point:Vector3=center+Vector3.FORWARD.rotated(Vector3.UP,TAU*step/16.0)*distance
					var ground=floor_sample(point+Vector3.UP*float(height),7.0)
					if not ground.get("standing_clear",false) or ground.normal[1]<.65: continue
					fits+=1
					var pos:Array=ground.position
					var feet:=Vector3(pos[0],pos[1]+.04,pos[2])
					var eye:Vector3=feet+(p.cam.global_position-p.global_position)
					var target:Vector3=shape.to_global(shape.to_local(eye).clamp(-half*.98,half*.98))
					nearest=minf(nearest,eye.distance_to(target))
					if eye.distance_to(target)>p.INTERACT_RANGE: continue
					var space=p.get_world_3d().direct_space_state
					if not p._has_interact_line_of_sight(space,eye,target,button): continue
					p.global_position=feet
					p.velocity=Vector3.ZERO
					var dir:Vector3=target-eye
					p.eye.global_rotation.y=atan2(-dir.x,-dir.z)
					p.cam.rotation.x=atan2(dir.y,Vector2(dir.x,dir.z).length())
					print("SULFUR_RESOURCE reachable ",button.get_path()," distance=",eye.distance_to(target)," floor=",ground.collider)
					return true
		print("SULFUR_RESOURCE no reachable surface ",button.get_path()," floors=",fits," closest=",nearest," center=",center," size=",half*2)
		return false
	return approach(button)

@rpc("any_peer","call_remote","reliable")
func reply(id: int,ok: bool) -> void:
	if multiplayer.is_server() and multiplayer.get_remote_sender_id()==guest and id==serial: responses[id]=ok

func original_choice(event: Variant) -> bool:
	var p=Util.Player()
	var hud=Util.HUD()
	var controls=get_node("/root/OrdinaryEscrowCase")
	for step in range(32):
		if hud._use_choice and event!=null and event in hud._choice_events:
			for option in hud._choice_events.size():
				if hud._message_choice_idx==hud._choice_events.find(event): break
				hud.next_choice(true)
			if hud._message_choice_idx!=hud._choice_events.find(event): return false
			await controls._press_use()
			if not hud._use_choice or event not in hud._choice_events: return true
		elif p.is_reading_messages(): await controls._press_use()
		await delay(.15)
	return false

func approach(node: Node3D) -> bool:
	if node==null or not node.can_process() or not Util.Player().alive(): return false
	var p=Util.Player()
	var delta: Vector3=p.global_position-node.global_position
	var initial_angle:=atan2(delta.z,delta.x)
	for radius in [1.25,1.75,0.95]:
		for offset in [0,45,-45,90,-90,135,-135,180]:
			var angle:=initial_angle+deg_to_rad(float(offset))
			var point:Vector3=node.global_position+Vector3(cos(angle),0,sin(angle))*float(radius)
			var hit=floor_sample(point+Vector3.UP*1.2,3.2)
			if not hit.get("standing_clear",false) or float(hit.normal[1])<.7: continue
			var xyz:Array=hit.position
			var feet:=Vector3(xyz[0],xyz[1]+.04,xyz[2])
			if feet.distance_to(node.global_position)>2.3: continue
			p.global_position=feet
			p.velocity=Vector3.ZERO
			print("SULFUR_POSITION ",node.get_path()," floor=",hit.collider)
			return true
	print("SULFUR_POSITION unavailable ",node.get_path()," at ",node.global_position)
	return false


@rpc("authority","call_remote","reliable")
func perform(id:int,op:String,arg:String) -> void:
	var w=Util.World()
	var p=Util.Player()
	var ok:=false
	match op:
		"finish_lessons":
			var lessons=session().get_node_or_null("TutorialPresenter")
			# Collecting gold can open another message after the item arrives.
			var quiet:=0
			for step in range(85):
				if p.is_reading_messages() and not p.hud._use_choice: p.hud.next_message()
				if not p.is_reading_messages() and (lessons==null or (not lessons.is_presenting() and lessons._queue.is_empty())) and not saves()._travel_busy() and not saves()._inventory_busy():
					quiet+=1
					if quiet>=5: break
				else: quiet=0
				await delay(.15)
			ok=not p.is_reading_messages() and not saves()._travel_busy() and not saves()._inventory_busy()
			if not ok:
				for group in ["CoopInventoryTransactions","CoopNarrativeSequences"]:
					for svc in get_tree().get_nodes_in_group(group):
						if svc.has_method("is_busy") and svc.is_busy(): print("SULFUR_BUSY ",svc.name)
				print("SULFUR_BLOCKED peer=",multiplayer.get_unique_id()," travel=",saves()._travel_busy()," inv=",saves()._inventory_busy()," reading=",p.is_reading_messages())
		"door":
			var door=w.get_node_or_null(arg)
			await until(func():return ready(w.scene_file_path) and not saves().loading() and not p.is_frozen(),8)
			ok=approach(door) and not door.is_locked and not door.is_blocked
			if ok:
				await get_tree().create_timer(.45).timeout
				print("SULFUR_DOOR ",arg," -> ",door.destination_scene)
				door.interact()
				if not door.confirm_enter_messages.is_empty(): ok=await original_choice(door._event_enter_confirmed)
		"gather":
			var item: String="alchemy_ingredient_"+("sulfur" if arg=="mine" else arg)
			for button in w.find_children("*","",true,false):
				if not button is TriggerButton or button.emit_output!=arg or not button.is_visible_in_tree(): continue
				if not approach_resource(button): continue
				if p.has_item(item): break
				await delay(.6)
				print("SULFUR_GATHER ",arg," scene=",w.scene_file_path," output=",button.emit_output)
				button.interact()
				if arg!="mine":
					var event=button.target.event_give_mercury if arg=="mercury" else button.target.event_give_gold_nugget
					if not await original_choice(event): break
				ok=await until(func(): return p.has_item(item),3)
				break
		"green":
			var button=w.get_node("NPCs/afflicted/StaticBody3D")
			var escrow=get_node("/root/OrdinaryEscrowCase")
			if p.has_item("elixir_green") and await until(func():return ready(PUMP) and not p.is_frozen() and button.target._coop_service._ready_for_network(),15) and approach(button):
				await delay(.7)
				escrow._case="green"
				ok=await escrow._original_use("NPCs/afflicted/StaticBody3D")
				if ok: ok=await original_choice(button.target.event_save)
				print("SULFUR_GREEN choice=",ok," paid=",button.target._is_unlocked," phase=",button.target._coop_phase," reading=",p.is_reading_messages())
				if ok:
					for step in range(35):
						if p.is_reading_messages() and not Util.HUD()._use_choice: await escrow._press_use()
						await delay(.2)
						if not button.target.hidden_wall.visible: break
					ok=not p.has_item("elixir_green") and not button.target.hidden_wall.visible
		"arena_ready":
			ok=await until(func():return arena_entered and p.alive() and w.get_node(DOORS+"DoorBoss").is_locked,8)
		"vicar_dead":
			ok=await until(func():return w.get_node("NPCs/bosssquad/vicar").dead() and not w.get_node(DOORS+"DoorBoss").can_process(),12)
			print("SULFUR_DEATH_OBSERVED ",ok)
		"full_health":
			ok=p.alive() and is_equal_approx(p.get_health(),p.MAX_HEALTH)
			print("SULFUR_HP ",p.get_health(),"/",p.MAX_HEALTH," boss=",w.get_node("NPCs/bosssquad/vicar")._health)
		"materials_result":
			var host=multiplayer.is_server()
			ok=alchemy._count("alchemy_ingredient_gold")==int(host) and alchemy._count("alchemy_ingredient_blood")==int(host) and alchemy._count("alchemy_ingredient_mercury")==int(not host)
		"green_result":
			var npc=w.get_node("NPCs/afflicted")
			ok=await until(func():return npc._is_unlocked and not npc.hidden_wall.visible and not p.has_item("elixir_green"),12)
		"gate":
			var npc=w.get_node("NPCs/cultist")
			var service=npc._coop_service
			if approach(npc) and await until(func():return service._ready_peers.size()==2 and npc.coop_near(1) and not service._blocked(),12):
				print("SULFUR_GATE consumed=",npc._has_consumed_red_elixir," invited=",npc._has_gone_to_sulfur," near=",npc.coop_near(1))
				npc.emit("raise_gates")
				ok=await until(func():return npc.cave_entrance_door._door_unlocked and not npc.is_busy(),18)
		"terminal":
			var npc=w.get_node("NPCs/cultist")
			ok=npc._has_consumed_red_elixir and npc._has_gone_to_sulfur and npc.cave_entrance_door._door_unlocked and not p.has_item("elixir_green") and not p.has_item("elixir_red")
		"red":
			var npc=w.get_node("NPC/cultist")
			if p.has_item("elixir_red") and approach(npc) and await until(func():return npc._coop_service._ready_peers.size()==2 and not npc.is_busy(),10):
				if not npc._is_at_permanent_location():
					npc.emit("talk")
					await delay(.5)
					await alchemy._close_original()
					npc.emit("fade_and_teleport")
					if not await until(func():return npc._is_at_permanent_location() and not npc.is_busy(),12): return
					if not approach(npc): return
				npc.emit("give_elixir")
				ok=await until(func():return npc._has_consumed_red_elixir and not npc._coop_service.is_busy(),12) and not p.has_item("elixir_red")
				if ok:
					ok=await original_choice(npc.event_go_to_sulfur)
	if multiplayer.is_server(): responses[id]=ok
	else: reply.rpc_id(1,id,ok)

func brew() -> bool:
	stage="brew_personal_elixirs"
	for peer in [1,guest]:
		if not await task(peer,"finish_lessons",""): return false
		if not await alchemy._command(peer,"approach",[]): return false
		for installed in range(3 if peer==1 else 2):
			if not await alchemy._command(peer,"install_if_missing",[]): return false
			if not await alchemy._command(peer,"close",[]): return false
	await alchemy._party("personal_catalysts")
	if alchemy._failed: return false
	for peer in [1,guest]:
		var expected=[true,peer==1,true,peer==1,peer==guest]
		if alchemy._rows[peer].available!=expected:
			failure="personal catalysts "+str(alchemy._rows[peer].available)
			return false
		if not await alchemy._command(peer,"focus",[]): return false
	if not await alchemy._command(1,"press",["Gold","Blood"]): return false
	if not await alchemy._command(guest,"press",["Mercury","Vitriol"]): return false
	alchemy._alchemy_final_button.rpc()
	await delay(1.5)
	await alchemy._party("campaign_brew")
	if alchemy._failed: return false
	for peer in [1,guest]:
		var items: Dictionary=alchemy._rows[peer].items
		if int(items.elixir_red)!=int(peer==1) or int(items.elixir_green)!=int(peer==guest): return false
		if not await alchemy._command(peer,"close",[]): return false
	return true

@rpc("authority","call_local","reliable")
func enter_arena() -> void:
	var world=Util.World()
	var door=world.get_node(DOORS+"DoorBoss")
	var boss=world.get_node("NPCs/bosssquad/vicar")
	var p=Util.Player()
	if not await until(func():return ready(PIT2) and not p.is_frozen(),8): return
	# The inner-palace spawn is one floor below the arena. The original
	# DoorBoss activates its encounter only on the positive approach side.
	var front: Vector3=door.global_position+Util.get_forward(door)
	var ground=floor_sample(front+Vector3.UP,4.0)
	if not ground.get("hit",false) or ground.normal[1]<.7: return
	var coords:Array=ground.position
	p.global_position=Vector3(coords[0],coords[1]+.05,coords[2])
	p.velocity=Vector3.ZERO
	await get_tree().physics_frame
	if (p.global_position-door.global_position).dot(Util.get_forward(door))<=0: return
	print("SULFUR_ARENA door=",door.is_locked," side=",(p.global_position-door.global_position).dot(Util.get_forward(door))," pos=",p.global_position)
	if not multiplayer.is_server() and not await until(func():return door.is_locked,4):
		print("SULFUR_ARENA missing host lock")
		return
	door.interact()
	if not await until(func():return p._last_used_door==door and (p.global_position-door.global_position).dot(Util.get_forward(door))<0,5):
		print("SULFUR_ARENA blocked door=",door.is_locked," pos=",p.global_position)
		return
	print("SULFUR_ARENA entered ",multiplayer.get_unique_id()," while locked=",door.is_locked)
	arena_entered=true
	if TEST_VICAR_DEATH in OS.get_cmdline_user_args(): return
	var side=1.0 if multiplayer.is_server() else -1.0
	var point:Vector3=p.global_position+Vector3(side*2.4,1.1,1.8)
	var cover=floor_sample(point,3.0)
	if cover.get("standing_clear",false) and cover.normal[1]>.7:
		var xyz:Array=cover.position
		p.global_position=Vector3(xyz[0],xyz[1]+.05,xyz[2])
	await delay(.7)
	p._switch_weapon(2)
	await delay(.8)
	var hitboxes: Array=[]
	for node in boss.find_children("*","",true,false):
		if node is HitBox and node.entity==boss:
			for shape in node.get_children():
				if shape is CollisionShape3D and not shape.disabled:
					if node==boss.head_hitbox or "head" in str(node.name).to_lower(): hitboxes.push_front(shape)
					else: hitboxes.append(shape)
	var end:=Time.get_ticks_msec()+78000
	var next_log:=0
	var reloading_until:=0
	while Time.get_ticks_msec()<end and Util.World()==world and boss.alive() and p.alive():
		var aimed:=false
		for shape in hitboxes:
			var dir:Vector3=shape.global_position-p.cam.global_position
			p.eye.global_rotation.y=atan2(-dir.x,-dir.z)
			p.cam.rotation.x=atan2(dir.y,Vector2(dir.x,dir.z).length())
			p.raycast.force_raycast_update()
			var hit=p.raycast.get_collider()
			if hit is HitBox and hit.entity==boss:
				aimed=true
				break
		var strafe_dir="right" if multiplayer.is_server() else "left"
		var strafe_opposite="left" if multiplayer.is_server() else "right"
		var first_arc=(Time.get_ticks_msec()/2400)%2==0
		Input.action_release(strafe_opposite if first_arc else strafe_dir)
		Input.action_press(strafe_dir if first_arc else strafe_opposite)
		if Time.get_ticks_msec()>next_log:
			next_log=Time.get_ticks_msec()+3000
			print("SULFUR_ARENA aimed=",aimed," shapes=",hitboxes.size()," hp=",p.get_health()," boss=",boss._health," shield=",boss._get_shield_alpha()," clip=",p.weapon.clip1() if p.weapon else -1," camera=",p.cam.current," hit=",p.raycast.get_collider()," pos=",p.global_position)
		if not p.is_frozen() and p.weapon and not p.hand_animating:
			if p.weapon.clip1()<=0 and Time.get_ticks_msec()>reloading_until:
				Input.action_release("fire1")
				if p.weapon_slot==2 and p.has_item("ammo_9mm") or p.weapon_slot==3 and p.has_item("ammo_12gauge"):
					Input.action_press("reload")
					reloading_until=Time.get_ticks_msec()+2000
				elif p.weapon_slot!=1 and p.weapon_slots[0].clip1()>0: p._switch_weapon(1)
				elif p.weapon_slot!=3 and p.has_item("ammo_12gauge"): p._switch_weapon(3)
			elif aimed and boss._get_shield_alpha()<=0.1:
				Input.action_press("fire1")
		await delay(.105)
		Input.action_release("reload")
		if not aimed or p.weapon==null or not p.weapon.is_full_auto(): Input.action_release("fire1")
		await get_tree().physics_frame
	Input.action_release("fire1")
	Input.action_release("left")
	Input.action_release("right")
	print("SULFUR_ARENA end boss=",boss._health," hp=",p.get_health())

