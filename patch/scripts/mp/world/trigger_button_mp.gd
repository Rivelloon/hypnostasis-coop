



extends "res://scripts/triggers/trigger_button.gd"

const MPSession: = preload("res://scripts/mp/session/mp_session.gd")

const NOT_TALK_SCRIPTS: = ["stasis_pushable", "stasis_pushable_mp"]

func interact() -> void :
	var s: = MPSession.current()
	var locks: Node = s.get_node_or_null("TalkLocks") if s != null else null
	if locks == null or not s.is_online() or not _is_conversation():
		super ()
		return
	locks.request(target, _mp_stock_interact)

func _mp_stock_interact() -> void :
	super.interact()

func _is_conversation() -> bool:
	if not is_instance_valid(target):
		return false
	if interact_type == InteractType.TALK:
		return true
	var sc: Script = target.get_script()
	var npc_script := false
	while sc!=null:
		if sc.resource_path.get_file().get_basename() in NOT_TALK_SCRIPTS: return false
		if sc.resource_path.begins_with("res://scripts/npc/") or sc.resource_path.begins_with("res://scripts/mp/npc/"): npc_script=true
		sc=sc.get_base_script()
	return npc_script and not (target is NPCBase and not target.friendly)
