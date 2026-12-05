extends NPCBase

@export var door_venue: DoorTeleport
var _talked_to_times: int = 0
var _target_pos: Vector3

var messages_start: Array[String] = [
	"...", 
	"I have been waiting.", 
]

var messages_repeat: Array[String] = [
	"What is the hold up?", 
]

func _ready():
	add_to_group("Persist")
	remove_from_group("PersistLocation")
	remove_from_group("PersistRotation")
	friendly = true

func _physics_process(delta: float) -> void :
	if Util.Player():
		_target_pos = _target_pos.lerp(Util.Player().global_position, delta * 2)
		bone_look_at(_target_pos + Vector3(0, 1.5, 0))

func _process(delta: float) -> void :
	super._process(delta)


func bone_look_at(target_pos: Vector3):
	var bone = skeleton.find_bone("head")
	var bone_pose: Transform3D = skeleton.global_transform * skeleton.get_bone_global_pose(bone)
	var original_scale = bone_pose.basis.get_scale()
	bone_pose = bone_pose.looking_at(target_pos, Vector3.UP, true)
	bone_pose.basis = Basis(bone_pose.basis) * Basis().scaled(original_scale)

	var euler_rad: Vector3 = bone_pose.basis.get_euler()


	var euler_deg: = Vector3(
		euler_rad.x * 180.0 / PI, 
		euler_rad.y * 180.0 / PI, 
		euler_rad.z * 180.0 / PI
	)
	if euler_deg.y < 90 and euler_deg.y > -90:
		skeleton.set_bone_global_pose_override(bone, skeleton.global_transform.affine_inverse() * bone_pose, 0.9, true)


const _ORB_HINTS: Dictionary = {
	"deep_forest1": [
		"NPC_VISAGE_DEEP_FOREST_0", 
		"NPC_VISAGE_DEEP_FOREST_1", 
	], 
	"highway1": [
		"NPC_VISAGE_HIGHWAY_0", 
		"NPC_VISAGE_HIGHWAY_1", 
	], 
	"sulfur_pit2a": [
		"NPC_VISAGE_SULFUR_0", 
		"NPC_VISAGE_SULFUR_1", 
	], 
	"cave2": [
		"NPC_VISAGE_CAVE_0", 
		"NPC_VISAGE_CAVE_1", 
	], 
	"parking_lot2": [
		"NPC_VISAGE_PARKING_0", 
		"NPC_VISAGE_PARKING_1", 
		"NPC_VISAGE_PARKING_2", 
	], 
}

func _build_talk_messages() -> Array[String]:
	var player: = Util.Player()
	if preload("res://scripts/coop/campaign_items.gd").world_orbs(get_tree()) >= 5:
		return ["I have nothing more to bestow.", "Does the beast frighten you?", "But this is the path that you must take."]

	var uncollected: Array[String] = []
	for scene_name in _ORB_HINTS:
		var data: = FS.get_global_node_cache_data(scene_name, "NPCs/DarkOrb")
		if not data.get("_used", false):
			uncollected.append(scene_name)

	if uncollected.is_empty():
		return ["You look ready."]

	var hint: Array = _ORB_HINTS[Util.rand_element(uncollected)]
	var result: Array[String] = []
	result.assign(hint)
	return result

func emit(s: String):
	if s == "interact":
		var session = get_node_or_null("/root/MPSession")
		if not Util.is_hard_or_harder() and (session == null or not session.is_online()):
			Util.multiple_messages(["NPC_VISAGE_HARD_PATH", "...", "NPC_VISAGE_BORED", "NPC_VISAGE_NOT_HARD"])
			return

		var talk_reply: = EventMessage.new()
		talk_reply.messages = _build_talk_messages()

		var beast_reply: = EventMessage.new()
		beast_reply.messages = [
			"He has been there since the beginning.", 
			"A dark reflection,", 
			"Waiting for you at the end of the empty world.", 
		]

		var greeting: = messages_start if _talked_to_times == 0 else messages_repeat
		Util.multiple_messages(
			greeting, 
			true, 
			[talk_reply, beast_reply, null], 
			[tr("Talk"), tr("Dark Beast"), tr("Done")], 
		)
		_talked_to_times = min(_talked_to_times + 1, 10)

func save_vars(node_data):
	_talked_to_times = min(10, _talked_to_times)
	FS.save_to_dict(self, node_data, [
		"_talked_to_times", 
	])

func load_vars(node_data):
	FS.load_if_exists(self, node_data, [
		"_talked_to_times"
	])
	_talked_to_times = min(10, _talked_to_times)

func take_damage(dmg: float, hit_group: int = 1, is_from_player: bool = true) -> void :
	Util.try_multiple_messages([Util.rand_element(["This won't serve you any good...", "You should stop...", "Are you used to violence?", "I would appreciate it if you don't do that anymore..."])])
	Util.Player().take_damage(dmg, 1, G.DamageType.DARKNESS)
