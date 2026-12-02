extends "res://scripts/card_upgrade_machine.gd"
const Transaction=preload("res://scripts/coop/reward_transaction.gd")
var _coop_reward_receipts: Dictionary={}
func _ready():
	super()
	Transaction.install(self)
func mp_syncs_itself() -> bool:return true
func enter_password(c: String):
	var tx=Transaction.install(self)
	if not tx.online():super(c);return
	if tx.is_busy() or password=="Access Denied." or password=="Access Granted.":return
	# Preserve the original wrong-password timer and UI. Intercept only the
	# successful six-character input before its unprotected delayed mutation.
	if (password+c).length()>=6 and password+c==correct_password:
		password+=c
		if tx.request("upgrade",{"password":password,"level":2}):password="Access Granted."
		else:password=""
		label_password.text=password
		return
	super(c)
func _has_card(p: Node,id: String) -> bool:
	for item in p.inventory_data.keychain_item_datas:
		if item.unique_name==id:return true
	return false
func coop_reward_quote(_peer: int,action: String,data: Dictionary) -> Dictionary:
	# Build 27079425 only upgrades level 1 to level 2. Reject stale requests for
	# level 3 while retaining historical receipts and cards loaded from old saves.
	if action!="upgrade" or data.get("password","")!=correct_password or data.get("level",0)!=2:return {"ok":false}
	return {"ok":true,"level":2,"already":_coop_reward_receipts.has("2")}
func coop_reward_apply(_action: String,quote: Dictionary) -> bool:
	var p=Util.Player()
	if p==null or p._dead or not (_has_card(p,"security_keycard_lv1") or _has_card(p,"security_keycard_lv2") or _has_card(p,"security_keycard_lv3")):return false
	await get_tree().create_timer(1.0,false).timeout
	return is_instance_valid(p) and p==Util.Player() and not p._dead
func coop_reward_commit(_action: String,quote: Dictionary) -> Dictionary:
	var level:=int(quote.level)
	var p=Util.Player()
	var after:="security_keycard_lv%d" % level
	if not _coop_reward_receipts.has(str(level)):
		# The keychain is shared world progress; one authoritative mutation is
		# propagated by its existing delta protocol instead of every peer paying.
		if p==null or not (_has_card(p,"security_keycard_lv1") or _has_card(p,"security_keycard_lv2") or _has_card(p,"security_keycard_lv3")):return {"ok":false}
		# Like the updated original, an already upgraded card is a successful
		# no-op; it must not create an extra level 2 card from an old level 3 card.
		if not _has_card(p,"security_keycard_lv1"):return {"ok":true,"level":level}
		if not _has_card(p,after) and not p.give_item(after):return {"ok":false}
		p.remove_item("security_keycard_lv%d" % (level-1))
		get_node("/root/MPSession/SharedProgress")._flush_local(p)
		_coop_reward_receipts[str(level)]=true
	return {"ok":true,"level":level}
func coop_reward_present(_action: String,result: Dictionary) -> void:
	if result.get("ok",false):
		var p=Util.Player()
		if p!=null and p.in_focus():p.unfocus()
	else:
		password="";label_password.text=""
		Util.simple_message(result.get("message","升级未完成，请稍后重试。"))
func coop_reward_state() -> Dictionary:return {"password":correct_password,"receipts":_coop_reward_receipts.duplicate(true)}
func coop_reward_restore(data: Dictionary) -> void:
	correct_password=str(data.password)
	_coop_reward_receipts=data.receipts.duplicate(true)
func save_vars(data):
	super(data)
	data["_coop_reward_receipts"]=_coop_reward_receipts.duplicate(true)
func load_vars(data):
	super(data)
	_coop_reward_receipts=data.get("_coop_reward_receipts",{}).duplicate(true)
