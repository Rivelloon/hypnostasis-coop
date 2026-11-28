extends "res://scripts/puzzle_rabbit.gd"
const Transaction=preload("res://scripts/coop/reward_transaction.gd")
var _coop_reward_receipts: Dictionary={}
func _ready():
	super()
	Transaction.install(self)
func mp_syncs_itself() -> bool:return true
func emit(s: String) -> void:
	var tx=Transaction.install(self)
	if not tx.online():super(s);return
	if not s.is_valid_int() or int(s)<0 or int(s)>=checked_rabbits.size():return
	tx.request("check",{"index":int(s)})
func coop_reward_quote(_peer: int,action: String,data: Dictionary) -> Dictionary:
	if action!="check" or not data.get("index") is int or data.index<0 or data.index>=checked_rabbits.size():return {"ok":false}
	return {"ok":true,"index":int(data.index)}
func coop_reward_apply(_action: String,_quote: Dictionary) -> bool:return true
func coop_reward_commit(_action: String,quote: Dictionary) -> Dictionary:
	var index:=int(quote.index)
	if checked_rabbits[index]:return {"ok":true,"already":true,"remaining":num_rabbits}
	checked_rabbits[index]=true
	num_rabbits=maxi(0,num_rabbits-1)
	if num_rabbits==0 and not _coop_reward_receipts.has("tablet"):
		var pickup=tablet.instantiate()
		pickup.set_meta("coop_world_reward",true)
		Util.World().add_child(pickup)
		pickup.global_position=small_tablet_rabbit_spawn_ref.global_position
		_coop_reward_receipts["tablet"]=true
		Util.play_sound(sound_solved,rabbit_outside_normal.global_position,0.5,20)
	_visuals()
	return {"ok":true,"already":false,"remaining":num_rabbits}
func coop_reward_present(_action: String,result: Dictionary) -> void:
	if not result.get("ok",false):Util.simple_message(result.get("message","请稍后重试。"));return
	if result.already:Util.simple_message(L10n.tr_puzzle("puzzle_rabbit_found"));return
	var lines:Array[String]=[L10n.tr_puzzle("puzzle_rabbit_remaining") % int(result.remaining)]
	if int(result.remaining)==0:lines.append(L10n.tr_puzzle("puzzle_rabbit_dropped"))
	Util.multiple_messages(lines)
func _visuals() -> void:
	if is_instance_valid(rabbit_outside_normal):rabbit_outside_normal.visible=num_rabbits>0
	if is_instance_valid(rabbit_outside_solved):rabbit_outside_solved.visible=num_rabbits==0
func coop_reward_state() -> Dictionary:
	return {"checked":checked_rabbits.duplicate(),"remaining":num_rabbits,"receipts":_coop_reward_receipts.duplicate(true)}
func coop_reward_restore(data: Dictionary) -> void:
	checked_rabbits.assign(data.checked)
	num_rabbits=int(data.remaining)
	_coop_reward_receipts=data.receipts.duplicate(true)
	_visuals()
func save_vars(data):
	super(data)
	data["_coop_reward_receipts"]=_coop_reward_receipts.duplicate(true)
func load_vars(data):
	super(data)
	_coop_reward_receipts=data.get("_coop_reward_receipts",{}).duplicate(true)
	# Legacy completion is authoritative; never infer a missing tablet grant.
	if num_rabbits==0:_coop_reward_receipts["tablet"]=true
	_visuals()
