extends CanvasLayer
## "You haven't answered yet" (2026-11-16): a blinking band low on the
## screen, with one warning sound, during the last `warn_seconds` of a
## mini-game (or of a manche) while the local player still has nothing in.
## Ending at 0 because the sheet was forgotten is the kind of loss nobody
## enjoys. Local, HUD only, never takes the mouse; nothing synced.
##
## A mini-game adds one after its HUD:
##
##     AnswerReminder.attach(self, live_seconds_left,
##         func(): return my_answer == -1 and not is_revealing(),
##         func(): return "Aucun clown désigné — E sur la radio")
##
## `missing` must be false once the game no longer takes an answer.

const UiStyle := preload("res://scripts/ui_style.gd")
const WARN_SECONDS := 20.0

var seconds_left: Callable  # () -> float
var missing: Callable  # () -> bool
var text: Callable  # () -> String
var warn_seconds := WARN_SECONDS
## Times the band came up (tests).
var shown_count := 0

var _band: PanelContainer
var _label: Label
var _showing := false


static func attach(game: Node, p_seconds_left: Callable, p_missing: Callable, p_text: Callable, p_warn := WARN_SECONDS) -> CanvasLayer:
	var reminder := CanvasLayer.new()
	reminder.name = "AnswerReminder"
	reminder.set_script(load("res://scripts/answer_reminder.gd"))  # before add_child (CLAUDE.md §5)
	reminder.seconds_left = p_seconds_left
	reminder.missing = p_missing
	reminder.text = p_text
	reminder.warn_seconds = p_warn
	game.add_child(reminder)
	return reminder


func _ready() -> void:
	layer = 3  # under the Tab panel (4), the match overlay (5), the phone (6)
	var anchor := CenterContainer.new()
	anchor.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	anchor.offset_top = -190
	anchor.offset_bottom = -110  # above the "Appuyez sur E" prompt
	anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(anchor)
	_band = PanelContainer.new()
	_band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_band.add_theme_stylebox_override("panel", UiStyle.band_box(UiStyle.DANGER))
	_band.visible = false
	anchor.add_child(_band)
	_label = UiStyle.hud_label(34, UiStyle.GOLD)
	_band.add_child(_label)


func is_showing() -> bool:
	return _showing


func _process(_delta: float) -> void:
	var left: float = seconds_left.call() if seconds_left.is_valid() else 0.0
	var want: bool = left > 0.0 and left <= warn_seconds and missing.is_valid() and missing.call()
	if want != _showing:
		_showing = want
		_band.visible = want
		if want:
			shown_count += 1
			AudioManager.play("ui_error")
	if _showing:
		_label.text = "%s   (%d s)" % [text.call() if text.is_valid() else "Vous n'avez pas encore répondu", ceili(left)]
		# A slow blink: readable, hard to miss.
		_band.modulate.a = 0.6 + 0.4 * absf(sin(Time.get_ticks_msec() / 260.0))
