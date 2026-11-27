class_name EventMessage
extends Event

@export var message_code: String
@export var messages: Array[String]
@export var simple_message: bool = false
@export var choice_names: Array[String] = ["Yes", "No"]
@export var choice_events: Array[Event]
@export var event_message_end: Event

func custom_activate():
	var presenter = get_node_or_null("/root/MPSession/TutorialPresenter")
	if presenter != null and presenter.share_event(self): return
	if simple_message:
		var key := ("msg_" + message_code) if not message_code.is_empty() else messages[0]
		Util.simple_message(L10n.tr_msg(key))
	else:
		var num_choices = 0
		for event in choice_events:
			if event != null:
				num_choices += 1
		var translated_messages: Array[String] = []
		for i in range(messages.size()):
			var key := ("msg_" + message_code + "_" + str(i)) if not message_code.is_empty() else messages[i]
			translated_messages.append(L10n.tr_msg(key))
		var translated_choices: Array[String] = []
		for c in choice_names:
			translated_choices.append(L10n.tr_msg(c))
		Util.multiple_messages(translated_messages, num_choices > 0, choice_events, translated_choices, event_message_end)
	_tag_queued_message()

func _tag_queued_message() -> void:
	# Provenance only. The journal waits until this message is actually displayed.
	# No choice_events/callbacks are copied into the journal or sent over the network.
	if not is_inside_tree():
		return
	var journal := get_tree().root.get_node_or_null("CoopNarrativeJournal")
	var p = Util.Player()
	if journal == null or p == null or p.hud == null or p.hud.message_queue.is_empty():
		return
	var scene := get_tree().current_scene
	var scope := "shared" if message_code in journal.PUBLIC_MESSAGE_CODES else "private"
	if get_meta("coop_journal_private", false):
		scope = "private"
	p.hud.message_queue.back().set_meta(&"coop_journal_source", {
		"kind": "event", "source": str(get_path()), "scene": scene.scene_file_path if scene else "",
		"code": message_code, "scope": scope,
	})
