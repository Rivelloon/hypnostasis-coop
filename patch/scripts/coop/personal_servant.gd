extends "res://scripts/npc/masked_servant.gd"

func emit(action: String) -> void:
	var claims=get_node_or_null("/root/MPSession/CampaignItems")
	if claims==null or not claims.online(): super(action); return
	if servant_type not in ["bartender","wine_server","champagne_server"]: super(action); return
	var source: String=claims.key(self)+"|drinks"
	_num_drinks_given=int(claims.personal.get(source,_num_drinks_given))
	if action in ["give_drink","give_wine","give_champagne"] and (claims.is_busy() or claims.saves().has_active_transactions()): return
	super(action)
	claims.personal[source]=_num_drinks_given

func save_vars(data: Dictionary) -> void:
	super(data)
	var claims=get_node_or_null("/root/MPSession/CampaignItems")
	if claims!=null and claims.online(): data["_coop_personal_drinks"]=true

func load_vars(data: Dictionary) -> void:
	super(data)
	var claims=get_node_or_null("/root/MPSession/CampaignItems")
	if claims!=null and claims.online() and data.get("_coop_personal_drinks",false):
		_num_drinks_given=int(claims.personal.get(claims.key(self)+"|drinks",0))
