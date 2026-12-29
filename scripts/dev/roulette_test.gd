extends Node
## Dev-only: one side of the two-process "La roulette russe" test, run by
## scripts/dev/test_roulette.sh (localhost ENet, like pair_impair_test.gd —
## EOS can't connect two instances on one Windows profile, CLAUDE.md §2):
##
##     godot --headless --path . res://scripts/dev/roulette_test.tscn -- --role=host
##     godot --headless --path . res://scripts/dev/roulette_test.tscn -- --role=client
##
## Scenario: the client calls the host from the lobby, the host answers,
## then the host starts a match with Game_E only:
##   1. entering the game the call is CUT; both start in the hall, where the
##      HALL VOICE carries each one's test tone to the other (no call): each
##      measures the other's tone (host 440 Hz, client 660 Hz);
##   2. the host (server) loads the gun for the test: the client holds it,
##      the bullet in the 2nd chamber, and no "bullet" ever reaches the
##      client's state;
##   3. the client aims at the host's rat and presses E: a blank, the gun
##      goes to the host (20 %); the host presses R: the real one, the host
##      is dead — its rat falls on the client's screen, the host wakes up
##      in its room: the hall voice stops both ways;
##   4. the client (alive) calls the host (dead): refused;
##   5. scores {host: 0, client: 5}; back in the lobby the phone works
##      again: the client calls, the host answers, the client hangs up (G).
## Prints RESULT_MARKER.

const PORT := 28914
const TIMEOUT_SECONDS := 75.0
const SCENE := "res://scenes/minigame_roulette.tscn"
const RESULT_MARKER := "ROULETTE_TEST_RESULT"
const TONE_TOLERANCE := 0.05
const MEASURE_SECONDS := 2.0
const House := preload("res://scripts/house/house.gd")
const Roulette := preload("res://scripts/minigame_roulette.gd")

var _role := ""
var _finished := false
var _problems: Array[String] = []
var _notes: Array[String] = []
var _scene: Node
var _states: Array[String] = []
var _in_game := false
var _scored := false
var _hung_up := false
var _bullet_leaked := false
var _call_failed: Array = []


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
	CallManager.call_failed.connect(func(reason): _call_failed.append(reason))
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


var _called_in_lobby := false

func _on_roster_status_changed(peer_id: int, state: int) -> void:
	if _role != "client" or _called_in_lobby or peer_id != 1 or state != CallManager.State.IDLE:
		return
	_called_in_lobby = true
	_log("salon : appel de l'hote")
	CallManager.request_call(1)


func _on_local_state_changed(state: CallManager.State, other: int) -> void:
	_states.append(CallManager.State.keys()[state])
	_log("appel -> %s (%d)" % [_states[-1], other])
	if state == CallManager.State.IN_CALL and _role == "host" and not _in_game:
		await get_tree().create_timer(0.8).timeout
		_log("partie : La roulette russe")
		GameManager._state["selected_games"] = ["Game_E"]
		GameManager.request_start_match()
	elif state == CallManager.State.IN_CALL and _scored and _role == "client":
		await get_tree().create_timer(1.0).timeout
		_log("salon : raccroche (G)")
		_hung_up = true
		_press_key(KEY_G)
	elif state == CallManager.State.IN_CALL and _scored:
		_hung_up = true
	elif state == CallManager.State.IDLE and _hung_up:
		_finish_with_checks()


func _on_node_added(node: Node) -> void:
	if node.get_parent() == get_tree().root and node.scene_file_path == SCENE:
		_scene = node
		_in_game = true
		_scene.state_changed.connect(func(): _bullet_leaked = _bullet_leaked or _scene.state.has("bullet"))
		_run_game.call_deferred()


# =======================================================================
# In the hall
# =======================================================================

func _run_game() -> void:
	for i in 10:
		await get_tree().physics_frame
	var house: Node3D = _scene.house
	var player: CharacterBody3D = _scene.get_node("Player")
	var other := _other_id()
	_check(CallManager.local_state == CallManager.State.IDLE, "l'appel du salon n'a pas ete coupe")
	_check(House.zone_at(player.global_position) == House.HALL_ZONE and VoiceChannel.is_hall_active(), "pas dans le hall au depart")

	# 1. The hall voice: the other's tone, without any call.
	await get_tree().create_timer(MEASURE_SECONDS).timeout
	var hall: Dictionary = VoiceChannel.get_hall_stats()
	var heard: Dictionary = hall["peers"].get(other, {"rx": 0, "tone_hz": 0.0})
	var expected := 660.0 if _role == "host" else 440.0
	_check(heard["rx"] >= 40 and absf(heard["tone_hz"] / expected - 1.0) <= TONE_TOLERANCE,
		"voix du hall : %d paquets, %.1f Hz (attendu %d Hz)" % [heard["rx"], heard["tone_hz"], expected])
	_notes.append("voix du hall %d paquets a %.0f Hz" % [heard["rx"], heard["tone_hz"]])
	_check(CallManager.local_state == CallManager.State.IDLE, "un appel pendant la voix du hall")

	if _role == "host":
		await _host_game(house, other)
	else:
		await _client_game(house, player)


## The host loads the gun (client holds it, bullet in chamber 2), then waits
## for it to come back and shoots itself.
func _host_game(house: Node3D, client: int) -> void:
	_scene._g = {"holder": client, "shots": 0, "bullet": 1, "alive": [1, client], "dead": []}
	_scene._turn_left = Roulette.TURN_SECONDS
	_scene._broadcast_state()
	_log("pistolet charge : le client l'a, balle au 2e coup")
	var deadline := Time.get_ticks_msec() + 9000
	while not (_scene.state["holder"] == 1 and _scene.live_show_left() <= 0.0) and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	_check(_scene.state["holder"] == 1 and _scene.state["shots"] == 1 and not _scene.state["last"]["real"]
		and _scene.state["last"]["shooter"] == client and _scene.state["last"]["target"] == 1,
		"le tir du client sur moi : %s" % _scene.state["last"])
	_check(_scene._prob_label.text == "20 %", "chance affichee '%s' apres un blanc" % _scene._prob_label.text)
	var rx_before: int = VoiceChannel.get_hall_stats()["peers"].get(client, {"rx": 0})["rx"]
	_log("R : sur moi")
	_press_key(KEY_R)
	await get_tree().create_timer(Roulette.TELEPORT_DELAY + 0.6).timeout
	_check(_scene.state["dead"] == [1], "pas mort apres R (%s)" % [_scene.state["dead"]])
	var player: Node3D = _scene.get_node("Player")
	_check(House.zone_at(player.global_position) == 1 and not VoiceChannel.is_hall_active(), "mort, pas dans ma chambre")
	var rx_dead: int = VoiceChannel.get_hall_stats()["peers"].get(client, {"rx": 0})["rx"]
	await get_tree().create_timer(1.0).timeout
	var rx_after: int = VoiceChannel.get_hall_stats()["peers"].get(client, {"rx": 0})["rx"]
	_check(rx_after == rx_dead and rx_dead > rx_before, "mort dans ma chambre, j'entends encore le hall (%d -> %d)" % [rx_dead, rx_after])
	_notes.append("mort : voix du hall coupee")


## The client aims at the host's rat and shoots: a blank.
func _client_game(house: Node3D, player: CharacterBody3D) -> void:
	var deadline := Time.get_ticks_msec() + 6000
	while not _scene.is_holder() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	_check(_scene.is_holder() and _scene._prob_label.text == "17 %", "pas le pistolet (%s, '%s')" % [_scene.state["holder"], _scene._prob_label.text])
	var rat: Node3D = house.avatars.avatars[1]
	var host_pos := rat.global_position
	var me := player.global_position
	await _aim(player, me, host_pos + Vector3(0, 1.0, 0))
	await get_tree().process_frame
	var prompt: String = _scene._hint_label.text
	_check(prompt.contains("tirer sur Hote"), "invite sur le rat de l'hote '%s'" % prompt)
	_log("E : sur l'hote")
	_press_key(KEY_E)
	deadline = Time.get_ticks_msec() + 4000
	while _scene.state["shots"] == 0 and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	_check(_scene.state["holder"] == 1 and not _scene.state["last"]["real"], "mon tir : %s" % _scene.state["last"])
	# The host shoots itself: its rat falls here, its hall voice stops.
	deadline = Time.get_ticks_msec() + 15000
	while _scene.state["dead"].is_empty() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	await get_tree().process_frame
	_check(_scene.state["dead"] == [1] and rat.dead, "l'hote n'est pas mort chez moi (%s, rat %s)" % [_scene.state["dead"], rat.dead])
	await get_tree().create_timer(Roulette.TELEPORT_DELAY + 1.0).timeout
	var rx_a: int = VoiceChannel.get_hall_stats()["peers"].get(1, {"rx": 0})["rx"]
	await get_tree().create_timer(1.0).timeout
	var rx_b: int = VoiceChannel.get_hall_stats()["peers"].get(1, {"rx": 0})["rx"]
	_check(rx_a == rx_b, "j'entends encore l'hote mort (%d -> %d)" % [rx_a, rx_b])
	# Alive, I can't call a dead player.
	_call_failed.clear()
	CallManager.request_call(1)
	await get_tree().create_timer(0.5).timeout
	_check(_call_failed.size() == 1 and str(_call_failed[0]).contains("morts") and CallManager.local_state == CallManager.State.IDLE,
		"appel d'un vivant vers un mort : %s" % [_call_failed])
	_notes.append("tir sur l'hote = blanc, l'hote tombe, appel refuse")


func _on_match_state_changed() -> void:
	if GameManager.state["match_state"] != GameManager.MatchState.SCOREBOARD or _scored:
		return
	_scored = true
	Engine.time_scale = 1.0
	var client_id := _other_id() if _role == "host" else multiplayer.get_unique_id()
	var expected := {"1": 0, str(client_id): Roulette.WIN_POINTS}
	var got := {}
	for id in GameManager.state["last_round_scores"]:
		got[str(id)] = int(GameManager.state["last_round_scores"][id])
	_check(got == expected, "scores %s, attendu %s" % [got, expected])
	_notes.append("scores %s" % got)
	_check(not _bullet_leaked, "la balle est arrivee dans l'etat synchronise")
	if _role == "client":
		await get_tree().create_timer(1.5).timeout
		_log("salon : appel de l'hote")
		CallManager.request_call(1)


# =======================================================================
# Helpers
# =======================================================================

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
	var expected := ["RINGING", "IN_CALL", "IDLE", "RINGING", "IN_CALL", "IDLE"] if _role == "host" \
		else ["CALLING", "IN_CALL", "IDLE", "CALLING", "IN_CALL", "IDLE"]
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
	print("[roulette_test %s] %s" % [_role, msg])
