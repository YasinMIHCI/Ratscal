extends Node
## Dev-only: the rules of "Les chaises musicales" (minigame_chairs.gd),
## offline — its static, pure functions:
##
##     godot --headless --path . res://scripts/dev/chairs_rules_test.tscn
##
## Chairs per round (players in - 1), music lengths, sitting (refused while
## the music plays, when out, twice, on a taken / unknown chair, too far),
## the round's end (standing = out, seated +1), the next round (a chair
## fewer), a leaver, the points (+1 per round, +3 the winner), the chairs'
## layout (inside the hall's free middle, none overlapping), whole random
## games of 2 to 8. Prints RESULT_MARKER, then quits.

const RESULT_MARKER := "CHAIRS_RULES_RESULT"
const Chairs := preload("res://scripts/minigame_chairs.gd")
const House := preload("res://scripts/house/house.gd")

var _problems: Array[String] = []
var _notes: Array[String] = []


func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 777
	_check(Chairs.chairs_for(8) == 7 and Chairs.chairs_for(2) == 1 and Chairs.chairs_for(1) == 0, "chaises par manche")
	var lo := INF
	var hi := -INF
	for i in 3000:
		var m := Chairs.music_seconds(rng)
		lo = minf(lo, m)
		hi = maxf(hi, m)
	_check(lo >= Chairs.MUSIC_MIN and hi <= Chairs.MUSIC_MAX, "musique %.1f..%.1f" % [lo, hi])

	var players := [4, 1, 9]
	var g := Chairs.new_game(players)
	_check(players == [4, 1, 9] and g["in"] == [1, 4, 9] and g["chairs"] == 2, "partie neuve %s" % [g])
	_check(Chairs.sit_refusal(g, 1, 0, 0.5, true) == "la musique joue", "assis pendant la musique")
	_check(Chairs.sit_refusal(g, 1, 5, 0.5, false) == "chaise inconnue", "chaise inconnue")
	_check(Chairs.sit_refusal(g, 1, 0, 3.0, false) == "trop loin", "de trop loin")
	_check(Chairs.sit_refusal(g, 7, 0, 0.5, false) == "elimine", "un inconnu")
	_check(Chairs.sit_refusal(g, 1, 0, 0.5, false) == "", "assis normal refuse")
	var before := g.duplicate(true)
	var s := Chairs.sit(g, 1, 0)
	_check(g == before, "sit a touche la partie")
	_check(Chairs.sit_refusal(s, 4, 0, 0.5, false) == "chaise prise" and Chairs.sit_refusal(s, 1, 1, 0.5, false) == "deja assis", "chaise prise / deja assis")
	_check(not Chairs.round_over(s), "manche finie avec 1 chaise sur 2")
	s = Chairs.sit(s, 9, 1)
	_check(Chairs.round_over(s), "manche pas finie, toutes les chaises prises")
	var e := Chairs.end_round(s)
	_check(e["in"] == [1, 9] and e["out"] == [4] and e["eliminated"] == [4] and e["survived"] == {1: 1, 4: 0, 9: 1}, "fin de manche %s" % [e])
	var n := Chairs.next_round(e)
	_check(n["round"] == 2 and n["chairs"] == 1 and n["seats"].is_empty(), "manche suivante %s" % [n])
	n = Chairs.end_round(Chairs.sit(n, 9, 0))
	_check(Chairs.game_over(n) and n["in"] == [9], "fin du jeu %s" % [n])
	_check(Chairs.compute_points(n, [1, 4, 9, 12]) == {1: 1, 4: 0, 9: 2 + Chairs.WIN_BONUS, 12: 0}, "points %s" % [Chairs.compute_points(n, [1, 4, 9, 12])])
	# Nobody sits: everyone out, no winner.
	var none := Chairs.end_round(Chairs.new_game([1, 2]))
	_check(none["in"].is_empty() and Chairs.game_over(none) and Chairs.compute_points(none, [1, 2]) == {1: 0, 2: 0}, "personne assis %s" % [none])
	# A leaver frees their seat; everyone still in seated ends the round.
	var lv := Chairs.sit(Chairs.new_game([1, 2, 3]), 3, 0)
	lv = Chairs.remove_player(lv, 3)
	_check(lv["seats"].is_empty() and lv["in"] == [1, 2], "depart %s" % [lv])
	var all_in := Chairs.sit(Chairs.remove_player(Chairs.new_game([1, 2, 3]), 3), 1, 0)
	all_in = Chairs.sit(all_in, 2, 1)
	_check(Chairs.round_over(all_in), "tous assis apres un depart : manche pas finie")

	# Layout: in the hall's free middle, chairs apart.
	for count in range(1, 8):
		var spots: Array = []
		for i in count:
			var t := Chairs.chair_transform(i, count)
			_check(absf(t.origin.x) < House.HALL_SIZE.x / 2.0 - 0.6 and absf(t.origin.z) < House.HALL_SIZE.z / 2.0 - 1.0, "chaise %d/%d hors du milieu %s" % [i, count, t.origin])
			for o in spots:
				_check(o.distance_to(t.origin) > 0.5, "chaises %d/%d trop proches" % [i, count])
			spots.append(t.origin)
	for i in 8:
		var r := Chairs.ring_transform(i, 8).origin
		_check(Vector2(r.x, r.z).length() > 1.2, "le cercle des joueurs touche les chaises (%s)" % r)

	# Random games: random seating each round.
	var games := 0
	for count in range(2, 9):
		for k in 300:
			var ids := []
			for i in count:
				ids.append(i + 1)
			var gg := Chairs.new_game(ids)
			var rounds := 0
			while not Chairs.game_over(gg) and rounds < 10:
				rounds += 1
				var order: Array = gg["in"].duplicate()
				order.shuffle()
				for p in order:
					var chair := rng.randi_range(0, maxi(gg["chairs"] - 1, 0))
					if Chairs.sit_refusal(gg, p, chair, 1.0, false) == "":
						gg = Chairs.sit(gg, p, chair)
				gg = Chairs.end_round(gg)
				if not Chairs.game_over(gg):
					gg = Chairs.next_round(gg)
			var pts := Chairs.compute_points(gg, ids)
			if gg["in"].size() == 1:
				var w: int = gg["in"][0]
				if pts[w] != int(gg["survived"][w]) + Chairs.WIN_BONUS:
					_check(false, "gagnant mal compte %s" % [pts])
			games += 1
	# Out during the music (sat too early / stood still).
	var em := Chairs.eliminate(Chairs.sit(Chairs.new_game([1, 2, 3]), 2, 0), 2)
	_check(em["in"] == [1, 3] and em["out"] == [2] and em["seats"].is_empty() and em["eliminated"] == [2], "elimination en pleine musique %s" % [em])
	_check(Chairs.eliminate(em, 2) == em, "eliminer deux fois")
	_notes.append("elimine pendant la musique (trop tot / immobile)")
	_notes.append("%d parties au hasard de 2 a 8" % games)

	if _problems.is_empty():
		print("%s: OK chaises n-1, musique %.0f..%.0f s, s'asseoir (refus : musique, elimine, deja assis, prise, inconnue, trop loin), fin de manche (debout = elimine, assis +1), manche suivante, depart, points (+1 / manche, +%d au dernier), disposition dans le hall ; %s" % [
			RESULT_MARKER, Chairs.MUSIC_MIN, Chairs.MUSIC_MAX, Chairs.WIN_BONUS, " ; ".join(_notes)])
	else:
		print("%s: FAIL %s" % [RESULT_MARKER, " | ".join(_problems.slice(0, 8))])
	get_tree().quit(0 if _problems.is_empty() else 1)


func _check(ok: bool, problem: String) -> void:
	if not ok:
		_problems.append(problem)
