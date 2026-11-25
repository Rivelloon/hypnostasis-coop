extends Scene

var _sound_tinnitus: AudioStream = load("res://sounds/effects/tinnitus.wav")

func _ready() -> void :
	super ()

func emit(s: String) -> void :
	match s:
		"teleport":
			var session = get_node_or_null("/root/MPSession")
			var began_online = is_instance_valid(session) and session.is_online()
			var source_world = weakref(self)
			Util.play_sound(_sound_tinnitus)
			Util.screen_fade_in(true)
			Util.timer_absolute(self, 1.0, 
				func():
					# Keep the author's one-second return cue, then enter the existing
					# team transition boundary before any local pause or world teardown.
					if began_online:
						# Loss during the cue must never turn a group return into
						# the original single-player save/teardown path below.
						if not is_instance_valid(session) or not session.is_online() or bool(session.get("_host_lost")): return
						if source_world.get_ref() != self or Util.World() != source_world.get_ref(): return
						Util.change_to_scene("res://scenes/slaughterhouse/slaughterhouse3.scn", "ViewportContainer/Viewport/NavigationRegion3D/slaughterhouse3/NightmareExit")
						return
					if Util.World():
						var prev_world_name = Util.get_simple_filename(Util.World())


						FS.save_player_state()
					Util.set_spawn_door_path("ViewportContainer/Viewport/NavigationRegion3D/slaughterhouse3/NightmareExit")
					Util.next_scene_path = "res://scenes/slaughterhouse/slaughterhouse3.scn"
					get_tree().paused = true
					Util.prev_scene_name = "slaughterhouse4"
					Util.call_deferred("change_scene_to_packed")
			)
