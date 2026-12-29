extends "res://scripts/dev/interaction_test.gd"
## Dev-only: interaction_test.gd's checks for the mini-games of 2026-12-29,
## one scene each, played with real keys and raycasts, offline:
##
##     godot --headless --path . res://scripts/dev/party_test.tscn

const Imitator := preload("res://scripts/minigame_imitator.gd")
const Heist := preload("res://scripts/minigame_heist.gd")
const Undercover := preload("res://scripts/minigame_undercover.gd")
const Truth := preload("res://scripts/minigame_truth.gd")
const Ghost := preload("res://scripts/minigame_ghost_phone.gd")

var _told: Dictionary = {}


func _steps() -> Array:
	return [
		["imitateur a deux", _check_imitator_duo, _say.bind("imitateur a deux")],
		["imitateur juge", _check_imitator_judge, _say.bind("imitateur juge")],
		["casse", _check_heist, _say.bind("casse")],
		["mot de travers", _check_undercover, _say.bind("mot de travers")],
		["verite ou arnaque", _check_truth, _say.bind("verite ou arnaque")],
		["sonnerie fantome", _check_ghost, _say.bind("sonnerie fantome")],
	]


func _say(step: String) -> String:
	return _told.get(step, "")


## `n` players: me (room 1) and n - 1 others, their rats where I put them.
func _crowd(n: int) -> void:
	var names := ["Moi", "Autre", "Tiers", "Quart", "Quint", "Sixte", "Sept", "Huit"]
	NetworkManager.players = {}
	for i in n:
		NetworkManager.players[i + 1] = {"name": names[i], "room": i + 1}


func _until(condition: Callable, what: String, seconds := 8.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while not condition.call():
		if Time.get_ticks_msec() > deadline:
			_check(false, "jamais : " + what)
			return false
		await get_tree().process_frame
	return true


func _place_rat(scene: Node, peer_id: int, where: Vector3) -> void:
	var rat: Node3D = scene.house.avatars.avatars[peer_id]
	for k in 12:
		rat.push_snapshot({"seq": rat._last_seq + 1, "time": Time.get_ticks_msec(), "pos": where, "yaw": 0.0, "pitch": 0.0, "speed": 0.0})
		await get_tree().create_timer(0.03).timeout


## Runs to the end at high speed: finish_round once, the points shown = sent.
func _to_the_end(scene: Node, finishes: Array, where: String, scale := 20.0) -> void:
	Engine.time_scale = scale
	await _until(func(): return not finishes.is_empty(), "%s : la fin" % where, 25.0)
	Engine.time_scale = 1.0
	for i in 5:
		await get_tree().process_frame
	_check(finishes.size() == 1, "%s : %d fins" % [where, finishes.size()])
	scene.queue_free()
	await get_tree().process_frame


## Alone against "Autre": I judge first (the noise is secret, a sheet of 4),
## I find it; then I imitate and nobody finds.
func _check_imitator_duo() -> void:
	var where := "imitateur a deux"
	_crowd(2)
	var scene := await _load("res://scenes/minigame_imitator.tscn")
	var finishes: Array = []
	_watch_finish(scene, finishes)
	scene._judges = [1, 2, 1, 2]
	scene._judge = 1
	scene._order = [2]
	scene._choices = Imitator.draw_choices(scene._noises[0], scene._rng)
	scene.broadcast()
	_check(int(scene.state["noise"]) == -1 and not scene.is_modal_open(), "%s : je connais deja le bruit" % where)
	scene._left = 0.0
	await _until(func(): return scene.state["phase"] == Imitator.PERFORM, "%s : l'imitation" % where)
	_check(scene.is_modal_open() and not VoiceChannel.is_on_air(), "%s : fiche %s, micro %s" % [where, scene.is_modal_open(), VoiceChannel.is_on_air()])
	await _press_key(KEY_ESCAPE)
	_check(not scene.is_modal_open(), "%s : Echap ne ferme pas la fiche" % where)
	var radio := _target_point(scene, "interactable_radio")
	await _aim(scene.get_node("Player"), Vector3(radio.x, 0, radio.z + 1.4), radio)
	await _press_key(KEY_E)
	_check(scene.is_modal_open(), "%s : E sur la radio ne rouvre pas la fiche" % where)
	scene.srv_pick(2, 0)  # not the judge
	_check(scene._picked == -1, "%s : choix d'un autre accepte" % where)
	var good: int = scene._choices.find(scene._noises[0])
	scene.sheet["box"].find_child("Pick%d" % good, true, false).pressed.emit()
	_check(scene.state["phase"] == Imitator.RESULT and scene._totals == {1: Imitator.DUO_POINTS, 2: Imitator.DUO_POINTS}, "%s : trouve, %s" % [where, scene._totals])
	_check(VoiceChannel.is_on_air(), "%s : micros fermes au resultat" % where)
	scene._left = 0.0
	await _until(func(): return scene.state["phase"] == Imitator.PERFORM, "%s : mon imitation" % where)
	_check(scene.on_stage() and VoiceChannel.is_on_air() and int(scene.state["noise"]) >= 0, "%s : a moi, micro ferme" % where)
	scene.srv_pick(2, (scene._choices.find(scene._noises[1]) + 1) % 4)
	_check(int(scene._totals[1]) == Imitator.DUO_POINTS, "%s : mauvaise reponse payee" % where)
	await _to_the_end(scene, finishes, where)
	_check(finishes[0] == {1: Imitator.DUO_POINTS, 2: Imitator.DUO_POINTS}, "%s : fin %s" % [where, finishes])
	_check(not VoiceChannel.is_on_air() and not CallManager.call_filter.is_valid(), "%s : radio encore ouverte apres la scene" % where)
	_told[where] = "bruit secret, fiche a 4 choix (Echap / E), trouve +%d chacun, a mon tour micro ouvert" % Imitator.DUO_POINTS


## Four players, I judge: candidates without a name, the best one is mine to
## choose, once; the round ends once.
func _check_imitator_judge() -> void:
	var where := "imitateur juge"
	_crowd(4)
	var scene := await _load("res://scenes/minigame_imitator.tscn")
	var finishes: Array = []
	_watch_finish(scene, finishes)
	scene._judge = 1
	scene._order = [3, 2, 4]
	scene.broadcast()
	_check(scene.state["order"] == [0, 0, 0] and int(scene.state["noise"]) >= 0, "%s : vu %s" % [where, scene.state["order"]])
	_check(scene._srv_gate(3) == -1, "%s : micro ouvert pendant l'ecoute" % where)
	Engine.time_scale = 10.0
	await _until(func(): return scene.state["phase"] == Imitator.PERFORM, "%s : un candidat" % where)
	_check(scene._srv_gate(3) == 0 and scene._srv_gate(2) == -1 and scene._srv_gate(1) == -1, "%s : mauvais micro ouvert" % where)
	_check(scene.big_label.text.begins_with("CANDIDAT 1"), "%s : '%s'" % [where, scene.big_label.text])
	await _until(func(): return scene.state["phase"] == Imitator.JUDGE, "%s : le verdict" % where)
	Engine.time_scale = 1.0
	_check(scene.is_modal_open() and not VoiceChannel.is_on_air(), "%s : pas de fiche" % where)
	scene.pick(1)
	scene.srv_pick(1, 0)  # too late
	_check(scene._totals == {1: Imitator.JUDGE_POINTS, 2: Imitator.WIN_POINTS, 3: 0, 4: 0}, "%s : points %s" % [where, scene._totals])
	_check(scene.state["order"] == [3, 2, 4] and scene.big_label.text.contains("AUTRE GAGNE"), "%s : '%s'" % [where, scene.big_label.text])
	await _to_the_end(scene, finishes, where)
	_check(finishes[0] == {1: Imitator.JUDGE_POINTS, 2: Imitator.WIN_POINTS, 3: 0, 4: 0}, "%s : fin %s" % [where, finishes])
	_told[where] = "candidats sans nom, un micro a la fois, le meilleur +%d, le juge +%d" % [Imitator.WIN_POINTS, Imitator.JUDGE_POINTS]


## Three players. The doors open by themselves; I walk into room 2, E on a
## cheese: carried, a second one refused; home: mine. My door shuts with E
## (not from outside, not on somebody's feet) and opens again. Pushed: I drop
## it. At 0:00 the count gives what lies in each room.
func _check_heist() -> void:
	var where := "casse"
	_crowd(3)
	var scene := await _load("res://scenes/minigame_heist.tscn")
	var finishes: Array = []
	_watch_finish(scene, finishes)
	var house: Node3D = scene.house
	var player: CharacterBody3D = scene.get_node("Player")
	_check(scene.state["cheeses"].size() == 9 and not house.doors.is_room_open(1), "%s : depart" % where)
	scene._deliveries = []
	scene._left = 0.0
	await _until(func(): return scene.state["phase"] == "play", "%s : les portes s'ouvrent" % where)
	_check(house.doors.open_rooms.size() == 3, "%s : portes ouvertes %s" % [where, house.doors.open_rooms])
	await get_tree().create_timer(1.0).timeout
	# My door, from inside.
	var r1 := House.room_transform(1)
	var leaf: Node3D = house.door_nodes[1].leaf_body.get_child(0)
	await _aim(player, r1 * Vector3(1.4, 0, 0.6), leaf.global_position)
	_check(player._prompt_text_for(player._current_target()).contains("fermer votre porte"), "%s : invite '%s'" % [where, player._prompt_text_for(player._current_target())])
	await _place_rat(scene, 2, House.doorway(1))
	await _press_key(KEY_E)
	_check(house.doors.is_room_open(1), "%s : porte fermee sur les pieds de quelqu'un" % where)
	await _place_rat(scene, 2, Vector3(0, 0, -6))
	await _press_key(KEY_E)
	_check(not house.doors.is_room_open(1), "%s : E ne ferme pas ma porte" % where)
	_check(house.doors._refusal(2, 1) != "" and house.doors._close_refusal(1, 2) != "", "%s : un autre ouvre chez moi" % where)
	await get_tree().create_timer(0.5).timeout
	_check(not house.is_zone_visible(House.HALL_ZONE), "%s : le hall est encore dessine" % where)
	await _aim(player, r1 * Vector3(2.0, 0, 1.0), leaf.global_position)
	await _press_key(KEY_E)
	_check(house.doors.is_room_open(1), "%s : E ne rouvre pas ma porte" % where)
	# A cheese of room 2.
	var cheese: Node3D = scene._nodes[scene.lying_in(2)[0]["id"]]
	var other: Node3D = scene._nodes[scene.lying_in(2)[1]["id"]]
	await _aim(player, cheese.global_position + Vector3(0, -cheese.global_position.y, 0) + House.room_transform(2).basis * Vector3(0, 0, 1.2), cheese.global_position + Vector3(0, 0.08, 0))
	_check(player._prompt_text_for(player._current_target()).contains("voler"), "%s : invite '%s'" % [where, player._prompt_text_for(player._current_target())])
	await _press_key(KEY_E)
	var carried: Dictionary = scene.carried_by(1)
	_check(not carried.is_empty(), "%s : rien dans les mains" % where)
	_check(scene.srv_take(1, int(other.get_node("Pick").get_meta("cheese"))) == "mains pleines", "%s : deux fromages" % where)
	await get_tree().process_frame
	_check(scene.big_label.text.contains("CHAMBRE 1"), "%s : '%s'" % [where, scene.big_label.text])
	# Pushed over in the hall: on the floor.
	player.global_position = Vector3(0, 0, 3.0)
	await get_tree().process_frame
	house.shove.shoved.emit(2, 1)
	_check(scene.carried_by(1).is_empty() and scene.lying_in(0).size() == 1, "%s : pousse, je le garde" % where)
	await get_tree().create_timer(0.7).timeout  # it bounces first
	await _aim(player, Vector3(0, 0, 4.2), scene.lying_in(0)[0]["pos"] + Vector3(0, 0.08, 0))
	await _press_key(KEY_E)
	_check(not scene.carried_by(1).is_empty(), "%s : pas ramasse par terre" % where)
	player.global_position = r1 * Vector3(1.0, 0, 1.0)
	await _until(func(): return scene.lying_in(1).size() == 4, "%s : rentre chez moi" % where)
	_check(scene._streak == 1, "%s : pas compte" % where)
	# A delivery, then the end.
	scene._deliveries = [[0.0, Heist.GOLD]]
	await _until(func(): return scene.lying_in(0).size() == 1, "%s : la livraison" % where)
	_check(scene.srv_take(1, scene.lying_in(0)[0]["id"]) == "trop loin", "%s : pris depuis ma chambre" % where)
	await _place_rat(scene, 3, Vector3(0, 0, 0.8))
	_check(scene.srv_take(3, scene.lying_in(0)[0]["id"]) == "", "%s : le gros fromage refuse" % where)
	scene._left = 0.05
	await _until(func(): return scene.state["phase"] == "count", "%s : le decompte" % where)
	_check(scene.srv_take(2, 1) != "" and not house.doors.allowed, "%s : encore ouvert apres 0:00" % where)
	await _to_the_end(scene, finishes, where, 6.0)
	_check(finishes[0] == {1: 4, 2: 2, 3: 3}, "%s : fin %s" % [where, finishes])
	_told[where] = "portes ouvertes, la mienne se referme (pas sur quelqu'un), vol, un a la fois, pousse = lache, livraison, en main = 0"


## Five players, me an ordinary rat: my word only, nobody's role in the state;
## my vote with E on the radio; everyone has voted: the verdict at once; the
## intruder out, then Mister White, who types the word... wrong. +3 each.
func _check_undercover() -> void:
	var where := "mot de travers"
	_crowd(5)
	var scene := await _load("res://scenes/minigame_undercover.tscn")
	var finishes: Array = []
	_watch_finish(scene, finishes)
	scene._roles = {1: Undercover.CIVIL, 2: Undercover.CIVIL, 3: Undercover.INTRUDER, 4: Undercover.WHITE, 5: Undercover.CIVIL}
	scene._words = {Undercover.CIVIL: "ascenseur", Undercover.INTRUDER: "escalator", Undercover.WHITE: ""}
	scene.broadcast()
	scene._send_private(1)
	_check(scene.private["word"] == "ascenseur" and scene.private["roles"].is_empty() and scene.state["roles"].is_empty() and scene.state["words"].is_empty(), "%s : secrets" % where)
	_check(scene.big_label.text.contains("ASCENSEUR"), "%s : '%s'" % [where, scene.big_label.text])
	scene._left = 0.0
	await _until(func(): return scene.state["phase"] == "talk", "%s : la 1re manche" % where)
	var radio := _target_point(scene, "interactable_radio")
	await _aim(scene.get_node("Player"), Vector3(radio.x, 0, radio.z + 1.4), radio)
	await _press_key(KEY_E)
	_check(scene.is_modal_open(), "%s : pas de fiche de vote" % where)
	var box: Node = scene.sheet["box"]
	_check(box.find_child("Vote1", true, false) == null and box.find_child("Vote3", true, false) != null, "%s : noms de la fiche" % where)
	box.find_child("Vote3", true, false).pressed.emit()
	_check(scene._votes == {1: 3} and scene.private["vote"] == 3 and not scene.is_modal_open(), "%s : vote %s" % [where, scene._votes])
	scene.srv_vote(2, 2)  # oneself
	scene.srv_vote(2, 9)  # nobody
	_check(scene._votes.size() == 1 and not scene.state.has("votes"), "%s : votes %s" % [where, scene._votes])
	for who in [2, 4, 5]:
		scene.srv_vote(who, 3)
	scene.srv_vote(3, 1)
	await _until(func(): return scene.state["phase"] == "verdict", "%s : tout le monde a vote" % where, 1.0)
	_check(scene.state["verdict"]["peer"] == 3 and scene._in == [1, 2, 4, 5], "%s : verdict %s" % [where, scene.state["verdict"]])
	_check(scene._srv_call_filter(1, 3) != "" and scene._srv_call_filter(1, 2) == "", "%s : appels" % where)
	Engine.time_scale = 6.0
	await _until(func(): return scene.state["phase"] == "talk" and int(scene.state["manche"]) == 2, "%s : la 2e manche" % where)
	Engine.time_scale = 1.0
	for who in [1, 2, 5]:
		scene.srv_vote(who, 4)
	scene._left = 0.0  # Mister White hasn't voted: the time decides
	Engine.time_scale = 6.0
	await _until(func(): return scene.state["phase"] == "guess", "%s : son dernier mot" % where)
	Engine.time_scale = 1.0
	_check(not scene.is_modal_open(), "%s : la fiche du mot est pour lui" % where)
	scene.srv_guess(1, "ascenseur")  # not him
	scene.srv_guess(4, "tapis roulant")
	_check(scene.state["phase"] == "guessed" and not scene._white_won and scene.state["guess"] == "tapis roulant", "%s : son mot" % where)
	await _to_the_end(scene, finishes, where, 6.0)
	_check(finishes[0] == {1: 3, 2: 3, 3: 0, 4: 0, 5: 3}, "%s : fin %s" % [where, finishes])
	_check(not CallManager.call_filter.is_valid(), "%s : appels encore filtres" % where)
	_told[where] = "mon mot seulement, vote a la radio, verdict des que tous ont vote, Mister White tape un mot, +3 aux autres"


## Three players. "Autre" speaks: the order is a secret, I walk to a side and
## it counts where I stand at 0:00; wrong: on my back. Then I speak: on the
## crate, with my order, unpushable; +1 per rat fooled.
func _check_truth() -> void:
	var where := "verite ou arnaque"
	_crowd(3)
	var scene := await _load("res://scenes/minigame_truth.tscn")
	var finishes: Array = []
	_watch_finish(scene, finishes)
	var player: CharacterBody3D = scene.get_node("Player")
	scene._speakers = [2, 1]
	scene._srv_turn(0)
	scene._truth = true
	scene.my_order = 0
	scene.broadcast()
	_check(scene.state["truth"] == 0 and scene.order_label.visible == false and House.zone_at(player.global_position) == House.HALL_ZONE, "%s : depart" % where)
	scene._left = 0.0
	await _until(func(): return scene.state["phase"] == "talk", "%s : il parle" % where)
	_check(not scene._srv_may_push(1, 2) and scene._srv_may_push(1, 3), "%s : on pousse l'orateur" % where)
	await _place_rat(scene, 3, Vector3(0.4, 0, -4.0))
	player.global_position = Vector3(0, 0, 4.0)
	_check(scene.side() == Truth.LIE_SIDE, "%s : mauvais cote en %s" % [where, player.global_position])
	# process_frame comes BEFORE that frame's _process(): the HUD follows one
	# frame later (seen on the exported .exe, faster than the editor).
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	_check(scene.big_label.text.contains("NE LE CROYEZ PAS"), "%s : '%s'" % [where, scene.big_label.text])
	scene._left = 0.0
	await _until(func(): return scene.state["phase"] == "verdict", "%s : verdict" % where)
	_check(scene.state["truth"] == 1 and scene._totals == {1: 0, 2: 1, 3: 1}, "%s : points %s" % [where, scene._totals])
	_check(not player.is_down(), "%s : tombe avant la reponse" % where)
	await _until(func(): return player.is_down(), "%s : berne, sur le dos" % where, 4.0)
	Engine.time_scale = 4.0
	await _until(func(): return scene.state["turn"] == 1, "%s : mon tour" % where)
	Engine.time_scale = 1.0
	_check(scene.am_speaker() and scene.my_order != 0 and scene.order_label.visible, "%s : pas d'ordre" % where)
	_check(Vector2(player.global_position.x, player.global_position.z).length() < 0.3, "%s : pas sur la caisse" % where)
	scene._truth = false
	scene._left = 0.0
	await _until(func(): return scene.state["phase"] == "talk", "%s : je parle" % where)
	await _place_rat(scene, 2, Vector3(-0.4, 0, -5.0))
	await _place_rat(scene, 3, Vector3(0.4, 0, -4.0))
	scene._left = 0.0
	await _until(func(): return scene.state["phase"] == "verdict", "%s : verdict 2" % where)
	await _to_the_end(scene, finishes, where, 6.0)
	_check(finishes[0] == {1: 2, 2: 1, 3: 1}, "%s : fin %s" % [where, finishes])
	_told[where] = "ordre secret, le cote ou l'on est a 0:00 compte, berne = par terre, +1 par rat berne"


## Three players in the dark. A phone rings in room 4: another one says nothing,
## from too far: refused, from close +2. Then a trapped one: it ticks from very
## close only, "Allô ?", it swells, KABOOOM: -2, I fly down the hall, sooty,
## the one next to me falls too, the phone is a wreck. Nobody answers: 0.
func _check_ghost() -> void:
	var where := "sonnerie fantome"
	_crowd(3)
	var scene := await _load("res://scenes/minigame_ghost_phone.tscn")
	var finishes: Array = []
	_watch_finish(scene, finishes)
	var player: CharacterBody3D = scene.get_node("Player")
	_check(House.zone_at(player.global_position) == House.HALL_ZONE and scene._fx.torch != null, "%s : dans le hall avec une torche" % where)
	await _until(func(): return scene._opened, "%s : portes ouvertes" % where, 12.0)
	_check(scene.house.doors.open_rooms.size() == 8 and AudioManager.music_context_name == "", "%s : 8 portes, silence" % where)
	scene._traps = [false, true, false, false, false, false]
	scene._srv_phase("silence", 60.0)
	scene.srv_ring(4)
	_check(scene.bell.playing and scene.bell.global_position.distance_to(Ghost.phone_position(4)) < 0.3, "%s : ca sonne ailleurs %s" % [where, scene.bell.global_position])
	_check(scene.srv_pick_up(1, 4) == "trop loin" and scene.srv_pick_up(1, 5) == "mauvais telephone", "%s : decroche du hall" % where)
	var spot: Vector3 = House.room_transform(4) * Vector3(0, 0, -1.1)
	await _aim(player, spot, scene.phone(4)["prop"].global_position + Vector3(0, 0.12, 0))
	_check(player._prompt_text_for(player._current_target()).contains("décrocher"), "%s : '%s'" % [where, player._prompt_text_for(player._current_target())])
	await _press_key(KEY_E)
	_check(scene.state["phase"] == "hello" and scene.state["who"] == 1 and scene.state["trap"] == false and not scene.bell.playing, "%s : allo ? %s" % [where, scene.state["phase"]])
	await _until(func(): return scene.state["phase"] == "good", "%s : bon appel" % where)
	_check(scene._totals == {1: 2, 2: 0, 3: 0} and scene.ticks == 0, "%s : +2 %s, %d tics" % [where, scene._totals, scene.ticks])
	# The trap.
	scene._call = 1
	scene.srv_ring(6)
	await get_tree().create_timer(0.6).timeout
	_check(scene.ticks == 0, "%s : tic-tac de loin" % where)
	player.global_position = House.room_transform(6) * Vector3(0, 0, -1.1)
	await _place_rat(scene, 2, House.room_transform(6) * Vector3(1.0, 0, -0.6))
	await _until(func(): return scene.ticks > 0, "%s : tic-tac" % where)
	_check(not str(scene.state).contains("\"trap\": true"), "%s : le piege se voit" % where)
	_check(scene.srv_pick_up(1, 6) == "", "%s : refuse" % where)
	await _until(func(): return scene.state["phase"] == "swell", "%s : il gonfle" % where)
	await get_tree().create_timer(0.6).timeout
	_check(scene.phone(6)["visual"].scale.x > scene.phone(6)["scale"].x * 1.4, "%s : pas gonfle" % where)
	await _until(func(): return scene.state["phase"] == "boom", "%s : boum" % where)
	_check(scene.boom.running and scene._totals == {1: 0, 2: 0, 3: 0} and scene._wrecked == [6], "%s : -2 %s" % [where, scene._totals])
	_check(player.is_flying() and player.is_down() and scene.house.self_rat.outfit._sooty, "%s : je ne vole pas" % where)
	_check(scene.house.shove.is_down(2) and not scene.house.shove.is_down(3), "%s : le voisin tombe, pas l'autre" % where)
	await _until(func(): return not player.is_flying(), "%s : j'atterris" % where)
	_check(House.zone_at(player.global_position) == House.HALL_ZONE and absf(player.global_position.z - House.doorway(6).z) > 5.0, "%s : atterri en %s" % [where, player.global_position])
	_check(scene.phone(6).has("wreck") and scene.phone_prompt(scene.phone(6)["prop"].get_node("PhoneCollision")) == "", "%s : telephone intact" % where)
	await _until(func(): return not player.is_down(), "%s : debout" % where, 5.0)
	# Nobody.
	scene._call = 2
	scene.srv_ring(1)
	scene._left = 0.0
	await _until(func(): return scene.state["phase"] == "missed", "%s : personne" % where)
	scene._call = 5
	await _to_the_end(scene, finishes, where, 6.0)
	_check(finishes[0] == {1: 0, 2: 0, 3: 0}, "%s : fin %s" % [where, finishes])
	_told[where] = "on entend d'ou ca sonne, +2, piege : tic-tac de pres, -2, vol plane dans le hall, suie, le voisin tombe"
