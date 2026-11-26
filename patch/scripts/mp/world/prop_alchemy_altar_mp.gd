extends "res://scripts/props/prop_alchemy_altar.gd"
const Transactions=preload("res://scripts/coop/alchemy_install_transactions.gd")
var _coop_service:Node
var _coop_revision:=0

func _ready()->void:
	super()
	var session=get_node_or_null("/root/MPSession")
	if session!=null and session.is_online():
		focus_point.add_to_group("CoopPersonalRecipeFocus")
		_coop_service=Transactions.install(session)
		_coop_service.bind_source.call_deferred(self)

func mp_syncs_itself()->bool:return true

func handle_interaction()->void:
	if _coop_service==null or not _coop_service._online():
		super()
		return
	# Only installing a personal material into the shared table is a party
	# transaction. Focus, mixing buttons and resulting personal inventory are
	# still the author's local interaction; they do not lock other players.
	var player=Util.Player()
	for kind in INGREDIENT_DATA:
		if _ingredient_availability[kind]:continue
		for item in player.inventory_data.item_datas.values():
			if item.unique_name==INGREDIENT_DATA[kind].id:
				_coop_service.request(int(kind))
				return
	var all_present=true
	for available in _ingredient_availability:
		if not available:all_present=false;break
	if not all_present:Util.multiple_messages([L10n.tr_prop("prop_alchemy_workshop_0"),L10n.tr_prop("prop_alchemy_workshop_1")])
	reset_visuals()
	player.focus(focus_point)

func coop_state()->Dictionary:
	return {"version":1,"available":_ingredient_availability.duplicate(),"revision":_coop_revision}

func coop_valid(state:Dictionary)->bool:return Transactions.valid_state(state)

func coop_next_state(kind:int)->Dictionary:
	var state=coop_state()
	state.available[kind]=true
	state.revision+=1
	return state

func coop_commit(state:Dictionary)->void:coop_apply(state)

func coop_apply(state:Dictionary)->void:
	if not coop_valid(state):return
	_ingredient_availability=state.available.duplicate()
	_coop_revision=int(state.revision)
	check_ingredients()

func save_vars(data:Dictionary)->void:
	super(data)
	data["_coop_alchemy_installation"]=coop_state()

func load_vars(data:Dictionary)->void:
	super(data)
	var state=data.get("_coop_alchemy_installation",{})
	if state is Dictionary and coop_valid(state):coop_apply(state)
	else:
		_coop_revision=0
		check_ingredients()
