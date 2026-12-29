extends Node
## Dev-only: "La roulette russe"'s rules, with the SERVER's own pure
## functions (minigame_roulette.gd new_game(), refusal(), shoot(),
## remove_player(), compute_points()), offline:
##
##     godot --headless --path . res://scripts/dev/roulette_rules_test.tscn
##
## The chances shown (17, 20, 25, 33, 50, 100 %) and 60 000 loads fired to
## the end: the real bullet comes out at each of the 6 shots 1 time in 6,
## and after k blanks the next one is real 1 time in (6 - k), the 6th always.
## Blank on myself = I keep it, on someone else = theirs, refusals, a death
## (reload, a living holder drawn), games played to the last survivor with
## 2 and 8 players (+5 to them, 0 to the others), a leaver (holder or not),
## the arguments untouched, the ring in the hall's free middle. Prints
## RESULT_MARKER, then quits.

const RESULT_MARKER := "ROULETTE_RULES_RESULT"
const Roulette := preload("res://scripts/minigame_roulette.gd")
const LOADS := 60000

var _problems: Array[String] = []


func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 6
	var want := ["17 %", "20 %", "25 %", "33 %", "50 %", "100 %"]
	for k in 6:
		_check(Roulette.percent_text(k) == want[k], "chance apres %d coups a blanc : '%s' au lieu de '%s'" % [k, Roulette.percent_text(k), want[k]])

	# Firing at myself until the real one: which shot is it?
	var at := [0, 0, 0, 0, 0, 0]
	for i in LOADS:
		var g := Roulette.new_game([1, 2], rng)
		var shooter: int = g["holder"]
		for k in 7:
			_check(k < 6, "plus de 6 coups sans balle")
			if k >= 6:
				break
			var r := Roulette.shoot(g, shooter, shooter, rng)
			if r["event"]["real"]:
				at[k] += 1
				break
			g = r["game"]
	var dist: Array[String] = []
	for k in 6:
		var p := 1.0 / 6.0
		var sigma := sqrt(LOADS * p * (1.0 - p))
		_check(absf(at[k] - LOADS * p) < 5.0 * sigma, "balle au coup %d : %d fois sur %d (attendu ~%d)" % [k + 1, at[k], LOADS, roundi(LOADS * p)])
		# After k blanks, the next one is real (6 - k) times out of... :
		var reached := 0
		for j in range(k, 6):
			reached += at[j]
		var cond := float(at[k]) / maxf(reached, 1.0)
		_check(absf(cond - Roulette.probability(k)) < 0.02 + 5.0 * sqrt(Roulette.probability(k) * (1.0 - Roulette.probability(k)) / maxf(reached, 1.0)),
			"apres %d blancs : reelle %.3f, affiche %.3f" % [k, cond, Roulette.probability(k)])
		dist.append("%d:%.3f" % [k + 1, cond])

	# Blanks: myself = I keep it; someone else = theirs. Refusals.
	var g := {"holder": 1, "shots": 0, "bullet": 3, "alive": [1, 2, 3], "dead": []}
	var copy := g.duplicate(true)
	var r := Roulette.shoot(g, 1, 1, rng)
	_check(g == copy, "shoot() a modifie son argument")
	_check(not r["event"]["real"] and r["game"]["holder"] == 1 and r["game"]["shots"] == 1, "blanc sur soi : %s" % r["game"])
	r = Roulette.shoot(r["game"], 1, 3, rng)
	_check(not r["event"]["real"] and r["game"]["holder"] == 3 and r["game"]["shots"] == 2, "blanc sur un autre : %s" % r["game"])
	g = r["game"]
	_check(Roulette.refusal(g, 1, 2) == "pas votre pistolet", "un autre que le porteur tire : '%s'" % Roulette.refusal(g, 1, 2))
	_check(Roulette.refusal(g, 3, 9) == "cible invalide", "cible inconnue : '%s'" % Roulette.refusal(g, 3, 9))
	_check(Roulette.refusal(g, 3, 1) == "", "tir valide refuse")
	# Shots 2 then 3 (blank, then the bullet): 3 shoots 2, blank -> 2 has it;
	# 2 shoots 1: real.
	r = Roulette.shoot(g, 3, 2, rng)
	r = Roulette.shoot(r["game"], 2, 1, rng)
	var ev: Dictionary = r["event"]
	g = r["game"]
	_check(ev["real"] and ev["reloaded"] and g["dead"] == [1] and g["alive"] == [2, 3] and g["shots"] == 0,
		"balle reelle : %s / %s" % [ev, g])
	_check(g["alive"].has(g["holder"]), "apres une mort, le pistolet va a un mort (%s)" % g["holder"])
	_check(Roulette.refusal(g, int(g["holder"]), 1) == "cible invalide", "tirer sur un mort accepte")

	# Whole games to the last survivor, 2 and 8 players, random choices.
	for n in [2, 8]:
		var players: Array = range(10, 10 + n)
		for game_i in 300:
			var gg := Roulette.new_game(players, rng)
			var guard := 0
			while gg["alive"].size() > 1 and guard < 500:
				guard += 1
				var shooter: int = gg["holder"]
				var target: int = gg["alive"][rng.randi_range(0, gg["alive"].size() - 1)]
				_check(Roulette.refusal(gg, shooter, target) == "", "%d joueurs : tir refuse en cours de partie" % n)
				gg = Roulette.shoot(gg, shooter, target, rng)["game"]
			_check(gg["alive"].size() == 1 and gg["dead"].size() == n - 1 and gg["holder"] == -1, "%d joueurs : fin %s" % [n, gg])
			var pts := Roulette.compute_points(gg, players)
			_check(pts.size() == n and pts[gg["alive"][0]] == Roulette.WIN_POINTS and pts.values().count(0) == n - 1,
				"%d joueurs : points %s" % [n, pts])
			if not _problems.is_empty():
				break
		_check(Roulette.refusal({"holder": -1, "shots": 0, "bullet": 0, "alive": [10], "dead": [11]}, 10, 10) == "manche terminee", "tir apres la fin accepte")

	# A leaver: holding the gun (it moves to a survivor, cylinder kept), not
	# holding, down to one left.
	g = {"holder": 5, "shots": 4, "bullet": 5, "alive": [5, 6, 7], "dead": [8]}
	var g2 := Roulette.remove_player(g, 5, rng)
	_check(g2["alive"] == [6, 7] and [6, 7].has(g2["holder"]) and g2["shots"] == 4 and g2["bullet"] == 5 and g2["dead"] == [8],
		"depart du porteur : %s" % g2)
	g2 = Roulette.remove_player(g2, 6 if g2["holder"] == 7 else 7, rng)
	_check(g2["alive"].size() == 1 and g2["holder"] == -1, "il ne reste qu'un joueur : %s" % g2)
	_check(Roulette.compute_points(g2, [5, 6, 7]).get(g2["alive"][0]) == Roulette.WIN_POINTS, "le dernier present gagne")
	_check(Roulette.compute_points({"alive": [], "dead": [1, 2]}, [1, 2]) == {1: 0, 2: 0}, "personne en vie : personne ne marque")

	# The ring: in the hall's free middle (|x| < 1.65), facing its center.
	for n in range(2, 9):
		for i in n:
			var t := Roulette.ring_transform(i, n)
			var forward := -t.basis.z
			_check(absf(t.origin.x) < 1.65 and absf(t.origin.z) < 3.0, "anneau : place %d/%d hors du milieu %s" % [i, n, t.origin])
			_check(forward.dot(-t.origin.normalized()) > 0.99, "anneau : place %d/%d ne regarde pas le centre" % [i, n])

	if _problems.is_empty():
		print("%s: OK chances 17..100 %%, %d chargements (balle reelle par coup %s), blanc sur soi / sur un autre, refus, mort + recharge, parties a 2 et 8 jusqu'au survivant (+%d), depart, anneau" % [RESULT_MARKER, LOADS, " ".join(dist), Roulette.WIN_POINTS])
	else:
		print("%s: FAIL %s" % [RESULT_MARKER, "; ".join(_problems.slice(0, 8))])
	get_tree().quit(0 if _problems.is_empty() else 1)


func _check(ok: bool, problem: String) -> void:
	if not ok:
		_problems.append(problem)
