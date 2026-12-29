extends Node
## Dev-only: the intro cinematic (intro_cinematic.gd) and GameManager's
## INTRO state, offline (the host alone, a fake second player):
##
##     godot --headless --path . res://scripts/dev/intro_test.tscn
##
##   1. The pure parts: the shots in order inside INTRO_SECONDS, the radio's
##      text typed line by line and complete before the end.
##   2. DÉMARRER with the option on: INTRO, the cinematic's scene (the
##      other player has already skipped it). Played
##      out in accelerated time (Engine.time_scale): `finished` exactly once,
##      not skipped, at 30 s; the round starts only then.
##   3. Two players: holding the skip action 0.5 s then letting go does
##      nothing; holding it SKIP_HOLD_SECONDS votes to skip (it goes on playing, the wait
##      "(1 / 2)"); the round waits for the other... who leaves: the round
##      starts.
##   4. The safety limit: nobody finishes, the round starts anyway.
## Prints RESULT_MARKER, then quits.

const RESULT_MARKER := "INTRO_TEST_RESULT"
const Intro := preload("res://scripts/intro/intro_cinematic.gd")
const ROUND_SCENE := "res://scenes/minigame_two_buttons.tscn"

var _problems: Array[String] = []
var _notes: Array[String] = []


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	get_tree().current_scene = null  # GameManager changes scenes beside this node
	get_tree().create_timer(100.0, true, false, true).timeout.connect(func(): _finish("timeout"))

	# 1. Pure parts.
	var last := -1.0
	var ordered := true
	for shot in Intro.SHOTS:
		ordered = ordered and shot[0] > last
		last = shot[0]
	_check(ordered and Intro.SHOTS[0][0] == 0.0 and last < GameManager.INTRO_SECONDS, "plans dans le desordre ou hors des %d s" % int(GameManager.INTRO_SECONDS))
	_check(Intro.radio_text_at(Intro.TYPE_START - 0.1).is_empty(), "la radio parle avant TYPE_START")
	var mid := Intro.radio_text_at(24.0)
	_check(mid.size() >= 2 and mid[0] == Intro.RADIO_LINES[0] and mid.size() < Intro.RADIO_LINES.size(), "texte a 24 s : %s" % [mid])
	var full := Intro.radio_text_at(GameManager.INTRO_SECONDS - 2.0)
	_check(full == Intro.RADIO_LINES, "le message n'est pas fini 2 s avant la fin : %s" % [full])
	# The tutorial (same file: GameManager's skip votes): 80 % of the players.
	var needed := [GameManager.tutorial_skips_needed(2), GameManager.tutorial_skips_needed(4), GameManager.tutorial_skips_needed(5), GameManager.tutorial_skips_needed(8)]
	_check(needed == [2, 4, 4, 7] and GameManager.TUTORIAL_SECONDS >= 30.0, "tuto : votes %s, %.0f s" % [needed, GameManager.TUTORIAL_SECONDS])
	_notes.append("tuto %d s, passe a 80 %% (%s)" % [int(GameManager.TUTORIAL_SECONDS), needed])
	# In play: 2 players, my vote alone doesn't skip it; alone, it does.
	NetworkManager.players = {1: {"name": "Moi", "room": 1}, 2: {"name": "Autre", "room": 2}}
	GameManager.reset_session()
	GameManager._state["tutorial"] = true
	GameManager._state["intro"] = false
	GameManager._state["selected_games"] = ["Game_A"]
	GameManager.request_start_match()
	await _frames(2)
	GameManager.request_skip_tutorial()
	await _frames(2)
	var one_of_two: bool = GameManager.state["match_state"] == GameManager.MatchState.TUTORIAL and GameManager.tutorial_skip_progress() == [1, 2]
	NetworkManager.players.erase(2)
	GameManager._state["tutorial_skips"] = []
	GameManager.request_skip_tutorial()
	await _frames(2)
	_check(one_of_two and GameManager.state["match_state"] == GameManager.MatchState.GAME_ROUND, "tuto : 1 vote sur 2 a passe / 1 sur 1 n'a pas passe")
	await _wait_scene(ROUND_SCENE)
	GameManager.reset_session()
	_notes.append("message complet a %.1f s" % _typed_by())

	# 2. Played out (the other player has already skipped it: the server
	# only waits for me).
	NetworkManager.players = {1: {"name": "Moi", "room": 4}, 2: {"name": "Autre", "room": 2}}
	var intro: Node = await _start_match()
	if intro == null:
		_finish("pas de cinematique")
		return
	GameManager._state["intro_done"].append(2)
	_check(intro.room_number == 4, "chambre %d au lieu de la 4 (celle du joueur)" % intro.room_number)
	var emitted := [0, -1.0, true]  # count, at, skipped
	intro.finished.connect(func(skipped):
		emitted[0] += 1
		emitted[1] = intro.elapsed
		emitted[2] = skipped)
	Engine.time_scale = 8.0
	var round_seen_early := false
	while is_instance_valid(intro) and not intro.done:
		round_seen_early = round_seen_early or GameManager.state["match_state"] != GameManager.MatchState.INTRO
		await get_tree().process_frame
	var played: float = emitted[1]
	var was_skipped: bool = emitted[2]
	await _frames(3)
	Engine.time_scale = 1.0
	_check(emitted[0] == 1, "finished emis %d fois" % emitted[0])
	_check(not was_skipped and played >= GameManager.INTRO_SECONDS, "fin a %.1f s (passee : %s)" % [played, was_skipped])
	_check(not round_seen_early, "le tour a commence avant la fin de la cinematique")
	await _wait_scene(ROUND_SCENE)
	_check(GameManager.state["match_state"] == GameManager.MatchState.GAME_ROUND, "pas de GAME_ROUND apres la cinematique (%d)" % GameManager.state["match_state"])
	_notes.append("jouee jusqu'au bout (%.1f s), finished x1, puis le tour" % played)

	# 3. Two players: hold to skip, then the other one leaves.
	NetworkManager.players = {1: {"name": "Moi", "room": 1}, 2: {"name": "Autre", "room": 2}}
	intro = await _start_match()
	if intro == null:
		_finish("pas de cinematique (2)")
		return
	await _wait(0.4)
	Input.action_press("skip_cinematic")
	await _wait(0.5)
	Input.action_release("skip_cinematic")
	await _frames(3)
	_check(not intro.done and intro.skip_hold == 0.0, "relacher avant 1 s a passe la cinematique (ou l'anneau ne se vide pas)")
	Input.action_press("skip_cinematic")
	await _wait(Intro.SKIP_HOLD_SECONDS + 0.2)
	Input.action_release("skip_cinematic")
	await _frames(3)
	_check(intro.done and intro.skipped and intro.finish_count == 1, "maintenir n'a pas passe (done %s skipped %s x%d)" % [intro.done, intro.skipped, intro.finish_count])
	var t_vote: float = intro.elapsed
	await _frames(5)
	_check(intro.elapsed > t_vote, "la cinematique s'est arretee apres mon vote (elle doit continuer jusqu'au vote de tous)")
	_check(GameManager.state["intro_done"].has(1) and GameManager.state["match_state"] == GameManager.MatchState.INTRO,
		"apres mon passage : intro_done %s, etat %d (le tour ne doit pas commencer : l'autre regarde)" % [GameManager.state["intro_done"], GameManager.state["match_state"]])
	var wait_text: String = intro._wait_label.text
	_check(intro._wait_label.visible and wait_text.contains("(1 / 2)"), "attente '%s'" % wait_text)
	await _wait(1.0)
	_check(GameManager.state["match_state"] == GameManager.MatchState.INTRO, "le tour a commence sans l'autre joueur")
	NetworkManager.players.erase(2)
	NetworkManager.player_list_changed.emit()
	await _wait_scene(ROUND_SCENE)
	_check(GameManager.state["match_state"] == GameManager.MatchState.GAME_ROUND, "le depart du dernier joueur n'a pas lance le tour")
	_notes.append("0,5 s ne passe pas, %.1f s passe, '%s', l'autre part -> le tour" % [Intro.SKIP_HOLD_SECONDS, wait_text])

	# 4. The safety limit.
	NetworkManager.players = {1: {"name": "Moi", "room": 1}, 2: {"name": "Autre", "room": 2}}
	GameManager.intro_safety_seconds = 5.0  # above MIN_SECONDS_TO_PLAY: it does play
	intro = await _start_match()
	if intro == null:
		_finish("pas de cinematique (3)")
		return
	var t0 := Time.get_ticks_msec()
	var cut_at := -1.0
	while get_tree().current_scene == intro:
		if is_instance_valid(intro) and not intro.done:
			cut_at = intro.elapsed
		await get_tree().process_frame
	await _wait_scene(ROUND_SCENE)
	var after := (Time.get_ticks_msec() - t0) / 1000.0
	GameManager.intro_safety_seconds = GameManager.INTRO_SECONDS + GameManager.INTRO_MARGIN_SECONDS
	_check(GameManager.state["match_state"] == GameManager.MatchState.GAME_ROUND and after > 4.0 and after < 8.0, "limite de securite : tour apres %.1f s" % after)
	_check(cut_at > 3.0 and cut_at < GameManager.INTRO_SECONDS, "la cinematique n'etait pas en cours quand la limite l'a coupee (%.1f s)" % cut_at)
	_notes.append("limite de securite : tour apres %.1f s, cinematique coupee a %.1f s" % [after, cut_at])
	_finish("")


## The time the radio's last character is typed.
func _typed_by() -> float:
	var t := Intro.TYPE_START
	while Intro.radio_text_at(t) != Intro.RADIO_LINES and t < 40.0:
		t += 0.05
	return t


## Back to the lobby, the intro on, one game; DÉMARRER. Returns the
## cinematic once its scene is up.
func _start_match() -> Node:
	GameManager.reset_session()
	GameManager._state["intro"] = true
	GameManager._state["selected_games"] = ["Game_A"]
	GameManager.request_start_match()
	await _frames(2)
	_check(GameManager.state["match_state"] == GameManager.MatchState.INTRO, "DEMARRER n'a pas lance INTRO (%d)" % GameManager.state["match_state"])
	await _wait_scene(GameManager.INTRO_SCENE)
	var scene := get_tree().current_scene
	return scene if scene and scene.scene_file_path == GameManager.INTRO_SCENE else null


func _wait_scene(path: String) -> void:
	var deadline := Time.get_ticks_msec() + 20000
	while Time.get_ticks_msec() < deadline:
		var scene := get_tree().current_scene
		if scene and scene.scene_file_path == path:
			await _frames(2)
			return
		await get_tree().process_frame
	_check(false, "scene %s jamais chargee" % path)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout


func _check(ok: bool, problem: String) -> void:
	if not ok:
		_problems.append(problem)
		print("[intro_test] PROBLEME : ", problem)


var _done := false

func _finish(fatal: String) -> void:
	if _done:
		return
	_done = true
	Engine.time_scale = 1.0
	if fatal != "":
		_problems.append(fatal)
	if _problems.is_empty():
		print("%s: OK %s" % [RESULT_MARKER, " ; ".join(_notes)])
	else:
		print("%s: FAIL %s" % [RESULT_MARKER, " | ".join(_problems)])
	await get_tree().create_timer(0.3, true, false, true).timeout
	get_tree().quit(0 if _problems.is_empty() else 1)
