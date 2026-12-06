extends "res://scripts/mp/world/prop_parking_spikes_mp.gd"

# The original multiplayer hit window already assigns NPC damage to the host.
# Its local and remote raise paths both bypass the new single-player warning.
func _raise_spikes() -> void:
	super()
	# The original lever increments its cycle after calling _raise_spikes.
	_warn_after_activation.call_deferred()

func _warn_after_activation() -> void:
	if not _locked: _blink_warning(_cycle)
