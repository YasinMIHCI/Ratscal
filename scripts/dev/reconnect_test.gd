extends Node
## Dev-only: one side of a two-process test of the RECONNECTION
## (GameManager, 2026-11-16), run by scripts/dev/test_reconnect.sh.
## Localhost ENet through NetworkManager.use_peer like the other tests.
##
##   1. Host + client in room.tscn; the host starts a match of slot machines
##      (Game_B) and gives the client 7 points (as if from earlier rounds).
##   2. The CLIENT drops out mid-round (its connection closed, back to the
##      menu) and joins again under a new peer id, same name.
##   3. Host: the 7 points and the room moved to the new id, the old id is
##      gone. Client: it is in room.tscn with the "PARTIE EN COURS" panel,
##      its state shows its 7 points under its new id, its room is the same.
##   4. The round ends: scoreboard, the client still has its 7 points (0 for
##      the round it missed); the host starts the next round and the client
##      enters that mini-game with everyone.
## Prints RESULT_MARKER, then quits.

const PORT := 28955
const TIMEOUT_SECONDS := 110.0
const ROOM_SCENE := "res://scenes/room.tscn"
const MENU_SCENE := "res://scenes/main.tscn"
const GAME_SCENE := "res://scenes/minigame_slot_machine.tscn"
const RESULT_MARKER := "RECONNECT_TEST_RESULT"
const POINTS := 7

var _role := ""
var _finished := false
var _steps: Array[String] = []


func _ready() -> void:
	for arg in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		if arg.begins_with("--role="):
			_role = arg.get_slice("=", 1)
	if _role != "host" and _role != "client":
		_finish(false, "usage: --role=host|client")
		return
	get_tree().current_scene = null
	get_tree().create_timer(TIMEOUT_SECONDS, true, false, true).timeout.connect(func(): _finish(false, "timeout, etapes %s" % [_steps]))
	if _role == "host":
		var peer := ENetMultiplayerPeer.new()
		var err := peer.create_server(PORT, 2)
		if err != OK:
			_finish(false, "create_server: %s" % error_string(err))
			return
		NetworkManager.local_player_name = "Hote"
		NetworkManager.use_peer(peer)
		NetworkManager.is_server = true
		NetworkManager._register_player(1, "Hote")
		CallManager.start_session()
		get_tree().change_scene_to_file(ROOM_SCENE)
		_run_host()
	else:
		_run_client()


# =======================================================================
# Host
# =======================================================================

func _run_host() -> void:
	if not await _until(func(): return NetworkManager.players.size() == 2, 20.0, "le client n'arrive pas"):
		return
	var old_id := _other_id()
	var old_room := int(NetworkManager.players[old_id]["room"])
	await _wait(3.0)
	GameManager._state["selected_games"] = ["Game_B"]
	GameManager.request_start_match()
	await _wait_scene(GAME_SCENE)
	if _finished:
		return
	await _wait(1.0)
	GameManager._state["scores"][str(old_id)] = POINTS
	GameManager._broadcast_state()
	_step("match lance, client a %d pts" % POINTS)
	if not await _until(func(): return NetworkManager.players.size() == 1, 20.0, "le client ne part pas"):
		return
	_step("client parti")
	if GameManager._state["scores"].get(str(old_id), -1) != POINTS:
		_finish(false, "le score d'un joueur parti doit rester (%s)" % [GameManager._state["scores"]])
		return
	if not await _until(func(): return NetworkManager.players.size() == 2, 20.0, "le client ne revient pas"):
		return
	var new_id := _other_id()
	var scores: Dictionary = GameManager._state["scores"]
	if new_id == old_id or scores.get(str(new_id), -1) != POINTS or scores.has(str(old_id)):
		_finish(false, "score non transfere (%d -> %d) : %s" % [old_id, new_id, scores])
		return
	if int(NetworkManager.players[new_id]["room"]) != old_room or GameManager._state["names"].get(str(new_id), "") != "Client":
		_finish(false, "chambre / nom non rendus : %s, noms %s" % [NetworkManager.players[new_id], GameManager._state["names"]])
		return
	_step("client revenu : %d pts et chambre %d sous son nouvel id" % [POINTS, old_room])
	await _wait(4.0)  # the client checks its wait panel
	var game := get_tree().current_scene
	if game == null or game.scene_file_path != GAME_SCENE:
		_finish(false, "l'hote n'est plus dans le mini-jeu")
		return
	game._time_left = 1.5  # end the round now
	if not await _until(func(): return GameManager.state["match_state"] == GameManager.MatchState.SCOREBOARD, 20.0, "pas de scoreboard"):
		return
	await _wait_scene(ROOM_SCENE)
	if _finished:
		return
	if GameManager.state["scores"].get(str(new_id), -1) != POINTS:
		_finish(false, "scoreboard : le client devait garder %d pts (%s)" % [POINTS, GameManager.state["scores"]])
		return
	_step("fin du tour : client toujours a %d" % POINTS)
	await _wait(1.5)
	GameManager.request_next_round()
	await _wait_scene(GAME_SCENE)
	if _finished:
		return
	_step("tour suivant")
	await _wait(5.0)  # the client finishes first
	_finish(true, " -> ".join(_steps))


func _other_id() -> int:
	for peer_id in NetworkManager.players:
		if peer_id != 1:
			return peer_id
	return -1


# =======================================================================
# Client
# =======================================================================

func _run_client() -> void:
	if not await _connect_client():
		return
	# (The room may be current for less than a frame before the match starts.)
	await _wait_scene(GAME_SCENE)
	if _finished:
		return
	var old_id := multiplayer.get_unique_id()
	var old_room := int(NetworkManager.players[old_id]["room"])
	if not await _until(func(): return GameManager.state["scores"].get(str(old_id), -1) == POINTS, 15.0, "pas de points recus"):
		return
	_step("en jeu avec %d pts (chambre %d)" % [POINTS, old_room])
	# The "crash": the connection closes, nothing is left of the session.
	NetworkManager.leave_session("Connexion perdue (test).")
	await _wait_scene(MENU_SCENE)
	if _finished:
		return
	if NetworkManager.in_session():
		_finish(false, "toujours en session apres la coupure")
		return
	_step("coupure -> menu")
	await _wait(1.5)
	if not await _connect_client():
		return
	await _wait_scene(ROOM_SCENE)
	if _finished:
		return
	var me := multiplayer.get_unique_id()
	if me == old_id:
		_finish(false, "meme id qu'avant : le test ne prouve rien")
		return
	if not await _until(func(): return GameManager.state["match_state"] == GameManager.MatchState.GAME_ROUND \
			and GameManager.state["scores"].get(str(me), -1) == POINTS, 10.0, "etat du match non recu / score non rendu"):
		return
	if GameManager.state["scores"].has(str(old_id)):
		_finish(false, "l'ancien id est encore dans les scores : %s" % [GameManager.state["scores"]])
		return
	if not await _until(func(): return NetworkManager.players.has(me), 5.0, "pas dans la liste des joueurs"):
		return
	if int(NetworkManager.players[me]["room"]) != old_room:
		_finish(false, "chambre %s au lieu de %d" % [NetworkManager.players[me]["room"], old_room])
		return
	var player := await _room_player()
	if player == null:
		return
	if not await _until(func(): return player._game_ui.is_waiting_for_round() and player._game_ui.visible, 6.0, "pas de panneau « partie en cours »"):
		return
	_step("revenu : %d pts, chambre %d, panneau d'attente" % [POINTS, old_room])
	if not await _until(func(): return GameManager.state["match_state"] == GameManager.MatchState.SCOREBOARD, 30.0, "pas de scoreboard"):
		return
	await _wait(0.5)
	var scene := get_tree().current_scene
	if scene == null or scene.scene_file_path != ROOM_SCENE or GameManager.state["scores"].get(str(me), -1) != POINTS:
		_finish(false, "scoreboard : scene / score inattendus (%s)" % [GameManager.state["scores"]])
		return
	_step("scoreboard : toujours %d pts" % POINTS)
	await _wait_scene(GAME_SCENE)
	if _finished:
		return
	await _wait(1.0)
	if GameManager.state["match_state"] != GameManager.MatchState.GAME_ROUND or int(GameManager.state["current_round"]) != 2:
		_finish(false, "tour suivant : etat %s" % [GameManager.state])
		return
	_step("entre dans le tour suivant avec les autres")
	_finish(true, " -> ".join(_steps))


func _connect_client() -> bool:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client("127.0.0.1", PORT)
	if err != OK:
		_finish(false, "create_client: %s" % error_string(err))
		return false
	NetworkManager.local_player_name = "Client"
	NetworkManager.use_peer(peer)
	await multiplayer.connected_to_server
	get_tree().change_scene_to_file(ROOM_SCENE)
	return true


# =======================================================================
# Helpers
# =======================================================================

func _until(condition: Callable, seconds: float, problem: String) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if _finished:
			return false
		if condition.call():
			return true
		await get_tree().process_frame
	_finish(false, "%s (etapes %s)" % [problem, _steps])
	return false


func _room_player() -> Node:
	for i in 300:
		var scene := get_tree().current_scene
		if scene and scene.scene_file_path == ROOM_SCENE and scene.has_node("Player"):
			return scene.get_node("Player")
		await get_tree().process_frame
	_finish(false, "pas de joueur dans room.tscn")
	return null


func _wait_scene(path: String) -> void:
	var deadline := Time.get_ticks_msec() + 40000
	while Time.get_ticks_msec() < deadline and not _finished:
		var scene := get_tree().current_scene
		if scene and scene.scene_file_path == path:
			for i in 5:
				await get_tree().process_frame
			return
		await get_tree().process_frame
	_finish(false, "scene %s jamais chargee (etapes %s)" % [path, _steps])


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _step(text: String) -> void:
	_steps.append(text)
	print("[reconnect_test %s] %s" % [_role, text])


func _finish(ok: bool, reason: String) -> void:
	if _finished:
		return
	_finished = true
	print("%s: %s role=%s %s" % [RESULT_MARKER, "OK" if ok else "FAIL", _role, reason])
	await get_tree().create_timer(0.5).timeout
	get_tree().quit(0 if ok else 1)
