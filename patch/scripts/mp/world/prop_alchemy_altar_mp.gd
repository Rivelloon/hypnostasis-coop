extends "res://scripts/props/prop_alchemy_altar.gd"
## Installed ingredients and mixing belong to the local campaign character.
var _brewing := false
var _legacy_available: Array = [false,false,true,false,false]

func _claims() -> Node: return get_node_or_null("/root/MPSession/CampaignItems")
func mp_syncs_itself() -> bool: return true

func _ready() -> void:
	super()
	if _claims()!=null and _claims().online(): focus_point.add_to_group("CoopPersonalRecipeFocus"); add_to_group("CoopInventoryTransactions")

func _adopt_personal() -> void:
	var claims=_claims()
	var source: String=claims.key(self)+"|alchemy"
	if not claims.personal.has(source): claims.personal[source]=_legacy_available.duplicate()
	_ingredient_availability=claims.personal[source].duplicate()
	check_ingredients()

func handle_interaction() -> void:
	var claims=_claims()
	if claims==null or not claims.online(): super(); return
	if claims.is_busy() or claims.saves().has_active_transactions(): return
	_adopt_personal()
	super()
	claims.personal[claims.key(self)+"|alchemy"]=_ingredient_availability.duplicate()

func interact(button_id: int) -> void:
	var claims=_claims()
	if claims==null or not claims.online(): super(button_id); return
	if _brewing: return
	if button_id<0 or button_id>=Ingredient.size() or not _ingredient_availability[button_id] or claims.is_busy() or claims.saves().has_active_transactions(): return
	if _pressed_ingredients.size()!=2: super(button_id); return
	_pressed_ingredients.append(button_id)
	var recipe := get_recipe_result()
	if not recipe.match or not recipe.is_complete: mixture.hide(); mixture_mixed.show(); return
	var player=Util.Player()
	if player.has_item(recipe.reward_item):
		Util.multiple_messages([L10n.tr_prop("prop_alchemy_already_have_elixir")]); reset_visuals(); return
	# The original installed catalysts are reusable. Failed insertion consumes
	# nothing, and mixing can immediately be attempted again after making room.
	_brewing=true
	mixture.set_surface_override_material(0,recipe.final_mat)
	Util.timer(self,1.0,func():
		if is_instance_valid(player) and player==Util.Player():
			if player.give_item(recipe.reward_item):
				get_node("/root/MPSession/SharedItems").record_brew(recipe.reward_item)
			else: reset_visuals()
		mixture.hide()
		_brewing=false
	)

func load_vars(data: Dictionary) -> void:
	super(data)
	_legacy_available=([false,false,true,false,false] if data.get("_coop_personal",false) else data.get("_ingredient_availability",[false,false,true,false,false])).duplicate()
	if _claims()!=null and _claims().online(): _adopt_personal()

func save_vars(data: Dictionary) -> void:
	super(data)
	if _claims()!=null and _claims().online(): data["_coop_personal"]=true

func is_busy() -> bool: return _brewing
func requires_checkpoint() -> bool: return false
func can_restore_checkpoint() -> bool: return not _brewing
func on_checkpoint_restored() -> void: _brewing=false
