extends Node
## Dev-only: what every several-process test does (2026-12-29) — join over
## localhost ENet, start a match with the given mini-games, call _play(scene)
## in each process for each round, check the scores, print the result. Run by
## scripts/dev/run_net_test.sh. A test extends it, sets `port`, `games`,
## `clients` in _setup() and overrides _play() and _expected().
##
## Roles: "host" (peer 1), "client" (room 2), "client2" (room 3)...

const TIMEOUT_SECONDS := 60.0

var port := 0
var games: Array = []
var clients := 1
var role := ""
var problems: Array[String] = []
var notes: Array[String] = []
var rounds := 0
var _scored := 0
var _finished := false
var _started := false


func _ready() -> void:
	for arg in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		if arg.begins_with("--role="):
			role = arg.get_slice("=", 1)
	_setup()
	get_tree().current_scene = null
	get_tree().node_added.connect(_on_node_added)
	get_tree().create_timer(TIMEOUT_SECONDS, true, false, true).timeout.connect(func(): finish("delai depasse"))
	GameManager.state_changed.connect(_on_match_state)
	NetworkManager.player_list_changed.connect(_on_players)
	multiplayer.peer_connected.connect(_disable_enet_throttle)
	var peer := ENetMultiplayerPeer.new()
	if role == "host":
		if peer.create_server(port, clients + 1) != OK:
			finish("create_server")
			return
		NetworkManager.use_peer(peer)
		NetworkManager.is_server = true
		NetworkManager.local_player_name = "Hote"
		NetworkManager._register_player(1, "Hote")
		CallManager.start_session()
	else:
		if peer.create_client("127.0.0.1", port) != OK:
			finish("create_client")
			return
		NetworkManager.local_player_name = role.capitalize()
		NetworkManager.use_peer(peer)


## Overridden: port, games, clients.
func _setup() -> void:
	pass


## Overridden: one round, in this process (a coroutine).
func _play(_scene: Node) -> void:
	pass


## Overridden: the scores this round must give, {name: points} ({} = checked
## elsewhere).
func _expected(_game_id: String) -> Dictionary:
	return {}


func is_host() -> bool:
	return role == "host"


## The peer id of "Hote", "Client", "Client 2"... (-1).
func peer(of_name: String) -> int:
	for id in NetworkManager.players:
		if NetworkManager.players[id]["name"] == of_name:
			return id
	return -1


func others() -> Array:
	return NetworkManager.players.keys().filter(func(id): return id != multiplayer.get_unique_id())


func check(ok: bool, problem: String) -> void:
	if not ok:
		problems.append(problem)
		log_line("PROBLEME : " + problem)


func note(text: String) -> void:
	notes.append(text)
	log_line(text)


func log_line(text: String) -> void:
	print("[net_test %s] %s" % [role, text])


## Waits for `condition` (at most `seconds` real ones); the check fails if it
## never comes true.
func until(condition: Callable, what: String, seconds := 8.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while not condition.call():
		if Time.get_ticks_msec() > deadline:
			check(false, "jamais : " + what)
			return false
		await get_tree().process_frame
	return true


func wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout


func press(keycode: Key) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = keycode
		event.pressed = pressed
		Input.parse_input_event(event)
	await get_tree().process_frame


## Stand there and look at `at`.
func stand(player: Node, where: Vector3, at: Vector3) -> void:
	player.global_position = where
	player.velocity = Vector3.ZERO
	var to := at - (where + Vector3(0, 1.6, 0))
	player.rotation = Vector3(0, atan2(-to.x, -to.z), 0)
	player.head.rotation.x = atan2(to.y, Vector2(to.x, to.z).length())
	for i in 3:
		await get_tree().physics_frame


func _on_players() -> void:
	if role != "host" or _started or NetworkManager.players.size() < clients + 1:
		return
	_started = true
	await wait(0.6)
	GameManager._state["selected_games"] = games.duplicate()
	GameManager.request_start_match()


func _on_node_added(node: Node) -> void:
	if node.get_parent() != get_tree().root or not node.scene_file_path in games.map(func(id): return GameManager.MINIGAME_SCENES.get(id, "")):
		return
	rounds += 1
	_run.call_deferred(node)


func _run(scene: Node) -> void:
	for i in 12:
		await get_tree().physics_frame
	await _play(scene)


func _on_match_state() -> void:
	if GameManager.state["match_state"] != GameManager.MatchState.SCOREBOARD or int(GameManager.state["current_round"]) <= _scored:
		return
	_scored = int(GameManager.state["current_round"])
	Engine.time_scale = 1.0
	var game_id: String = GameManager.state["current_game_id"]
	var got := {}
	for id in GameManager.state["last_round_scores"]:
		got[NetworkManager.players[int(id)]["name"]] = int(GameManager.state["last_round_scores"][id])
	var expected := _expected(game_id)
	check(expected.is_empty() or got == expected, "%s : scores %s, attendu %s" % [game_id, got, expected])
	note("%s %s" % [game_id, got])
	if _scored < games.size():
		if role == "host":
			await wait(1.0)
			GameManager.request_next_round()
		return
	await wait(2.0 if role == "host" else 0.6)
	check(rounds == games.size(), "%d manches jouees" % rounds)
	finish("")


func finish(why: String) -> void:
	if _finished:
		return
	_finished = true
	Engine.time_scale = 1.0
	if why != "":
		problems.append(why)
	print("NET_TEST_RESULT: %s role=%s %s%s" % ["OK" if problems.is_empty() else "FAIL", role, " ; ".join(notes),
		"" if problems.is_empty() else " PROBLEMES: " + "; ".join(problems)])
	get_tree().quit(0 if problems.is_empty() else 1)


func _disable_enet_throttle(peer_id: int) -> void:
	var enet := NetworkManager.raw_peer() as ENetMultiplayerPeer
	if enet and enet.get_peer(peer_id):
		enet.get_peer(peer_id).throttle_configure(5000, 2, 0)
