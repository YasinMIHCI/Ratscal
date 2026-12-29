extends Control
## "Who is speaking" on the 2D HUD (2026-11-16): three small bars that dance
## while `peer_id`'s voice is arriving (VoiceChannel.is_speaking) and rest,
## dim, otherwise. Drawn, not text: no font glyph needed. Used by the call
## strip (call_ui.gd) for the other end of my call; `peer_id` may be an
## anonymous id (La radio) — it only says "this line is talking".
##
## The 3D counterpart is rat_avatar.gd's "<))" above a rat's name.

const UiStyle := preload("res://scripts/ui_style.gd")
const BARS := 3
const BAR_WIDTH := 5.0
const GAP := 3.0

var peer_id := -1
## True while the bars are lit (tests).
var active := false


func _ready() -> void:
	custom_minimum_size = Vector2(BARS * BAR_WIDTH + (BARS - 1) * GAP, 24)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_vertical = Control.SIZE_SHRINK_CENTER


func _process(_delta: float) -> void:
	var now := peer_id != -1 and VoiceChannel.is_speaking(peer_id)
	if now or active:
		queue_redraw()  # animated while lit, once more when it stops
	active = now


func _draw() -> void:
	var t := Time.get_ticks_msec() / 1000.0
	for i in BARS:
		var level := 0.25
		if active:
			level = 0.45 + 0.55 * absf(sin(t * (9.0 + i * 2.7) + i * 1.9))
		var h := size.y * level
		var x := i * (BAR_WIDTH + GAP)
		draw_rect(Rect2(x, size.y - h, BAR_WIDTH, h), UiStyle.OK if active else Color(UiStyle.TEXT_DIM, 0.5))
