extends CanvasLayer
## Transition (autoload, 2026-11-16): a short fade to black around every
## scene change of the match (GameManager._change_scene_everyone), instead of
## a hard cut — and the black hides the new scene's first frames. When the
## next scene is a mini-game, the black shows "TOUR n / N" and its name for
## a moment.
##
##     Transition.change_scene(path, title, subtitle)
##
## Local to each peer, nothing synced: everyone gets the same RPC and fades
## on their own. A second change asked while fading out just retargets the
## first (the last one wins). NetworkManager.leave_session() calls cancel():
## a pending change must never load a game scene after leaving.
##
## `enabled` is false headless (the dev tests change scene at once, as
## before) and the windowed dev harnesses turn it off themselves.

const OUT_SECONDS := 0.22
const IN_SECONDS := 0.4
## With a title: the black stays this long before fading in.
const TITLE_HOLD_SECONDS := 0.7

const UiStyle := preload("res://scripts/ui_style.gd")

var enabled := DisplayServer.get_name() != "headless"
## Scene changes done through here (tests).
var changes := 0

var _rect: ColorRect
var _title: Label
var _subtitle: Label
var _pending := ""
var _tween: Tween
var _generation := 0


func _ready() -> void:
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rect = ColorRect.new()
	_rect.color = Color.BLACK
	_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.modulate.a = 0.0
	_rect.visible = false
	add_child(_rect)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.theme = UiStyle.theme()
	_rect.add_child(box)
	_subtitle = UiStyle.title("", UiStyle.TEAL, 34)
	_subtitle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_subtitle)
	_title = UiStyle.title("", UiStyle.ACCENT, 76)
	_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_title)


## True from the start of the fade out to the end of the fade in.
func is_busy() -> bool:
	return _rect.visible


func change_scene(path: String, title := "", subtitle := "") -> void:
	changes += 1
	if not enabled:
		get_tree().change_scene_to_file(path)
		return
	_title.text = title
	_subtitle.text = subtitle
	if not _pending.is_empty():
		_pending = path  # already fading out: the last one wins
		return
	_pending = path
	_generation += 1
	_rect.visible = true
	_kill_tween()
	_tween = create_tween()
	_tween.set_ignore_time_scale(true)
	_tween.tween_property(_rect, "modulate:a", 1.0, OUT_SECONDS * (1.0 - _rect.modulate.a))
	_tween.tween_callback(_swap)


func _swap() -> void:
	var path := _pending
	_pending = ""
	if path.is_empty():
		return
	var generation := _generation
	get_tree().change_scene_to_file(path)
	# The new scene's first frames (its _ready, first draws) stay under the black.
	await get_tree().process_frame
	await get_tree().process_frame
	if generation != _generation:
		return  # another change (or cancel) started meanwhile
	_kill_tween()
	_tween = create_tween()
	_tween.set_ignore_time_scale(true)
	if not _title.text.is_empty():
		_tween.tween_interval(TITLE_HOLD_SECONDS)
	_tween.tween_property(_rect, "modulate:a", 0.0, IN_SECONDS)
	_tween.tween_callback(func(): _rect.visible = false)


## Drops a pending change and the black (leaving the session).
func cancel() -> void:
	_pending = ""
	_generation += 1
	_kill_tween()
	_rect.modulate.a = 0.0
	_rect.visible = false


func _kill_tween() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = null
