extends PanelContainer
## The main menu's right side (2026-12-29): MY rat, turning, the hat it
## wears ("<" / ">"), my level and what the next one unlocks. profile.gd holds
## the data; the hat is sent with my name when I host or join.

const UiStyle := preload("res://scripts/ui_style.gd")
const Profile := preload("res://scripts/profile.gd")
const RatStage := preload("res://scripts/rat_stage.gd")
const PixelIcons := preload("res://scripts/pixel_icons.gd")

const WIDTH := 400.0

var stage: SubViewportContainer
## Which hat is on show (Profile.HATS index): a locked one can be looked at.
var index := 0
var _hat_name: Label
var _hat_state: Label
var _lock: TextureRect


func _ready() -> void:
	name = "ProfileCard"
	add_theme_stylebox_override("panel", UiStyle.panel_box(UiStyle.TEAL, Color(UiStyle.PANEL, 0.82), 18))
	var box := VBoxContainer.new()
	box.custom_minimum_size.x = WIDTH
	box.add_theme_constant_override("separation", 8)
	add_child(box)

	var level := Profile.level()
	var head := HBoxContainer.new()
	head.alignment = BoxContainer.ALIGNMENT_CENTER
	head.add_theme_constant_override("separation", 12)
	head.add_child(PixelIcons.rect("star", 3, UiStyle.GOLD))
	var level_label := UiStyle.title("NIVEAU %d" % level, UiStyle.GOLD, 34)
	level_label.name = "Level"
	head.add_child(level_label)
	box.add_child(head)
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.max_value = 1.0
	bar.step = 0.001
	bar.value = Profile.progress(Profile.xp())
	bar.custom_minimum_size = Vector2(WIDTH, 16)
	var back := StyleBoxFlat.new()
	back.bg_color = Color(0, 0, 0, 0.55)
	bar.add_theme_stylebox_override("background", back)
	var fill := StyleBoxFlat.new()
	fill.bg_color = UiStyle.GOLD
	bar.add_theme_stylebox_override("fill", fill)
	box.add_child(bar)
	var words := "Niveau maximum !"
	if level < Profile.LEVELS.size():
		words = "%d XP avant le niveau %d" % [int(Profile.LEVELS[level]) - Profile.xp(), level + 1]
	if Profile.matches() > 0:
		words += "  ·  %d partie%s, %d gagnée%s" % [Profile.matches(), "s" if Profile.matches() > 1 else "", Profile.wins(), "s" if Profile.wins() > 1 else ""]
	box.add_child(UiStyle.body(words, UiStyle.TEXT_DIM, 20))

	stage = RatStage.new()
	stage.custom_minimum_size = Vector2(WIDTH, 380)
	stage.spin = 0.7
	box.add_child(stage)
	stage.look(Vector3(0, 1.3, -3.6), Vector3(0, 0.98, 0))
	stage.set_rats([{"hat": Profile.hat(), "yaw": 0.4}])

	var picker := HBoxContainer.new()
	picker.alignment = BoxContainer.ALIGNMENT_CENTER
	picker.add_theme_constant_override("separation", 10)
	picker.add_child(_arrow("<", -1, "HatPrevious"))
	var middle := VBoxContainer.new()
	middle.custom_minimum_size.x = 270
	middle.add_theme_constant_override("separation", -4)
	_hat_name = UiStyle.title("", UiStyle.TEXT, 28)
	_hat_name.name = "HatName"
	middle.add_child(_hat_name)
	var state_row := HBoxContainer.new()
	state_row.alignment = BoxContainer.ALIGNMENT_CENTER
	state_row.add_theme_constant_override("separation", 8)
	_lock = PixelIcons.rect("lock", 2, UiStyle.DANGER)
	state_row.add_child(_lock)
	_hat_state = UiStyle.body("", UiStyle.TEXT_DIM, 20)
	_hat_state.autowrap_mode = TextServer.AUTOWRAP_OFF
	state_row.add_child(_hat_state)
	middle.add_child(state_row)
	picker.add_child(middle)
	picker.add_child(_arrow(">", 1, "HatNext"))
	box.add_child(picker)

	for i in Profile.HATS.size():
		if Profile.HATS[i][0] == Profile.hat():
			index = i
	_refresh()


func _arrow(text: String, step: int, node_name: String) -> Button:
	var b := Button.new()
	b.name = node_name
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(48, 44)
	UiStyle.style_button(b, UiStyle.TEAL)
	b.pressed.connect(func(): show_hat(index + step))
	return b


## Looks at another hat; an unlocked one is worn (and saved) at once.
func show_hat(i: int) -> void:
	index = posmod(i, Profile.HATS.size())
	var id: String = Profile.HATS[index][0]
	Profile.set_hat(id)  # does nothing for a locked one
	if not stage.rats.is_empty():
		stage.rats[0].outfit.set_hat(id)
		stage.rats[0].bounce(0.8)
	AudioManager.play("juice_pop", -6.0)
	_refresh()


func _refresh() -> void:
	var row: Array = Profile.HATS[index]
	var open := Profile.is_unlocked(row[0])
	_hat_name.text = row[1]
	_hat_name.add_theme_color_override("font_color", UiStyle.TEXT if open else UiStyle.TEXT_DIM)
	_lock.visible = not open
	_hat_state.text = "porté  (%d / %d)" % [index + 1, Profile.HATS.size()] if open else "niveau %d  (porté : %s)" % [int(row[2]), Profile.hat_row(Profile.hat())[1]]
