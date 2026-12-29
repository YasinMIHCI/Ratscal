extends Node
## Dev-only: "La radio"'s rules, with the SERVER's own pure functions
## (minigame_radio.gd draw_rooms(), correct_counts(), compute_points()),
## offline:
##
##     godot --headless --path . res://scripts/dev/radio_score_test.tscn
##
## The draw: thousands of draws for 2 to 8 players — every room once, nobody
## on their lobby room, the argument untouched, every derangement possible
## (not only the single-cycle ones). The points: all right, all wrong,
## duplicates, own room ignored, a tie, nobody right, a player who left
## (still in the secret table), 2 and 8 players. Prints RESULT_MARKER, quits.

const RESULT_MARKER := "RADIO_SCORE_RESULT"
const Radio := preload("res://scripts/minigame_radio.gd")

var _problems: Array[String] = []


func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 67
	var draws := 0
	for n in range(2, 9):
		var lobby := {}
		for i in n:
			lobby[100 + i * 13] = i + 1  # peer id -> lobby room
		var lobby_copy := lobby.duplicate()
		var two_cycles_seen := false
		for k in 2000:
			var secret := Radio.draw_rooms(lobby, rng)
			draws += 1
			var rooms: Array = secret.values()
			rooms.sort()
			var want: Array = lobby.values()
			want.sort()
			if rooms != want:
				_check(false, "%d joueurs : chambres tirees %s au lieu de %s" % [n, rooms, want])
				break
			var fixed := secret.keys().filter(func(p): return secret[p] == lobby[p])
			if not fixed.is_empty():
				_check(false, "%d joueurs : %d joueur(s) dans leur chambre du salon (%s)" % [n, fixed.size(), secret])
				break
			if n == 4 and _is_two_swaps(lobby, secret):
				two_cycles_seen = true
		_check(lobby == lobby_copy, "%d joueurs : draw_rooms a modifie son argument" % n)
		if n == 4:
			_check(two_cycles_seen, "4 joueurs : jamais deux echanges (le tirage n'est pas uniforme)")
	# One player: nothing to shuffle (and no infinite loop).
	_check(Radio.draw_rooms({5: 3}, rng) == {5: 3}, "1 joueur : tirage %s" % Radio.draw_rooms({5: 3}, rng))

	# Points, 8 players: peer 10+r is in secret room r.
	var secret := {}
	for r in range(1, 9):
		secret[10 + r] = r
	var all_right := {}
	for r in range(1, 9):
		all_right[r] = 10 + r
	var win := Radio.WIN_POINTS
	# A: all right (7 / 7, own room listed too: ignored). B: all wrong
	# (rotated by one). C: the same name everywhere (1 right). D: nothing.
	var answers := {
		11: all_right.duplicate(),
		12: _rotated(secret),
		13: {1: 18, 2: 18, 4: 18, 8: 18},
		14: {},
	}
	var counts := Radio.correct_counts(secret, answers)
	_check(counts[11] == 7, "toutes bonnes : %d au lieu de 7 (sa chambre ne compte pas)" % counts[11])
	_check(counts[12] == 0, "toutes fausses : %d" % counts[12])
	_check(counts[13] == 1, "meme nom partout : %d au lieu de 1" % counts[13])
	_check(counts[14] == 0 and counts.size() == 8, "sans reponse : %s" % counts)
	var points := Radio.compute_points(secret, answers)
	_check(points.size() == 8 and points[11] == win and points.values().count(win) == 1,
		"un seul gagnant attendu (11) : %s" % points)
	# A tie: 11 and 13 both have 2 right; 12 has 1.
	var tie := {11: {2: 12, 3: 13}, 13: {1: 11, 2: 12}, 12: {1: 11}}
	points = Radio.compute_points(secret, tie)
	_check(points[11] == win and points[13] == win and points[12] == 0 and points[15] == 0,
		"egalite : les deux ex aequo a +%d attendus, obtenu %s" % [win, points])
	# Nobody right: nobody wins (0 for all), even if "everyone is tied".
	points = Radio.compute_points(secret, {11: _rotated(secret), 12: {}})
	_check(points.values().count(0) == 8, "personne n'a trouve : %s" % points)
	# A leaver (16) stays in the table: they can win, and being found counts.
	var left_secret := secret.duplicate()
	points = Radio.compute_points(left_secret, {16: {1: 11, 2: 12, 3: 13}, 11: {6: 16}})
	_check(points[16] == win and points[11] == 0, "joueur parti : %s" % points)
	# Arguments untouched.
	var a_copy := answers.duplicate(true)
	var s_copy := secret.duplicate()
	Radio.compute_points(secret, answers)
	_check(answers == a_copy and secret == s_copy, "compute_points a modifie ses arguments")

	# Two players (rooms swapped, the only derangement): both right = both win.
	var duo := {1: 2, 77: 1}
	points = Radio.compute_points(duo, {1: {1: 77}, 77: {2: 1}})
	_check(points == {1: win, 77: win}, "2 joueurs, tous les deux justes : %s" % points)
	points = Radio.compute_points(duo, {1: {1: 77}})
	_check(points == {1: win, 77: 0}, "2 joueurs, un seul repond : %s" % points)

	# Durations, verdict texts, disguises.
	_check(Radio.game_seconds(2) == 90.0 and Radio.game_seconds(4) == 90.0 and Radio.game_seconds(5) == 120.0 and Radio.game_seconds(8) == 120.0,
		"durees de jeu")
	_check(Radio.reveal_seconds(8) <= 15.0, "revelation trop longue a 8 (%.1f s)" % Radio.reveal_seconds(8))
	_check(Radio.verdict_text([]) == "PERSONNE N'A TROUVÉ" and Radio.verdict_text(["Jo"]).begins_with("GAGNANT : Jo")
		and Radio.verdict_text(["Jo", "Lu"]).begins_with("ÉGALITÉ : Jo, Lu"), "textes du verdict")
	for room in range(1, 9):
		var pitch := Radio.disguise_for(room)
		_check(absf(pitch - 1.0) >= 0.15, "deguisement trop faible pour la chambre %d (x%.2f)" % [room, pitch])

	if _problems.is_empty():
		print("%s: OK %d tirages (2 a 8 joueurs) sans point fixe, toutes bonnes 7/7, fausses, doublons, egalite x2, personne, parti, duo" % [RESULT_MARKER, draws])
	else:
		print("%s: FAIL %s" % [RESULT_MARKER, "; ".join(_problems)])
	get_tree().quit(0 if _problems.is_empty() else 1)


## Every room's answer = the player of the NEXT room (all wrong).
func _rotated(secret: Dictionary) -> Dictionary:
	var owner_of := {}
	for p in secret:
		owner_of[secret[p]] = p
	var out := {}
	var n := secret.size()
	for r in range(1, n + 1):
		out[r] = owner_of[r % n + 1]
	return out


## 4 players: the secret is two swaps (a, b)(c, d), not a 4-cycle.
func _is_two_swaps(lobby: Dictionary, secret: Dictionary) -> bool:
	var who_has := {}
	for p in lobby:
		who_has[lobby[p]] = p
	for p in secret:
		var q = who_has[secret[p]]  # the player whose lobby room I got
		if lobby[p] != secret[q]:
			return false
	return true


func _check(ok: bool, problem: String) -> void:
	if not ok:
		_problems.append(problem)
