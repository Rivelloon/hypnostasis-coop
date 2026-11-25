extends "res://scripts/props/prop_water_level_machine.gd"
const Transactions = preload("res://scripts/coop/water_machine_transactions.gd")
var _coop_service: Node
var _coop_phase := 0
var _coop_revision := 0

func _ready() -> void:
	super()
	var session = get_node_or_null("/root/MPSession")
	if session != null and session.is_online():
		_coop_service = Transactions.install(session)
		_coop_service.bind_source.call_deferred(self)

func mp_syncs_itself() -> bool: return true

func emit(input: String) -> void:
	if _coop_service != null and _coop_service._online():
		if input == "operate": _coop_service.request()
		return
	super(input)

func coop_state() -> Dictionary:
	return {"version":1,"phase":_coop_phase,"has_lever":_has_lever,"revision":_coop_revision}

func coop_valid(state: Dictionary) -> bool:
	return Transactions.valid_state(state)

func coop_next_state() -> Dictionary:
	var state=coop_state()
	if not _has_lever: state.has_lever=true
	else: state.phase=(_coop_phase+1)%4
	state.revision+=1
	return state

func coop_commit(state: Dictionary) -> void:
	if not coop_valid(state): return
	if not _has_lever:
		coop_apply(state)
		Util.simple_message(L10n.tr_prop("prop_water_level_lever_inserted"))
		return
	# Run the original animation, gates, sound and 3.6-second operation lock.
	# The host supplies the target phase; no local requester chooses it.
	super.emit("operate")
	_coop_phase=int(state.phase)
	_coop_revision=int(state.revision)
	await get_tree().create_timer(3.6,false).timeout
	if is_inside_tree(): coop_apply(state)

func coop_apply(state: Dictionary) -> void:
	if not coop_valid(state): return
	_coop_phase=int(state.phase)
	_coop_revision=int(state.revision)
	_has_lever=bool(state.has_lever)
	_water_level=[WaterLevel.MAX,WaterLevel.HALF,WaterLevel.DRAIN,WaterLevel.HALF][_coop_phase]
	_downwards=_coop_phase!=3
	_can_operate=true
	lever.visible=_has_lever
	lever.rotation_degrees=Vector3(0,0,[0,45,90,45][_coop_phase])
	for i in 3: blood_pillars[i].visible=i==int(_water_level)
	if _coop_phase==0: Util.enable(drain_gates[0])
	else: Util.disable(drain_gates[0])
	if _coop_phase in [0,1]: Util.enable(drain_gates[1])
	else: Util.disable(drain_gates[1])
	if _coop_phase==0: Util.enable(collision_half)
	else: Util.disable(collision_half)
	if _coop_phase==2: Util.disable(collision_drain)
	else: Util.enable(collision_drain)
	# Preserve the author's distinct descending/ascending HALF endpoints.
	water_level_anim_player.stop()
	var water=water_level_anim_player.get_parent()
	water.position.y=[-3.167,-16.365,-25.18,-16.325][_coop_phase]

func save_vars(data):
	super(data)
	data["_coop_water_machine"]=coop_state()

func load_vars(data):
	# MPSaves rejects ambiguous legacy HALF before applying any player/world.
	# MAX and DRAIN each have only one possible next original operation.
	super(data)
	var state=data.get("_coop_water_machine",{})
	if not (state is Dictionary) or not coop_valid(state):
		if int(_water_level)==1:
			if _coop_service != null: _coop_service._recover.call_deferred()
			return
		state={"version":1,"phase":int(_water_level),"has_lever":_has_lever,"revision":0}
	coop_apply(state)
