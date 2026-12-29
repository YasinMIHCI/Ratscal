extends Control
## The end of a match (FINAL_RESULTS): a recap page per round played, then
## the final ranking (owner's request and references, 2026-10-17: one
## screen per mini-game — its icon, its name, every player with their
## running total and what that game gave them as blocks, what scored on
## the right — like a party game's results show).
##
## Built by game_ui.gd when the match ends, full screen, modal. Purely
## local (every peer plays its own slideshow from GameManager.state's
## "history"; nothing is networked): pages advance by themselves, or with
## the < > buttons / arrow keys; "CLASSEMENT" jumps to the end. The host's
## RETOUR AU LOBBY on the last page.
##
## The last page (2026-12-29) is a podium: the three best rats drop onto their
## steps one after the other (drum roll before the first), dancing, in their
## own color and hat (rat_stage.gd: a little 3D world in the UI); the ranking
## beside it gives every player a title (match_awards.gd); and my XP for the
## match fills up below (profile.gd).
##
## Page rows keep the same order on every page (the players as they joined)
## so you can follow someone; the final page is sorted by score.

const UiStyle := preload("res://scripts/ui_style.gd")
const DecorKit := preload("res://scripts/decor/decor_kit.gd")
const RatStage := preload("res://scripts/rat_stage.gd")
const PlayerBadge := preload("res://scripts/player_badge.gd")
const PlayerColors := preload("res://scripts/player_colors.gd")
const PixelIcons := preload("res://scripts/pixel_icons.gd")
const RoundEvents := preload("res://scripts/round_events.gd")
const Profile := preload("res://scripts/profile.gd")
const ScoreFx := preload("res://scripts/score_fx.gd")
const SwirlBack := preload("res://scripts/swirl_back.gd")

const BLOCK_SIZE := 30
const MAX_BLOCKS := 12  # beyond: "+n" next to them (the slot machine's ±67)
const BLOCK_SECONDS := 0.12
const PAGE_INTRO_SECONDS := 0.6
const PAGE_HOLD_SECONDS := 1.6  # once every block is out

## The podium: [when it lands (s), where, step height, the winner's dance],
## 1st, 2nd, 3rd. The camera looks from -z: +x is on the LEFT of the screen.
const PODIUM := [
	[3.6, Vector3(0, 0, 0), 0.75, "emote/1"],
	[1.5, Vector3(1.12, 0, 0), 0.5, "emote/2"],
	[0.7, Vector3(-1.12, 0, 0), 0.3, "emote/3"],
]
const PODIUM_ASPECT := 1.6  # the stage's width / height that shows every rat
const DRUMROLL_AT := 1.95
const XP_AT := 4.6
const XP_SECONDS := 1.6

signal page_changed(index: int)

var page := 0  # 0 .. page_count() - 1; the last one is the ranking
var auto_advance := true
var _pages: Array = []
var _order: Array = []
var _names: Dictionary = {}
var _page_time := 0.0
var _rows: Array = []  # this page's [{"total": Label, "blocks": HBoxContainer, "row": {...}}]
var _content: VBoxContainer
var _page_label: Label
var _swirl: ColorRect  # swirl_back.gd
var _stage: SubViewportContainer  # rat_stage.gd: the podium
var _landed := 0  # podium rats that have landed
var _drummed := false
var _rank_lines: Array = []  # the ranking's rows, 1st first
var _xp := {}  # Profile.add_match()'s answer, once per recap
var _xp_bar: ProgressBar
var _xp_label: Label
var _xp_done := false
var _shown_key := ""  # what refresh_data() last drew
var _back_button: Button  # the host's RETOUR AU LOBBY
var _reason: Label  # what scored, bottom right (outside the rows: long block rows can't push it away)


## The recap's pages from GameManager's history: per round, every player
## of `order` with their total before, what they gained, and after.
static func build_pages(history: Array, order: Array) -> Array:
	var totals := {}
	for peer_key in order:
		totals[str(peer_key)] = 0
	var pages: Array = []
	for entry in history:
		var rows: Array = []
		for peer_key in order:
			var key := str(peer_key)
			var gained := int(entry["scores"].get(key, 0))
			var before := int(totals.get(key, 0))
			totals[key] = before + gained
			rows.append({"peer": key, "before": before, "gained": gained, "after": before + gained})
		pages.append({"round": int(entry.get("round", pages.size() + 1)), "game_id": str(entry["game_id"]), "rows": rows})
	return pages


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP  # modal (CLAUDE.md §5)
	theme = UiStyle.theme()
	_swirl = SwirlBack.make(1.0)
	add_child(_swirl)
	# Darker under the text than behind the scoreboard's opaque panel.
	var veil := ColorRect.new()
	veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	veil.color = Color(UiStyle.BG, 0.5)
	veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(veil)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 60)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_bottom", 16)
	add_child(margin)
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 8)
	margin.add_child(outer)
	_content = VBoxContainer.new()
	_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content.add_theme_constant_override("separation", 6)
	outer.add_child(_content)

	var nav := HBoxContainer.new()
	nav.alignment = BoxContainer.ALIGNMENT_CENTER
	nav.add_theme_constant_override("separation", 16)
	outer.add_child(nav)
	nav.add_child(_nav_button("<", func(): go_to(page - 1)))
	_page_label = UiStyle.body("", UiStyle.TEXT_DIM, 24)
	_page_label.custom_minimum_size = Vector2(170, 0)
	nav.add_child(_page_label)
	nav.add_child(_nav_button(">", func(): go_to(page + 1)))
	var skip := _nav_button("CLASSEMENT", func(): go_to(page_count() - 1))
	skip.name = "SkipButton"
	nav.add_child(skip)

	_reason = UiStyle.title("", UiStyle.TEXT, 34)
	_reason.name = "Reason"
	_reason.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_reason.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_reason.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_reason.anchor_left = 1.0
	_reason.anchor_right = 1.0
	_reason.anchor_top = 1.0
	_reason.anchor_bottom = 1.0
	_reason.offset_left = -360
	_reason.offset_right = -40
	_reason.offset_top = -190
	_reason.offset_bottom = -80
	_reason.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_reason)

	_award_xp()
	refresh_data()


## My XP for this match, once (this node lives as long as the results do).
func _award_xp() -> void:
	var me := str(multiplayer.get_unique_id())
	var scores: Dictionary = GameManager.state["scores"]
	if not scores.has(me):
		return
	# The rounds I was there for: someone who joins at the podium has none.
	var played: Array = GameManager.state.get("history", []).filter(func(entry): return entry["scores"].has(me))
	_xp = Profile.add_match(played.size(), rank_of(scores, me), scores.size(), int(scores[me]),
		int(GameManager.state.get("match_id", 0)))


## 1 = first; the same place for the same score. `scores`: peer -> points.
static func rank_of(scores: Dictionary, peer: Variant) -> int:
	var rank := 1
	for other in scores:
		if int(scores[other]) > int(scores[peer]):
			rank += 1
	return rank


## Reads GameManager.state again (a late state broadcast) and redraws.
func refresh_data() -> void:
	# Nothing new to show (someone left...): a redraw would start this page's
	# animation again.
	var shown := str([GameManager.state["scores"], GameManager.state.get("history", []), GameManager.state.get("awards", [])])
	if shown == _shown_key:
		return
	_shown_key = shown
	_names = GameManager.state.get("names", {}).duplicate()
	_order = _names.keys()
	for key in GameManager.state["scores"].keys():
		if not _order.has(key):
			_order.append(key)
	_order.sort_custom(func(a, b): return int(a) < int(b))
	_pages = build_pages(GameManager.state.get("history", []), _order)
	page = clampi(page, 0, page_count() - 1)
	_draw_page()


func page_count() -> int:
	return _pages.size() + 1  # + the final ranking


func is_ranking_page() -> bool:
	return page == page_count() - 1


func go_to(index: int) -> void:
	var target := clampi(index, 0, page_count() - 1)
	if target == page:
		return
	page = target
	_draw_page()


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not (event is InputEventKey and event.pressed and not event.echo):
		return
	if event.keycode == KEY_RIGHT:
		go_to(page + 1)
	elif event.keycode == KEY_LEFT:
		go_to(page - 1)
	else:
		return
	get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	_page_time += delta
	for r in _rows:
		_animate_row(r)
	if is_ranking_page():
		_animate_podium()
	if auto_advance and not is_ranking_page() and _page_time >= page_seconds(page):
		go_to(page + 1)


## How long a round page stays (its blocks, then a hold).
func page_seconds(index: int) -> float:
	if index >= _pages.size():
		return INF
	var most := 0
	for row in _pages[index]["rows"]:
		most = maxi(most, mini(absi(int(row["gained"])), MAX_BLOCKS))
	return PAGE_INTRO_SECONDS + most * BLOCK_SECONDS + PAGE_HOLD_SECONDS


# =======================================================================
# Drawing
# =======================================================================

func _draw_page() -> void:
	_page_time = 0.0
	_rows.clear()
	for c in _content.get_children():
		_content.remove_child(c)
		c.queue_free()
	_page_label.text = "%d / %d" % [page + 1, page_count()]
	_reason.text = "" if is_ranking_page() else GameManager.game_reason(_pages[page]["game_id"]).to_upper()
	if is_ranking_page():
		_draw_ranking()
	else:
		_draw_round(_pages[page])
	page_changed.emit(page)


func _draw_round(p: Dictionary) -> void:
	var game_id: String = p["game_id"]
	var head := VBoxContainer.new()
	head.alignment = BoxContainer.ALIGNMENT_CENTER
	head.add_theme_constant_override("separation", -4)
	_content.add_child(head)
	var icon := TextureRect.new()
	icon.texture = GameManager.game_icon(game_id)
	icon.custom_minimum_size = Vector2(96, 96)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	head.add_child(icon)
	var title := UiStyle.title(GameManager.game_name(game_id).to_upper(), UiStyle.TEXT, 52)
	title.name = "GameTitle"
	head.add_child(title)
	var event := ""
	for entry in GameManager.state.get("history", []):
		if int(entry.get("round", 0)) == int(p["round"]):
			event = str(entry.get("event", ""))
	head.add_child(UiStyle.body("Tour %d / %d%s" % [p["round"], _pages.size(), "  ·  " + RoundEvents.title(event) if event != "" else ""],
		UiStyle.GOLD if event != "" else UiStyle.TEXT_DIM, 24))
	Juice.punch(icon, 0.6, 0.4)
	AudioManager.play("juice_whoosh", -8.0)

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content.add_child(body)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.alignment = BoxContainer.ALIGNMENT_CENTER
	list.add_theme_constant_override("separation", 8)
	body.add_child(list)
	for i in p["rows"].size():
		var row: Dictionary = p["rows"][i]
		var line := HBoxContainer.new()
		line.name = "Row_" + str(row["peer"])
		line.add_theme_constant_override("separation", 14)
		list.add_child(line)
		line.add_child(PlayerBadge.make(int(row["peer"]), _name_of(str(row["peer"])), 50))
		var name_label := UiStyle.title(_name_of(str(row["peer"])), UiStyle.TEXT, 32)
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		name_label.custom_minimum_size = Vector2(250, 0)
		line.add_child(name_label)
		var total := UiStyle.title(str(row["before"]), UiStyle.TEXT, 34)
		total.name = "Total"
		total.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		total.custom_minimum_size = Vector2(80, 0)
		line.add_child(total)
		var blocks := HBoxContainer.new()
		blocks.name = "Blocks"
		blocks.add_theme_constant_override("separation", 6)
		blocks.alignment = BoxContainer.ALIGNMENT_BEGIN
		line.add_child(blocks)
		_rows.append({"total": total, "blocks": blocks, "row": row, "shown": 0})


## Blocks come out one at a time; the total follows them.
func _animate_row(r: Dictionary) -> void:
	var row: Dictionary = r["row"]
	var gained: int = row["gained"]
	var n := mini(absi(gained), MAX_BLOCKS)
	var t := _page_time - PAGE_INTRO_SECONDS
	var shown := clampi(floori(t / BLOCK_SECONDS) + 1, 0, n) if t >= 0.0 else 0
	if shown == r["shown"] and not (shown == n and r["total"].text != str(row["after"]) and t >= n * BLOCK_SECONDS):
		return
	var blocks: HBoxContainer = r["blocks"]
	while blocks.get_child_count() < shown:
		blocks.add_child(_block(gained < 0, blocks.get_child_count()))
		var step := blocks.get_child_count() - 1
		if gained > 0:
			AudioManager.play_throttled("juice_chip", 0.03, -9.0, ScoreFx.step_pitch(step))
		else:
			AudioManager.play_throttled("juice_tick", 0.03, -8.0, maxf(0.9 - 0.05 * step, 0.4))
		Juice.punch(r["total"], 0.25 + 0.04 * step, 0.18)
		_swirl.kick(0.05)
	r["shown"] = shown
	var done := shown >= n and t >= n * BLOCK_SECONDS
	if done:
		r["total"].text = str(row["after"])
		if absi(gained) > MAX_BLOCKS and blocks.get_node_or_null("More") == null:
			var more := UiStyle.title("%+d" % gained, UiStyle.DANGER if gained < 0 else UiStyle.GOLD, 30)
			more.name = "More"
			blocks.add_child(more)
	else:
		r["total"].text = str(int(row["before"]) + (shown if gained >= 0 else -shown))


func _block(loss: bool, index: int) -> Control:
	var holder := Control.new()
	holder.custom_minimum_size = Vector2(BLOCK_SIZE + 4, BLOCK_SIZE + 4)
	var shadow := ColorRect.new()
	shadow.color = Color(0, 0, 0, 0.55)
	shadow.position = Vector2(4, 4)
	shadow.size = Vector2(BLOCK_SIZE, BLOCK_SIZE)
	holder.add_child(shadow)
	var block := ColorRect.new()
	block.name = "Block"
	block.color = UiStyle.DANGER if loss else ScoreFx.heat_color(0.25 + 0.75 * ScoreFx.heat(index + 1))
	block.size = Vector2(BLOCK_SIZE, BLOCK_SIZE)
	holder.add_child(block)
	return holder


func _draw_ranking() -> void:
	_content.add_child(UiStyle.title("CLASSEMENT FINAL", UiStyle.GOLD, 56))
	var rows: Array = []
	for key in _order:
		rows.append({"peer": key, "score": int(GameManager.state["scores"].get(key, 0))})
	rows.sort_custom(func(a, b): return a["score"] > b["score"] if a["score"] != b["score"] else int(a["peer"]) < int(b["peer"]))
	for row in rows:
		row["place"] = 1 + rows.filter(func(other): return other["score"] > row["score"]).size()
	# Back on this page: the ceremony goes on from where it was.
	var steps := mini(rows.size(), 3)
	var waiting := steps - _landed if Juice.enabled or _landed > 0 else 0  # the first `waiting` ones haven't landed
	if _landed > 0:
		_page_time = 100.0 if waiting <= 0 else maxf(_page_time, float(PODIUM[waiting][0]))

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 24)
	_content.add_child(body)
	_build_podium(body, rows)

	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.alignment = BoxContainer.ALIGNMENT_CENTER
	list.add_theme_constant_override("separation", 10)
	body.add_child(list)
	_rank_lines.clear()
	for i in rows.size():
		var line := _rank_line(rows[i], i)
		list.add_child(line)
		_rank_lines.append(line)
		if i < waiting:
			line.modulate.a = 0.0  # shown when its rat lands
	_build_xp()
	if multiplayer.get_unique_id() == 1:
		var back := Button.new()
		back.name = "BackButton"
		back.text = "RETOUR AU LOBBY"
		back.custom_minimum_size = Vector2(320, 48)
		back.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		UiStyle.style_button(back, UiStyle.ACCENT)
		back.pressed.connect(GameManager.request_return_to_lobby)
		# It ends the results for everyone: not before the podium is done.
		back.disabled = not _ceremony_over()
		_back_button = back
		_content.add_child(back)
	else:
		_content.add_child(UiStyle.body("En attente de l'hôte...", UiStyle.TEXT_DIM))


func _ceremony_over() -> bool:
	return _page_time >= XP_AT + XP_SECONDS or not Juice.enabled


## "1er [badge] Name — LA BALANCE a trahi 4 fois — 23 pts".
func _rank_line(row: Dictionary, i: int) -> Control:
	var peer_id := int(row["peer"])
	var line := HBoxContainer.new()
	line.name = "Rank_%d" % (i + 1)
	line.add_theme_constant_override("separation", 14)
	var place := UiStyle.title("1er" if row["place"] == 1 else "%de" % row["place"], UiStyle.GOLD if row["place"] == 1 else UiStyle.TEXT_DIM, 34)
	place.custom_minimum_size = Vector2(60, 0)
	line.add_child(place)
	line.add_child(PlayerBadge.make(peer_id, _name_of(str(row["peer"])), 48))
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	words.add_theme_constant_override("separation", -6)
	line.add_child(words)
	var me := peer_id == multiplayer.get_unique_id()
	var name_label := UiStyle.title(_name_of(str(row["peer"])) + ("  (vous)" if me else ""), UiStyle.GOLD if row["place"] == 1 else PlayerColors.of(peer_id).lightened(0.25), 34)
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	name_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	words.add_child(name_label)
	for award in GameManager.state.get("awards", []):
		if int(award["peer"]) == peer_id:
			var title := UiStyle.body("%s — %s" % [award["title"], award["text"]], UiStyle.TEAL, 22)
			title.name = "Award"
			title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			words.add_child(title)
			break
	var score := UiStyle.title("%d pts" % row["score"], UiStyle.GOLD if row["place"] == 1 else UiStyle.TEXT, 36)
	score.custom_minimum_size = Vector2(120, 0)
	score.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	line.add_child(score)
	return line


# =======================================================================
# The podium
# =======================================================================

func _build_podium(parent: Control, rows: Array) -> void:
	_stage = RatStage.new()
	_stage.name = "Podium"
	_stage.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_stage.size_flags_stretch_ratio = 1.15
	parent.add_child(_stage)
	_stage.look(Vector3(0, 1.7, -7.4), Vector3(0, 1.2, 0), 33.0, PODIUM_ASPECT)
	var root: Node3D = _stage.stage_root()
	var floor_mesh := DecorKit.merged(root, [[DecorKit.cylinder(3.1, 3.1, 0.06, 40), DecorKit.xf(Vector3(0, -0.03, 0.2))]],
		DecorKit.plain(Color(0.16, 0.05, 0.07), 0.9), "Floor")
	floor_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for i in mini(rows.size(), 3):
		var place: int = rows[i]["place"]  # equals stand as high as each other
		var at: Vector3 = PODIUM[i][1]
		var h: float = PODIUM[place - 1][2]
		DecorKit.merged(root, [[DecorKit.box(Vector3(1.06, h, 0.9)), DecorKit.xf(at + Vector3(0, h / 2.0, 0))]],
			DecorKit.plain(Color(0.42, 0.07, 0.12) if place == 1 else Color(0.24, 0.08, 0.1), 0.7), "Step%d" % (i + 1))
		DecorKit.merged(root, [[DecorKit.box(Vector3(1.1, 0.05, 0.94)), DecorKit.xf(at + Vector3(0, h, 0))]],
			DecorKit.plain(Color(0.85, 0.62, 0.2) if place == 1 else Color(0.6, 0.55, 0.5), 0.4), "Edge%d" % (i + 1))
		var number := Label3D.new()
		number.text = str(place)
		number.font = DecorKit.font("ui")
		number.font_size = 96
		number.pixel_size = 0.0038 if place < 3 else 0.0026
		number.modulate = UiStyle.GOLD if place == 1 else UiStyle.TEXT
		number.position = at + Vector3(0, h * 0.46, -0.47)
		number.rotation.y = PI  # its front is +z, the camera is at -z
		root.add_child(number)
	for i in rows.size():
		var peer_id := int(rows[i]["peer"])
		var clip: String = PODIUM[i][3] if i < 3 else ("emote/5" if i == rows.size() - 1 else "")
		var at := _podium_place(i, rows[i]["place"])
		var rat: Node3D = _stage.add_rat({"hat": PlayerBadge.hat_of(peer_id), "jacket": PlayerColors.jacket(peer_id),
			"at": at, "clip": clip, "yaw": 0.0 if i < 3 else (0.35 if at.x > 0.0 else -0.35)})
		if i < mini(rows.size(), 3) - _landed:  # they land 3rd, 2nd, 1st
			rat.visible = false
			rat.set_meta("lands_at", at)


## Where the i-th of the ranking stands: on a step, else on the floor on
## either side.
static func _podium_place(i: int, place: int) -> Vector3:
	if i < 3:
		return PODIUM[i][1] + Vector3(0, PODIUM[place - 1][2] + 0.025, 0)
	var k := i - 3
	var side := 1.0 if k % 2 == 0 else -1.0
	return Vector3(side * (2.05 + 0.32 * (k / 2)), 0, 0.15 + 0.75 * (k / 2))


func _animate_podium() -> void:
	var steps := mini(_rank_lines.size(), 3)
	if not _drummed and _landed < steps and _page_time >= DRUMROLL_AT:
		_drummed = true
		AudioManager.play("juice_drumroll", -2.0)
	while _landed < steps:
		var i := steps - 1 - _landed  # 3rd, 2nd, 1st
		if _page_time < float(PODIUM[i][0]):
			break
		_land(i)
		_landed += 1
	_animate_xp()
	if is_instance_valid(_back_button) and _back_button.disabled and _ceremony_over():
		_back_button.disabled = false


func _land(i: int) -> void:
	var line: Control = _rank_lines[i]
	if line.modulate.a < 1.0:
		Juice.pop_in(line, 0.0, 1.25)
	if i < _stage.rats.size():
		var rat: Node3D = _stage.rats[i]
		var at: Vector3 = rat.get_meta("lands_at", rat.position)
		rat.visible = true
		rat.position = at + Vector3(0, 2.6, 0)
		var tween := rat.create_tween()
		tween.tween_property(rat, "position", at, 0.32).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tween.tween_callback(func(): rat.bounce(0.65))
	_swirl.kick(1.0 if i == 0 else 0.45)
	if i == 0:
		AudioManager.play("juice_total", -2.0)
		AudioManager.play("juice_fire", -2.0)
		var scores: Dictionary = GameManager.state["scores"]
		var me := str(multiplayer.get_unique_id())
		var mine: bool = scores.has(me) and rank_of(scores, me) == 1
		AudioManager.play("juice_cymbal")
		AudioManager.play("juice_applause", -3.0)
		AudioManager.play("juice_bigwin" if mine else "juice_win", -4.0)
		Juice.confetti(1.0)
		Juice.flash(UiStyle.GOLD, 0.3, 0.6)
		if mine:
			get_tree().create_timer(0.7).timeout.connect(func(): Juice.confetti(1.0))
	else:
		AudioManager.play("juice_slam", -4.0)


# =======================================================================
# My XP
# =======================================================================

func _build_xp() -> void:
	_xp_bar = null
	if _xp.is_empty():
		return
	var row := HBoxContainer.new()
	row.name = "Xp"
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 16)
	_content.add_child(row)
	_xp_label = UiStyle.title("", UiStyle.TEAL, 30)
	_xp_label.name = "XpLabel"
	row.add_child(_xp_label)
	_xp_bar = ProgressBar.new()
	_xp_bar.show_percentage = false
	_xp_bar.max_value = 1.0
	_xp_bar.step = 0.001
	_xp_bar.custom_minimum_size = Vector2(420, 22)
	_xp_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var back := StyleBoxFlat.new()
	back.bg_color = Color(0, 0, 0, 0.55)
	back.border_color = UiStyle.TEXT_DIM
	back.set_border_width_all(2)
	_xp_bar.add_theme_stylebox_override("background", back)
	var fill := StyleBoxFlat.new()
	fill.bg_color = UiStyle.TEAL
	_xp_bar.add_theme_stylebox_override("fill", fill)
	row.add_child(_xp_bar)
	var gain := UiStyle.title("+%d XP" % int(_xp["gain"]), UiStyle.GOLD, 30)
	row.add_child(gain)
	_show_xp(float(_xp["to"]) if _xp_done else float(_xp["from"]))


func _show_xp(amount: float) -> void:
	_xp_label.text = "NIVEAU %d" % Profile.level_for(int(amount))
	_xp_bar.value = Profile.progress(int(amount))


func _animate_xp() -> void:
	if _xp_bar == null or not is_instance_valid(_xp_bar) or _xp_done or _page_time < XP_AT:
		return
	var k := clampf((_page_time - XP_AT) / XP_SECONDS, 0.0, 1.0)
	var before := Profile.level_for(int(lerpf(_xp["from"], _xp["to"], clampf(_xp_bar.get_meta("k", 0.0), 0.0, 1.0))))
	_xp_bar.set_meta("k", k)
	var amount := lerpf(_xp["from"], _xp["to"], k)
	_show_xp(amount)
	AudioManager.play_throttled("juice_tick", 0.07, -12.0, 0.8 + 0.7 * k)
	if Profile.level_for(int(amount)) > before:
		AudioManager.play("juice_levelup")
		Juice.punch(_xp_label, 0.6, 0.4)
		Juice.confetti(0.4)
	if k >= 1.0:
		_xp_done = true
		_toast_hats()


func _toast_hats() -> void:
	for hat in _xp["unlocked"]:
		Juice.toast("Nouveau chapeau : %s (menu principal)" % hat[1], UiStyle.GOLD, 8.0, "juice_levelup")


## The host closed the results before I saw my XP: say it anyway.
func _exit_tree() -> void:
	if not _xp.is_empty() and not _xp_done and GameManager.state["match_state"] == GameManager.MatchState.LOBBY:
		_xp_done = true
		Juice.toast("+%d XP" % int(_xp["gain"]), UiStyle.TEAL, 5.0, "")
		_toast_hats()


func _nav_button(text: String, on_pressed: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(60 if text.length() <= 1 else 180, 40)
	b.focus_mode = Control.FOCUS_NONE
	UiStyle.style_button(b, UiStyle.TEXT_DIM)
	b.pressed.connect(on_pressed)
	return b


func _name_of(peer_key: String) -> String:
	if _names.has(peer_key):
		return str(_names[peer_key])
	var info: Dictionary = NetworkManager.players.get(int(peer_key), {})
	return str(info.get("name", "Joueur %s" % peer_key))
