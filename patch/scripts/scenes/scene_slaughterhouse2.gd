extends Scene

@onready var npcs: Node3D = $NPCs
var num_pigs_killed: int = 0

func _ready() -> void :
	get_num_pigs_killed()
	super ()

func get_num_pigs_killed():
	num_pigs_killed = 0
	for npc in npcs.get_children():
		if npc is NPCBase and preload("res://scripts/coop/source_identity.gd").has(npc, "res://scripts/npc/victim.gd"):
			if npc.dead():
				num_pigs_killed += 1
	return num_pigs_killed
