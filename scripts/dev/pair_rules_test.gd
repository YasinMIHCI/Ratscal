extends Node
## Dev-only: "On fait la paire"'s rule, with the SERVER's own pure functions
## (minigame_pair.gd mutual_pairs(), compute_points()), offline:
##
##     godot --headless --path . res://scripts/dev/pair_rules_test.tscn
##
## The owner's example (A -> B, B -> C, C -> B: A 0, B and C +2), a mutual
## pair, nobody returned, everyone in pairs (8), a triangle, no choice,
## choosing yourself, a leaver, the arguments untouched, and random
## choices for 2 to 8 players against a brute-force count. Prints
## RESULT_MARKER, then quits.

const RESULT_MARKER := "PAIR_RULES_RESULT"
const Pair := preload("res://scripts/minigame_pair.gd")

var _problems: Array[String] = []


func _ready() -> void:
	var p := Pair.POINTS
	var a := 11
	var b := 12
	var c := 13
	var d := 14
	_check(Pair.compute_points({a: b, b: c, c: b}, [a, b, c]) == {a: 0, b: p, c: p}, "l'exemple du proprietaire")
	_check(Pair.compute_points({a: b, b: a}, [a, b, c]) == {a: p, b: p, c: 0}, "une paire reciproque")
	_check(Pair.compute_points({a: b, c: d}, [a, b, c, d]) == {a: 0, b: 0, c: 0, d: 0}, "choix non rendus")
	_check(Pair.compute_points({a: b, b: c, c: a}, [a, b, c]) == {a: 0, b: 0, c: 0}, "un triangle")
	_check(Pair.compute_points({}, [a, b]) == {a: 0, b: 0}, "aucun choix")
	_check(Pair.compute_points({a: a}, [a, b]) == {a: 0, b: 0}, "se choisir soi-meme")
	var eight := {}
	for i in 4:
		eight[100 + 2 * i] = 101 + 2 * i
		eight[101 + 2 * i] = 100 + 2 * i
	var pts := Pair.compute_points(eight, eight.keys())
	_check(pts.values().count(p) == 8, "8 joueurs en 4 paires : %s" % pts)
	_check(Pair.mutual_pairs(eight) == [[100, 101], [102, 103], [104, 105], [106, 107]], "les paires %s" % [Pair.mutual_pairs(eight)])
	# A leaver: still in the server's players (scored), their choice counts.
	_check(Pair.compute_points({a: 99, 99: a}, [a, 99]) == {a: p, 99: p}, "joueur parti")
	var choices := {a: b, b: a}
	var players := [a, b]
	Pair.compute_points(choices, players)
	_check(choices == {a: b, b: a} and players == [a, b], "compute_points a modifie ses arguments")

	# Random choices against a brute-force count.
	var rng := RandomNumberGenerator.new()
	rng.seed = 2
	var games := 0
	for n in range(2, 9):
		var ids: Array = range(200, 200 + n)
		for k in 1000:
			var ch := {}
			for id in ids:
				if rng.randf() < 0.85:
					var other: int = ids[rng.randi_range(0, n - 1)]
					if other != id:
						ch[id] = other
			var got := Pair.compute_points(ch, ids)
			for id in ids:
				var want := p if ch.has(id) and ch.get(ch[id], -1) == id else 0
				if got[id] != want:
					_check(false, "%d joueurs : %d a %d au lieu de %d (%s)" % [n, id, got[id], want, ch])
			games += 1
			if not _problems.is_empty():
				break
	_check(Pair.GAME_SECONDS == 150.0, "la manche dure %.0f s, pas 2:30" % Pair.GAME_SECONDS)
	_check(Pair.reveal_seconds(8) <= 15.0, "revelation trop longue a 8 (%.1f s)" % Pair.reveal_seconds(8))

	if _problems.is_empty():
		print("%s: OK exemple du proprietaire, paire, non rendus, triangle, soi-meme, 4 paires a 8, parti, %d tirages au hasard (2 a 8), 2:30" % [RESULT_MARKER, games])
	else:
		print("%s: FAIL %s" % [RESULT_MARKER, "; ".join(_problems.slice(0, 8))])
	get_tree().quit(0 if _problems.is_empty() else 1)


func _check(ok: bool, problem: String) -> void:
	if not ok:
		_problems.append(problem)
