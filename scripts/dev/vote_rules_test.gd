extends Node
## Dev-only: "Le vote"'s rules, with the SERVER's own pure functions
## (minigame_vote.gd tally(), top_voted(), compute_points()), offline:
##
##     godot --headless --path . res://scripts/dev/vote_rules_test.tscn
##
## One most voted (benevolent +2, malicious -2), a tie (all of them),
## nobody voted, the arguments untouched, random votes for 2 to 8 players
## against a brute-force count, 1:30. Prints RESULT_MARKER, then quits.

const RESULT_MARKER := "VOTE_RULES_RESULT"
const Vote := preload("res://scripts/minigame_vote.gd")

var _problems: Array[String] = []


func _ready() -> void:
	var p := Vote.POINTS
	var players := [1, 2, 3, 4]
	var votes := {1: 3, 2: 3, 3: 1, 4: 2}
	_check(Vote.tally(votes) == {3: 2, 1: 1, 2: 1}, "decompte %s" % [Vote.tally(votes)])
	_check(Vote.compute_points(votes, players, false) == {1: 0, 2: 0, 3: p, 4: 0}, "bienveillant : le plus vote +%d" % p)
	_check(Vote.compute_points(votes, players, true) == {1: 0, 2: 0, 3: -p, 4: 0}, "malveillant : le plus vote -%d" % p)
	var tie := {1: 2, 2: 1, 3: 4}
	_check(Vote.top_voted(tie) == [1, 2, 4], "egalite a 1 vote : %s" % [Vote.top_voted(tie)])
	_check(Vote.compute_points({1: 2, 2: 1}, [1, 2], true) == {1: -p, 2: -p}, "egalite a deux (malveillant)")
	_check(Vote.compute_points({}, players, false) == {1: 0, 2: 0, 3: 0, 4: 0}, "personne n'a vote")
	var copy := votes.duplicate()
	Vote.compute_points(votes, players, true)
	_check(votes == copy, "compute_points a modifie ses arguments")

	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var games := 0
	for n in range(2, 9):
		var ids: Array = range(n)
		for k in 1000:
			var v := {}
			for id in ids:
				if rng.randf() < 0.85:
					var t: int = ids[rng.randi_range(0, n - 1)]
					if t != id:
						v[id] = t
			var counts := {}
			for id in v:
				counts[v[id]] = counts.get(v[id], 0) + 1
			var best := 0
			for c in counts.values():
				best = maxi(best, c)
			for malicious in [false, true]:
				var got := Vote.compute_points(v, ids, malicious)
				for id in ids:
					var want := 0
					if best > 0 and counts.get(id, 0) == best:
						want = -p if malicious else p
					if got[id] != want:
						_check(false, "%d joueurs : %d a %d au lieu de %d (%s)" % [n, id, got[id], want, v])
			games += 1
			if not _problems.is_empty():
				break
	_check(Vote.GAME_SECONDS == 90.0, "la manche dure %.0f s, pas 1:30" % Vote.GAME_SECONDS)

	if _problems.is_empty():
		print("%s: OK decompte, bienveillant +%d, malveillant -%d, egalites, personne, %d parties au hasard (2 a 8, les deux variantes), 1:30" % [RESULT_MARKER, p, p, games])
	else:
		print("%s: FAIL %s" % [RESULT_MARKER, "; ".join(_problems.slice(0, 8))])
	get_tree().quit(0 if _problems.is_empty() else 1)


func _check(ok: bool, problem: String) -> void:
	if not ok:
		_problems.append(problem)
