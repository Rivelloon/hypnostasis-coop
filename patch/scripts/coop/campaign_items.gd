extends Node
## Source-scoped personal claims. Inventory receipts and the host ledger are
## committed in the same party checkpoint. Unknown delivery never retries loot.
const Policy = preload("res://scripts/coop/item_policy.gd")
var sources: Dictionary = {}
var receipts: Dictionary = {}
var personal: Dictionary = {}
var _auto_accum := 0.0
var host_orbs := -1
var pending: Dictionary = {}
var _finished_requests: Dictionary = {}
var local_pending := ""
var epoch := ""
var recovery := false
var script_pending: Dictionary = {}
var _script_callbacks: Dictionary = {}
var _owed_notice: Dictionary = {}
var serial := 0
var local_deadline := 0
var rounds: Dictionary = {}
var _marked: Dictionary = {}
var _mark_world: WeakRef
var _pending_orbs: Array = []
var _orb_events: Array[Event] = []
var _orb_notified := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("CoopInventoryTransactions")
	reset_campaign()
	multiplayer.peer_disconnected.connect(func(peer):
		for job in pending.values():
			if int(job.peer)==peer: _uncertain()
	)
	multiplayer.server_disconnected.connect(func():
		if not local_pending.is_empty() or not script_pending.is_empty(): recovery=true
	)

func session() -> Node: return get_parent()
func saves() -> Node: return session().get_node("MPSaves")
func pid(peer: int) -> String: return saves().player_id_for_peer(peer)
func world() -> Node: return Util.World()
func online() -> bool: return session().is_online()
func host() -> bool: return not online() or multiplayer.is_server()
func key(node: Node) -> String: return world().scene_file_path+"|"+str(world().get_path_to(node))
func context() -> String:
	return session().get_node("SharedItems").transaction_context()

func reset_campaign() -> void:
	_finished_requests.clear()
	_script_callbacks.clear()
	sources.clear(); receipts.clear(); personal.clear(); pending.clear(); script_pending.clear(); _owed_notice.clear(); local_pending=""; recovery=false; host_orbs=-1
	epoch="%d-%d" % [Time.get_ticks_usec(),randi()]
	rounds.clear(); _marked.clear(); _pending_orbs.clear(); _orb_notified=false

func members() -> Array:
	var ids: Array=[]
	for id in saves()._campaign_members:
		if not str(id).is_empty() and str(id) not in ids: ids.append(str(id))
	for peer in session().get_node("SharedItems")._approved:
		var id:=pid(int(peer))
		if not id.is_empty() and id not in ids: ids.append(id)
	return ids

func eligible_pickup(node: Node) -> bool:
	return online() and node is PickUp and not str(node.name).begins_with("NetDrop_") and not node.get_meta("coop_transfer",false) and Policy.supplies(node.item_data.unique_name)

func request_pickup(node: Node) -> void:
	request(node,"pickup","")

func request(node: Node,kind: String,choice: String) -> void:
	if node!=null and node.has_meta("coop_pressure_extra"): return
	if not online() or world()==null or local_pending!="" or is_busy() or saves().has_active_transactions(): return
	if Util.Player()==null or Util.Player()._dead: return
	if context()=="":
		Util.simple_message("队伍正在同步物品，请稍后再试。")
		return
	var source:=key(node)
	if kind=="corpse": source += "|corpse:"+str(node._looted_times_remaining)
	if kind=="vending": source += "|vending:"+str(node._num_items)
	if kind not in ["corpse","vending"] and receipts.has(source):
		Util.simple_message("你已经领取过这里的物品或强化。")
		return
	serial+=1
	local_pending="%s:%s:%d" % [saves().player_id,epoch,serial]
	local_deadline=Time.get_ticks_msec()+10000
	if host(): _request(1,local_pending,world().scene_file_path,str(world().get_path_to(node)),kind,choice,context())
	else: _request_rpc.rpc_id(1,local_pending,world().scene_file_path,str(world().get_path_to(node)),kind,choice,context())

@rpc("any_peer","call_remote","reliable")
func _request_rpc(id: String,scene: String,path: String,kind: String,choice: String,ctx: String) -> void:
	if host(): _request(multiplayer.get_remote_sender_id(),id,scene,path,kind,choice,ctx)

func _request(peer: int,id: String,scene: String,path: String,kind: String,choice: String,ctx: String) -> void:
	if id.is_empty() or id.length()>200: return
	# An accepted job may already have delivered inventory. Do not reject it
	# after a later range/state change, or replay it as a fresh source claim.
	if _finished_requests.has(id):
		var end:Dictionary=_finished_requests[id]
		if end.peer==peer and end.context==ctx: _send(peer,"_rejected",[id,"这次领取已经处理完成。"])
		return
	if pending.has(id):
		var job:Dictionary=pending[id]
		if job.peer!=peer or job.packet.context!=ctx:return
		if job.phase=="settled": _send(peer,"_settled",[job.packet,bool(job.get("ok",false))])
		else: _send(peer,"_grant",[job.packet])
		return
	# Every pre-grant refusal must close the request on its initiating peer.
	# Unknown post-grant outcomes still require the existing recovery fence.
	if ctx=="" or ctx!=context() or recovery or world()==null or scene!=world().scene_file_path:
		_send(peer,"_rejected",[id,"场景或物品状态已变化，本次没有领取，请稍后重试。"]);return
	if peer!=1 and peer not in session().peers_in_scene():
		_send(peer,"_rejected",[id,"尚未完成当前区域同步，请稍后重试。"]);return
	if saves().saving() or saves().loading() or session().get_node("TravelCoordinator").is_busy(): _send(peer,"_rejected",[id,"队伍正在存档或换区，请稍后再试。"]); return
	var node=world().get_node_or_null(path)
	if node!=null and node.has_meta("coop_pressure_extra"):
		_send(peer,"_rejected",[id,"这具尸体没有可搜刮的物资。"]);return
	var actor=Util.Player() if peer==1 else session().get_remote_players().get(peer)
	if not node is Node3D or actor==null or (actor._dead if peer==1 else actor.is_dead()):
		_send(peer,"_rejected",[id,"当前状态无法领取，物品没有被消耗。"]);return
	# Corpse roots can be separated from their animated loot hitbox.
	var point:Vector3=node.global_position
	if kind=="corpse" and node is NPCBase and is_instance_valid(node._loot_hitbox):point=node._loot_hitbox.global_position
	if point.distance_to(actor.global_position)>6:
		_send(peer,"_rejected",[id,"距离太远，请靠近后再试。"]);return
	var identity:=pid(peer)
	if identity.is_empty():
		_send(peer,"_rejected",[id,"队员身份尚未就绪，请稍后重试。"]);return
	var source:=key(node)
	if kind in ["corpse","vending"]:
		# The author can kill via decapitation/script without zeroing body HP.
		if (kind=="corpse" and (not node is NPCBase or not node.dead() or not is_instance_valid(node._loot_hitbox) or node._loot_hitbox.npc_name!=choice)) or (kind=="vending" and (not node is PropVendingMachine or node.inactive)):
			_send(peer,"_rejected",[id,"这里目前无法搜取，本次没有领取。"]);return
		source=_next_round(node,kind,identity)
		if source.is_empty(): _send(peer,"_rejected",[id,"你已领完这里属于自己的物资。"]); return
	for job in pending.values():
		if job.packet.source==source and job.packet.pid==identity: _send(peer,"_rejected",[id,"该领取尚在处理中。"]); return

	var item:=""; var quantity:=0
	if kind=="pickup":
		if not eligible_pickup(node) or node.disable_pickup:
			_send(peer,"_rejected",[id,"物品目前无法领取，请稍后重试。"]);return
		item=node.item_data.unique_name; quantity=int(node.item_data.quantity)
	elif kind=="corpse":
		if node.is_looted():
			_send(peer,"_rejected",[id,"这具尸体已搜完。"]);return
		var loot:Dictionary={"unique_name":sources[source].item,"count":sources[source].quantity} if sources.has(source) else node.get_or_generate_loot(choice)
		# Cache the authored roll before anyone consumes it; later members use
		# this exact result even when another member has advanced several rolls.
		if not sources.has(source):
			node._has_pending_loot=false; node._pending_loot={}
		item=str(loot.get("unique_name","")); quantity=int(loot.get("count",1))
		if item=="null" or quantity<=0: item=""; quantity=0
		if item=="silver_coin":
			var wallet=session().get_node("PurchaseCoordinator")
			wallet._enroll_members()
			if wallet.account.credit(source+"|silver_coin",quantity):
				wallet._broadcast_balance()
			if not sources.has(source): sources[source]={"kind":kind,"item":item,"quantity":quantity,"members":rounds[key(node)].members.duplicate(),"claimed":{}}
			for member in sources[source].members: sources[source].claimed[member]=true
			_update_rounds(node,kind,scene,path)
			_send(peer,"_rejected",[id,"队伍各获得了 %d 银币。" % quantity])
			return
	elif kind=="vending":
		if node._num_items<=0:
			_send(peer,"_rejected",[id,"这里已经没有物资了。"]);return
		var loot:Dictionary=LootTable.get_event_loot("vending_machine") if not sources.has(source) else {"unique_name":sources[source].item,"count":sources[source].quantity}
		item=str(loot.get("unique_name","")); quantity=int(loot.get("count",1))
		if item=="null" or quantity<=0: item=""; quantity=0
	elif kind=="orb":
		if not node is DarkOrb or node.visual_only or node.get("_legacy_used")==true or choice not in ["health","damage","stamina"]:
			_send(peer,"_rejected",[id,"强化条件已变化，本次没有领取。"]);return
	else:
		_send(peer,"_rejected",[id,"无法识别这次领取操作。"]);return
	if not sources.has(source): sources[source]={"kind":kind,"item":item,"quantity":quantity,"members":rounds[key(node)].members.duplicate() if kind in ["corpse","vending"] else members(),"claimed":{}}
	var row:Dictionary=sources[source]
	item=str(row.item); quantity=int(row.quantity)
	if identity not in row.members or row.claimed.has(identity): _send(peer,"_rejected",[id,"你已经领取过这里的物品或强化。"]); return
	var packet:={"id":id,"epoch":epoch,"context":ctx,"source":source,"scene":scene,"path":path,"pid":identity,"kind":kind,"choice":choice,"item":item,"quantity":quantity}
	pending[id]={"peer":peer,"packet":packet,"deadline":Time.get_ticks_msec()+10000,"phase":"grant"}
	_send(peer,"_grant",[packet])

func _send(peer: int,method: String,args: Array) -> void:
	if peer==multiplayer.get_unique_id(): callv(method,args)
	else: callv("rpc_id",[peer,method]+args)

@rpc("authority","call_remote","reliable")
func _rejected(id: String,message: String) -> void:
	if id!=local_pending: return
	local_pending=""
	Util.simple_message(message)

@rpc("authority","call_remote","reliable")
func _grant(packet: Dictionary) -> void:
	if packet.get("context","")=="" or packet.context!=context():return
	if packet.id!=local_pending or recovery or world()==null or packet.scene!=world().scene_file_path or packet.pid!=saves().player_id: return
	var source:=str(packet.source)
	var ok:=receipts.has(source)
	if not ok:
		var node=world().get_node_or_null(packet.path)
		if node==null and packet.kind!="orb": _uncertain(); return
		if packet.kind in ["pickup","corpse","vending"]:
			var data = node.item_data.duplicate(true) if packet.kind=="pickup" else (Items.item_table[packet.item].duplicate(true) if packet.item!="" else null)
			if packet.kind in ["corpse","vending"] and data!=null: data.quantity=int(packet.quantity)
			if data!=null and (data.unique_name!=packet.item or int(data.quantity)!=int(packet.quantity)): _uncertain(); return
			ok=data==null or Util.Player().give_item_data(data)
		elif packet.kind=="orb":
			Util.Player().apply_orb_upgrade(packet.choice); ok=true
			Util.multiple_messages([L10n.tr_prop("prop_dark_orb_"+str(packet.choice)+"_increased"),L10n.tr_prop("prop_dark_orb_burden")])
		if ok:
			receipts[source]=true
			if packet.kind=="pickup": _mark_pickup(node)
			# Trigger the original personal lesson after this person's successful
			# insertion. Do not destroy the world source for other members.
			if packet.kind=="pickup" and node.event!=null: session().get_node("TutorialPresenter").personal_pickup_event(node.event)
	if host(): _delivered(1,packet,ok)
	else: _delivered_rpc.rpc_id(1,packet,ok)

@rpc("any_peer","call_remote","reliable")
func _delivered_rpc(packet: Dictionary,ok: bool) -> void:
	if host(): _delivered(multiplayer.get_remote_sender_id(),packet,ok)

func _delivered(peer: int,packet: Dictionary,ok: bool) -> void:
	if packet.get("context","")=="" or packet.context!=context():return
	if recovery or not pending.has(packet.id): return
	var job:Dictionary=pending[packet.id]
	if job.peer!=peer or job.packet!=packet or packet.epoch!=epoch: return
	if ok:
		sources[packet.source].claimed[packet.pid]=true
		if packet.kind=="corpse" and Policy.equipment(packet.item):
			# Equipment is granted through the one-time team entitlement, not
			# again by each person's ordinary corpse-supply claim.
			session().get_node("SharedItems").authorize_scripted_reward(packet.item,peer)
			for member in sources[packet.source].members: sources[packet.source].claimed[member]=true
	job.phase="settled"
	job.ok=ok
	_send(peer,"_settled",[packet,ok])

@rpc("authority","call_remote","reliable")
func _settled(packet: Dictionary,ok: bool) -> void:
	if packet.get("context","")=="" or packet.context!=context():return
	if packet.id!=local_pending: return
	local_pending=""
	if not ok: Util.simple_message("背包已满，本次未领取；腾出空间后可再来拿。")
	elif packet.kind in ["corpse","vending"] and packet.item=="": Util.simple_message("这里没有可用的物资。")
	if host(): _finish(1,packet)
	else: _finish_rpc.rpc_id(1,packet)

@rpc("any_peer","call_remote","reliable")
func _finish_rpc(packet: Dictionary) -> void:
	if host(): _finish(multiplayer.get_remote_sender_id(),packet)

func _finish(peer: int,packet: Dictionary) -> void:
	if packet.get("context","")=="" or packet.context!=context():return
	if not pending.has(packet.id) or pending[packet.id].peer!=peer or pending[packet.id].packet!=packet: return
	_finished_requests[packet.id]={"peer":peer,"context":packet.context}
	pending.erase(packet.id)
	var row:Dictionary=sources[packet.source]
	if row.kind in ["corpse","vending"]:
		var node=world().get_node_or_null(packet.path)
		if node!=null: _update_rounds(node,row.kind,packet.scene,packet.path)
	elif row.claimed.size()==row.members.size():
		if row.kind=="pickup": _remove.rpc(packet.scene,packet.path,packet.context)

func _next_round(node: Node,kind: String,identity: String) -> String:
	var base:=key(node)
	if not rounds.has(base):
		var total:int=int(node._looted_times_remaining if kind=="corpse" else node._num_items)
		if total<=0: return ""
		rounds[base]={"kind":kind,"total":total,"members":members()}
	var row:Dictionary=rounds[base]
	if identity not in row.members: return ""
	for number in range(int(row.total),0,-1):
		var source:=base+"|"+kind+":"+str(number)
		if not sources.has(source) or not sources[source].claimed.has(identity): return source
	return ""

func _update_rounds(node: Node,kind: String,scene: String,path: String) -> void:
	var base:=key(node)
	var remaining:=0
	for number in range(int(rounds[base].total),0,-1):
		var source:=base+"|"+kind+":"+str(number)
		if not sources.has(source) or sources[source].claimed.size()<sources[source].members.size(): remaining+=1
	if kind=="corpse":
		node._looted_times_remaining=remaining; node._has_looted=true
		_corpse_state.rpc(scene,path,remaining,context())
	else:
		node._num_items=remaining
		_vending_state.rpc(scene,path,remaining,context())

func _mark_pickup(node: Node) -> void:
	if node==null or node.is_queued_for_deletion() or node.has_node("CoopClaimedLabel"): return
	var label:=Label3D.new()
	label.name="CoopClaimedLabel"; label.text="已领取"; label.font=preload("res://scripts/coop/ui_input_guard.gd").font()
	label.font_size=26; label.pixel_size=.0015; label.position.y=.23
	label.billboard=BaseMaterial3D.BILLBOARD_ENABLED; label.modulate=Color(.6,.6,.6)
	label.visibility_range_end=4.0; label.no_depth_test=false
	node.add_child(label)

func _refresh_marks() -> void:
	if world()==null: return
	if _mark_world==null or _mark_world.get_ref()!=world(): _mark_world=weakref(world()); _marked.clear()
	var prefix:String=world().scene_file_path+"|"
	for source in receipts:
		if _marked.has(source) or not str(source).begins_with(prefix): continue
		if "|" in str(source).trim_prefix(prefix): continue
		var node=world().get_node_or_null(str(source).trim_prefix(prefix))
		if node is PickUp:
			_mark_pickup(node)
			_marked[source]=true

@rpc("authority","call_remote","reliable")
func _corpse_state(scene: String,path: String,remaining: int,ctx: String) -> void:
	if ctx=="" or ctx!=context():return
	if world()==null or world().scene_file_path!=scene: return
	var node=world().get_node_or_null(path)
	if node is NPCBase:
		node._looted_times_remaining=remaining
		node._has_looted=true
		node._has_pending_loot=false
		node._pending_loot={}

@rpc("authority","call_remote","reliable")
func _vending_state(scene: String,path: String,remaining: int,ctx: String) -> void:
	if ctx=="" or ctx!=context():return
	if world()==null or world().scene_file_path!=scene: return
	var node=world().get_node_or_null(path)
	if node is PropVendingMachine: node._num_items=remaining

@rpc("authority","call_local","reliable")
func _remove(scene: String,path: String,ctx: String) -> void:
	if ctx=="" or ctx!=context():return
	if world()==null or world().scene_file_path!=scene: return
	var node=world().get_node_or_null(path)
	if node is PickUp:
		if "net" in node and node.net!=null: node.net._forget(path)
		node.queue_free()

func _process(delta: float) -> void:
	if not online() or recovery: return
	_auto_accum += delta
	if _auto_accum>=1.0:
		_auto_accum=0.0
		_refresh_marks()
		if host(): _deliver_rewards(); _offer_orbs()
		if host() and Util.Player()!=null:
			var p=Util.Player()
			host_orbs=int(p._orb_health_upgrades+p._orb_damage_upgrades+p._orb_stamina_upgrades)
			_world_facts.rpc(host_orbs,session().get_node("SharedItems")._token)
	if local_pending!="" and Time.get_ticks_msec()>local_deadline: _uncertain()
	for job in pending.values():
		if Time.get_ticks_msec()>int(job.deadline): _uncertain(); return
	for deadline in script_pending.values():
		if Time.get_ticks_msec()>int(deadline): _uncertain(); return

func _uncertain() -> void:
	recovery=true
	if online():
		if host(): _hold.rpc()
		else: _uncertain_rpc.rpc_id(1)

@rpc("any_peer","call_remote","reliable")
func _uncertain_rpc() -> void:
	if host(): _hold.rpc()

@rpc("authority","call_local","reliable")
func _hold() -> void:
	recovery=true
	saves().hold_failed_world()

func is_busy() -> bool: return recovery or not pending.is_empty() or not script_pending.is_empty() or local_pending!=""
func requires_checkpoint() -> bool: return recovery
func can_restore_checkpoint() -> bool: return recovery or (pending.is_empty() and script_pending.is_empty() and local_pending=="")
func on_checkpoint_restored() -> void:
	_finished_requests.clear()
	_script_callbacks.clear()
	pending.clear(); script_pending.clear(); _owed_notice.clear(); local_pending=""; recovery=false; epoch="%d-%d" % [Time.get_ticks_usec(),randi()]
	_marked.clear(); _pending_orbs.clear(); _orb_notified=false
func serialize_campaign() -> Dictionary: return {"version":1,"sources":sources.duplicate(true),"rounds":rounds.duplicate(true)}
func serialize_player() -> Dictionary: return {"version":1,"receipts":receipts.duplicate(true),"personal":personal.duplicate(true)}
func restore_campaign(data: Dictionary) -> void:
	sources=data.get("sources",{}).duplicate(true); rounds=data.get("rounds",{}).duplicate(true); on_checkpoint_restored()
func restore_player(data: Dictionary) -> void:
	receipts=data.get("receipts",{}).duplicate(true); personal=data.get("personal",{}).duplicate(true); on_checkpoint_restored()

static func valid(data: Variant,campaign: bool) -> bool:
	if not data is Dictionary: return false
	if data.is_empty(): return true # Legacy checkpoint.
	if data.get("version") not in [1,1.0]: return false
	var entries=data.get("sources" if campaign else "receipts")
	if not entries is Dictionary or entries.size()>30000: return false
	if campaign:
		if not data.get("rounds",{}) is Dictionary: return false
		for source in data.get("rounds",{}):
			var row=data.rounds[source]
			if not source is String or not row is Dictionary or row.get("kind","") not in ["corpse","vending"] or not row.get("members") is Array: return false
			if not row.get("total") is int and not row.get("total") is float: return false
			if not is_finite(float(row.total)) or float(row.total)!=floor(float(row.total)) or row.total<1 or row.total>100: return false
			if row.members.is_empty() or row.members.size()>128: return false
			for member in row.members:
				if not member is String or member.is_empty(): return false
	if not campaign:
		var states=data.get("personal",{})
		if not states is Dictionary or states.size()>3000: return false
		for source in states:
			if not source is String or source.length()>4096: return false
			if source.ends_with("|alchemy"):
				if not states[source] is Array or states[source].size()!=5: return false
				for present in states[source]:
					if not present is bool: return false
			elif source.ends_with("|drinks"):
				if not (states[source] is int or states[source] is float) or states[source]<0 or states[source]>3 or float(states[source])!=floor(float(states[source])): return false
			else: return false
	for source in entries:
		if not source is String or source.length()>4096: return false
		if not campaign:
			if entries[source]!=true: return false
			continue
		var row=entries[source]
		if not row is Dictionary or row.get("kind") not in ["pickup","orb","corpse","vending","reward"] or not row.get("members") is Array or not row.get("claimed") is Dictionary: return false
		if not row.get("item","") is String or not row.get("quantity",0) is float and not row.get("quantity",0) is int: return false
		if not is_finite(float(row.get("quantity",0))) or float(row.get("quantity",0))!=floor(float(row.get("quantity",0))) or float(row.get("quantity",0))<0 or float(row.get("quantity",0))>1000000: return false
		if row.members.is_empty() or row.members.size()>128: return false
		var unique := {}
		for pid in row.members:
			if not pid is String or pid.is_empty() or unique.has(pid): return false
			unique[pid]=true
		for pid in row.claimed:
			if pid not in row.members or row.claimed[pid]!=true: return false
	return true

func scripted_reward(source: Node,item: String,quantity: int = 1,on_committed: Callable = Callable(),reward_tag: String = "") -> void:
	if not online() or world()==null or recovery:return
	serial+=1
	var id: String="%s:script:%d" % [epoch,serial]
	# Dialogue callbacks may arrive just after scene release, before the local
	# reward generation has been accepted. Hold this operation, not the old
	# token, until that handshake finishes. A load/world replacement cancels it.
	var original_world:=weakref(world())
	var original_source:=weakref(source)
	var original_epoch:=epoch
	script_pending[id]=Time.get_ticks_msec()+10000
	while context()=="" and online() and not recovery and epoch==original_epoch and original_world.get_ref()==world() and original_source.get_ref()!=null:
		await get_tree().create_timer(.05,true).timeout
	if epoch!=original_epoch:return
	if context()=="" or recovery or original_world.get_ref()!=world() or original_source.get_ref()==null:
		if online() and not recovery:_uncertain()
		return
	var path := str(world().get_path_to(source))
	if host():
		var ok:=_script_reward(1,world().scene_file_path,path,item,quantity,context(),reward_tag)
		script_pending.erase(id)
		if ok:
			if on_committed.is_valid():on_committed.call()
		else:_uncertain()
	else:
		_script_callbacks[id]={"context":context(),"callback":on_committed,"source":weakref(source)}
		_script_reward_rpc.rpc_id(1,world().scene_file_path,path,item,quantity,id,context(),reward_tag)

@rpc("any_peer","call_remote","reliable")
func _script_reward_rpc(scene: String,path: String,item: String,quantity: int,id: String,ctx: String,reward_tag: String) -> void:
	if host():
		var peer:=multiplayer.get_remote_sender_id()
		if ctx=="" or ctx!=context():return
		var ok:=_script_reward(peer,scene,path,item,quantity,ctx,reward_tag)
		_script_ack.rpc_id(peer,id,ok,ctx)

@rpc("authority","call_remote","reliable")
func _script_ack(id: String,ok: bool,ctx: String) -> void:
	if not script_pending.has(id) or not _script_callbacks.has(id) or ctx=="" or ctx!=context() or _script_callbacks[id].context!=ctx: return
	var callback:Dictionary=_script_callbacks[id]
	script_pending.erase(id)
	_script_callbacks.erase(id)
	# The committed callback may start the next authored interaction. Release
	# this completed operation first, in the same frame, as on the host path.
	if ok and callback.source.get_ref()!=null and callback.callback.is_valid():callback.callback.call()
	if not ok: _uncertain()

func _script_reward(peer: int,scene: String,path: String,item: String,quantity: int,ctx: String,reward_tag: String = "") -> bool:
	if recovery or ctx=="" or ctx!=context() or saves().saving() or saves().loading() or session().get_node("TravelCoordinator").is_busy():return false
	if world()==null or scene!=world().scene_file_path or not Items.item_table.has(item) or quantity<=0 or quantity>1000: return false
	if peer!=1 and peer not in session().peers_in_scene(): return false
	var node=world().get_node_or_null(path)
	if node==null: return false
	var valid_source := false
	if node is EventItem: valid_source=node.method==EventItem.Method.GIVE and node.item!=null and node.item.unique_name==item and int(node.item.quantity)==quantity
	else:
		var script: Script=node.get_script()
		while script!=null:
			if (script.resource_path.ends_with("/mannequin.gd") and item=="first_aid_kit") or (script.resource_path.ends_with("/masked.gd") and item=="scarab"): valid_source=quantity==1
			script=script.get_base_script()
	if not valid_source: return false
	if item=="scarab":
		var wallet=session().get_node("PurchaseCoordinator")
		wallet._enroll_members()
		if reward_tag not in ["","challenge","gamble"]:return false
		var legacy:=scene+"|"+path+"|scarab"
		var source_key:=legacy+("|"+reward_tag if reward_tag!="" else "")
		# Old saves cannot distinguish which of this NPC's two rewards paid.
		# Preserve their recorded entitlement; no speculative historical grant.
		if wallet.account.credits.has(legacy) or wallet.account.credits.has(source_key):return true
		if not wallet.account.credit(source_key,quantity,"scarab"):return false
		wallet._broadcast_balance()
		return true
	if Policy.equipment(item):
		return session().get_node("SharedItems").authorize_scripted_reward(item)
	var source:=scene+"|"+path+"|reward:"+item
	if not sources.has(source): sources[source]={"kind":"reward","item":item,"quantity":quantity,"members":members(),"claimed":{}}
	_deliver_rewards()

	return true

func _deliver_rewards() -> void:
	var shared=session().get_node("SharedItems")
	if not shared._local_ready or saves().saving() or saves().loading(): return
	for source in sources:
		var row:Dictionary=sources[source]
		if row.kind!="reward": continue
		for peer in [1]+Array(multiplayer.get_peers()):
			var identity:=pid(peer)
			if identity in row.members and not row.claimed.has(identity): _send(peer,"_auto_reward",[source,row.item,int(row.quantity),shared._token,identity])

@rpc("authority","call_remote","reliable")
func _auto_reward(source: String,item: String,quantity: int,token: String,identity: String) -> void:
	var shared=session().get_node("SharedItems")
	var player=Util.Player()
	if recovery or identity!=saves().player_id or token!=shared._token or not shared._local_ready or player==null or player!=shared._ready_player or saves().has_active_transactions() or player.inventory_control.grabbed_item_data!=null: return
	if not receipts.has(source):
		var data:Resource=Items.item_table[item].duplicate(true)
		data.quantity=quantity
		if not player.inventory_data.can_pick_up_item_data(data):
			if not _owed_notice.has(source):
				_owed_notice[source]=true
				Util.simple_message("物品已记为待领，腾出背包空间后自动补发：%s" % data.get_display_name())
			return
		if not player.give_item_data(data): return
		receipts[source]=true
	if host(): _auto_ack(1,source,token)
	else: _auto_ack_rpc.rpc_id(1,source,token)

@rpc("any_peer","call_remote","reliable")
func _auto_ack_rpc(source: String,token: String) -> void:
	if host(): _auto_ack(multiplayer.get_remote_sender_id(),source,token)

func _auto_ack(peer: int,source: String,token: String) -> void:
	if token!=session().get_node("SharedItems")._token or not sources.has(source): return
	var identity:=pid(peer)
	if sources[source].kind=="reward" and identity in sources[source].members: sources[source].claimed[identity]=true

func take_personal(source: Node,item: String) -> bool:
	var id:=key(source)+"|personal:"+item
	if receipts.has(id): Util.simple_message("你已领取过这里的材料。"); return false
	if is_busy() or saves().has_active_transactions(): return false
	if not Util.Player().give_item(item): return false
	receipts[id]=true
	return true

func _offer_orbs() -> void:
	if saves().saving() or saves().loading() or world()==null: return
	for peer in [1]+Array(multiplayer.get_peers()):
		var owed:Array=[]
		var identity:=pid(peer)
		for source in sources:
			var row:Dictionary=sources[source]
			if row.kind=="orb" and identity in row.members and not row.claimed.has(identity): owed.append(source)
		_send(peer,"_orb_offers",[owed,session().get_node("SharedItems")._token])

@rpc("authority","call_remote","reliable")
func _orb_offers(owed: Array,token: String) -> void:
	if token!=session().get_node("SharedItems")._token or saves().loading(): return
	_pending_orbs=owed.filter(func(source): return not receipts.has(str(source)))
	var p=Util.Player()
	if not _pending_orbs.is_empty() and not _orb_notified and p!=null and p.alive():
		_orb_notified=true
		session().get_node("Chat").notice("队伍发现的暗球仍有你的强化资格；可返回原处选择，或输入 /暗球 补选。普通药品和材料仍需本人拾取。")
	if _pending_orbs.is_empty(): _orb_notified=false

func show_pending_orb() -> void:
	var p=Util.Player()
	if p==null or not p.alive() or p.is_reading_messages() or is_busy() or saves().has_active_transactions() or get_tree().paused: return
	if _pending_orbs.is_empty(): Util.simple_message("没有待选择的暗球强化。"); return
	for event in _orb_events:
		if is_instance_valid(event): event.queue_free()
	_orb_events.clear()
	var source:=str(_pending_orbs[0])
	for choice in ["health","damage","stamina",""]:
		var event:=Event.new(); event.persist=false; event.one_shot=true
		event._callback=func():
			if choice!="": request_saved_orb.call_deferred(source,choice)
		add_child(event); _orb_events.append(event)
	Util.multiple_messages(["选择一份队伍已发现、你尚未领取的暗球强化。仍承担原版强化的个人代价；不会替队友选择。"],true,_orb_events,["提升生命","提升伤害","提升耐力","稍后再选"])

func request_saved_orb(source: String,choice: String) -> void:
	if Util.Player()==null or not Util.Player().alive() or is_busy() or saves().has_active_transactions() or source not in _pending_orbs: return
	serial+=1; local_pending="%s:%s:orb:%d" % [saves().player_id,epoch,serial]; local_deadline=Time.get_ticks_msec()+10000
	if host(): _saved_orb(1,local_pending,source,choice)
	else: _saved_orb_rpc.rpc_id(1,local_pending,source,choice)

@rpc("any_peer","call_remote","reliable")
func _saved_orb_rpc(id: String,source: String,choice: String) -> void:
	if host(): _saved_orb(multiplayer.get_remote_sender_id(),id,source,choice)

func _saved_orb(peer: int,id: String,source: String,choice: String) -> void:
	var life=session().get_node("PartyLife")
	var actor=life.player_for(peer)
	if recovery or world()==null or actor==null or (bool(actor._dead) if peer==1 else actor.is_dead()) or saves().saving() or saves().loading() or session().is_travel_busy(): _send(peer,"_rejected",[id,"目前不能选择强化，请稍后再试。"]); return
	if choice not in ["health","damage","stamina"] or not sources.has(source) or id.length()>200: return
	var row:Dictionary=sources[source]; var identity:=pid(peer)
	if row.kind!="orb" or identity not in row.members or row.claimed.has(identity): _send(peer,"_rejected",[id,"这份强化已经领取或不属于你。"]); return
	for job in pending.values():
		if job.packet.source==source and job.packet.pid==identity: _send(peer,"_rejected",[id,"强化正在处理中。"]); return
	var packet:={"id":id,"epoch":epoch,"source":source,"scene":world().scene_file_path,"path":"","pid":identity,"kind":"orb","choice":choice,"item":"","quantity":0}
	pending[id]={"peer":peer,"packet":packet,"deadline":Time.get_ticks_msec()+10000,"phase":"grant"}
	_send(peer,"_grant",[packet])

@rpc("authority","call_remote","reliable")
func _world_facts(orbs: int, token: String) -> void:
	if token==session().get_node("SharedItems")._token and orbs>=0 and orbs<=100: host_orbs=orbs

static func world_orbs(tree: SceneTree) -> int:
	var service=tree.root.get_node_or_null("MPSession/CampaignItems")
	if service!=null and service.online() and not service.host(): return maxi(0,service.host_orbs)
	var p=Util.Player()
	return int(p._orb_health_upgrades+p._orb_damage_upgrades+p._orb_stamina_upgrades) if p!=null else 0
