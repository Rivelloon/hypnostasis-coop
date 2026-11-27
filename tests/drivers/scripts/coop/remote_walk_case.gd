extends "res://scripts/coop/full_campaign_material_fixture.gd"
## Real two-process Player input -> state packet -> remote rig -> GPU viewport.
## Declared elevated calibration floor, light and tracking camera in original map.
var camera: Camera3D
var target_peer := 0
var segment := ""
var capturing := false
var samples: Array = []
var image_index := 0
var frame_clock := 0.0
var lane := Vector3.ZERO
var acknowledgements: Dictionary = {}

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	started = Time.get_ticks_msec()
	if "--remote-walk-case" not in OS.get_cmdline_user_args(): set_process(false); return
	case_name = "remote-walk"
	print("WALK_SCOPE real original Player input and ENet remote presentation; isolated floor/light/camera, no campaign route/balance claim")
	DisplayServer.window_set_title("Coop walk check " + ("HOST" if "--host" in OS.get_cmdline_user_args() else "GUEST"))

func _process(delta: float) -> void:
	super(delta)
	if camera == null or not camera.current or target_peer == 0: return
	var remote = session().get_remote_players().get(target_peer)
	if not is_instance_valid(remote) or remote._model == null: return
	camera.global_position = remote.global_position + Vector3(3.6,1.4,2.3)
	camera.look_at(remote.global_position + Vector3.UP * .85)
	if not capturing: return
	var rig = remote._model
	if rig._skeleton == null: return
	var left: Vector3 = rig._global_bone("ankle.L").origin
	var right: Vector3 = rig._global_bone("ankle.R").origin
	samples.append({"t":Time.get_ticks_msec(),"left":Array([left.x,left.y,left.z]),"right":Array([right.x,right.y,right.z]),"speed":rig._gait_speed,"clip":rig._animation.current_animation,"clip_time":rig._animation.current_animation_position,"x":remote.global_position.x,"z":remote.global_position.z})
	frame_clock += delta
	if frame_clock >= .15 and image_index < 24:
		frame_clock = 0
		image_index += 1
		capture_frame.call_deferred(segment, image_index)

func capture_frame(label: String, index: int) -> void:
	await RenderingServer.frame_post_draw
	var output := "user://walk_frames"
	DirAccess.make_dir_recursive_absolute(output)
	var err := camera.get_viewport().get_texture().get_image().save_png(output + "/" + label + "-%03d.png" % index)
	if err != OK: check(false,"GPU frame capture")

@rpc("any_peer", "call_remote", "reliable")
func ack(label: String, ok: bool) -> void:
	if multiplayer.is_server(): acknowledgements[str(multiplayer.get_remote_sender_id())+label] = ok
func acknowledged(label: String) -> void:
	if multiplayer.is_server(): acknowledgements["1"+label] = not failed
	else: ack.rpc_id(1,label,not failed)
func wait_ack(label: String) -> bool:
	return await until(func():
		for id in roster:
			if not acknowledgements.has(str(id)+label): return false
		return true, 20)

@rpc("authority", "call_local", "reliable")
func setup_lane(center: Vector3) -> void:
	lane = center
	var p = Util.Player()
	var floor_body := StaticBody3D.new()
	floor_body.collision_layer = 1
	p.get_parent().add_child(floor_body)
	floor_body.global_position = lane - Vector3.UP*.15
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new(); box.size = Vector3(18,.3,18); shape.shape = box
	floor_body.add_child(shape)
	var mesh := MeshInstance3D.new()
	var plane := BoxMesh.new(); plane.size = box.size; mesh.mesh = plane
	var mat := StandardMaterial3D.new(); mat.albedo_color = Color(.3,.32,.35); mesh.material_override = mat
	floor_body.add_child(mesh)
	camera = Camera3D.new(); p.get_parent().add_child(camera); camera.fov = 55
	var light := OmniLight3D.new(); light.light_energy = 3; light.omni_range = 18
	camera.add_child(light)
	var rig = session().get_remote_players().values()[0]._model
	print("WALK_ANIMATIONS ",rig._animation.get_animation_list())
	var donor = load(rig.DONOR_PATH).instantiate()
	var animation = donor.find_children("*","AnimationPlayer",true,false)[0]
	print("WALK_DONOR_CLIPS ",animation.get_animation_list())
	donor.free()
	acknowledged("lane")

@rpc("authority", "call_local", "reliable")
func begin_segment(mover: int, label: String, crouching: bool) -> void:
	segment = label; samples.clear(); image_index = 0; frame_clock = 0
	var p = Util.Player()
	Input.action_release("forward"); Input.action_release("backward"); Input.action_release("crouch")
	p.global_position = lane + Vector3(0,.1,3) if multiplayer.get_unique_id() == mover else lane + Vector3(-6,.1,4)
	p.velocity = Vector3.ZERO
	p.rotation.y = 0
	if multiplayer.get_unique_id() == mover:
		target_peer = 0
		p.cam.make_current()
		if crouching: Input.action_press("crouch")
	else:
		target_peer = mover
		camera.make_current()
	await delay(1)
	if multiplayer.get_unique_id() == mover: Input.action_press("forward")
	else: capturing = true
	await delay(3)
	Input.action_release("forward")
	capturing = false
	await delay(.3)
	if target_peer != 0:
		var file := FileAccess.open("user://walk_" + label + ".json",FileAccess.WRITE)
		file.store_string(JSON.stringify(samples)); file.close()
		var values: Array = samples.filter(func(row):return row.speed > .5).map(func(row):return float(row.left[2])-float(row.right[2]))
		print("WALK_MEASURE ",label," count=",values.size()," min=",values.min()," max=",values.max())
		# Baseline probe records instead of asserting the user-reported failure away.
		if "--walk-require-alternation" in OS.get_cmdline_user_args():
			check(values.size()>20 and values.min() < -.08 and values.max() > .08,"both feet lead alternately " + label)
	acknowledged(label)

func run() -> void:
	roster = [1]
	for id in multiplayer.get_peers(): roster.append(id)
	if not check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL),"tutorial boot"):finish(false);return
	if not check(await until(func():return ready(TUTORIAL),80),"real team ready"):finish(false);return
	await delay(1)
	setup_lane.rpc(Util.Player().global_position + Vector3.UP*15)
	if not check(await wait_ack("lane"),"calibration floor ready"):finish(false);return
	for entry in [[roster[1],"guest-walk",false],[1,"host-walk",false],[roster[1],"guest-crouch",true]]:
		begin_segment.rpc(entry[0],entry[1],entry[2])
		if not check(await wait_ack(entry[1]),"observed " + entry[1]):finish(false);return
		for id in roster: check(acknowledgements[str(id)+entry[1]],"endpoint accepted " + entry[1])
	print("WALK_REVIEW_WINDOW: repeat live walk for UI inspection")
	for i in range(6):
		begin_segment.rpc(roster[1],"review-"+str(i),false)
		await delay(4.5)
	finish(not failed)
