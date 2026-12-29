extends Node
## Dev-only: the quality-of-life pass of 2026-11-16, offline:
##
##     godot --headless --path . res://scripts/dev/qol_test.tscn
##
##   1. Reconnection (GameManager): returning_peer() / migrate_peer() pure;
##      a player who left mid-match and registers again under a new peer id
##      gets their score, history, name and room back; a stranger starts at
##      0; nothing moves in the lobby.
##   2. Rounds: the host picks 5 / 10 / 15, anything else is refused, and the
##      match ends after that many.
##   3. Who is speaking: VoiceChannel.is_speaking() after a loud packet, not
##      after a quiet one, off again after the hold.
##   4. The "you haven't answered" reminder: only in the last seconds, only
##      while the answer is missing.
##   5. VideoSettings: clamped, applied to the screen effect, saved.
##   6. The Tab panel's rules column (only during a game / its tutorial) and
##      game_ui's "Partie en cours" panel for a player who (re)joined
##      mid-round.
##   7. The house's spectator view: nothing unless allowed; V cycles my eyes
##      -> hall camera 1 -> 2 -> my eyes; the hall is drawn, the player frozen.
##   8. Transition: fades, changes the scene under the black, comes back;
##      cancel() drops a pending change.
## Prints RESULT_MARKER, then quits.

const RESULT_MARKER := "QOL_TEST_RESULT"
const AnswerReminder := preload("res://scripts/answer_reminder.gd")
const ROOM_SCENE := "res://scenes/room.tscn"
const VIDEO_TEST_PATH := "user://qol_test_video.cfg"

var _problems: Array[String] = []
var _done: Array[String] = []


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	get_tree().current_scene = null  # scenes change beside this node
	get_tree().create_timer(60.0, true, false, true).timeout.connect(func(): _finish("timeout"))
	_test_reconnection()
	await _test_rounds()
	await _test_speaking()
	await _test_reminder()
	_test_video()
	await _test_panels()
	await _test_spectator()
	await _test_transition()
	_finish("")


# ----------------------------------------------------------------- 1
func _test_reconnection() -> void:
	var GM := GameManager
	_check(GM.returning_peer({"1": "Moi", "5": "Bob"}, "Bob", [1, 9], 9) == 5, "returning_peer : Bob parti")
	_check(GM.returning_peer({"1": "Moi", "5": "Bob"}, "Bob", [1, 5, 9], 9) == -1, "returning_peer : Bob encore la")
	_check(GM.returning_peer({"1": "Moi", "5": "Bob"}, "Zed", [1], 9) == -1, "returning_peer : inconnu")
	var st := {"scores": {"1": 3, "5": 7}, "last_round_scores": {"5": 2}, "names": {"1": "Moi", "5": "Bob"},
		"history": [{"round": 1, "game_id": "Game_A", "scores": {"1": 3, "5": 5}}], "intro_done": [5], "tutorial_skips": [1]}
	GM.migrate_peer(st, 5, 9)
	_check(st["scores"] == {"1": 3, "9": 7} and st["last_round_scores"] == {"9": 2} and st["names"] == {"1": "Moi", "9": "Bob"}
		and st["history"][0]["scores"] == {"1": 3, "9": 5} and st["intro_done"] == [9] and st["tutorial_skips"] == [1],
		"migrate_peer : %s" % [st])

	# The server's handler, through NetworkManager's registration.
	for with_stranger in [false, true]:
		NetworkManager.players = {1: {"name": "Moi", "room": 1}, 5: {"name": "Bob", "room": 2}, 6: {"name": "Zoe", "room": 3}}
		GM._reset_state()
		GM._state["match_state"] = GM.MatchState.GAME_ROUND
		GM._state["scores"] = {"1": 3, "5": 7, "6": 1}
		GM._state["names"] = {"1": "Moi", "5": "Bob", "6": "Zoe"}
		GM._state["history"] = [{"round": 1, "game_id": "Game_A", "scores": {"1": 3, "5": 7, "6": 1}}]
		GM._match_rooms = {"1": 1, "5": 2, "6": 3}
		NetworkManager.players.erase(5)  # Bob's game crashed
		if with_stranger:
			NetworkManager._register_player(8, "Zed")  # takes the lowest free room: Bob's
			_check(GM.state["scores"].get("8", -1) == 0 and GM.state["names"].get("8", "") == "Zed",
				"inconnu en cours de match : pas a 0 (%s)" % [GM.state["scores"]])
		NetworkManager._register_player(9, "Bob")
		var s: Dictionary = GM.state["scores"]
		_check(s.get("9", -1) == 7 and not s.has("5"), "Bob revenu : score %s" % [s])
		_check(GM.state["history"][0]["scores"].get("9", -1) == 7 and GM.state["names"].get("9", "") == "Bob",
			"Bob revenu : historique / nom %s" % [GM.state["history"]])
		var room := int(NetworkManager.players[9]["room"])
		if with_stranger:
			_check(room != 2 and room != 1 and room != 3, "chambre de Bob prise par un autre : il a %d" % room)
		else:
			_check(room == 2, "Bob devait retrouver la chambre 2, il a %d" % room)
	# In the lobby: a newcomer is just a newcomer.
	NetworkManager.players = {1: {"name": "Moi", "room": 1}}
	GM._reset_state()
	GM._state["names"] = {"5": "Bob"}
	NetworkManager._register_player(9, "Bob")
	_check(GM._state["scores"].is_empty() and GM._state["names"] == {"5": "Bob"}, "salon : rien ne doit bouger (%s)" % [GM._state["names"]])
	_done.append("reconnexion (score, historique, nom, chambre ; inconnu a 0 ; rien au salon)")


# ----------------------------------------------------------------- 2
func _test_rounds() -> void:
	var GM := GameManager
	NetworkManager.players = {1: {"name": "Moi", "room": 1}, 2: {"name": "Autre", "room": 2}}
	GM._reset_state()
	_check(GM.total_rounds() == GM.TOTAL_ROUNDS, "tours par defaut : %d" % GM.total_rounds())
	GM.request_set_rounds(5)
	await get_tree().process_frame
	_check(GM.total_rounds() == 5, "5 tours demandes, obtenu %d" % GM.total_rounds())
	GM.request_set_rounds(7)
	await get_tree().process_frame
	_check(GM.total_rounds() == 5, "7 tours aurait du etre refuse (%d)" % GM.total_rounds())
	GM._state["match_state"] = GM.MatchState.SCOREBOARD
	GM._state["current_round"] = 5
	GM.request_next_round()
	await get_tree().process_frame
	_check(GM.state["match_state"] == GM.MatchState.FINAL_RESULTS, "apres 5 tours sur 5 : etat %d" % GM.state["match_state"])
	GM._state["match_state"] = GM.MatchState.SCOREBOARD
	GM.request_set_rounds(15)
	await get_tree().process_frame
	_check(GM.total_rounds() == 5, "changer les tours hors du salon aurait du etre refuse")
	GM._reset_state()
	_done.append("tours 5 / 10 / 15 (7 refuse, fin apres 5)")


# ----------------------------------------------------------------- 3
func _test_speaking() -> void:
	_check(not VoiceChannel.is_speaking(42), "personne ne parle au depart")
	VoiceChannel._mark_speaking(42, 0.0001 * 320, 320)  # RMS 0.01: under the threshold
	_check(not VoiceChannel.is_speaking(42), "un paquet silencieux ne doit pas compter")
	VoiceChannel._mark_speaking(42, 0.125 * 320, 320)  # a 0.5 sine: RMS 0.35
	_check(VoiceChannel.is_speaking(42), "un paquet sonore = parle")
	var meter := Control.new()
	meter.set_script(load("res://scripts/voice_meter.gd"))
	meter.peer_id = 42
	add_child(meter)
	await get_tree().process_frame
	_check(meter.active, "le vumetre devrait etre allume")
	await get_tree().create_timer(VoiceChannel.SPEAK_HOLD_MS / 1000.0 + 0.15).timeout
	_check(not VoiceChannel.is_speaking(42) and not meter.active, "plus de paquet : ne parle plus")
	meter.queue_free()
	_done.append("qui parle (seuil, maintien %d ms, vumetre)" % VoiceChannel.SPEAK_HOLD_MS)


# ----------------------------------------------------------------- 4
func _test_reminder() -> void:
	var box := {"left": 60.0, "missing": true}
	var reminder: CanvasLayer = AnswerReminder.attach(self,
		func(): return box["left"], func(): return box["missing"], func(): return "Pas de reponse")
	await get_tree().process_frame
	_check(not reminder.is_showing(), "rappel affiche a 60 s")
	box["left"] = 15.0
	await get_tree().process_frame
	_check(reminder.is_showing() and reminder._label.text.contains("Pas de reponse") and reminder._label.text.contains("15 s"),
		"rappel absent a 15 s sans reponse ('%s')" % reminder._label.text)
	box["missing"] = false
	await get_tree().process_frame
	_check(not reminder.is_showing(), "rappel encore la apres la reponse")
	box["missing"] = true
	box["left"] = 0.0
	await get_tree().process_frame
	_check(not reminder.is_showing() and reminder.shown_count == 1, "rappel a 0 s / compte %d" % reminder.shown_count)
	reminder.queue_free()
	_done.append("rappel « pas repondu » (20 dernieres secondes seulement)")


# ----------------------------------------------------------------- 5
func _test_video() -> void:
	var V := VideoSettings
	DirAccess.remove_absolute(ProjectSettings.globalize_path(VIDEO_TEST_PATH))
	V.settings_path = VIDEO_TEST_PATH
	V.load_settings()
	_check(V.settings == V.DEFAULTS, "reglages video par defaut : %s" % [V.settings])
	V.set_setting("fov", 200.0)
	_check(is_equal_approx(V.fov(), V.FOV_MAX), "champ de vision non borne : %s" % V.fov())
	V.set_setting("grain", false)
	V.set_setting("max_fps", 77)
	var material: ShaderMaterial = load("res://scripts/decor/decor_kit.gd").screen_fx_material()
	_check(is_zero_approx(float(material.get_shader_parameter("grain_amount")))
		and float(material.get_shader_parameter("vignette_strength")) > 0.1, "grain coupe / vignette gardee")
	_check(int(V.settings["max_fps"]) == 0, "77 img/s n'est pas un choix : %s" % V.settings["max_fps"])
	V.load_settings()
	_check(is_equal_approx(V.fov(), V.FOV_MAX) and V.settings["grain"] == false, "reglages video non relus : %s" % [V.settings])
	V.reset_settings()
	_check(V.settings == V.DEFAULTS, "valeurs par defaut : %s" % [V.settings])
	DirAccess.remove_absolute(ProjectSettings.globalize_path(VIDEO_TEST_PATH))
	_done.append("options d'affichage (bornes, grain, sauvegarde)")


# ----------------------------------------------------------------- 6
func _test_panels() -> void:
	var GM := GameManager
	NetworkManager.players = {1: {"name": "Moi", "room": 1}, 2: {"name": "Autre", "room": 2}}
	GM._reset_state()
	GM._state["scores"] = {"1": 4, "2": 9}
	GM._state["names"] = {"1": "Moi", "2": "Autre"}
	GM._broadcast_state()
	var peek := CanvasLayer.new()
	peek.set_script(load("res://scripts/scoreboard_peek.gd"))
	add_child(peek)
	await get_tree().process_frame
	_check(peek.rules_game_id() == "", "regles au salon : '%s'" % peek.rules_game_id())
	GM._state["match_state"] = GM.MatchState.GAME_ROUND
	GM._state["current_round"] = 2
	GM._state["current_game_id"] = "Game_H"
	GM._broadcast_state()
	peek._build_rows()
	await get_tree().process_frame
	var text := _all_text(peek._rules)
	_check(peek._rules.visible and text.contains("MOYENNE") and text.contains("Le nombre du milieu"),
		"Tab : regles du jeu en cours absentes ('%s')" % text.left(120))
	peek.queue_free()

	# "Partie en cours": GAME_ROUND seen from the room.
	var ui := CanvasLayer.new()
	ui.set_script(load("res://scripts/game_ui.gd"))
	add_child(ui)
	await get_tree().process_frame
	_check(not ui.visible, "le panneau d'attente ne doit pas apparaitre tout de suite")
	await get_tree().create_timer(ui.WAIT_PANEL_SECONDS + 0.3).timeout
	text = _all_text(ui)
	_check(ui.is_waiting_for_round() and ui.visible and text.contains("PARTIE EN COURS") and text.contains("Autre — 9 pts"),
		"panneau « partie en cours » absent ('%s')" % text.left(160))
	ui.queue_free()
	GM._reset_state()
	GM._broadcast_state()
	await get_tree().process_frame
	_done.append("regles dans Tab, panneau « partie en cours »")


# ----------------------------------------------------------------- 7
func _test_spectator() -> void:
	NetworkManager.players = {1: {"name": "Moi", "room": 1}}
	var scene: Node = load("res://scenes/minigame_hall_free.tscn").instantiate()
	add_child(scene)
	for i in 5:
		await get_tree().process_frame
	var house: Node3D = scene.house
	var player: Node3D = house.local_player
	var first: Camera3D = player.get_node("Head/Camera3D")
	_check(not house.is_zone_visible(house.HALL_ZONE), "hall visible depuis ma chambre fermee")
	await _press(KEY_V)
	_check(not house.is_spectating(), "V sans autorisation ne doit rien faire")
	house.spectator_allowed = true
	await _press(KEY_V)
	_check(house.spectator_view == 1 and house.is_spectating() and house.sees_hall() and player.frozen
		and house.is_zone_visible(house.HALL_ZONE) and house.spectator_camera.current and not first.current
		and house.local_zone() != house.HALL_ZONE and not VoiceChannel.is_hall_active(),
		"vue spectateur 1 (vue %d, gele %s, hall %s)" % [house.spectator_view, player.frozen, house.is_zone_visible(house.HALL_ZONE)])
	var z1: float = house.spectator_camera.global_position.z
	await _press(KEY_V)
	_check(house.spectator_view == 2 and house.spectator_camera.global_position.z * z1 < 0.0, "vue spectateur 2 : l'autre bout")
	await _press(KEY_V)
	_check(house.spectator_view == 0 and not player.frozen and first.current and not house.is_zone_visible(house.HALL_ZONE),
		"retour a ma vue (vue %d, gele %s)" % [house.spectator_view, player.frozen])
	await _press(KEY_V)
	house.spectator_allowed = false
	_check(not house.is_spectating() and not player.frozen, "interdire la vue doit ramener dans la chambre")
	scene.queue_free()
	await get_tree().process_frame
	_done.append("vue spectateur (V : hall 1, hall 2, retour ; joueur gele, pas de voix du hall)")


# ----------------------------------------------------------------- 8
func _test_transition() -> void:
	var T := Transition
	_check(not T.enabled, "le fondu doit etre coupe en headless")
	T.enabled = true
	T.change_scene(ROOM_SCENE, "LA RADIO", "TOUR 2 / 10")
	_check(T.is_busy() and get_tree().current_scene == null, "le fondu doit commencer avant le changement de scene")
	await get_tree().create_timer(T.OUT_SECONDS + 0.25).timeout
	var scene := get_tree().current_scene
	_check(scene != null and scene.scene_file_path == ROOM_SCENE and T.is_busy(), "scene changee sous le noir")
	await get_tree().create_timer(T.TITLE_HOLD_SECONDS + T.IN_SECONDS + 0.3).timeout
	_check(not T.is_busy(), "le noir devrait etre parti")
	# A pending change dropped (leaving the session).
	T.change_scene("res://scenes/minigame_two_buttons.tscn")
	T.cancel()
	await get_tree().create_timer(T.OUT_SECONDS + 0.3).timeout
	scene = get_tree().current_scene
	_check(not T.is_busy() and scene != null and scene.scene_file_path == ROOM_SCENE, "cancel() n'a pas annule le changement")
	T.enabled = false
	if scene:
		scene.queue_free()
		get_tree().current_scene = null
	_done.append("fondu (noir, scene changee dessous, retour, annulation)")


# ----------------------------------------------------------------- helpers
func _press(keycode: int) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = keycode
		event.physical_keycode = keycode
		event.pressed = pressed
		Input.parse_input_event(event)
	for i in 3:
		await get_tree().process_frame


func _all_text(root: Node) -> String:
	var parts: Array[String] = []
	for label in root.find_children("*", "Label", true, false):
		if not label.is_queued_for_deletion():
			parts.append(label.text)
	return " | ".join(parts)


func _check(ok: bool, problem: String) -> void:
	if not ok:
		_problems.append(problem)
		print("[qol_test] PROBLEME : %s" % problem)


var _finished := false


func _finish(extra: String) -> void:
	if _finished:
		return
	_finished = true
	if extra != "":
		_problems.append(extra)
	if _problems.is_empty():
		print("%s: OK %s" % [RESULT_MARKER, " ; ".join(_done)])
	else:
		print("%s: FAIL %s" % [RESULT_MARKER, "; ".join(_problems)])
	Engine.time_scale = 1.0
	await get_tree().create_timer(0.3).timeout
	get_tree().quit(0 if _problems.is_empty() else 1)
