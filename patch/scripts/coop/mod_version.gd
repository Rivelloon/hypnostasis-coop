extends RefCounted

# build_local.py generates the manifest inside the external PCK.
# Keep this script itself in the patch hash; exclude only the generated manifest.
const MANIFEST_PATH := "res://coop_build_manifest.json"
const NETWORK_PROTOCOL := 1
const MOD_VERSION := "0.1.0-dev"
const GAME_BUILD := "27107930"
const ORIGINAL_SHA256 := "6f7bb771b3dd593a575b9bed0e7cfe8627ba66c07b608f456939d1ee6ed024e8"
const FIELDS := ["protocol", "mod", "game_version", "game_build", "engine", "original_sha256", "engine_sha256", "patch_sha256", "native_sha256"]

static func read_manifest() -> Dictionary:
	if not FileAccess.file_exists(MANIFEST_PATH):
		return {}
	var f := FileAccess.open(MANIFEST_PATH, FileAccess.READ)
	if f == null or f.get_length() > 8192:
		return {}
	var parsed := JSON.new()
	if parsed.parse(f.get_as_text()) != OK or not parsed.data is Dictionary:
		return {}
	return parsed.data

static func display_version(dev_label: String) -> String:
	var manifest := read_manifest()
	var patch_hash := str(manifest.get("patch_sha256", ""))
	var bridge_tag := OS.get_environment("HYPNOSTASIS_COOP_RELEASE")
	if bridge_tag.begins_with("coop-v") and patch_hash.length() == 64 and OS.get_environment("HYPNOSTASIS_COOP_PATCH") == patch_hash:
		return bridge_tag.trim_prefix("coop-")
	var game := OS.get_executable_path()
	var path := game.get_base_dir().path_join(".hypnostasis-coop-steam.json")
	if patch_hash.length() == 64 and FileAccess.file_exists(path):
		var marker = JSON.parse_string(FileAccess.get_file_as_string(path))
		if marker is Dictionary and str(marker.get("game", "")).replace("\\", "/").to_lower() == game.replace("\\", "/").to_lower():
			for prefix in ["", "previous_"]:
				var tag := str(marker.get(prefix + "release_tag", ""))
				if tag.begins_with("coop-v") and marker.get(prefix + "patch_sha256") == patch_hash:
					return tag.trim_prefix("coop-")
	return ("%s %s" % [dev_label, patch_hash.left(8)]).strip_edges()

static func manifest_error(data: Dictionary) -> String:
	var schema: Variant = data.get("schema")
	if not (schema is int or schema is float) or schema != 1:
		return "Missing or unsupported co-op build manifest. Rebuild the local mod."
	var build: Variant = data.get("game_build")
	var original: Variant = data.get("original_sha256")
	if not build is String or not original is String or build != GAME_BUILD or original != ORIGINAL_SHA256:
		return "The mod was built for another game build."
	for key in ["engine_sha256", "patch_sha256", "native_sha256"]:
		var value: Variant = data.get(key, "")
		if not value is String or value.length() != 64 or not value.is_valid_hex_number():
			return "Invalid co-op build fingerprint: " + key
	return ""

static func describe(data: Dictionary, game_version: String, engine_version: String) -> Dictionary:
	if not manifest_error(data).is_empty():
		return {}
	return {"protocol": NETWORK_PROTOCOL, "mod": MOD_VERSION, "game_version": game_version,
		"game_build": data.game_build, "engine": engine_version,
		"original_sha256": data.original_sha256, "engine_sha256": data.engine_sha256,
		"patch_sha256": data.patch_sha256, "native_sha256": data.native_sha256}

static func local_description() -> Dictionary:
	return describe(read_manifest(), str(G.VERSION), str(Engine.get_version_info().get("string", "unknown")))

static func fingerprint(description: Dictionary) -> String:
	if description.is_empty():
		return ""
	var canonical: Array = []
	for key in FIELDS:
		canonical.append([key, description.get(key)])
	return JSON.stringify(canonical).sha256_text()

static func mismatch(local: Dictionary, remote: Dictionary) -> String:
	if local.is_empty():
		return "Local co-op build manifest is unavailable."
	for key in FIELDS:
		# JSON numbers decode as floats; numeric equality preserves protocol=1
		# without treating arbitrary strings as compatible field values.
		var equal := false
		if remote.has(key):
			if key == "protocol":
				equal = (remote[key] is int or remote[key] is float) and remote[key] == local[key]
			else:
				equal = remote[key] is String and remote[key] == local[key]
		if not equal:
			return "Co-op version mismatch: " + key + ". Both players need the same game and mod build."
	return ""
