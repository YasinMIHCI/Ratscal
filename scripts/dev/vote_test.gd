extends Node
## Dev-only: one side of the two-process "Le vote" test, run by
## scripts/dev/test_vote.sh (localhost ENet, like roulette_test.gd):
##
##     godot --headless --path . res://scripts/dev/vote_test.tscn -- --role=host
##     godot --headless --path . res://scripts/dev/vote_test.tscn -- --role=client
##
## The client calls the host from the lobby, the host answers, then a match
## with Game_I (benevolent) and Game_J (malicious), in whatever order the
## shuffle bag draws them. Everyone in the hall, the call holds.
##   - benevolent: the client aims at the host's rat + E: the host's rat
##     shows "1 vote" on the client's screen; host +2, client 0;
##   - malicious: the host aims at the client's rat + E ("1 vote" above it
##     on the host's screen); right after 0:00 the client sends a vote for
##     the host straight to the server: refused; client -2, host 0.
## Back in the lobby the client hangs up (G). Prints RESULT_MARKER.

const PORT := 28918
const TIMEOUT_SECONDS := 80.0
const SCENES := ["res://scenes/minigame_vote_good.tscn", "res://scenes/minigame_vote_bad.tscn"]
const RESULT_MARKER := "VOTE_TEST_RESULT"
const Vote := preload("res://scripts/minigame_vote.gd")

var _role := ""
var _finished := false
var _problems: Array[String] = []
var _notes: Array[String] = []
var _scene: Node
var _rounds := 0
var _scored: Array = []
var _states: Array[String] = []
var _hung_up := false
var _started := false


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
	if state == CallManager.State.IN_CALL and _role == "host" and not _started:
		_started = true
		await get_tree().create_timer(0.8).timeout
		GameManager._state["selected_games"] = ["Game_I", "Game_J"]
		GameManager.request_start_match()
	elif state == CallManager.State.IDLE and _hung_up:
		_finish_with_checks()


func _on_node_added(node: Node) -> void:
	if node.get_parent() == get_tree().root and node.scene_file_path in SCENES:
		_scene = node
		_rounds += 1
		_run_round.call_deferred()


func _run_round() -> void:
	for i in 12:
		await get_tree().physics_frame
	var bad: bool = _scene.malicious
	var other := _other_id()
	_check(CallManager.local_state == CallManager.State.IN_CALL, "appel coupe")
	var voter := (_role == "client") if not bad else (_role == "host")
	if voter:
		await get_tree().create_timer(0.8).timeout  # the other one's rat has its first poses
		var rat: Node3D = _scene.house.avatars.avatars[other]
		var player: CharacterBody3D = _scene.get_node("Player")
		await _aim(player, player.global_position, rat.global_position + Vector3(0, 1.0, 0))
		await get_tree().process_frame
		_check(_scene._hint_label.text.contains("voter pour"), "%s : invite '%s'" % ["mal" if bad else "bien", _scene._hint_label.text])
		_press_key(KEY_E)
		var deadline := Time.get_ticks_msec() + 4000
		while _scene.my_vote != other and Time.get_ticks_msec() < deadline:
			await get_tree().process_frame
		await get_tree().process_frame
		_check(_scene.my_vote == other and rat.tag_text() == "1 vote", "%s : mon vote %d, compteur '%s'" % ["mal" if bad else "bien", _scene.my_vote, rat.tag_text()])
		_notes.append("%s : '1 vote' au-dessus de l'autre" % ("malveillant" if bad else "bienveillant"))
	if _role == "host":
		var deadline := Time.get_ticks_msec() + 6000
		while _scene._votes.is_empty() and Time.get_ticks_msec() < deadline:
			await get_tree().process_frame
		await get_tree().create_timer(0.3).timeout
		Engine.time_scale = 30.0
	elif bad:
		var deadline := Time.get_ticks_msec() + 15000
		while not _scene.is_over() and Time.get_ticks_msec() < deadline:
			await get_tree().process_frame
		_scene._rpc_vote.rpc_id(1, 1)


func _on_match_state_changed() -> void:
	if GameManager.state["match_state"] != GameManager.MatchState.SCOREBOARD:
		return
	var round_number: int = GameManager.state["current_round"]
	if _scored.has(round_number):
		return
	_scored.append(round_number)
	Engine.time_scale = 1.0
	var game_id: String = GameManager.state["current_game_id"]
	var client_id := _other_id() if _role == "host" else multiplayer.get_unique_id()
	var expected := {"1": Vote.POINTS, str(client_id): 0} if game_id == "Game_I" else {"1": 0, str(client_id): -Vote.POINTS}
	var got := {}
	for id in GameManager.state["last_round_scores"]:
		got[str(id)] = int(GameManager.state["last_round_scores"][id])
	_check(got == expected, "%s : scores %s, attendu %s" % [game_id, got, expected])
	_notes.append("%s %s" % [game_id, got])
	if round_number == 1:
		if _role == "host":
			await get_tree().create_timer(1.0).timeout
			GameManager.request_next_round()
		return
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


func _check(ok: bool, problem: String) -> void:
	if not ok:
		_problems.append(problem)
		_log("PROBLEME : " + problem)


func _finish_with_checks() -> void:
	var expected := ["RINGING", "IN_CALL", "IDLE"] if _role == "host" else ["CALLING", "IN_CALL", "IDLE"]
	_check(_states == expected, "etats d'appel %s, attendu %s" % [_states, expected])
	_check(_rounds == 2 and _scored.size() == 2, "%d manches, %d scores" % [_rounds, _scored.size()])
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
	print("[vote_test %s] %s" % [_role, msg])
