extends CanvasLayer
## The emote grid (owner's request, 2026-10-20): H (Controls action
## "emote_grid") opens a panel of every emote (RatAvatar.EMOTES) as tiles;
## click one to do it; H or Escape closes. The same
## emotes as the Ctrl wheel (emote_wheel.gd), for those who'd rather click
## than aim. Only in the shared house (house.gd adds it): that's where the
## others see your rat. Each tile says whether that emote has its music
## (AudioManager.emote_music_path(): the owner's files).
##
## Modal while open (player_look.gd's _is_ui_open() lists it, full-rect
## MOUSE_FILTER_STOP — CLAUDE.md §5). Choosing just emits `chosen`; house.gd
## starts the emote.

signal chosen(index: int)

const UiStyle := preload("res://scripts/ui_style.gd")

const COLUMNS := 3
const TILE_SIZE := Vector2(250, 110)

## Set before add_child(): the names shown and the emotes' ids (music files).
var labels: Array[String] = []
var ids: Array = []
## The controller (player_look.gd): the grid doesn't open over its phone.
var player: Node

var tiles: Array[Button] = []
var _root: Control
var _open := false


func _ready() -> void:
	layer = 4  # like the wheel: over the HUD bands, under the phone (6)
	_root = Control.new()
	_root.name = "EmoteGridRoot"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.theme = UiStyle.theme()
	_root.visible = false
	add_child(_root)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.35)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(center)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiStyle.panel_box(UiStyle.ACCENT, Color(UiStyle.PANEL, 0.95), 22))
	center.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	panel.add_child(column)
	column.add_child(UiStyle.title("EMOTES", UiStyle.ACCENT, 46))
	var grid := GridContainer.new()
	grid.columns = COLUMNS
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	column.add_child(grid)
	for i in labels.size():
		grid.add_child(_tile(i))
	var hint := UiStyle.body("Clic : faire l'emote — bougez pour arrêter — [%s] / [Échap] : fermer" % Controls.key_name("emote_grid"), UiStyle.TEXT_DIM, 22)
	hint.name = "Hint"
	column.add_child(hint)


func _tile(i: int) -> Button:
	var b := Button.new()
	b.name = "Emote%d" % (i + 1)
	b.custom_minimum_size = TILE_SIZE
	b.focus_mode = Control.FOCUS_NONE
	UiStyle.style_button(b, UiStyle.ACCENT)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(box)
	var name_label := UiStyle.body("%d. %s" % [i + 1, labels[i]], UiStyle.TEXT, 28)
	name_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(name_label)
	var music := UiStyle.body("", UiStyle.TEXT_DIM, 20)
	music.name = "Music"
	music.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	music.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(music)
	b.pressed.connect(func(): pick(i))
	tiles.append(b)
	return b


func is_open() -> bool:
	return _open


func open() -> void:
	if _open or labels.is_empty():
		return
	if player and player._call_ui and player._call_ui.is_open():
		return
	if player and "emote_wheel" in player and player.emote_wheel and player.emote_wheel.is_open():
		return
	_open = true
	_root.visible = true
	Juice.open_window(_root)
	_refresh_music()
	AudioManager.play("wheel_open")
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func close() -> void:
	if not _open:
		return
	_open = false
	_root.visible = false
	AudioManager.play("wheel_close")


## Does emote `i` (0-based) and closes.
func pick(i: int) -> void:
	if i < 0 or i >= labels.size():
		return
	_open = false
	_root.visible = false
	AudioManager.play("wheel_pick")
	chosen.emit(i)


## Each tile: its music file, or none yet (the owner fills the folder).
func _refresh_music() -> void:
	for i in tiles.size():
		var path: String = AudioManager.emote_music_path(ids[i]) if i < ids.size() else ""
		var label: Label = tiles[i].find_child("Music", true, false)
		label.text = ("♪ " + path.get_file()) if path != "" else "(pas de musique)"


## _input: before the player controller and the GUI.
func _input(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo():
		return
	if event.is_action_pressed("emote_grid"):
		if _open:
			close()
		else:
			open()
		get_viewport().set_input_as_handled()
	elif _open and event is InputEventKey and event.keycode == KEY_ESCAPE:
		close()
		get_viewport().set_input_as_handled()
