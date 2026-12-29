extends Node
## Dev-only, headless: the counting of points (score_fx.gd, score_tally.gd,
## scoreboard_ui.gd). It must NEVER show anything but the real points:
##   1. pitches climb, a run never lasts longer than its budget;
##   2. the facts shouted next to a gain are true;
##   3. the scoreboard's cues, played to the end or cut by a click, leave the
##      real gain and total on every row (also in a "double" round);
##   4. score_tally.gd counts to n, for gains, losses, doubled ones and 0.
## Prints RESULT_MARKER (check_project.sh reads it).

const RESULT_MARKER := "SCORE_FX_TEST_RESULT"
const ScoreFx := preload("res://scripts/score_fx.gd")
const ScoreboardUi := preload("res://scripts/scoreboard_ui.gd")

var _problems: Array[String] = []


func _ready() -> void:
	_test_rhythm()
	_test_facts()
	await _test_board()
	await _test_tally()
	print("%s: %s %s" % [RESULT_MARKER, "OK" if _problems.is_empty() else "FAIL",
		"rythme, faits, tableau, comptage" if _problems.is_empty() else "; ".join(_problems)])
	get_tree().quit(0 if _problems.is_empty() else 1)


func _check(ok: bool, problem: String) -> void:
	if not ok:
		_problems.append(problem)


func _test_rhythm() -> void:
	for i in range(1, ScoreFx.MAX_STEP + 1):
		_check(ScoreFx.step_pitch(i) > ScoreFx.step_pitch(i - 1), "note %d pas plus haute" % i)
	_check(is_equal_approx(ScoreFx.step_pitch(0), 1.0) and is_equal_approx(ScoreFx.step_pitch(7), 2.0), "gamme")
	for n in [1, 3, 10, 67]:
		var whole := 0.0
		for i in n:
			whole += ScoreFx.step_seconds(i, n)
		_check(whole <= 1.41, "%d points comptes en %.2f s" % [n, whole])


func _test_facts() -> void:
	var history := [{"scores": {"1": 1, "2": 0}}, {"scores": {"1": 2, "2": 0}}, {"scores": {"1": 1, "2": 0}}, {"scores": {"1": 3, "2": 5, "3": 0}}]
	var rows: Array = ScoreboardUi.standings({"1": 7, "2": 5, "3": 6}, {"1": 3, "2": 5, "3": 0})
	var by := {}
	for r in rows:
		by[r["peer"]] = ScoreFx.facts(history, r, rows, 9)
	_check(by[1] == ["SÉRIE DE 4", "RECORD PERSO"], "faits de 1 : %s" % [by[1]])
	_check(by[2] == ["ENFIN !", "MEILLEUR COUP"], "faits de 2 : %s" % [by[2]])
	_check(by[3] == [], "faits de 3 : %s" % [by[3]])
	rows = ScoreboardUi.standings({"1": 4, "2": 5, "3": 9}, {"1": 0, "2": 0, "3": 9})
	_check(ScoreFx.facts([{"scores": {"3": 9}}], rows.filter(func(r): return r["peer"] == 3)[0], rows).has("REMONTADA"), "remontada")
	_check(ScoreFx.streak_of([1, 0, 2, 3]) == 2 and ScoreFx.streak_of([1, -1]) == 0 and ScoreFx.streak_of([]) == 0, "serie")
	# A tie for the best isn't "the best".
	rows = ScoreboardUi.standings({"1": 3, "2": 3}, {"1": 3, "2": 3})
	_check(ScoreFx.facts([{"scores": {"1": 3, "2": 3}}], rows[0], rows).is_empty(), "meilleur coup ex aequo")


func _test_board() -> void:
	for event in ["", "double"]:
		for click in [false, true]:
			NetworkManager.players = {1: {"name": "A", "room": 1}, 2: {"name": "B", "room": 2}, 3: {"name": "C", "room": 3}, 4: {"name": "D", "room": 4}}
			var last := {"1": 6, "2": -2, "3": 0, "4": 2}
			GameManager.state.merge({"match_state": GameManager.MatchState.SCOREBOARD, "current_round": 1, "current_game_id": "Game_A", "event": event,
				"scores": {"1": 6, "2": 3, "3": 1, "4": 9}, "last_round_scores": last, "history": [{"round": 1, "scores": last}]}, true)
			var board: Node = ScoreboardUi.new()
			add_child(board)
			await get_tree().process_frame
			if click:
				board.finish_now()
			else:
				for i in 400:
					if board.settled:
						break
					board._process(0.02)
			await get_tree().process_frame
			await get_tree().process_frame
			var label := "%s%s" % [event, " + clic" if click else ""]
			_check(board.settled, label + " : jamais fini")
			for r in board.rows:
				var gained: int = r["gained"]
				_check(r["gain"].text == ("%+d" % gained if gained != 0 else "·"), "%s : gain affiche %s pour %d" % [label, r["gain"].text, gained])
				_check(int(r["total"].text) == int(r["after"]), "%s : total affiche %s pour %d" % [label, r["total"].text, r["after"]])
			board.queue_free()
			await get_tree().process_frame


func _test_tally() -> void:
	Juice.enabled = true
	Juice.build()
	for spec in [[5, 1], [3, 2], [-3, 1], [-2, 2], [0, 1], [1, 1]]:
		var n: int = spec[0] * spec[1]
		Juice.points(n, "raison", false, spec[1])
		var tally: Node = Juice._points_root.get_child(Juice._points_root.get_child_count() - 1)
		_check(tally.total() == n, "compteur prevu %d pour %d" % [tally.total(), n])
		var steps := {}
		var deadline := Time.get_ticks_msec() + 4000
		while is_instance_valid(tally) and Time.get_ticks_msec() < deadline:
			steps[tally._shown] = true
			await get_tree().process_frame
			if is_instance_valid(tally) and tally._shown == n and steps.size() >= absi(spec[0]) + (1 if spec[1] > 1 else 0):
				steps[n] = true
				break
		_check(steps.size() >= absi(spec[0]) and steps.has(n), "%d x%d : affiche %s" % [spec[0], spec[1], steps.keys()])
		Juice.clear()
		await get_tree().process_frame
	Juice.enabled = false
