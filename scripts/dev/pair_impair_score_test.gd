extends Node
## Dev-only: "Pair ou impair"'s rule, with the SERVER's own pure function
## (minigame_pair_impair.gd compute_points()), offline:
##
##     godot --headless --path . res://scripts/dev/pair_impair_score_test.tscn
##
## 8 players (rooms 1..8, peer ids that aren't their room numbers), with 0,
## 1, 2, 3 and 8 open doors (and players who didn't open, every time); a
## player who opened and left (still in `rooms`, as the server keeps them);
## an open room nobody owns; the count's duration and verdict texts.
## Prints RESULT_MARKER, then quits.

const RESULT_MARKER := "PAIR_IMPAIR_SCORE_RESULT"
const PairImpair := preload("res://scripts/minigame_pair_impair.gd")

var _problems: Array[String] = []


func _ready() -> void:
	var rooms := {}
	for n in range(1, 9):
		rooms[100 + n * 7] = n  # peer id -> room
	var p := PairImpair.POINTS
	var cases := [
		[[], {}],
		[[3], {3: -p}],
		[[2, 7], {2: p, 7: p}],
		[[1, 4, 8], {1: -p, 4: -p, 8: -p}],
		[[1, 2, 3, 4, 5, 6, 7, 8], {1: p, 2: p, 3: p, 4: p, 5: p, 6: p, 7: p, 8: p}],
	]
	var summary: Array[String] = []
	for c in cases:
		var open_rooms: Array = c[0]
		var expected_by_room: Dictionary = c[1]
		var points := PairImpair.compute_points(open_rooms, rooms)
		_check(points.size() == rooms.size(), "%s : %d joueurs notes au lieu de %d" % [open_rooms, points.size(), rooms.size()])
		for peer_id in rooms:
			var want := int(expected_by_room.get(rooms[peer_id], 0))
			_check(points.get(peer_id) == want, "%s ouvertes : joueur de la chambre %d a %s, attendu %d" % [open_rooms, rooms[peer_id], points.get(peer_id), want])
		var order: Array = PairImpair.opened_peers(open_rooms, rooms).map(func(id): return rooms[id])
		var sorted := open_rooms.duplicate()
		sorted.sort()
		_check(order == sorted, "%s : ordre du decompte %s" % [open_rooms, order])
		summary.append("%d:%s" % [open_rooms.size(), "pair" if open_rooms.size() % 2 == 0 else "impair"])

	# Not the server's arrays: the function must not change them.
	var open_copy := [5, 1]
	var rooms_copy := rooms.duplicate()
	PairImpair.compute_points(open_copy, rooms)
	_check(open_copy == [5, 1] and rooms == rooms_copy, "compute_points a modifie ses arguments")

	# Two players: one opened then left (still in the server's rooms), the
	# other opened too -> even, both +2; a third never opened -> 0.
	var left_game := {1: 1, 55: 2, 9: 3}
	var pts := PairImpair.compute_points([1, 2], left_game)
	_check(pts == {1: p, 55: p, 9: 0}, "joueur parti : %s" % pts)
	# An open room without a player: not counted.
	pts = PairImpair.compute_points([2, 6], {1: 1, 55: 2})
	_check(pts == {1: 0, 55: -p}, "chambre ouverte sans joueur comptee : %s" % pts)

	_check(is_equal_approx(PairImpair.count_seconds(0), PairImpair.COUNT_INTRO_SECONDS + PairImpair.VERDICT_SECONDS), "duree du decompte a 0 porte")
	_check(PairImpair.count_seconds(8) <= 15.0, "decompte trop long a 8 portes (%.1f s)" % PairImpair.count_seconds(8))
	_check(PairImpair.verdict_text(0) == "AUCUNE PORTE OUVERTE", "texte 0 porte '%s'" % PairImpair.verdict_text(0))
	_check(PairImpair.verdict_text(3).ends_with("IMPAIR !") and PairImpair.verdict_text(2).ends_with(": PAIR !"),
		"textes du verdict '%s' / '%s'" % [PairImpair.verdict_text(3), PairImpair.verdict_text(2)])

	if _problems.is_empty():
		print("%s: OK %s, joueur parti garde, chambre sans joueur ignoree" % [RESULT_MARKER, " ".join(summary)])
	else:
		print("%s: FAIL %s" % [RESULT_MARKER, "; ".join(_problems)])
	get_tree().quit(0 if _problems.is_empty() else 1)


func _check(ok: bool, problem: String) -> void:
	if not ok:
		_problems.append(problem)
