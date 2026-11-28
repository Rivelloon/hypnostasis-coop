extends Node3D

enum IdleAnim{
	DEFAULT, 
	SIT, 
	SIT2, 
	SIT_DEAD, 
	SIT_DEAD2, 
	DRINKING, 
}

@export var masks: Node3D
@export var anim_player: AnimationPlayer
@export var idle_anim: IdleAnim
@export var gender: int
@export var heads: Array[Node3D]
@export var torsos: Array[Node3D]
@export var dialogue_option: String
@export var fixed_scale: bool = false
@export var use_covered_mask: bool = false
@export var covered_mask: Node3D
@export var no_mask: bool = false
@export var headless: bool = false

var stateless = false
var _scarab_shots_given: int = 0
var _scarab_challenge_completed: bool = false
var event_scarab_drink_prompt: EventEmit
var event_scarab_drink_yes: EventEmit
var event_scarab_decline: EventEmit
var event_scarab_give_reward: EventEmit
var event_drink_beer: EventEmit
var event_drink_champagne: EventEmit
var event_drink_whiskey: EventEmit
var event_drink_wine: EventEmit

var _gamble_wins_this_match: int = 0
var _gamble_losses_this_match: int = 0
var _gamble_hit_count: int = 0
var _gamble_prize_given: bool = false
const _SOUND_BOTTLE_BREAK: AudioStream = preload("res://sounds/props/glass_bottle_break1.wav")
var event_gamble_prompt: EventEmit
var event_gamble_yes: EventEmit
var event_gamble_no: EventEmit
var event_gamble_deal_yes: EventEmit
var event_gamble_deal_no: EventEmit
var event_gamble_rock: EventEmit
var event_gamble_paper: EventEmit
var event_gamble_scissors: EventEmit

func _ready():
	add_to_group("Persist")
	var i
	if no_mask:
		for j in masks.get_children().size():
			masks.get_child(j).hide()
	elif use_covered_mask and covered_mask != null:
		for j in masks.get_children().size():
			var mask = masks.get_child(j)
			mask.visible = mask == covered_mask
	else:
		var mask_pool: Array[Node3D] = []
		for j in masks.get_children().size():
			var mask = masks.get_child(j)
			if mask == covered_mask:
				mask.hide()
			else:
				mask_pool.append(mask)
		i = randi_range(0, mask_pool.size() - 1)
		for j in mask_pool.size():
			if j == i:
				mask_pool[j].show()
			else:
				mask_pool[j].hide()

	if headless:
		for j in heads.size():
			heads[j].hide()
		$StaticBody3D._disabled = true
	else:
		i = randi_range(0, heads.size() - 1)
		for j in heads.size():
			var head = heads[j]
			if j == i:
				head.show()
			else:
				head.hide()
	if !fixed_scale:
		scale = Util.vector3_rand(0.95, 1.05)

	i = randi_range(0, torsos.size() - 1)
	for j in torsos.size():
		var torso = torsos[j]
		if j == i:
			torso.show()
		else:
			torso.hide()

	if gender == 0:
		_set_idle_anim(idle_anim)
	else:
		anim_player.play("female_idle1")

	event_scarab_drink_prompt = EventEmit.new()
	event_scarab_drink_prompt.target = self
	event_scarab_drink_prompt.emit_string = "scarab_drink_prompt"

	event_scarab_drink_yes = EventEmit.new()
	event_scarab_drink_yes.target = self
	event_scarab_drink_yes.emit_string = "scarab_drink_yes"

	event_scarab_decline = EventEmit.new()
	event_scarab_decline.target = self
	event_scarab_decline.emit_string = "scarab_decline"

	event_scarab_give_reward = EventEmit.new()
	event_scarab_give_reward.target = self
	event_scarab_give_reward.emit_string = "scarab_give_reward"

	event_drink_beer = EventEmit.new()
	event_drink_beer.target = self
	event_drink_beer.emit_string = "drink_beer"

	event_drink_champagne = EventEmit.new()
	event_drink_champagne.target = self
	event_drink_champagne.emit_string = "drink_champagne"

	event_drink_whiskey = EventEmit.new()
	event_drink_whiskey.target = self
	event_drink_whiskey.emit_string = "drink_whiskey"

	event_drink_wine = EventEmit.new()
	event_drink_wine.target = self
	event_drink_wine.emit_string = "drink_wine"

	event_gamble_prompt = EventEmit.new()
	event_gamble_prompt.target = self
	event_gamble_prompt.emit_string = "gamble_prompt"

	event_gamble_yes = EventEmit.new()
	event_gamble_yes.target = self
	event_gamble_yes.emit_string = "gamble_yes"

	event_gamble_no = EventEmit.new()
	event_gamble_no.target = self
	event_gamble_no.emit_string = "gamble_no"

	event_gamble_deal_yes = EventEmit.new()
	event_gamble_deal_yes.target = self
	event_gamble_deal_yes.emit_string = "gamble_deal_yes"

	event_gamble_deal_no = EventEmit.new()
	event_gamble_deal_no.target = self
	event_gamble_deal_no.emit_string = "gamble_deal_no"

	event_gamble_rock = EventEmit.new()
	event_gamble_rock.target = self
	event_gamble_rock.emit_string = "gamble_rock"

	event_gamble_paper = EventEmit.new()
	event_gamble_paper.target = self
	event_gamble_paper.emit_string = "gamble_paper"

	event_gamble_scissors = EventEmit.new()
	event_gamble_scissors.target = self
	event_gamble_scissors.emit_string = "gamble_scissors"

func _set_idle_anim(value: IdleAnim) -> void :
	if gender == 1:
		return
	if anim_player == null:
		return
	match value:
		IdleAnim.SIT:
			anim_player.play("sitting3")
		IdleAnim.SIT2:
			anim_player.play("sitting4")
		IdleAnim.SIT_DEAD:
			anim_player.play("sitting_dead")
			Util.disable($StaticBody3D)
		IdleAnim.SIT_DEAD2:
			anim_player.play("sitting_dead2")
			Util.disable($StaticBody3D)
		IdleAnim.DRINKING:
			anim_player.play("drinking")
		_:
			var i = randi_range(1, 2)
			anim_player.play("idle" + str(i))

func _get_idle_anim() -> IdleAnim:
	return idle_anim


func emit(s: String):
	match s:
		"talk":
			if Util.get_simple_filename(Util.World()) == "venue1_chapel":
				var seq_data = Util.World().get_node("SequenceChapel")
				if seq_data._in_trial:
					Util.multiple_messages(["..."])
					return
			match dialogue_option:
				"1":
					Util.multiple_messages(["To be frank,", "..", "I couldn't really see a damn thing."])
				"2":
					Util.multiple_messages(["...", "I am feeling a bit dizzy.", "I probably had too much wine..."])
				"3":
					Util.multiple_messages(["I am looking forward to the main event.", "I heard it will be spectacular."])
				"4":
					Util.multiple_messages(["They have a really good selection of alcohol here,", "You should really try them all.", "My favorite is the whisky."])
				"5":
					Util.multiple_messages(["I don't really remember why I am here.", "Do you?"])
				"6":
					Util.multiple_messages(["Hey,", "...", "Fuck off."])
				"7":
					Util.multiple_messages([
						"Sometimes I wish I could fall asleep.", 
						"And I would wake up as a kid.", 
					])
				"8":
					Util.multiple_messages([
						"In my dreams,", 
						"I can relive my life.", 
						"It makes you want to go back.", 
					])
				"9":
					Util.multiple_messages([
						"What are you looking at?"
					])
				"10":
					Util.multiple_messages([
						"You are a really funny guy.", 
						"...", 
						"What? You have a problem?", 
					])
				"11":
					Util.multiple_messages([
						"You need to relax.", 
						"You look too tense.", 
					])
				"12":
					Util.multiple_messages(
						["You look a bit out of place don't you?"], 
					)
				"13":
					Util.multiple_messages(
						["What did you expect?", "Nothing will change,", "No matter what you do."]
					)
				"14":
					Util.multiple_messages(
						["This place freaks me out."]
					)
				"15":
					Util.multiple_messages(
						["I know the owner of this place.", "He's a real piece of work."]
					)
				"16":
					Util.multiple_messages(
						["Nice to meet you.", "I didn't know they sent you an invitation."]
					)
				"17":
					Util.multiple_messages(
						["Leave me alone."]
					)
				"18":
					Util.multiple_messages(
						["What are you drinking?"], 
						true, 
						[event_drink_beer, event_drink_champagne, event_drink_whiskey, event_drink_wine], 
						[L10n.tr_msg("Beer"), L10n.tr_msg("Champagne"), L10n.tr_msg("Whiskey"), L10n.tr_msg("Wine")]
					)
				"19":
					Util.multiple_messages(
						["Hey you wanna gamble?"], 
						true, 
						[event_gamble_yes, event_gamble_no], 
						[L10n.tr_msg("Yes"), L10n.tr_msg("No")]
					)
				"20":
					Util.multiple_messages([
						"I am pretty sure the mannequin in the library just talked to me.", 
						"NPC_MASKED_INSANE", 
					])
				"group1":
					Util.multiple_messages(
						["They are not interested in involving you in the conversation."]
					)
				"group2":
					Util.multiple_messages(
						["They are talking about something in secret."]
					)
				"group3":
					Util.multiple_messages(
						["They are talking about things you are not interested in."]
					)
				"group4":
					Util.multiple_messages(
						["They are talking about intricate topics."]
					)
				"group5":
					Util.multiple_messages(
						["They are staring at something in silence."]
					)
				"group6":
					Util.multiple_messages(
						["They are having a heated argument."]
					)
				"drinker1":
					Util.multiple_messages([
						"There was some rain that day.", 
						"I think it was a Saturday.", 
						"The weather feels a bit cold,", 
						"but not to the point of freezing.", 
						"Everything is becoming more vibrant and hopeful."
					])
				"drinker2":
					Util.multiple_messages([
						"He was having a walk in the forest.", 
						"The forest was lush and beautiful.", 
						"There are maple trees everywhere.", 
					])
				"drinker3":
					Util.multiple_messages([
						"He heard something move in the distance.", 
						"It turned out to be a few rabbits.", 
						"They are staring at him in the distance.", 
					])
				"drinker4":
					Util.multiple_messages([
						"There was a faint scent of lavender.", 
					])
				"drinker5":
					Util.multiple_messages([
						"He tried to approach the animals,", 
						"But they noticed him and left swiftly.", 
						"They left something on the ground,", 
						"It was a photo of a family.", 
					])
				"scarab_challenge":
					if _scarab_challenge_completed:
						Util.multiple_messages(["You really like drinking huh?"])
					else:
						Util.multiple_messages(
							["NPC_MASKED_SCARAB_OFFER", 
							"If you can drink three shots, I will give it to you."], 
							true, 
							[event_scarab_drink_prompt, event_scarab_decline], 
							[L10n.tr_msg("Yes"), L10n.tr_msg("No")]
						)
				_:
					Util.multiple_messages(["..."])
		"scarab_drink_prompt":
			Util.multiple_messages(
				["Drink the shot?"], 
				true, 
				[event_scarab_drink_yes, event_scarab_decline], 
				[L10n.tr_msg("Yes"), L10n.tr_msg("No")]
			)
		"scarab_drink_yes":
			_scarab_shots_given += 1
			match _scarab_shots_given:
				1:
					Util.multiple_messages(
						["You drank the first shot.", "It felt pretty good.", "Drink the shot?"], 
						true, 
						[event_scarab_drink_yes, event_scarab_decline], 
						[L10n.tr_msg("Yes"), L10n.tr_msg("No")]
					)
				2:
					Util.multiple_messages(
						["You drank the second shot.", "That felt good too.", "You wonder if you are drinking too much.", "Drink the shot?"], 
						true, 
						[event_scarab_drink_yes, event_scarab_decline], 
						[L10n.tr_msg("Yes"), L10n.tr_msg("No")]
					)
				_:
					_scarab_shots_given = 0
					_scarab_challenge_completed = true
					Util.multiple_messages(
						["You drank the third shot.", "Nothing matters now anyway.", "NPC_MASKED_SCARAB_REWARD"], 
						false, [], [], event_scarab_give_reward
					)
		"scarab_decline":
			_scarab_shots_given = 0
			Util.multiple_messages(["Suit yourself."])
		"scarab_give_reward":
			_coop_scarab_reward("challenge")
		"drink_beer", "drink_champagne", "drink_wine":
			Util.multiple_messages(["That's LAME!!!!!!", "Stop drinking that shit!!!"])
		"drink_whiskey":
			Util.multiple_messages(["Good."])
		"gamble_no", "gamble_deal_no":
			Util.multiple_messages(["Suit yourself."])
		"gamble_yes":
			Util.multiple_messages(
				["Simple. Rock-Paper-Scissors. Best of three.", 
				"Win two rounds, you get a prize.", 
				"However, if you lose a round,", 
				"I will smack you with a fucking bottle!!!!", 
				"We have a deal?"], 
				true, 
				[event_gamble_deal_yes, event_gamble_deal_no], 
				[L10n.tr_msg("Yes"), L10n.tr_msg("No")]
			)
		"gamble_deal_yes":
			_gamble_wins_this_match = 0
			_gamble_losses_this_match = 0
			Util.multiple_messages(
				["Rock. Paper. Scissors. Go!"], 
				true, 
				[event_gamble_rock, event_gamble_paper, event_gamble_scissors], 
				[L10n.tr_msg("Rock"), L10n.tr_msg("Paper"), L10n.tr_msg("Scissors")]
			)
		"gamble_rock":
			_gamble_resolve_round(0)
		"gamble_paper":
			_gamble_resolve_round(1)
		"gamble_scissors":
			_gamble_resolve_round(2)

func _gamble_resolve_round(player_choice: int) -> void :
	var npc_choice = randi_range(0, 2)
	if player_choice == npc_choice:
		Util.multiple_messages(
			["Tie. Go again."], 
			true, 
			[event_gamble_rock, event_gamble_paper, event_gamble_scissors], 
			[L10n.tr_msg("Rock"), L10n.tr_msg("Paper"), L10n.tr_msg("Scissors")]
		)
		return
	var player_won = (player_choice == 0 and npc_choice == 2) or (player_choice == 1 and npc_choice == 0) or (player_choice == 2 and npc_choice == 1)
	var result_lines: Array[String] = []
	if player_won:
		_gamble_wins_this_match += 1
		result_lines.append("Hmph. Beginner's luck.")
	else:
		_gamble_losses_this_match += 1
		result_lines.append_array(_gamble_smack_player())
	if _gamble_wins_this_match < 2 and _gamble_losses_this_match < 2:
		result_lines.append("Rock. Paper. Scissors. Go!")
		Util.multiple_messages(
			result_lines, 
			true, 
			[event_gamble_rock, event_gamble_paper, event_gamble_scissors], 
			[L10n.tr_msg("Rock"), L10n.tr_msg("Paper"), L10n.tr_msg("Scissors")]
		)
		return
	var won_match = _gamble_wins_this_match >= 2
	_gamble_wins_this_match = 0
	_gamble_losses_this_match = 0
	if won_match:
		if _gamble_prize_given:
			result_lines.append("Damn, you actually won again.")
			result_lines.append("Too bad you already got your prize.")
		else:
			_gamble_prize_given = true
			_coop_scarab_reward("gamble")
			result_lines.append("Damn... you actually won.")
			result_lines.append("NPC_MASKED_GAMBLE_REWARD")
	else:
		result_lines.append("Guess you don't get anything this time.")
	Util.multiple_messages(result_lines)

func _gamble_smack_player() -> Array[String]:
	if _gamble_hit_count >= 4:
		return ["Lucky for you, I'm out of bottles."]
	_gamble_hit_count += 1
	Util.play_sound(_SOUND_BOTTLE_BREAK, global_position)
	Util.Player().take_damage(10, 1, G.DamageType.BLUNT)
	if _gamble_hit_count == 4:
		return ["Damn I am running out of bottles.", "You really suck at this man."]
	return ["Ha! Take that!"]

func save_vars(node_data):
	node_data["_scarab_challenge_completed"] = _scarab_challenge_completed
	node_data["_gamble_hit_count"] = _gamble_hit_count
	node_data["_gamble_prize_given"] = _gamble_prize_given

func load_vars(node_data):
	_scarab_challenge_completed = node_data.get("_scarab_challenge_completed", false)
	_gamble_hit_count = node_data.get("_gamble_hit_count", 0)
	_gamble_prize_given = node_data.get("_gamble_prize_given", false)

func _coop_scarab_reward(reward_tag: String) -> void:
	var claims=get_node_or_null("/root/MPSession/CampaignItems")
	if claims!=null and claims.online(): claims.scripted_reward(self,"scarab",1,Callable(),reward_tag)
	else: Util.Player().give_item("scarab")
