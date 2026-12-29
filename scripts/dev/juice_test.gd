extends Node
## Dev-only: the overhaul of 2026-12-29, offline:
##
##     godot --headless --path . res://scripts/dev/juice_test.tscn
##
##   1. match_awards.gd: a title for everyone, from the counters, the history,
##      then the leftovers.
##   2. round_events.gd: never in the first round, always "double" in the
##      last, about CHANCE of the others, never twice the same in a row, only
##      where it makes sense; GameManager doubles the score once.
##   3. profile.gd: XP, levels, locked hats, saved and reloaded.
##   4. The scoreboard: rank order before / after, the READY votes start the
##      next round, so does the countdown; the overlay keeps its node (and its
##      animation) when a vote comes in.
##   5. cheese.gd's hit test; the rats' soles are on the floor, every hat builds.
##   6. event_fx.gd puts everything back when the scene goes.
##   7. round_juice.gd: start, last seconds, 0:00, my points, once each.
##   8. juice.gd: every effect runs and cleans up after itself.
## Prints RESULT_MARKER, then quits.

const RESULT_MARKER := "JUICE_TEST_RESULT"
const MatchAwards := preload("res://scripts/match_awards.gd")
const RoundEvents := preload("res://scripts/round_events.gd")
const Profile := preload("res://scripts/profile.gd")
const ScoreboardUi := preload("res://scripts/scoreboard_ui.gd")
const Cheese := preload("res://scripts/cheese.gd")
const RoundJuice := preload("res://scripts/round_juice.gd")
const RatStage := preload("res://scripts/rat_stage.gd")
const RatOutfit := preload("res://scripts/house/rat_outfit.gd")
const DecorKit := preload("res://scripts/decor/decor_kit.gd")
const TEST_PROFILE := "user://juice_test_profile.cfg"

var _problems: Array[String] = []
var _done: Array[String] = []


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	get_tree().current_scene = null  # scenes change beside this node
	get_tree().create_timer(75.0, true, false, true).timeout.connect(func(): _finish("timeout"))
	_test_awards()
	_test_events()
	_test_profile()
	await _test_scoreboard()
	await _test_rats()
	await _test_event_fx()
	await _test_round_juice()
	await _test_juice()
	_finish("")


# ----------------------------------------------------------------- 1
func _test_awards() -> void:
	var names := {"1": "Moi", "2": "Bob", "3": "Zoe", "4": "Ali"}
	var history := [
		{"round": 1, "game_id": "Game_A", "scores": {"1": 0, "2": 3, "3": 2, "4": 1}},
		{"round": 2, "game_id": "Game_A", "scores": {"1": 0, "2": 1, "3": 1, "4": 1}},
		{"round": 3, "game_id": "Game_A", "scores": {"1": 7, "2": 0, "3": -4, "4": 0}},
		{"round": 4, "game_id": "Game_A", "scores": {"1": 1, "2": 0, "3": 0, "4": 0}},
	]
	var scores := {"1": 8, "2": 4, "3": -1, "4": 2}
	var got: Array = MatchAwards.compute(history, {"2": {"betray": 3}, "3": {"betray": 2}}, names, scores)
	_check(got.map(func(a): return a["peer"]) == ["1", "2", "4", "3"], "titres : pas dans l'ordre du classement (%s)" % [got])
	_check(got[0]["title"] == "LA REMONTADA" and "3 places" in got[0]["text"], "remontada : %s" % [got[0]])
	_check(got[1]["title"] == "LA BALANCE" and "3 fois" in got[1]["text"], "balance : %s" % [got[1]])
	_check(got[3]["title"] == "LE GOUFFRE" and "-4" in got[3]["text"], "gouffre : %s" % [got[3]])
	_check(got[2]["title"] == MatchAwards.LEFTOVERS[0][0], "reste : %s" % [got[2]])
	for n in range(1, 9):  # an empty match, any number of players
		var some := {}
		for i in n:
			some[str(i + 1)] = "J%d" % i
		var plain: Array = MatchAwards.compute([], {}, some, {})
		var titles := {}
		for a in plain:
			titles[a["title"]] = true
		_check(plain.size() == n and titles.size() == n, "match vide a %d : %s" % [n, plain])
	_done.append("titres")


# ----------------------------------------------------------------- 2
func _test_events() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var drawn := 0
	var asked := 0
	var seen := {}
	for m in 1500:
		var last := ""
		for r in range(1, 11):
			var game: String = GameManager.MINIGAME_SCENES.keys()[rng.randi_range(0, 12)]
			var e: String = RoundEvents.draw(game, r, 10, last, rng)
			if r == 1:
				_check(e == "", "evenement au 1er tour")
			elif r == 10:
				_check(e == "double", "dernier tour : %s" % e)
			else:
				asked += 1
				if e != "":
					drawn += 1
					seen[e] = true
					_check(e != last, "deux fois %s de suite" % e)
					var row: Dictionary = RoundEvents.EVENTS[e]
					_check(not row["not"].has(game) and (row["games"].is_empty() or row["games"].has(game)), "%s dans %s" % [e, game])
			if e != "":
				last = e
	_check(absf(drawn / float(asked) - RoundEvents.CHANCE) < 0.02, "frequence : %.3f" % (drawn / float(asked)))
	_check(seen.size() == RoundEvents.EVENTS.size(), "jamais tires : %s" % [RoundEvents.EVENTS.keys().filter(func(e): return not seen.has(e))])
	for id in RoundEvents.EVENTS:
		_check(RoundEvents.title(id) != "" and RoundEvents.text(id) != "", "sans texte : " + id)
		for g in RoundEvents.EVENTS[id]["games"] + RoundEvents.EVENTS[id]["not"]:
			_check(GameManager.MINIGAME_SCENES.has(g), "%s : jeu inconnu %s" % [id, g])
	for g in GameManager.MINIGAME_SCENES:
		_check(GameManager.game_goal(g) != "", "sans but : " + g)
	_done.append("evenements %.0f %%" % (100.0 * drawn / asked))


# ----------------------------------------------------------------- 3
func _test_profile() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_PROFILE))
	Profile.path = TEST_PROFILE
	Profile.persistent = true
	Profile.read_again()
	_check(Profile.xp() == 0 and Profile.level() == 1 and Profile.hat() == "", "profil neuf")
	Profile.set_hat("couronne")
	_check(Profile.hat() == "", "chapeau verrouille porte")
	Profile.set_hat("melon")
	var first: Dictionary = Profile.add_match(10, 1, 4, 30)
	_check(first["gain"] == 10 * 15 + 3 * 10 + 50 + 60 and first["level_from"] == 1 and first["level_to"] == 2, "xp : %s" % [first])
	_check(first["unlocked"].size() == 1 and first["unlocked"][0][0] == "fete", "deblocage : %s" % [first["unlocked"]])
	var last_place: Dictionary = Profile.add_match(5, 4, 4, -12)
	_check(last_place["gain"] == 75, "le dernier : %s" % [last_place])
	Profile.read_again()
	_check(Profile.hat() == "melon" and Profile.xp() == 365 and Profile.matches() == 2 and Profile.wins() == 1, "relu : %s %d" % [Profile.hat(), Profile.xp()])
	Profile.read_again()
	Profile.set_hat("fete")  # before anything else was read
	_check(Profile.hat() == "fete", "chapeau debloque refuse apres un rechargement")
	var last := -1
	for need in Profile.LEVELS:
		_check(need > last and Profile.level_for(need) == Profile.LEVELS.find(need) + 1, "niveaux")
		last = need
	_check(Profile.progress(99999) == 1.0 and Profile.progress(0) == 0.0 and Profile.clean_hat("<script>") == "", "bornes")
	Profile.persistent = false
	Profile.read_again()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_PROFILE))
	_done.append("profil")


# ----------------------------------------------------------------- 4
func _test_scoreboard() -> void:
	var rows: Array = ScoreboardUi.standings({"1": 10, "2": 8, "3": 0}, {"1": 9, "2": 0, "3": 0})
	var by_peer := {}
	for r in rows:
		by_peer[int(r["peer"])] = r
	_check(by_peer[2]["old_rank"] == 0 and by_peer[1]["old_rank"] == 1 and by_peer[1]["new_rank"] == 0 and by_peer[1]["before"] == 1,
		"classement : %s" % [rows])

	var GM := GameManager
	NetworkManager.players = {1: {"name": "Moi", "room": 1}, 2: {"name": "Bob", "room": 2}}
	GM._reset_state()
	GM._state["tutorial"] = true  # the next round waits on its rules: no scene change
	GM._state["events"] = false
	GM._state["match_state"] = GM.MatchState.GAME_ROUND
	GM._state["current_round"] = 1
	GM._state["current_game_id"] = "Game_B"
	GM._state["event"] = "double"
	GM._state["scores"] = {"1": 1, "2": 4}
	GM.finish_round({1: 3, 2: -1})
	_check(GM.state["scores"] == {"1": 7, "2": 2} and GM.state["last_round_scores"] == {"1": 6, "2": -2}, "double : %s" % [GM.state["scores"]])
	_check(GM.state["history"][-1]["event"] == "double", "historique sans l'evenement")
	await get_tree().create_timer(0.3).timeout

	var ui := CanvasLayer.new()
	ui.set_script(load("res://scripts/game_ui.gd"))
	add_child(ui)
	await get_tree().process_frame
	var board: Node = ui.scoreboard
	_check(board != null and board.rows.size() == 2, "pas de tableau")
	_check(board.find_child("ReadyButton", true, false).text == "PRÊT ?  (0 / 2)", "bouton pret : " + board.find_child("ReadyButton", true, false).text)
	board.find_child("ReadyButton", true, false).pressed.emit()
	await get_tree().process_frame
	_check(ui.scoreboard == board and board.find_child("ReadyButton", true, false).disabled, "un vote a recree le tableau")
	_check(GM.state["match_state"] == GM.MatchState.SCOREBOARD, "parti sans Bob")
	board.finish_now()
	await get_tree().create_timer(0.2).timeout
	_check(board.settled and board.find_child("Crown", true, false) != null, "pas de couronne")
	GM._state["ready"].append(2)
	GM._srv_check_ready()
	_check(GM.state["match_state"] == GM.MatchState.TUTORIAL and GM.state["current_round"] == 2, "tous prets : rien")

	# Nobody clicks: the countdown does it.
	GM._state["match_state"] = GM.MatchState.GAME_ROUND
	var auto: float = GM.scoreboard_auto_seconds
	GM.scoreboard_auto_seconds = 0.4
	GM.finish_round({1: 0, 2: 0})
	await get_tree().create_timer(0.25).timeout
	_check(GM.state["match_state"] == GM.MatchState.SCOREBOARD, "compte a rebours trop court")
	await get_tree().create_timer(0.5).timeout
	_check(GM.state["match_state"] == GM.MatchState.TUTORIAL and GM.state["current_round"] == 3, "le compte a rebours ne lance rien")
	GM.scoreboard_auto_seconds = auto
	ui.queue_free()
	GM._reset_state()
	await _drop_scene()
	_done.append("tableau des scores")


# ----------------------------------------------------------------- 5
func _test_rats() -> void:
	var feet := Vector3(2, 0, 0)
	_check(Cheese.segment_hits_body(Vector3(0, 1, 0), Vector3(4, 1, 0), feet), "fromage : traverse sans toucher")
	_check(not Cheese.segment_hits_body(Vector3(0, 2.6, 0), Vector3(4, 2.6, 0), feet), "fromage : touche au-dessus")
	_check(not Cheese.segment_hits_body(Vector3(0, 1, 0), Vector3(1.2, 1, 0), feet), "fromage : touche avant d'arriver")
	_check(not Cheese.segment_hits_body(Vector3(0, 1, 1.0), Vector3(4, 1, 1.0), feet), "fromage : touche a cote")

	var stage := SubViewportContainer.new()
	stage.set_script(RatStage)
	add_child(stage)
	stage.set_rats([{"hat": "cowboy", "clip": "emote/2"}, {"at": Vector3(1, 0, 0)}])
	await get_tree().create_timer(0.4).timeout
	var rat: Node3D = stage.rats[1]
	var sole: float = (rat.skeleton.global_transform * Vector3(0, RatOutfit.sole_y(rat.skeleton, RatOutfit.skinned_mesh(rat.skeleton)), 0)).y
	_check(absf(sole) < 0.01, "les pieds du rat a %.2f m du sol" % sole)
	_check(stage.rats[0].anim.current_animation == "emote/2", "le rat de l'interface ne danse pas : " + stage.rats[0].anim.current_animation)
	for row in Profile.HATS:
		rat.outfit.set_hat(row[0])
		await get_tree().process_frame
		var meshes := 0
		if rat.outfit._hat_node:
			meshes = rat.outfit._hat_node.find_children("*", "MeshInstance3D", true, false).size()
		_check((meshes > 0) == (row[0] != ""), "chapeau %s : %d maillages" % [row[0], meshes])
	stage.queue_free()
	await get_tree().process_frame
	_done.append("rats et chapeaux")


# ----------------------------------------------------------------- 6
func _test_event_fx() -> void:
	for event in RoundEvents.EVENTS:
		NetworkManager.players = {1: {"name": "Moi", "room": 1}, 2: {"name": "Bob", "room": 2}}
		GameManager.state["match_state"] = GameManager.MatchState.GAME_ROUND
		GameManager.state["event"] = event
		var scene: Node3D = Node3D.new()
		var player := CharacterBody3D.new()
		player.name = "Player"
		player.set_script(load("res://scripts/player_look.gd"))
		player.show_match_overlay = false
		var head := Node3D.new()
		head.name = "Head"
		var camera := Camera3D.new()
		camera.name = "Camera3D"
		head.add_child(camera)
		player.add_child(head)
		scene.add_child(player)
		DecorKit.add_environment(scene)
		add_child(scene)
		get_tree().current_scene = null
		await get_tree().process_frame
		var fx: Node = player.get_node_or_null("EventFx")
		_check(fx != null, "%s : pas d'effet" % event)
		if fx:
			match event:
				"coffee":
					_check(player.move_speed > 4.0, "cafe : %.1f m/s" % player.move_speed)
				"moon":
					_check(player.gravity_scale < 0.5, "lune")
				"blackout":
					_check(fx.torch != null, "pas de torche")
				"helium":
					_check(VoiceChannel._disguise > 1.2, "helium")
				"free_calls":
					_check(CallManager.max_call_seconds == 0.0, "forfait")
		scene.queue_free()
		await get_tree().process_frame
		await get_tree().process_frame
		_check(is_equal_approx(VoiceChannel._disguise, 1.0), "%s : voix encore deguisee apres" % event)
		_check(CallManager.max_call_seconds == CallManager.default_call_seconds(), "%s : limite d'appel changee" % event)
	GameManager._reset_state()
	_done.append("effets des evenements")


# ----------------------------------------------------------------- 7
func _test_round_juice() -> void:
	GameManager.state["event"] = "double"
	var game := Node.new()
	add_child(game)
	var clock := Label.new()
	game.add_child(clock)
	var box := {"left": 12.0, "points": null}
	var before := {"beat": Juice.count("beat"), "banner": Juice.count("banner"), "points": Juice.count("points_won")}
	var rj: Node = RoundJuice.attach(game, {"seconds_left": func(): return box["left"], "clock": clock,
		"my_points": func(): return box["points"]})
	await get_tree().create_timer(0.5).timeout
	_check(rj.started and Juice.count("banner") == before["banner"] + 1, "pas de depart")
	_check(Juice.count("beat") == before["beat"], "battement trop tot")
	for s in range(10, 0, -1):
		box["left"] = float(s) - 0.4
		await get_tree().process_frame
		await get_tree().process_frame
	_check(Juice.count("beat") == before["beat"] + 10 and Juice.tension() > 0.5, "battements : %d" % (Juice.count("beat") - before["beat"]))
	box["left"] = 0.0
	await get_tree().process_frame
	await get_tree().process_frame
	_check(rj.ended and Juice.tension() == 0.0 and Juice.count("banner") == before["banner"] + 2, "fin du temps")
	box["points"] = 3
	for i in 5:
		await get_tree().process_frame
	_check(rj.result == 6 and Juice.count("points_won") == before["points"] + 1, "resultat : %s x%d" % [rj.result, Juice.count("points_won") - before["points"]])
	rj.queue_free()
	# With a reveal: a result known too early (or a "0" by default) waits for it.
	var shown: int = Juice.count("points_none") + Juice.count("points_won")
	var flags := {"reveal": false, "points": 0}
	var late: Node = RoundJuice.attach(game, {"reveal": func(): return flags["reveal"], "my_points": func(): return flags["points"]})
	for i in 4:
		await get_tree().process_frame
	_check(late.result == null and Juice.count("points_none") + Juice.count("points_won") == shown, "resultat montre avant la revelation")
	flags["points"] = 5
	flags["reveal"] = true
	for i in 4:
		await get_tree().process_frame
	_check(late.result == 10 and Juice.count("points_none") + Juice.count("points_won") == shown + 1, "resultat a la revelation : %s" % late.result)
	game.queue_free()
	await get_tree().process_frame
	GameManager.state["event"] = ""
	var bubble := preload("res://scripts/score_bubble.gd")
	var long: Array = bubble.fit_line("(les autres : nez rouge, chapeau pointu rouge, nœud jaune)", 1.9)
	_check(long.size() == 2 and " ".join(long) == "(les autres : nez rouge, chapeau pointu rouge, nœud jaune)", "ligne trop longue : %s" % [long])
	_check(bubble.fit_line("Ch.1  Moi   ??", 1.9) == ["Ch.1  Moi   ??"] and bubble.fit_line("", 1.9) == [""], "ligne courte changee")
	_done.append("rythme des manches")


# ----------------------------------------------------------------- 8
func _test_juice() -> void:
	var was: bool = Juice.enabled
	Juice.enabled = true
	Juice.build()
	Juice.clear()
	await get_tree().process_frame
	var nodes := Juice.find_children("*", "", true, false).size()
	for i in 6:
		Juice.shake(0.6)
		Juice.flash(Color.RED)
		Juice.banner("TEST", Color.WHITE, "sous-titre")
		Juice.points(3 - i, "raison", i == 0)
		Juice.confetti(1.0)
		Juice.splat()
		Juice.beat()
		Juice.toast("message %d" % i, Color.WHITE, 0.3)
		await get_tree().process_frame
	Juice.clear()
	await get_tree().create_timer(1.6).timeout
	var after := Juice.find_children("*", "", true, false).size()
	_check(after <= nodes, "effets non nettoyes : %d -> %d noeuds" % [nodes, after])
	Juice.enabled = was
	_done.append("effets")


func _drop_scene() -> void:
	await get_tree().process_frame
	if get_tree().current_scene and get_tree().current_scene != self:
		var scene := get_tree().current_scene
		get_tree().current_scene = null
		scene.queue_free()
	await get_tree().process_frame


func _check(ok: bool, what: String) -> void:
	if not ok and not _problems.has(what) and _problems.size() < 20:
		_problems.append(what)


func _finish(why: String) -> void:
	if why != "":
		_problems.append(why)
	if _problems.is_empty():
		print("%s: OK %s" % [RESULT_MARKER, ", ".join(_done)])
	else:
		print("%s: FAIL %s" % [RESULT_MARKER, "; ".join(_problems)])
	get_tree().quit(0 if _problems.is_empty() else 1)
