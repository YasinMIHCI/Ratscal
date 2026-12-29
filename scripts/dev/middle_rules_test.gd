extends Node
## Dev-only: "Le nombre du milieu"'s rules, with the SERVER's own pure
## functions (minigame_middle.gd parse_number(), average(), winners(),
## compute_points(), format_number()), offline:
##
##     godot --headless --path . res://scripts/dev/middle_rules_test.tscn
##
## The owner's example (1, 70, 80, 1000 -> 80 wins +3), a tie (all win),
## nobody, one number, players without a number, negative / decimal /
## huge numbers, what the text field accepts, random games against a
## brute-force count, 2:30. Prints RESULT_MARKER, then quits.

const RESULT_MARKER := "MIDDLE_RULES_RESULT"
const Middle := preload("res://scripts/minigame_middle.gd")

var _problems: Array[String] = []


func _ready() -> void:
	var p := Middle.POINTS
	_check(Middle.compute_points({1: 1.0, 2: 70.0, 3: 80.0, 4: 1000.0}, [1, 2, 3, 4]) == {1: 0, 2: 0, 3: p, 4: 0}, "l'exemple du proprietaire")
	_check(is_equal_approx(Middle.average({1: 1.0, 2: 70.0, 3: 80.0, 4: 1000.0}), 287.75), "moyenne de l'exemple")
	_check(Middle.compute_points({1: 10.0, 2: 20.0}, [1, 2]) == {1: p, 2: p}, "egalite a deux")
	_check(Middle.compute_points({1: 5.0, 2: 5.0, 3: 5.0}, [1, 2, 3]) == {1: p, 2: p, 3: p}, "tous le meme nombre")
	_check(Middle.compute_points({}, [1, 2]) == {1: 0, 2: 0}, "aucun nombre")
	_check(Middle.compute_points({2: -3.0}, [1, 2, 3]) == {1: 0, 2: p, 3: 0}, "un seul nombre, des joueurs sans nombre")
	_check(Middle.compute_points({1: -100.0, 2: 0.5, 3: 2.25}, [1, 2, 3]) == {1: 0, 2: p, 3: 0}, "negatifs et decimaux (moyenne -32,4 : 0,5 gagne)")
	_check(Middle.compute_points({1: 1e300, 2: -1e300, 3: 5.0}, [1, 2, 3]) == {1: 0, 2: 0, 3: p}, "nombres enormes (sans debordement)")
	var nums := {1: 3.0, 2: 9.0}
	Middle.compute_points(nums, [1, 2])
	_check(nums == {1: 3.0, 2: 9.0}, "compute_points a modifie ses arguments")

	# The text field.
	for ok_case in [["42", 42.0], ["-7", -7.0], ["3,5", 3.5], ["3.5", 3.5], [" 1 0 0 ", 100.0], ["+12", 12.0], ["0", 0.0],
			["-100", -100.0], ["100", 100.0], ["-99,75", -99.75]]:
		var r := Middle.parse_number(ok_case[0])
		_check(r["ok"] and is_equal_approx(r["value"], ok_case[1]), "saisie '%s' -> %s" % [ok_case[0], r])
	for bad in ["", "abc", "1,2,3", "--4", "4-", "1e5", "12a", "-", ",", "1" .repeat(400), "101", "-100,01", "100.5", "1 000 000", "9".repeat(300)]:
		_check(not Middle.parse_number(bad)["ok"], "saisie '%s' acceptee" % bad.left(20))
	# The limit (owner 2026-10-19): -100..100, said as such.
	_check(Middle.parse_number("150")["error"] == "Entre -100 et 100" and Middle.parse_number("abc")["error"] == "Ce n'est pas un nombre",
		"messages d'erreur %s / %s" % [Middle.parse_number("150")["error"], Middle.parse_number("abc")["error"]])
	_check(Middle.in_range(-100.0) and Middle.in_range(100.0) and not Middle.in_range(100.001) and not Middle.in_range(NAN), "in_range()")
	_check(Middle.format_number(80.0) == "80" and Middle.format_number(287.75) == "287,75" and Middle.format_number(-3.5) == "-3,5",
		"affichage %s %s %s" % [Middle.format_number(80.0), Middle.format_number(287.75), Middle.format_number(-3.5)])

	# Random games against a brute-force count.
	var rng := RandomNumberGenerator.new()
	rng.seed = 8
	var games := 0
	for n in range(2, 9):
		var players: Array = range(n)
		for k in 1000:
			var numbers := {}
			for id in players:
				if rng.randf() < 0.9:
					numbers[id] = float(rng.randi_range(-50, 500))
			var got := Middle.compute_points(numbers, players)
			var avg := 0.0
			for v in numbers.values():
				avg += v
			avg = avg / numbers.size() if not numbers.is_empty() else 0.0
			var best := INF
			for v in numbers.values():
				best = minf(best, absf(v - avg))
			for id in players:
				var want := p if numbers.has(id) and absf(absf(numbers[id] - avg) - best) < 1e-9 else 0
				if got[id] != want:
					_check(false, "%d joueurs : %d a %d au lieu de %d (%s)" % [n, id, got[id], want, numbers])
			games += 1
			if not _problems.is_empty():
				break
	# The field only takes what a number is made of (owner 2026-10-24).
	for spec in [["4a2", "42"], ["-3,5x", "-3,5"], ["1-2", "12"], ["3.1.4", "3.14"], ["abc", ""], ["--7", "-7"], [" 1 0 ", "10"]]:
		_check(Middle.number_chars(spec[0]) == spec[1], "champ : '%s' -> '%s' (attendu '%s')" % [spec[0], Middle.number_chars(spec[0]), spec[1]])
	_check(Middle.GAME_SECONDS == 150.0, "la manche dure %.0f s, pas 2:30" % Middle.GAME_SECONDS)
	_check(Middle.reveal_seconds(8) <= 15.0, "revelation trop longue a 8 (%.1f s)" % Middle.reveal_seconds(8))

	if _problems.is_empty():
		print("%s: OK exemple du proprietaire (80 gagne), egalites, aucun, un seul, negatifs/decimaux/enormes, saisie (lettres bloquees), %d parties au hasard (2 a 8), 2:30" % [RESULT_MARKER, games])
	else:
		print("%s: FAIL %s" % [RESULT_MARKER, "; ".join(_problems.slice(0, 8))])
	get_tree().quit(0 if _problems.is_empty() else 1)


func _check(ok: bool, problem: String) -> void:
	if not ok:
		_problems.append(problem)
