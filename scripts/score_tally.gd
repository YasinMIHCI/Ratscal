extends Control
## My result, counted in front of me (Juice.points() adds one, on the right of
## the screen; the middle is where the mini-games tell the verdict):
##
##   the reason ("le plus proche")  ->  the points drop one by one, each a
##   note higher (score_fx.gd)  ->  the round's multiplier slams, if any  ->
##   the total lands, burns, and flies up to the scores.
##
## A loss is the same thing backwards: the points are torn off, going down.
## Frees itself. Local and cosmetic: the numbers are given.

const UiStyle := preload("res://scripts/ui_style.gd")
const ScoreFx := preload("res://scripts/score_fx.gd")
const PixelIcons := preload("res://scripts/pixel_icons.gd")

const INTRO_SECONDS := 0.32
const HOLD_SECONDS := 1.25
const OUT_SECONDS := 0.5
const BOX := Vector2(470, 330)

## Set before add_child(): the points before the multiplier, the multiplier
## the server applies, what to say, the fanfare.
var points := 0
var factor := 1
var reason := ""
var big := false
var final_sound := ""

var _number: Label
var _mult: Label
var _sub: Label
var _flames: ColorRect
var _shown := 0
var _swing := 0.0


func total() -> int:
	return points * factor


func _ready() -> void:
	theme = UiStyle.theme()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size = BOX
	pivot_offset = BOX / 2.0
	_flames = ScoreFx.flames(Rect2(30, -40, BOX.x - 60, 232))
	add_child(_flames)
	_number = _label(150, Rect2(0, 20, BOX.x, 170))
	_number.add_theme_constant_override("outline_size", 28)
	_mult = _label(92, Rect2(BOX.x - 128, -34, 150, 110))
	_mult.text = "×%d" % factor
	_mult.add_theme_color_override("font_color", Color.WHITE)
	_mult.add_theme_color_override("font_outline_color", UiStyle.ACCENT.darkened(0.25))
	_mult.visible = false
	_sub = _label(36, Rect2(-10, 186, BOX.x + 20, 130))
	_sub.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_sub.add_theme_constant_override("line_spacing", -8)
	_sub.text = reason
	_run()


func _label(font_size: int, at: Rect2) -> Label:
	var l := UiStyle.hud_label(font_size)
	l.position = at.position
	l.size = at.size
	l.pivot_offset = at.size / 2.0
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	add_child(l)
	return l


func _process(delta: float) -> void:
	# The number sways a little, more and more as it grows.
	_swing += delta * 3.4
	_number.rotation = sin(_swing) * 0.03 * clampf(absf(_shown) / 4.0, 0.25, 1.0)


func _run() -> void:
	_show_number(0)
	Juice.pop_in(self, 0.0, 0.6)
	var tween := create_tween()
	tween.tween_interval(INTRO_SECONDS)
	var n := absi(points)
	for i in n:
		tween.tween_callback(_drop.bind(i, n))
		tween.tween_interval(ScoreFx.step_seconds(i, n))
	if factor > 1 and points != 0:
		tween.tween_interval(0.16)
		tween.tween_callback(_slam_mult)
		tween.tween_interval(0.34)
	else:
		tween.tween_interval(0.14)
	tween.tween_callback(_land)
	tween.tween_interval(HOLD_SECONDS)
	# A gain flies up to the scores, a loss drops off the screen.
	var to := Vector2(position.x, -BOX.y - 40.0) if points > 0 else position + Vector2(0, 260)
	tween.tween_property(self, "position", to, OUT_SECONDS).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tween.parallel().tween_property(self, "modulate:a", 0.0, OUT_SECONDS)
	tween.tween_callback(queue_free)


## One point: +1 (or -1), a note higher (lower), hotter, and a chip.
func _drop(i: int, n: int) -> void:
	var gain := points > 0
	_show_number(i + 1 if gain else -(i + 1))
	var k := float(i + 1) / n
	if gain:
		AudioManager.play("juice_chip", -5.0 + 4.0 * k, ScoreFx.step_pitch(i))
		ScoreFx.burn(_flames, 0.62 * ScoreFx.heat(i), 0.2)
	else:
		AudioManager.play("juice_chip", -4.0, maxf(1.0 / ScoreFx.step_pitch(i), 0.42))
	Juice.punch(_number, 0.28 + 0.3 * k, 0.2)
	Juice.shake(0.08 + 0.1 * k)
	_throw_chip(gain)


func _slam_mult() -> void:
	_mult.visible = true
	_mult.rotation = 0.5
	_mult.scale = Vector2.ONE * 3.2
	var t := _mult.create_tween().set_parallel().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	t.tween_property(_mult, "scale", Vector2.ONE, 0.16)
	t.tween_property(_mult, "rotation", 0.16, 0.16)
	AudioManager.play("juice_mult")
	Juice.shake(0.4)
	Juice.flash(UiStyle.ACCENT, 0.2, 0.3)


func _land() -> void:
	_show_number(total())
	var heat := ScoreFx.heat(absi(total()))
	AudioManager.play(final_sound)
	if points > 0:
		AudioManager.play("juice_total", -7.0 + 5.0 * heat)
		if heat >= 0.3 or big:
			AudioManager.play("juice_fire", -4.0)
		ScoreFx.burn(_flames, 1.0 if big else 0.45 + 0.5 * heat, 0.25)
		_ring()
		Juice.confetti(1.0 if big else 0.55)
		Juice.flash(UiStyle.GOLD, 0.26 if big else 0.16, 0.45)
		Juice.shake(0.35 + 0.35 * heat)
		for i in mini(3 + 2 * total(), 16):
			_throw_chip(true, true)
	elif points < 0:
		Juice.flash(UiStyle.DANGER, 0.4, 0.5)
		Juice.shake(0.55)
	_number.scale = Vector2.ONE * (2.1 if big else 1.8)
	_number.create_tween().tween_property(_number, "scale", Vector2.ONE * (1.18 if points > 0 else 1.0), 0.42) \
		.set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	Juice.punch(_sub, 0.3)


func _show_number(n: int) -> void:
	_shown = n
	_number.text = "%+d" % n if n != 0 else "0"
	var color := UiStyle.TEXT_DIM
	if n > 0:
		color = ScoreFx.number_color(ScoreFx.heat(n))
	elif n < 0:
		color = UiStyle.DANGER
	_number.add_theme_color_override("font_color", color)


## A chip falling onto the number (or thrown off it).
func _throw_chip(gain: bool, burst := false) -> void:
	var chip := PixelIcons.rect("chip", 5, UiStyle.GOLD if gain else UiStyle.DANGER)
	add_child(chip)
	chip.size = chip.custom_minimum_size
	chip.pivot_offset = chip.size / 2.0
	var middle := Vector2(BOX.x / 2.0, 100) - chip.size / 2.0
	var side := randf_range(-1.0, 1.0)
	var t := chip.create_tween().set_parallel()
	if gain and not burst:
		chip.position = middle + Vector2(side * 60.0, -150)
		t.tween_property(chip, "position", middle + Vector2(side * 90.0, 120), 0.3).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		t.tween_property(chip, "modulate:a", 0.0, 0.12).set_delay(0.22)
	else:
		chip.position = middle
		var far := Vector2(side * 330.0, randf_range(-260.0, -60.0) if gain else randf_range(120.0, 330.0))
		t.tween_property(chip, "position", middle + far, 0.62).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
		t.tween_property(chip, "modulate:a", 0.0, 0.3).set_delay(0.34)
	t.tween_property(chip, "rotation", side * 7.0, 0.6)
	t.chain().tween_callback(chip.queue_free)


## A shock wave around the total.
func _ring() -> void:
	var ring := Panel.new()
	var box := StyleBoxFlat.new()
	box.draw_center = false
	box.set_border_width_all(10)
	box.border_color = UiStyle.GOLD
	box.set_corner_radius_all(200)
	ring.add_theme_stylebox_override("panel", box)
	ring.size = Vector2(200, 200)
	ring.position = Vector2(BOX.x / 2.0, 105) - ring.size / 2.0
	ring.pivot_offset = ring.size / 2.0
	ring.scale = Vector2.ONE * 0.3
	ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(ring)
	move_child(ring, 0)
	var t := ring.create_tween().set_parallel().set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	t.tween_property(ring, "scale", Vector2.ONE * 3.0, 0.55)
	t.tween_property(ring, "modulate:a", 0.0, 0.55)
	t.chain().tween_callback(ring.queue_free)
