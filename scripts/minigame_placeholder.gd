extends Control
## Stand-in mini-game: shows which placeholder game is "playing", counts
## down, then — on the SERVER's own instance only — hands out random
## scores and calls GameManager.finish_round(). That single call is the
## entire contract a real mini-game needs to follow; everything else in
## this file exists only to make the loop testable before real mini-games
## exist, and can be deleted wholesale once they do.
##
## Attach to the root Control of minigame_placeholder.tscn.

const ROUND_SECONDS := 8.0

var _time_left := ROUND_SECONDS
var _ended := false
var _label: Label
var _timer_label: Label


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color("14121f")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	center.add_child(box)

	var tag := Label.new()
	tag.text = "MINI-JEU (placeholder)"
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tag.add_theme_color_override("font_color", Color("8b87a3"))
	box.add_child(tag)

	_label = Label.new()
	_label.text = GameManager.state["current_game_id"]
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.add_theme_font_size_override("font_size", 48)
	_label.add_theme_color_override("font_color", Color("ff2fa8"))
	box.add_child(_label)

	_timer_label = Label.new()
	_timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_timer_label.add_theme_font_size_override("font_size", 22)
	_timer_label.add_theme_color_override("font_color", Color("35f2e0"))
	box.add_child(_timer_label)
	_update_timer_label()

	if multiplayer.is_server():
		var hint := Label.new()
		hint.text = "(l'hote decide quand ca se termine — ici, un minuteur)"
		hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		hint.add_theme_color_override("font_color", Color("8b87a3"))
		box.add_child(hint)


func _process(delta: float) -> void:
	if _ended:
		return
	_time_left -= delta
	_update_timer_label()
	if _time_left <= 0.0:
		_ended = true
		if multiplayer.is_server():
			_finish_with_random_scores()


func _update_timer_label() -> void:
	_timer_label.text = "%d s" % ceili(max(_time_left, 0.0))


## Replace this with real gameplay's own scoring. The rest of the loop
## (score accumulation, scoreboard, next round, final results) does not
## need to change at all when you do.
func _finish_with_random_scores() -> void:
	var scores := {}
	for peer_id in NetworkManager.players.keys():
		scores[peer_id] = randi_range(1, 10)
	GameManager.finish_round(scores)
