extends Node
## Dev-only: one side of the two-process "Pair ou impair" test, run by
## scripts/dev/test_pair_impair.sh (localhost ENet, like house_test.gd —
## EOS can't connect two instances on one Windows profile, CLAUDE.md §2):
##
##     godot --headless --path . res://scripts/dev/pair_impair_test.tscn -- --role=host
##     godot --headless --path . res://scripts/dev/pair_impair_test.tscn -- --role=client
##
## Scenario: the client calls the host, the host answers (IN_CALL, voice
## flowing, test tone), then the host starts a match with Game_C only, so
## both rounds are "Pair ou impair":
##   1. both open their own door with E (the host's request goes through
##      call_local, the client's over the network): 2 doors, even, +2 each;
##   2. only the host opens: odd, -2 for the host, 0 for the client. Once
##      the server has said 0:00 (phase "counting"), the client sends the
##      open request for its door STRAIGHT to the server (bypassing the
##      UI): refused ("portes non autorisees"), its door stays shut, and the
##      score is still -2 / 0 (accepted, it would have been +2 / +2).
## Back in the room after round 2 the client hangs up with G: both IDLE.
## The call stays IN_CALL and voice keeps flowing the whole time. Prints
## RESULT_MARKER.

const PORT := 28912
const TIMEOUT_SECONDS := 60.0
const SCENE := "res://scenes/minigame_pair_impair.tscn"
const RESULT_MARKER := "PAIR_IMPAIR_TEST_RESULT"
const MIN_RX_IN_GAME := 150  # voice packets received across both rounds (~50/s)
const House := preload("res://scripts/house/house.gd")
const PairImpair := preload("res://scripts/minigame_pair_impair.gd")

var _role := ""
var _finished := false
var _problems: Array[String] = []
var _notes: Array[String] = []
var _scene: Node
var _round := 0  # "Pair ou impair" scenes entered
var _scored_rounds: Array = []  # rounds whose scoreboard was checked
var _states: Array[String] = []
var _rx_at_start := -1
var _rx_game := 0
var _hung_up := false
## Host: the server's refusals (house_doors.open_refused) in round 2.
var _refusals: Array = []
var _late_sent := false


func _ready() -> void:
	for arg in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		if arg.begins_with("--role="):
			_role = arg.get_slice("=", 1)
	if _role != "host" and _role != "client":
		_finish(false, "usage: --role=host|client")
		return
	get_tree().current_scene = null  # GameManager swaps scenes beside this node
	get_tree().node_added.connect(_on_node_added)
	get_tree().create_timer(TIMEOUT_SECONDS, true, false, true).timeout.connect(func(): _finish(false, "timeout"))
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
	_log("started")


## Same reason as call_test.gd: ENet's throttle drops unreliable packets on
## RTT jumps; the game runs on EOS P2P, which has no such throttle.
func _disable_enet_throttle(peer_id: int) -> void:
	var enet := NetworkManager.raw_peer() as ENetMultiplayerPeer
	if enet and enet.get_peer(peer_id):
		enet.get_peer(peer_id).throttle_configure(5000, 2, 0)


var _called := false

func _on_roster_status_changed(peer_id: int, state: int) -> void:
	if _called or peer_id != 1 or state != CallManager.State.IDLE:
		return
	_called = true
	_log("appel de l'hote")
	CallManager.request_call(1)


func _on_local_state_changed(state: CallManager.State, _other: int) -> void:
	_states.append(CallManager.State.keys()[state])
	_log("appel -> %s" % _states[-1])
	if state == CallManager.State.IN_CALL and _role == "host":
		await get_tree().create_timer(0.8).timeout
		_log("partie : Pair ou impair x2")
		GameManager._state["selected_games"] = ["Game_C"]
		GameManager.request_start_match()
	elif state == CallManager.State.IDLE and _hung_up:
		_finish_with_checks()


## Scoreboard after each round: the scores the server gave.
func _on_match_state_changed() -> void:
	if GameManager.state["match_state"] != GameManager.MatchState.SCOREBOARD:
		return
	var round_number: int = GameManager.state["current_round"]
	if _scored_rounds.has(round_number):
		return
	_scored_rounds.append(round_number)
	Engine.time_scale = 1.0
	var me := multiplayer.get_unique_id()
	var host_id := 1
	var client_id := _other_id() if _role == "host" else me
	var expected := {}
	if round_number == 1:
		expected = {str(host_id): 2, str(client_id): 2}
	else:
		expected = {str(host_id): -2, str(client_id): 0}
	var got := {}
	for id in GameManager.state["last_round_scores"]:
		got[str(id)] = int(GameManager.state["last_round_scores"][id])
	_check(got == expected, "manche %d : scores %s, attendu %s" % [round_number, got, expected])
	_notes.append("manche %d %s" % [round_number, got])
	_check(CallManager.local_state == CallManager.State.IN_CALL, "appel perdu a la fin de la manche %d" % round_number)
	if round_number == 1:
		if _role == "host":
			await get_tree().create_timer(1.0).timeout
			_log("manche suivante")
			GameManager.request_next_round()
		return
	_rx_game = VoiceChannel.get_stats()["rx_packets"] - _rx_at_start
	if _role == "client":
		await get_tree().create_timer(1.0).timeout
		_log("retour au salon, raccroche (G)")
		_hung_up = true
		_press_key(KEY_G)
	else:
		_hung_up = true


func _on_node_added(node: Node) -> void:
	if node.get_parent() == get_tree().root and node.scene_file_path == SCENE:
		_scene = node
		_round += 1
		_run_round.call_deferred(_round)


# =======================================================================
# In the house
# =======================================================================

func _run_round(round_number: int) -> void:
	for i in 10:
		await get_tree().physics_frame
	if _rx_at_start < 0:
		_rx_at_start = VoiceChannel.get_stats()["rx_packets"]
	var house: Node3D = _scene.house
	var player: CharacterBody3D = _scene.get_node("Player")
	var my_room := 1 if _role == "host" else 2
	_check(House.zone_at(player.global_position) == my_room, "manche %d : pas apparu dans ma chambre" % round_number)
	var rule: String = _scene.bubbles[my_room]._label.text
	_check(rule.contains("PAIR OU IMPAIR"), "manche %d : pas de regle dans la bulle ('%s')" % [round_number, rule])
	_check(not house.doors.is_room_open(1) and not house.doors.is_room_open(2), "manche %d : une porte deja ouverte au depart" % round_number)

	if round_number == 1 or _role == "host":
		await _open_my_door(house, player, my_room, round_number)
	if _role == "host":
		await _host_round(house, round_number)
	elif round_number == 2:
		await _client_late_request(house)


## Aims at my door like a player and presses E; waits for the server's
## broadcast (the host's own request goes through call_local).
func _open_my_door(house: Node3D, player: CharacterBody3D, room_number: int, round_number: int) -> void:
	var door: Node3D = house.door_nodes[room_number]
	var room := House.room_transform(room_number)
	await _aim(player, room * Vector3(2.0, 0, 1.0), door.leaf_body.get_child(0).global_position)
	var prompt: String = player._prompt_text_for(player._current_target())
	_check(prompt.contains("ouvrir"), "manche %d : invite de ma porte '%s'" % [round_number, prompt])
	_press_key(KEY_E)
	var deadline := Time.get_ticks_msec() + 3000
	while not house.doors.is_room_open(room_number) and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	_check(house.doors.is_room_open(room_number), "manche %d : E n'a pas ouvert ma porte" % round_number)


func _host_round(house: Node3D, round_number: int) -> void:
	var deadline := Time.get_ticks_msec() + 8000
	if round_number == 1:
		# Both doors open, then straight to the end.
		while not house.doors.is_room_open(2) and Time.get_ticks_msec() < deadline:
			await get_tree().process_frame
		_check(house.doors.is_room_open(2), "manche 1 : la porte du client ne s'est pas ouverte chez l'hote")
		_log("manche 1 : deux portes ouvertes, fin en accelere")
		Engine.time_scale = 30.0
		return
	# Round 2: only mine. To 0:00 quickly, then at normal speed while the
	# client's late request comes in.
	house.doors.open_refused.connect(func(sender, room, reason): _refusals.append([sender, room, reason]))
	await get_tree().create_timer(0.5).timeout
	_log("manche 2 : seule ma porte, vers 0:00 en accelere")
	Engine.time_scale = 30.0
	while _scene.state["phase"] != PairImpair.PHASE_COUNTING and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	Engine.time_scale = 1.0
	_check(not house.doors.allowed, "manche 2 : portes encore autorisees au decompte")
	deadline = Time.get_ticks_msec() + 4000
	while _refusals.is_empty() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	var client_id := _other_id()
	_check(_refusals.size() == 1 and _refusals[0] == [client_id, 2, "portes non autorisees"],
		"manche 2 : refus attendu pour la requete tardive du client, obtenu %s" % [_refusals])
	_check(not house.doors.is_room_open(2), "manche 2 : la porte du client s'est ouverte apres 0:00")
	_check(_scene.state["points"] == {1: -2, client_id: 0}, "manche 2 : points au decompte %s" % [_scene.state["points"]])
	_notes.append("requete tardive refusee (%s)" % (_refusals[0][2] if not _refusals.is_empty() else "?"))
	await get_tree().create_timer(1.0).timeout  # the client checks its door meanwhile
	Engine.time_scale = 30.0


## Round 2, client: as soon as the server says 0:00, my door's open request
## straight to the server.
func _client_late_request(house: Node3D) -> void:
	var deadline := Time.get_ticks_msec() + 15000
	while _scene.state["phase"] != PairImpair.PHASE_COUNTING and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	_check(_scene.state["phase"] == PairImpair.PHASE_COUNTING, "manche 2 : jamais vu 0:00")
	_log("manche 2 : 0:00 recu, requete d'ouverture directe")
	house.doors._rpc_request_open.rpc_id(1, 2)
	_late_sent = true
	await get_tree().create_timer(0.5).timeout  # the host waits 1 s after refusing it
	if not is_instance_valid(house):
		_check(false, "manche 2 : la manche s'est terminee avant la verification")
		return
	_check(not house.doors.is_room_open(2), "manche 2 : ma porte s'est ouverte apres 0:00")
	_check(_scene.state["points"].get(multiplayer.get_unique_id(), -99) == 0, "manche 2 : mes points au decompte %s" % [_scene.state["points"]])


# =======================================================================
# Helpers
# =======================================================================

## The other player's peer id (ENet gives clients random ids).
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
	_check(_round == 2, "%d manches Pair ou impair jouees au lieu de 2" % _round)
	_check(_scored_rounds.size() == 2, "scores vus pour les manches %s" % [_scored_rounds])
	if _role == "client":
		_check(_late_sent, "requete tardive jamais envoyee")
	_check(_rx_game >= MIN_RX_IN_GAME, "voix interrompue pendant les manches : %d paquets" % _rx_game)
	var summary := "%s ; voix pendant les manches %d paquets ; appel %s" % [" ; ".join(_notes), _rx_game, _states]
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
	print("[pair_impair_test %s] %s" % [_role, msg])
