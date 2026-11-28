extends "res://scripts/props/prop_alchemy_resource.gd"

func emit(action: String) -> void:
	var claims=get_node_or_null("/root/MPSession/CampaignItems")
	if claims==null or not claims.online(): super(action); return
	var rewards := {"give_mercury":"alchemy_ingredient_mercury","give_gold_nugget":"alchemy_ingredient_gold","give_sulfur":"alchemy_ingredient_sulfur"}
	if rewards.has(action):
		claims.take_personal(self,rewards[action])
		return
	super(action)
