extends Node
## Dev-only: "Le clown"'s rules, with the SERVER's own pure functions
## (minigame_clown.gd draw_looks(), differences(), describe(),
## compute_points()), offline:
##
##     godot --headless --path . res://scripts/dev/clown_rules_test.tscn
##
## 14 000 draws for 2 to 8 players: everyone but one wears the common look,
## the odd one differs in exactly ODD_CHANGES parts (always a real option),
## each player is the odd one about 1 time in n, each part changes about
## ODD_CHANGES / 6 of the time, the argument untouched. Points: everyone
## right, nobody, the odd one naming themselves, no answer, a leaver.
## Prints RESULT_MARKER, then quits.

const RESULT_MARKER := "CLOWN_RULES_RESULT"
const Clown := preload("res://scripts/minigame_clown.gd")
const RatOutfit := preload("res://scripts/house/rat_outfit.gd")
const DRAWS := 2000

var _problems: Array[String] = []


func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var total := 0
	var part_changes := {}
	for part in RatOutfit.COSTUME_PARTS:
		part_changes[part] = 0
	for n in range(2, 9):
		var players: Array = range(30, 30 + n)
		var copy := players.duplicate()
		var odd_count := {}
		for k in DRAWS:
			var d := Clown.draw_looks(players, rng)
			total += 1
			var diff := Clown.differences(d["base"], d["odd_look"])
			if diff.size() != Clown.ODD_CHANGES or diff != Clown.differences(d["odd_look"], d["base"]):
				_check(false, "%d joueurs : %d differences (%s)" % [n, diff.size(), diff])
				break
			var sorted_diff := diff.duplicate()
			sorted_diff.sort()
			var changed: Array = d["changed"].duplicate()
			changed.sort()
			_check(sorted_diff == changed, "%d joueurs : parties changees annoncees %s, reelles %s" % [n, changed, sorted_diff])
			for part in diff:
				part_changes[part] += 1
			for part in RatOutfit.COSTUME_PARTS:
				var ids: Array = RatOutfit.COSTUME[part].map(func(o): return o[0])
				_check(ids.has(d["base"][part]) and ids.has(d["odd_look"][part]), "%d joueurs : option inconnue pour %s" % [n, part])
			var looks: Dictionary = d["looks"]
			_check(looks.size() == n, "%d joueurs : %d tenues" % [n, looks.size()])
			for peer_id in looks:
				var want: Dictionary = d["odd_look"] if peer_id == d["odd"] else d["base"]
				if looks[peer_id] != want:
					_check(false, "%d joueurs : %d porte la mauvaise tenue" % [n, peer_id])
			odd_count[d["odd"]] = int(odd_count.get(d["odd"], 0)) + 1
			if not _problems.is_empty():
				break
		_check(players == copy, "%d joueurs : draw_looks a modifie son argument" % n)
		for peer_id in players:
			var p := 1.0 / n
			var sigma := sqrt(DRAWS * p * (1.0 - p))
			_check(absf(odd_count.get(peer_id, 0) - DRAWS * p) < 5.0 * sigma, "%d joueurs : %d intrus %d fois sur %d" % [n, peer_id, odd_count.get(peer_id, 0), DRAWS])
	var expect := total * Clown.ODD_CHANGES / float(RatOutfit.COSTUME_PARTS.size())
	for part in part_changes:
		_check(absf(part_changes[part] - expect) < 0.06 * expect, "partie %s changee %d fois (attendu ~%d)" % [part, part_changes[part], roundi(expect)])

	# Points.
	var players := [1, 2, 3, 4]
	var w := Clown.WIN_POINTS
	_check(Clown.compute_points({1: 3, 2: 3, 3: 3, 4: 3}, 3, players) == {1: w, 2: w, 3: w, 4: w}, "tout le monde trouve (l'intrus aussi)")
	_check(Clown.compute_points({1: 2, 2: 1, 3: 1}, 4, players) == {1: 0, 2: 0, 3: 0, 4: 0}, "personne ne trouve")
	_check(Clown.compute_points({2: 4, 4: 4}, 4, players) == {1: 0, 2: w, 3: 0, 4: w}, "sans reponse / l'intrus se designe")
	# A leaver: still in the server's players (scored), their answer counts.
	_check(Clown.compute_points({9: 2}, 2, [1, 2, 9]) == {1: 0, 2: 0, 9: w}, "joueur parti")
	var answers := {1: 3}
	Clown.compute_points(answers, 3, players)
	_check(answers == {1: 3}, "compute_points a modifie ses arguments")

	# What players say.
	var look := {"mask": "blanc", "nose": "bleu", "hat": "melon", "ruff": "noire", "bow": "aucun", "suit": "vert"}
	var said := Clown.describe(look)
	_check(said.size() == 6 and said.has("nez bleu") and said.has("chapeau melon noir") and said.has("pas de nœud"), "description %s" % [said])
	_check(Clown.describe(look, ["nose"]) == ["nez bleu"], "description d'une partie")
	_check(Clown.GAME_SECONDS == 210.0, "la manche dure %.0f s, pas 3:30" % Clown.GAME_SECONDS)

	if _problems.is_empty():
		print("%s: OK %d tirages (2 a 8 joueurs), toujours %d differences, intrus ~1/n, parties ~%d/6, points (tous, personne, sans reponse, l'intrus, parti), 3:30" % [RESULT_MARKER, total, Clown.ODD_CHANGES, Clown.ODD_CHANGES])
	else:
		print("%s: FAIL %s" % [RESULT_MARKER, "; ".join(_problems.slice(0, 8))])
	get_tree().quit(0 if _problems.is_empty() else 1)


func _check(ok: bool, problem: String) -> void:
	if not ok:
		_problems.append(problem)
