extends Node3D
## First-person red handset held to the ear during a call, with a comic
## speech bubble ("Appel... / En attente...", then "Allo ?") — owner's
## request, 2026-10-12. Base gameplay like the phone itself: the shared
## player controller (player_look.gd) puts this under its Camera3D in every
## scene, nothing to do in a mini-game.
##
## Pure view over CallManager.local_state: shown while CALLING or IN_CALL
## (the player has the handset in hand), slides away when back to IDLE.
## While RINGING the handset is still on the phone — the call strip
## (call_ui.gd) says who's calling. Visual only: no collision, no input, not
## a modal UI (so not in player_look.gd's _is_ui_open()).

const DecorProps := preload("res://scripts/decor/decor_props.gd")
const UiStyle := preload("res://scripts/ui_style.gd")

## Camera-space placement: low on the left, tilted toward the head. Kept
## within ~0.27 m of the camera so it doesn't poke through a wall the
## player (capsule radius 0.3 m) is standing against.
const REST_POS := Vector3(-0.17, -0.09, -0.25)
const HIDDEN_POS := Vector3(-0.17, -0.4, -0.25)
const REST_ROT := Vector3(0.1, 1.3, 0.32)  # seen from the side, earpiece up toward the ear
const SLIDE_SECONDS := 0.28
const BOB_M := 0.004
const IN_CALL_BUBBLE_MS := 2500

var _handset: Node3D
var _bubble: PanelContainer
var _bubble_label: Label
var _tail: Polygon2D
var _tail_outline: Polygon2D
var _slide: Tween
var _holding := false
var _bubble_until_ms := 0  # 0 = stays up
var _time := 0.0


func _ready() -> void:
	_handset = DecorProps.handset(self)
	_handset.position = HIDDEN_POS
	_handset.rotation = REST_ROT
	_handset.visible = false
	_build_bubble()
	CallManager.local_state_changed.connect(_on_local_state_changed)
	_on_local_state_changed(CallManager.local_state, CallManager.local_with)


func _build_bubble() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 2  # over the screen grain (0), under the phone panel (6)
	add_child(layer)

	_bubble = PanelContainer.new()
	_bubble.theme = UiStyle.theme()
	_bubble.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bubble.anchor_left = 0.16
	_bubble.anchor_top = 0.3
	_bubble.anchor_right = 0.16
	_bubble.anchor_bottom = 0.3
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.93, 0.89, 0.8)
	sb.border_color = UiStyle.INK
	sb.set_border_width_all(4)
	sb.set_corner_radius_all(26)
	sb.content_margin_left = 22
	sb.content_margin_right = 22
	sb.content_margin_top = 10
	sb.content_margin_bottom = 12
	_bubble.add_theme_stylebox_override("panel", sb)
	_bubble.visible = false
	layer.add_child(_bubble)

	# Tail pointing down-left at the handset: dark outline polygon, then the
	# cream one on top; placed under the bubble in _process (size varies).
	_tail_outline = Polygon2D.new()
	_tail_outline.color = UiStyle.INK
	_tail_outline.polygon = PackedVector2Array([Vector2(-4, -6), Vector2(40, -6), Vector2(-18, 46)])
	_bubble.add_child(_tail_outline)
	_tail = Polygon2D.new()
	_tail.color = sb.bg_color
	_tail.polygon = PackedVector2Array([Vector2(3, -8), Vector2(31, -8), Vector2(-9, 34)])
	_bubble.add_child(_tail)

	_bubble_label = UiStyle.body("", UiStyle.INK, 34)
	_bubble_label.autowrap_mode = TextServer.AUTOWRAP_OFF  # the bubble sizes itself to the text
	_bubble.add_child(_bubble_label)


func _on_local_state_changed(state: CallManager.State, _other: int) -> void:
	var holding := state == CallManager.State.CALLING or state == CallManager.State.IN_CALL
	if holding != _holding:
		_holding = holding
		_slide_handset(holding)
	match state:
		CallManager.State.CALLING:
			_say("Appel...\nEn attente...", 0)
		CallManager.State.IN_CALL:
			_say("Allô ?", IN_CALL_BUBBLE_MS)
		_:
			_say("", 0)


func _slide_handset(up: bool) -> void:
	if _slide:
		_slide.kill()
	_handset.visible = true
	_slide = create_tween().set_trans(Tween.TRANS_BACK)
	if up:
		_slide.set_ease(Tween.EASE_OUT)
		_slide.tween_property(_handset, "position", REST_POS, SLIDE_SECONDS)
	else:
		_slide.set_ease(Tween.EASE_IN)
		_slide.tween_property(_handset, "position", HIDDEN_POS, SLIDE_SECONDS)
		_slide.tween_callback(func(): _handset.visible = false)


func _say(text: String, duration_ms: int) -> void:
	_bubble_label.text = text
	_bubble.visible = not text.is_empty()
	_bubble_until_ms = Time.get_ticks_msec() + duration_ms if duration_ms > 0 else 0


func _process(delta: float) -> void:
	_time += delta
	if _holding and (_slide == null or not _slide.is_running()):
		_handset.position = REST_POS + Vector3(0, sin(_time * 1.7) * BOB_M, 0)
	if _bubble.visible:
		var bottom_left := Vector2(26, _bubble.size.y)
		_tail.position = bottom_left
		_tail_outline.position = bottom_left
		if _bubble_until_ms > 0 and Time.get_ticks_msec() > _bubble_until_ms:
			_bubble.visible = false
