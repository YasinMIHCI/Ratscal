extends VBoxContainer
## The scoreboard between two rounds (2026-12-29): instead of six lines of
## text, a little race. The rows start in the OLD order with the old totals;
## what each player just won is counted point by point, the smallest gains
## first, every point a note higher and hotter than the last, with the
## round's multiplier and the true things worth shouting (score_fx.gd: "SÉRIE
## DE 3", "MEILLEUR COUP"); the totals and bars grow; then the rows slide to
## their new places, and whoever leads gets the crown.
##
## Built once per round by game_ui.gd (kept across its redraws: a READY vote
## broadcasts the state again); refresh() only updates the footer. Reads
## GameManager, decides nothing. Under it: PRÊT for everyone (all ready = the
## next round starts), the countdown to it, the host's button.

const UiStyle := preload("res://scripts/ui_style.gd")
const PlayerBadge := preload("res://scripts/player_badge.gd")
const PlayerColors := preload("res://scripts/player_colors.gd")
const PixelIcons := preload("res://scripts/pixel_icons.gd")
const RoundEvents := preload("res://scripts/round_events.gd")
const ScoreFx := preload("res://scripts/score_fx.gd")

const WIDTH := 860.0
const ROW_H := 58.0
const BAR_X := 330.0
const BAR_W := 300.0
const INTRO_SECONDS := 0.35
const GAIN_BUDGET := 2.4  # seconds for every point of every row, at most
const COUNT_SECONDS := 0.8

var round_num := 0
## [{"peer", "before", "gained", "after", "old_rank", "new_rank", "row", "bar",
## "total", "gain", "move", "crown"}], in the OLD order.
var rows: Array = []
## The animation is over (tests; a click also ends it).
var settled := false

## The paint behind the panel (swirl_back.gd, game_ui.gd sets it): it turns
## faster while the points fall.
var swirl: ColorRect

var _time := 0.0
var _cues: Array = []  # [seconds, Callable], in order (_write_cues)
var _next_cue := 0
var _count_at := 0.0  # when the totals start to grow
var _counted := false
var _last_tick := -1
var _area: Control
var _most := 1
var _ready_button: Button
var _countdown: Label


func _ready() -> void:
	add_theme_constant_override("separation", 10)
	custom_minimum_size.x = WIDTH
	round_num = int(GameManager.state["current_round"])
	var last_round: bool = round_num >= GameManager.total_rounds()
	add_child(UiStyle.title("SCORES — TOUR %d / %d" % [round_num, GameManager.total_rounds()], UiStyle.TEAL, 44))

	# The mini-game just played, and the event it was played with.
	var game_id: String = GameManager.state["current_game_id"]
	var played := HBoxContainer.new()
	played.alignment = BoxContainer.ALIGNMENT_CENTER
	played.add_theme_constant_override("separation", 12)
	var icon := TextureRect.new()
	icon.texture = GameManager.game_icon(game_id)
	icon.custom_minimum_size = Vector2(48, 48)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	played.add_child(icon)
	played.add_child(UiStyle.title(GameManager.game_name(game_id), UiStyle.TEXT, 30))
	var event: String = GameManager.state.get("event", "")
	if event != "":
		played.add_child(UiStyle.title("·  " + RoundEvents.title(event), UiStyle.GOLD, 26))
	add_child(played)
	add_child(HSeparator.new())

	rows = standings(GameManager.state["scores"], GameManager.state["last_round_scores"])
	for r in rows:
		_most = maxi(_most, maxi(absi(int(r["after"])), absi(int(r["before"]))))
	_area = Control.new()
	_area.custom_minimum_size = Vector2(WIDTH, ROW_H * rows.size())
	_area.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_area)
	for i in rows.size():
		_build_row(rows[i], i)
	_write_cues()
	add_child(HSeparator.new())

	_countdown = UiStyle.body("", UiStyle.TEXT_DIM, 24)
	_countdown.name = "NextCountdown"
	add_child(_countdown)
	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 16)
	add_child(buttons)
	_ready_button = Button.new()
	_ready_button.name = "ReadyButton"
	_ready_button.focus_mode = Control.FOCUS_NONE
	_ready_button.custom_minimum_size = Vector2(300, 54)
	_ready_button.add_theme_font_size_override("font_size", 32)
	UiStyle.style_button(_ready_button, UiStyle.OK)
	_ready_button.pressed.connect(GameManager.request_set_ready)
	buttons.add_child(_ready_button)
	if multiplayer.get_unique_id() == 1:
		var next := Button.new()
		next.name = "NextButton"
		next.text = "VOIR LES RÉSULTATS" if last_round else "TOUR SUIVANT"
		next.tooltip_text = "Hôte : sans attendre les autres"
		next.focus_mode = Control.FOCUS_NONE
		next.custom_minimum_size = Vector2(260, 54)
		UiStyle.style_button(next, UiStyle.TEAL)
		next.pressed.connect(GameManager.request_next_round)
		buttons.add_child(next)
	refresh()


## Everyone in the order before this round, with where they end up: old_rank /
## new_rank = their row (0 = top; equals keep the order they had), old_place /
## new_place = what is said of it (1 = first; the same for equals).
static func standings(scores: Dictionary, gains: Dictionary) -> Array:
	var out: Array = []
	for key in scores:
		var after := int(scores[key])
		var gained := int(gains.get(key, 0))
		out.append({"peer": int(key), "before": after - gained, "gained": gained, "after": after})
	for pass_info in [["before", "old_rank", "peer", "old_place"], ["after", "new_rank", "old_rank", "new_place"]]:
		var points: String = pass_info[0]
		var tie: String = pass_info[2]
		out.sort_custom(func(a, b): return a[points] > b[points] if a[points] != b[points] else a[tie] < b[tie])
		for i in out.size():
			out[i][pass_info[1]] = i
			out[i][pass_info[3]] = out[i - 1][pass_info[3]] if i > 0 and out[i - 1][points] == out[i][points] else i + 1
	out.sort_custom(func(a, b): return a["old_rank"] < b["old_rank"])
	return out


func _build_row(r: Dictionary, i: int) -> void:
	var peer_id: int = r["peer"]
	var me := peer_id == multiplayer.get_unique_id()
	var color := PlayerColors.of(peer_id)
	var row := Control.new()
	row.name = "Score_%d" % peer_id
	row.size = Vector2(WIDTH, ROW_H - 6)
	row.position = Vector2(0, i * ROW_H)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_area.add_child(row)
	r["row"] = row

	var back := ColorRect.new()
	back.color = Color(color, 0.16 if me else 0.06)
	back.size = row.size
	back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(back)
	if me:
		var edge := ColorRect.new()
		edge.color = color
		edge.size = Vector2(5, row.size.y)
		row.add_child(edge)

	var place := UiStyle.title(str(r["old_place"]), UiStyle.TEXT_DIM, 34)
	_put(row, place, Rect2(10, 0, 34, row.size.y))
	r["place"] = place
	var badge := PlayerBadge.make(peer_id, PlayerBadge.name_of(peer_id), 40)
	badge.position = Vector2(52, 6)
	row.add_child(badge)
	var label := UiStyle.title(PlayerBadge.name_of(peer_id), color.lightened(0.2) if me else UiStyle.TEXT, 30)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	label.clip_text = true
	_put(row, label, Rect2(104, 0, BAR_X - 112, row.size.y))

	var bar := ColorRect.new()
	bar.color = color.darkened(0.12)
	bar.position = Vector2(BAR_X, 14)
	bar.size = Vector2(_bar_width(r["before"]), row.size.y - 28)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(bar)
	r["bar"] = bar

	var tags := HBoxContainer.new()
	tags.name = "Tags"
	tags.add_theme_constant_override("separation", 12)
	tags.position = Vector2(BAR_X + 10, 0)
	tags.size = Vector2(BAR_W - 28, row.size.y)
	tags.alignment = BoxContainer.ALIGNMENT_END
	tags.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r["tags"] = tags

	var gained: int = r["gained"]
	r["flames"] = ScoreFx.flames(Rect2(BAR_X + BAR_W - 6, -20, 98, row.size.y + 16))
	row.add_child(r["flames"])
	row.add_child(tags)
	var gain := UiStyle.title("%+d" % gained if gained != 0 else "·", UiStyle.GOLD if gained > 0 else (UiStyle.DANGER if gained < 0 else UiStyle.TEXT_DIM), 38)
	gain.name = "Gain"
	gain.add_theme_constant_override("outline_size", 12)
	gain.add_theme_color_override("font_outline_color", UiStyle.BG)
	_put(row, gain, Rect2(BAR_X + BAR_W + 6, 0, 74, row.size.y))
	gain.modulate.a = 0.0
	r["gain"] = gain
	var total := UiStyle.title(str(r["before"]), UiStyle.TEXT, 38)
	total.name = "Total"
	total.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_put(row, total, Rect2(BAR_X + BAR_W + 80, 0, 70, row.size.y))
	r["total"] = total
	var move := HBoxContainer.new()
	move.name = "Move"
	move.position = Vector2(WIDTH - 66, 0)
	move.size = Vector2(62, row.size.y)
	move.modulate.a = 0.0
	row.add_child(move)
	r["move"] = move


func _put(row: Control, label: Label, at: Rect2) -> void:
	label.position = at.position
	label.size = at.size
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(label)


func _bar_width(score: int) -> float:
	return maxf(4.0, BAR_W * maxi(score, 0) / float(_most))


## A new broadcast: the READY votes.
func refresh() -> void:
	var progress := GameManager.ready_progress()
	var mine: bool = GameManager.state.get("ready", []).has(multiplayer.get_unique_id())
	_ready_button.text = "PRÊT !  (%d / %d)" % progress if mine else "PRÊT ?  (%d / %d)" % progress
	_ready_button.disabled = mine


func _process(delta: float) -> void:
	var left := GameManager.scoreboard_seconds_left()
	var what := "Résultats" if round_num >= GameManager.total_rounds() else "Tour suivant"
	_countdown.text = "%s dans %d s — ou dès que tout le monde est prêt" % [what, ceili(left)] if left >= 0.0 else "%s dès que tout le monde est prêt" % what
	if settled:
		return
	_time += delta
	while _next_cue < _cues.size() and _time >= float(_cues[_next_cue][0]):
		_next_cue += 1  # first: a cue may end everything
		_cues[_next_cue - 1][1].call()
	if _time < _count_at:
		return
	var k := clampf((_time - _count_at) / COUNT_SECONDS, 0.0, 1.0)
	var eased := 1.0 - pow(1.0 - k, 3.0)
	for r in rows:
		var shown := roundi(lerpf(r["before"], r["after"], eased))
		r["total"].text = str(shown)
		r["bar"].size.x = lerpf(_bar_width(r["before"]), _bar_width(r["after"]), eased)
	var tick := floori(k * 10.0)
	if tick != _last_tick and k < 1.0:
		_last_tick = tick
		AudioManager.play("juice_tick", -8.0, 0.9 + 0.08 * tick)
	if k >= 1.0 and not _counted:
		_counted = true
		_settle()


## The counting, written down once: who, when. The smallest gains first, so
## that it only gets better; each point is one note higher than the one
## before, across the whole table (score_fx.gd).
func _write_cues() -> void:
	var factor := GameManager.round_multiplier()
	var order := rows.duplicate()
	order.sort_custom(func(a, b): return a["gained"] < b["gained"] if a["gained"] != b["gained"] else a["old_rank"] > b["old_rank"])
	var ticks := 0
	for r in order:
		ticks += maxi(int(r["gained"]) / factor, 0)
	var step := clampf(GAIN_BUDGET / maxf(ticks, 1.0), 0.03, 0.15)
	# A full table goes faster between two players.
	var winners := order.filter(func(r): return int(r["gained"]) > 0).size()
	var pace := clampf(4.0 / maxf(winners, 1.0), 0.5, 1.0)
	var history: Array = GameManager.state.get("history", [])
	var at := INTRO_SECONDS
	var note := 0
	for r in order:
		var gained: int = r["gained"]
		if gained <= 0:
			_cues.append([at, _show_gain.bind(r, gained, 0)])
			at += 0.24 * pace if gained < 0 else 0.05
			continue
		for i in gained / factor:
			_cues.append([at, _show_gain.bind(r, i + 1, note)])
			note += 1
			at += step
		if factor > 1:
			at += 0.1 * pace
			_cues.append([at, _slam_factor.bind(r, factor)])
			at += 0.2 * pace
		for fact in ScoreFx.facts(history, r, rows):
			at += 0.06 * pace
			_cues.append([at, _shout.bind(r, fact)])
			at += 0.16 * pace
		at += 0.12 * pace
	_count_at = at + 0.2


## `n` = what this row shows for now; `note` = how high the sound is.
func _show_gain(r: Dictionary, n: int, note: int) -> void:
	var label: Label = r["gain"]
	label.modulate.a = 1.0
	if n == 0:
		return
	label.text = "%+d" % n
	if n < 0:
		Juice.punch(label, 0.7, 0.3)
		AudioManager.play("juice_pop", -4.0, 0.6)
		Juice.shake(0.2)
		return
	var heat := ScoreFx.heat(n)
	label.add_theme_color_override("font_color", ScoreFx.number_color(heat))
	Juice.punch(label, 0.55 + 0.35 * heat, 0.2)
	ScoreFx.burn(r["flames"], 0.75 * heat, 0.15)
	AudioManager.play("juice_chip", -8.0 + 4.0 * heat, ScoreFx.step_pitch(note))
	if swirl:
		swirl.kick(0.05 + 0.06 * heat)


## The round counts double: this row's gain jumps to what it's really worth.
func _slam_factor(r: Dictionary, factor: int) -> void:
	var label: Label = r["gain"]
	label.text = "%+d" % int(r["gained"])
	label.add_theme_color_override("font_color", ScoreFx.number_color(1.0))
	Juice.punch(label, 1.4, 0.3)
	ScoreFx.burn(r["flames"], 0.35 + 0.6 * ScoreFx.heat(int(r["gained"])), 0.15)
	AudioManager.play("juice_mult", -5.0)
	Juice.shake(0.3)
	_tag(r, "×%d" % factor, UiStyle.ACCENT)
	if swirl:
		swirl.kick(0.3)


## A true thing about this row ("SÉRIE DE 3"), stamped on its bar.
func _shout(r: Dictionary, text: String) -> void:
	_tag(r, text, UiStyle.GOLD)
	ScoreFx.burn(r["flames"], 0.5 + 0.5 * ScoreFx.heat(int(r["gained"])), 0.2)
	AudioManager.play("juice_coin", -5.0, 1.0 + 0.12 * r["tags"].get_child_count())
	Juice.punch(r["gain"], 0.6, 0.25)
	if swirl:
		swirl.kick(0.2)


func _tag(r: Dictionary, text: String, color: Color) -> void:
	var tag := UiStyle.title(text, color, 24)
	tag.autowrap_mode = TextServer.AUTOWRAP_OFF
	tag.add_theme_constant_override("outline_size", 8)
	tag.add_theme_color_override("font_outline_color", UiStyle.BG)
	r["tags"].add_child(tag)
	Juice.pop_in(tag, 0.0, 2.2)


## The rows slide to their new places.
func _settle() -> void:
	settled = true
	for r in rows:  # what still burns: the ones who scored best
		ScoreFx.burn(r["flames"], 0.5 * ScoreFx.heat(int(r["gained"])), 0.6)
	if swirl:
		swirl.kick(0.4)
	var me := multiplayer.get_unique_id()
	var moved := false
	for r in rows:
		var up: int = int(r["old_place"]) - int(r["new_place"])
		moved = moved or r["old_rank"] != r["new_rank"]
		r["place"].text = str(r["new_place"])
		var row: Control = r["row"]
		if r["new_rank"] < r["old_rank"]:
			row.z_index = 1  # over the ones it overtakes
		var tween := row.create_tween()
		tween.tween_property(row, "position:y", int(r["new_rank"]) * ROW_H, 0.55).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		if up != 0:
			r["move"].add_child(PixelIcons.rect("up" if up > 0 else "down", 3, UiStyle.OK if up > 0 else UiStyle.DANGER))
			r["move"].add_child(UiStyle.title(str(absi(up)), UiStyle.OK if up > 0 else UiStyle.DANGER, 26))
			r["move"].create_tween().tween_property(r["move"], "modulate:a", 1.0, 0.3).set_delay(0.4)
		if int(r["new_place"]) == 1 and int(r["after"]) > 0:
			var crown := PixelIcons.rect("crown", 4, UiStyle.GOLD)
			crown.name = "Crown"
			crown.position = Vector2(50, -14)
			row.add_child(crown)
			Juice.punch(crown, 1.2, 0.5)
			r["place"].add_theme_color_override("font_color", UiStyle.GOLD)
		if int(r["peer"]) == me and rows.size() > 1:
			if int(r["new_place"]) == 1 and up > 0:
				var alone := rows.filter(func(other): return other["new_place"] == 1).size() == 1
				AudioManager.play("juice_levelup")
				Juice.toast("VOUS PRENEZ LA TÊTE !" if alone else "PREMIER EX ÆQUO !", UiStyle.GOLD, 3.0, "")
				Juice.confetti(0.6)
			elif up > 0:
				Juice.toast("Vous gagnez %d place%s !" % [up, "s" if up > 1 else ""], UiStyle.OK, 3.0, "")
	if moved:
		AudioManager.play("juice_whoosh")


## Straight to the end (a click): every gain at its real value.
func finish_now() -> void:
	if settled:
		return
	_time = 1000.0
	_next_cue = _cues.size()
	for r in rows:
		r["gain"].modulate.a = 1.0
		if int(r["gained"]) != 0:
			r["gain"].text = "%+d" % int(r["gained"])


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		finish_now()
