extends Control
## A lump of rotten cheese on my own screen (Juice.splat()): a wobbly blob
## with drips that slide down, then fades. Drawn, no texture; frees itself.

var color := Color(0.96, 0.74, 0.16)
var seconds := 2.6

var _time := 0.0
var _outline := PackedVector2Array()
var _drops: Array = []  # [offset, radius]
var _drips: Array = []  # [x, width, speed]


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var radius := get_viewport_rect().size.y * randf_range(0.17, 0.23)
	for i in 22:
		var a := TAU * i / 22.0
		var spike := randf_range(0.72, 1.0) if i % 2 == 0 else randf_range(1.0, 1.32)
		_outline.append(Vector2(cos(a), sin(a)) * radius * spike)
	for i in 9:
		var a := randf() * TAU
		_drops.append([Vector2(cos(a), sin(a)) * radius * randf_range(1.35, 2.1), radius * randf_range(0.05, 0.14)])
	for i in 4:
		_drips.append([radius * randf_range(-0.6, 0.6), radius * randf_range(0.07, 0.13), randf_range(0.5, 1.1)])
	scale = Vector2.ONE * 0.2
	var tween := create_tween()
	tween.tween_property(self, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_interval(seconds * 0.55)
	tween.tween_property(self, "modulate:a", 0.0, seconds * 0.45)
	tween.tween_callback(queue_free)


func _process(delta: float) -> void:
	_time += delta
	position.y += delta * 16.0  # it slides
	queue_redraw()


func _draw() -> void:
	var dark := color.darkened(0.28)
	var radius := get_viewport_rect().size.y * 0.2
	for d in _drips:
		var length: float = radius * (0.7 + _time * d[2] * 0.8)
		draw_rect(Rect2(d[0] - d[1], 0, d[1] * 2.0, length), color)
		draw_circle(Vector2(d[0], length), d[1] * 1.35, color)
	var shadow := PackedVector2Array()
	for p in _outline:
		shadow.append(p * 1.05 + Vector2(5, 7))
	draw_colored_polygon(shadow, dark)
	draw_colored_polygon(_outline, color)
	for d in _drops:
		draw_circle(d[0], d[1], color)
	# The holes: it IS cheese.
	draw_circle(Vector2(-radius * 0.3, -radius * 0.2), radius * 0.16, dark)
	draw_circle(Vector2(radius * 0.32, radius * 0.1), radius * 0.21, dark)
	draw_circle(Vector2(-radius * 0.05, radius * 0.42), radius * 0.12, dark)
