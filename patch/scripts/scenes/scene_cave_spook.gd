extends Scene

@export var spook_enemy: Array[NPCBase]
@export var spook_pot: Array[Node3D]

# A newly admitted peer may receive the original NPC visibility after the
# author's initial 0.5 s cleanup. Watch that same predicate, never replay the
# scare's events, deaths, sound, loot, or qualification.
class SpookReconciler:
	extends Node
	var _remaining := 0.0
	func _process(delta: float) -> void:
		_remaining -= delta
		if _remaining > 0.0: return
		_remaining = 0.25
		var session = get_node_or_null("/root/MPSession")
		if session != null and session.is_online():
			get_parent()._reconcile_spook_pots()

func _ready():
	super()
	Util.timer(self, 0.5, func():
		_reconcile_spook_pots()
		# Start after the original cleanup; no earlier free races its timer.
		var monitor = SpookReconciler.new()
		monitor.name = "CoopSpookReconciler"
		add_child(monitor)
	)

func _reconcile_spook_pots() -> void:
	for i in mini(spook_enemy.size(), spook_pot.size()):
		var enemy = spook_enemy[i]
		var pot = spook_pot[i]
		if is_instance_valid(enemy) and enemy.visible and is_instance_valid(pot) and not pot.is_queued_for_deletion():
			pot.queue_free()
