extends "res://scripts/dark_orb.gd"

var _legacy_used := false

func mp_syncs_itself() -> bool: return true

func interact() -> void:
	var items=get_node_or_null("/root/MPSession/CampaignItems")
	if items==null or not items.online(): super(); return
	if visual_only: return
	_used=_legacy_used or items.receipts.has(items.key(self))
	super()

func _apply(type: String) -> void:
	var items=get_node_or_null("/root/MPSession/CampaignItems")
	if items==null or not items.online(): super(type); return
	items.request(self,"orb",type)

func load_vars(data: Dictionary) -> void:
	super(data)
	var items=get_node_or_null("/root/MPSession/CampaignItems")
	if items!=null and items.online():
		_legacy_used=bool(data.get("_used",false)) and not data.get("_coop_personal",false)
		_used=_legacy_used or items.receipts.has(items.key(self))

func save_vars(data: Dictionary) -> void:
	var items=get_node_or_null("/root/MPSession/CampaignItems")
	if items==null or not items.online(): super(data); return
	data["_used"]=_legacy_used or items.receipts.has(items.key(self))
	data["_coop_personal"]=not _legacy_used
