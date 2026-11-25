extends Node3D

@export var lock_siblings: Array[Node3D]
var _locked: bool = true

const HEART_MESH_PATH: = ^"heart/Armature/Skeleton3D/Cube_026"










func _ready() -> void :
	add_to_group("Persist")
	add_to_group("HeartLock")
	_prepare_fade_pipelines()

func _prepare_fade_pipelines() -> void :
	await RenderingServer.frame_post_draw
	var mesh: = get_node_or_null(HEART_MESH_PATH) as GeometryInstance3D

	if mesh == null or not _locked:
		return
	mesh.hide()
	mesh.transparency = 0.01

	mesh.material_override = mesh.material_override
	await RenderingServer.frame_post_draw
	if not is_instance_valid(mesh):
		return

	if _locked:
		mesh.transparency = 0.0
	mesh.show()

func save_vars(data: Dictionary) -> void :
	data["locked"] = _locked

func load_vars(data: Dictionary) -> void :
	_locked = data.get("locked", true)
	if !_locked:
		Util.disable(self)
		for sib in lock_siblings:
			Util.disable(sib)

func scene_loaded() -> void:
	var session = get_node_or_null("/root/MPSession")
	if _locked or session == null or not session.is_online(): return
	var world = Util.World()
	if world == null or not world.is_ancestor_of(self) or Util.get_simple_filename(world) == Util.PROPHECY_VISION_EXCLUDED_SCENE: return
	# Both FS restoration and NetWorldState call this original load hook.
	# The queue checks the restored Player and existing local UI before playing.
	load("res://scripts/coop/prophecy_vision_queue.gd").install(self).request(1.0)

func emit(s: String) -> void :
	match s:
		"interact":
			if Util.Player().has_item("helix_key"):
				_locked = false

				var counts_for_vision: bool = Util.get_simple_filename(Util.World()) != Util.PROPHECY_VISION_EXCLUDED_SCENE
				if counts_for_vision:
					Util.Player()._heart_lock_unlocked = true
					scene_loaded()
				$StaticBody3D / CollisionShape3D.disabled = true
				$AnimationPlayer.play("fade")
				Util.timer(self, 1, func(): hide())
				Util.timer(self, 1, 
					func():
						for sib in lock_siblings:
							Util.disable(sib)
						if counts_for_vision:
							Util.maybe_show_prophecy_vision()
				)
				return
			Util.multiple_messages([L10n.tr_prop("prop_lock_heart_0"), L10n.tr_prop("prop_lock_heart_1")])
