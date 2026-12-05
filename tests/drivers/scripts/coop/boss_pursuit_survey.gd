extends "res://scripts/coop/boss_pursuit_case.gd"

const Bosses := preload("res://scripts/coop/boss_presentation.gd")
const MAPS := {
	"parking_lot/parking_lot3.scn":["abomination"],
	"slaughterhouse/arena_guilt.tscn":["butcher_rabbit","butcher","butcher_frog"],
	"garden/arena_surgery_room.tscn":["surgeon"],
	"sulfur_pit/sulfur_pit2.tscn":["vicar"],
	"highway/highway1.tscn":["dark_beast"]
}

func _ready() -> void:
	players = 4
	started = Time.get_ticks_msec()
	if "--boss-pursuit-survey" not in OS.get_cmdline_user_args(): set_process(false)

@rpc("authority","call_local","reliable")
func stage(path: String) -> void:
	actor = Util.World().get_node(path)
	for n in Util.World().find_children("NpcNet","",true,false):
		n.npc.process_mode = Node.PROCESS_MODE_DISABLED
	Util.enable(actor)
	actor.sleep = false
	actor.friendly = false
	clear_dialogue()
	if Bosses.kind(actor) == "butcher":
		actor.arena_sequence()
	if multiplayer.is_server() and Bosses.kind(actor) == "surgeon": actor.boss_wakeup()

func _physics_process(delta: float) -> void:
	super(delta)
	if watching and is_instance_valid(actor) and actor.net.target_peer == watched_peer:
		var pose := String(actor.state_machine.get_current_node())
		if pose.begins_with("attack") or pose in actor.attack_animations: saw_attack = true

func observe_party() -> bool:
	sample_id += 1
	reports.clear()
	screen.rpc(sample_id)
	if not await until(func():return reports.size()==players,3): return false
	return reports.values().all(func(row):return row.attack)

func run() -> void:
	roster = [1] + Array(multiplayer.get_peers())
	if not check(get_node("/root/CoopBootstrap").start_campaign(TUTORIAL),"new party"): finish(false); return
	if not check(await until(func():return ready(TUTORIAL),75),"initial checkpoint"): finish(false); return
	for map in MAPS:
		var scene := "res://scenes/" + String(map)
		watching = false
		_fixture_entry.rpc(scene)
		if not check(await until(func():return ready(scene),45),"original arena "+map): continue
		for kind in MAPS[map]:
			var match_actor: Node3D
			for n in get_tree().get_nodes_in_group(Bosses.GROUP):
				if Util.World().is_ancestor_of(n.npc) and Bosses.kind(n.npc)==kind:
					match_actor = n.npc
					break
			if not check(match_actor != null,"original actor "+kind): continue
			stage.rpc(str(Util.World().get_path_to(match_actor)))
			var lead = roster.back()
			place_party(lead,match_actor.global_position)
			watch.rpc(lead)
			var observed := false
			for i in 12:
				await delay(1.0)
				observed = await observe_party()
				if observed: break
			print("BOSS_SURVEY ",kind," ",lead," ",reports," ",actor.state_machine.get_current_node()," ",actor.net.target_peer," ",actor.global_position)
			check(observed,"autonomous attack on guest "+kind)
	finish(not failed)
