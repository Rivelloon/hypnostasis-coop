extends "res://scripts/props/prop_incense.gd"
## Keep the author's check/choice. Only its confirmed one-shot changes owner.

func mp_syncs_itself() -> bool: return true

func emit(action: String) -> void:
	if incense_data != null and incense_data.has_method("coop_enabled") and incense_data.coop_enabled():
		if action == "ignite":
			incense_data.request_ignite(self)
			return
		if action == "check" and not incense_data.coop_can_check():
			incense_data.coop_notice()
			return
	super.emit(action)

func coop_host_ignite() -> void:
	# Author order: unique flag -> counter/threshold -> particles/light -> sound.
	super.emit("ignite")

func coop_apply_ignited(value: bool, play_sound: bool = false) -> void:
	super.load_vars({"_is_ignited": value})
	if play_sound: Util.play_sound(sound_incense)
