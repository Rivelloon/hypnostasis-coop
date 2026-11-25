extends Node
## The retail pack excludes the experimental co-op arm scene. Keep the shipped
## first-person models untouched; only remote players use the prototype body.

func _ready() -> void:
	set_process(false)
	set_physics_process(false)
