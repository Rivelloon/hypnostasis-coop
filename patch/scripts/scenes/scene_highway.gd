extends Scene

@export var retreat_position: Node3D

var event_end: EventTeleport
var event_emit: EventEmit
var override: bool = false

func _ready():
	super ()
	event_end = EventTeleport.new()
	event_end.destination = retreat_position
	event_end.fade = true
	event_emit = EventEmit.new()
	event_emit.target = self
	event_emit.emit_string = "override"


func emit(s: String):
	match s:
		"override":
			override = true
		"challenge_beast":
			if override:
				return
			if Util.difficulty() == G.Difficulty.NORMAL:
				Util.multiple_messages([L10n.tr_msg("msg_highway_beast_not_hard_0"), L10n.tr_msg("msg_highway_beast_not_hard_1")], false, [], [], event_end)
				return

			if preload("res://scripts/coop/campaign_items.gd").world_orbs(get_tree()) < 5:
				Util.multiple_messages([L10n.tr_msg("msg_highway_beast_not_ready_0"), L10n.tr_msg("msg_highway_beast_not_ready_1")], true, [event_emit, null], [tr("Yes"), tr("No")], event_end)
