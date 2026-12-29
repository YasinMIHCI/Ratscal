extends Control
## The dot in the middle of the screen (player_look.gd): small and pale, it
## opens into a ring over something E would use.

const UiStyle := preload("res://scripts/ui_style.gd")

var active := false
var _open := 0.0


func _ready() -> void:
	# The offsets too: already in the tree here, the anchors alone would keep
	# it where it is (the top left corner).
	set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(delta: float) -> void:
	var to := 1.0 if active else 0.0
	if not is_equal_approx(_open, to):
		_open = move_toward(_open, to, delta * 9.0)
	queue_redraw()


func _draw() -> void:
	draw_circle(Vector2.ZERO, 3.6, Color(0, 0, 0, 0.45))
	draw_circle(Vector2.ZERO, 2.2, Color(UiStyle.TEXT, 0.85).lerp(UiStyle.ACCENT, _open))
	if _open > 0.0:
		var r := lerpf(3.0, 13.0, ease(_open, 0.4))
		draw_arc(Vector2.ZERO, r, 0.0, TAU, 28, Color(0, 0, 0, 0.4 * _open), 5.0, true)
		draw_arc(Vector2.ZERO, r, 0.0, TAU, 28, Color(UiStyle.ACCENT, _open), 2.5, true)
