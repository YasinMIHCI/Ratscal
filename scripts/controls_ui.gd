extends VBoxContainer
## The controls options (owner, 2026-10-19): mouse sensitivity, invert Y,
## and one button per action of Controls.ACTIONS — click it, press the new
## key (or mouse button), done; Escape cancels. Shared by the main menu's
## OPTIONS screen and the in-game overlay (key O), next to the sound tab.
## A pure view over the Controls autoload (saved in user://settings.cfg).

const UiStyle := preload("res://scripts/ui_style.gd")

var _slider: HSlider
var _slider_value: Label
var _invert: CheckBox
var _buttons: Dictionary = {}  # action -> Button
var _waiting := ""  # the action waiting for its new key ("" = none)


func _ready() -> void:
	add_theme_constant_override("separation", 8)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var label := UiStyle.body("Sensibilité de la souris", UiStyle.TEXT)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	label.custom_minimum_size.x = 250
	row.add_child(label)
	_slider = HSlider.new()
	_slider.name = "Sensitivity"
	_slider.min_value = Controls.SENSITIVITY_MIN
	_slider.max_value = Controls.SENSITIVITY_MAX
	_slider.step = 0.05
	_slider.focus_mode = Control.FOCUS_NONE
	_slider.custom_minimum_size = Vector2(220, 28)
	_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_slider.value_changed.connect(func(v): Controls.set_setting("sensitivity", v))
	row.add_child(_slider)
	_slider_value = UiStyle.body("", UiStyle.TEXT_DIM)
	_slider_value.custom_minimum_size.x = 64
	_slider_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(_slider_value)
	add_child(row)

	_invert = CheckBox.new()
	_invert.text = "Inverser l'axe vertical de la souris"
	_invert.focus_mode = Control.FOCUS_NONE
	_invert.add_theme_color_override("font_color", UiStyle.TEXT)
	_invert.toggled.connect(func(on): Controls.set_setting("invert_y", on))
	add_child(_invert)
	add_child(HSeparator.new())

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 250)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 6)
	scroll.add_child(grid)
	for spec in Controls.ACTIONS:
		var action: String = spec[0]
		var name_label := UiStyle.body(spec[1], UiStyle.TEXT, 24)
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(name_label)
		var b := Button.new()
		b.name = "Bind_" + action
		b.custom_minimum_size = Vector2(190, 34)
		b.focus_mode = Control.FOCUS_NONE
		UiStyle.style_button(b, UiStyle.TEAL)
		b.pressed.connect(_start_waiting.bind(action))
		grid.add_child(b)
		_buttons[action] = b

	var reset := Button.new()
	reset.text = "Commandes par défaut"
	reset.focus_mode = Control.FOCUS_NONE
	reset.custom_minimum_size.y = 36
	UiStyle.style_button(reset, UiStyle.TEXT_DIM)
	reset.pressed.connect(func(): _waiting = ""; Controls.reset_defaults())
	add_child(reset)

	Controls.changed.connect(_refresh)
	_refresh()


func is_waiting() -> bool:
	return _waiting != ""


func _start_waiting(action: String) -> void:
	_waiting = action
	_refresh()


## The next key / mouse button pressed becomes the action's binding.
## _input: before the options window's own O / Escape handling (a child
## gets input first), so binding O or cancelling with Escape doesn't also
## close the window.
func _input(event: InputEvent) -> void:
	if _waiting == "" or not is_visible_in_tree():
		return
	if not event.is_pressed() or event.is_echo():
		return
	if event is InputEventKey:
		if event.keycode == KEY_ESCAPE:
			_waiting = ""
			_refresh()
		else:
			var action := _waiting
			_waiting = ""
			Controls.rebind(action, event)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton:
		var action := _waiting
		_waiting = ""
		Controls.rebind(action, event)
		get_viewport().set_input_as_handled()


func _refresh() -> void:
	_slider.set_value_no_signal(float(Controls.settings["sensitivity"]))
	_slider_value.text = ("%.2fx" % float(Controls.settings["sensitivity"])).replace(".", ",")
	_invert.set_pressed_no_signal(Controls.invert_y())
	for action in _buttons:
		_buttons[action].text = "Appuyez..." if action == _waiting else Controls.key_name(action)
