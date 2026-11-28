extends Node
## Shared actor/host commit protocol. Persistent decisions live on the source;
## transient request IDs are valid only in this World/checkpoint generation.
const Ready = preload("res://scripts/coop/world_readiness.gd")
const TIMEOUT := 15000
var _local: Dictionary = {}
var _job: Dictionary = {}
var _completed: Dictionary = {}
var _applied: Dictionary = {}
var _shown: Dictionary = {}
var _serial := 0
var _retry_at := 0
var _failed := false
var _state_context := ""
var _state_retry := 0
var _state_revision := 0
var _seen_revision := -1

static func install(source: Node) -> Node:
	var service=source.get_node_or_null("CoopRewardTransaction")
	if service==null:
		service=load("res://scripts/coop/reward_transaction.gd").new()
		service.name="CoopRewardTransaction"
		source.add_child(service)
	return service

func _ready() -> void:
	process_mode=Node.PROCESS_MODE_ALWAYS
	add_to_group("CoopInventoryTransactions")
	multiplayer.peer_disconnected.connect(func(peer):
		if not _job.is_empty() and int(_job.peer)==peer: _uncertain())
	multiplayer.server_disconnected.connect(func():
		if not _local.is_empty(): _uncertain())

func session() -> Node: return get_node_or_null("/root/MPSession")
func online() -> bool: return session()!=null and session().is_online()
func context() -> String:
	if not online() or not Ready.ready(session(),Util.World()): return ""
	var shared=session().get_node("SharedItems")
	return shared.transaction_context()
func is_busy() -> bool: return _failed or not _local.is_empty() or not _job.is_empty()
func requires_checkpoint() -> bool: return _failed
func can_restore_checkpoint() -> bool: return _failed or not is_busy()
func _send(peer: int,method: String,args: Array) -> void:
	if peer==multiplayer.get_unique_id(): callv(method,args)
	else: callv("rpc_id",[peer,method]+args)
func _uncertain() -> void:
	if _failed:return
	_failed=true
	var s=session()
	if s!=null:s.get_node("CampaignItems")._uncertain()

func request(action: String,data: Dictionary = {}) -> bool:
	var ctx:=context()
	if ctx=="" or is_busy() or Ready.blocked_by_other(Util.World(),self):
		Util.simple_message("队伍正在处理交互或存读档，请稍后再试。")
		return false
	var p=Util.Player()
	if p==null or p._dead:return false
	_serial+=1
	var id:="%s:%d:%d" % [session().get_node("MPSaves").player_id,Time.get_ticks_usec(),_serial]
	_local={"id":id,"context":ctx,"action":action,"data":data.duplicate(true),"deadline":Time.get_ticks_msec()+TIMEOUT}
	_send_request()
	return true
func _send_request() -> void:
	_retry_at=Time.get_ticks_msec()+600
	if multiplayer.is_server():_receive(1,_local.id,_local.context,_local.action,_local.data)
	else:_request.rpc_id(1,_local.id,_local.context,_local.action,_local.data)

@rpc("any_peer","call_remote","reliable")
func _request(id: String,ctx: String,action: String,data: Dictionary) -> void:
	if multiplayer.is_server():_receive(multiplayer.get_remote_sender_id(),id,ctx,action,data)
func _receive(peer: int,id: String,ctx: String,action: String,data: Dictionary) -> void:
	if _failed or ctx=="" or ctx!=context() or id.length()>256 or action.length()>128 or JSON.stringify(data).length()>2048:return
	if peer!=1 and peer not in session().peers_in_scene():return
	if _completed.has(id):
		var old:Dictionary=_completed[id]
		if old.peer==peer:_send(peer,"_result",[id,ctx,old.result])
		return
	if not _job.is_empty():
		if _job.id==id and _job.peer==peer:
			if _job.get("phase","")=="commit":return
			if _job.has("result"):_send(peer,"_result",[id,ctx,_job.result])
			else:_send(peer,"_apply",[id,ctx,action,_job.quote])
		else:_send(peer,"_result",[id,ctx,{"ok":false,"message":"另一个队友正在处理这次交互，请稍后再试。"}])
		return
	if Ready.blocked_by_other(Util.World(),self):
		_send(peer,"_result",[id,ctx,{"ok":false,"message":"队伍正在处理其他交互，请稍后再试。"}]);return
	var actor=Util.Player() if peer==1 else session().get_remote_players().get(peer)
	if actor==null or (actor._dead if peer==1 else actor.is_dead()):
		_send(peer,"_result",[id,ctx,{"ok":false,"message":"当前状态无法进行交互。"}]);return
	var quote:Dictionary=get_parent().coop_reward_quote(peer,action,data)
	if not quote.get("ok",false):_send(peer,"_result",[id,ctx,quote]);return
	_job={"id":id,"peer":peer,"context":ctx,"action":action,"quote":quote.duplicate(true),"deadline":Time.get_ticks_msec()+TIMEOUT}
	_send(peer,"_apply",[id,ctx,action,quote])

@rpc("authority","call_remote","reliable")
func _apply(id: String,ctx: String,action: String,quote: Dictionary) -> void:
	if _failed or _local.get("id","")!=id or _local.get("context","")!=ctx or ctx!=context():return
	if _applied.get(id,0)==1:return # Async local operation is already running.
	if not _applied.has(id):
		_applied[id]=1
		var success:bool=await get_parent().coop_reward_apply(action,quote)
		if not is_inside_tree() or ctx!=context():return
		_applied[id]=2 if success else -1
	var ok:bool=_applied[id]==2
	if multiplayer.is_server():_accept_applied(1,id,ctx,ok)
	else:_applied_reply.rpc_id(1,id,ctx,ok)
@rpc("any_peer","call_remote","reliable")
func _applied_reply(id: String,ctx: String,ok: bool) -> void:
	if multiplayer.is_server():_accept_applied(multiplayer.get_remote_sender_id(),id,ctx,ok)
func _accept_applied(peer: int,id: String,ctx: String,ok: bool) -> void:
	if _failed or _job.get("id","")!=id or _job.get("peer",0)!=peer or ctx!=context() or _job.context!=ctx:return
	if _job.get("phase","")=="commit":return
	if not _job.has("result"):
		_job.phase="commit"
		var result:Dictionary={"ok":false,"message":"交互条件已变化，本次未完成。"}
		if ok:
			result=get_parent().coop_reward_commit(_job.action,_job.quote)
			if not result.get("ok",false):_uncertain();return
			if get_parent().has_method("coop_reward_state"):
				_state_revision+=1
				_state.rpc(ctx,_state_revision,get_parent().coop_reward_state())
		_job.result=result
		# Finish deferred pickup registration before releasing the save fence.
		await get_tree().process_frame
		if not is_inside_tree() or _job.get("id","")!=id or ctx!=context():return
		_job.phase="result"
		_job.retry_at=Time.get_ticks_msec()+600
	_send(peer,"_result",[id,ctx,_job.result])

@rpc("authority","call_remote","reliable")
func _result(id: String,ctx: String,result: Dictionary) -> void:
	if not _failed and _shown.get(id,"")==ctx and ctx==context():
		if multiplayer.is_server():_accept_finished(1,id,ctx)
		else:_finished.rpc_id(1,id,ctx)
		return
	if _failed or _local.get("id","")!=id or _local.get("context","")!=ctx or ctx!=context():return
	var show_result:bool=not _shown.has(id)
	var action:String=_local.action
	_shown[id]=ctx
	_local.clear()
	if multiplayer.is_server():_accept_finished(1,id,ctx)
	else:_finished.rpc_id(1,id,ctx)
	if show_result:get_parent().coop_reward_present(action,result)
@rpc("any_peer","call_remote","reliable")
func _finished(id: String,ctx: String) -> void:
	if multiplayer.is_server():_accept_finished(multiplayer.get_remote_sender_id(),id,ctx)
func _accept_finished(peer: int,id: String,ctx: String) -> void:
	if _job.get("id","")==id and _job.get("peer",0)==peer and _job.context==ctx and ctx==context() and _job.has("result"):
		_completed[id]={"peer":peer,"result":_job.result.duplicate(true)}
		_job.clear()

func _process(_delta: float) -> void:
	if _failed or not online():return
	var now:=Time.get_ticks_msec()
	if not multiplayer.is_server() and get_parent().has_method("coop_reward_state") and context()!="" and _state_context!=context() and now>=_state_retry:
		_state_retry=now+600
		_state_request.rpc_id(1,context())
	if not _local.is_empty():
		if now>int(_local.deadline):_uncertain();return
		if now>=_retry_at and context()==_local.context:_send_request()
	if not _job.is_empty() and now>int(_job.deadline):_uncertain()
	elif not _job.is_empty() and _job.get("phase","")=="result" and now>=int(_job.get("retry_at",0)):
		_job.retry_at=now+600
		_send(int(_job.peer),"_result",[_job.id,_job.context,_job.result])

@rpc("any_peer","call_remote","reliable")
func _state_request(ctx: String) -> void:
	if not multiplayer.is_server() or ctx=="" or ctx!=context() or not get_parent().has_method("coop_reward_state"):return
	var peer:=multiplayer.get_remote_sender_id()
	if peer in session().peers_in_scene():_state.rpc_id(peer,ctx,_state_revision,get_parent().coop_reward_state())
@rpc("authority","call_remote","reliable")
func _state(ctx: String,revision: int,data: Dictionary) -> void:
	if ctx=="" or ctx!=context() or (ctx==_state_context and revision<_seen_revision):return
	_seen_revision=revision
	_state_context=ctx
	get_parent().coop_reward_restore(data)

static func valid_receipts(value: Variant) -> bool:
	if not value is Dictionary or value.size()>256:return false
	for key in value:
		if not key is String or key.length()>256 or not value[key] is bool or value[key]!=true:return false
	return true
