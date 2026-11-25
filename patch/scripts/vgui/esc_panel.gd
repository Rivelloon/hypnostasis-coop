extends Control

var _seed_edit: LineEdit = null

func _make_seed_edit() -> void :
	_seed_edit = LineEdit.new()
	_seed_edit.editable = false
	_seed_edit.context_menu_enabled = false
	_seed_edit.selecting_enabled = true
	_seed_edit.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_seed_edit.add_theme_font_override("font", load("res://resources/fonts/ModernDOS9x16.ttf"))
	_seed_edit.add_theme_font_size_override("font_size", 28)
	_seed_edit.add_theme_color_override("font_color", Color(0.55, 0.55, 0.55, 1))
	_seed_edit.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	_seed_edit.add_theme_stylebox_override("read_only", StyleBoxEmpty.new())
	_seed_edit.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_seed_edit.anchor_left = 1.0
	_seed_edit.anchor_right = 1.0
	_seed_edit.anchor_top = 0.0
	_seed_edit.anchor_bottom = 0.0
	_seed_edit.offset_left = -650.0
	_seed_edit.offset_top = 140.0
	_seed_edit.offset_right = -100.0
	_seed_edit.offset_bottom = 175.0
	_seed_edit.grow_horizontal = 0
	_seed_edit.visible = false
	add_child(_seed_edit)

func _notification(what: int) -> void :
	if what == NOTIFICATION_READY:
		_make_seed_edit()
		L10n.apply_ui_font(self)
	elif what == NOTIFICATION_VISIBILITY_CHANGED and visible:
		L10n.apply_ui_font(self)
		var diff_name: = ""
		match Util.difficulty():
			G.Difficulty.NORMAL: diff_name = tr("Normal")
			G.Difficulty.HARD: diff_name = tr("Hard")
			G.Difficulty.CHAOS: diff_name = tr("Chaos")
		difficulty_label.text = tr("DIFFICULTY_DISPLAY") % diff_name
		var is_chaos: bool = Util.difficulty() == G.Difficulty.CHAOS
		if _seed_edit:
			_seed_edit.visible = is_chaos
			if is_chaos:
				_seed_edit.text = "Seed: " + str(Util.Seed())

func _input(event: InputEvent) -> void :
	if not visible:
		return

	if $"Console".visible:
		if event.is_action_pressed("console") or event.is_action_pressed("esc") or event.is_action_pressed("ui_cancel"):
			$"Console".hide()
			hide()
			if not Util.Player().should_enable_mouse():
				Cursor.set_mode(Cursor.MODE_CAPTURED)
			Util.timer_absolute(self, 0.1, func(): preload("res://scripts/coop/recovery_panel.gd").resume_menu_if_allowed(self))
	else:
		if visible and event.is_action_pressed("esc"):
			hide()
			if not Util.Player().should_enable_mouse():
				Cursor.set_mode(Cursor.MODE_CAPTURED)
			Util.timer_absolute(self, 0.1, func(): preload("res://scripts/coop/recovery_panel.gd").resume_menu_if_allowed(self))
			return
		if event.is_action_pressed("console"):
			$"Console".show()
			return
		if Util.is_joypad_nav_event(event) and get_viewport().gui_get_focus_owner() == null:
			labels[0].grab_focus()
			if event.is_action_pressed("ui_accept"):
				labels[0]._on_click()

@onready var labels: Array[Label] = [
	$MarginContainer / VBoxContainer / Label, $MarginContainer / VBoxContainer / Label5, $MarginContainer / VBoxContainer / Label2, $MarginContainer / VBoxContainer / Label3, $MarginContainer / VBoxContainer / Label4
]
@onready var difficulty_label: Label = $DifficultyLabel
@onready var line_edit: LineEdit = $Console / VSplitContainer / PanelContainer / MarginContainer / VBoxContainer / PanelContainer2 / MarginContainer / HBoxContainer / LineEdit
@onready var console_text: RichTextLabel = $Console / VSplitContainer / PanelContainer / MarginContainer / VBoxContainer / PanelContainer / MarginContainer / RichTextLabel
@onready var submit_btn: Button = $Console / VSplitContainer / PanelContainer / MarginContainer / VBoxContainer / PanelContainer2 / MarginContainer / HBoxContainer / Submit

func update_scaling(scaling_factor):
	for label in labels:
		label.add_theme_font_size_override("font_size", 40 * scaling_factor)
	difficulty_label.add_theme_font_size_override("font_size", 28 * scaling_factor)
	difficulty_label.offset_top = 100 * scaling_factor
	difficulty_label.offset_right = -100 * scaling_factor
	difficulty_label.offset_left = -300 * scaling_factor
	if _seed_edit:
		_seed_edit.add_theme_font_size_override("font_size", 28 * scaling_factor)
		_seed_edit.offset_top = 140 * scaling_factor
		_seed_edit.offset_right = -100 * scaling_factor
		_seed_edit.offset_left = -650 * scaling_factor
		_seed_edit.offset_bottom = 175 * scaling_factor
	line_edit.add_theme_font_size_override("font_size", 25 * scaling_factor)
	console_text.add_theme_font_size_override("normal_font_size", 25 * scaling_factor)
	submit_btn.add_theme_font_size_override("font_size", 25 * scaling_factor)
	$MarginContainer / VBoxContainer.add_theme_constant_override("v_separation", 20 * scaling_factor)
	$OptionsPanel.scale = Vector2(1.0, 1.0) * scaling_factor
	$MarginContainer.add_theme_constant_override("margin_left", 100 * scaling_factor)
	$MarginContainer.add_theme_constant_override("margin_bottom", 100 * scaling_factor)
	$Console.update_scaling(scaling_factor)
