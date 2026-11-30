extends RefCounted
## Script inheritance is a capability, not a world identity. Callers must also
## validate their authored scene/node, peer, operation and current generation.
static func has(node: Node, base: String) -> bool:
	if not is_instance_valid(node): return false
	var script: Script = node.get_script()
	while script != null:
		if script.resource_path == base: return true
		script = script.get_base_script()
	return false

static func chain(node: Node) -> Array[String]:
	var paths: Array[String] = []
	if not is_instance_valid(node): return paths
	var script: Script = node.get_script()
	while script != null:
		paths.append(script.resource_path)
		script = script.get_base_script()
	return paths
