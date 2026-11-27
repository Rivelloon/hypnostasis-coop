extends Event
class_name EventCamera

enum CameraType{
	CUSTOM_NO_HUD = 0, 
	PLAYER = 1
}

@export var camera_type: CameraType
@export var cam: Camera3D

func custom_activate():

	var session = get_node_or_null("/root/MPSession")
	if Util.Player()._dead and (session == null or not session.is_online()):
		return
	match camera_type:
		CameraType.CUSTOM_NO_HUD:
			Util.Player().cam.current = false
			cam.current = true
			Util.Player().hide_basic_gui()
		CameraType.PLAYER:
			Util.Player().cam.current = true
			Util.Player().show_basic_gui()
