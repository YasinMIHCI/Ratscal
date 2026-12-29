extends Node
## Dev-only: the rules of the mini-games of 2026-12-29 (built on
## minigame_base.gd), with the SERVER's own static functions, offline:
##
##     godot --headless --path . res://scripts/dev/party_rules_test.tscn
##
## Prints RESULT_MARKER, then quits.

const RESULT_MARKER := "PARTY_RULES_RESULT"
const Imitator := preload("res://scripts/minigame_imitator.gd")
const Heist := preload("res://scripts/minigame_heist.gd")
const Undercover := preload("res://scripts/minigame_undercover.gd")
const Truth := preload("res://scripts/minigame_truth.gd")
const Ghost := preload("res://scripts/minigame_ghost_phone.gd")
const House := preload("res://scripts/house/house.gd")

var _problems: Array[String] = []
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = 7
	_tables()
	_imitator()
	_heist()
	_undercover()
	_truth()
	_ghost()
	print("%s: %s" % [RESULT_MARKER, "OK tables + 5 jeux" if _problems.is_empty() else "FAIL " + "; ".join(_problems)])
	get_tree().quit(0 if _problems.is_empty() else 1)


func _check(ok: bool, problem: String) -> void:
	if not ok and _problems.size() < 12:
		_problems.append(problem)


## Every pool entry has everything GameManager shows about it; the bag never
## gives a game there aren't enough players for.
func _tables() -> void:
	for id in GameManager.MINIGAME_SCENES:
		_check(ResourceLoader.exists(GameManager.MINIGAME_SCENES[id]), "%s : pas de scene" % id)
		for table in [GameManager.MINIGAME_NAMES, GameManager.MINIGAME_ICONS, GameManager.MINIGAME_REASONS, GameManager.MINIGAME_RULES, GameManager.MINIGAME_GOALS]:
			_check(table.has(id), "%s : entree manquante" % id)
	var kept := NetworkManager.players
	for n in [2, 3, 4, 8]:
		NetworkManager.players = {}
		for i in n:
			NetworkManager.players[i + 1] = {"name": "J%d" % (i + 1), "room": i + 1}
		GameManager._state["selected_games"] = GameManager.MINIGAME_SCENES.keys()
		GameManager._round_bag = []
		var seen := {}
		for k in 60:
			var id: String = GameManager._srv_draw_next_game()
			seen[id] = true
			_check(GameManager.playable(id, n), "%s tire a %d joueurs" % [id, n])
		var possible := GameManager.MINIGAME_SCENES.keys().filter(func(id): return GameManager.playable(id, n))
		_check(seen.size() == possible.size(), "%d joueurs : %d jeux tires sur %d" % [n, seen.size(), possible.size()])
		if n == 2:
			GameManager._state["selected_games"] = ["Game_P"]  # nothing left to play: any other one
			GameManager._round_bag = []
			_check(GameManager.playable(GameManager._srv_draw_next_game(), 2), "selection injouable a 2")
	NetworkManager.players = kept
	GameManager._state["selected_games"] = GameManager.MINIGAME_SCENES.keys()
	GameManager._round_bag = []


func _imitator() -> void:
	for noise in Imitator.NOISES:
		_check(AudioManager.SOUNDS.has(noise[0]), "imitateur : bruit %s inconnu" % noise[0])
	for n in range(2, 9):
		var peers: Array = range(1, n + 1)
		var manches := Imitator.manches_for(n)
		var imitators := n - 1
		var seconds: float = manches * (4.0 + imitators * 7.5 + 14.0 + 5.5) if n > 2 else manches * (4.0 + 8.0 + 10.0 + 5.5)
		_check(manches >= 2 and seconds < 190.0, "imitateur a %d : %d manches, %.0f s au pire" % [n, manches, seconds])
		for k in 200:
			var judges := Imitator.draw_judges(peers, manches, _rng)
			_check(judges.size() == manches, "imitateur : juges %s" % [judges])
			for i in range(1, judges.size()):
				_check(judges[i] != judges[i - 1], "imitateur : deux fois juge de suite %s" % [judges])
			var noises := Imitator.draw_noises(manches, _rng)
			var once := {}
			for i in noises:
				once[i] = true
			_check(once.size() == manches, "imitateur : bruit repete %s" % [noises])
			var choices := Imitator.draw_choices(noises[0], _rng)
			_check(choices.size() == Imitator.CHOICES and choices.count(noises[0]) == 1, "imitateur : choix %s" % [choices])
	_check(Imitator.award(false, 1, 3) == {3: Imitator.WIN_POINTS, 1: Imitator.JUDGE_POINTS}, "imitateur : gain")
	_check(Imitator.award(false, 1, 0) == {}, "imitateur : sans choix")
	_check(Imitator.award(true, 1, 2) == {2: Imitator.DUO_POINTS, 1: Imitator.DUO_POINTS}, "imitateur : gain a deux")


func _heist() -> void:
	for n in range(3, 9):
		var times := Heist.delivery_times(n)
		var gold := times.filter(func(d): return d[1] == Heist.GOLD)
		_check(times.size() == n + 3 and gold.size() == 1, "casse a %d : livraisons %s" % [n, times])
		for i in times.size():
			_check(times[i][0] > 5.0 and times[i][0] < Heist.GAME_SECONDS - 10.0 and (i == 0 or times[i][0] >= times[i - 1][0]), "casse : livraison a %s" % [times[i]])
	var here := House.room_transform(2) * Vector3(0, 0, 0.5)
	var cheeses := [
		{"id": 1, "value": 1, "holder": 0, "pos": Heist.slot_position(2, 0), "room": 2},
		{"id": 2, "value": 3, "holder": 0, "pos": Vector3.ZERO, "room": 0},
		{"id": 3, "value": 1, "holder": 7, "pos": Vector3.ZERO, "room": 0},
		{"id": 4, "value": 1, "holder": 0, "pos": Heist.slot_position(2, 1), "room": 2},
	]
	var kept := cheeses.duplicate(true)
	_check(Heist.take_refusal(cheeses, 1, 5, 1, here) == "", "casse : vol refuse")
	_check(Heist.take_refusal(cheeses, 1, 5, 2, here) == "deja chez vous", "casse : je me vole moi-meme")
	_check(Heist.take_refusal(cheeses, 1, 7, 1, here) == "mains pleines", "casse : deux a la fois")
	_check(Heist.take_refusal(cheeses, 3, 5, 1, here) == "plus la" and Heist.take_refusal(cheeses, 9, 5, 1, here) == "plus la", "casse : deja pris")
	_check(Heist.take_refusal(cheeses, 2, 5, 1, here) == "trop loin" and Heist.take_refusal(cheeses, 1, 5, 1, Vector3.INF) == "trop loin", "casse : de loin")
	_check(Heist.count_points(cheeses, {5: 1, 6: 2, 7: 3}) == {5: 0, 6: 2, 7: 0}, "casse : points %s" % [Heist.count_points(cheeses, {5: 1, 6: 2, 7: 3})])
	_check(cheeses == kept, "casse : arguments modifies")
	for room in range(1, 9):
		var lying: Array = []
		for i in 24:
			var pos := Heist.free_slot(lying, room)
			_check(House.zone_at(pos) == room and not lying.any(func(c): return pos.distance_to(c["pos"]) < 0.1), "casse : place %d de la chambre %d" % [i, room])
			lying.append({"holder": 0, "pos": pos})


func _undercover() -> void:
	const C := Undercover.CIVIL
	const I := Undercover.INTRUDER
	const W := Undercover.WHITE
	for n in range(4, 9):
		var worst := Undercover.manches_for(n) * 36.0 + 33.0
		_check(worst < 220.0, "mot : %d joueurs, %.0f s" % [n, worst])
		var seen := {}
		for k in 300:
			var roles := Undercover.deal(range(1, n + 1), _rng)
			var count := {C: 0, I: 0, W: 0}
			for p in roles:
				count[roles[p]] += 1
				if roles[p] == W:
					seen[p] = true
			_check(count[W] == 1 and count[I] == (1 if n < 7 else 2) and count[C] == n - 1 - count[I], "mot a %d : roles %s" % [n, count])
			_check(Undercover.manches_for(n) >= count[I] + 1, "mot a %d : trop peu de manches" % n)
		_check(seen.size() == n, "mot a %d : Mister White toujours les memes" % n)
	_check(Undercover.voted_out({1: 3, 2: 3, 3: 1}) == 3 and Undercover.voted_out({1: 2, 2: 1}) == 0 and Undercover.voted_out({}) == 0, "mot : elimination")
	_check(Undercover.voted_out({1: 2, 2: 1, 3: 4, 4: 3, 5: 3}) == 3, "mot : majorite relative")
	var r := {1: C, 2: C, 3: C, 4: I, 5: W}
	_check(not Undercover.is_over(r, [1, 2, 3, 4, 5], 1, 3) and Undercover.is_over(r, [1, 2, 3], 1, 3) and Undercover.is_over(r, [1, 4, 5], 1, 3) \
		and Undercover.is_over(r, [1, 2, 3, 4], 3, 3) and not Undercover.is_over(r, [1, 2, 4], 2, 3), "mot : fin")
	var out := [{"peer": 4, "role": I, "found": true}, {"peer": 5, "role": W, "found": true}]
	_check(Undercover.compute_points(r, [1, 2, 3], out, false) == {1: 3, 2: 3, 3: 3, 4: 0, 5: 0}, "mot : tous demasques")
	_check(Undercover.compute_points(r, [1, 2, 3], out, true) == {1: 2, 2: 2, 3: 2, 4: 0, 5: 4}, "mot : Mister White trouve")
	_check(Undercover.compute_points(r, [1, 4, 5], [{"peer": 2, "role": C, "found": true}, {"peer": 3, "role": C, "found": true}], false) == {1: 0, 2: 0, 3: 0, 4: 4, 5: 4}, "mot : intrus vivants")
	_check(Undercover.compute_points(r, [1, 2, 3, 5], [{"peer": 4, "role": I, "found": false}], false) == {1: 0, 2: 0, 3: 0, 4: 0, 5: 4}, "mot : un intrus parti")
	for ok in [["L'Ascenseur", "ascenseur"], ["helicoptere", "hélicoptère"], ["les frites", "frites"], ["Un sac a dos", "sac à dos"], ["asenseur", "ascenseur"],
			["coffre fort", "coffre-fort"], ["CHÂTEAUX", "château"], ["ours", "ours"]]:
		_check(Undercover.same_word(ok[0], ok[1]), "mot : '%s' refuse pour '%s'" % ok)
	for no in [["", "chat"], ["escalator", "ascenseur"], ["char", "chat"], ["le", "thé"], ["   ", "neige"]]:
		_check(not Undercover.same_word(no[0], no[1]), "mot : '%s' accepte pour '%s'" % no)
	var words := {}
	for pair in Undercover.PAIRS:
		_check(pair.size() == 2 and not Undercover.same_word(pair[0], pair[1]), "mot : paire %s" % [pair])
		_check(not words.has(pair[0] + pair[1]), "mot : paire en double %s" % [pair])
		words[pair[0] + pair[1]] = true


func _truth() -> void:
	const T := Truth.TRUE_SIDE
	const L := Truth.LIE_SIDE
	for n in range(3, 9):
		var speakers := Truth.draw_speakers(range(1, n + 1), _rng)
		var seconds := speakers.size() * (Truth.talk_seconds(n) + 10.0) + 6.0
		_check(speakers.size() == (6 if n == 3 else n) and seconds < 240.0, "verite a %d : %d tours, %.0f s" % [n, speakers.size(), seconds])
		for i in range(1, speakers.size()):
			_check(speakers[i] != speakers[i - 1], "verite : deux fois de suite %s" % [speakers])
	_check(Truth.side_of(Vector3(0.5, 0, -3)) == T and Truth.side_of(Vector3(-1, 0, 8)) == L and Truth.side_of(Vector3(1, 0, 1.2)) == 0, "verite : cotes")
	_check(Truth.side_of(Vector3.INF) == 0 and Truth.side_of(House.room_transform(1).origin) == 0, "verite : hors du hall")
	var sides := {2: T, 3: L, 4: 0, 5: L}
	_check(Truth.score(1, true, sides) == {1: 2, 2: 1, 3: 0, 4: 0, 5: 0}, "verite : points %s" % [Truth.score(1, true, sides)])
	_check(Truth.score(1, false, sides) == {1: 1, 2: 0, 3: 1, 4: 0, 5: 1}, "arnaque : points %s" % [Truth.score(1, false, sides)])
	var once := {}
	for q in Truth.QUESTIONS:
		_check(not once.has(q) and q.ends_with("?") and q.length() < 80, "verite : question '%s'" % q)
		once[q] = true


func _ghost() -> void:
	var traps := 0
	const DRAWS := 4000
	for i in DRAWS:
		var t := Ghost.draw_traps(Ghost.CALLS, _rng)
		_check(t.size() == Ghost.CALLS and not t[0] and t.count(true) in range(1, Ghost.MAX_TRAPS + 1), "sonnerie : pieges %s" % [t])
		traps += t.count(true)
	var share := traps / float(DRAWS * Ghost.CALLS)
	_check(share > 0.17 and share < 0.29, "sonnerie : %.3f de pieges" % share)
	var seen := {}
	for i in 2000:
		var room := Ghost.draw_room(3, [5], [1, 2, 0], _rng)
		_check(room in [4, 6, 7, 8], "sonnerie : chambre %d" % room)
		seen[room] = true
	_check(seen.size() == 4 and Ghost.draw_room(1, [2, 3, 4, 5, 6, 7], [8], _rng) == 8, "sonnerie : tirage des chambres %s" % [seen])
	_check(Ghost.pick_refusal("ring", 4, 4, 1.5, false) == "" and Ghost.pick_refusal("ring", 4, 5, 1.0, false) == "mauvais telephone"
		and Ghost.pick_refusal("ring", 4, 4, 6.0, false) == "trop loin" and Ghost.pick_refusal("silence", 4, 4, 1.0, false) == "rien ne sonne"
		and Ghost.pick_refusal("ring", 4, 4, 1.0, true) == "a terre", "sonnerie : refus")
	for n in range(1, 9):
		_check(House.zone_at(Ghost.phone_position(n)) == n, "sonnerie : telephone %d dans %d" % [n, House.zone_at(Ghost.phone_position(n))])
		var out := House.doorway(n)
		_check(Ghost.in_blast(n, Ghost.phone_position(n)) and Ghost.in_blast(n, Vector3(0, 0, out.z)), "sonnerie : souffle %d" % n)
		_check(not Ghost.in_blast(n, Vector3(0, 0, out.z + (7.0 if out.z < 0 else -7.0))) and not Ghost.in_blast(n, Ghost.phone_position(n % 8 + 1)), "sonnerie : souffle trop loin %d" % n)
	var worst := Ghost.READY_SECONDS + Ghost.CALLS * (3.6 + Ghost.RING_SECONDS + Ghost.MISSED_SECONDS)
	_check(worst < 190.0, "sonnerie : %.0f s au pire" % worst)
