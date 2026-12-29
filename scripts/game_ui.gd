extends CanvasLayer
## In-room overlay for the match loop: Lobby (player count, game-pool
## picker, the intro cinematic and tutorial options, Start Game), Tutorial (the next game's rules
## for GameManager.TUTORIAL_SECONDS, host's "Passer"), Scoreboard (round +
## cumulative scores, host's "Suivant"), and Final Results (recap_ui.gd: a
## page per round played, then the ranking and the host's "Retour au lobby").
##
## Attach by instantiating this script onto a CanvasLayer added under
## room.tscn's Player — see the _setup_game_ui() addition to
## player_look.gd. Purely a read/command layer over GameManager: never
## mutates GameManager.state directly, only calls its request_*()
## functions and redraws from the state_changed signal.
##
## Unlike main.gd's menu, this does NOT paint a full-screen background —
## the 3D room needs to stay visible around it — so each screen is a
## single centered panel, HUD-style.

const UiStyle := preload("res://scripts/ui_style.gd")
const ScoreboardUi := preload("res://scripts/scoreboard_ui.gd")
const PlayerBadge := preload("res://scripts/player_badge.gd")
const PlayerColors := preload("res://scripts/player_colors.gd")
const PixelIcons := preload("res://scripts/pixel_icons.gd")
const RoundEvents := preload("res://scripts/round_events.gd")
const SwirlBack := preload("res://scripts/swirl_back.gd")
const COL_PANEL    := Color(UiStyle.PANEL, 0.9)  # slightly translucent so the room still reads behind it
const COL_ACCENT   := UiStyle.ACCENT
const COL_TEAL     := UiStyle.TEAL
const COL_TEXT     := UiStyle.TEXT
const COL_TEXT_DIM := UiStyle.TEXT_DIM
const COL_DANGER   := UiStyle.DANGER
const COL_GOLD     := UiStyle.GOLD

var _panel: PanelContainer
var _center: CenterContainer
var recap: Control  # recap_ui.gd, while FINAL_RESULTS
var scoreboard: VBoxContainer  # scoreboard_ui.gd, while SCOREBOARD
var _swirl: ColorRect  # behind the scoreboard (swirl_back.gd)
var _known_players: Array = []  # the lobby: who just came in pops
var _content: VBoxContainer
var _error_flash_until := 0.0
var _error_text := ""
## Tab hides the overlay so players can walk around the room and use the
## phone while waiting; it comes back on its own when the match state
## changes (e.g. Lobby -> Scoreboard), so nobody misses a screen.
var _hidden_by_player := false

const PANEL_WIDTH := 500.0
const LOBBY_WIDTH := 1430.0
const TUTORIAL_WIDTH := 860.0
const TILE_SIZE := Vector2(145, 112)  # 9 in a row
var _last_match_state := -1
var _countdown_label: Label  # TUTORIAL: "Début dans 12 s"
## GAME_ROUND seen from room.tscn: everyone else is in the mini-game's scene
## and I'm not (I joined, or came back, while it was running — GameManager's
## RECONNECTION). Shown only after WAIT_PANEL_SECONDS in that state: the
## normal case is a scene change a moment later (Transition's fade).
const WAIT_PANEL_SECONDS := 1.5
var _round_seen_ms := -1
var _waiting_for_round := false


func _ready() -> void:
	layer = 5
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	# STOP, not IGNORE: while any of these screens is up it's meant to be
	# modal — every click on screen should belong to it, not fall through
	# to the 3D world behind (that fall-through, combined with
	# player_look.gd not knowing this overlay existed at all, was the
	# actual cause of clicks re-capturing the camera instead of hitting a
	# button).
	center.mouse_filter = Control.MOUSE_FILTER_STOP
	center.theme = UiStyle.theme()
	add_child(center)
	_center = center

	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", UiStyle.panel_box(COL_ACCENT, COL_PANEL, 26))
	_panel.custom_minimum_size = Vector2(500, 0)
	center.add_child(_panel)

	_content = VBoxContainer.new()
	_content.add_theme_constant_override("separation", 10)
	_panel.add_child(_content)

	GameManager.state_changed.connect(_redraw)
	GameManager.match_start_failed.connect(_on_start_failed)
	NetworkManager.player_list_changed.connect(_redraw)
	_redraw()  # draw whatever the current state already is, don't wait for the next change
	# A client entering the room asks for the state again: a broadcast lost
	# on the way would otherwise leave its overlay on an old screen.
	GameManager.request_state()


func _process(_delta: float) -> void:
	if _countdown_label != null and is_instance_valid(_countdown_label):
		_countdown_label.text = "Le jeu commence dans %d s" % ceili(GameManager.tutorial_seconds_left())
	var in_round: bool = GameManager.state["match_state"] == GameManager.MatchState.GAME_ROUND
	if not in_round:
		_round_seen_ms = -1
	elif _round_seen_ms < 0:
		_round_seen_ms = Time.get_ticks_msec()
	var waiting := in_round and not Transition.is_busy() \
		and Time.get_ticks_msec() - _round_seen_ms >= int(WAIT_PANEL_SECONDS * 1000.0)
	if waiting != _waiting_for_round:
		_waiting_for_round = waiting
		_redraw()


## True while the "Partie en cours" panel is up (tests).
func is_waiting_for_round() -> bool:
	return _waiting_for_round


func _on_start_failed(reason: String) -> void:
	_error_text = reason
	_error_flash_until = Time.get_ticks_msec() / 1000.0 + 4.0
	_redraw()


func _is_host() -> bool:
	return multiplayer.get_unique_id() == 1


func _clear() -> void:
	_countdown_label = null
	scoreboard = null
	for c in _content.get_children():
		c.queue_free()


func _title(text: String, color: Color, size: int = 44) -> Label:
	return UiStyle.title(text, color, size)


func _body(text: String, color: Color = COL_TEXT_DIM) -> Label:
	return UiStyle.body(text, color)


func _button(text: String, color: Color) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size.y = 44
	UiStyle.style_button(b, color)
	return b


## Mirrors call_ui.gd's is_open() — player_look.gd checks this to know
## whether to keep the mouse cursor visible / skip camera-look input.
func is_blocking() -> bool:
	return visible


## _input, not _unhandled_input: Tab is also the GUI's "next focus" key,
## which a focused button would otherwise swallow.
func _input(event: InputEvent) -> void:
	if event.is_action_pressed("scoreboard") and not event.is_echo():
		if GameManager.state["match_state"] == GameManager.MatchState.GAME_ROUND and not _waiting_for_round:
			return
		_hidden_by_player = not _hidden_by_player
		get_viewport().set_input_as_handled()
		_redraw()


func _redraw() -> void:
	if not is_instance_valid(GameManager):
		return
	var match_state: int = GameManager.state["match_state"]
	var entering := match_state != _last_match_state
	if entering:
		_last_match_state = match_state
		_hidden_by_player = false
	visible = (match_state != GameManager.MatchState.GAME_ROUND or _waiting_for_round) and not _hidden_by_player
	var final := match_state == GameManager.MatchState.FINAL_RESULTS
	_center.visible = not final
	if _swirl:
		_swirl.visible = match_state == GameManager.MatchState.SCOREBOARD
	if not final and recap:
		recap.queue_free()
		recap = null
	if not visible:
		return

	match match_state:
		GameManager.MatchState.LOBBY:
			_draw_lobby()
		GameManager.MatchState.SCOREBOARD:
			_draw_scoreboard()
		GameManager.MatchState.FINAL_RESULTS:
			_draw_final_results()
		GameManager.MatchState.TUTORIAL:
			_draw_tutorial()
		GameManager.MatchState.INTRO:
			_draw_intro_wait()
		GameManager.MatchState.GAME_ROUND:
			_draw_round_wait()
	if entering and not final:
		Juice.pop_in(_panel, 0.0, 0.9)


## The lobby (owner's reference, 2026-10-16): big counters, the players,
## then one pixel-art tile per mini-game. The host clicks a tile to take
## that game out of the match or put it back (a dimmed tile = out); the
## others see the same tiles, read-only.
func _draw_lobby() -> void:
	_clear()
	_panel.custom_minimum_size.x = LOBBY_WIDTH
	_content.add_child(_title("SALLE D'ATTENTE", COL_ACCENT, 40))
	_content.add_child(_room_code_row())

	var count := NetworkManager.players.size()
	var stats := HBoxContainer.new()
	stats.alignment = BoxContainer.ALIGNMENT_CENTER
	stats.add_theme_constant_override("separation", 56)
	stats.add_child(_stat("JOUEURS", str(count), COL_TEXT if count >= GameManager.MIN_PLAYERS else COL_DANGER))
	stats.add_child(_stat("MAX", str(NetworkManager.MAX_PLAYERS), COL_TEXT))
	stats.add_child(_rounds_stat())
	_content.add_child(stats)

	# The players, as a line of name tags (the host's in the accent color).
	var names := HFlowContainer.new()
	names.alignment = FlowContainer.ALIGNMENT_CENTER
	names.add_theme_constant_override("h_separation", 10)
	names.add_theme_constant_override("v_separation", 8)
	var newcomers: Array = []
	for peer_id in NetworkManager.players.keys():
		var host: bool = peer_id == 1
		var tag := PanelContainer.new()
		tag.add_theme_stylebox_override("panel", UiStyle.button_box(PlayerColors.of(peer_id), UiStyle.PANEL_HI))
		var tag_row := HBoxContainer.new()
		tag_row.add_theme_constant_override("separation", 10)
		tag.add_child(tag_row)
		tag_row.add_child(PlayerBadge.make(peer_id, NetworkManager.players[peer_id]["name"], 28))
		var tag_label := UiStyle.body(NetworkManager.players[peer_id]["name"] + ("  (hôte)" if host else ""), PlayerColors.of(peer_id).lightened(0.25), 24)
		tag_label.autowrap_mode = TextServer.AUTOWRAP_OFF  # in a flow container it would shrink to one letter wide
		tag_row.add_child(tag_label)
		names.add_child(tag)
		if not _known_players.is_empty() and not _known_players.has(peer_id):
			newcomers.append(tag)
	_content.add_child(names)
	for tag in newcomers:
		Juice.pop_in(tag, 0.05, 0.4)
	if not newcomers.is_empty():
		AudioManager.play("juice_pop")
	_known_players = NetworkManager.players.keys()
	if count < GameManager.MIN_PLAYERS:
		_content.add_child(_body("Il faut au moins %d joueurs pour lancer." % GameManager.MIN_PLAYERS))

	_content.add_child(HSeparator.new())
	var selected: Array = GameManager.state["selected_games"]
	_content.add_child(_title("MINI-JEUX : %d / %d DANS LA PARTIE" % [selected.size(), GameManager.MINIGAME_SCENES.size()], COL_TEAL, 30))
	_content.add_child(UiStyle.body("Cliquez sur un jeu pour le retirer ou le remettre" if _is_host() else "Choisis par l'hôte", COL_TEXT_DIM, 22))
	var tiles := HFlowContainer.new()
	tiles.alignment = FlowContainer.ALIGNMENT_CENTER
	tiles.add_theme_constant_override("h_separation", 8)
	tiles.add_theme_constant_override("v_separation", 10)
	for game_id in GameManager.MINIGAME_SCENES.keys():
		tiles.add_child(_game_tile(game_id, selected.has(game_id), selected.size()))
	_content.add_child(tiles)

	_content.add_child(HSeparator.new())
	var options := HFlowContainer.new()
	options.alignment = FlowContainer.ALIGNMENT_CENTER
	options.add_theme_constant_override("h_separation", 34)
	options.add_theme_constant_override("v_separation", 4)
	for toggle in [_intro_toggle(), _tutorial_toggle(), _events_toggle()]:
		options.add_child(toggle)
	_content.add_child(options)
	if _is_host():
		var start_btn := _button("DÉMARRER", COL_ACCENT)
		start_btn.custom_minimum_size.y = 58
		start_btn.add_theme_font_size_override("font_size", 38)
		start_btn.disabled = count < GameManager.MIN_PLAYERS or selected.is_empty()
		start_btn.pressed.connect(GameManager.request_start_match)
		_content.add_child(start_btn)
	else:
		_content.add_child(_body("En attente que l'hôte lance la partie..."))

	if Time.get_ticks_msec() / 1000.0 < _error_flash_until:
		_content.add_child(_body(_error_text, COL_DANGER))
	_content.add_child(UiStyle.body("[%s] masquer pour se déplacer et utiliser le téléphone — [%s] options" % [
		Controls.key_name("scoreboard"), Controls.key_name("options")], COL_TEXT_DIM, 22))


## The tutorial option: a checkbox for the host, a line for the others.
func _tutorial_toggle() -> Control:
	return _option_toggle("TutorialToggle", "tutorial",
		"Tuto avant chaque jeu (%d s)" % int(GameManager.TUTORIAL_SECONDS), GameManager.request_set_tutorial)


## The intro cinematic option (when the match starts), same way.
func _intro_toggle() -> Control:
	return _option_toggle("IntroToggle", "intro",
		"Cinématique d'intro (%d s)" % int(GameManager.INTRO_SECONDS), GameManager.request_set_intro)


## Surprise events (round_events.gd), and the last round worth double.
func _events_toggle() -> Control:
	return _option_toggle("EventsToggle", "events",
		"Événements surprise + dernier tour doublé", GameManager.request_set_events)


## "CODE : ROOM-1234  [COPIER]": what the others have to type. Only for a
## room that has one (the dev tests' ENet rooms don't).
func _room_code_row() -> Control:
	var row := HBoxContainer.new()
	row.name = "RoomCode"
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 14)
	var code: String = NetworkManager.current_room_code
	row.visible = code != ""
	row.add_child(_title("CODE :", COL_TEXT_DIM, 28))
	row.add_child(_title(code, COL_GOLD, 34))
	var copy := Button.new()
	copy.name = "CopyCode"
	copy.text = "COPIER"
	copy.focus_mode = Control.FOCUS_NONE
	UiStyle.style_button(copy, COL_GOLD)
	copy.pressed.connect(func():
		DisplayServer.clipboard_set(code)
		Juice.toast("Code copié : envoyez-le à vos amis", COL_GOLD, 3.0, "ui_confirm"))
	row.add_child(copy)
	return row


func _option_toggle(node_name: String, key: String, text: String, request: Callable) -> Control:
	var on: bool = GameManager.state.get(key, false)
	if not _is_host():
		var line := UiStyle.body(text + (" : OUI" if on else " : NON"), COL_TEXT if on else COL_TEXT_DIM, 22)
		line.name = node_name
		line.autowrap_mode = TextServer.AUTOWRAP_OFF  # in a flow container it would shrink to one letter wide
		return line
	var box := CheckBox.new()
	box.name = node_name
	box.text = text
	box.focus_mode = Control.FOCUS_NONE
	box.button_pressed = on  # before connecting: no request on build
	box.add_theme_color_override("font_color", COL_TEXT)
	box.toggled.connect(request)
	var row := CenterContainer.new()
	row.add_child(box)
	return row


## TUTORIAL: the next game's icon, name and rules, the countdown, and the
## host's "Passer".
func _draw_tutorial() -> void:
	_clear()
	_panel.custom_minimum_size.x = TUTORIAL_WIDTH
	var round_num: int = GameManager.state["current_round"]
	var game_id: String = GameManager.state["current_game_id"]
	_content.add_child(_title("TOUR %d / %d — COMMENT JOUER" % [round_num, GameManager.total_rounds()], COL_TEAL, 30))
	var head := HBoxContainer.new()
	head.alignment = BoxContainer.ALIGNMENT_CENTER
	head.add_theme_constant_override("separation", 16)
	var icon := TextureRect.new()
	icon.texture = GameManager.game_icon(game_id)
	icon.custom_minimum_size = Vector2(72, 72)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	head.add_child(icon)
	head.add_child(_title(GameManager.game_name(game_id).to_upper(), COL_ACCENT, 48))
	_content.add_child(head)
	_content.add_child(_title(GameManager.game_goal(game_id), COL_TEXT, 30))
	var event: String = GameManager.state.get("event", "")
	if event != "":
		var band := PanelContainer.new()
		band.name = "EventBand"
		band.add_theme_stylebox_override("panel", UiStyle.panel_box(COL_GOLD, Color(COL_GOLD, 0.12), 10))
		var band_box := VBoxContainer.new()
		band_box.add_theme_constant_override("separation", 0)
		band.add_child(band_box)
		band_box.add_child(_title("ÉVÉNEMENT : " + RoundEvents.title(event), COL_GOLD, 32))
		band_box.add_child(UiStyle.body(RoundEvents.text(event), COL_TEXT, 24))
		_content.add_child(band)
	_content.add_child(HSeparator.new())
	for line in GameManager.game_rules(game_id):
		var label := UiStyle.body("•  " + line, COL_TEXT, 26)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		_content.add_child(label)
	_content.add_child(HSeparator.new())
	_countdown_label = _title("", COL_GOLD, 34)
	_countdown_label.name = "TutorialCountdown"
	_content.add_child(_countdown_label)
	_process(0.0)
	# Everyone votes; the round starts at 80 % of the players.
	var progress := GameManager.tutorial_skip_progress()
	var voted: bool = GameManager.state.get("tutorial_skips", []).has(multiplayer.get_unique_id())
	var skip := _button(("PASSER — voté (%d / %d)" if voted else "PASSER (%d / %d)") % progress, COL_TEXT_DIM)
	skip.name = "SkipTutorial"
	skip.disabled = voted
	skip.pressed.connect(GameManager.request_skip_tutorial)
	_content.add_child(skip)


## INTRO seen from room.tscn (normally everyone is in the cinematic's
## scene; only a client whose scene change went missing lands here).
func _draw_intro_wait() -> void:
	_clear()
	_panel.custom_minimum_size.x = PANEL_WIDTH
	_content.add_child(_title("CINÉMATIQUE", COL_ACCENT, 40))
	var progress := GameManager.intro_progress()
	_content.add_child(_body("En attente des autres joueurs... (%d / %d)" % progress, COL_TEXT))


## A mini-game is running and I'm not in it (see WAIT_PANEL_SECONDS): the
## scores so far, and what happens next.
func _draw_round_wait() -> void:
	_clear()
	_panel.custom_minimum_size.x = PANEL_WIDTH
	_content.add_child(_title("PARTIE EN COURS", COL_ACCENT, 40))
	var game_id: String = GameManager.state["current_game_id"]
	_content.add_child(_body("Tour %d / %d — %s" % [
		GameManager.state["current_round"], GameManager.total_rounds(), GameManager.game_name(game_id)], COL_TEXT))
	_content.add_child(_body("Les autres jouent ce mini-jeu. Vous les rejoignez dès qu'il se termine."))
	_content.add_child(HSeparator.new())
	for row in GameManager.get_rankings():
		var peer_id: int = row["peer_id"]
		var me := peer_id == multiplayer.get_unique_id()
		_content.add_child(_body("%s%s — %d pts" % [_player_name(peer_id), "  (vous)" if me else "", row["score"]],
			COL_ACCENT if me else COL_TEXT))
	_content.add_child(HSeparator.new())
	_content.add_child(UiStyle.body("[%s] masquer pour se déplacer et utiliser le téléphone" % Controls.key_name("scoreboard"), COL_TEXT_DIM, 22))


## A player's name: connected, else the one they had in this match.
func _player_name(peer_id: int) -> String:
	var info: Dictionary = NetworkManager.players.get(peer_id, {})
	var names: Dictionary = GameManager.state.get("names", {})
	return str(info.get("name", names.get(str(peer_id), "Joueur %d" % peer_id)))


## "TOURS : 10" — with "-" / "+" for the host (GameManager.ROUND_CHOICES).
func _rounds_stat() -> Control:
	var rounds := GameManager.total_rounds()
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.add_child(_title("TOURS :", COL_TEXT_DIM, 34))
	if not _is_host():
		row.add_child(_title(str(rounds), COL_TEXT, 34))
		return row
	var choices: Array = GameManager.ROUND_CHOICES
	var at: int = choices.find(rounds)
	for step in [-1, 1]:
		if step == 1:
			row.add_child(_title(str(rounds), COL_TEXT, 34))
		var b := Button.new()
		b.name = "RoundsLess" if step == -1 else "RoundsMore"
		b.text = "-" if step == -1 else "+"
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(36, 36)
		UiStyle.style_button(b, COL_TEAL)
		var target: int = at + step
		b.disabled = target < 0 or target >= choices.size()
		if not b.disabled:
			b.pressed.connect(func(): GameManager.request_set_rounds(choices[target]))
		row.add_child(b)
	return row


## "JOUEURS : 7", big, like the reference.
func _stat(label: String, value: String, value_color: Color) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.add_child(_title(label + " :", COL_TEXT_DIM, 34))
	row.add_child(_title(value, value_color, 34))
	return row


## One mini-game: its icon (24 px drawn at 3x, nearest) and name. In the
## match = lit, accent border; out = dimmed, "RETIRÉ". A toggle button for
## the host (the server decides: a refused click is undone by the next
## redraw, e.g. taking out the last game), read-only for everyone else.
func _game_tile(game_id: String, on: bool, selected_count: int) -> Button:
	var tile := Button.new()
	tile.name = "Tile_" + game_id
	tile.set_meta("game_id", game_id)
	tile.toggle_mode = true
	tile.button_pressed = on  # before connecting: no request on build
	tile.focus_mode = Control.FOCUS_NONE
	tile.custom_minimum_size = TILE_SIZE
	tile.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	tile.disabled = not _is_host()
	tile.tooltip_text = GameManager.game_name(game_id)
	if _is_host() and on and selected_count <= 1:
		tile.tooltip_text += " — il faut garder au moins un jeu"
	var idle := UiStyle.button_box(COL_ACCENT if on else COL_TEXT_DIM.darkened(0.45), UiStyle.PANEL_HI if on else UiStyle.PANEL)
	var hover := UiStyle.button_box(COL_TEAL, UiStyle.PANEL_HI)
	for state in ["normal", "pressed", "disabled", "hover_pressed"]:
		tile.add_theme_stylebox_override(state, idle)
	tile.add_theme_stylebox_override("hover", hover if _is_host() else idle)
	if _is_host():
		tile.add_theme_stylebox_override("hover_pressed", hover)

	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 2)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tile.add_child(box)
	var icon := TextureRect.new()
	icon.texture = GameManager.game_icon(game_id)
	icon.custom_minimum_size = Vector2(60, 60)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	icon.modulate = Color.WHITE if on else Color(0.45, 0.4, 0.42, 0.55)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(icon)
	var label := UiStyle.body(GameManager.game_name(game_id), COL_TEXT if on else COL_TEXT_DIM, 17)
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(label)
	var few := not GameManager.playable(game_id, NetworkManager.players.size())
	var status := UiStyle.body("RETIRÉ" if not on else ("DÈS %d JOUEURS" % GameManager.MINIGAME_MIN_PLAYERS[game_id] if few else ""),
		COL_GOLD if on else COL_DANGER, 18)
	if few:
		tile.tooltip_text += " — à partir de %d joueurs" % GameManager.MINIGAME_MIN_PLAYERS[game_id]
	status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(status)

	tile.toggled.connect(func(_pressed): GameManager.request_toggle_game(game_id))
	return tile


## scoreboard_ui.gd, kept while it's the same round (a READY vote redraws
## this overlay: the animation mustn't start again).
func _draw_scoreboard() -> void:
	if scoreboard != null and is_instance_valid(scoreboard) and scoreboard.round_num == int(GameManager.state["current_round"]):
		scoreboard.refresh()
		return
	_clear()
	_panel.custom_minimum_size.x = ScoreboardUi.WIDTH
	scoreboard = ScoreboardUi.new()
	scoreboard.name = "Scoreboard"
	if _swirl == null:
		_swirl = SwirlBack.make(0.86)
		add_child(_swirl)
		move_child(_swirl, 0)
	scoreboard.swirl = _swirl
	_content.add_child(scoreboard)


## The full-screen recap (recap_ui.gd); kept across redraws (its pages
## run on their own), refreshed with the latest state.
func _draw_final_results() -> void:
	if recap == null:
		recap = Control.new()
		recap.name = "Recap"
		recap.set_script(load("res://scripts/recap_ui.gd"))
		add_child(recap)
	else:
		recap.refresh_data()
