extends Node
## Dev-only: checks the shared base gameplay in EVERY scene with a player,
## the way a player does it — real raycast physics, real key events:
##
##     godot --headless --path . res://scripts/dev/interaction_test.tscn
##
##   room.tscn            : Tab hides the lobby overlay, aim at the phone,
##                          E opens the phone (call_ui), Escape closes it.
##   minigame_two_buttons : same phone check, then aim at the green pedestal,
##                          E registers a "cooperate" choice.
##   room.tscn door      : the door is locked (no house): prompt + E does
##                          nothing.
##   minigame_hall_free  : the shared house (scripts/house/). Doors not
##                          allowed: E refused (client side and a direct
##                          RPC); allowed: E opens MY door, I walk out
##                          through it into the hall and back (real
##                          physics), it stays open; another player's shut
##                          door blocks me and can't be opened; what's drawn
##                          follows; phone in my room; the round ends once
##                          with 0 points.
##   minigame_slot_machine: same phone check, then aim at the machine, E
##                          draws (server records it, points hidden until
##                          the reel stops), a second E / a direct RPC
##                          during the animation is refused, then the whole
##                          45 s at 30x with repeated draws: finish_round
##                          once, with every draw counted.
##   minigame_pair_impair : the rule in my room's bubble; E opens my door,
##                          I walk out and back in: still counted out; at
##                          0:00 the doors lock BEFORE the count, the bubble
##                          gives the verdict, finish_round once (alone out:
##                          -2, the other 0). Second game: after 0:00 my E
##                          and a direct RPC are refused, the score is the
##                          one of the doors open at 0:00.
##   minigame_radio       : a call in progress is cut on arrival; my secret
##                          room isn't my lobby one, my voice is disguised;
##                          the bubble lists the rooms; the phone is
##                          anonymous (panel, call strip, roster: rooms
##                          only, no name, no peer id); E on the radio opens
##                          the answers sheet (modal), a bad direct RPC is
##                          cleaned by the server, ">" puts a name behind a
##                          room; no secret in the synced state before 0:00;
##                          after 0:00 answers refused, the reveal, then
##                          finish_round once (+5 to me, the only one
##                          right); leaving the scene ends the anonymous
##                          mode and the disguise.
##   minigame_roulette    : a call in progress is cut; I start in the hall
##                          (hall voice on), my door is locked; holding the
##                          gun (17 %), aim at the other's rat + E: a blank,
##                          the gun is theirs (20 %); my R and a direct RPC
##                          refused; a living player's call refused (only
##                          the dead phone); their 10 s run out: the shot
##                          goes off on them, real: their rat falls, I
##                          survive, finish_round once (+5 / 0). Second
##                          game: R on myself, real: I wake up in my room
##                          (hall voice off), finish_round (0 / +5).
##   minigame_clown       : a call in progress holds (base rule); I start
##                          in my room, my door locked; my costume arrives
##                          (mine only: nothing secret in the synced state),
##                          my own rat wears it, only the mirror's camera
##                          draws it, the mirror follows my eye; E on the
##                          radio opens the sheet (modal), picking the other
##                          player is kept by the server; at 0:00 an answer
##                          is refused, the reveal names the odd one,
##                          finish_round once (+5 to me, right).
##   minigame_pair        : in my room, door locked; E on the radio opens
##                          the sheet (modal, without me in it), picking
##                          the other player is kept; myself / an unknown
##                          peer refused; nothing of anyone's choice synced
##                          before 0:00; the other one picks me (mutual):
##                          the bubble announces the pair, finish_round
##                          once (+2 / +2). (A late change: test_pair.sh.)
##   minigame_middle      : in my room, door locked; E on the radio opens
##                          the sheet (modal), typing "abc" + Enter is
##                          refused, "3,5" + Enter is kept by the server
##                          and closes it; nothing synced before 0:00; the
##                          others' 70 and 20: average 31,17, a change to
##                          31 after 0:00 refused, finish_round once (20:
##                          +3).
##   minigame_vote_good / _bad : I start in the hall, door locked; aiming
##                          at a rat from 4 m + E votes for them (server),
##                          the count shows under their name; aiming at the
##                          other one moves my vote; at 0:00 a late vote is
##                          refused, the most voted +2 (good) / -2 (bad, me
##                          this time), finish_round once each.
##   (room.tscn's phone reads "Chambre N — Name".)
##
## Runs offline (no network peer: we're "server" peer 1) with a fake second
## player so the mini-game has someone to pair us with. Prints
## RESULT_MARKER, then quits. Add new mini-games with a player here.

const RESULT_MARKER := "INTERACTION_TEST_RESULT"

var _problems: Array[String] = []


func _ready() -> void:
	_run.call_deferred()


## What is checked, in order: [name, check, what the result line says]. Each one
## starts from the same two players. `--shard=2of4` runs a part of them
## (check_parallel.sh runs the parts side by side).
func _steps() -> Array:
	return [
		["salon", _check_room, func(): return "tuiles des mini-jeux, porte fermee, telephone Chambre N — Nom"],
		["deux boutons", _check_two_buttons, func(): return "telephone, Tab, bouton, chrono, 5 manches de 30 s, couples sur la bulle, effet bouton, gains 2/4, absent 0 / partenaire +1"],
		["machine a sous", _check_slot_machine, func(): return _slot_summary],
		["maison", _check_house, func(): return _house_summary],
		["pair ou impair", _check_pair_impair, func(): return _pair_summary],
		["radio", _check_radio, func(): return _radio_summary],
		["roulette", _check_roulette, func(): return _roulette_summary],
		["clown", _check_clown, func(): return _clown_summary],
		["paire", _check_pair_game, func(): return _pair_game_summary],
		["milieu", _check_middle, func(): return _middle_summary],
		["vote bienveillant", _check_vote.bind(false), func(): return _vote_summary],
		["vote malveillant", _check_vote.bind(true), func(): return _vote_summary],
		["patate chaude", _check_bomb, func(): return _bomb_summary],
		["black jack", _check_blackjack, func(): return _blackjack_summary],
		["chaises musicales", _check_chairs, func(): return _chairs_summary],
		["appels", _check_call_length, func(): return _call_summary],
		["voix par joueur", _check_voice_mixer, func(): return _mixer_summary],
	]


func _run() -> void:
	var shard := 0
	var shards := 1
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shard="):
			shard = int(arg.get_slice("=", 1).get_slice("of", 0)) - 1
			shards = int(arg.get_slice("=", 1).get_slice("of", 1))
	var done: Array[String] = []
	var steps := _steps()
	for i in steps.size():
		if i % shards != shard:
			continue
		NetworkManager.players = {1: {"name": "Moi", "room": 1}, 2: {"name": "Autre", "room": 2}}
		var t0 := Time.get_ticks_msec()
		await steps[i][1].call()
		done.append("%s (%s)" % [steps[i][0], steps[i][2].call()])
		print("[interaction] %s : %.1f s" % [steps[i][0], (Time.get_ticks_msec() - t0) / 1000.0])
	if _problems.is_empty():
		print("%s: OK %s" % [RESULT_MARKER, " + ".join(done)])
	else:
		print("%s: FAIL %s" % [RESULT_MARKER, "; ".join(_problems)])
	get_tree().quit(0 if _problems.is_empty() else 1)


func _check_room() -> void:
	var room := await _load("res://scenes/room.tscn")
	var player: Node = room.get_node("Player")
	_check(player._game_ui.is_blocking(), "salon : l'overlay de partie devrait etre affiche au depart")
	await _check_lobby_tiles(player._game_ui)
	await _press_key(KEY_TAB)
	_check(not player._is_ui_open(), "salon : Tab devrait masquer l'overlay")
	await _check_phone(player, room, "salon")
	await _check_phone_labels(player, "salon")
	var room_door := _target_point(room, "interactable_door")
	await _aim(player, Vector3(room_door.x - 1.2, 0, room_door.z), room_door)
	var door_prompt: String = player._prompt_text_for(player._current_target())
	_check(door_prompt.contains("fermée"), "salon : invite de la porte '%s'" % door_prompt)
	await _press_key(KEY_E)
	_check(not player._current_target().get_meta("door").is_open(), "salon : la porte s'est ouverte hors de la maison")
	room.queue_free()
	await get_tree().process_frame


func _check_two_buttons() -> void:
	var minigame := await _load("res://scenes/minigame_two_buttons.tscn")
	var player: Node = minigame.get_node("Player")
	_check(player._game_ui == null, "mini-jeu : pas d'overlay de partie attendu")
	await _check_phone(player, minigame, "mini-jeu")
	var green := _target_point(minigame, "interactable_button_cooperate")
	await _aim(player, Vector3(green.x, 0, green.z + 0.9), green)
	var prompt: String = player._prompt_text_for(player._current_target())
	_check(prompt.contains("COOPÉRER"), "mini-jeu : invite attendue pour le bouton vert, obtenu '%s'" % prompt)
	await _press_key(KEY_E)
	_check(minigame._choices.get(1, "") == minigame.CHOICE_COOPERATE, "mini-jeu : E sur le bouton vert n'a pas enregistre COOPERER")
	_check(minigame._feedback_label.text.contains("COOPÉRER") and minigame._feedback_label.modulate.a > 0.5,
		"mini-jeu : pas de confirmation visuelle apres l'appui ('%s')" % minigame._feedback_label.text)

	var bubble_text: String = minigame._score_bubble._label.text
	_check(bubble_text.contains("VOUS") and bubble_text.contains("Autre"), "mini-jeu : la bulle des scores ne liste pas tous les joueurs ('%s')" % bubble_text)
	# The couples are on the bubble in front (and on the HUD), not behind.
	_check(bubble_text.contains("> VOUS + Autre"), "mini-jeu : le couple n'est pas sur la bulle ('%s')" % bubble_text)
	_check(minigame._partner_label.text.contains("Autre"), "mini-jeu : partenaire absent du HUD ('%s')" % minigame._partner_label.text)
	_check(not minigame._wall_sign.text.contains("en couple avec"), "mini-jeu : le couple est encore sur l'affiche du fond")

	# Live countdown: the HUD text must change between frames, not only on
	# the host's per-manche broadcasts.
	var timer_before: String = minigame._timer_label.text
	await get_tree().create_timer(1.1).timeout
	var timer_after: String = minigame._timer_label.text
	_check(timer_after != timer_before, "mini-jeu : le chrono ne bouge pas ('%s')" % timer_after)
	_check(timer_after.begins_with("Manche 1 / %d" % minigame.TURN_COUNT) and minigame.TURN_COUNT == 5 and minigame.TURN_SECONDS >= 30.0,
		"mini-jeu : HUD inattendu '%s'" % timer_after)

	# Whole tour at 30x speed: must end after exactly TURN_COUNT manches.
	Engine.time_scale = 30.0
	var deadline := Time.get_ticks_msec() + 11000
	while not minigame._finished and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	Engine.time_scale = 1.0
	_check(minigame._finished, "mini-jeu : le tour ne s'est pas termine")
	_check(minigame._turn_number == minigame.TURN_COUNT, "mini-jeu : %d manches jouees au lieu de %d" % [minigame._turn_number, minigame.TURN_COUNT])
	# The payoffs (balance audit 2026-10-17): the other one never chose
	# (absent): manche 1 my cooperation -> +1, the other 4 manches nobody
	# chose -> 0 / 0. The table itself, and the sign.
	_check(minigame._accumulated == {1: minigame.POINTS_ABSENT_PARTNER, 2: 0}, "mini-jeu : totaux %s avec un absent" % [minigame._accumulated])
	var c: String = minigame.CHOICE_COOPERATE
	var b: String = minigame.CHOICE_BETRAY
	var x: String = minigame.CHOICE_ABSENT
	_check(minigame._resolve_pair(c, c) == [2, 2] and minigame._resolve_pair(b, c) == [4, 0] and minigame._resolve_pair(b, b) == [0, 0]
		and minigame._resolve_pair(x, b) == [0, 1] and minigame._resolve_pair(c, x) == [1, 0] and minigame._resolve_pair(x, x) == [0, 0],
		"mini-jeu : table des gains")
	_check(minigame._wall_sign.text.contains("+2 / +2") and minigame._wall_sign.text.contains("Pas de choix"), "mini-jeu : regle affichee '%s'" % minigame._wall_sign.text)
	minigame.queue_free()
	await get_tree().process_frame


## The lobby's mini-game tiles (game_ui.gd): one per pool game, each with
## its icon; the host's click takes a game out (server state + dimmed tile)
## and a second click puts it back.
func _check_lobby_tiles(game_ui: CanvasLayer) -> void:
	var where := "salon (tuiles)"
	var tiles: Array = game_ui._content.find_children("Tile_*", "Button", true, false)
	_check(tiles.size() == GameManager.MINIGAME_SCENES.size(), "%s : %d tuiles pour %d mini-jeux" % [where, tiles.size(), GameManager.MINIGAME_SCENES.size()])
	for game_id in GameManager.MINIGAME_SCENES:
		_check(GameManager.MINIGAME_ICONS.has(game_id) and GameManager.game_icon(game_id) != null, "%s : pas d'icone pour %s" % [where, game_id])
	var tile: Button = game_ui._content.find_child("Tile_Game_B", true, false)
	if tile == null:
		_check(false, "%s : pas de tuile Game_B" % where)
		return
	_check(tile.button_pressed and not tile.disabled, "%s : la tuile de l'hote devrait etre active et cliquable" % where)
	tile.button_pressed = false  # the host's click
	await get_tree().process_frame
	_check(not GameManager.state["selected_games"].has("Game_B"), "%s : le clic n'a pas retire Game_B" % where)
	tile = game_ui._content.find_child("Tile_Game_B", true, false)
	_check(tile != null and not tile.button_pressed, "%s : la tuile retiree n'est pas grisee" % where)
	if tile:
		tile.button_pressed = true
		await get_tree().process_frame
	_check(GameManager.state["selected_games"].has("Game_B"), "%s : le second clic n'a pas remis Game_B" % where)


var _slot_summary := ""


func _check_slot_machine() -> void:
	var where := "machine a sous"
	var slots := await _load("res://scenes/minigame_slot_machine.tscn")
	var player: Node = slots.get_node("Player")
	_check(player._game_ui == null, "%s : pas d'overlay de partie attendu" % where)
	await _check_phone(player, slots, where)
	var finishes: Array = []
	_watch_finish(slots, finishes)

	var machine := _target_point(slots, "interactable_slot_machine")
	await _aim(player, Vector3(machine.x, 0, machine.z + 1.3), machine)
	var prompt: String = player._prompt_text_for(player._current_target())
	_check(prompt.contains("levier"), "%s : invite attendue pour la machine, obtenu '%s'" % [where, prompt])

	# E: one draw, recorded by the server, NOT shown before the reel stops.
	await _press_key(KEY_E)
	_check(slots._spin_history.size() == 1, "%s : E n'a pas lance de tirage (%d recus)" % [where, slots._spin_history.size()])
	if slots._spin_history.size() != 1:
		slots.queue_free()
		return
	var prize: int = slots._spin_history[0]
	_check(slots._totals.get(1) == prize, "%s : le serveur n'a pas enregistre le tirage (%s, tire %d)" % [where, slots._totals, prize])
	_check(slots._view.is_busy(), "%s : la machine devrait etre en animation" % where)
	_check(slots._shown_total == 0 and slots._score_label.text.begins_with("0 pts"),
		"%s : les points s'affichent avant la fin des rouleaux ('%s')" % [where, slots._score_label.text])

	# Second E during the animation: refused (client side), and the same
	# request sent straight to the server (bypassing the UI) too.
	await _press_key(KEY_E)
	_check(slots._spin_history.size() == 1, "%s : un 2e E pendant l'animation a lance un tirage" % where)
	_check(slots._feedback_label.text.contains("cours") and slots._feedback_label.modulate.a > 0.5,
		"%s : pas de message de refus ('%s')" % [where, slots._feedback_label.text])
	slots._awaiting_result = true  # as if the client had sent it
	slots.request_spin()
	_check(slots._spin_history.size() == 1 and slots._totals.get(1) == prize, "%s : le serveur a accepte un tirage pendant l'animation" % where)
	_check(not slots._awaiting_result, "%s : le refus du serveur n'est pas revenu au client" % where)

	# Reel stops -> my points appear (HUD + bubble), the draw is revealed.
	var deadline := Time.get_ticks_msec() + 6000
	while slots._view.is_busy() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	_check(not slots._view.is_busy(), "%s : l'animation ne se termine pas" % where)
	_check(slots._shown_total == prize and slots._score_label.text.begins_with("%d pts" % prize),
		"%s : score affiche '%s' apres un tirage de %d" % [where, slots._score_label.text, prize])
	_check(slots.state["totals"].get(1) == prize, "%s : tirage non revele aux autres (%s)" % [where, slots.state["totals"]])
	var sign_text := "(%+d)" % prize
	_check(slots._score_bubble._label.text.contains(sign_text), "%s : bulle sans '%s' ('%s')" % [where, sign_text, slots._score_bubble._label.text])
	_check(not slots._score_bubble._label.text.contains("+-"), "%s : signe mal formate dans la bulle" % where)

	# The rest of the 45 s at 30x, pulling the lever whenever possible.
	Engine.time_scale = 30.0
	deadline = Time.get_ticks_msec() + 10000
	# The closing phase can last a single frame (no draw running at 0:00):
	# watch the broadcast that announces it rather than polling per frame.
	var saw_closing := [false]
	slots.state_changed.connect(func(): saw_closing[0] = saw_closing[0] or slots.state["phase"] == slots.PHASE_CLOSING)
	while not slots._finished and Time.get_ticks_msec() < deadline:
		if slots._can_play_locally() and not slots._view.is_busy() and not slots._awaiting_result:
			await _press_key(KEY_E)
		else:
			await get_tree().process_frame
	Engine.time_scale = 1.0
	for i in 10:
		await get_tree().process_frame
	var drawn: int = slots._spin_history[-1]  # only the last draw counts
	_check(slots._finished, "%s : le mini-jeu ne s'est pas termine" % where)
	_check(saw_closing[0], "%s : pas de phase de fin (derniers tirages)" % where)
	_check(finishes.size() == 1, "%s : finish_round appele %d fois" % [where, finishes.size()])
	if finishes.size() == 1:
		var totals: Dictionary = finishes[0]
		_check(totals.get(1) == drawn and totals.get(2) == 0 and totals.size() == 2,
			"%s : totaux %s, attendu {1: %d, 2: 0}" % [where, totals, drawn])
	_check(slots._spin_history.size() >= 5, "%s : seulement %d tirages en 45 s" % [where, slots._spin_history.size()])
	var count: int = slots._spin_history.size()
	slots.request_spin()  # after the end: refused
	_check(slots._spin_history.size() == count, "%s : tirage accepte apres la fin" % where)
	_slot_summary = "%d tirages, seul le dernier compte (%+d), finish_round x1" % [count, drawn]
	slots.queue_free()
	await get_tree().process_frame


var _house_summary := ""
const House := preload("res://scripts/house/house.gd")
const RatAvatar := preload("res://scripts/house/rat_avatar.gd")


func _check_house() -> void:
	var where := "maison"
	NetworkManager.players = {1: {"name": "Moi", "room": 1}, 2: {"name": "Autre", "room": 2}}
	var scene := await _load("res://scenes/minigame_hall_free.tscn")
	var house: Node3D = scene.house
	var player: CharacterBody3D = scene.get_node("Player")
	var finishes: Array = []
	_watch_finish(scene, finishes)
	_check(House.zone_at(player.global_position) == 1, "%s : pas apparu dans la chambre 1" % where)
	_check(not house.get_node("Hall").visible and not house.room_nodes[2].visible,
		"%s : porte fermee, le hall et les autres chambres ne devraient pas etre dessines" % where)
	await _check_phone(player, scene, where)

	var door: Node3D = house.door_nodes[1]
	var room := House.room_transform(1)
	var leaf: Vector3 = door.leaf_body.get_child(0).global_position
	# Doors not allowed: refused, by the prompt / E and by the server.
	house.doors.set_allowed(false)
	await _aim(player, room * Vector3(2.0, 0, 1.0), leaf)
	var prompt: String = player._prompt_text_for(player._current_target())
	_check(prompt.contains("fermée"), "%s : portes interdites, invite '%s'" % [where, prompt])
	await _press_key(KEY_E)
	house.doors._rpc_request_open(1)  # straight to the server
	await get_tree().create_timer(0.3).timeout
	_check(not door.is_open(), "%s : la porte s'est ouverte alors que le mini-jeu ne l'autorise pas" % where)
	# Another player's door: never mine to open.
	house.doors.set_allowed(true)
	house.doors._rpc_request_open(2)
	_check(not house.doors.is_room_open(2), "%s : le serveur a ouvert la porte d'un autre" % where)
	# Allowed: E opens my door.
	await _aim(player, room * Vector3(2.0, 0, 1.0), leaf)
	prompt = player._prompt_text_for(player._current_target())
	_check(prompt.contains("ouvrir"), "%s : invite '%s' pour ma porte" % [where, prompt])
	await _press_key(KEY_E)
	await get_tree().create_timer(1.2).timeout  # the leaf swings
	_check(door.is_open() and absf(door.hinge.rotation.y) > 1.0, "%s : E n'a pas ouvert ma porte (angle %.2f)" % [where, door.hinge.rotation.y])
	_check(house.get_node("Hall").visible, "%s : porte ouverte, le hall devrait etre dessine" % where)

	# Out through the door into the hall, then back (real collisions).
	var hall_spot := Vector3(-1.0, 0, House.door_world_z(1))
	var out_ok := await _walk(player, [room * Vector3(2.4, 0, 1.0), room * Vector3(3.9, 0, 1.0), hall_spot])
	_check(out_ok and House.zone_at(player.global_position) == 0, "%s : impossible de sortir dans le hall (%s)" % [where, player.global_position])
	_check(house.local_zone() == 0 and not house.room_nodes[2].visible and house.door_nodes[2].is_visible_in_tree(),
		"%s : depuis le hall, la chambre 2 fermee ne doit pas etre dessinee (sa porte si)" % where)
	# Room 2's door is shut: walking into it, I'm stopped.
	var d2 := House.room_transform(2)
	var blocked := not await _walk(player, [Vector3(1.4, 0, House.door_world_z(2)), d2 * Vector3(2.0, 0, 1.0)], 1500)
	_check(blocked and House.zone_at(player.global_position) == 0, "%s : la porte fermee de la chambre 2 ne m'a pas arrete (%s)" % [where, player.global_position])
	var back_ok := await _walk(player, [hall_spot, room * Vector3(3.9, 0, 1.0), room * Vector3(2.0, 0, 1.0), room * Vector3(0, 0, 0.5)])
	_check(back_ok and House.zone_at(player.global_position) == 1, "%s : impossible de rentrer dans ma chambre (%s)" % [where, player.global_position])
	_check(door.is_open(), "%s : ma porte s'est refermee" % where)
	await _aim(player, room * Vector3(2.0, 0, 1.4), leaf)
	_check(player._prompt_text_for(player._current_target()) == "", "%s : une porte ouverte ne devrait rien proposer" % where)

	# The dances wheel: hold Ctrl, point a sector, release.
	var wheel: CanvasLayer = house.emote_wheel
	_check(wheel != null, "%s : pas de roue des danses" % where)
	if wheel:
		await _press_ctrl(true)
		_check(wheel.is_open() and player._is_ui_open(), "%s : Ctrl n'ouvre pas la roue (ou elle ne bloque pas la camera)" % where)
		var motion := InputEventMouseMotion.new()
		motion.position = get_viewport().get_final_transform() * (wheel._center() + wheel._sector_dir(1) * 150.0)  # sector 1 = emote 2, "Disco" (whatever the number of emotes)
		Input.parse_input_event(motion)
		await get_tree().process_frame
		await _press_ctrl(false)
		_check(not wheel.is_open() and house.local_emote == 2, "%s : la roue n'a pas lance Disco (emote %d)" % [where, house.local_emote])
		_check(house.emote_flags(0.0) & 0x0F == 2, "%s : l'emote n'est pas dans le paquet de pose" % where)
		_check(house.emote_flags(1.5) == 0, "%s : bouger devrait arreter la danse" % where)
		# Released in the middle: nothing.
		await _press_ctrl(true)
		motion = InputEventMouseMotion.new()
		motion.position = get_viewport().get_final_transform() * wheel._center()
		Input.parse_input_event(motion)
		await get_tree().process_frame
		await _press_ctrl(false)
		_check(house.local_emote == 0, "%s : relacher au centre a lance une danse" % where)

	# The emote grid: H opens it (modal), a tile = that emote, with its
	# music (a stand-in file); moving stops both. H again / Escape close it.
	var grid: CanvasLayer = house.emote_grid
	_check(grid != null and grid.tiles.size() == RatAvatar.EMOTE_COUNT, "%s : pas de grille des emotes (H)" % where)
	if grid:
		AudioManager.emote_music_overrides = {"boxe": "res://assets/music/moil_loop.ogg", "chaise": "res://assets/music/moil_loop.ogg"}
		await _press_key(KEY_H)
		_check(grid.is_open() and player._is_ui_open() and not wheel.is_open(), "%s : H n'ouvre pas la grille (ou elle ne bloque pas la camera)" % where)
		var music_text: String = grid.tiles[2].find_child("Music", true, false).text
		_check(music_text.contains("moil_loop") and grid.tiles[0].find_child("Music", true, false).text.contains("pas de musique"),
			"%s : la grille n'indique pas les musiques ('%s')" % [where, music_text])
		grid.tiles[2].pressed.emit()
		await get_tree().process_frame
		_check(not grid.is_open() and house.local_emote == 3 and house.emote_flags(0.0) & 0x0F == 3, "%s : la tuile 3 n'a pas lance La boxe (emote %d)" % [where, house.local_emote])
		_check(house.local_emote_music != null and house.local_emote_music.playing, "%s : la musique de mon emote ne joue pas" % where)
		# Third person while it lasts: my own rat doing it, a camera behind.
		for i in 4:
			await get_tree().process_frame
		_check(house.is_third_person() and house.self_rat.visible and house.self_rat.current_clip == "emote/3"
			and house.tp_camera.global_position.distance_to(player.global_position) > 1.0,
			"%s : pas en 3e personne pendant l'emote (%s)" % [where, house.self_rat.current_clip if house.self_rat else "pas de rat"])
		house.emote_flags(1.5)
		_check(house.local_emote == 0 and not house.local_emote_music.playing, "%s : bouger n'arrete pas l'emote / sa musique" % where)
		await get_tree().process_frame
		_check(not house.is_third_person() and not house.self_rat.visible and (player.get_node("Head/Camera3D") as Camera3D).current,
			"%s : pas revenu en 1re personne apres l'emote" % where)
		await _press_key(KEY_H)
		await _press_key(KEY_H)
		_check(not grid.is_open(), "%s : H ne referme pas la grille" % where)
		await _press_key(KEY_H)
		await _press_key(KEY_ESCAPE)
		_check(not grid.is_open() and house.local_emote == 0, "%s : Echap ne referme pas la grille (ou a lance une emote)" % where)
		# Another player's rat doing an emote in front of me: its clip and
		# its music, from the rat; out of sight (its room) = silent.
		var other: Node3D = house.avatars.avatars.get(2)
		if other:
			var now := Time.get_ticks_msec()
			for k in 4:
				other.push_snapshot({"seq": 100 + k, "time": now + k * 50, "pos": room * Vector3(-1.0, 0, 0.0), "yaw": 0.0, "pitch": 0.0, "speed": 0.0, "flags": (1 << 4) | 4})
			await get_tree().create_timer(0.5).timeout
			_check(other.current_clip == "emote/4" and other.emote_music and other.emote_music.playing,
				"%s : le rat de l'autre ne fait pas La chaise invisible en musique (clip '%s')" % [where, other.current_clip])
			now = Time.get_ticks_msec()
			for k in 4:
				other.push_snapshot({"seq": 200 + k, "time": now + k * 50, "pos": House.room_transform(2) * Vector3(0, 0, 0.5), "yaw": 0.0, "pitch": 0.0, "speed": 0.0, "flags": (1 << 4) | 4})
			await get_tree().create_timer(0.5).timeout
			_check(not other.visible and not other.emote_music.playing, "%s : musique d'emote entendue d'une chambre fermee" % where)
		AudioManager.emote_music_overrides = {}
		AudioManager._emote_music_cache.clear()

	# The round: 0 points for all, finish_round once.
	Engine.time_scale = 30.0
	var deadline := Time.get_ticks_msec() + 8000
	while finishes.is_empty() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	Engine.time_scale = 1.0
	for i in 10:
		await get_tree().process_frame
	_check(finishes.size() == 1 and finishes[0] == {1: 0, 2: 0}, "%s : fin %s, attendu une fois {1: 0, 2: 0}" % [where, finishes])
	_house_summary = "portes refusees/ouverte, sortie + retour, porte fermee bloquante, roue des emotes (Ctrl) + grille (H) avec musique, 3e personne pendant l'emote, emote d'un autre rat en musique / muette hors de vue, fin x1"
	scene.queue_free()
	await get_tree().process_frame


var _pair_summary := ""
const PairImpair := preload("res://scripts/minigame_pair_impair.gd")


func _check_pair_impair() -> void:
	var where := "pair ou impair"
	NetworkManager.players = {1: {"name": "Moi", "room": 1}, 2: {"name": "Autre", "room": 2}}
	var scene := await _load("res://scenes/minigame_pair_impair.tscn")
	var house: Node3D = scene.house
	var player: CharacterBody3D = scene.get_node("Player")
	var finishes: Array = []
	_watch_finish(scene, finishes)
	_check(player._game_ui == null, "%s : pas d'overlay de partie attendu" % where)
	_check(House.zone_at(player.global_position) == 1, "%s : pas apparu dans la chambre 1" % where)
	for n in [1, 2]:
		var rule: String = scene.bubbles[n]._label.text
		_check(rule.contains("PAIR OU IMPAIR") and rule.contains("+2") and rule.contains("-2") and rule.contains("fermée"),
			"%s : la bulle de la chambre %d n'affiche pas la regle ('%s')" % [where, n, rule])
	_check(scene.bubbles[1].is_visible_in_tree() and not scene.bubbles[2].is_visible_in_tree(),
		"%s : seule la bulle de ma chambre devrait etre dessinee" % where)
	_check(scene._door_label.text.contains("fermée"), "%s : HUD '%s' au depart" % [where, scene._door_label.text])
	await _check_phone(player, scene, where)

	# E opens my door.
	var door: Node3D = house.door_nodes[1]
	var room := House.room_transform(1)
	var leaf: Vector3 = door.leaf_body.get_child(0).global_position
	await _aim(player, room * Vector3(2.0, 0, 1.0), leaf)
	var prompt: String = player._prompt_text_for(player._current_target())
	_check(prompt.contains("ouvrir"), "%s : invite '%s' pour ma porte" % [where, prompt])
	await _press_key(KEY_E)
	await get_tree().create_timer(1.0).timeout
	_check(door.is_open() and house.doors.is_room_open(1), "%s : E n'a pas ouvert ma porte" % where)
	_check(scene._door_label.text.contains("dehors"), "%s : HUD '%s' porte ouverte" % [where, scene._door_label.text])
	# Out into the hall, then back home: still out.
	var hall_spot := Vector3(-1.0, 0, House.door_world_z(1))
	var ok := await _walk(player, [room * Vector3(2.4, 0, 1.0), room * Vector3(3.9, 0, 1.0), hall_spot])
	_check(ok and House.zone_at(player.global_position) == 0, "%s : impossible de sortir dans le hall" % where)
	ok = await _walk(player, [room * Vector3(3.9, 0, 1.0), room * Vector3(2.0, 0, 1.0), room * Vector3(0, 0, 0.8)])
	_check(ok and House.zone_at(player.global_position) == 1, "%s : impossible de rentrer dans ma chambre" % where)
	_check(house.doors.is_room_open(1) and scene._door_label.text.contains("dehors"),
		"%s : rentre dans ma chambre, je ne suis plus compte dehors" % where)
	var live_points := PairImpair.compute_points(house.doors.open_rooms, scene._rooms)
	_check(live_points == {1: -2, 2: 0}, "%s : score en cours %s" % [where, live_points])

	# To 0:00 and the count, at 30x: the doors lock before the count.
	var locked_at_count := [false, false]  # [counting seen, doors locked then]
	scene.state_changed.connect(func():
		if scene.state["phase"] == PairImpair.PHASE_COUNTING and not locked_at_count[0]:
			locked_at_count[0] = true
			locked_at_count[1] = not house.doors.allowed)
	var saw_verdict := false
	Engine.time_scale = 30.0
	var deadline := Time.get_ticks_msec() + 8000
	while finishes.is_empty() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		var text: String = scene.bubbles[1]._label.text
		saw_verdict = saw_verdict or (text.contains("IMPAIR !") and text.contains("Moi") and text.contains("-2"))
	Engine.time_scale = 1.0
	for i in 10:
		await get_tree().process_frame
	_check(locked_at_count[0] and locked_at_count[1], "%s : portes pas verrouillees au moment du decompte %s" % [where, locked_at_count])
	_check(saw_verdict, "%s : la bulle n'a pas donne le verdict (IMPAIR, Moi -2)" % where)
	_check(finishes.size() == 1 and finishes[0] == {1: -2, 2: 0}, "%s : fin %s, attendu une fois {1: -2, 2: 0}" % [where, finishes])
	scene.queue_free()
	await get_tree().process_frame

	# Second game: the other player opened (as the server records it), I
	# didn't; after 0:00 neither my E nor a direct RPC opens my door.
	scene = await _load("res://scenes/minigame_pair_impair.tscn")
	house = scene.house
	player = scene.get_node("Player")
	finishes = []
	_watch_finish(scene, finishes)
	var refusals: Array = []
	house.doors.open_refused.connect(func(sender, r, reason): refusals.append([sender, r, reason]))
	house.doors.open_rooms.append(2)
	house.doors._broadcast()
	Engine.time_scale = 30.0
	deadline = Time.get_ticks_msec() + 5000
	while scene.state["phase"] != PairImpair.PHASE_COUNTING and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	Engine.time_scale = 1.0
	_check(scene.state["phase"] == PairImpair.PHASE_COUNTING, "%s : 0:00 jamais atteint" % where)
	door = house.door_nodes[1]
	leaf = door.leaf_body.get_child(0).global_position
	await _aim(player, room * Vector3(2.0, 0, 1.0), leaf)
	prompt = player._prompt_text_for(player._current_target())
	_check(prompt.contains("fermée"), "%s : apres 0:00, invite '%s'" % [where, prompt])
	await _press_key(KEY_E)
	house.doors._rpc_request_open(1)  # straight to the server
	await get_tree().create_timer(0.3).timeout
	_check(not house.doors.is_room_open(1), "%s : ma porte s'est ouverte apres 0:00" % where)
	_check(refusals.size() == 1 and refusals[0][2] == "portes non autorisees", "%s : refus serveur %s" % [where, refusals])
	Engine.time_scale = 30.0
	deadline = Time.get_ticks_msec() + 5000
	while finishes.is_empty() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	Engine.time_scale = 1.0
	for i in 10:
		await get_tree().process_frame
	_check(finishes.size() == 1 and finishes[0] == {1: 0, 2: -2}, "%s : 2e partie, fin %s, attendu une fois {1: 0, 2: -2}" % [where, finishes])
	_pair_summary = "regle dans la bulle, E ouvre, sortie + retour = toujours dehors, portes verrouillees avant le decompte, verdict, E + RPC refuses apres 0:00, 2 fins x1"
	scene.queue_free()
	await get_tree().process_frame


var _radio_summary := ""
const Radio := preload("res://scripts/minigame_radio.gd")


## The normal phone: "Chambre N — Name — libre" for the other player.
func _check_phone_labels(player: Node, where: String) -> void:
	player._call_ui.open()
	await get_tree().process_frame
	var text := _texts(player._call_ui._content)
	_check(text.contains("Chambre 2 — Autre"), "%s : le telephone n'affiche pas 'Chambre 2 — Autre' (%s)" % [where, text])
	player._call_ui.close()


func _check_radio() -> void:
	var where := "radio"
	NetworkManager.players = {1: {"name": "Moi", "room": 1}, 2: {"name": "Autre", "room": 2}}
	# Offline there is no session: fake the server's roster (me + the other
	# player, unreachable), with a call in progress between us.
	CallManager._server_state = {1: {"state": CallManager.State.IN_CALL, "with": 2}, 2: {"state": CallManager.State.IN_CALL, "with": 1}}
	CallManager.local_state = CallManager.State.IN_CALL
	CallManager.local_with = 2
	var scene := await _load("res://scenes/minigame_radio.tscn")
	var player: CharacterBody3D = scene.get_node("Player")
	var finishes: Array = []
	_watch_finish(scene, finishes)
	_check(player._game_ui == null, "%s : pas d'overlay de partie attendu" % where)

	# The call from the lobby is cut; secret room != lobby room; disguise.
	_check(CallManager.local_state == CallManager.State.IDLE and CallManager._server_state[1]["state"] == CallManager.State.IDLE,
		"%s : l'appel en cours n'a pas ete coupe (%s)" % [where, CallManager.State.keys()[CallManager.local_state]])
	_check(scene.my_room == 2, "%s : chambre secrete %d (a 2 joueurs, ce doit etre l'autre chambre)" % [where, scene.my_room])
	_check(is_equal_approx(VoiceChannel.get_disguise(), Radio.disguise_for(2)), "%s : voix pas deguisee (x%.2f)" % [where, VoiceChannel.get_disguise()])
	_check(CallManager.anonymous and CallManager.anon_self_id == CallManager.anon_id(2), "%s : telephone pas anonyme (%s, %d)" % [where, CallManager.anonymous, CallManager.anon_self_id])

	# The radio and its bubble.
	var bubble_text: String = scene.bubble._label.text
	_check(bubble_text.contains("QUI EST QUI") and bubble_text.contains("Chambre 1") and bubble_text.contains("Chambre 2   VOUS"),
		"%s : bulle '%s'" % [where, bubble_text])
	_check(not bubble_text.contains("Autre") and not bubble_text.contains("Moi"), "%s : un nom dans la bulle '%s'" % [where, bubble_text])
	# No secret in what's synced before 0:00.
	_check(scene.state["table"].is_empty() and scene.state["points"].is_empty(), "%s : la table secrete est dans l'etat synchronise" % where)

	# The anonymous phone: panel, strip, roster.
	await _check_phone(player, scene, where)
	player._call_ui.open()
	await get_tree().process_frame
	var panel := _texts(player._call_ui._content)
	_check(panel.contains("Chambre 1 — libre") and panel.contains("vous êtes la Chambre 2"), "%s : telephone anonyme '%s'" % [where, panel])
	_check(not panel.contains("Autre") and not panel.contains("Moi"), "%s : un nom dans le telephone anonyme '%s'" % [where, panel])
	var roster_ids: Array = CallManager.roster_states.keys()
	_check(not roster_ids.is_empty() and roster_ids.all(func(id): return CallManager.is_anon_id(id)), "%s : roster %s (que des ids anonymes attendus)" % [where, roster_ids])
	player._call_ui.close()
	CallManager.local_state = CallManager.State.CALLING
	CallManager.local_with = CallManager.anon_id(1)
	player._call_ui._redraw()
	var strip: String = player._call_ui._strip.text
	_check(strip.contains("Appel vers Chambre 1") and not strip.contains("Autre"), "%s : bandeau d'appel '%s'" % [where, strip])
	CallManager.local_with = 2  # a real id must never show a name now
	player._call_ui._redraw()
	_check(not player._call_ui._strip.text.contains("Autre"), "%s : un peer id affiche un nom '%s'" % [where, player._call_ui._strip.text])
	CallManager.local_state = CallManager.State.IDLE
	CallManager.local_with = -1
	player._call_ui._redraw()

	# E on the radio: the answers sheet.
	var radio := _target_point(scene, "interactable_radio")
	await _aim(player, Vector3(radio.x, 0, radio.z + 1.3), radio)
	var prompt: String = player._prompt_text_for(player._current_target())
	_check(prompt.contains("réponses"), "%s : invite de la radio '%s'" % [where, prompt])
	await _press_key(KEY_E)
	_check(scene.is_modal_open() and player._is_ui_open(), "%s : E n'a pas ouvert la feuille de reponses (ou elle ne bloque pas la camera)" % where)
	# A bad direct RPC: my own room, myself, an unknown room -> nothing kept.
	scene._rpc_submit_answers({2: 2, 1: 1, 7: 2})
	_check(scene._answers.get(1, {}).is_empty(), "%s : le serveur a garde des reponses invalides %s" % [where, scene._answers.get(1)])
	await get_tree().process_frame
	var row: Node = scene._answers_box.find_child("Room_1", true, false)
	_check(row != null and scene._answers_box.find_child("Room_2", true, false) == null, "%s : lignes de la feuille (ma chambre ne doit pas y etre)" % where)
	if row:
		var next: Button = row.get_child(3)
		next.pressed.emit()
		await get_tree().process_frame
	_check(scene._answers.get(1, {}) == {1: 2} and scene.my_answers == {1: 2}, "%s : '>' n'a pas enregistre Autre en chambre 1 (%s)" % [where, scene._answers.get(1)])
	row = scene._answers_box.find_child("Room_1", true, false)
	_check(row != null and row.get_node("Guess").text == "Autre", "%s : la feuille n'affiche pas la reponse" % where)
	await _press_key(KEY_ESCAPE)
	_check(not scene.is_modal_open() and not player._is_ui_open(), "%s : Echap n'a pas ferme la feuille" % where)

	# To 0:00 at 30x: then answers refused, the reveal, the verdict.
	Engine.time_scale = 30.0
	var deadline := Time.get_ticks_msec() + 8000
	while not scene.is_revealing() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	Engine.time_scale = 1.0
	_check(scene.is_revealing(), "%s : 0:00 jamais atteint" % where)
	scene._rpc_submit_answers({})
	_check(scene._answers.get(1) == {1: 2}, "%s : reponse acceptee apres 0:00" % where)
	_check(scene.state["table"].size() == 2, "%s : table pas revelee a 0:00" % where)
	var saw_verdict := false
	Engine.time_scale = 30.0
	deadline = Time.get_ticks_msec() + 8000
	while finishes.is_empty() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		var text: String = scene.bubble._label.text
		saw_verdict = saw_verdict or (text.contains("GAGNANT : Moi") and text.contains("Chambre 1   Autre"))
	Engine.time_scale = 1.0
	for i in 10:
		await get_tree().process_frame
	_check(saw_verdict, "%s : la bulle n'a pas revele (Chambre 1 Autre, GAGNANT : Moi)" % where)
	_check(finishes.size() == 1 and finishes[0] == {1: Radio.WIN_POINTS, 2: 0}, "%s : fin %s, attendu une fois {1: %d, 2: 0}" % [where, finishes, Radio.WIN_POINTS])
	_check(not CallManager.anonymous, "%s : le telephone est reste anonyme apres la fin" % where)
	scene.queue_free()
	await get_tree().process_frame
	_check(is_equal_approx(VoiceChannel.get_disguise(), 1.0), "%s : voix encore deguisee apres la scene" % where)
	CallManager._server_state = {}
	CallManager.roster_states = {}
	_radio_summary = "appel coupe, chambre secrete + voix deguisee, bulle, telephone anonyme (panneau, bandeau, roster), feuille de reponses (RPC invalide nettoye), rien de secret avant 0:00, refus apres, revelation, fin x1 (+%d)" % Radio.WIN_POINTS


var _roulette_summary := ""
const Roulette := preload("res://scripts/minigame_roulette.gd")


func _check_roulette() -> void:
	var where := "roulette"
	NetworkManager.players = {1: {"name": "Moi", "room": 1}, 2: {"name": "Autre", "room": 2}}
	CallManager._server_state = {1: {"state": CallManager.State.IN_CALL, "with": 2}, 2: {"state": CallManager.State.IN_CALL, "with": 1}}
	CallManager.local_state = CallManager.State.IN_CALL
	CallManager.local_with = 2
	var scene := await _load("res://scenes/minigame_roulette.tscn")
	var house: Node3D = scene.house
	var player: CharacterBody3D = scene.get_node("Player")
	var finishes: Array = []
	_watch_finish(scene, finishes)
	var refusals: Array = []
	scene.shot_refused.connect(func(reason): refusals.append(reason))
	_check(CallManager.local_state == CallManager.State.IDLE, "%s : l'appel en cours n'a pas ete coupe" % where)
	_check(House.zone_at(player.global_position) == House.HALL_ZONE and VoiceChannel.is_hall_active(),
		"%s : pas apparu dans le hall (zone %d, voix du hall %s)" % [where, House.zone_at(player.global_position), VoiceChannel.is_hall_active()])
	# My door: locked.
	var door: Node3D = house.door_nodes[1]
	var leaf: Vector3 = door.leaf_body.get_child(0).global_position
	await _aim(player, Vector3(-1.2, 0, House.door_world_z(1)), leaf)
	var prompt: String = player._prompt_text_for(player._current_target())
	_check(prompt.contains("fermée"), "%s : invite de ma porte '%s'" % [where, prompt])
	await _press_key(KEY_E)
	_check(not door.is_open(), "%s : ma porte s'est ouverte" % where)

	# I hold the gun, the bullet is in the 2nd chamber.
	scene._g = {"holder": 1, "shots": 0, "bullet": 1, "alive": [1, 2], "dead": []}
	scene._turn_left = Roulette.TURN_SECONDS
	scene._broadcast_state()
	await get_tree().process_frame
	_check(scene._prob_label.text == "17 %" and scene._status_label.text.begins_with("VOUS avez le pistolet"),
		"%s : HUD '%s' / '%s'" % [where, scene._prob_label.text, scene._status_label.text])
	_check(scene._fp_gun.visible, "%s : pas de pistolet en main" % where)
	# The other one's rat, in front of me in the hall.
	var rat: Node3D = house.avatars.avatars[2]
	for i in 12:
		rat.push_snapshot({"seq": 5000 + i, "time": Time.get_ticks_msec(), "pos": Vector3(0, 0, -0.4), "yaw": 0.0, "pitch": 0.0, "speed": 0.0})
		await get_tree().create_timer(0.03).timeout
	await _aim(player, Vector3(0, 0, 4.0), Vector3(0, 1.1, -0.4))  # 4.4 m: farther than the usual reach (2.5 m)
	await get_tree().process_frame
	prompt = scene._hint_label.text
	_check(prompt.contains("tirer sur Autre") and prompt.contains("17 %"), "%s : invite sur le rat '%s'" % [where, prompt])
	await _press_key(KEY_E)
	_check(scene.state["holder"] == 2 and scene.state["shots"] == 1 and not scene.state["last"]["real"],
		"%s : apres un blanc sur l'autre, etat %s" % [where, scene.state])
	_check(scene._prob_label.text == "20 %", "%s : chance apres un blanc '%s'" % [where, scene._prob_label.text])
	_check(rat.holding_gun and not scene._fp_gun.visible, "%s : le pistolet n'est pas passe dans la main de l'autre" % where)
	# Not mine any more: R and a direct RPC refused (after the show).
	await get_tree().create_timer(Roulette.BLANK_SECONDS + 0.2).timeout
	_check(scene.state["show_left"] == 0.0, "%s : le tour suivant n'a pas commence" % where)
	await _press_key(KEY_R)
	scene._rpc_shoot(1)
	_check(scene.state["holder"] == 2 and scene.state["shots"] == 1 and refusals == ["pas votre pistolet"],
		"%s : tir du non-porteur : etat %s, refus %s" % [where, scene.state["shots"], refusals])
	# The living can't phone.
	var failed: Array = []
	var on_fail := func(reason): failed.append(reason)
	CallManager.call_failed.connect(on_fail)
	CallManager._server_state = {1: {"state": CallManager.State.IDLE, "with": -1}, 2: {"state": CallManager.State.IDLE, "with": -1}}
	CallManager.request_call(2)
	await get_tree().process_frame
	_check(failed.size() == 1 and failed[0].contains("morts") and CallManager._server_state[2]["state"] == CallManager.State.IDLE,
		"%s : appel d'un vivant accepte (%s)" % [where, failed])
	_check(scene._call_filter(1, 2) != "", "%s : filtre d'appel vivants" % where)
	# Their 10 s run out: the shot goes off on them, and it's the real one.
	Engine.time_scale = 30.0
	var deadline := Time.get_ticks_msec() + 4000
	while scene.state["dead"].is_empty() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	_check(scene.state["dead"] == [2] and scene.state["last"]["shooter"] == 2 and scene.state["last"]["target"] == 2,
		"%s : pas de tir automatique au bout de 10 s (%s)" % [where, scene.state["last"]])
	await get_tree().process_frame
	_check(rat.dead, "%s : le rat de l'autre n'est pas tombe" % where)
	_check(scene._call_filter(1, 2) != "", "%s : un vivant peut appeler un mort" % where)
	deadline = Time.get_ticks_msec() + 8000
	while finishes.is_empty() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	Engine.time_scale = 1.0
	for i in 10:
		await get_tree().process_frame
	_check(finishes.size() == 1 and finishes[0] == {1: Roulette.WIN_POINTS, 2: 0}, "%s : fin %s, attendu une fois {1: %d, 2: 0}" % [where, finishes, Roulette.WIN_POINTS])
	CallManager.call_failed.disconnect(on_fail)
	scene.queue_free()
	await get_tree().process_frame
	_check(CallManager.call_filter.is_null() or not CallManager.call_filter.is_valid(), "%s : filtre d'appel reste apres la scene" % where)

	# Second game: I shoot myself, the real one.
	scene = await _load("res://scenes/minigame_roulette.tscn")
	player = scene.get_node("Player")
	finishes = []
	_watch_finish(scene, finishes)
	scene._g = {"holder": 1, "shots": 0, "bullet": 0, "alive": [1, 2], "dead": []}
	scene._turn_left = Roulette.TURN_SECONDS
	scene._broadcast_state()
	await get_tree().process_frame
	await _press_key(KEY_R)
	_check(scene.state["dead"] == [1] and scene.state["last"]["real"], "%s : R sur moi : %s" % [where, scene.state["last"]])
	await get_tree().create_timer(Roulette.TELEPORT_DELAY + 0.3).timeout
	_check(House.zone_at(player.global_position) == 1 and not VoiceChannel.is_hall_active(),
		"%s : mort, pas renvoye dans ma chambre (zone %d, voix du hall %s)" % [where, House.zone_at(player.global_position), VoiceChannel.is_hall_active()])
	scene._g["dead"] = [1, 2]  # (as if the other one had died too)
	_check(scene._call_filter(1, 2) == "", "%s : deux morts ne peuvent pas s'appeler" % where)
	scene._g["dead"] = [1]
	Engine.time_scale = 30.0
	deadline = Time.get_ticks_msec() + 8000
	while finishes.is_empty() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	Engine.time_scale = 1.0
	for i in 10:
		await get_tree().process_frame
	_check(finishes.size() == 1 and finishes[0] == {1: 0, 2: Roulette.WIN_POINTS}, "%s : 2e partie, fin %s" % [where, finishes])
	scene.queue_free()
	await get_tree().process_frame
	CallManager._server_state = {}
	CallManager.roster_states = {}
	_roulette_summary = "appel coupe, depart dans le hall (voix du hall), porte fermee, 17 %% -> E sur le rat = blanc, pistolet passe (20 %%), tir du non-porteur refuse, vivant ne peut pas appeler, 10 s ecoulees = tir sur lui (reel), rat tombe, fin x1 (+%d) ; R sur moi = mort, renvoye dans ma chambre, fin x1" % Roulette.WIN_POINTS


var _clown_summary := ""
const Clown := preload("res://scripts/minigame_clown.gd")


func _check_clown() -> void:
	var where := "clown"
	NetworkManager.players = {1: {"name": "Moi", "room": 1}, 2: {"name": "Autre", "room": 2}}
	CallManager._server_state = {1: {"state": CallManager.State.IN_CALL, "with": 2}, 2: {"state": CallManager.State.IN_CALL, "with": 1}}
	CallManager.local_state = CallManager.State.IN_CALL
	CallManager.local_with = 2
	var scene := await _load("res://scenes/minigame_clown.tscn")
	var house: Node3D = scene.house
	var player: CharacterBody3D = scene.get_node("Player")
	var finishes: Array = []
	_watch_finish(scene, finishes)
	_check(CallManager.local_state == CallManager.State.IN_CALL, "%s : l'appel en cours a ete coupe" % where)
	_check(House.zone_at(player.global_position) == 1, "%s : pas apparu dans ma chambre" % where)
	# My door: locked.
	var door: Node3D = house.door_nodes[1]
	var room := House.room_transform(1)
	await _aim(player, room * Vector3(2.0, 0, 1.0), door.leaf_body.get_child(0).global_position)
	_check(player._prompt_text_for(player._current_target()).contains("fermée"), "%s : ma porte n'est pas verrouillee" % where)
	# My costume, mine only.
	_check(scene.my_look.size() == 6 and scene.my_look == scene._draw["looks"][1], "%s : ma tenue %s" % [where, scene.my_look])
	_check(scene.state["odd"] == -1 and scene.state["base_look"].is_empty() and scene.state["odd_look"].is_empty(),
		"%s : du secret dans l'etat synchronise avant 0:00" % where)
	_check(scene.self_rat.outfit.costume == scene.my_look, "%s : mon rat ne porte pas ma tenue" % where)
	var camera: Camera3D = player.get_node("Head/Camera3D")
	_check(camera.cull_mask & Clown.SELF_LAYER == 0 and scene.mirror.camera.cull_mask & Clown.SELF_LAYER != 0,
		"%s : mon rat devrait n'etre vu que dans le miroir" % where)
	var any_mesh: VisualInstance3D = scene.self_rat.find_children("*", "MeshInstance3D", true, false)[0]
	_check(any_mesh.layers == Clown.SELF_LAYER, "%s : mon rat est sur le calque %d" % [where, any_mesh.layers])
	# The mirror follows my eye: facing it from 1.2 m, its camera is behind the wall, as far.
	await _aim(player, room * Vector3(0.0, 0, 1.25), room * Vector3(0, 1.4, 2.45))
	await get_tree().process_frame
	var mirror_plane: Vector3 = scene.mirror.global_position
	var behind: float = (scene.mirror.camera.global_position - mirror_plane).dot(scene.mirror.global_transform.basis.z)
	var front: float = (camera.global_position - mirror_plane).dot(scene.mirror.global_transform.basis.z)
	_check(scene.mirror.updates > 0 and absf(behind + front) < 0.02 and front > 0.5,
		"%s : camera du miroir mal placee (oeil %.2f, reflet %.2f)" % [where, front, behind])

	# E on the radio, pick the other one.
	var radio := _target_point(scene, "interactable_radio")
	await _aim(player, room * Vector3(0, 0, 0.9), radio)
	var prompt: String = player._prompt_text_for(player._current_target())
	_check(prompt.contains("clown"), "%s : invite de la radio '%s'" % [where, prompt])
	await _press_key(KEY_E)
	_check(scene.is_modal_open() and player._is_ui_open(), "%s : E n'a pas ouvert la feuille (ou elle ne bloque pas la camera)" % where)
	await get_tree().process_frame
	var pick: Button = scene._sheet_box.find_child("Pick_2", true, false)
	_check(pick != null, "%s : pas de bouton pour l'autre joueur" % where)
	if pick:
		pick.pressed.emit()
		await get_tree().process_frame
	_check(scene._answers.get(1) == 2 and scene.my_answer == 2, "%s : reponse non gardee (%s)" % [where, scene._answers])
	scene._rpc_answer(77)  # not a player: refused, the answer stays
	_check(scene._answers.get(1) == 2, "%s : reponse invalide acceptee" % where)
	await _press_key(KEY_ESCAPE)
	_check(not scene.is_modal_open(), "%s : Echap n'a pas ferme la feuille" % where)

	# The other one is the odd clown; to 0:00 at 30x.
	scene._draw["odd"] = 2
	Engine.time_scale = 30.0
	var deadline := Time.get_ticks_msec() + 12000
	while not scene.is_revealing() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	_check(scene.is_revealing() and scene.state["odd"] == 2, "%s : pas de revelation (%s)" % [where, scene.state["odd"]])
	scene._rpc_answer(1)
	_check(scene._answers.get(1) == 2, "%s : reponse changee apres 0:00" % where)
	var saw := false
	deadline = Time.get_ticks_msec() + 8000
	while finishes.is_empty() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		saw = saw or scene.bubble._label.text.contains("AUTRE")
	Engine.time_scale = 1.0
	for i in 10:
		await get_tree().process_frame
	_check(saw, "%s : la bulle n'a pas nomme l'intrus" % where)
	_check(finishes.size() == 1 and finishes[0] == {1: Clown.WIN_POINTS, 2: 0}, "%s : fin %s, attendu une fois {1: %d, 2: 0}" % [where, finishes, Clown.WIN_POINTS])
	scene.queue_free()
	await get_tree().process_frame
	CallManager._server_state = {}
	CallManager.roster_states = {}
	CallManager.local_state = CallManager.State.IDLE
	CallManager.local_with = -1
	_clown_summary = "appel garde, dans ma chambre porte fermee, ma tenue seule (rien de secret), mon rat dans le miroir seulement, miroir qui suit l'oeil, radio -> feuille -> reponse gardee, invalide / apres 0:00 refusees, revelation, fin x1 (+%d)" % Clown.WIN_POINTS


var _pair_game_summary := ""
const PairGame := preload("res://scripts/minigame_pair.gd")


func _check_pair_game() -> void:
	var where := "paire"
	NetworkManager.players = {1: {"name": "Moi", "room": 1}, 2: {"name": "Autre", "room": 2}}
	var scene := await _load("res://scenes/minigame_pair.tscn")
	var house: Node3D = scene.house
	var player: CharacterBody3D = scene.get_node("Player")
	var finishes: Array = []
	_watch_finish(scene, finishes)
	_check(House.zone_at(player.global_position) == 1, "%s : pas apparu dans ma chambre" % where)
	var room := House.room_transform(1)
	await _aim(player, room * Vector3(2.0, 0, 1.0), house.door_nodes[1].leaf_body.get_child(0).global_position)
	_check(player._prompt_text_for(player._current_target()).contains("fermée"), "%s : ma porte n'est pas verrouillee" % where)
	var radio := _target_point(scene, "interactable_radio")
	await _aim(player, room * Vector3(0, 0, 0.9), radio)
	_check(player._prompt_text_for(player._current_target()).contains("paire"), "%s : invite de la radio" % where)
	await _press_key(KEY_E)
	_check(scene.is_modal_open() and player._is_ui_open(), "%s : E n'a pas ouvert la feuille" % where)
	await get_tree().process_frame
	_check(scene._sheet_box.find_child("Pick_1", true, false) == null, "%s : je peux me choisir moi-meme" % where)
	var pick: Button = scene._sheet_box.find_child("Pick_2", true, false)
	if pick:
		pick.pressed.emit()
		await get_tree().process_frame
	_check(scene._choices.get(1) == 2 and scene.my_choice == 2, "%s : choix non garde (%s)" % [where, scene._choices])
	scene._rpc_choose(1)
	scene._rpc_choose(77)
	_check(scene._choices.get(1) == 2, "%s : choix invalide accepte (%s)" % [where, scene._choices])
	_check(scene.state["choices"].is_empty() and scene.state["points"].is_empty(), "%s : des choix synchronises avant 0:00" % where)
	await _press_key(KEY_ESCAPE)
	_check(not scene.is_modal_open(), "%s : Echap n'a pas ferme la feuille" % where)
	# The other one picks me (as the server records it); to 0:00 at 30x.
	scene._choices[2] = 1
	Engine.time_scale = 30.0
	var deadline := Time.get_ticks_msec() + 10000
	while not scene.is_revealing() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	var saw := false
	deadline = Time.get_ticks_msec() + 8000
	while finishes.is_empty() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		saw = saw or scene.bubble._label.text.contains("PAIRE : Moi + Autre")
	Engine.time_scale = 1.0
	for i in 10:
		await get_tree().process_frame
	_check(saw, "%s : la bulle n'a pas annonce la paire" % where)
	_check(finishes.size() == 1 and finishes[0] == {1: PairGame.POINTS, 2: PairGame.POINTS}, "%s : fin %s" % [where, finishes])
	scene.queue_free()
	await get_tree().process_frame
	_pair_game_summary = "dans ma chambre porte fermee, radio -> feuille sans moi -> choix garde, soi-meme / inconnu refuses, rien de synchronise avant 0:00, paire reciproque, fin x1 (+%d / +%d)" % [PairGame.POINTS, PairGame.POINTS]


var _middle_summary := ""
const Middle := preload("res://scripts/minigame_middle.gd")


func _check_middle() -> void:
	var where := "milieu"
	NetworkManager.players = {1: {"name": "Moi", "room": 1}, 2: {"name": "Autre", "room": 2}, 3: {"name": "Tiers", "room": 3}}
	var scene := await _load("res://scenes/minigame_middle.tscn")
	var house: Node3D = scene.house
	var player: CharacterBody3D = scene.get_node("Player")
	var finishes: Array = []
	_watch_finish(scene, finishes)
	_check(House.zone_at(player.global_position) == 1, "%s : pas apparu dans ma chambre" % where)
	var room := House.room_transform(1)
	await _aim(player, room * Vector3(2.0, 0, 1.0), house.door_nodes[1].leaf_body.get_child(0).global_position)
	_check(player._prompt_text_for(player._current_target()).contains("fermée"), "%s : ma porte n'est pas verrouillee" % where)
	var radio := _target_point(scene, "interactable_radio")
	await _aim(player, room * Vector3(0, 0, 0.9), radio)
	_check(player._prompt_text_for(player._current_target()).contains("nombre"), "%s : invite de la radio" % where)
	await _press_key(KEY_E)
	_check(scene.is_modal_open() and player._is_ui_open(), "%s : E n'a pas ouvert la feuille" % where)
	# Not a number: refused, the sheet stays open.
	scene._field.text = "abc"
	scene._field.text_submitted.emit(scene._field.text)
	await get_tree().process_frame
	_check(scene.is_modal_open() and not scene._numbers.has(1) and scene._sheet_error.text != "", "%s : 'abc' accepte" % where)
	# Letters can't even be typed: the field drops them as they come.
	scene._field.text_changed.emit("4a2")
	_check(scene._field.text == "42", "%s : le champ garde des lettres ('%s')" % [where, scene._field.text])
	scene._field.text = "3,5"
	scene._field.text_submitted.emit(scene._field.text)
	await get_tree().process_frame
	_check(not scene.is_modal_open() and is_equal_approx(scene._numbers.get(1, -1.0), 3.5) and scene.has_number and is_equal_approx(scene.my_number, 3.5),
		"%s : '3,5' non garde (%s)" % [where, scene._numbers])
	_check(scene._number_label.text.ends_with("3,5"), "%s : HUD '%s'" % [where, scene._number_label.text])
	_check(scene.state["numbers"].is_empty(), "%s : des nombres synchronises avant 0:00" % where)
	# The others (as the server records them): 70 and 20 -> average 31,17 -> 20 wins.
	scene._numbers[2] = 70.0
	scene._numbers[3] = 20.0
	Engine.time_scale = 30.0
	var deadline := Time.get_ticks_msec() + 10000
	while not scene.is_revealing() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	scene._rpc_submit(31.0)  # after 0:00: refused (it would have won)
	_check(is_equal_approx(scene._numbers[1], 3.5), "%s : nombre change apres 0:00" % where)
	var saw := false
	deadline = Time.get_ticks_msec() + 8000
	while finishes.is_empty() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		saw = saw or scene.bubble._label.text.contains("MOYENNE")
	Engine.time_scale = 1.0
	for i in 10:
		await get_tree().process_frame
	_check(saw, "%s : la bulle n'a pas donne la moyenne" % where)
	_check(finishes.size() == 1 and finishes[0] == {1: 0, 2: 0, 3: Middle.POINTS}, "%s : fin %s" % [where, finishes])
	scene.queue_free()
	await get_tree().process_frame
	_middle_summary = "dans ma chambre porte fermee, radio -> champ, lettres bloquees, 'abc' refuse, '3,5' garde, rien de synchronise avant 0:00, changement apres 0:00 refuse, moyenne dans la bulle, fin x1 (le plus proche +%d)" % Middle.POINTS


var _vote_summary := ""
const Vote := preload("res://scripts/minigame_vote.gd")


func _check_vote(malicious: bool) -> void:
	var where := "vote malveillant" if malicious else "vote bienveillant"
	NetworkManager.players = {1: {"name": "Moi", "room": 1}, 2: {"name": "Autre", "room": 2}, 3: {"name": "Tiers", "room": 3}}
	var scene := await _load("res://scenes/minigame_vote_bad.tscn" if malicious else "res://scenes/minigame_vote_good.tscn")
	var house: Node3D = scene.house
	var player: CharacterBody3D = scene.get_node("Player")
	var finishes: Array = []
	_watch_finish(scene, finishes)
	_check(scene.malicious == malicious, "%s : mauvaise variante" % where)
	_check(House.zone_at(player.global_position) == House.HALL_ZONE, "%s : pas apparu dans le hall" % where)
	_check(not house.doors.allowed, "%s : portes autorisees" % where)
	var rats: Dictionary = house.avatars.avatars
	var spots := {2: Vector3(-0.8, 0, -0.4), 3: Vector3(0.8, 0, -0.4)}
	for k in 12:
		for id in spots:
			rats[id].push_snapshot({"seq": 6000 + k, "time": Time.get_ticks_msec(), "pos": spots[id], "yaw": 0.0, "pitch": 0.0, "speed": 0.0})
		await get_tree().create_timer(0.03).timeout
	if not malicious:
		await _aim(player, Vector3(0, 0, 4.0), spots[2] + Vector3(0, 1.0, 0))
		await get_tree().process_frame
		_check(scene._hint_label.text.contains("voter pour Autre"), "%s : invite '%s'" % [where, scene._hint_label.text])
		await _press_key(KEY_E)
		_check(scene._votes.get(1) == 2 and scene.my_vote == 2, "%s : vote non garde (%s)" % [where, scene._votes])
		await get_tree().process_frame
		_check(rats[2].tag_text() == "1 vote" and rats[3].tag_text() == "0 vote", "%s : compteurs '%s' / '%s'" % [where, rats[2].tag_text(), rats[3].tag_text()])
		await _aim(player, Vector3(0, 0, 4.0), spots[3] + Vector3(0, 1.0, 0))
		await _press_key(KEY_E)
		await get_tree().process_frame
		_check(scene._votes.get(1) == 3 and rats[3].tag_text() == "1 vote" and rats[2].tag_text() == "0 vote", "%s : vote non deplace (%s)" % [where, scene._votes])
		scene._rpc_vote(1)  # myself: refused
		_check(scene._votes.get(1) == 3, "%s : vote pour soi accepte" % where)
		scene._votes[2] = 3  # the others, as the server records them
		scene._votes[3] = 1
	else:
		scene._votes = {2: 1, 3: 1}
	Engine.time_scale = 30.0
	var deadline := Time.get_ticks_msec() + 8000
	while not scene.is_over() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	scene._rpc_vote(2)  # after 0:00: refused
	_check(not scene._votes.has(1) if malicious else scene._votes.get(1) == 3, "%s : vote accepte apres 0:00" % where)
	deadline = Time.get_ticks_msec() + 8000
	while finishes.is_empty() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	Engine.time_scale = 1.0
	for i in 10:
		await get_tree().process_frame
	var want := {1: -Vote.POINTS, 2: 0, 3: 0} if malicious else {1: 0, 2: 0, 3: Vote.POINTS}
	_check(finishes.size() == 1 and finishes[0] == want, "%s : fin %s, attendu une fois %s" % [where, finishes, want])
	scene.queue_free()
	await get_tree().process_frame
	_vote_summary = "dans le hall portes fermees, viser + E = vote, compteur sous le nom, vote deplace, pour soi / apres 0:00 refuses, bienveillant +%d, malveillant -%d (moi), fins x1" % [Vote.POINTS, Vote.POINTS]


## Every Label's text under `root`, one per line.
func _texts(root: Node) -> String:
	var out: Array[String] = []
	for label in root.find_children("*", "Label", true, false):
		if not label.is_queued_for_deletion():
			out.append(label.text)
	return "\n".join(out)


## Walks the player through `points` with move_and_slide (headless: the
## controller doesn't move without a captured mouse). False when stuck.
func _walk(player: CharacterBody3D, points: Array, timeout_ms := 4000) -> bool:
	for p in points:
		var deadline := Time.get_ticks_msec() + timeout_ms
		while Time.get_ticks_msec() < deadline:
			await get_tree().physics_frame
			var to: Vector3 = p - player.global_position
			to.y = 0.0
			if to.length() < 0.08:
				break
			var dir := to.normalized()
			player.rotation.y = atan2(-dir.x, -dir.z)
			player.velocity = Vector3(dir.x, 0, dir.z) * minf(3.0, to.length() * 30.0)
			player.move_and_slide()
		var left: Vector3 = p - player.global_position
		left.y = 0.0
		if left.length() > 0.15:
			return false
	return true


func _press_ctrl(pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_CTRL
	event.pressed = pressed
	Input.parse_input_event(event)
	for i in 2:
		await get_tree().process_frame


func _load(path: String) -> Node:
	var scene: Node = load(path).instantiate()
	add_child(scene)
	for i in 3:
		await get_tree().physics_frame
	return scene


## Phone checks shared by every scene: stand 1 m in front of the phone
## (wherever the scene put it), aim, prompt, E opens, Escape closes.
func _check_phone(player: Node, scene: Node, where: String) -> void:
	var phone := _target_point(scene, "interactable_phone")
	await _aim(player, Vector3(phone.x, 0, phone.z + 1.0), phone)
	var prompt: String = player._prompt_text_for(player._current_target())
	_check(prompt.contains("téléphone"), "%s : invite attendue pour le telephone, obtenu '%s'" % [where, prompt])
	await _press_key(KEY_E)
	_check(player._call_ui.is_open(), "%s : E sur le telephone n'a pas ouvert le telephone" % where)
	_check(player._is_ui_open(), "%s : le telephone ouvert devrait bloquer la camera" % where)
	await _press_key(KEY_ESCAPE)
	_check(not player._call_ui.is_open(), "%s : Echap n'a pas ferme le telephone" % where)


## Center of the first collision shape of `scene`'s node in `group`: the
## scenes place their interactables, the test finds them (no hardcoded
## positions to keep in sync).
func _target_point(scene: Node, group: String) -> Vector3:
	for node in get_tree().get_nodes_in_group(group):
		if scene.is_ancestor_of(node):
			for child in node.get_children():
				if child is CollisionShape3D:
					return child.global_position
	_check(false, "aucun noeud du groupe '%s' dans %s" % [group, scene.scene_file_path])
	return Vector3.ZERO


## Stands the player at `stand_at` (feet) and pitches the head to look at
## `target`, the same yaw-on-body / pitch-on-head split as mouse-look.
func _aim(player: Node, stand_at: Vector3, target: Vector3) -> void:
	player.global_position = stand_at
	player.velocity = Vector3.ZERO
	var eye: Vector3 = stand_at + Vector3(0, 1.6, 0)
	var to_target := target - eye
	player.rotation = Vector3(0, atan2(-to_target.x, -to_target.z), 0)
	player.head.rotation.x = atan2(to_target.y, Vector2(to_target.x, to_target.z).length())
	for i in 3:
		await get_tree().physics_frame


func _press_key(keycode: Key) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = keycode
		event.pressed = pressed
		Input.parse_input_event(event)
	for i in 2:
		await get_tree().process_frame


func _check(ok: bool, problem: String) -> void:
	if not ok:
		_problems.append(problem)


var _bomb_summary := ""
const BombGame := preload("res://scripts/minigame_bomb.gd")


## "La patate chaude" (minigame_bomb.gd): in my room, door shut; a call in
## progress holds; E opens MY door and, in this game, someone else's; the
## bomb: given hand to hand (aim + E, short reach: from afar nothing), no
## straight return, the non-holder refused; it goes off in the other's
## hands: burnt, finish_round once.
func _check_bomb() -> void:
	var where := "patate chaude"
	NetworkManager.players = {1: {"name": "Moi", "room": 1}, 2: {"name": "Autre", "room": 2}}
	CallManager._server_state = {1: {"state": CallManager.State.IN_CALL, "with": 2}, 2: {"state": CallManager.State.IN_CALL, "with": 1}}
	CallManager.local_state = CallManager.State.IN_CALL
	CallManager.local_with = 2
	var scene := await _load("res://scenes/minigame_bomb.tscn")
	var house: Node3D = scene.house
	var player: CharacterBody3D = scene.get_node("Player")
	var finishes: Array = []
	_watch_finish(scene, finishes)
	var refusals: Array = []
	scene.pass_refused.connect(func(reason): refusals.append(reason))
	_check(CallManager.local_state == CallManager.State.IN_CALL, "%s : l'appel en cours a ete coupe" % where)
	_check(House.zone_at(player.global_position) == 1 and not house.door_nodes[1].is_open(), "%s : pas dans ma chambre porte fermee" % where)
	# My door, then room 2's from the hall: both open with E.
	var room := House.room_transform(1)
	var door: Node3D = house.door_nodes[1]
	await _aim(player, room * Vector3(2.0, 0, 1.0), door.leaf_body.get_child(0).global_position)
	await _press_key(KEY_E)
	await get_tree().create_timer(1.1).timeout
	_check(door.is_open(), "%s : E n'ouvre pas ma porte" % where)
	var door2: Node3D = house.door_nodes[2]
	await _aim(player, Vector3(1.0, 0, House.door_world_z(2)), door2.leaf_body.get_child(0).global_position)
	var prompt: String = player._prompt_text_for(player._current_target())
	_check(prompt.contains("chambre 2"), "%s : invite sur la porte d'un autre '%s'" % [where, prompt])
	await _press_key(KEY_E)
	await get_tree().create_timer(1.1).timeout
	_check(door2.is_open() and house.doors.is_room_open(2), "%s : E n'ouvre pas la porte de la chambre 2" % where)

	# I hold the bomb; the other one's rat right in front of me in the hall.
	scene._g = {"holder": 1, "from": -1, "no_return_left": 0.0, "fuse": 100.0, "in": [1, 2], "burnt": [], "bombs": 0, "total": 1}
	scene._broadcast_state()
	var rat: Node3D = house.avatars.avatars[2]
	for i in 12:
		rat.push_snapshot({"seq": 7000 + i, "time": Time.get_ticks_msec(), "pos": Vector3(0, 0, -4.0), "yaw": 0.0, "pitch": 0.0, "speed": 0.0})
		await get_tree().create_timer(0.03).timeout
	await _aim(player, Vector3(0, 0, 0.0), Vector3(0, 1.1, -4.0))  # 4 m: too far to hand it over
	await get_tree().process_frame
	_check(scene._fp_bomb.visible and scene.aim_target() == -1, "%s : de loin la bombe se donne (ou pas en main)" % where)
	await _aim(player, Vector3(0, 0, -2.6), Vector3(0, 1.1, -4.0))
	await get_tree().process_frame
	_check(scene._hint_label.text.contains("donner la bombe à Autre"), "%s : invite '%s'" % [where, scene._hint_label.text])
	await _press_key(KEY_E)
	await get_tree().process_frame
	_check(scene.state["holder"] == 2 and rat.holding_bomb and not scene._fp_bomb.visible, "%s : la bombe n'est pas passee (%s)" % [where, scene.state])
	_check(scene._srv_pass(2, 1) == "pas de retour", "%s : retour immediat accepte" % where)
	scene._rpc_pass(2)
	await get_tree().process_frame
	_check(refusals.has("pas votre bombe") and scene.state["holder"] == 2, "%s : le non-porteur a donne (%s)" % [where, refusals])
	# The fuse runs out in their hands.
	scene._g["fuse"] = 0.2
	Engine.time_scale = 20.0
	var deadline := Time.get_ticks_msec() + 6000
	while finishes.is_empty() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	Engine.time_scale = 1.0
	for i in 5:
		await get_tree().process_frame
	# I stood 1.4 m from the holder: the blast burns me too.
	_check(scene.state["burnt"] == [2, 1] and rat.tag_text() == "BRÛLÉ", "%s : explosion + souffle (%s, etiquette '%s')" % [where, scene.state["burnt"], rat.tag_text()])
	_check(finishes.size() == 1 and finishes[0] == {1: BombGame.BOOM_POINTS, 2: BombGame.BOOM_POINTS},
		"%s : fin %s, attendu une fois {1: %d, 2: %d} (moi dans le souffle)" % [where, finishes, BombGame.BOOM_POINTS, BombGame.BOOM_POINTS])
	_check(CallManager.local_state == CallManager.State.IN_CALL, "%s : l'appel n'a pas tenu" % where)
	scene.queue_free()
	await get_tree().process_frame
	CallManager._server_state = {}
	CallManager.roster_states = {}
	CallManager.local_state = CallManager.State.IDLE
	CallManager.local_with = -1
	_bomb_summary = "appel garde, dans ma chambre porte fermee, E ouvre ma porte puis celle d'un autre, de loin rien, viser de pres + E = bombe donnee (dans sa main), pas de retour, non-porteur refuse, explosion = BRULE, moi a 1,4 m brule aussi (souffle), fin x1 (%d / %d)" % [BombGame.BOOM_POINTS, BombGame.BOOM_POINTS]


var _blackjack_summary := ""
const Blackjack := preload("res://scripts/minigame_blackjack.gd")


## "Le Black Jack du rat" (minigame_blackjack.gd): my room, door locked; E
## on the radio = my hand (modal); TIRER = a 3rd card; my exchange offer to
## the other (their acceptance, as the server records it) swaps the cards;
## their offer to me appears and "Donner" swaps; nothing secret synced
## before the end; RESTER locks; the reveal; finish_round once.
func _check_blackjack() -> void:
	var where := "black jack"
	NetworkManager.players = {1: {"name": "Moi", "room": 1}, 2: {"name": "Autre", "room": 2}}
	var scene := await _load("res://scenes/minigame_blackjack.tscn")
	var house: Node3D = scene.house
	var player: CharacterBody3D = scene.get_node("Player")
	var finishes: Array = []
	_watch_finish(scene, finishes)
	var room := House.room_transform(1)
	await _aim(player, room * Vector3(2.0, 0, 1.0), house.door_nodes[1].leaf_body.get_child(0).global_position)
	_check(player._prompt_text_for(player._current_target()).contains("fermée"), "%s : ma porte n'est pas verrouillee" % where)
	_check(scene.my_hand.size() == 2, "%s : %d cartes au depart" % [where, scene.my_hand.size()])
	# Known hands from here on (the server's).
	scene._g["hands"] = {1: [10, 2], 2: [9, 4]}
	scene._g["deck"] = [5]
	scene._send_private(1)
	var radio := _target_point(scene, "interactable_radio")
	await _aim(player, room * Vector3(0, 0, 0.9), radio)
	_check(player._prompt_text_for(player._current_target()).contains("main"), "%s : invite de la radio" % where)
	await _press_key(KEY_E)
	_check(scene.is_modal_open() and player._is_ui_open(), "%s : E n'a pas ouvert la main" % where)
	(scene._sheet_box.find_child("Hit", true, false) as Button).pressed.emit()
	await get_tree().process_frame
	_check(scene.my_hand == [10, 2, 5] and Blackjack.hand_total(scene.my_hand) == 17, "%s : TIRER (%s)" % [where, scene.my_hand])
	await get_tree().process_frame
	# My offer: my 2 for one of theirs.
	(scene._sheet_box.find_child("Card1", true, false) as Button).pressed.emit()
	await get_tree().process_frame
	(scene._sheet_box.find_child("OfferTo2", true, false) as Button).pressed.emit()
	await get_tree().process_frame
	_check(scene.offer_out.get("to", -1) == 2 and scene._g["offers"].has(2), "%s : proposition non enregistree (%s)" % [where, scene.offer_out])
	scene._g = Blackjack.answer(scene._g, 2, true, 1)  # they give their 4: me 10 + 4 + 5 = 19
	scene._broadcast_state()
	scene._send_private(1)
	await get_tree().process_frame
	_check(scene.my_hand == [10, 4, 5] and scene.offer_out.is_empty() and scene.my_status() == Blackjack.PLAYING, "%s : echange accepte (%s, %s)" % [where, scene.my_hand, scene.my_status()])
	# Their offer: their 2 for my 5 (me 10 + 4 + 2 = 16, them 9 + 5 = 14).
	scene._g = Blackjack.offer(scene._g, 2, 1, 1)
	scene._send_private(1)
	await get_tree().process_frame
	await get_tree().process_frame
	var give: Button = scene._sheet_box.find_child("Give2", true, false)
	_check(give != null and scene._hint_label.text.contains("propose"), "%s : la proposition de l'autre n'apparait pas" % where)
	if give:
		give.pressed.emit()
		await get_tree().process_frame
	_check(scene.my_hand == [10, 4, 2] and scene._g["hands"][2] == [9, 5], "%s : 'Donner' n'a pas echange (%s / %s)" % [where, scene.my_hand, scene._g["hands"][2]])
	_check(scene.state["hands"].is_empty(), "%s : des mains synchronisees avant la fin" % where)
	await get_tree().process_frame
	(scene._sheet_box.find_child("Stand", true, false) as Button).pressed.emit()
	await get_tree().process_frame
	_check(scene.my_status() == Blackjack.STOOD, "%s : RESTER (%s)" % [where, scene.my_status()])
	scene._rpc_hit()
	_check(scene._g["hands"][1].size() == 3, "%s : tirer apres RESTER accepte" % where)
	scene._g["status"][2] = Blackjack.STOOD  # everyone done: the reveal comes at once
	Engine.time_scale = 30.0
	var deadline := Time.get_ticks_msec() + 8000
	while finishes.is_empty() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	Engine.time_scale = 1.0
	for i in 10:
		await get_tree().process_frame
	_check(scene.bubble._label.text.contains("LES MAINS"), "%s : la bulle ne montre pas les mains" % where)
	_check(finishes.size() == 1 and finishes[0] == {1: Blackjack.POINTS, 2: 0}, "%s : fin %s (16 contre 14)" % [where, finishes])
	scene.queue_free()
	await get_tree().process_frame
	_blackjack_summary = "dans ma chambre porte fermee, radio -> main, TIRER, mon echange accepte, celui de l'autre -> Donner, rien de secret avant la fin, RESTER verrouille, fin x1 (+%d)" % Blackjack.POINTS


var _chairs_summary := ""
const ChairsGame := preload("res://scripts/minigame_chairs.gd")


## "Les chaises musicales" (minigame_chairs.gd), 2 players = 1 chair: in the
## hall, the music plays (sitting refused), it stops: too far refused, E
## from close = seated (frozen on the chair); the other stays up: out; the
## game's end, finish_round once.
func _check_chairs() -> void:
	var where := "chaises"
	NetworkManager.players = {1: {"name": "Moi", "room": 1}, 2: {"name": "Autre", "room": 2}}
	var scene := await _load("res://scenes/minigame_chairs.tscn")
	var player: CharacterBody3D = scene.get_node("Player")
	var finishes: Array = []
	_watch_finish(scene, finishes)
	var refusals: Array = []
	scene.sit_refused.connect(func(r): refusals.append(r))
	_check(House.zone_at(player.global_position) == House.HALL_ZONE, "%s : pas dans le hall" % where)
	_check(scene.state["chairs"] == 1 and scene._chairs_root.get_child_count() == 1, "%s : %d chaise(s) pour 2" % [where, scene.state["chairs"]])
	scene._phase_left = 0.0
	var deadline := Time.get_ticks_msec() + 3000
	while scene.state["phase"] != ChairsGame.PHASE_MUSIC and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	await get_tree().process_frame
	_check(scene._music.playing and scene.state["track"] == "saloon", "%s : pas de musique (%s)" % [where, scene.state["track"]])
	var chair: Vector3 = ChairsGame.chair_transform(0, 1).origin
	await _aim(player, chair + Vector3(1.2, 0, 0), chair + Vector3(0, 0.5, 0))
	_check(player._prompt_text_for(player._current_target()).contains("éliminé"), "%s : invite pendant la musique '%s'" % [where, player._prompt_text_for(player._current_target())])
	await _press_key(KEY_E)
	await get_tree().process_frame
	_check(refusals == ["trop tot"] and scene.state["out"] == [1] and scene.state["phase"] == ChairsGame.PHASE_END,
		"%s : une chaise pendant la musique n'elimine pas (%s, %s)" % [where, refusals, scene.state["out"]])
	scene.queue_free()
	await get_tree().process_frame
	# Again, properly: wait for the stop (nobody has to walk here).
	scene = await _load("res://scenes/minigame_chairs.tscn")
	player = scene.get_node("Player")
	finishes = []
	_watch_finish(scene, finishes)
	scene.still_limit = 1000.0
	scene._phase_left = 0.0
	deadline = Time.get_ticks_msec() + 3000
	while scene.state["phase"] != ChairsGame.PHASE_MUSIC and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	scene._music_left = 0.0
	deadline = Time.get_ticks_msec() + 3000
	while scene.state["phase"] != ChairsGame.PHASE_STOP and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	_check(not scene._music.playing, "%s : la musique continue apres l'arret" % where)
	await _aim(player, chair + Vector3(3.5, 0, 0), chair + Vector3(0, 0.5, 0))
	_check(scene._srv_sit(1, 0) == "trop loin", "%s : assis de 3,5 m" % where)
	await _aim(player, chair + Vector3(1.2, 0, 0), chair + Vector3(0, 0.5, 0))
	_check(player._prompt_text_for(player._current_target()).contains("asseoir"), "%s : invite a l'arret '%s'" % [where, player._prompt_text_for(player._current_target())])
	await _press_key(KEY_E)
	await get_tree().process_frame
	_check(scene.state["seats"] == {0: 1} and not player.is_physics_processing() and player.global_position.distance_to(chair) < 0.3,
		"%s : pas assis (%s, %s)" % [where, scene.state["seats"], player.global_position])
	Engine.time_scale = 20.0
	deadline = Time.get_ticks_msec() + 6000
	while finishes.is_empty() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	Engine.time_scale = 1.0
	for i in 5:
		await get_tree().process_frame
	_check(scene.state["out"] == [2] and house_rat_tag(scene, 2) == "ÉLIMINÉ", "%s : l'autre pas elimine (%s)" % [where, scene.state["out"]])
	_check(finishes.size() == 1 and finishes[0] == {1: ChairsGame.ROUND_POINTS + ChairsGame.WIN_BONUS, 2: 0}, "%s : fin %s" % [where, finishes])
	scene.queue_free()
	await get_tree().process_frame
	_chairs_summary = "dans le hall, 1 chaise pour 2, musique (une chaise = elimine), arret, de loin refuse, E de pres = assis fige sur la chaise, l'autre elimine, fin x1 (+%d)" % (ChairsGame.ROUND_POINTS + ChairsGame.WIN_BONUS)


func house_rat_tag(scene: Node, peer_id: int) -> String:
	var rat: Node3D = scene.house.avatars.avatars.get(peer_id)
	return rat.tag_text() if rat else ""



var _call_summary := ""


## Calls last CallManager.max_call_seconds (15 s in the game, none headless
## unless set): the server ends one past it, both sides back to IDLE.
func _check_call_length() -> void:
	var where := "appels"
	NetworkManager.players = {1: {"name": "Moi", "room": 1}, 2: {"name": "Autre", "room": 2}}
	var scene := await _load("res://scenes/room.tscn")
	_check(CallManager.MAX_CALL_SECONDS == 15.0, "%s : duree max %.0f s" % [where, CallManager.MAX_CALL_SECONDS])
	var saved := CallManager.max_call_seconds
	CallManager.max_call_seconds = 0.6
	CallManager._server_state = {1: {"state": CallManager.State.IN_CALL, "with": 2}, 2: {"state": CallManager.State.IN_CALL, "with": 1}}
	CallManager._call_elapsed = {1: 0.0}
	CallManager._set_local(CallManager.State.IN_CALL, 2)
	await get_tree().process_frame
	var left := CallManager.call_seconds_left()
	_check(left > 0.0 and left <= 0.6, "%s : compte a rebours %.2f" % [where, left])
	var strip: String = scene.get_node("Player")._call_ui._strip.text
	_check(strip.contains(" s "), "%s : pas de compte a rebours sur le bandeau '%s'" % [where, strip])
	await get_tree().create_timer(1.0).timeout
	_check(CallManager._server_state[1]["state"] == CallManager.State.IDLE and CallManager._server_state[2]["state"] == CallManager.State.IDLE
		and CallManager.local_state == CallManager.State.IDLE, "%s : l'appel n'a pas ete coupe au bout du temps (%s)" % [where, CallManager._server_state])
	CallManager.max_call_seconds = saved
	CallManager._server_state = {}
	CallManager.roster_states = {}
	scene.queue_free()
	await get_tree().process_frame
	_call_summary = "15 s max, compte a rebours sur le bandeau, coupe par le serveur au bout du temps"



var _mixer_summary := ""


## Tab held: the scores + a volume slider per other player (my own mix),
## interactive while held; the volume lands on that player's voice (hall
## and phone) and is kept by name.
func _check_voice_mixer() -> void:
	var where := "voix par joueur"
	var cfg_path := "user://interaction_test_volumes.cfg"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(cfg_path))
	VoiceChannel.peer_volumes_path = cfg_path
	VoiceChannel._peer_volumes = {}
	VoiceChannel._peer_volumes_loaded = false
	NetworkManager.players = {1: {"name": "Moi", "room": 1}, 2: {"name": "Mamie Ginette", "room": 2}}
	var scene := await _load("res://scenes/minigame_hall_free.tscn")
	var player: CharacterBody3D = scene.get_node("Player")
	var peek: CanvasLayer = player._peek
	Input.action_press("scoreboard")
	for i in 3:
		await get_tree().process_frame
	_check(peek.is_shown() and player._is_ui_open() and peek.sliders.has(2) and not peek.sliders.has(1),
		"%s : Tab ne montre pas la table de son (curseurs %s)" % [where, peek.sliders.keys()])
	var hall: Dictionary = VoiceChannel._hall_entry(2)
	if peek.sliders.has(2):
		peek.sliders[2].value = 0.5
		await get_tree().process_frame
	var expected := VoiceChannel.VOICE_BOOST_DB + linear_to_db(0.5)
	_check(is_equal_approx(VoiceChannel.get_peer_volume(2), 0.5) and not hall.is_empty()
		and absf(VoiceChannel.applied_db(2, true) - expected) < 0.1,
		"%s : 50 %% pas applique a sa voix du hall (%s dB)" % [where, VoiceChannel.applied_db(2, true)])
	if peek.sliders.has(2):
		peek.sliders[2].value = 0.0
		await get_tree().process_frame
	_check(VoiceChannel.applied_db(2, true) < -60.0, "%s : 0 %% ne coupe pas sa voix" % where)
	Input.action_release("scoreboard")
	for i in 3:
		await get_tree().process_frame
	_check(not peek.is_shown() and not player._is_ui_open(), "%s : relacher Tab ne ferme pas" % where)
	# Kept by name: a new session (other peer id), same name.
	VoiceChannel._peer_volumes = {}
	VoiceChannel._peer_volumes_loaded = false
	NetworkManager.players = {1: {"name": "Moi", "room": 1}, 7: {"name": "Mamie Ginette", "room": 2}}
	_check(VoiceChannel.get_peer_volume(7) == 0.0 and VoiceChannel.get_peer_volume(1) == 1.0, "%s : volume pas retrouve par le nom" % where)
	scene.queue_free()
	await get_tree().process_frame
	VoiceChannel.peer_volumes_path = "user://settings.cfg"
	VoiceChannel._peer_volumes = {}
	VoiceChannel._peer_volumes_loaded = false
	DirAccess.remove_absolute(ProjectSettings.globalize_path(cfg_path))
	_mixer_summary = "Tab = scores + un curseur par joueur (interactif tant que Tab est tenu), 50 % / muet appliques a sa voix, retrouve par son nom"


## Collects a mini-game's finish_round, and checks that what the player SAW
## (RoundJuice's "+3") is what the scoreboard gets.
func _watch_finish(game: Node, finishes: Array) -> void:
	game.round_finished.connect(func(totals):
		finishes.append(totals)
		var juice := game.get_node_or_null("RoundJuice")
		if juice == null or not juice.my_points.is_valid():
			return
		var mine := int(totals.get(multiplayer.get_unique_id(), 0)) * GameManager.round_multiplier()
		_check(juice.result != null and int(juice.result) == mine,
			"%s : points montres %s, points comptes %d" % [game.scene_file_path.get_file(), juice.result, mine]))
