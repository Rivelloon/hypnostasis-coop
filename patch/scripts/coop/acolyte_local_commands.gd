extends Node
## Dynamic dialogue choices stay local. NWS must not replay a request as a new
## teammate's choice; shared consequences are committed by the acolyte adapter.
var acolyte: Node
func emit(command: String) -> void:
	if is_instance_valid(acolyte): acolyte.emit(command)
