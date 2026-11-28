extends RefCounted
## Crash-recoverable local envelope. A validated old checkpoint remains in .bak.
const FORMAT := 1
const MAX_BYTES := 64 * 1024 * 1024

static func read_one(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() <= 0 or file.get_length() > MAX_BYTES:
		return {}
	var text: String = file.get_as_text()
	file.close()
	var envelope = _parse_json(text)
	if not envelope is Dictionary or int(envelope.get("format", 0)) != FORMAT:
		return {}
	if not envelope.get("payload") is String or not envelope.get("sha256") is String:
		return {}
	var payload: String = envelope.payload
	if payload.sha256_text() != envelope.sha256:
		return {}
	var data = _parse_json(payload)
	return data if data is Dictionary else {}

static func _parse_json(text: String):
	var parser := JSON.new()
	return parser.data if parser.parse(text) == OK else null

static func read(path: String) -> Dictionary:
	var current := read_one(path)
	return current if not current.is_empty() else read_one(path + ".bak")

static func write(path: String, data: Dictionary, validator: Callable = Callable()) -> bool:
	if validator.is_valid() and not validator.call(data): return false
	var payload := JSON.stringify(data)
	var text := JSON.stringify({"format": FORMAT, "sha256": payload.sha256_text(), "payload": payload})
	if text.to_utf8_buffer().size() > MAX_BYTES:
		return false
	var temporary := path + ".tmp"
	var backup := path + ".bak"
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(text)
	file.flush()
	var error := file.get_error()
	file.close()
	if error != OK or read_one(temporary).is_empty():
		DirAccess.remove_absolute(temporary)
		return false
	# Never replace the known-good backup with a corrupt primary.
	if FileAccess.file_exists(path):
		var previous := read_one(path)
		if not previous.is_empty() and (not validator.is_valid() or validator.call(previous)):
			if FileAccess.file_exists(backup) and DirAccess.remove_absolute(backup) != OK:
				return false
			if DirAccess.rename_absolute(path, backup) != OK:
				return false
		elif DirAccess.remove_absolute(path) != OK:
			return false
	if DirAccess.rename_absolute(temporary, path) != OK:
		# Backup is still independently readable if replacement is interrupted.
		return false
	return not read_one(path).is_empty()
