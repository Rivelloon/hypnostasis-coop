extends "res://scripts/props/prop_sacrificial_altar.gd"
## Preserve the authored personal ten-damage / one-second blood extraction.
## Keep the party checkpoint outside the interval between cost and result.
const Transaction=preload("res://scripts/coop/reward_transaction.gd")
func _ready():
	super()
	Transaction.install(self)
func emit(s: String) -> void:
	var tx=Transaction.install(self)
	if not tx.online() or s!="sacrifice":super(s);return
	if Util.Player().has_item("alchemy_ingredient_blood"):
		Util.simple_message(L10n.tr_prop("prop_alchemy_already_have_ingredient"));return
	tx.request("sacrifice")
func coop_reward_quote(_peer: int,action: String,_data: Dictionary) -> Dictionary:
	return {"ok":action=="sacrifice"}
func coop_reward_apply(_action: String,_quote: Dictionary) -> bool:
	var p=Util.Player()
	if p==null or p._dead or p.has_item("alchemy_ingredient_blood"):return false
	# Original fade, freeze, damage and item insertion, including its original
	# full-bag behavior. No team grant or world-single-use flag is introduced.
	super.emit("sacrifice")
	await get_tree().create_timer(1.15,true).timeout
	return is_instance_valid(p) and p==Util.Player()
func coop_reward_commit(_action: String,_quote: Dictionary) -> Dictionary:return {"ok":true}
func coop_reward_present(_action: String,result: Dictionary) -> void:
	if not result.get("ok",false):Util.simple_message(result.get("message","本次未进行献祭，请稍后重试。"))
