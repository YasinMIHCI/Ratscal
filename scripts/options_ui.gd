extends VBoxContainer
## The sound options, one block shared by the main menu (OPTIONS screen) and
## the in-game overlay (options_overlay.gd, key O). A pure view over
## AudioManager.settings: every change goes through AudioManager.set_setting()
## (applied at once, saved to user://settings.cfg when the slider stops).

const UiStyle := preload("res://scripts/ui_style.gd")

const SLIDERS := [
	["master", "Volume général"],
	["music", "Musique"],
	["sfx", "Effets et interface"],
	["ambience", "Ambiance"],
	["voice", "Voix des joueurs"],
]
const TOGGLES := [
	["phone_filter", "Voix filtrées « ligne téléphonique »"],
	["music_in_minigames", "Musique pendant les mini-jeux"],
	["mute_unfocused", "Couper le son quand le jeu est en arrière-plan"],
]

var _sliders: Dictionary = {}  # key -> HSlider


## The whole options block: a "Son" tab (this script) and a "Commandes" tab
## (controls_ui.gd). Used by main.gd's OPTIONS screen and the in-game
## overlay (options_overlay.gd).
static func make_tabs() -> TabContainer:
	var tabs := TabContainer.new()
	tabs.name = "OptionsTabs"
	tabs.focus_mode = Control.FOCUS_NONE
	tabs.add_theme_font_size_override("font_size", 28)
	var sound := VBoxContainer.new()
	sound.name = "Son"
	sound.set_script(load("res://scripts/options_ui.gd"))
	tabs.add_child(sound)
	var controls := VBoxContainer.new()
	controls.name = "Commandes"
	controls.set_script(load("res://scripts/controls_ui.gd"))
	tabs.add_child(controls)
	tabs.add_child(_display_tab())
	return tabs


## "Affichage": fullscreen / windowed (WindowMode, same as its key).
static func _display_tab() -> VBoxContainer:
	var box := VBoxContainer.new()
	box.name = "Affichage"
	box.add_theme_constant_override("separation", 10)
	var full := CheckBox.new()
	full.name = "Fullscreen"
	full.focus_mode = Control.FOCUS_NONE
	full.add_theme_color_override("font_color", UiStyle.TEXT)
	var refresh := func() -> void:
		var mode := full.get_window().mode if full.is_inside_tree() else Window.MODE_WINDOWED
		full.set_pressed_no_signal(mode == Window.MODE_FULLSCREEN or mode == Window.MODE_EXCLUSIVE_FULLSCREEN)
		full.text = "Plein écran  [%s]" % Controls.key_name("fullscreen")
	full.toggled.connect(func(on: bool) -> void:
		if on:
			full.get_window().mode = Window.MODE_FULLSCREEN
		else:
			WindowMode.force_windowed())
	full.visibility_changed.connect(refresh)
	full.ready.connect(refresh)
	box.add_child(full)
	box.add_child(HSeparator.new())

	# Field of view (VideoSettings: applied live to the player's camera).
	var fov_row := HBoxContainer.new()
	fov_row.add_theme_constant_override("separation", 12)
	var fov_label := UiStyle.body("Champ de vision", UiStyle.TEXT)
	fov_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	fov_label.custom_minimum_size.x = 250
	fov_row.add_child(fov_label)
	var fov := HSlider.new()
	fov.name = "Fov"
	fov.min_value = VideoSettings.FOV_MIN
	fov.max_value = VideoSettings.FOV_MAX
	fov.step = 1.0
	fov.focus_mode = Control.FOCUS_NONE
	fov.custom_minimum_size = Vector2(220, 28)
	fov.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	fov_row.add_child(fov)
	var fov_value := UiStyle.body("", UiStyle.TEXT_DIM)
	fov_value.custom_minimum_size.x = 64
	fov_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	fov_row.add_child(fov_value)
	fov.value_changed.connect(func(v: float) -> void: VideoSettings.set_setting("fov", v))
	box.add_child(fov_row)

	# The size of every menu and HUD. Applied when the slider is let go: it
	# would move under the mouse otherwise.
	var ui_row := HBoxContainer.new()
	ui_row.add_theme_constant_override("separation", 12)
	var ui_label := UiStyle.body("Taille de l'interface", UiStyle.TEXT)
	ui_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	ui_label.custom_minimum_size.x = 250
	ui_row.add_child(ui_label)
	var ui_size := HSlider.new()
	ui_size.name = "UiScale"
	ui_size.min_value = VideoSettings.UI_SCALE_MIN
	ui_size.max_value = VideoSettings.UI_SCALE_MAX
	ui_size.step = 0.05
	ui_size.scrollable = false  # the wheel would move it without applying it
	ui_size.focus_mode = Control.FOCUS_NONE
	ui_size.custom_minimum_size = Vector2(220, 28)
	ui_size.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ui_row.add_child(ui_size)
	var ui_value := UiStyle.body("", UiStyle.TEXT_DIM)
	ui_value.custom_minimum_size.x = 64
	ui_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ui_row.add_child(ui_value)
	ui_size.value_changed.connect(func(v: float) -> void: ui_value.text = "%d %%" % roundi(v * 100.0))
	ui_size.drag_ended.connect(func(_changed: bool) -> void: VideoSettings.set_setting("ui_scale", ui_size.value))
	box.add_child(ui_row)

	var checks := {}
	for row in [
		["grain", "Grain de pellicule"],
		["vignette", "Vignette (coins sombres)"],
		["glow", "Halo lumineux (plus rapide sans)"],
		["shadows", "Ombres de la lampe (plus rapide sans)"],
		["vsync", "Synchronisation verticale"],
		["screen_shake", "Tremblements de l'écran"],
		["flashes", "Flashs de couleur"],
		["head_bob", "Balancement de la tête en marchant"],
	]:
		var check := CheckBox.new()
		check.name = "Video_" + row[0]
		check.text = row[1]
		check.focus_mode = Control.FOCUS_NONE
		check.add_theme_color_override("font_color", UiStyle.TEXT)
		var key: String = row[0]
		check.toggled.connect(func(on: bool) -> void: VideoSettings.set_setting(key, on))
		box.add_child(check)
		checks[key] = check

	var fps_row := HBoxContainer.new()
	fps_row.add_theme_constant_override("separation", 12)
	var fps_label := UiStyle.body("Images par seconde (max)", UiStyle.TEXT)
	fps_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	fps_label.custom_minimum_size.x = 250
	fps_row.add_child(fps_label)
	var fps := OptionButton.new()
	fps.name = "MaxFps"
	fps.focus_mode = Control.FOCUS_NONE
	fps.custom_minimum_size = Vector2(220, 32)
	for choice in VideoSettings.FPS_CHOICES:
		fps.add_item("Illimité" if choice == 0 else "%d" % choice)
		fps.set_item_metadata(fps.item_count - 1, choice)
	fps.item_selected.connect(func(i: int) -> void: VideoSettings.set_setting("max_fps", fps.get_item_metadata(i)))
	fps_row.add_child(fps)
	box.add_child(fps_row)

	var reset := Button.new()
	reset.text = "Valeurs par défaut"
	reset.focus_mode = Control.FOCUS_NONE
	reset.custom_minimum_size.y = 36
	UiStyle.style_button(reset, UiStyle.TEXT_DIM)
	reset.pressed.connect(VideoSettings.reset_settings)
	box.add_child(reset)

	var refresh_video := func() -> void:
		fov.set_value_no_signal(VideoSettings.fov())
		fov_value.text = "%d°" % roundi(VideoSettings.fov())
		ui_size.set_value_no_signal(float(VideoSettings.settings["ui_scale"]))
		ui_value.text = "%d %%" % roundi(ui_size.value * 100.0)
		for k in checks:
			checks[k].set_pressed_no_signal(bool(VideoSettings.settings[k]))
		for i in fps.item_count:
			if fps.get_item_metadata(i) == int(VideoSettings.settings["max_fps"]):
				fps.select(i)
	VideoSettings.changed.connect(refresh_video)
	box.tree_exiting.connect(func() -> void: VideoSettings.changed.disconnect(refresh_video))
	refresh_video.call()
	return box

var _values: Dictionary = {}  # key -> Label ("80 %")
var _toggles: Dictionary = {}  # key -> CheckBox


func _ready() -> void:
	add_theme_constant_override("separation", 8)
	# The devices: speakers / headphones, and the microphone.
	_add_device("output_device", "Sortie (haut-parleurs)", AudioServer.get_output_device_list())
	_add_device("input_device", "Entrée (micro)", AudioServer.get_input_device_list())
	_add_mic_meter()
	add_child(HSeparator.new())
	for row in SLIDERS:
		_add_slider(row[0], row[1])
	add_child(HSeparator.new())
	for row in TOGGLES:
		var box := CheckBox.new()
		box.text = row[1]
		box.focus_mode = Control.FOCUS_NONE
		box.add_theme_color_override("font_color", UiStyle.TEXT)
		box.toggled.connect(func(on): AudioManager.set_setting(row[0], on))
		add_child(box)
		_toggles[row[0]] = box
	var reset := Button.new()
	reset.text = "Valeurs par défaut"
	reset.focus_mode = Control.FOCUS_NONE
	reset.custom_minimum_size.y = 36
	UiStyle.style_button(reset, UiStyle.TEXT_DIM)
	reset.pressed.connect(AudioManager.reset_settings)
	add_child(reset)
	AudioManager.settings_changed.connect(_refresh)
	_refresh()


var _devices: Dictionary = {}  # key -> OptionButton


func _add_device(key: String, text: String, names: PackedStringArray) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var label := UiStyle.body(text, UiStyle.TEXT)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	label.custom_minimum_size.x = 250
	row.add_child(label)
	var pick := OptionButton.new()
	pick.name = "Device_" + key
	pick.focus_mode = Control.FOCUS_NONE
	pick.custom_minimum_size = Vector2(300, 32)
	pick.clip_text = true
	for device in names:
		pick.add_item("Par défaut (système)" if device == "Default" else device)
		pick.set_item_metadata(pick.item_count - 1, device)
	pick.item_selected.connect(func(i): AudioManager.set_setting(key, pick.get_item_metadata(i)))
	row.add_child(pick)
	add_child(row)
	_devices[key] = pick


# =======================================================================
# "Est-ce qu'on m'entend ?": my microphone's level, live, while this tab
# is on screen
# =======================================================================

var _mic_bar: ProgressBar
var _mic_text: Label
var _mic_seen := 0.0  # the loudest level since the tab opened


func _add_mic_meter() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var label := UiStyle.body("Test du micro (parlez)", UiStyle.TEXT)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	label.custom_minimum_size.x = 250
	row.add_child(label)
	_mic_bar = ProgressBar.new()
	_mic_bar.name = "MicMeter"
	_mic_bar.show_percentage = false
	_mic_bar.max_value = 1.0
	_mic_bar.step = 0.001
	_mic_bar.custom_minimum_size = Vector2(150, 22)
	_mic_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var back := StyleBoxFlat.new()
	back.bg_color = Color(0, 0, 0, 0.55)
	_mic_bar.add_theme_stylebox_override("background", back)
	var fill := StyleBoxFlat.new()
	fill.bg_color = UiStyle.OK
	_mic_bar.add_theme_stylebox_override("fill", fill)
	row.add_child(_mic_bar)
	_mic_text = UiStyle.body("", UiStyle.TEXT_DIM, 20)
	_mic_text.autowrap_mode = TextServer.AUTOWRAP_OFF
	_mic_text.custom_minimum_size.x = 140
	_mic_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	row.add_child(_mic_text)
	add_child(row)
	visibility_changed.connect(_sync_mic_test)
	tree_exiting.connect(func(): VoiceChannel.set_mic_test(false))
	_sync_mic_test.call_deferred()


func _sync_mic_test() -> void:
	_mic_seen = 0.0
	VoiceChannel.set_mic_test(is_inside_tree() and is_visible_in_tree())


func _process(_delta: float) -> void:
	if _mic_bar == null or not is_visible_in_tree():
		return
	var level := VoiceChannel.mic_level
	_mic_seen = maxf(_mic_seen, level)
	_mic_bar.value = pow(clampf(level, 0.0, 1.0), 0.5)
	if VoiceChannel.muted:
		_mic_text.text = "coupé [%s]" % Controls.key_name("mute_mic")
	elif _mic_seen < 0.0005:
		_mic_text.text = "aucun son..."
	elif _mic_seen < 0.03:
		_mic_text.text = "très faible"
	else:
		_mic_text.text = "on vous entend"
	_mic_text.add_theme_color_override("font_color", UiStyle.OK if _mic_seen >= 0.03 and not VoiceChannel.muted else UiStyle.GOLD)


func _add_slider(key: String, text: String) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var label := UiStyle.body(text, UiStyle.TEXT)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	label.custom_minimum_size.x = 250
	row.add_child(label)
	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 1.0
	slider.step = 0.05
	slider.focus_mode = Control.FOCUS_NONE
	slider.custom_minimum_size = Vector2(220, 28)
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.value_changed.connect(func(v): AudioManager.set_setting(key, v))
	# Effects / interface: hear the level when letting go.
	if key == "sfx":
		slider.drag_ended.connect(func(_changed): AudioManager.play("ui_confirm"))
	row.add_child(slider)
	var value := UiStyle.body("", UiStyle.TEXT_DIM)
	value.custom_minimum_size.x = 64
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(value)
	add_child(row)
	_sliders[key] = slider
	_values[key] = value


func _refresh() -> void:
	for key in _sliders:
		var v: float = AudioManager.settings[key]
		_sliders[key].set_value_no_signal(v)
		_values[key].text = "%d %%" % roundi(v * 100.0)
	for key in _toggles:
		_toggles[key].set_pressed_no_signal(bool(AudioManager.settings[key]))
	for key in _devices:
		var pick: OptionButton = _devices[key]
		for i in pick.item_count:
			if pick.get_item_metadata(i) == AudioManager.settings[key]:
				pick.select(i)
