extends Node
## Host times rescue, item owner debits once, target
## acknowledges revival. IDs and receipt caches make reliable retries idempotent.

const ITEM: String = "gauze"
const RESCUE_MS: int = 3000
const RANGE: float = 2.4
const MOVE_LIMIT: float = 0.75
const PULSE_MS: int = 200
const PULSE_TIMEOUT_MS: int = 1500
const ACK_TIMEOUT_MS: int = 8000
const RETRY_MS: int = 1000

var _serial: int = 0
var _request_serial: int = 0
var _nonce: String = ""
var _jobs: Dictionary = {}
var _local: Dictionary = {}
var _request_pending: bool = false
var _request_at: int = 0
var _paid: Dictionary = {}
var _revived: Dictionary = {}
var _refunds: Dictionary = {}
var _resolved: Dictionary = {}
var _host_outcomes: Dictionary = {}
var _role: int = 0
var _layer: CanvasLayer
var _label: Label
var _notice_until: int = 0
var _uncertain := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("CoopInventoryTransactions")
	_nonce = "%d-%d" % [Time.get_ticks_usec(), randi()]
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.peer_connected.connect(func(peer):
		if multiplayer.is_server(): _announce_epoch.rpc_id(peer, _nonce)
	)
	_layer = CanvasLayer.new()
	_layer.layer = 96
	add_child(_layer)
	_label = Label.new()
	_label.position = Vector2(24, 120)
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Microsoft YaHei", "Segoe UI"])
	_label.add_theme_font_override("font", font)
	_label.add_theme_font_size_override("font_size", 20)
	_layer.add_child(_label)
	_label.hide()

func _session() -> Node:
	return get_parent()

func _online() -> bool:
	return _session().is_online()

func _scene() -> String:
	var world: Node = Util.World()
	return world.scene_file_path if is_instance_valid(world) else ""

func is_busy() -> bool:
	return _uncertain or has_active_transactions() or not _refunds.is_empty()

func has_active_transactions() -> bool:
	return _request_pending or not _local.is_empty() or not _jobs.is_empty()

func requires_checkpoint() -> bool:
	return _uncertain

func can_restore_checkpoint() -> bool:
	return not has_active_transactions()

func on_checkpoint_restored() -> void:
	_uncertain = false
	_request_pending = false
	_local.clear()
	_jobs.clear()
	_paid.clear()
	_refunds.clear()
	_resolved.clear()
	_revived.clear()
	_host_outcomes.clear()
	if _online() and multiplayer.is_server():
		_nonce = "%d-%d" % [Time.get_ticks_usec(), randi()]
		_announce_epoch.rpc(_nonce)

@rpc("authority", "call_remote", "reliable")
func _announce_epoch(epoch: String) -> void:
	_nonce = epoch

func _mark_uncertain(id: String) -> void:
	if _jobs.has(id):
		_host_outcomes[id] = {"actor": _jobs[id].actor, "uncertain": true}
	if _online() and multiplayer.is_server():
		_checkpoint_required.rpc()
	_checkpoint_required()

@rpc("authority", "call_remote", "reliable")
func _checkpoint_required() -> void:
	_uncertain = true
	_request_pending = false
	_local.clear()
	_jobs.clear()
	_notice("checkpoint")

func _blocked() -> bool:
	if _uncertain or get_tree().paused:
		return true
	for service in get_tree().get_nodes_in_group("CoopInventoryTransactions"):
		if service == self:
			continue
		if service.has_method("is_busy") and service.is_busy():
			return true
		if service.has_method("requires_checkpoint") and service.requires_checkpoint():
			return true
		if service.get("requires_checkpoint") is bool and service.get("requires_checkpoint"):
			return true
	var saves: Node = _session().get_node_or_null("MPSaves")
	if saves != null and (saves.saving() or saves.loading()):
		return true
	var travel: Node = _session().get_node_or_null("TravelCoordinator")
	return bool(_session().get("_group_reloading")) or (travel != null and travel.is_busy())

func _player(peer: int) -> Node3D:
	if peer == multiplayer.get_unique_id():
		return Util.Player() as Node3D
	if peer not in _session().peers_in_scene():
		return null
	return _session().get_remote_players().get(peer) as Node3D

func _dead(player: Node) -> bool:
	return bool(player.get("_dead")) if "_dead" in player else bool(player.is_dead())

func _gauze_count(player: Node) -> int:
	# The HUD item-count cache can lag a refund until its deferred rebuild.
	var count := 0
	for item in player.inventory_data.item_datas.values():
		if item.unique_name == ITEM:
			count += int(item.quantity)
	return count

func _pair_valid(rescuer: int, target: int) -> bool:
	var life = _session().get_node_or_null("PartyLife")
	if life != null and not life.can_rescue(target): return false
	var actor: Node3D = _player(rescuer)
	var victim: Node3D = _player(target)
	return rescuer != target and is_instance_valid(actor) and is_instance_valid(victim) \
		and not _dead(actor) and _dead(victim) and actor.global_position.distance_to(victim.global_position) <= RANGE

func request(target: int) -> void:
	if _session().get_node("PartyLife").is_dead(target):
		_notice("dead")
		return
	if not _online() or _request_pending or not _local.is_empty():
		return
	var player: Node = Util.Player()
	if not is_instance_valid(player) or _dead(player) or _blocked() or not _pair_valid(multiplayer.get_unique_id(), target):
		_notice("blocked")
		return
	if _gauze_count(player) < 1:
		_notice("item")
		return
	_request_serial += 1
	_request_pending = true
	_request_at = Time.get_ticks_msec()
	if multiplayer.is_server():
		_host_request(multiplayer.get_unique_id(), _request_serial, target, _scene())
	else:
		_request.rpc_id(1, _request_serial, target, _scene())

@rpc("any_peer", "call_remote", "reliable")
func _request(token: int, target: int, scene: String) -> void:
	if multiplayer.is_server():
		_host_request(multiplayer.get_remote_sender_id(), token, target, scene)

func _host_request(actor: int, token: int, target: int, scene: String) -> void:
	if _blocked() or scene == "" or scene != _scene() or not _pair_valid(actor, target):
		_send(actor, "_denied", [token, "blocked"])
		return
	for job in _jobs.values():
		if int(job.actor) == actor or int(job.target) == target:
			_send(actor, "_denied", [token, "occupied"])
			return
	_serial += 1
	var id: String = "%s:%d" % [_nonce, _serial]
	var now: int = Time.get_ticks_msec()
	_jobs[id] = {"actor": actor, "target": target, "scene": scene, "state": "channel",
		"started": now, "pulse": now, "position": _player(actor).global_position, "last_send": now}
	_send(actor, "_begin", [token, id, target, scene])

func _send(peer: int, method: StringName, args: Array) -> void:
	if peer == multiplayer.get_unique_id():
		callv(method, args)
	elif peer in multiplayer.get_peers():
		callv("rpc_id", [peer, method] + args)

@rpc("authority", "call_remote", "reliable")
func _denied(token: int, reason: String) -> void:
	if token == _request_serial:
		_request_pending = false
	_notice(reason)

@rpc("authority", "call_remote", "reliable")
func _begin(token: int, id: String, target: int, scene: String) -> void:
	if not id.begins_with(_nonce + ":") or not _request_pending or token != _request_serial or scene != _scene():
		_to_host_cancel(id)
		return
	_request_pending = false
	var player: Node3D = Util.Player()
	if not is_instance_valid(player) or _dead(player):
		_to_host_cancel(id)
		return
	_local = {"id": id, "target": target, "scene": scene, "health": player.get_health(),
		"position": player.global_position, "started": Time.get_ticks_msec(), "pulse": 0, "state": "channel", "last_query": 0}

func _local_valid() -> bool:
	if _local.is_empty() or _scene() != _local.scene or _blocked():
		return false
	var player: Node3D = Util.Player()
	if not is_instance_valid(player) or _dead(player):
		return false
	if player.get_health() < float(_local.health) - 0.001 or player.global_position.distance_to(_local.position) > MOVE_LIMIT:
		return false
	_local.health = player.get_health()
	return _pair_valid(multiplayer.get_unique_id(), int(_local.target))

func cancel_local() -> void:
	if _local.is_empty():
		return
	var id: String = _local.id
	_local.clear()
	_to_host_cancel(id)
	_notice("cancelled")

func _to_host_cancel(id: String) -> void:
	if not _online():
		return
	if multiplayer.is_server():
		_host_cancel(multiplayer.get_unique_id(), id)
	else:
		_cancel_request.rpc_id(1, id)

@rpc("any_peer", "call_remote", "reliable")
func _cancel_request(id: String) -> void:
	if multiplayer.is_server():
		_host_cancel(multiplayer.get_remote_sender_id(), id)

func _host_cancel(actor: int, id: String) -> void:
	if _jobs.has(id) and int(_jobs[id].actor) == actor and _jobs[id].state != "revive":
		_finish(id, false)

@rpc("any_peer", "call_remote", "unreliable_ordered")
func _pulse(id: String) -> void:
	if multiplayer.is_server():
		_host_pulse(multiplayer.get_remote_sender_id(), id)

func _host_pulse(actor: int, id: String) -> void:
	if _jobs.has(id) and int(_jobs[id].actor) == actor:
		_jobs[id].pulse = Time.get_ticks_msec()

func _job_valid(job: Dictionary) -> bool:
	if _scene() != job.scene or _blocked() or not _pair_valid(job.actor, job.target):
		return false
	return _player(job.actor).global_position.distance_to(job.position) <= MOVE_LIMIT + 0.15

func _tick_host(now: int) -> void:
	for id in _jobs.keys():
		if not _jobs.has(id):
			continue
		var job: Dictionary = _jobs[id]
		if job.state == "channel":
			if not _job_valid(job) or now - int(job.pulse) > PULSE_TIMEOUT_MS:
				_finish(id, false)
			elif now - int(job.started) >= RESCUE_MS:
				job.state = "pay"
				job.deadline = now + ACK_TIMEOUT_MS
				job.last_send = now
				_send(job.actor, "_consume", [id])
		else:
			if now >= int(job.deadline):
				# A missing ACK does not prove that a debit/revive did not happen.
				_mark_uncertain(id)
			elif now - int(job.last_send) >= RETRY_MS:
				job.last_send = now
				if job.state == "pay":
					_send(job.actor, "_consume", [id])
				elif job.state == "revive":
					_send(job.target, "_apply_revive", [id, int(job.actor), str(job.scene)])

@rpc("authority", "call_remote", "reliable")
func _consume(id: String) -> void:
	var ok: bool = _paid.has(id) and not _refunds.has(id) and not _resolved.has(id)
	if not _paid.has(id) and not _resolved.has(id):
		var player: Node = Util.Player()
		if not _local.is_empty() and _local.id == id and _local_valid():
			for uuid in player.inventory_data.item_datas.keys():
				var item: Resource = player.inventory_data.item_datas[uuid]
				if item.unique_name != ITEM:
					continue
				# Original gauze is non-stackable. Escrow the exact resource so
				# refund verification never relies on a delayed inventory label.
				_paid[id] = item
				player.inventory_data.clear_item_data(item, uuid)
				ok = true
				_local.state = "pay"
				break
	if multiplayer.is_server():
		_host_consumed(multiplayer.get_unique_id(), id, ok)
	else:
		_consumed.rpc_id(1, id, ok)

@rpc("any_peer", "call_remote", "reliable")
func _consumed(id: String, ok: bool) -> void:
	if multiplayer.is_server():
		_host_consumed(multiplayer.get_remote_sender_id(), id, ok)

func _host_consumed(actor: int, id: String, ok: bool) -> void:
	if not _jobs.has(id):
		# Re-acknowledgement must replay a successful outcome, not refund a
		# completed rescue. Unknown IDs can only be treated as cancelled.
		if ok:
			var prior: Dictionary = _host_outcomes.get(id, {})
			if _uncertain or bool(prior.get("uncertain", false)):
				_send(actor, "_checkpoint_required", [])
				return
			var succeeded: bool = not prior.is_empty() and int(prior.actor) == actor and bool(prior.get("success", false))
			_send(actor, "_outcome", [id, succeeded])
		return
	var job: Dictionary = _jobs[id]
	if int(job.actor) != actor or job.state != "pay":
		return
	if not ok or not _job_valid(job):
		_finish(id, false)
		return
	job.state = "revive"
	job.deadline = Time.get_ticks_msec() + ACK_TIMEOUT_MS
	job.last_send = Time.get_ticks_msec()
	_send(job.target, "_apply_revive", [id, actor, str(job.scene)])

@rpc("authority", "call_remote", "reliable")
func _apply_revive(id: String, rescuer: int, scene: String) -> void:
	if not id.begins_with(_nonce + ":") or _uncertain:
		return
	var ok: bool = _revived.has(id)
	if not ok:
		var player: Node = Util.Player()
		if not _blocked() and scene == _scene() and is_instance_valid(player) and _dead(player) and not _session().get_node("PartyLife").is_dead(multiplayer.get_unique_id()):
			_revived[id] = true
			_session()._revive_local(player)
			player.set_health(10)
			player.start_door_arrival_grace()
			var board: Node = _session().get_node_or_null("Scoreboard")
			if board != null:
				board.note_revived_by(rescuer)
			ok = true
	if multiplayer.is_server():
		_host_revived(multiplayer.get_unique_id(), id, ok)
	else:
		_revive_ack.rpc_id(1, id, ok)

@rpc("any_peer", "call_remote", "reliable")
func _revive_ack(id: String, ok: bool) -> void:
	if multiplayer.is_server():
		_host_revived(multiplayer.get_remote_sender_id(), id, ok)

func _host_revived(target: int, id: String, ok: bool) -> void:
	if _jobs.has(id) and int(_jobs[id].target) == target and _jobs[id].state == "revive":
		_finish(id, ok)

func _finish(id: String, success: bool) -> void:
	if not _jobs.has(id):
		return
	var actor: int = _jobs[id].actor
	_host_outcomes[id] = {"actor": actor, "success": success}
	_jobs.erase(id)
	_send(actor, "_outcome", [id, success])

@rpc("authority", "call_remote", "reliable")
func _outcome(id: String, success: bool) -> void:
	if _uncertain or not id.begins_with(_nonce + ":") or _resolved.has(id):
		return
	_resolved[id] = success
	if not success and _paid.has(id):
		_refunds[id] = _paid[id]
	if not _local.is_empty() and _local.id == id:
		_local.clear()
	_notice("success" if success else "cancelled")
	_try_refunds()

func _try_refunds() -> void:
	if _uncertain:
		return
	var player: Node = Util.Player()
	if not is_instance_valid(player) or not player.is_inside_tree():
		return
	for id in _refunds.keys():
		var item: Resource = _refunds[id]
		if player.inventory_data.can_pick_up_item_data(item) and player.inventory_data.pick_up_item_data(item):
			_refunds.erase(id)
	if not _refunds.is_empty():
		_notice("refund")

func _process(_delta: float) -> void:
	var now: int = Time.get_ticks_msec()
	var role: int = multiplayer.get_unique_id() if _online() else 0
	if role != _role:
		if _role != 0:
			# After host loss, a paid transaction may already have revived its
			# target. Keep it unresolved until the common checkpoint is restored.
			if not _local.is_empty() and _paid.has(str(_local.id)):
				_checkpoint_required()
			elif not _local.is_empty():
				_outcome(str(_local.id), false)
			_local.clear()
			_jobs.clear()
			_request_pending = false
		_role = role
		if role != 0 and multiplayer.is_server():
			_announce_epoch.rpc(_nonce)
	_try_refunds()
	if role == 0:
		return
	if _request_pending and now - _request_at > ACK_TIMEOUT_MS:
		_request_pending = false
		_notice("cancelled")
	if not _local.is_empty():
		if _local.state == "channel" and not _local_valid():
			cancel_local()
		elif _local.state == "channel":
			if now - int(_local.pulse) >= PULSE_MS:
				_local.pulse = now
				if multiplayer.is_server():
					_host_pulse(role, str(_local.id))
				else:
					_pulse.rpc_id(1, str(_local.id))
			_label.show()
			var left: float = maxf(0.0, float(RESCUE_MS - (now - int(_local.started))) / 1000.0)
			_label.text = ("救援中 %.1f 秒 · 请勿移动 · F7 取消\n成功消耗 1 份纱布；受伤会中断。" if _chinese() else "Rescuing: %.1f s · stay still · F7 cancels\nCosts 1 gauze on success; damage interrupts.") % left
		else:
			# The final outcome can lag after the host has retired its job. Replay
			# the debit receipt until the cached host outcome closes this escrow.
			if _paid.has(str(_local.id)) and now - int(_local.get("last_query", 0)) >= RETRY_MS:
				_local.last_query = now
				if multiplayer.is_server(): _host_consumed(role, str(_local.id), true)
				else: _consumed.rpc_id(1, str(_local.id), true)
			if not _local.is_empty():
				_label.show()
				_label.text = "正在完成救援……" if _chinese() else "Completing rescue..."
	if multiplayer.is_server():
		_tick_host(now)
	if _local.is_empty() and _notice_until > 0 and now >= _notice_until:
		_label.hide()
		_notice_until = 0

func _on_peer_disconnected(peer: int) -> void:
	if not _online() or not multiplayer.is_server():
		return
	for id in _jobs.keys():
		if not _jobs.has(id):
			continue
		if int(_jobs[id].actor) == peer or int(_jobs[id].target) == peer:
			if _jobs[id].state == "channel":
				_finish(id, false)
			else:
				_mark_uncertain(id)

func _input(event: InputEvent) -> void:
	if preload("res://scripts/coop/ui_input_guard.gd").text_entry_active(get_tree()): return
	if not _local.is_empty() and _local.state == "channel" and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F7:
		get_viewport().set_input_as_handled()
		cancel_local()

func _chinese() -> bool:
	return TranslationServer.get_locale().begins_with("zh")

func _notice(reason: String) -> void:
	var chinese: Dictionary = {"blocked": "暂时不能救援，请靠近倒地队友并等待存档/换场结束。", "item": "救援需要随身背包内的 1 份纱布。", "occupied": "已有队友正在救援此人。", "cancelled": "救援中断，未消耗纱布（已扣除的会退回）。", "success": "救援成功，消耗 1 份纱布。", "refund": "纱布等待退回，请腾出 2 格背包空间。"}
	var english: Dictionary = {"blocked": "Move close to a downed teammate; wait for saves/travel to finish.", "item": "Rescue requires 1 gauze in your carried inventory.", "occupied": "A teammate is already rescuing this player.", "cancelled": "Rescue cancelled. Any debited gauze is returned.", "success": "Rescue complete. Used 1 gauze.", "refund": "Gauze refund waiting: make two inventory slots available."}
	chinese["dead"] = "队友已死亡，纱布无法救起。请由存活队友在铜绿法阵存档归队。"
	english["dead"] = "This teammate has died. A survivor must save at a Verdigris circle to revive them."
	chinese["checkpoint"] = "救援结果尚未确认。请由房主让全队读取同一合作检查点；纱布与队友状态将一起恢复。"
	english["checkpoint"] = "Rescue outcome is unknown. The host must restore a shared checkpoint to recover items and player states together."
	_label.text = str((chinese if _chinese() else english).get(reason, reason))
	_label.show()
	_notice_until = Time.get_ticks_msec() + 4000
