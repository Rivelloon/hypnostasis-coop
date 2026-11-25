extends "res://scripts/props/prop_parking_generator.gd"

const Session = preload("res://scripts/mp/session/mp_session.gd")
const Consumption = preload("res://scripts/coop/quest_consumption.gd")
var _consumption: Node
var _coop_receipts: Dictionary = {}

func _ready() -> void:
	super._ready()
	var session: Node = Session.current()
	if session != null and session.is_online():
		_consumption = Consumption.install(session)
		_consumption.bind_generator(self)

func mp_syncs_itself() -> void:
	pass

func emit(action: String) -> void:
	if _consumption == null or not Session.current().is_online():
		super.emit(action)
		return
	if action == "interact":
		_consumption.request_install(self)

func coop_state() -> Dictionary:
	return {"count": _inserted_batteries, "receipts": _coop_receipts.duplicate(true)}

func coop_apply_state(data: Dictionary) -> void:
	_inserted_batteries = clampi(int(data.get("count", 0)), 0, 3)
	var receipts = data.get("receipts", {})
	_coop_receipts = receipts.duplicate(true) if receipts is Dictionary else {}
	# Author's set_state only turns slots on. Clear them first so checkpoint
	# rollback can remove a battery and disable its downstream systems again.
	battery_status.assign([true, false, false, false])
	set_state()

func coop_apply_commit(token: String, count: int, donor: String, initiator: int) -> void:
	if _coop_receipts.has(token):
		return
	_coop_receipts[token] = {"count": count, "donor": donor}
	_inserted_batteries = count
	battery_status.assign([true, false, false, false])
	set_state()
	Util.play_sound(sound_battery_inserted)
	var player: Node = Util.Player()
	if initiator == multiplayer.get_unique_id():
		var lines: Array[String] = [L10n.tr_prop("prop_generator_battery_inserted")]
		if count == 1:
			lines.append(L10n.tr_prop("prop_generator_warehouse_powered") % str(G.COLOR_ITEM_KEY_ITEM))
		elif count == 3:
			lines.append(L10n.tr_prop("prop_generator_elevator_powered") % str(G.COLOR_ITEM_KEY_ITEM))
		Util.multiple_messages(lines)
	# Preserve the author's reveal on available viewers; no client's inventory
	# check or camera completion is allowed to mutate the shared battery count.
	if player == null or player._dead or player._focus_object != null:
		return
	if count == 1:
		_activate_with_camera(camera_warehouse, "warehouse_button", lights_warehouse)
	elif count == 3:
		_activate_with_camera(camera_elevator, "elevator_system", lights_elevator)

func save_vars(data) -> void:
	super.save_vars(data)
	data["_coop_generator_receipts"] = _coop_receipts.duplicate(true)

func load_vars(data) -> void:
	coop_apply_state({"count": data.get("_inserted_batteries", 0), "receipts": data.get("_coop_generator_receipts", {})})
