extends CanvasLayer
## The emote wheel (owner's request, 2026-10-13): HOLD Ctrl, a ring of the
## emotes (RatAvatar.EMOTES — the same as the H grid, emote_grid.gd) opens
## in the middle of the screen, point one with the mouse,
## release Ctrl (or click) to dance it. Release with the mouse in the
## middle, or Escape: nothing. Only in the shared house (house.gd adds it):
## that's where the others see your rat.
##
## Modal while open (player_look.gd's _is_ui_open() lists it, full-rect
## MOUSE_FILTER_STOP — CLAUDE.md §5): the cursor shows, the camera stops.
## Choosing just emits `chosen`; house.gd starts the emote, avatar_sync.gd
## sends it with the pose (the packet's flags byte).

signal chosen(index: int)

const UiStyle := preload("res://scripts/ui_style.gd")
const DecorKit := preload("res://scripts/decor/decor_kit.gd")

const RADIUS := 235.0
const INNER := 70.0
const DEAD_ZONE := 40.0

## Set before add_child(): the names shown, one sector each.
var labels: Array[String] = []
## The controller (player_look.gd): the wheel doesn't open over its phone.
var player: Node

var hovered := -1
var _open := false
var _root: Control
var _ring: Control
var _labels: Array[Label] = []
var _center_label: Label
var _status: Label
var _status_tween: Tween


func _ready() -> void:
	layer = 4  # over the HUD bands, under the phone (6)
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.theme = UiStyle.theme()
	_root.visible = false
	add_child(_root)
	_ring = Control.new()
	_ring.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ring.draw.connect(_draw_ring)
	_root.add_child(_ring)
	for i in labels.size():
		var l := UiStyle.hud_label(26)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.text = labels[i]
		_root.add_child(l)
		_labels.append(l)
	_center_label = UiStyle.hud_label(26, UiStyle.TEXT_DIM)
	_root.add_child(_center_label)
	# "Dancing" feedback after a choice (the player doesn't see their own rat).
	_status = UiStyle.hud_label(28, UiStyle.GOLD)
	_status.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_status.offset_top = -130
	_status.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_status.modulate.a = 0.0
	add_child(_status)
	get_viewport().size_changed.connect(_layout)
	_layout()


func is_open() -> bool:
	return _open


func open() -> void:
	if _open or labels.is_empty():
		return
	if player and player._call_ui and player._call_ui.is_open():
		return
	if player and "emote_grid" in player and player.emote_grid and player.emote_grid.is_open():
		return
	_open = true
	hovered = -1
	_root.visible = true
	AudioManager.play("wheel_open")
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_viewport().warp_mouse(_center())
	_refresh()


## Closes, dancing the hovered emote (if any and `pick`).
func close(pick := true) -> void:
	if not _open:
		return
	_open = false
	_root.visible = false
	AudioManager.play("wheel_pick" if pick and hovered != -1 else "wheel_close")
	if pick and hovered != -1:
		chosen.emit(hovered)
		show_status("%s — bougez pour arrêter" % labels[hovered])


func show_status(text: String) -> void:
	_status.text = text
	if _status_tween:
		_status_tween.kill()
	_status.modulate.a = 1.0
	_status_tween = create_tween()
	_status_tween.tween_interval(2.0)
	_status_tween.tween_property(_status, "modulate:a", 0.0, 0.6)


func _input(event: InputEvent) -> void:
	if event.is_action("emotes") and not event.is_echo():
		if event.is_pressed():
			open()
		else:
			close(true)
		if _open or not event.is_pressed():
			get_viewport().set_input_as_handled()
		return
	if not _open:
		return
	if event is InputEventMouseMotion:
		select_at(event.position)
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		select_at(event.position)
		close(true)
		get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		close(false)
		get_viewport().set_input_as_handled()


## The sector under `screen_pos` (-1 in the middle). Sector 0 is at the
## top, then clockwise.
func select_at(screen_pos: Vector2) -> void:
	var d := screen_pos - _center()
	var before := hovered
	if d.length() < DEAD_ZONE or labels.is_empty():
		hovered = -1
	else:
		var n := labels.size()
		var a := fposmod(atan2(d.x, -d.y) + PI / n, TAU)
		hovered = int(a / (TAU / n)) % n
	if hovered != before and hovered != -1 and _open:
		AudioManager.play("wheel_hover")
	_refresh()


func _center() -> Vector2:
	return get_viewport().get_visible_rect().size / 2.0


func _sector_dir(i: int) -> Vector2:
	var a := i * TAU / labels.size()
	return Vector2(sin(a), -cos(a))


func _layout() -> void:
	var c := _center()
	for i in _labels.size():
		var pos := c + _sector_dir(i) * (INNER + RADIUS) / 2.0
		_labels[i].size = Vector2(240, 40)
		_labels[i].position = pos - _labels[i].size / 2.0
	_center_label.size = Vector2(220, 40)
	_center_label.position = c - _center_label.size / 2.0
	_ring.queue_redraw()


func _refresh() -> void:
	for i in _labels.size():
		_labels[i].add_theme_color_override("font_color", UiStyle.BG if i == hovered else UiStyle.TEXT)
		_labels[i].add_theme_constant_override("outline_size", 0 if i == hovered else 8)
	_center_label.text = "EMOTES" if hovered == -1 else ""
	_ring.queue_redraw()


func _draw_ring() -> void:
	var n := labels.size()
	if n == 0:
		return
	var c := _center()
	var step := TAU / n
	for i in n:
		var from := i * step - step / 2.0 - PI / 2.0
		var pts := PackedVector2Array()
		var arc := 24
		for k in arc + 1:
			var a := from + step * k / arc
			pts.append(c + Vector2(cos(a), sin(a)) * RADIUS)
		for k in range(arc, -1, -1):
			var a := from + step * k / arc
			pts.append(c + Vector2(cos(a), sin(a)) * INNER)
		var fill := UiStyle.ACCENT if i == hovered else Color(UiStyle.PANEL, 0.88)
		_ring.draw_colored_polygon(pts, fill)
		pts.append(pts[0])
		_ring.draw_polyline(pts, UiStyle.ACCENT if i == hovered else UiStyle.TEXT_DIM, 2.0)
	_ring.draw_circle(c, INNER - 6.0, Color(UiStyle.BG, 0.9))
