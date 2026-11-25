extends "res://scripts/props/prop_pressure_plate.gd"
# Installed only when this authored pressure plate targets an adapted platform.
# The original press/release tween, inactive feedback and sounds remain local.
func mp_syncs_itself() -> bool: return true
func coop_platform_plate() -> bool: return true

func emit(action: String) -> void:
	# Original super.emit directly invokes target.emit; retain that exact path
	# while identifying which physical source originated the command.
	target.coop_plate_source(self)
	super(action)
	target.coop_plate_source(null)
