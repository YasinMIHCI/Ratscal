extends CanvasLayer
## HOLD the "scoreboard" action (Tab), in every scene with a player:
##   - the match scores (owner, 2026-10-19: "voir le scoreboard sur tous les
##     jeux en appuyant sur Tab"): GameManager.state, the totals BEFORE this
##     round (the mini-game's own points land at its end);
##   - the voices (owner, 2026-10-25: "une table de son avec le son de tous
##     les joueurs"): a slider per other player, 0..200 % (0 = muted), my
##     own mix — VoiceChannel.set_peer_volume(), saved by player name;
##   - the rules of the mini-game being played or about to be (2026-11-16:
##     once the tutorial is gone there was no way to read them again):
##     GameManager.game_rules(), in a second column.
## While held it's interactive: the cursor shows and the camera stops
## (player_look.gd's _is_ui_open() lists it; the full-rect root STOPs the
## mouse). Release Tab: gone. In room.tscn Tab first hides the lobby
## overlay (game_ui.gd): the panel only shows while that overlay is hidden.

const UiStyle := preload("res://scripts/ui_style.gd")
const PlayerBadge := preload("res://scripts/player_badge.gd")
const PlayerColors := preload("res://scripts/player_colors.gd")
const RoundEvents := preload("res://scripts/round_events.gd")

## Set by player_look.gd: room.tscn's lobby overlay (null elsewhere).
var game_ui: CanvasLayer

var _root: Control
var _panel: PanelContainer
var _content: VBoxContainer
var _rules: VBoxContainer  # the second column, hidden when there's no game
var _shown_key := ""
var sliders: Dictionary = {}  # peer_id -> HSlider (tests)


func _ready() -> void:
	layer = 4  # under the phone (6), options (7) and the mini-games' sheets
	_root = CenterContainer.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP  # interactive while shown (CLAUDE.md §5)
	_root.theme = UiStyle.theme()
	_root.visible = false
	add_child(_root)
	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", UiStyle.panel_box(UiStyle.TEAL, Color(UiStyle.PANEL, 0.94), 22))
	_root.add_child(_panel)
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 28)
	_panel.add_child(columns)
	_content = VBoxContainer.new()
	_content.custom_minimum_size = Vector2(560, 0)
	_content.add_theme_constant_override("separation", 6)
	columns.add_child(_content)
	_rules = VBoxContainer.new()
	_rules.name = "Rules"
	_rules.custom_minimum_size = Vector2(430, 0)
	_rules.add_theme_constant_override("separation", 8)
	columns.add_child(_rules)
	GameManager.state_changed.connect(func(): _shown_key = "")
	NetworkManager.player_list_changed.connect(func(): _shown_key = "")


func is_shown() -> bool:
	return _root.visible


func _process(_delta: float) -> void:
	var want := Input.is_action_pressed("scoreboard") and (game_ui == null or not game_ui.visible)
	if want != _root.visible:
		_root.visible = want
		if not want:
			_shown_key = ""  # rebuilt fresh next time (names, volumes)
	if want and _shown_key != "drawn":
		_build_rows()
		_shown_key = "drawn"


func _build_rows() -> void:
	for c in _content.get_children():
		c.queue_free()
	sliders.clear()
	var round_num: int = int(GameManager.state.get("current_round", 0))
	_content.add_child(UiStyle.title("SCORES — Tour %d / %d" % [round_num, GameManager.total_rounds()], UiStyle.TEAL, 36))
	var game_id: String = GameManager.state.get("current_game_id", "")
	if game_id != "" and GameManager.state.get("match_state", 0) == GameManager.MatchState.GAME_ROUND:
		_content.add_child(UiStyle.body("En cours : %s (points ajoutés à la fin)" % GameManager.game_name(game_id), UiStyle.TEXT_DIM, 22))
	_content.add_child(HSeparator.new())
	var rankings := GameManager.get_rankings()
	if rankings.is_empty():
		_content.add_child(UiStyle.body("Pas encore de scores.", UiStyle.TEXT_DIM))
	var names: Dictionary = GameManager.state.get("names", {})
	for i in rankings.size():
		var peer_id: int = rankings[i]["peer_id"]
		var info: Dictionary = NetworkManager.players.get(peer_id, {})
		var player_name: String = info.get("name", names.get(str(peer_id), "Joueur %d" % peer_id))
		var me := peer_id == multiplayer.get_unique_id()
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		row.add_child(PlayerBadge.make(peer_id, player_name, 30))
		var label := UiStyle.body("%d.  %s%s — %d pts" % [i + 1, player_name, "  (vous)" if me else "", rankings[i]["score"]],
			UiStyle.GOLD if i == 0 else PlayerColors.of(peer_id).lightened(0.25), 28)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(label)
		_content.add_child(row)

	# The voices: every other player, my own mix.
	_content.add_child(HSeparator.new())
	_content.add_child(UiStyle.title("VOIX DES JOUEURS", UiStyle.TEAL, 30))
	var ids: Array = NetworkManager.players.keys()
	ids.sort()
	var any := false
	for peer_id in ids:
		if peer_id == multiplayer.get_unique_id():
			continue
		any = true
		_content.add_child(_volume_row(peer_id, str(NetworkManager.players[peer_id].get("name", "Joueur %d" % peer_id))))
	if not any:
		_content.add_child(UiStyle.body("Personne d'autre pour l'instant.", UiStyle.TEXT_DIM))
	_content.add_child(UiStyle.body("Relâchez %s pour fermer" % Controls.key_name("scoreboard"), UiStyle.TEXT_DIM, 20))
	_build_rules()


## The rules of the current mini-game (playing it, or its tutorial), "" else.
func rules_game_id() -> String:
	var match_state: int = GameManager.state.get("match_state", 0)
	if match_state != GameManager.MatchState.GAME_ROUND and match_state != GameManager.MatchState.TUTORIAL:
		return ""
	return GameManager.state.get("current_game_id", "")


func _build_rules() -> void:
	for c in _rules.get_children():
		c.queue_free()
	var game_id := rules_game_id()
	_rules.visible = game_id != ""
	if game_id == "":
		return
	_rules.add_child(UiStyle.title("RÈGLES", UiStyle.TEAL, 36))
	var head := HBoxContainer.new()
	head.alignment = BoxContainer.ALIGNMENT_CENTER
	head.add_theme_constant_override("separation", 12)
	var icon := TextureRect.new()
	icon.texture = GameManager.game_icon(game_id)
	icon.custom_minimum_size = Vector2(48, 48)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	head.add_child(icon)
	head.add_child(UiStyle.title(GameManager.game_name(game_id), UiStyle.ACCENT, 30))
	_rules.add_child(head)
	var event: String = GameManager.state.get("event", "")
	if event != "":
		var news := UiStyle.body("%s — %s" % [RoundEvents.title(event), RoundEvents.text(event)], UiStyle.GOLD, 24)
		news.custom_minimum_size.x = 430
		_rules.add_child(news)
	_rules.add_child(HSeparator.new())
	for line in GameManager.game_rules(game_id):
		var label := UiStyle.body("•  " + line, UiStyle.TEXT, 22)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		label.custom_minimum_size.x = 430
		_rules.add_child(label)


func _volume_row(peer_id: int, player_name: String) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var label := UiStyle.body(player_name, UiStyle.TEXT, 24)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	label.clip_text = true
	label.custom_minimum_size.x = 180
	label.add_theme_color_override("font_color", PlayerColors.of(peer_id).lightened(0.25))
	row.add_child(label)
	var minus := _small_button("-")
	row.add_child(minus)
	var slider := HSlider.new()
	slider.name = "Volume%d" % peer_id
	slider.min_value = 0.0
	slider.max_value = VoiceChannel.PEER_VOLUME_MAX
	slider.step = 0.1
	slider.focus_mode = Control.FOCUS_NONE
	slider.custom_minimum_size = Vector2(170, 28)
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.value = VoiceChannel.get_peer_volume(peer_id)
	row.add_child(slider)
	var plus := _small_button("+")
	row.add_child(plus)
	var value := UiStyle.body("", UiStyle.TEXT_DIM, 24)
	value.custom_minimum_size.x = 80
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(value)
	var show := func(v: float) -> void:
		value.text = "muet" if v <= 0.001 else "%d %%" % roundi(v * 100.0)
		value.add_theme_color_override("font_color", UiStyle.DANGER if v <= 0.001 else UiStyle.TEXT_DIM)
	show.call(slider.value)
	slider.value_changed.connect(func(v: float) -> void:
		VoiceChannel.set_peer_volume(peer_id, v)
		show.call(v))
	minus.pressed.connect(func(): slider.value = maxf(slider.value - 0.1, 0.0))
	plus.pressed.connect(func(): slider.value = minf(slider.value + 0.1, VoiceChannel.PEER_VOLUME_MAX))
	sliders[peer_id] = slider
	return row


func _small_button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(36, 32)
	UiStyle.style_button(b, UiStyle.TEXT_DIM)
	return b
