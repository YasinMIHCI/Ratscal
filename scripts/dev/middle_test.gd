extends Node
## Dev-only: one side of the two-process "Le nombre du milieu" test, run by
## scripts/dev/test_middle.sh (localhost ENet, like pair_impair_test.gd):
##
##     godot --headless --path . res://scripts/dev/middle_test.tscn -- --role=host
##     godot --headless --path . res://scripts/dev/middle_test.tscn -- --role=client
##
## The client calls the host from the lobby, the host answers, then a match
## with Game_H only, two rounds (the call holds the whole time):
##   1. the host gives 10, the client types "-2,5" (over the network, kept
##      exactly): with two numbers both are as close to the average: +3 / +3;
##   2. the host gives 10, the client nothing; as soon as the server says
##      0:00 the client sends 10 straight to the server: refused: 3 / 0.
## Before each 0:00 no state the client receives holds anyone's number.
## Back in the lobby the client hangs up (G). Prints RESULT_MARKER.

const PORT := 28917
const TIMEOUT_SECONDS := 80.0
const SCENE := "res://scenes/minigame_middle.tscn"
const RESULT_MARKER := "MIDDLE_TEST_RESULT"
const Middle := preload("res://scripts/minigame_middle.gd")

var _role := ""
var _finished := false
var _problems: Array[String] = []
var _notes: Array[String] = []
var _scene: Node
var _round := 0
var _scored: Array = []
var _states: Array[String] = []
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
	if state == CallManager.State.IN_CALL and _role == "host" and _round == 0:
		await get_tree().create_timer(0.8).timeout
		_log("partie : Le nombre du milieu x2")
		GameManager._state["selected_games"] = ["Game_H"]
		GameManager.request_start_match()
	elif state == CallManager.State.IDLE and _hung_up:
		_finish_with_checks()


func _on_node_added(node: Node) -> void:
	if node.get_parent() == get_tree().root and node.scene_file_path == SCENE:
		_scene = node
		_round += 1
		_scene.state_changed.connect(func():
			if not _scene.is_revealing() and (not _scene.state["numbers"].is_empty() or not _scene.state["points"].is_empty()):
				_leaked = true)
		_run_round.call_deferred(_round)


func _run_round(round_number: int) -> void:
	for i in 10:
		await get_tree().physics_frame
	if _rx_at_start < 0:
		_rx_at_start = VoiceChannel.get_stats()["rx_packets"]
	_check(CallManager.local_state == CallManager.State.IN_CALL, "manche %d : l'appel a ete coupe" % round_number)
	var other := _other_id()
	if _role == "host":
		_scene.submit_text("10")
		var deadline := Time.get_ticks_msec() + 6000
		if round_number == 1:
			while not _scene._numbers.has(other) and Time.get_ticks_msec() < deadline:
				await get_tree().process_frame
			_check(_scene._numbers.get(other) == -2.5, "manche 1 : nombre du client %s" % [_scene._numbers])
		else:
			await get_tree().create_timer(1.0).timeout
		_log("manche %d : vers 0:00 en accelere" % round_number)
		Engine.time_scale = 30.0
	else:
		if round_number == 1:
			_scene.submit_text("-2,5")
			var deadline := Time.get_ticks_msec() + 4000
			while not _scene.has_number and Time.get_ticks_msec() < deadline:
				await get_tree().process_frame
		else:
			var deadline := Time.get_ticks_msec() + 15000
			while not _scene.is_revealing() and Time.get_ticks_msec() < deadline:
				await get_tree().process_frame
			_check(_scene.is_revealing(), "manche 2 : jamais vu 0:00")
			_log("manche 2 : 0:00 recu, nombre tardif direct")
			_scene._rpc_submit.rpc_id(1, 10.0)


func _on_match_state_changed() -> void:
	if GameManager.state["match_state"] != GameManager.MatchState.SCOREBOARD:
		return
	var round_number: int = GameManager.state["current_round"]
	if _scored.has(round_number):
		return
	_scored.append(round_number)
	Engine.time_scale = 1.0
	var client_id := _other_id() if _role == "host" else multiplayer.get_unique_id()
	var expected := {"1": Middle.POINTS, str(client_id): Middle.POINTS if round_number == 1 else 0}
	var got := {}
	for id in GameManager.state["last_round_scores"]:
		got[str(id)] = int(GameManager.state["last_round_scores"][id])
	_check(got == expected, "manche %d : scores %s, attendu %s" % [round_number, got, expected])
	_notes.append("manche %d %s" % [round_number, got])
	_check(CallManager.local_state == CallManager.State.IN_CALL, "appel perdu a la manche %d" % round_number)
	if round_number == 1:
		if _role == "host":
			await get_tree().create_timer(1.0).timeout
			GameManager.request_next_round()
		return
	var rx: int = VoiceChannel.get_stats()["rx_packets"] - _rx_at_start
	_check(rx >= 150, "voix interrompue (%d paquets)" % rx)
	_notes.append("voix %d paquets" % rx)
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
	_check(_round == 2 and _scored.size() == 2, "%d manches, %d scores" % [_round, _scored.size()])
	_check(not _leaked, "des nombres sont arrives avant 0:00")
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
	print("[middle_test %s] %s" % [_role, msg])
