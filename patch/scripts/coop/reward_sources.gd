extends RefCounted
## Install stateful adapters before FS restoration and network baselines.
## Other reward protocols keep their existing ownership and receipt ledgers.
const EARLY = {
	"res://scripts/props/prop_sacrificial_altar.gd":"res://scripts/coop/reward_sacrifice.gd",
	"res://scripts/puzzle_rabbit.gd":"res://scripts/coop/reward_rabbit.gd",
	"res://scripts/card_upgrade_machine.gd":"res://scripts/coop/reward_card_upgrade.gd",
	"res://scripts/events/event_item.gd":"res://scripts/coop/wallet_event_item.gd",
}
static func adapter(script: Script) -> Script:
	return load(EARLY[script.resource_path]) if script!=null and EARLY.has(script.resource_path) else null
