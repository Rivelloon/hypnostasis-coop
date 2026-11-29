extends Node
class_name ShaderWarmup








const BATCH_MAX: = 16



const SLOW_FRAME_USEC: = 25000
const FAST_FRAME_USEC: = 12000
const FAST_STREAK_TO_GROW: = 10

const COLLECT_NODES_PER_FRAME: = 150

const BATCH_LIFETIME_FRAMES: = 2






const RUNTIME_SCENES: Array[String] = [

	"res://effects/particles/particle_bullet_hit.tscn", 
	"res://effects/particles/particle_brick_impact.tscn", 
	"res://effects/particles/particle_glass_shatter.tscn", 
	"res://effects/particles/gore_splash.tscn", 
	"res://effects/particles/particle_head_gib.tscn", 
	"res://effects/particles/splashwake.tscn", 
	"res://effects/particles/splashwake_blood.tscn", 
	"res://effects/gunsmoke.tscn", 
	"res://effects/bullet_tracer.tscn", 
	"res://entities/weapons/shell/shell_9mm.tscn", 
	"res://entities/weapons/shell/shell_12_gauge.tscn", 
	"res://entities/weapons/shell/shell_7_62x51mm.tscn", 

	"res://entities/throwables/throwable_brick.tscn", 
	"res://entities/throwables/throwable_bottle.tscn", 
	"res://entities/throwables/throwable_glass_shards.tscn", 
	"res://entities/throwables/throwable_molotov.tscn", 
	"res://entities/throwables/throwable_pipe_bomb.tscn", 
	"res://entities/throwables/throwable_nail_bomb.tscn", 
	"res://entities/throwables/throwable_firecracker.tscn", 
	"res://entities/throwables/throwable_caustic_vial.tscn", 
	"res://entities/throwables/throwable_thermite.tscn", 
	"res://entities/weapons/thermite/thermite_flames.tscn", 
	"res://effects/particles/particle_flame_burn.tscn", 

	"res://effects/particles/particle_balloon_pop.tscn", 
	"res://effects/particles/particle_membrane_ooze.tscn", 
	"res://effects/particles/particle_despair_hit.tscn", 
	"res://effects/particles/particle_duality_heal.tscn", 
	"res://effects/particles/particle_duality_heal_burst.tscn", 
	"res://effects/particles/particle_flame_pillar_prespawn.tscn", 
	"res://effects/particles/particle_flame_pillar.tscn", 
	"res://effects/particles/particle_giant_footstep.tscn", 
	"res://effects/particles/particle_giant_impact.tscn", 
	"res://effects/particles/particle_giant_shockwave.tscn", 
	"res://effects/particles/particle_negative_spawn.tscn", 
	"res://effects/particles/particle_negative_poison_explosion.tscn", 
	"res://effects/particles/particle_wrath_teleport.tscn", 
	"res://effects/particles/particle_wrath_holy_explosion.tscn",
	"res://effects/circle_reminder_icon.tscn",
]

var scene_path: String
var enabled: bool = true

var include_runtime_scenes: bool = false

var _viewport: SubViewport
var _scene: PackedScene


var _environment: Environment
var _effects_pending: Array[StringName] = []
var _setup_step: int = 0
const EFFECT_PROPERTIES: Array[StringName] = [
	&"volumetric_fog_enabled", &"glow_enabled", &"ssr_enabled", &"ssao_enabled", &"ssil_enabled", &"sdfgi_enabled", &"fog_enabled", 
]


var _entries: Array = []
var _next_entry: int = 0
var _batch_size: int = 1
var _fast_streak: int = 0
var _skipped_last: bool = false

var _collect_queue: Array = []
var _seen_scenes: Dictionary = {}
var _seen_keys: Dictionary = {}
var _live: Array = []
var _runtime_requested: bool = false
var _runtime_next: int = 0
var _loading: bool = false
# Co-op avoids the original ResourceCache/render-command-queue worker lock cycle.
# Drawing/collection batches below remain the original shader warmup.
var _coop_sync_resources: bool = false
var _done: bool = false
var _last_frame_usec: int = 0


var _start_usec: int = 0
var _warmup_usec: int = -1
var _longest_frame_usec: int = 0
var _longest_frame_phase: String = ""
var _frames: int = 0
var _slow_frames: int = 0

var _phase: String = "screen's first frame"
var _pipelines_start: int = 0

func _ready() -> void :
	_start_usec = Time.get_ticks_usec()
	_last_frame_usec = _start_usec
	_pipelines_start = _pipeline_compilations()
	if not include_runtime_scenes:
		_runtime_next = RUNTIME_SCENES.size()
	var coop_session: Node = get_node_or_null("/root/MPSession")
	if enabled and coop_session != null and coop_session.is_online():
		_coop_sync_resources = true
		_loading = true
		_coop_read_scene.call_deferred()
		return
	if enabled and ResourceLoader.load_threaded_request(scene_path) == OK:
		_loading = true
		if include_runtime_scenes:
			for path in RUNTIME_SCENES:
				ResourceLoader.load_threaded_request(path)
			_runtime_requested = true

func _coop_read_scene() -> void:
	# Present the original intro before its synchronous read. Do not disable
	# shader drawing or the staged SubViewport warmup after resource acquisition.
	await get_tree().process_frame
	await get_tree().process_frame
	var started_ms := Time.get_ticks_msec()
	_scene = ResourceLoader.load(scene_path, "PackedScene") as PackedScene
	_loading = false
	print("COOP_WARMUP_SYNC: ", scene_path, " elapsed_ms=", Time.get_ticks_msec() - started_ms, " ok=", _scene != null)
	if _scene == null:
		_finish()
		return
	Util.keep_next_scene(_scene)

func is_done() -> bool:
	return _done



func progress() -> float:
	if _done:
		return 1.0
	var read: = float(_runtime_next) / RUNTIME_SCENES.size()
	var drawn: = float(_next_entry) / maxi(1, _entries.size())
	return (read + drawn) * 0.5

func _process(_delta: float) -> void :
	var now: = Time.get_ticks_usec()
	var frame_usec: = now - _last_frame_usec
	_last_frame_usec = now
	_frames += 1
	if frame_usec > 33000:
		_slow_frames += 1
	if frame_usec > _longest_frame_usec:
		_longest_frame_usec = frame_usec
		_longest_frame_phase = _phase
	_phase = "idle" if _done else "waiting for load"
	if not enabled or _done:
		return
	if _loading:
		if _coop_sync_resources:
			return
		var status: = ResourceLoader.load_threaded_get_status(scene_path)
		if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			return
		_loading = false
		if status != ResourceLoader.THREAD_LOAD_LOADED:

			ResourceLoader.load_threaded_get(scene_path)
			_finish()
			return
		_scene = ResourceLoader.load_threaded_get(scene_path)

		Util.keep_next_scene(_scene)
		return
	if _scene != null and _setup_step >= 0:
		_setup_step = _setup_step_run(_setup_step)
		return

	var frame: = Engine.get_process_frames()
	while not _live.is_empty() and frame - _live[0][1] >= BATCH_LIFETIME_FRAMES:
		_live.pop_front()[0].queue_free()

	_collect_runtime()


	var skip: = frame_usec > SLOW_FRAME_USEC and not _skipped_last
	_skipped_last = skip
	if skip:
		_batch_size = maxi(1, _batch_size / 2)
		_fast_streak = 0
	else:
		if frame_usec < FAST_FRAME_USEC:
			_fast_streak += 1
			if _fast_streak >= FAST_STREAK_TO_GROW:
				_batch_size = mini(BATCH_MAX, _batch_size + 1)
				_fast_streak = 0
		else:
			_fast_streak = 0
		var first: = _next_entry
		for i in _batch_size:
			if _next_entry >= _entries.size():
				break
			_add_instance(_entries[_next_entry], frame)
			_next_entry += 1
		if _next_entry > first:
			_phase = "drawing meshes %d-%d" % [first + 1, _next_entry]


	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if not _live.is_empty() else SubViewport.UPDATE_DISABLED
	if _next_entry >= _entries.size() and _live.is_empty() and _runtime_next >= RUNTIME_SCENES.size() and _collect_queue.is_empty():
		_finish()


func _collect_runtime() -> void :
	if not _collect_some(COLLECT_NODES_PER_FRAME):
		return
	if _runtime_next >= RUNTIME_SCENES.size():
		return
	var path: = RUNTIME_SCENES[_runtime_next]
	if _coop_sync_resources:
		_runtime_next += 1
		var runtime_scene := ResourceLoader.load(path, "PackedScene") as PackedScene
		if runtime_scene != null:
			_queue_scene(runtime_scene)
		return
	var status: = ResourceLoader.load_threaded_get_status(path)
	if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		return
	_runtime_next += 1
	if status == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		return

	var scene = ResourceLoader.load_threaded_get(path)
	if scene is PackedScene:
		_queue_scene(scene)

func _queue_scene(scene: PackedScene) -> void :
	if scene == null or _seen_scenes.has(scene):
		return
	_seen_scenes[scene] = true
	_collect_queue.append([scene.get_state(), 0])






func _collect_some(budget: int) -> bool:
	while budget > 0 and not _collect_queue.is_empty():
		var item: Array = _collect_queue.back()
		var state: SceneState = item[0]
		var i: int = item[1]
		if i >= state.get_node_count():
			_collect_queue.pop_back()
			continue
		item[1] = i + 1
		budget -= 1
		_queue_scene(state.get_node_instance(i))
		var mesh: Mesh = null
		var process_material: Material = null
		var draw_passes: Array[Mesh] = []
		var material_override: Material = null
		var surface_overrides: = {}
		for p in state.get_node_property_count(i):
			var prop_name: = String(state.get_node_property_name(i, p))
			var value = state.get_node_property_value(i, p)
			if prop_name == "mesh" and value is Mesh:
				mesh = value
			elif prop_name == "process_material" and value is Material:
				process_material = value
			elif prop_name.begins_with("draw_pass_") and value is Mesh:
				draw_passes.append(value)
			elif prop_name == "material_override" and value is Material:
				material_override = value
			elif prop_name.begins_with("surface_material_override/") and value is Material:
				surface_overrides[prop_name.get_slice("/", 1).to_int()] = value



		if mesh == null and process_material == null and (material_override or not surface_overrides.is_empty()):
			mesh = _inherited_mesh(state, i)
		var override_id: = material_override.get_instance_id() if material_override else 0
		var key: String
		var entry: Array
		if process_material and include_runtime_scenes:
			key = "particles|%d|%d" % [process_material.get_instance_id(), override_id]
			for draw_pass in draw_passes:
				key += "|%d" % draw_pass.get_instance_id()
			entry = [process_material, material_override, draw_passes]
		elif mesh:
			key = "%d|%d" % [mesh.get_instance_id(), override_id]
			for index in surface_overrides:
				key += "|%d:%d" % [index, surface_overrides[index].get_instance_id()]
			entry = [mesh, material_override, surface_overrides]
		else:
			continue
		if _seen_keys.has(key):
			continue
		_seen_keys[key] = true
		_entries.append(entry)
	return _collect_queue.is_empty()


var _base_meshes: Dictionary = {}
func _inherited_mesh(state: SceneState, i: int) -> Mesh:
	var path: = state.get_node_path(i)
	var base: = state.get_base_scene_state()
	while base != null:
		if not _base_meshes.has(base):
			var meshes: = {}
			for j in base.get_node_count():
				for p in base.get_node_property_count(j):
					if base.get_node_property_name(j, p) == &"mesh":
						var value = base.get_node_property_value(j, p)
						if value is Mesh:
							meshes[base.get_node_path(j)] = value
			_base_meshes[base] = meshes
		var found: Mesh = _base_meshes[base].get(path)
		if found:
			return found
		base = base.get_base_scene_state()
	return null


func _setup_step_run(step: int) -> int:
	match step:
		0:
			if _seen_scenes.is_empty():
				_queue_scene(_scene)
			_phase = "reading scene data"
			return 1 if _collect_some(COLLECT_NODES_PER_FRAME) else 0
		1:
			_viewport = SubViewport.new()
			_viewport.size = Vector2i(64, 64)
			_viewport.own_world_3d = true
			_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
			add_child(_viewport)
			_viewport.add_child(Camera3D.new())

			var light: = OmniLight3D.new()
			light.shadow_enabled = true
			light.omni_range = 10.0
			light.position = Vector3(0.0, 1.0, -1.5)
			_viewport.add_child(light)
			_phase = "viewport's first draw"
			return 2
		2:
			var source: = _find_environment(_scene.get_state())
			if source == null:
				return -1

			_environment = source.duplicate()
			for property in EFFECT_PROPERTIES:
				if source.get(property):
					_effects_pending.append(property)
					_environment.set(property, false)
			var world_environment: = WorldEnvironment.new()
			world_environment.environment = _environment
			_viewport.add_child(world_environment)
			_phase = "environment without effects"
			return 3
		_:
			if _effects_pending.is_empty():
				return -1
			var property: StringName = _effects_pending.pop_front()
			_environment.set(property, true)
			_phase = "environment effect: %s" % property
			return 3

func _find_environment(state: SceneState) -> Environment:
	for i in state.get_node_count():
		for p in state.get_node_property_count(i):
			if state.get_node_property_name(i, p) == &"environment":
				var value = state.get_node_property_value(i, p)
				if value is Environment:
					return value
	return null

func _add_instance(entry: Array, frame: int) -> void :
	var instance: GeometryInstance3D
	if entry[0] is Mesh:
		var mesh_instance: = MeshInstance3D.new()
		var mesh: Mesh = entry[0]
		mesh_instance.mesh = mesh
		for index in entry[2]:
			if index < mesh.get_surface_count():
				mesh_instance.set_surface_override_material(index, entry[2][index])
		instance = mesh_instance
	else:


		var particles: = GPUParticles3D.new()
		particles.process_material = entry[0]
		var draw_passes: Array[Mesh] = entry[2]
		particles.draw_passes = maxi(1, draw_passes.size())
		for index in draw_passes.size():
			particles.set_draw_pass_mesh(index, draw_passes[index])
		instance = particles
	instance.material_override = entry[1]
	instance.position = Vector3(0.0, 0.0, -3.0)
	_viewport.add_child(instance)
	_live.append([instance, frame])

func _finish() -> void :
	if _coop_sync_resources:
		print("COOP_WARMUP_DRAW_DONE: entries=", _entries.size(), " drawn=", _next_entry, " pipelines=", _pipeline_compilations() - _pipelines_start)
	_done = true
	_warmup_usec = Time.get_ticks_usec() - _start_usec
	if _viewport:
		_viewport.queue_free()
		_viewport = null
	_live.clear()

func _exit_tree() -> void :

	if _loading:
		if not _coop_sync_resources:
			Util.collect_threaded_load_later(scene_path)
		_loading = false
	if _runtime_requested:
		for i in range(_runtime_next, RUNTIME_SCENES.size()):
			Util.collect_threaded_load_later(RUNTIME_SCENES[i])
		_runtime_requested = false








static func _pipeline_compilations() -> int:
	return (RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_CANVAS)
		+ RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_MESH)
		+ RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_SURFACE)
		+ RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_DRAW)
		+ RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_SPECIALIZATION))
