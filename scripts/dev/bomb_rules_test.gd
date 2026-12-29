extends Node
## Dev-only: the rules of "La patate chaude" (minigame_bomb.gd), offline —
## its static, pure functions:
##
##     godot --headless --path . res://scripts/dev/bomb_rules_test.tscn
##
## Bombs per game (players - 1, 1..3), fuses within 20..40 s, the holder
## among the players; passes (only the holder, only to someone still in,
## never to yourself, no straight return for 3 s, the fuse goes on);
## explosions (the holder burnt, out); the next bomb to someone still in;
## a leaver (holder or not); the points (-3 burnt, +2 survivors, 0 others);
## whole random games of 2 to 8 to the end; arguments untouched.
## Prints RESULT_MARKER, then quits.

const RESULT_MARKER := "BOMB_RULES_RESULT"
const Bomb := preload("res://scripts/minigame_bomb.gd")
const House := preload("res://scripts/house/house.gd")

var _problems: Array[String] = []
var _notes: Array[String] = []


func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242

	_check(Bomb.bombs_for(2) == 1 and Bomb.bombs_for(3) == 2 and Bomb.bombs_for(4) == 3 and Bomb.bombs_for(8) == 3 and Bomb.bombs_for(1) == 1,
		"bombes par partie : %s" % [[Bomb.bombs_for(1), Bomb.bombs_for(2), Bomb.bombs_for(3), Bomb.bombs_for(4), Bomb.bombs_for(8)]])
	var lo := INF
	var hi := -INF
	for i in 5000:
		var f := Bomb.fuse_seconds(rng)
		lo = minf(lo, f)
		hi = maxf(hi, f)
	_check(lo >= Bomb.FUSE_MIN and hi <= Bomb.FUSE_MAX and hi - lo > 15.0, "meches %.1f..%.1f s" % [lo, hi])
	_notes.append("meches %.1f..%.1f s" % [lo, hi])

	var players := [5, 2, 9]
	var g := Bomb.new_game(players, rng)
	_check(players == [5, 2, 9], "new_game a touche la liste des joueurs")
	_check(g["in"] == [2, 5, 9] and g["burnt"].is_empty() and g["total"] == 2 and g["in"].has(g["holder"]), "partie neuve %s" % [g])
	g["holder"] = 2
	_check(Bomb.refusal(g, 5, 9) == "pas votre bombe", "le non-porteur donne")
	_check(Bomb.refusal(g, 2, 2) == "cible invalide", "donner a soi-meme")
	_check(Bomb.refusal(g, 2, 7) == "cible invalide", "donner a un inconnu")
	_check(Bomb.refusal(g, 2, 5) == "", "un don normal refuse : %s" % Bomb.refusal(g, 2, 5))
	var before := g.duplicate(true)
	var p := Bomb.pass_bomb(g, 2, 5)
	_check(g == before, "pass_bomb a touche la partie")
	_check(p["holder"] == 5 and p["from"] == 2 and p["fuse"] == g["fuse"], "apres le don %s" % [p])
	_check(Bomb.refusal(p, 5, 2) == "pas de retour", "retour immediat accepte")
	_check(Bomb.refusal(p, 5, 9) == "", "donner a un troisieme refuse")
	p["no_return_left"] = 0.0
	_check(Bomb.refusal(p, 5, 2) == "", "retour apres le delai refuse")

	var e := Bomb.explode(p)
	_check(e["burnt"] == [5] and e["in"] == [2, 9] and e["holder"] == -1 and e["bombs"] == 1, "explosion %s" % [e])
	_check(not Bomb.game_over(e), "fin apres 1 bombe sur 2")
	_check(Bomb.refusal(e, 5, 2) != "" and Bomb.refusal(e, 2, 5) != "", "don sans bombe / a un brule accepte")
	var n := Bomb.next_bomb(e, rng)
	_check(n["in"].has(n["holder"]) and n["fuse"] >= Bomb.FUSE_MIN, "nouvelle bombe %s" % [n])
	n["holder"] = 9
	var e2 := Bomb.explode(n)
	_check(Bomb.game_over(e2), "pas de fin apres 2 bombes sur 2")
	var pts := Bomb.compute_points(e2, [2, 5, 9, 11])
	_check(pts == {2: Bomb.SURVIVE_POINTS, 5: Bomb.BOOM_POINTS, 9: Bomb.BOOM_POINTS, 11: 0}, "points %s" % [pts])

	# A leaver: the holder -> the bomb to someone still in; fewer bombs.
	var g4 := Bomb.new_game([1, 2, 3, 4], rng)
	g4["holder"] = 3
	var r := Bomb.remove_player(g4, 3, rng)
	_check(not r["in"].has(3) and r["in"].has(r["holder"]) and r["total"] == 2 and r["fuse"] == g4["fuse"], "depart du porteur %s" % [r])
	var r2 := Bomb.remove_player(Bomb.explode(Bomb.remove_player(g4, 1, rng)), 2, rng)
	_check(r2["total"] >= r2["bombs"], "depart : moins de bombes que deja parties %s" % [r2])

	# Whole random games: 2 to 8 players, random passes and explosions.
	var games := 0
	for count in range(2, 9):
		for k in 300:
			var ids := []
			for i in count:
				ids.append(i + 1)
			var gg := Bomb.new_game(ids, rng)
			var guard := 0
			while not Bomb.game_over(gg) and guard < 200:
				guard += 1
				if rng.randf() < 0.7:
					var target: int = gg["in"][rng.randi_range(0, gg["in"].size() - 1)]
					if Bomb.refusal(gg, gg["holder"], target) == "":
						gg = Bomb.pass_bomb(gg, gg["holder"], target)
						gg["no_return_left"] = 0.0
				else:
					gg = Bomb.explode(gg)
					if not Bomb.game_over(gg):
						gg = Bomb.next_bomb(gg, rng)
			var final := Bomb.compute_points(gg, ids)
			var burnt := 0
			var survived := 0
			for id in final:
				burnt += 1 if final[id] == Bomb.BOOM_POINTS else 0
				survived += 1 if final[id] == Bomb.SURVIVE_POINTS else 0
			if burnt != Bomb.bombs_for(count) or survived != count - burnt:
				_check(false, "%d joueurs : %d brules, %d survivants (%s)" % [count, burnt, survived, final])
				break
			games += 1
	# The blast (owner 2026-10-24): the players around the holder burn too,
	# same room / hall only, within BLAST_RADIUS.
	var room1 := House.room_transform(1)
	var pos := {1: room1 * Vector3(0, 0, 0), 2: room1 * Vector3(1.5, 0, 0), 3: room1 * Vector3(2.8, 0, 0), 4: House.room_transform(3) * Vector3(0, 0, 2.4)}
	var near := Bomb.in_blast(pos[1], pos)
	_check(near == [1, 2], "souffle %s (attendu [1, 2] : 3 trop loin, 4 dans une autre chambre)" % [near])
	var bg := Bomb.new_game([1, 2, 3, 4], rng)
	bg["holder"] = 1
	var boom := Bomb.explode(bg, [2])
	_check(boom["burnt"] == [1, 2] and boom["in"] == [3, 4] and boom["bombs"] == 1, "explosion avec souffle %s" % [boom])
	_check(Bomb.compute_points(boom, [1, 2, 3, 4])[2] == Bomb.BOOM_POINTS, "le souffle ne coute pas -3")
	_notes.append("souffle %.1f m dans la meme piece" % Bomb.BLAST_RADIUS)
	_notes.append("%d parties de 2 a 8 jusqu'au bout (n-1 bombes, 3 max)" % games)

	if _problems.is_empty():
		print("%s: OK %s" % [RESULT_MARKER, " ; ".join(_notes)])
	else:
		print("%s: FAIL %s" % [RESULT_MARKER, " | ".join(_problems)])
	get_tree().quit(0 if _problems.is_empty() else 1)


func _check(ok: bool, problem: String) -> void:
	if not ok:
		_problems.append(problem)
