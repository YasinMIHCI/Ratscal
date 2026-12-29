extends Node
## Dev-only: one side of the two-process "Les chaises musicales" test, run
## by scripts/dev/test_chairs.sh (localhost ENet, like the other tests).
##
## The client calls the host, the host answers (IN_CALL, voice = test tones
## the whole game), the host starts a match with Game_M only: both in the
## hall, ONE chair. The music plays on both (the same track). The CLIENT
## walks the whole time (real collisions); the HOST stands still: past the
## still limit (shortened to 3 s) the server — watching the client's RAT
## move and its own player not — eliminates the host ("immobile"). Game
## over: {host 0, client +3}; the call held; back in the lobby the client
## hangs up. Prints RESULT_MARKER.

const PORT := 28953
const TIMEOUT_SECONDS := 60.0
const SCENE := "res://scenes/minigame_chairs.tscn"
const RESULT_MARKER := "CHAIRS_TEST_RESULT"
const Chairs := preload("res://scripts/minigame_chairs.gd")
const WALK_SPEED := 3.0

var _role := ""
var _finished := false
var _problems: Array[String] = []
var _notes: Array[String] = []
var _scene: Node
var _states: Array[String] = []
var _scored := false
var _hung_up := false
var _refusals: Array = []


func _ready() -> void:
	for arg in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		if arg.begins_with("--role="):
			_role = arg.get_slice("=", 1)
	if _role != "host" and _role != "client":
		_finish(false, "usage: --role=host|client")
		return
	get_tree().current_scene = null  # GameManager swaps scenes beside this node
	get_tree().node_added.connect(_on_node_added)
	get_tree().create_timer(TIMEOUT_SECONDS, true, false, true).timeout.connect(func(): _finish(false, "timeout (%s)" % " ; ".join(_notes + _problems)))
	CallManager.local_state_changed.connect(_on_local_state_changed)
	CallManager.incoming_call.connect(func(_from): CallManager.accept_call())
	GameManager.state_changed.connect(_on_match_state_changed)
	var peer := ENetMultiplayerPeer.new()
	multiplayer.peer_connected.connect(_disable_enet_throttle)
	if _role == "host":
		if peer.create_server(PORT, 2) != OK:
			_finish(false, "create_server")
			return
		NetworkManager.use_peer(peer)
		NetworkManager.is_server = true
		NetworkManager.local_player_name = "Hote"
		NetworkManager._register_player(1, "Hote")
		CallManager.start_session()
	else:
		if peer.create_client("127.0.0.1", PORT) != OK:
			_finish(false, "create_client")
			return
		NetworkManager.local_player_name = "Client"
		NetworkManager.use_peer(peer)
		CallManager.roster_status_changed.connect(_on_roster_status_changed)
	_log("demarre")


func _disable_enet_throttle(peer_id: int) -> void:
	var enet := NetworkManager.raw_peer() as ENetMultiplayerPeer
	if enet and enet.get_peer(peer_id):
		enet.get_peer(peer_id).throttle_configure(5000, 2, 0)


var _called := false

func _on_roster_status_changed(peer_id: int, state: int) -> void:
	if _called or peer_id != 1 or state != CallManager.State.IDLE:
		return
	_called = true
	CallManager.request_call(1)


func _on_local_state_changed(state: CallManager.State, _other: int) -> void:
	_states.append(CallManager.State.keys()[state])
	_log("appel -> %s" % _states[-1])
	if state == CallManager.State.IN_CALL and _role == "host":
		await get_tree().create_timer(0.8).timeout
		_log("partie : Les chaises musicales")
		GameManager._state["selected_games"] = ["Game_M"]
		GameManager.request_start_match()
	elif state == CallManager.State.IDLE:
		_check(_hung_up, "l'appel a coupe pendant le jeu")
		_finish_with_checks()


func _on_node_added(node: Node) -> void:
	if node.get_parent() == get_tree().root and node.scene_file_path == SCENE:
		_scene = node
		_scene.sit_refused.connect(func(r): _refusals.append(r))
		_run_game.call_deferred()


func _run_game() -> void:
	for i in 10:
		await get_tree().physics_frame
	if _role == "host":
		await _host_game()
	else:
		await _client_game()


func _wait_phase(phase: String, ms := 10000) -> void:
	var deadline := Time.get_ticks_msec() + ms
	while _scene.state["phase"] != phase and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	_check(_scene.state["phase"] == phase, "phase %s jamais atteinte (%s)" % [phase, _scene.state["phase"]])


func _host_game() -> void:
	_check(_scene.state["chairs"] == 1, "%d chaises pour 2" % _scene.state["chairs"])
	_scene.still_limit = 3.0
	_scene._phase_left = 0.0
	await _wait_phase(Chairs.PHASE_MUSIC)
	await get_tree().process_frame
	_check(_scene._music.playing, "pas de musique chez l'hote")
	_scene._music_left = 60.0  # long music: the still check decides
	await _wait_phase(Chairs.PHASE_END, 12000)
	var client := _other_id()
	_check(_scene.state["out"] == [1] and _scene.state["last_out"].get("why", "") == "immobile",
		"l'hote immobile pas elimine, ou le client elimine (%s, %s)" % [_scene.state["out"], _scene.state["last_out"]])
	_check(_scene.state["in"] == [client], "le client (qui marche) n'est pas reste en jeu (%s)" % [_scene.state["in"]])
	_notes.append("musique, l'hote immobile elimine, le client qui marche reste (vu par son rat)")


func _client_game() -> void:
	var player: CharacterBody3D = _scene.get_node("Player")
	await _wait_phase(Chairs.PHASE_MUSIC)
	await get_tree().process_frame
	_check(_scene._music.playing, "pas de musique chez le client")
	# Back and forth across the hall's middle until the game ends.
	var a := Vector3(-1.2, 0, 1.8)
	var b := Vector3(-1.2, 0, -1.8)
	var legs := 0
	while _scene.state["phase"] == Chairs.PHASE_MUSIC and legs < 20:
		await _walk(player, [a if legs % 2 == 0 else b])
		legs += 1
	_check(_scene.state["phase"] == Chairs.PHASE_END and _scene.state["out"] == [1], "fin : %s, elimines %s" % [_scene.state["phase"], _scene.state["out"]])
	_notes.append("marche pendant la musique (%d allers), l'hote elimine pour immobilite" % legs)


func _on_match_state_changed() -> void:
	if GameManager.state["match_state"] != GameManager.MatchState.SCOREBOARD or _scored:
		return
	_scored = true
	var client_id := _other_id() if _role == "host" else multiplayer.get_unique_id()
	var expected := {"1": 0, str(client_id): Chairs.WIN_BONUS}  # out before any round ended
	var got := {}
	for id in GameManager.state["last_round_scores"]:
		got[str(id)] = int(GameManager.state["last_round_scores"][id])
	_check(got == expected, "scores %s, attendu %s" % [got, expected])
	_notes.append("scores %s" % got)
	_check(CallManager.local_state == CallManager.State.IN_CALL, "plus en appel apres le jeu")
	if _role == "client":
		await get_tree().create_timer(1.0).timeout
		_hung_up = true
		CallManager.hang_up()
	else:
		_hung_up = true


func _walk(player: CharacterBody3D, points: Array) -> bool:
	for p in points:
		var deadline := Time.get_ticks_msec() + 4000
		while Time.get_ticks_msec() < deadline:
			await get_tree().physics_frame
			var to: Vector3 = p - player.global_position
			to.y = 0.0
			if to.length() < 0.08:
				break
			var dir := to.normalized()
			player.rotation.y = atan2(-dir.x, -dir.z)
			player.velocity = Vector3(dir.x, 0, dir.z) * minf(WALK_SPEED, to.length() * 30.0)
			player.move_and_slide()
		var left: Vector3 = p - player.global_position
		left.y = 0.0
		if left.length() > 0.15:
			_log("bloque a %s en allant vers %s" % [player.global_position, p])
			return false
	return true


func _aim(player: Node, stand_at: Vector3, target: Vector3) -> void:
	player.global_position = stand_at
	player.velocity = Vector3.ZERO
	var to_target := target - (stand_at + Vector3(0, 1.6, 0))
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


func _other_id() -> int:
	for id in NetworkManager.players:
		if id != multiplayer.get_unique_id():
			return id
	return -1


func _check(ok: bool, problem: String) -> void:
	if not ok:
		_problems.append(problem)
		_log("PROBLEME : " + problem)


func _finish_with_checks() -> void:
	var expected := ["RINGING", "IN_CALL", "IDLE"] if _role == "host" else ["CALLING", "IN_CALL", "IDLE"]
	_check(_states == expected, "etats d'appel %s, attendu %s" % [_states, expected])
	_finish(_problems.is_empty(), " ; ".join(_notes) + ("" if _problems.is_empty() else " PROBLEMES: " + "; ".join(_problems)))


func _finish(ok: bool, reason: String) -> void:
	if _finished:
		return
	_finished = true
	print("%s: %s role=%s %s" % [RESULT_MARKER, "OK" if ok else "FAIL", _role, reason])
	await get_tree().create_timer(1.5 if _role == "host" else 0.2).timeout
	get_tree().quit(0 if ok else 1)


func _log(msg: String) -> void:
	print("[chairs_test %s] %s" % [_role, msg])
