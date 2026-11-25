extends Node
class_name PuzzleIncense

var _ignited_incense_count: int = 0

func _ready() -> void :
	add_to_group("Persist")

func emit(s: String) -> void :
	match s:
		"ignited":
			_ignited_incense_count += 1
			var remaining = Util.World().get_remaining_incense_count()
			_show_ignited_message(remaining)
			_apply_pressure_release(remaining)

func _show_ignited_message(remaining: int) -> void:
	if remaining <= 0:
		Util.multiple_messages(["...", L10n.tr_puzzle("puzzle_incense_pressure_gone"), L10n.tr_puzzle("puzzle_incense_burden_gone")])
	else:
		Util.multiple_messages([L10n.tr_puzzle("puzzle_incense_ignited"), L10n.tr_puzzle("puzzle_incense_remaining") % remaining])

func _apply_pressure_release(remaining: int) -> void:
	if remaining <= 0:
		FS.safe_free(Util.World().wrath)
		FS.safe_free(Util.World().fear)

func save_vars(node_data):
	FS.save_to_dict(self, node_data, [
		"_ignited_incense_count", 
	])

func load_vars(node_data):
	FS.load_if_exists(self, node_data, [
		"_ignited_incense_count", 
	])

func get_count():
	return _ignited_incense_count
