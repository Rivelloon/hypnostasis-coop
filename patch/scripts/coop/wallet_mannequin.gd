extends "res://scripts/npc/mannequin.gd"
var _coop_gift_pending := false

func _trade() -> void:
	var wallet := get_node_or_null("/root/MPSession/PurchaseCoordinator")
	if wallet != null and wallet._session.is_online(): wallet.request_action(self, "trade")
	else: super(); return


func _buy_secret() -> void:
	var wallet := get_node_or_null("/root/MPSession/PurchaseCoordinator")
	if wallet != null and wallet._session.is_online(): wallet.request_action(self, "secret")
	else: super(); return


func _give_gift() -> void:
	var claims=get_node_or_null("/root/MPSession/CampaignItems")
	if claims==null or not claims.online(): super(); return
	if _gift_given or _coop_gift_pending: return
	_coop_gift_pending=true
	claims.scripted_reward(self,GIFT_ITEM,1,func():
		_gift_given=true
		_coop_gift_pending=false
		Util.timer(self,PICKUP_MESSAGE_DELAY,func(): Util.multiple_messages([L10n.tr_msg("mannequin_gift_7")]))
	)

func _interact_trade() -> void:
	var wallet=get_node_or_null("/root/MPSession/PurchaseCoordinator")
	if wallet==null or not wallet._session.is_online(): super(); return
	wallet.request_trade_dialogue(self)

func show_personal_trade(count: int) -> void:
	_trades_done=count
	super._interact_trade()
