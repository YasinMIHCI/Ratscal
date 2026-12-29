extends Node
## Dev-only (step 3s of check_project.sh, headless): what the code review of
## 2026-12-29 found, so that it doesn't come back.
##   1. call_ui.gd gone = its toasts gone (one more per scene visited before);
##   2. ties: same place, same crown, nobody climbs over an equal;
##   3. a match's XP counts once, and only the rounds one was there for;
##   4. the podium goes on where it was when its page is drawn again;
##   5. jump and "skip the intro" may share Space, a new action's default key
##      never lands on a key the player gave away, texts follow the bindings;
##   6. a player who left keeps their color, hat and title; the PASSER votes
##      are counted again when someone leaves;
##   7. cheese doesn't start behind the door one's nose is against;
##   8. the crosshair is in the middle of the screen;
##   9. an EOS failure at launch leads to the menu, with its reason.

const RESULT_MARKER := "REVIEW_TEST_RESULT"
const ScoreboardUi := preload("res://scripts/scoreboard_ui.gd")
const Recap := preload("res://scripts/recap_ui.gd")
const Profile := preload("res://scripts/profile.gd")
const PlayerColors := preload("res://scripts/player_colors.gd")
const PlayerBadge := preload("res://scripts/player_badge.gd")
const Cheese := preload("res://scripts/cheese.gd")
const Warmup := preload("res://scripts/shader_warmup.gd")

var _problems: Array[String] = []


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	get_tree().current_scene = null
	get_tree().create_timer(100.0, true, false, true).timeout.connect(func(): _finish("timeout"))
	await _test_call_ui()
	_test_ties()
	_test_xp()
	_test_keys()
	_test_leavers()
	await _test_cheese()
	await _test_crosshair()
	await _test_podium()
	await _test_boot()
	_finish("")


func _test_call_ui() -> void:
	for i in 3:
		var ui := CanvasLayer.new()
		ui.set_script(load("res://scripts/call_ui.gd"))
		add_child(ui)
		await get_tree().process_frame
		ui.queue_free()
		await get_tree().process_frame
	var before: int = Juice.count("toast")
	CallManager.call_missed.emit(2)
	VoiceChannel.mic_problem.emit("test")
	_check(Juice.count("toast") == before, "%d messages de telephones disparus" % (Juice.count("toast") - before))


func _test_ties() -> void:
	# 7 was behind 3 and catches up: both first, 3 keeps its row.
	var rows: Array = ScoreboardUi.standings({"3": 10, "7": 10, "9": 4}, {"3": 0, "7": 2, "9": 0})
	_check(rows.map(func(r): return [r["peer"], r["old_place"], r["new_place"], r["new_rank"]]) == [[3, 1, 1, 0], [7, 2, 1, 1], [9, 3, 3, 2]], "egalite : %s" % [rows])
	rows = ScoreboardUi.standings({"1": 10, "7": 10}, {"1": 2, "7": 0})
	_check(rows[0]["peer"] == 7 and rows[0]["new_rank"] == 0 and rows[1]["new_place"] == 1, "l'hote passe devant son egal : %s" % [rows])
	_check(Recap.rank_of({"1": 5, "2": 5, "3": 1}, "2") == 1 and Recap.rank_of({"1": 5, "2": 5, "3": 1}, "3") == 3, "rang final a egalite")


func _test_xp() -> void:
	Profile.persistent = false
	Profile.read_again()
	var once: Dictionary = Profile.add_match(5, 1, 2, 10, 4242)
	var twice: Dictionary = Profile.add_match(5, 1, 2, 10, 4242)
	_check(once.get("gain", 0) > 0 and twice.is_empty() and Profile.matches() == 1, "XP comptee deux fois : %s" % [twice])
	_check(Profile.add_match(0, 1, 2, 0, 4243).is_empty(), "XP sans avoir joue")
	Profile.read_again()


func _test_keys() -> void:
	var saved: String = Controls.settings_path
	Controls.settings_path = "user://review_test_controls.cfg"
	Controls.reset_defaults()
	Controls.rebind("jump", _key(KEY_B))
	Controls.rebind("jump", _key(KEY_SPACE))
	_check(Controls.key_name("jump") == "Espace" and Controls.key_name("skip_cinematic") == "Espace",
		"Espace : saut '%s', passer '%s'" % [Controls.key_name("jump"), Controls.key_name("skip_cinematic")])
	# A settings.cfg from before "mute_mic" existed, with M already used.
	Controls.reset_defaults()
	Controls._bindings = {"interact": "key:%d" % KEY_M}
	Controls._apply()
	_check(Controls.key_name("interact") == "M" and Controls.key_name("mute_mic") == "—", "M : '%s' et '%s'" % [Controls.key_name("interact"), Controls.key_name("mute_mic")])
	_check(Controls.fill("{interact} sur la radio ({shoot_self})") == "M sur la radio (R)", Controls.fill("{interact} sur la radio ({shoot_self})"))
	for id in GameManager.MINIGAME_SCENES:
		for line in GameManager.game_rules(id):
			_check(not line.contains("{"), "regle non remplie : " + line)
	Controls.reset_defaults()
	Controls.settings_path = saved
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://review_test_controls.cfg"))


func _key(code: Key) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = code
	return event


func _test_leavers() -> void:
	var GM := GameManager
	NetworkManager.players = {1: {"name": "Moi", "room": 1, "hat": ""}, 5: {"name": "Bob", "room": 3, "hat": "melon"}, 6: {"name": "Zoe", "room": 2, "hat": ""}}
	GM._reset_state()
	GM._state["looks"] = {"1": GM._look_of(1), "5": GM._look_of(5), "6": GM._look_of(6)}
	GM.state = GM._state.duplicate(true)
	var color := PlayerColors.of(5)
	NetworkManager.players.erase(5)
	_check(PlayerColors.of(5) == color and color == PlayerColors.of_room(3) and PlayerBadge.hat_of(5) == "melon", "parti : couleur ou chapeau perdus")

	var st := {"scores": {"5": 3}, "awards": [{"peer": 5, "title": "LA BALANCE", "text": ""}], "looks": {"5": {"room": 3}}}
	GM.migrate_peer(st, 5, 9)
	_check(st["awards"][0]["peer"] == 9 and st["looks"].has("9"), "reconnexion : titre ou couleur non repris : %s" % [st])

	GM._state["match_state"] = GM.MatchState.TUTORIAL
	GM._state["tutorial_skips"] = [1]
	GM._state["current_game_id"] = ""
	GM._tutorial_left = 30.0
	_check(not GM._srv_check_tutorial_skips(), "passe avec 1 vote sur 2")
	NetworkManager.players.erase(6)
	_check(GM._srv_check_tutorial_skips() and GM._state["match_state"] == GM.MatchState.GAME_ROUND, "le depart de Zoe ne passe pas les regles")
	GM._reset_state()


func _test_cheese() -> void:
	await get_tree().process_frame
	if get_tree().current_scene:  # what the round above opened
		get_tree().current_scene.queue_free()
		get_tree().current_scene = null
	var scene := Node3D.new()
	add_child(scene)
	var door := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.0, 2.0, 0.04)
	shape.shape = box
	door.add_child(shape)
	door.position = Vector3(0, 1.0, -0.32)
	scene.add_child(door)
	var cheese := Node3D.new()
	cheese.set_script(Cheese)
	scene.add_child(cheese)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var start: Vector3 = cheese._clear_of_walls(Vector3(0, 1.5, 0), Vector3(0.1, 1.4, -0.36))
	_check(start.z > -0.3, "le fromage part derriere la porte (z = %.2f)" % start.z)
	var free: Vector3 = cheese._clear_of_walls(Vector3(0, 1.5, 0), Vector3(0.1, 1.4, 0.36))
	_check(free == Vector3(0.1, 1.4, 0.36), "depart deplace sans mur : %s" % free)
	_check(not cheese._wall_between(Vector3(0, 1, -0.6), Vector3(0, 1, 0)).is_empty(), "la porte ne protege pas")
	scene.queue_free()
	await get_tree().process_frame


func _test_crosshair() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var dot := Control.new()
	dot.set_script(load("res://scripts/crosshair_dot.gd"))
	layer.add_child(dot)
	await get_tree().process_frame
	var middle := get_viewport().get_visible_rect().size / 2.0
	_check(dot.global_position.distance_to(middle) < 1.0, "viseur en %s au lieu de %s" % [dot.global_position, middle])
	layer.queue_free()


func _test_podium() -> void:
	var GM := GameManager
	NetworkManager.players = {1: {"name": "Moi", "room": 1}, 2: {"name": "Bob", "room": 2}, 3: {"name": "Zoe", "room": 3}}
	GM._reset_state()
	GM._state["match_state"] = GM.MatchState.FINAL_RESULTS
	GM._state["names"] = {"1": "Moi", "2": "Bob", "3": "Zoe"}
	GM._state["scores"] = {"1": 5, "2": 9, "3": 9}
	GM._state["history"] = [{"round": 1, "game_id": "Game_B", "scores": {"1": 5, "2": 9, "3": 9}}]
	GM.state = GM._state.duplicate(true)
	var was: bool = Juice.enabled
	Juice.enabled = true
	Juice.build()
	var recap := Control.new()
	recap.set_script(Recap)
	add_child(recap)
	recap.go_to(1)
	_check(_places(recap) == ["1er", "1er", "3e"], "places : %s" % [_places(recap)])
	_check(recap.find_child("BackButton", true, false).disabled, "RETOUR AU LOBBY avant la fin du podium")
	await _until(func(): return recap._landed == 1, 6.0)
	recap.go_to(0)
	recap.go_to(1)
	_check(_standing(recap) == [false, false, true], "podium redessine apres le 3e : %s" % [_standing(recap)])
	_check(recap._landed == 1 and recap._page_time < 3.0, "la ceremonie saute a la fin (%.1f s)" % recap._page_time)
	var page_time: float = recap._page_time
	await get_tree().process_frame
	recap.refresh_data()
	_check(recap._page_time >= page_time and _standing(recap) == [false, false, true], "un etat identique redessine la page")
	await _until(func(): return recap._landed == 3, 8.0)
	_check(_standing(recap) == [true, true, true], "tous sur le podium : %s" % [_standing(recap)])
	await _until(func(): return not recap.find_child("BackButton", true, false).disabled, 8.0)
	_check(not recap.find_child("BackButton", true, false).disabled, "RETOUR AU LOBBY jamais actif")
	recap.queue_free()
	Juice.clear()
	Juice.enabled = was
	GM._reset_state()
	await get_tree().process_frame


func _places(recap: Control) -> Array:
	var out: Array = []
	for i in 3:
		out.append(recap.find_child("Rank_%d" % (i + 1), true, false).get_child(0).text)
	return out


func _standing(recap: Control) -> Array:
	return recap._stage.rats.map(func(rat): return rat.visible)


func _test_boot() -> void:
	# A real login may be under way here: only what main.gd concludes from it.
	var logged: bool = NetworkManager._logged_in
	var error: String = NetworkManager.last_login_error
	NetworkManager._logged_in = false
	NetworkManager.last_login_error = "pas de reseau (test)"
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().process_frame
	_check(main._boot_done() and main._status_label.text.contains("pas de reseau (test)") and not main._busy,
		"menu apres un echec EOS : '%s'" % main._status_label.text)
	main.queue_free()
	NetworkManager._logged_in = logged
	NetworkManager.last_login_error = error
	await get_tree().process_frame


func _until(done: Callable, seconds: float) -> void:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while not done.call() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame


func _check(ok: bool, what: String) -> void:
	if not ok and _problems.size() < 20:
		_problems.append(what)


func _finish(why: String) -> void:
	if why != "":
		_problems.append(why)
	if _problems.is_empty():
		print("%s: OK telephone parti = plus de messages, egalites, XP une fois, podium repris, touches partagees, joueurs partis, fromage et porte, viseur au centre, echec EOS au lancement" % RESULT_MARKER)
	else:
		print("%s: FAIL %s" % [RESULT_MARKER, "; ".join(_problems)])
	get_tree().quit(0 if _problems.is_empty() else 1)
