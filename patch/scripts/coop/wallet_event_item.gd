extends EventItem
const MPSession = preload("res://scripts/mp/session/mp_session.gd")
const Transaction = preload("res://scripts/coop/reward_transaction.gd")
var _wallet_host_only := false
var _coop_reward_receipts: Dictionary = {}
var _coop_corvid_reward_spawned := false # Compatibility with the first hotfix.
var _give_pending := false

func _is_corvid_reward() -> bool:
	var world = Util.World()
	return world != null and world.scene_file_path == "res://scenes/apartment/apartment1.scn" and world.get_node_or_null("NPCs/crow_male/InteractSit/EventProperties") == self and method == Method.SPAWN and item != null and item.unique_name == "small_tablet_corvid"
func _online() -> bool:
	var session=get_node_or_null("/root/MPSession")
	return session!=null and session.is_online()
func _transaction() -> Node: return Transaction.install(self)
func custom_ready():
	if _online() and method==Method.SPAWN: _transaction()
func activate():
	if _online() and _ledger_give():
		if _disabled:return
		if activate_counter>1:activate_counter-=1;return
		_confirmed_give();return
	if _online() and _is_corvid_reward():
		if _disabled:return
		if activate_counter>1:activate_counter-=1;return
		custom_activate();return
	super()
func force_activate():
	if _online() and _ledger_give():_confirmed_give();return
	if _online() and _is_corvid_reward():custom_activate();return
	super()

func _ledger_give() -> bool:
	return method==Method.GIVE and item!=null and (preload("res://scripts/coop/item_policy.gd").equipment(item.unique_name) or preload("res://scripts/coop/item_policy.gd").supplies(item.unique_name) or item.unique_name=="scarab")
func _confirmed_give() -> void:
	if _give_pending:return
	_give_pending=true
	get_node("/root/MPSession/CampaignItems").scripted_reward(self,item.unique_name,int(item.quantity),func():
		_give_pending=false
		if _callback.is_valid():_callback.call()
		if next_event!=null and next_event!=self:
			if next_event_delay>0:Util.timer(self,next_event_delay,func():next_event.activate())
			else:next_event.activate()
		if one_shot:_disabled=true
	)

func custom_activate():
	var session = get_node_or_null("/root/MPSession")
	if session == null or not session.is_online(): super(); return
	var claims = session.get_node("CampaignItems")
	if item != null and method == Method.GIVE and item.unique_name != "silver_coin":
		if claims.Policy.equipment(item.unique_name) or claims.Policy.supplies(item.unique_name) or item.unique_name == "scarab":
			claims.scripted_reward(self,item.unique_name,int(item.quantity))
			return
	if item != null and method == Method.SPAWN:
		if _is_corvid_reward():_transaction().request("spawn");return
		if multiplayer.is_server():
			var pickup = load(item.pickup_path).instantiate()
			pickup.item_data = item.duplicate(true)
			pickup.set_meta("coop_world_reward",true)
			Util.World().add_child(pickup)
			pickup.global_position = item_spawn_reference_point.global_position
		return
	if item != null and item.unique_name == "silver_coin" and method == Method.GIVE:
		var wallet := get_node_or_null("/root/MPSession/PurchaseCoordinator")
		if wallet != null: wallet.queue_event_coin(self)
		else: Util.simple_message("Co-op wallet is not ready. This reward has not been collected.")
		return
	if _wallet_host_only and MPSession.client_online() and (method == Method.SPAWN or (item != null and item.item_category == G.ItemCategory.KEY_ITEM_KEYCHAIN)): return
	super()

func _eye_count() -> int:
	var count:=0
	for data in Util.Player().inventory_data.item_datas.values():
		if data.unique_name=="corvid_eyeball":count+=int(data.quantity)
	return count
func coop_reward_quote(_peer: int,action: String,_data: Dictionary) -> Dictionary:
	if action!="spawn" or not _is_corvid_reward() or not is_instance_valid(item_spawn_reference_point):return {"ok":false}
	if _coop_reward_receipts.has("spawn") or _coop_corvid_reward_spawned:return {"ok":true,"already":true}
	var crow=Util.World().get_node("NPCs/crow_male")
	if crow._has_given_corvid_eyeball:return {"ok":false,"message":"这份旧档已完成交付；如曾漏发，请读取交付前的存档。"}
	return {"ok":true,"already":false}
func coop_reward_apply(_action: String,quote: Dictionary) -> bool:
	if quote.already:return true
	var p=Util.Player()
	var before:=_eye_count()
	if p==null or p._dead or before<1 or not p.in_focus():return false
	var crow=Util.World().get_node("NPCs/crow_male")
	if crow._has_given_corvid_eyeball:return false
	# Execute the authored sound/show_eye/eye-consumption chain once, while
	# the shared protocol blocks saving and travel until the world grant.
	if next_event!=null:next_event.activate()
	await get_tree().create_timer(.2,true).timeout
	var ok:bool=is_instance_valid(p) and p==Util.Player() and _eye_count()==before-1 and crow._has_given_corvid_eyeball
	if not ok:_transaction()._uncertain()
	return ok
func coop_reward_commit(_action: String,quote: Dictionary) -> Dictionary:
	if quote.already:return {"ok":true,"already":true}
	if not _coop_reward_receipts.has("spawn"):
		var pickup=load(item.pickup_path).instantiate()
		pickup.item_data=item.duplicate(true)
		pickup.set_meta("coop_world_reward",true)
		Util.World().add_child(pickup)
		pickup.global_position=item_spawn_reference_point.global_position
		_coop_reward_receipts["spawn"]=true
		_coop_corvid_reward_spawned=true
		Util.World().get_node("NPCs/crow_male")._has_given_corvid_eyeball=true
	return {"ok":true,"already":false}
func coop_reward_present(_action: String,result: Dictionary) -> void:
	if not result.get("ok",false):
		Util.simple_message(result.get("message","交付未完成，请稍后重试。"));return
	if not result.get("already",false):
		if _callback.is_valid():_callback.call()
		if one_shot:_disabled=true
func is_busy() -> bool:
	var transaction=get_node_or_null("CoopRewardTransaction")
	return transaction!=null and transaction.is_busy()
func save_vars(data):
	super(data)
	if _is_corvid_reward():
		data["_coop_reward_receipts"]=_coop_reward_receipts.duplicate(true)
		data["_coop_corvid_reward_spawned"]=_coop_corvid_reward_spawned
func load_vars(data):
	super(data)
	_coop_reward_receipts=data.get("_coop_reward_receipts",{}).duplicate(true)
	_coop_corvid_reward_spawned=bool(data.get("_coop_corvid_reward_spawned",false))
	if _coop_corvid_reward_spawned:_coop_reward_receipts["spawn"]=true
