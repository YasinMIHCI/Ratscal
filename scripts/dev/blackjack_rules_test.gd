extends Node
## Dev-only: the rules of "Le Black Jack du rat" (minigame_blackjack.gd),
## offline — its static, pure functions:
##
##     godot --headless --path . res://scripts/dev/blackjack_rules_test.tscn
##
## Totals (aces 1 or 11, figures 10), the deck (52 = 4 of each rank), the
## deal (2 cards each, from the deck), hit / bust / stand, exchanges (the
## offer's checks, accept = the two cards swapped, refuse, cancel, expiry,
## a swap that busts), winners and points (ties, 21 bonus, nobody under
## 22), random games against a brute force, arguments untouched.
## Prints RESULT_MARKER, then quits.

const RESULT_MARKER := "BLACKJACK_RULES_RESULT"
const BJ := preload("res://scripts/minigame_blackjack.gd")

var _problems: Array[String] = []
var _notes: Array[String] = []


func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2121
	for spec in [[[1, 13], 21], [[1, 1], 12], [[1, 1, 9], 21], [[13, 12, 2], 22], [[1, 5, 10], 16], [[7, 7, 7], 21], [[11], 10], [[], 0]]:
		_check(BJ.hand_total(spec[0]) == spec[1], "total de %s = %d (attendu %d)" % [spec[0], BJ.hand_total(spec[0]), spec[1]])
	var deck := BJ.new_deck(rng)
	var counts := {}
	for r in deck:
		counts[r] = int(counts.get(r, 0)) + 1
	_check(deck.size() == 52 and counts.size() == 13 and counts.values().all(func(c): return c == 4), "paquet %s" % [counts])

	var g := BJ.new_game([7, 3], {3: {"name": "A"}, 7: {"name": "B"}}, rng)
	_check(g["players"] == [3, 7] and g["hands"][3].size() == 2 and g["hands"][7].size() == 2 and g["deck"].size() == 48, "distribution %s" % [g["hands"]])
	_check(g["names"][3] == "A" and g["status"][3] == BJ.PLAYING, "noms / statuts %s %s" % [g["names"], g["status"]])

	# Hit / bust / stand.
	g["hands"][3] = [10, 9]
	g["deck"] = [5, 2]
	var before := g.duplicate(true)
	var h := BJ.hit(g, 3, rng)
	_check(g == before, "hit a touche la partie")
	_check(h["hands"][3] == [10, 9, 2] and h["status"][3] == BJ.PLAYING, "tirer 2 sur 19 : %s" % [h["hands"][3]])
	h = BJ.hit(h, 3, rng)
	_check(h["status"][3] == BJ.BUST, "26 non saute : %s" % [h["status"]])
	_check(BJ.hit(h, 3, rng)["hands"][3].size() == 4, "un saute peut tirer")
	var s := BJ.stand(g, 7)
	_check(s["status"][7] == BJ.STOOD and BJ.hit(s, 7, rng)["hands"][7] == g["hands"][7], "rester puis tirer")

	# Exchanges.
	var e := BJ.new_game([1, 2, 3], {}, rng)
	e["hands"][1] = [10, 5]
	e["hands"][2] = [9, 1]
	_check(BJ.offer_refusal(e, 1, 1, 0) != "", "proposer a soi-meme")
	_check(BJ.offer_refusal(e, 1, 2, 5) != "", "proposer une carte inexistante")
	_check(BJ.offer_refusal(e, 1, 2, 1) == "", "proposition normale refusee : %s" % BJ.offer_refusal(e, 1, 2, 1))
	var o := BJ.offer(e, 1, 2, 1)
	_check(BJ.offer_refusal(o, 3, 2, 0) != "" and BJ.offer_refusal(o, 1, 3, 0) != "" and BJ.offer_refusal(o, 2, 3, 0) != "", "deux echanges en meme temps")
	var swapped := BJ.answer(o, 2, true, 1)
	_check(swapped["hands"][1] == [10, 1] and swapped["hands"][2] == [9, 5] and swapped["offers"].is_empty(), "echange accepte %s" % [swapped["hands"]])
	var refused := BJ.answer(o, 2, false, -1)
	_check(refused["hands"] == e["hands"] and refused["offers"].is_empty(), "refus")
	_check(BJ.cancel_offer(o, 1)["offers"].is_empty(), "annulation")
	var aged := BJ.expire_offers(o, BJ.OFFER_SECONDS + 1.0)
	_check(aged["changed"] and aged["game"]["offers"].is_empty() and aged["touched"].has(1) and aged["touched"].has(2), "expiration %s" % [aged])
	var o2 := BJ.offer(e, 2, 1, 0)  # 2 gives its 9 for 1's 10 or 5
	o2["hands"][1] = [10, 8]
	var bust_swap := BJ.answer(o2, 1, true, 1)  # 1: 10 + 9 = 19, 2: 8 + 1 = 19
	_check(bust_swap["status"][1] == BJ.PLAYING, "echange sans depassement marque saute")
	o2["hands"][1] = [10, 10]
	o2["hands"][2] = [9, 13, 2]
	var b2 := BJ.answer(o2, 1, true, 0)  # 2 gets a 10: 10 + 13 + 2 = 22
	_check(b2["status"][2] == BJ.BUST, "echange qui fait depasser non saute : %s %s" % [b2["hands"], b2["status"]])
	_check(BJ.offer_refusal(BJ.stand(e, 2), 1, 2, 0) != "", "proposer a quelqu'un qui reste")
	var st := BJ.stand(o, 1)
	_check(st["offers"].is_empty(), "rester n'annule pas mon offre")

	# Winners / points.
	_check(BJ.compute_points({1: [10, 9], 2: [10, 8], 3: [10, 10, 5]}, [1, 2, 3, 4]) == {1: 3, 2: 0, 3: 0, 4: 0}, "19 contre 18 et saute")
	_check(BJ.compute_points({1: [1, 13], 2: [10, 1]}, [1, 2]) == {1: 4, 2: 4}, "egalite a 21 (+1)")
	_check(BJ.compute_points({1: [10, 10, 5], 2: [13, 13, 2]}, [1, 2]) == {1: 0, 2: 0}, "personne sous 22")
	_check(BJ.winners({}) == [], "aucune main")

	# Random games against a brute force.
	var games := 0
	for n in range(2, 9):
		for k in 400:
			var ids := []
			for i in n:
				ids.append(i + 1)
			var gg := BJ.new_game(ids, {}, rng)
			for step in 30:
				var p: int = ids[rng.randi_range(0, n - 1)]
				var roll := rng.randf()
				if roll < 0.45:
					gg = BJ.hit(gg, p, rng)
				elif roll < 0.6:
					gg = BJ.stand(gg, p)
				elif roll < 0.8:
					var q: int = ids[rng.randi_range(0, n - 1)]
					if BJ.offer_refusal(gg, p, q, 0) == "":
						gg = BJ.offer(gg, p, q, 0)
				else:
					for to in gg["offers"].keys():
						gg = BJ.answer(gg, to, rng.randf() < 0.5, 0)
			for id in ids:
				var t := BJ.hand_total(gg["hands"][id])
				if (t > 21) != (gg["status"][id] == BJ.BUST):
					_check(false, "statut faux : %s %d %s" % [gg["hands"][id], t, gg["status"][id]])
			var best := -1
			for id in ids:
				var t := BJ.hand_total(gg["hands"][id])
				if t <= 21:
					best = maxi(best, t)
			var pts := BJ.compute_points(gg["hands"], ids)
			for id in ids:
				var t := BJ.hand_total(gg["hands"][id])
				var want := 0
				if t == best:
					want = BJ.POINTS + (BJ.BLACKJACK_BONUS if t == 21 else 0)
				if pts[id] != want:
					_check(false, "points %s pour %s" % [pts, gg["hands"]])
			games += 1
	_notes.append("%d parties au hasard de 2 a 8 (statuts, points vs force brute)" % games)

	if _problems.is_empty():
		print("%s: OK totaux (As 1/11, figures 10), paquet 52, distribution, tirer / saute / rester, echanges (proposer, accepter, refuser, annuler, expirer, echange qui fait sauter), points (+3, 21 = +4, egalites, personne) ; %s" % [RESULT_MARKER, " ; ".join(_notes)])
	else:
		print("%s: FAIL %s" % [RESULT_MARKER, " | ".join(_problems.slice(0, 8))])
	get_tree().quit(0 if _problems.is_empty() else 1)


func _check(ok: bool, problem: String) -> void:
	if not ok:
		_problems.append(problem)
