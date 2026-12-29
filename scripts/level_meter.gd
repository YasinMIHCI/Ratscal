extends Control
## A live waveform (2026-12-29): the last seconds of a voice, bar by bar —
## what comes out of the radio in "L'imitateur", or my own microphone while
## I'm on the air. `source` gives the level now, 0..1.

const BARS := 56
const STEP_SECONDS := 0.045

var source: Callable
var color := Color(0.37, 0.88, 0.78)
var running := true

var _levels := PackedFloat32Array()
var _t := 0.0
var _peak := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_levels.resize(BARS)


func clear() -> void:
	_levels.fill(0.0)
	queue_redraw()


func _process(delta: float) -> void:
	if not running or not is_visible_in_tree():
		return
	_peak = maxf(_peak, clampf(float(source.call()) if source.is_valid() else 0.0, 0.0, 1.0))
	_t += delta
	while _t >= STEP_SECONDS:
		_t -= STEP_SECONDS
		_levels.remove_at(0)
		_levels.append(sqrt(_peak))  # a whisper still moves it
		_peak = 0.0
		queue_redraw()


func _draw() -> void:
	var w := size.x / BARS
	for i in BARS:
		var h := maxf(_levels[i] * size.y, 3.0)
		var fade := lerpf(0.25, 1.0, float(i) / BARS)
		draw_rect(Rect2(i * w, (size.y - h) / 2.0, w - 2.0, h), Color(color, fade))
