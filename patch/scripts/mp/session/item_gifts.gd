extends Node
## Host-registered item handoff. Unknown outcomes rewind the whole party.
const MPScripts = preload("res://scripts/mp/session/mp_scripts.gd")
const STOCK_INVENTORY_CONTROL = preload("res://scripts/vgui/inventory/inventory_control.gd")
const INVENTORY_CONTROL_MP = preload("res://scripts/mp/ui/inventory_control_mp.gd")
const SKIP_PROPS = ["name", "unique_name", "description", "slots", "grid_coord", "equip_slot", "rotated"]
const RETRY_INTERVAL := 0.75
const TIMEOUT_MS := 12000
const LOCAL_TIMEOUT_MS := 45000
static var _retained_recovery := false
var _pending: Dictionary = {}
var _owed: Array[InventoryItemData] = []
var _owed_slots: Dictionary = {}
var _tx: Dictionary = {}
var _received: Dictionary = {}
var _settled: Dictionary = {}
var _incoming: Dictionary = {}
var _finalizing: Dictionary = {}
var _completed: Dictionary = {}
var _ready_peers: Dictionary = {}
var _world: WeakRef
var _generation := ""
var _scene := ""
var _nonce := ""
var _recovery := false
var _accum := 0.0
var _hello_accum := 0.0
var _retry_accum := 0.0
var _local_call_depth := 0
var _corpse_permits: Dictionary = {}
var _corpse_rows: Array = []
var _corpse_target := 0
var _corpse_events: Array[Event] = []
var _corpse_opened := false
var _corpse_request_id := 0
var _corpse_message: RefCounted
# The original HUD has five choice labels. Leave space for cancel and both page controls.
const CORPSE_PAGE_SIZE := 2
const CorpseUI = preload("res://scripts/coop/ui_input_guard.gd")

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("CoopInventoryTransactions")
	_recovery = _retained_recovery
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.server_disconnected.connect(_host_lost)

func _exit_tree() -> void:
	if _recovery or not _tx.is_empty() or not _incoming.is_empty() or not _finalizing.is_empty() or not _owed.is_empty():_retained_recovery=true
	for g in _pending.values():
		if g.held:_retained_recovery=true

func _local_id() -> String:
	var saves = _session().get_node_or_null("MPSaves")
	return str(saves.player_id) if saves != null else ""

func _pid(peer: int) -> String:
	var saves = _session().get_node_or_null("MPSaves")
	return saves.player_id_for_peer(peer) if saves != null else ""

func _peers() -> Array:
	var peers: Array = _session().peers_in_scene().duplicate()
	peers.append(multiplayer.get_unique_id())
	return peers

func _hash(data: Dictionary) -> String:
	return JSON.stringify(data,"",true).sha256_text()

func _send(peer: int, method: String, args: Array) -> void:
	if peer == multiplayer.get_unique_id():
		_local_call_depth+=1
		callv(method,args)
		_local_call_depth-=1
	elif _session().is_online() and peer in multiplayer.get_peers(): rpc_id.callv([peer,method]+args)

func _sender() -> int:
	return multiplayer.get_unique_id() if _local_call_depth>0 else multiplayer.get_remote_sender_id()

func is_busy() -> bool:
	return _recovery or has_active_transactions()

func has_active_transactions() -> bool:
	return not _recovery and (not _pending.is_empty() or not _tx.is_empty() or not _incoming.is_empty() or not _finalizing.is_empty() or not _owed.is_empty())

func requires_checkpoint() -> bool: return _recovery
func can_restore_checkpoint() -> bool: return _recovery and not has_active_transactions()

func on_checkpoint_restored() -> void:
	_pending.clear();_owed.clear();_tx.clear();_received.clear();_settled.clear()
	_owed_slots.clear()
	_incoming.clear();_finalizing.clear();_completed.clear();_ready_peers.clear()
	_recovery=false;_retained_recovery=false
	_world=null;_generation="";_scene="";_nonce=""
	_corpse_permits.clear()
	_close_corpse_search()

func reset_campaign() -> void:
	on_checkpoint_restored()

func _world_ready() -> bool:
	var w=Util.World()
	if not _session().is_online() or w==null or not w.is_node_ready():return false
	var saves=_session().get_node_or_null("MPSaves")
	var barrier=_session().get_node_or_null("SceneBarrier")
	return saves!=null and not saves.loading() and not saves.saving() and not saves.requires_checkpoint() and (barrier==null or not barrier.is_waiting()) and _session()._my_scene==w.scene_file_path

func _bind_world() -> void:
	if _recovery:return
	var w=Util.World()
	if _world!=null and _world.get_ref()==w:return
	if has_active_transactions(): _fail("world_changed");return
	_world=weakref(w);_scene=w.scene_file_path
	_nonce="%s-%d-%08x" % [_local_id(),Time.get_ticks_usec(),randi()]
	_ready_peers.clear();_received.clear();_settled.clear();_completed.clear()
	if multiplayer.is_server():
		_generation="%s|%d|%08x" % [_scene,Time.get_ticks_usec(),randi()]
		_ready_peers[1]={"pid":_local_id(),"nonce":_nonce}
	else:_generation=""

func _blocked() -> bool:
	if not _world_ready() or _recovery or get_tree().paused or _generation.is_empty():return true
	for group in ["CoopInventoryTransactions","CoopNarrativeSequences"]:
		for other in get_tree().get_nodes_in_group(group):
			if other!=self and other.has_method("is_busy") and other.is_busy():return true
	for name in ["TravelCoordinator","TransitionGate","RescueCoordinator"]:
		var other=_session().get_node_or_null(name)
		if other!=null and other.has_method("is_busy") and other.is_busy():return true
	return false

func give(item_data: InventoryItemData, inventory_data: InventoryData, uuid: int, to: int, corpse_ticket: String = "") -> void:
	var p=Util.Player()
	if not (can_give(item_data) if corpse_ticket.is_empty() else can_search(item_data)) or not Util.is_valid(p) or inventory_data!=p.inventory_data:return
	if _blocked() or not _pending.is_empty() or not _incoming.is_empty() or not _finalizing.is_empty() or not _owed.is_empty():
		Util.simple_message("Please finish the current co-op action before giving an item.");return
	if to not in _session().peers_in_scene():return
	var data: Dictionary=pack(item_data)
	var ticket="%s#%d#%08x" % [_local_id(),Time.get_ticks_usec(),randi()]
	var token=_generation+"/"+ticket
	_pending[token]={"to":to,"item":item_data,"uuid":uuid,"name":player_name(to),"data":data,"hash":_hash(data),"ticket":ticket,"generation":_generation,"phase":"request","held":false,"at":Time.get_ticks_msec()}
	_pending[token].corpse_ticket=corpse_ticket
	_pending[token].equip_slot=int(item_data.equip_slot)
	_propose(token)

func _propose(token: String) -> void:
	if not _pending.has(token):return
	var g: Dictionary=_pending[token]
	_send(1,"_request",[g.ticket,g.generation,g.to,g.data,g.get("corpse_ticket","")])

@rpc("any_peer","call_remote","reliable")
func _request(ticket: String, generation: String, to: int, data: Dictionary, corpse_ticket: String = "") -> void:
	if not multiplayer.is_server():return
	var from: int=_sender()
	if from==0:from=1
	if generation!=_generation or _recovery or from not in _peers():return
	var pid: String=_pid(from)
	if pid.is_empty() or not ticket.begins_with(pid+"#") or ticket.length()>220 or JSON.stringify(data).length()>65536:return
	var token=generation+"/"+ticket
	var fingerprint=_hash(data)
	if _completed.has(token):
		if _completed[token].hash==fingerprint and _completed[token].sender==from:
			_send(from,"_unregistered_reject" if _completed[token].get("rejected",false) else "_finalize",[token,generation,fingerprint])
		return
	if _tx.has(token):
		if _tx[token].sender!=from or _tx[token].hash!=fingerprint:return
		_retry(token);return
	var allowed:bool=can_give(unpack(data)) if corpse_ticket.is_empty() else can_search(unpack(data))
	var valid: bool=to!=from and to in _peers() and _ready_peers.has(from) and _ready_peers.has(to) and not _blocked() and allowed
	if not corpse_ticket.is_empty():
		var permit:Dictionary=_corpse_permits.get(corpse_ticket,{})
		valid=valid and permit.get("owner",0)==from and permit.get("actor",0)==to and permit.get("hash","")==fingerprint and int(permit.get("until",0))>=Time.get_ticks_msec() and _corpse_pair(to,from)
	if not valid:
		_completed[token]={"hash":fingerprint,"sender":from,"rejected":true}
		_send(from,"_unregistered_reject",[token,generation,fingerprint]);return
	_tx[token]={"sender":from,"receiver":to,"sender_pid":pid,"receiver_pid":_pid(to),"hash":fingerprint,"data":data,"generation":generation,"phase":"reserve","deadline":Time.get_ticks_msec()+TIMEOUT_MS,"participants":[from,to],"waiting":[]}
	_tx[token].corpse=not corpse_ticket.is_empty()
	_corpse_permits.erase(corpse_ticket)
	_retry(token)

@rpc("authority","call_remote","reliable")
func _unregistered_reject(token: String,generation: String,fingerprint: String) -> void:
	if generation!=_generation or not _pending.has(token):return
	var g: Dictionary=_pending[token]
	if g.hash!=fingerprint or g.held:return
	_pending.erase(token)
	Util.simple_message("That player cannot receive an item right now.")

func _cancel_unheld(token: String) -> void:
	if not _pending.has(token) or _pending[token].held:return
	var g: Dictionary=_pending[token]
	_send(1,"_cancel_unreserved",[token,g.generation,g.hash])
	_pending.erase(token)

@rpc("any_peer","call_remote","reliable")
func _cancel_unreserved(token: String,generation: String,fingerprint: String) -> void:
	if not multiplayer.is_server() or generation!=_generation:return
	var peer: int=_sender()
	if peer==0:peer=1
	if peer not in _peers() or not token.begins_with(generation+"/"+_pid(peer)+"#"):return
	if _tx.has(token):
		if _tx[token].sender!=peer or _tx[token].hash!=fingerprint:return
		if _tx[token].phase!="reserve":_fail("reservation_cancel_conflict");return
		_tx.erase(token)
	_completed[token]={"hash":fingerprint,"sender":peer,"rejected":true}

@rpc("authority","call_remote","reliable")
func _reserve(token: String,generation: String,fingerprint: String) -> void:
	if generation!=_generation or _recovery:return
	var ok:=false
	if _pending.has(token):
		var g: Dictionary=_pending[token]
		if g.hash!=fingerprint:return
		if g.held:ok=true
		elif g.phase=="request":
			var p=Util.Player()
			var owner_available:bool=p!=null and (p.alive() if str(g.get("corpse_ticket","")).is_empty() else _corpse_pair(int(g.to),multiplayer.get_unique_id()))
			if owner_available and not get_tree().paused and p.inventory_data.item_datas.get(g.uuid)==g.item and _hash(pack(g.item))==fingerprint and p.inventory_control.grabbed_item_data==null:
				_take_off(g.item,p)
				p.inventory_data.clear_item_data(g.item,g.uuid)
				g.held=true;g.phase="reserved";g.at=Time.get_ticks_msec();ok=true
	_send(1,"_reserved",[token,generation,fingerprint,ok])

@rpc("any_peer","call_remote","reliable")
func _reserved(token: String,generation: String,fingerprint: String,ok: bool) -> void:
	if not _valid_actor(token,generation,fingerprint,"sender"):return
	var tx: Dictionary=_tx[token]
	if tx.phase!="reserve":return
	if ok and tx.get("corpse",false) and not _corpse_pair(int(tx.receiver),int(tx.sender)):
		tx.phase="settle";tx.result="busy";tx.participants=[tx.sender]
	elif ok:tx.phase="deliver"
	else:tx.phase="settle";tx.result="changed";tx.participants=[tx.sender]
	tx.deadline=Time.get_ticks_msec()+TIMEOUT_MS
	_retry(token)

func _valid_actor(token: String,generation: String,fingerprint: String,role: String) -> bool:
	if not multiplayer.is_server() or _recovery or generation!=_generation or not _tx.has(token):return false
	var peer: int=_sender()
	if peer==0:peer=1
	var tx: Dictionary=_tx[token]
	return tx.hash==fingerprint and tx[role]==peer and tx[role+"_pid"]==_pid(peer)

@rpc("authority","call_remote","reliable")
func _deliver(token: String,generation: String,fingerprint: String,from: int,from_pid: String,to_pid: String,data: Dictionary,corpse: bool=false) -> void:
	if generation!=_generation or to_pid!=_local_id() or _hash(data)!=fingerprint or _recovery:return
	if _received.has(token):
		var receipt: Dictionary=_received[token]
		if receipt.hash==fingerprint and receipt.from_pid==from_pid:_emit_received_result(token,generation,fingerprint,receipt.result)
		return
	var result: String="busy"
	if _pending.is_empty() and _incoming.is_empty() and _finalizing.is_empty() and _owed.is_empty() and not _blocked():
		result=_receive(unpack(data),from,corpse)
	_received[token]={"hash":fingerprint,"result":result,"from_pid":from_pid,"from_peer":from,"at":Time.get_ticks_msec()}
	_incoming[token]=true
	_emit_received_result(token,generation,fingerprint,result)

func _emit_received_result(token: String,generation: String,fingerprint: String,result: String) -> void:
	_send(1,"_delivery_result",[token,generation,fingerprint,result])

@rpc("any_peer","call_remote","reliable")
func _delivery_result(token: String,generation: String,fingerprint: String,result: String) -> void:
	if not _valid_actor(token,generation,fingerprint,"receiver"):return
	var tx: Dictionary=_tx[token]
	if tx.phase!="deliver":return
	if result not in ["","busy","full","unknown"]:return
	tx.result=result;tx.phase="settle";tx.deadline=Time.get_ticks_msec()+TIMEOUT_MS
	_retry(token)

@rpc("authority","call_remote","reliable")
func _settle(token: String,generation: String,fingerprint: String,result: String) -> void:
	if generation!=_generation or _recovery:return
	if _settled.has(token):
		if _settled[token].hash==fingerprint and _settled[token].result==result:
			_send(1,"_refund_waiting" if _settled[token].get("refund_pending",false) else "_settled_ack",[token,generation,fingerprint])
		return
	if not _pending.has(token) or _pending[token].hash!=fingerprint:return
	var g: Dictionary=_pending[token]
	if result=="" and not g.held:return
	if result!="" and g.held:_give_back(g.item,"%s could not take the item." % g.name,int(g.get("equip_slot",0)))
	if result=="":Util.simple_message("You gave %s to %s." % [_colored_name(g.item),g.name])
	_pending.erase(token)
	var refund_pending: bool=g.item in _owed
	_settled[token]={"hash":fingerprint,"result":result,"at":Time.get_ticks_msec(),"refund_pending":refund_pending,"refund_item":g.item if refund_pending else null}
	_finalizing[token]=true
	_send(1,"_refund_waiting" if refund_pending else "_settled_ack",[token,generation,fingerprint])

@rpc("any_peer","call_remote","reliable")
func _refund_waiting(token: String,generation: String,fingerprint: String) -> void:
	if not _valid_actor(token,generation,fingerprint,"sender"):return
	var tx: Dictionary=_tx[token]
	if tx.phase=="settle" and tx.result!="":
		tx.phase="refund";tx.deadline=Time.get_ticks_msec()+60000

@rpc("any_peer","call_remote","reliable")
func _settled_ack(token: String,generation: String,fingerprint: String) -> void:
	if not _valid_actor(token,generation,fingerprint,"sender"):return
	var tx: Dictionary=_tx[token]
	if tx.phase not in ["settle","refund"]:return
	tx.phase="finalize";tx.waiting=tx.participants.duplicate();tx.deadline=Time.get_ticks_msec()+TIMEOUT_MS
	_retry(token)

@rpc("authority","call_remote","reliable")
func _finalize(token: String,generation: String,fingerprint: String) -> void:
	if generation!=_generation or _recovery:return
	var known: bool=(_received.has(token) and _received[token].hash==fingerprint) or (_settled.has(token) and _settled[token].hash==fingerprint)
	if not known:return
	_incoming.erase(token);_finalizing.erase(token)
	_send(1,"_finalize_ack",[token,generation,fingerprint])

@rpc("any_peer","call_remote","reliable")
func _finalize_ack(token: String,generation: String,fingerprint: String) -> void:
	if not (_valid_actor(token,generation,fingerprint,"sender") or _valid_actor(token,generation,fingerprint,"receiver")):return
	var tx: Dictionary=_tx[token]
	if tx.phase!="finalize":return
	var peer: int=_sender()
	if peer==0:peer=1
	tx.waiting.erase(peer)
	if tx.waiting.is_empty():
		_completed[token]={"hash":fingerprint,"sender":tx.sender,"receiver":tx.receiver}
		_tx.erase(token)
		print("COOP_GIFT_COMPLETE: ",token)

func _retry(token: String) -> void:
	if not _tx.has(token) or _recovery:return
	var tx: Dictionary=_tx[token]
	match tx.phase:
		"reserve":_send(tx.sender,"_reserve",[token,tx.generation,tx.hash])
		"deliver":_send(tx.receiver,"_deliver",[token,tx.generation,tx.hash,tx.sender,tx.sender_pid,tx.receiver_pid,tx.data,tx.get("corpse",false)])
		"settle","refund":_send(tx.sender,"_settle",[token,tx.generation,tx.hash,tx.result])
		"finalize":
			for peer in tx.waiting.duplicate():_send(peer,"_finalize",[token,tx.generation,tx.hash])

@rpc("any_peer","call_remote","reliable")
func _hello(scene: String,nonce: String) -> void:
	if not multiplayer.is_server() or not _world_ready() or scene!=_scene:return
	var peer: int=multiplayer.get_remote_sender_id()
	if peer not in _peers() or nonce.length()>220:return
	_ready_peers[peer]={"pid":_pid(peer),"nonce":nonce}
	_send(peer,"_hello_reply",[scene,nonce,_generation,_recovery])

@rpc("authority","call_remote","reliable")
func _hello_reply(scene: String,nonce: String,generation: String,recovery: bool) -> void:
	if scene!=_scene or nonce!=_nonce:return
	if not _generation.is_empty() and generation!=_generation and has_active_transactions():_fail("epoch_changed");return
	_generation=generation
	if recovery:_fail("host_recovery",false)

func _fail(reason: String,notify: bool=true) -> void:
	_recovery=true;_retained_recovery=true
	print("COOP_GIFT_RECOVERY: ",reason)
	if not _session().is_online():return
	if multiplayer.is_server():
		_recovery_notice.rpc(_generation)
	elif notify and not _generation.is_empty():_report_recovery()

func _report_recovery() -> void:
	for token in _pending:
		if _pending[token].held:_request_recovery.rpc_id(1,_generation,_local_id(),token,_pending[token].hash)
	for token in _incoming:_request_recovery.rpc_id(1,_generation,_local_id(),token,_received[token].hash)
	for token in _finalizing:_request_recovery.rpc_id(1,_generation,_local_id(),token,_settled[token].hash)

@rpc("any_peer","call_remote","reliable")
func _request_recovery(generation: String,actor: String,token: String,fingerprint: String) -> void:
	if not multiplayer.is_server() or generation!=_generation or not _tx.has(token):return
	var peer: int=multiplayer.get_remote_sender_id()
	var tx: Dictionary=_tx[token]
	if tx.hash!=fingerprint or peer not in tx.participants:return
	if peer in _peers() and _pid(peer)==actor and actor in [tx.sender_pid,tx.receiver_pid]:_fail("participant_uncertain")

@rpc("authority","call_remote","reliable")
func _recovery_notice(generation: String) -> void:
	if generation==_generation:_fail("host_recovery",false)

func _on_peer_disconnected(peer: int) -> void:
	_ready_peers.erase(peer)
	for tx in _tx.values():
		if peer in tx.participants:_fail("registered_participant_disconnected");return
	for token in _pending.keys():
		var g: Dictionary=_pending[token]
		if g.to==peer:
			if not g.held:_cancel_unheld(token)
			else:_fail("receiver_disconnected");return
	for token in _incoming:
		if _received[token].from_peer==peer:_fail("sender_disconnected");return

func _host_lost() -> void:
	_close_corpse_search()
	if has_active_transactions() or _recovery:_fail("host_disconnected",false)

func _process(delta: float) -> void:
	_swap_ready_inventory_control()
	if not _session().is_online():return
	if _corpse_target != 0 and (not _world_ready() or not _corpse_pair(multiplayer.get_unique_id(),_corpse_target)):
		_close_corpse_search()
	if multiplayer.is_server():
		for ticket in _corpse_permits.keys():
			if int(_corpse_permits[ticket].until)<Time.get_ticks_msec(): _corpse_permits.erase(ticket)
	if _world_ready():_bind_world()
	_hello_accum+=delta;_retry_accum+=delta;_accum+=delta
	if _hello_accum>=1.0:
		_hello_accum=0.0
		if not multiplayer.is_server() and not _nonce.is_empty() and _world_ready():_hello.rpc_id(1,_scene,_nonce)
	if _retry_accum>=RETRY_INTERVAL:
		_retry_accum=0.0
		if _recovery:
			if multiplayer.is_server():_recovery_notice.rpc(_generation)
			elif not _generation.is_empty():_report_recovery()
			return
		var now: int=Time.get_ticks_msec()
		for token in _tx.keys():
			if now>int(_tx[token].deadline):_fail("host_confirmation_timeout");return
			_retry(token)
		for token in _pending.keys():
			if now-int(_pending[token].at)>LOCAL_TIMEOUT_MS:
				if not _pending[token].held:_cancel_unheld(token);continue
				_fail("sender_confirmation_timeout");return
			if _pending[token].phase=="request":_propose(token)
		for token in _incoming:
			if now-int(_received[token].at)>LOCAL_TIMEOUT_MS:_fail("receiver_confirmation_timeout");return
		for token in _finalizing:
			if now-int(_settled[token].at)>(65000 if _settled[token].get("refund_pending",false) else LOCAL_TIMEOUT_MS):_fail("finalization_timeout");return
	if _recovery or _owed.is_empty() or _accum<2.0:return
	_accum=0.0
	var p=Util.Player()
	if p==null or not p.is_inside_tree() or get_tree().paused:return
	for item in _owed.duplicate():
		if _put_in_bag(p, item):
			_owed.erase(item);_restore_equipped(item,int(_owed_slots.get(item.get_instance_id(),0)),p);_owed_slots.erase(item.get_instance_id());Util.simple_message("Got %s back." % _colored_name(item))
	for token in _settled:
		var receipt: Dictionary=_settled[token]
		if receipt.get("refund_pending",false) and receipt.refund_item not in _owed:
			receipt.refund_pending=false;receipt.refund_item=null;receipt.at=Time.get_ticks_msec()
			_send(1,"_settled_ack",[token,_generation,receipt.hash])


func _session() -> Node:
	return get_parent()

## A corpse search only transfers existing carried objects. The dead player's
## own inventory remains the source of truth; revival never restores a copy.
func _corpse_pair(actor: int,owner: int) -> bool:
	if actor==owner or actor not in _peers() or owner not in _peers(): return false
	var life=_session().get_node("PartyLife")
	var a=life.player_for(actor); var b=life.player_for(owner)
	if a==null or b==null or not life.is_dead(owner): return false
	var actor_dead:bool=bool(a._dead) if actor==multiplayer.get_unique_id() else a.is_dead()
	var owner_dead:bool=bool(b._dead) if owner==multiplayer.get_unique_id() else b.is_dead()
	return not actor_dead and owner_dead and a.global_position.distance_to(b.global_position)<=2.4

func search_corpse(owner: int) -> void:
	if _corpse_opened or _blocked() or not _corpse_pair(multiplayer.get_unique_id(),owner): return
	_corpse_target = owner
	_corpse_request_id += 1
	_send(1,"_corpse_open",[owner,_generation,_corpse_request_id])

func _input(event: InputEvent) -> void:
	if not (event.is_action_pressed("esc") or event.is_action_pressed("ui_cancel")): return
	consume_corpse_cancel()

func consume_corpse_cancel() -> bool:
	if _corpse_target == 0 or CorpseUI.text_entry_active(get_tree()): return false
	var player = Util.Player()
	if is_instance_valid(player): player.consume_esc_press()
	get_viewport().set_input_as_handled()
	_close_corpse_search()
	return true

func _close_corpse_search() -> void:
	if _corpse_target == 0: return
	_corpse_target = 0
	_corpse_opened = false
	_corpse_rows = []
	var p = Util.Player()
	if _corpse_message != null and is_instance_valid(p) and is_instance_valid(p.hud):
		var hud = p.hud
		if hud.current_message == _corpse_message and not hud.messages.is_empty():
			hud.end_multiple_messages()
		elif _corpse_message in hud.message_queue:
			hud.message_queue.erase(_corpse_message)
			if hud.messages.is_empty() and hud.message_queue.all(func(m): return not m.use_choice and m.message_type != PlayerHUD.DisplayMessageType.MULTIPLE):
				p.set_reading_messages(false)
	_corpse_message = null
	_release_corpse_events()

func _release_corpse_events() -> void:
	for event in _corpse_events:
		if is_instance_valid(event): event.queue_free()
	_corpse_events = []

@rpc("any_peer","call_remote","reliable")
func _corpse_open(owner: int,generation: String,request_id: int) -> void:
	if not multiplayer.is_server() or generation!=_generation or _blocked(): return
	var actor:=_sender()
	if _corpse_pair(actor,owner): _send(owner,"_corpse_inventory",[actor,generation,request_id])

@rpc("authority","call_remote","reliable")
func _corpse_inventory(actor: int,generation: String,request_id: int) -> void:
	if generation!=_generation or _blocked() or not _corpse_pair(actor,multiplayer.get_unique_id()): return
	var rows:Array=[]
	var p=Util.Player()
	for uuid in p.inventory_data.item_datas:
		var item=p.inventory_data.item_datas[uuid]
		if can_search(item): rows.append({"uuid":str(uuid),"hash":_hash(pack(item)),"item":item.unique_name,"count":int(item.quantity)})
	_send(1,"_corpse_inventory_reply",[actor,generation,request_id,rows])

@rpc("any_peer","call_remote","reliable")
func _corpse_inventory_reply(actor: int,generation: String,request_id: int,rows: Array) -> void:
	if not multiplayer.is_server() or generation!=_generation or rows.size()>500 or _blocked(): return
	var owner:=_sender()
	if _corpse_pair(actor,owner): _send(actor,"_corpse_show",[owner,generation,request_id,rows,0])

@rpc("authority","call_remote","reliable")
func _corpse_show(owner: int,generation: String,request_id: int,rows: Array,page: int) -> void:
	if owner != _corpse_target or request_id != _corpse_request_id: return
	if generation!=_generation or _blocked() or not _corpse_pair(multiplayer.get_unique_id(),owner): return
	var p=Util.Player()
	if p.is_reading_messages() and not _corpse_opened:
		_close_corpse_search()
		return
	_corpse_rows=rows; _corpse_target=owner; _corpse_opened=true
	_release_corpse_events()
	var labels:Array[String]=[CorpseUI.text("取消", "Cancel")]
	_corpse_events.append(_corpse_event(_close_corpse_search))
	for i in range(page*CORPSE_PAGE_SIZE,mini(rows.size(),(page+1)*CORPSE_PAGE_SIZE)):
		var row:Dictionary=rows[i]
		if not Items.item_table.has(row.get("item","")): continue
		labels.append("%s ×%d" % [Items.item_table[row.item].get_display_name(),int(row.count)])
		_corpse_events.append(_corpse_event(func(): corpse_take(owner,str(row.uuid),str(row.hash))))
	if page>0:
		labels.append(CorpseUI.text("上一页", "Previous"))
		_corpse_events.append(_corpse_event(func(): _corpse_show.call_deferred(owner,generation,request_id,rows,page-1)))
	if (page+1)*CORPSE_PAGE_SIZE<rows.size():
		labels.append(CorpseUI.text("下一页", "Next"))
		_corpse_events.append(_corpse_event(func(): _corpse_show.call_deferred(owner,generation,request_id,rows,page+1)))
	Util.multiple_messages([CorpseUI.text("搜取 %s 的背包。选择物品取走整叠，或按 Esc 离开。", "Search %s's bag. Choose an item to take the stack, or press Esc to leave.") % player_name(owner)],true,_corpse_events,labels)
	_corpse_message = p.hud.message_queue.back()

func _corpse_event(action: Callable) -> Event:
	var event:=Event.new(); event.persist=false; event.one_shot=true; event._callback=action
	add_child(event); return event

func corpse_take(owner: int,uuid: String,fingerprint: String) -> void:
	_close_corpse_search()
	if _blocked() or not _corpse_pair(multiplayer.get_unique_id(),owner): return
	_send(1,"_corpse_take",[owner,uuid,fingerprint,_generation])

@rpc("any_peer","call_remote","reliable")
func _corpse_take(owner: int,uuid: String,fingerprint: String,generation: String) -> void:
	if not multiplayer.is_server() or generation!=_generation or _blocked() or uuid.length()>30 or fingerprint.length()!=64: return
	var actor:=_sender()
	if not _corpse_pair(actor,owner): return
	var ticket:="%s:corpse:%d:%d" % [_generation,Time.get_ticks_usec(),randi()]
	_corpse_permits[ticket]={"actor":actor,"owner":owner,"hash":fingerprint,"until":Time.get_ticks_msec()+TIMEOUT_MS}
	_send(owner,"_corpse_send",[actor,uuid,fingerprint,generation,ticket])

@rpc("authority","call_remote","reliable")
func _corpse_send(actor: int,uuid: String,fingerprint: String,generation: String,ticket: String) -> void:
	if generation!=_generation or _blocked() or not _corpse_pair(actor,multiplayer.get_unique_id()): return
	var p=Util.Player()
	var item:InventoryItemData=p.inventory_data.item_datas.get(uuid.to_int())
	if item==null or not can_search(item) or _hash(pack(item))!=fingerprint: return
	give(item,p.inventory_data,uuid.to_int(),actor,ticket)

func _saving() -> bool:
	var saves: = _session().get_node_or_null("MPSaves")
	return saves != null and saves.saving()

func _part_pending() -> bool:
	var saves: = _session().get_node_or_null("MPSaves")
	return saves != null and saves.part_pending()

static func can_give(item: InventoryItemData) -> bool:
	if item == null or item.unique_name == "" or item.item_category == G.ItemCategory.KEY_ITEM_KEYCHAIN:
		return false
	return item.item_category == G.ItemCategory.KEY_ITEM or item.is_droppable() or preload("res://scripts/coop/item_policy.gd").equipment(item.unique_name)

static func can_search(item: InventoryItemData) -> bool:
	return can_give(item)

func teammates() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not _session().is_online():
		return out
	for id in _session().peers_in_scene():
		out.append({"id": id, "name": player_name(id)})
	return out

func player_name(id: int) -> String:
	return _session().get_node("Scoreboard").display_name(id)

func _take_off(item_data: InventoryItemData, p: Player) -> void :
	if item_data is InventoryItemDataWeapon and item_data.equip_slot>0:
		var slot:int=item_data.equip_slot
		if slot<=p.weapon_slots_item_data.size() and p.weapon_slots_item_data[slot-1]==item_data:
			p.unequip(slot,"InventoryItemDataWeapon")
			# The original unequip returns early when no weapon is active (dead
			# player or a holstered loadout). Clear that same object's slot too.
			p.weapon_slots_item_data[slot-1]=null; p.weapon_slots[slot-1]=null
			p.inventory.update_weapon_gui(slot,null)
		item_data.equip_slot=0
		return
	if not item_data is InventoryItemDataEquipment or item_data.equip_slot <= 0:
		return
	if item_data.equip_slot <= p.equipment_slots_item_data.size() and p.equipment_slots_item_data[item_data.equip_slot - 1] == item_data:
		p.unequip(item_data.equip_slot, "InventoryItemDataEquipment")
	item_data.equip_slot = 0

func _receive(item: InventoryItemData, from: int,corpse: bool=false) -> String:
	if item == null or not (can_search(item) if corpse else can_give(item)):
		return "unknown"
	var p: = Util.Player()
	if p == null or not p.is_inside_tree() or p._dead or get_tree().paused:
		return "busy"


	if p.inventory_control.grabbed_item_data or _part_pending():
		return "busy"
	if not _put_in_bag(p, item):
		Util.simple_message("%s tried to give you %s, but your bag is full." % [player_name(from), _colored_name(item)])
		return "full"
	if p.weapon == p.weapon_throwable and Util.is_valid(p.weapon):
		p.weapon.reset(false)
	Util.simple_message("%s gave you %s." % [player_name(from), _colored_name(item)])
	return ""

func _put_in_bag(p: Player, item: InventoryItemData) -> bool:
	if not p.inventory_data.can_pick_up_item_data(item):
		return false
	# Each weapon model has one runtime node. Auto-equipping a second copy in
	# another slot would bind the existing model to the newly received magazine.
	var can_equip := item.can_equip
	if item is InventoryItemDataWeapon and can_equip:
		for equipped in p.weapon_slots_item_data:
			if equipped != null and equipped.unique_name == item.unique_name:
				item.can_equip = false
				break
	var accepted := p.inventory_data.pick_up_item_data(item)
	item.can_equip = can_equip
	return accepted

func _restore_equipped(item: InventoryItemData,slot: int,p: Player) -> void:
	if slot<=0: return
	if item is InventoryItemDataWeapon and slot<=p.weapon_slots_item_data.size() and p.weapon_slots_item_data[slot-1]==null:
		p.equip_weapon(slot,item,false)
	elif item is InventoryItemDataEquipment and slot<=p.equipment_slots_item_data.size() and p.equipment_slots_item_data[slot-1]==null:
		item.equip(slot)

func _give_back(item: InventoryItemData, why: String,slot: int=0) -> void :
	var p: = Util.Player()
	if Util.is_valid(p) and p.is_inside_tree() and _put_in_bag(p, item):
		_restore_equipped(item,slot,p)
		Util.simple_message(why)
		return

	_owed.append(item)
	_owed_slots[item.get_instance_id()]=slot
	Util.simple_message("%s Make room in your bag to get %s back." % [why, _colored_name(item)])

func _swap_ready_inventory_control() -> void :
	var p: = Util.Player()
	if p == null or not p.is_node_ready() or not is_instance_valid(p.inventory_control):
		return
	var ctl: Control = p.inventory_control
	if ctl.get_script() == STOCK_INVENTORY_CONTROL:
		print("ItemGifts: swapping the already-ready inventory control for the MP one")
		MPScripts.swap_script(ctl, INVENTORY_CONTROL_MP)

func _colored_name(item: InventoryItemData) -> String:
	return "[color=%s]%s[/color]" % [G.COLOR_ITEM_OTHER, item.get_display_name()]

static func pack(item: InventoryItemData) -> Dictionary:
	var props: = {}
	for prop in item.get_property_list():
		if not (prop.usage & PROPERTY_USAGE_SCRIPT_VARIABLE) or prop.name in SKIP_PROPS:
			continue
		var v: Variant = item.get(prop.name)
		if typeof(v) in [TYPE_NIL, TYPE_OBJECT, TYPE_CALLABLE, TYPE_SIGNAL, TYPE_RID]:
			continue
		props[prop.name] = v
	return {"unique_name": item.unique_name, "props": props}

static func unpack(data: Dictionary) -> InventoryItemData:
	var base: InventoryItemData = Items.item_table.get(data.get("unique_name", ""))
	if base == null:
		return null
	var item: InventoryItemData = base.duplicate()
	var props: Dictionary = data.get("props", {})
	for k in props:
		if not k in item or k in SKIP_PROPS:
			continue
		var cur: Variant = item.get(k)
		var v: Variant = props[k]
		if cur is Array and v is Array:
			var arr: Array = (cur as Array).duplicate()
			arr.assign(v)
			item.set(k, arr)
		elif typeof(cur) == typeof(v) or typeof(cur) == TYPE_NIL:
			item.set(k, v)
	return item
