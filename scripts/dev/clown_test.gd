extends Node
## Dev-only: one side of the two-process "Le clown" test, run by
## scripts/dev/test_clown.sh (localhost ENet, like pair_impair_test.gd):
##
##     godot --headless --path . res://scripts/dev/clown_test.tscn -- --role=host
##     godot --headless --path . res://scripts/dev/clown_test.tscn -- --role=client
##
## Scenario: the client calls the host from the lobby, the host answers,
## then the host starts a match with Game_F only:
##   1. the call HOLDS (base rule), the voice keeps flowing;
##   2. the host (server) makes the client the odd clown for the test and
##      sends each one its look again: the client gets ITS look (6 parts,
##      worn by its mirror rat), and no state it receives before 0:00 says
##      who's odd or what anyone else wears;
##   3. the host names the client (right), the client names the host
##      (wrong, over the network: the server keeps it);
##   4. 0:00 (host at 30x): the client's late change (naming itself) is
##      refused; the reveal names the client; scores {host: 5, client: 0};
##   5. back in the lobby the client hangs up (G).
## Prints RESULT_MARKER.

const PORT := 28915
const TIMEOUT_SECONDS := 70.0
const SCENE := "res://scenes/minigame_clown.tscn"
const RESULT_MARKER := "CLOWN_TEST_RESULT"
const Clown := preload("res://scripts/minigame_clown.gd")

var _role := ""
var _finished := false
var _problems: Array[String] = []
var _notes: Array[String] = []
var _scene: Node
var _states: Array[String] = []
var _in_game := false
var _scored := false
var _hung_up := false
var _leaked := false
var _rx_at_start := -1


func _ready() -> void:
	for arg in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		if arg.begins_with("--role="):
			_role = arg.get_slice("=", 1)
	if _role != "host" and _role != "client":
		_finish(false, "usage: --role=host|client")
		return
	get_tree().current_scene = null
	get_tree().node_added.connect(_on_node_added)
	get_tree().create_timer(TIMEOUT_SECONDS, true, false, true).timeout.connect(func(): _finish(false, "timeout"))
	CallManager.local_state_changed.connect(_on_local_state_changed)
	CallManager.incoming_call.connect(func(_from): CallManager.accept_call())
	CallManager.roster_status_changed.connect(_on_roster_status_changed)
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
	_log("started")


func _disable_enet_throttle(peer_id: int) -> void:
	var enet := NetworkManager.raw_peer() as ENetMultiplayerPeer
	if enet and enet.get_peer(peer_id):
		enet.get_peer(peer_id).throttle_configure(5000, 2, 0)


var _called := false

func _on_roster_status_changed(peer_id: int, state: int) -> void:
	if _role != "client" or _called or peer_id != 1 or state != CallManager.State.IDLE:
		return
	_called = true
	CallManager.request_call(1)


func _on_local_state_changed(state: CallManager.State, _other: int) -> void:
	_states.append(CallManager.State.keys()[state])
	_log("appel -> %s" % _states[-1])
	if state == CallManager.State.IN_CALL and _role == "host" and not _in_game:
		await get_tree().create_timer(0.8).timeout
		_log("partie : Le clown")
		GameManager._state["selected_games"] = ["Game_F"]
		GameManager.request_start_match()
	elif state == CallManager.State.IDLE and _hung_up:
		_finish_with_checks()


func _on_node_added(node: Node) -> void:
	if node.get_parent() == get_tree().root and node.scene_file_path == SCENE:
		_scene = node
		_in_game = true
		_scene.state_changed.connect(func():
			if not _scene.is_revealing() and (_scene.state["odd"] != -1 or not _scene.state["base_look"].is_empty() or not _scene.state["odd_look"].is_empty()):
				_leaked = true)
		_run_game.call_deferred()


func _run_game() -> void:
	for i in 10:
		await get_tree().physics_frame
	_rx_at_start = VoiceChannel.get_stats()["rx_packets"]
	_check(CallManager.local_state == CallManager.State.IN_CALL, "l'appel du salon a ete coupe")
	var other := _other_id()
	if _role == "host":
		var looks: Dictionary = _scene._draw["looks"]
		var base: Dictionary = _scene._draw["base"]
		var odd_look: Dictionary = _scene._draw["odd_look"]
		_scene._draw["odd"] = other
		looks[other] = odd_look.duplicate()
		looks[1] = base.duplicate()
		_scene._send_private(1)
		_scene._send_private(other)
		_log("le client est l'intrus")
		await get_tree().create_timer(0.3).timeout
		_scene.choose(other)
		# Wait for the client's answer, then to 0:00 quickly.
		var deadline := Time.get_ticks_msec() + 8000
		while not _scene._answers.has(other) and Time.get_ticks_msec() < deadline:
			await get_tree().process_frame
		_check(_scene._answers.get(other) == 1 and _scene._answers.get(1) == other, "reponses gardees %s" % [_scene._answers])
		Engine.time_scale = 30.0
	else:
		var deadline := Time.get_ticks_msec() + 6000
		var saw_odd_look := false
		while Time.get_ticks_msec() < deadline:
			await get_tree().process_frame
			if _scene.my_look.size() == 6 and _scene.self_rat.outfit.costume == _scene.my_look:
				saw_odd_look = true
				if _scene.my_answer == -1:
					await get_tree().create_timer(0.6).timeout  # the host's resend comes in
					break
		_check(saw_odd_look, "ma tenue (6 parties, portee par mon rat du miroir) : %s" % [_scene.my_look])
		_scene.choose(1)
		deadline = Time.get_ticks_msec() + 4000
		while _scene.my_answer != 1 and Time.get_ticks_msec() < deadline:
			await get_tree().process_frame
		# As soon as the server says 0:00: change my answer (to myself).
		deadline = Time.get_ticks_msec() + 15000
		while not _scene.is_revealing() and Time.get_ticks_msec() < deadline:
			await get_tree().process_frame
		_check(_scene.is_revealing() and _scene.state["odd"] == multiplayer.get_unique_id(), "revelation : intrus %s" % _scene.state["odd"])
		_scene._rpc_answer.rpc_id(1, multiplayer.get_unique_id())
		_notes.append("ma tenue %s" % ", ".join(Clown.describe(_scene.my_look)))


func _on_match_state_changed() -> void:
	if GameManager.state["match_state"] != GameManager.MatchState.SCOREBOARD or _scored:
		return
	_scored = true
	Engine.time_scale = 1.0
	var client_id := _other_id() if _role == "host" else multiplayer.get_unique_id()
	var expected := {"1": Clown.WIN_POINTS, str(client_id): 0}
	var got := {}
	for id in GameManager.state["last_round_scores"]:
		got[str(id)] = int(GameManager.state["last_round_scores"][id])
	_check(got == expected, "scores %s, attendu %s" % [got, expected])
	_check(not _leaked, "l'intrus ou les tenues sont arrives avant 0:00")
	_check(CallManager.local_state == CallManager.State.IN_CALL, "appel perdu pendant le jeu")
	var rx: int = VoiceChannel.get_stats()["rx_packets"] - _rx_at_start
	_check(rx >= 100, "voix interrompue pendant le jeu (%d paquets)" % rx)
	_notes.append("scores %s ; voix pendant le jeu %d paquets" % [got, rx])
	if _role == "client":
		await get_tree().create_timer(1.0).timeout
		_hung_up = true
		_press_key(KEY_G)
	else:
		_hung_up = true


func _other_id() -> int:
	for id in NetworkManager.players:
		if id != multiplayer.get_unique_id():
			return id
	return -1


func _press_key(keycode: Key) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = keycode
		event.pressed = pressed
		Input.parse_input_event(event)


func _check(ok: bool, problem: String) -> void:
	if not ok:
		_problems.append(problem)
		_log("PROBLEME : " + problem)


func _finish_with_checks() -> void:
	var expected := ["RINGING", "IN_CALL", "IDLE"] if _role == "host" else ["CALLING", "IN_CALL", "IDLE"]
	_check(_states == expected, "etats d'appel %s, attendu %s" % [_states, expected])
	var summary := "%s ; appel %s" % [" ; ".join(_notes), _states]
	_finish(_problems.is_empty(), summary + ("" if _problems.is_empty() else " PROBLEMES: " + "; ".join(_problems)))


func _finish(ok: bool, reason: String) -> void:
	if _finished:
		return
	_finished = true
	Engine.time_scale = 1.0
	print("%s: %s role=%s %s" % [RESULT_MARKER, "OK" if ok else "FAIL", _role, reason])
	await get_tree().create_timer(1.5 if _role == "host" else 0.2).timeout
	get_tree().quit(0 if ok else 1)


func _log(msg: String) -> void:
	print("[clown_test %s] %s" % [_role, msg])
