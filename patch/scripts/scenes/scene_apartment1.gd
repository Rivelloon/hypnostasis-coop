extends Scene

@export var helix_guide: Node
@export var npcs_post_abomination: Node3D
@export var navesh_hard: NavigationRegion3D
@export var navesh_normal: NavigationRegion3D

func _ready():
	super ()
	navesh_normal.enabled = not Util.is_hard_or_harder()
	navesh_hard.enabled = Util.is_hard_or_harder()
	var session = load("res://scripts/mp/session/mp_session.gd").current()
	if session != null and session.is_online() and scene_file_path == "res://scenes/apartment/apartment1.scn":
		var phase = load("res://scripts/coop/apartment_party_phase.gd").new()
		phase.name = "CoopApartmentPhase"
		phase.setup(session, npcs_post_abomination)
		add_child(phase)
		return
	Util.timer(self, 0.1, 
		func():
			if Util.Player().has_item("helix_key") or Util.Player().has_item("laptop_charger"):
				Util.enable(npcs_post_abomination)
			else:
				Util.disable(npcs_post_abomination)
	)


func emit(s: String) -> void :
	match s:
		"guide_helix":
			if Util.Player().has_item("helix_key"):
				helix_guide.emit("guide_helix")
