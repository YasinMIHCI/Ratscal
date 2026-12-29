extends Node
## Dev-only, headless: pushing (shove.gd), alone in the scene.
##   1. why_not(): distance, wall, rest, protection after a fall;
##   2. the flip's pose: starts and ends standing, lies in between, never
##      under the floor;
##   3. who may push whom in the hall's mini-games, asked to the real scenes:
##      not the revolver's holder, not somebody seated or out, not the burnt;
##   4. "Les chaises musicales": lying on the floor isn't "standing still".

const RESULT_MARKER := "SHOVE_TEST_RESULT"
const Shove := preload("res://scripts/shove.gd")
const RatAvatar := preload("res://scripts/house/rat_avatar.gd")

var _problems: Array[String] = []


func _ready() -> void:
	NetworkManager.players = {1: {"name": "Moi", "room": 1}, 2: {"name": "Deux", "room": 2}, 3: {"name": "Trois", "room": 3}}
	_test_rules()
	_test_pose()
	await _test_games()
	print("%s: %s %s" % [RESULT_MARKER, "OK" if _problems.is_empty() else "FAIL",
		"regles, salto, roulette, chaises, patate" if _problems.is_empty() else "; ".join(_problems)])
	get_tree().quit(0 if _problems.is_empty() else 1)


func _check(ok: bool, problem: String) -> void:
	if not ok:
		_problems.append(problem)


func _test_rules() -> void:
	_check(Shove.why_not(1.5, false, true, false, 99.0, true) == "", "une poussee normale est refusee")
	_check(Shove.why_not(Shove.REACH + Shove.LAG_MARGIN + 0.1, false, true, false, 99.0, true) == "trop loin", "trop loin")
	_check(Shove.why_not(1.0, true, true, false, 99.0, true) == "mur", "mur")
	_check(Shove.why_not(1.0, false, false, false, 99.0, true) == "repos", "repos")
	_check(Shove.why_not(1.0, false, true, true, 99.0, true) == "a terre", "a terre")
	_check(Shove.why_not(1.0, false, true, false, Shove.DOWN_SECONDS + Shove.SAFE_SECONDS - 0.1, true) == "protege", "protection")
	_check(Shove.why_not(1.0, false, true, false, Shove.DOWN_SECONDS + Shove.SAFE_SECONDS + 0.1, true) == "", "protection trop longue")
	_check(Shove.why_not(1.0, false, true, false, 99.0, false) == "interdit", "interdit")


func _test_pose() -> void:
	var f := Shove.FLIGHT_SECONDS
	var d := Shove.DOWN_SECONDS
	var first: Array = RatAvatar.tumble_pose(0.0, f, d)
	var last: Array = RatAvatar.tumble_pose(d, f, d)
	_check(is_equal_approx(first[0], RatAvatar.BODY_MIDDLE) and is_zero_approx(first[1]), "depart %s" % [first])
	_check(is_equal_approx(last[0], RatAvatar.BODY_MIDDLE) and absf(last[1]) < 0.001, "arrivee %s" % [last])
	var before: Array = RatAvatar.tumble_pose(f - 0.0001, f, d)
	_check(absf(fposmod(before[1], TAU) - PI / 2.0) < 0.02, "le salto finit a %.2f rad" % before[1])
	var t := 0.0
	while t <= d:
		var p: Array = RatAvatar.tumble_pose(t, f, d)
		_check(p[0] >= RatAvatar.LYING - 0.03 and p[0] < 1.8, "hauteur %.2f a %.2f s" % [p[0], t])
		t += 0.01


func _place(house: Node3D, peer: int, at: Vector3) -> void:
	if peer == 1:
		house.local_player.global_position = at
	else:
		house.avatars.avatars[peer].global_position = at


## Does `pusher` manage to push `victim`? (both put side by side first)
func _pushes(house: Node3D, pusher: int, victim: int) -> bool:
	var shove: Node = house.shove
	shove._ready_at_ms.clear()
	shove._down_at_ms.clear()
	_place(house, pusher, Vector3(0, 0, 6.0))
	_place(house, victim, Vector3(0.9, 0, 6.0))
	shove.srv_push(pusher, victim)
	return shove.is_down(victim)


func _load(path: String) -> Node:
	var scene: Node = load(path).instantiate()
	add_child(scene)
	for i in 4:
		await get_tree().physics_frame
	return scene


func _test_games() -> void:
	var scene := await _load("res://scenes/minigame_roulette.tscn")
	scene._g["holder"] = 2
	scene._g["alive"] = [1, 2]
	scene._g["dead"] = [3]
	_check(not _pushes(scene.house, 1, 2), "roulette : on pousse celui qui a le pistolet")
	_check(_pushes(scene.house, 2, 1), "roulette : personne ne pousse personne")
	_check(not _pushes(scene.house, 3, 1), "roulette : un mort pousse")
	scene.queue_free()
	await get_tree().process_frame

	scene = await _load("res://scenes/minigame_chairs.tscn")
	_check(_pushes(scene.house, 1, 2) and _pushes(scene.house, 2, 1), "chaises : pas de poussee")
	scene._g["seats"] = {0: 2}
	_check(not _pushes(scene.house, 1, 2), "chaises : on pousse un rat assis")
	scene._g["seats"] = {}
	_check(_pushes(scene.house, 1, 3), "chaises : 3 ne tombe pas")
	# Lying while the music plays: not "immobile".
	scene._music_elapsed = 30.0
	scene._still[3] = scene.still_limit - 0.01
	scene._last_pos[3] = scene._srv_position(3)
	scene._srv_watch_moving(0.02)
	_check(scene._g["in"].has(3) and scene._still[3] == 0.0, "chaises : elimine parce qu'il est par terre")
	scene.queue_free()
	await get_tree().process_frame

	scene = await _load("res://scenes/minigame_bomb.tscn")
	_check(_pushes(scene.house, 1, 2), "patate : pas de poussee")
	scene._g["in"] = [1, 2]
	_check(not _pushes(scene.house, 3, 1) and not _pushes(scene.house, 1, 3), "patate : un brule pousse")
	scene.queue_free()
	await get_tree().process_frame
