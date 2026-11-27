extends "res://scripts/coop/monster_recheck_case.gd"

var reported_patches := {}
var sent_patch := ""

@rpc("any_peer","call_local","reliable")
func report_patch(key: String, point: Vector3) -> void:
	if multiplayer.is_server() and key==label:
		reported_patches[multiplayer.get_remote_sender_id()]=point

func trace_child(ref: WeakRef,key: String,asset: String,ordinal: int) -> void:
	var n=ref.get_ref()
	if is_instance_valid(n) and key==label and asset=="projectile_frog_ground_poison" and sent_patch!=key:
		sent_patch=key
		if multiplayer.is_server():report_patch(key,n.global_position)
		else:report_patch.rpc_id(1,key,n.global_position)
	super(ref,key,asset,ordinal)

func danger_zone(a: Node,id: String,lead: int,other: int,near: Vector3) -> void:
	if id=="slug":
		await super(a,id,lead,other,near)
		await delay(65)
		stamp("long poison window ended",active_hazards.size())
		return
	reported_patches.clear()
	var aim=point_for(a,7)
	if aim==null:aim=near
	place(lead,aim)
	place(other,near+Vector3.UP*20)
	await delay(.4)
	a.net.notice(lead)
	if not await start_clip(a,"attack_spit"):block(label,"no spit");return
	var born=await until(func():return children_seen.get("projectile_frog_spit_large",0)>0,5)
	if not born:block(label,"no live large spit");return
	place(lead,aim+Vector3.UP*12)
	if not await until(func():return not reported_patches.is_empty(),6):
		block(label,"neither endpoint reported an original ground patch");return
	var pt=reported_patches.values()[0]
	place(other,pt+Vector3.RIGHT*12)
	if lead==1:enter_patch(pt)
	else:enter_patch.rpc_id(lead,pt)
	stamp("patch from either endpoint",[str(pt),reported_patches.size(),lead])
	await delay(1.6)
	place(lead,pt+Vector3.RIGHT*11)
	stamp("leave native patch",lead)
	await delay(3)

func special_case(a: Node,id: String,lead: int,other: int,near: Vector3,path: String) -> void:
	if id=="hollow":
		if not await approach(a,lead,other,near):block(label,"opening target missing");return
		if not await until(func():return children_seen.has("projectile_hollow_orb"),10):
			block(label,"no native orb during approach");return
		if lead==1:death()
		else:death.rpc_id(lead)
		place(other,near)
		for tick in 14:
			stamp("orb survivor",[eligible(a,other),a.get("_orb_cooldown")])
			await delay(.4)
	elif id=="negative":
		place(lead,near)
		place(other,near+Vector3.UP*18)
		await delay(.4)
		a.net.notice(lead)
		var muzzle=a.range_attack_entity_start_node
		if not muzzle:
			var origin=a.find_children("*","Marker3D",true,false)
			if not origin.is_empty():muzzle=origin[0]
		if not muzzle:block(label,"native emission origin missing");return
		stamp("native flame callback",[str(a.get_path_to(muzzle)),a.net.target_peer,lead])
		a._spawn_flame(muzzle)
		await delay(3)
	elif id=="anemone":
		if not await approach(a,lead,other,near):block(label,"first target missing");return
		await start_clip(a,"attack")
		if not await until(func():return a._attack_gen>0,5):block(label,"no first hand");return
		var prior=a._attack_gen
		var hand=a._pooled_projectile.get_instance_id()
		var side=point_for(a,4)
		if side==null:side=different_side(a,near)
		place(lead,near+Vector3.UP*25)
		place(other,side)
		await delay(.3)
		a.net.notice(other)
		if not await until(func():return a.net.target_peer==other,5):block(label,"no second lock");return
		stamp("second hand lock",[prior,hand,other,str(side)])
		await until(func():return a._attack_gen>prior and a.net.target_peer==other,7)
		stamp("second hand outcome",[prior,a._attack_gen,hand,a._pooled_projectile.get_instance_id(),a.net.target_peer,str(a._pooled_projectile.global_position),str(side)])
		await delay(2)
	else:await super(a,id,lead,other,near,path)

