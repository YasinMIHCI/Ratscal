extends Node
## Dev-only: one side of the two-process "La radio" test, run by
## scripts/dev/test_radio.sh (localhost ENet, like pair_impair_test.gd —
## EOS can't connect two instances on one Windows profile, CLAUDE.md §2):
##
##     godot --headless --path . res://scripts/dev/radio_test.tscn -- --role=host
##     godot --headless --path . res://scripts/dev/radio_test.tscn -- --role=client
##
## Scenario: the client calls the host from the lobby, the host answers
## (IN_CALL, test tones), then the host starts a match with Game_D only:
##   1. entering the game, that call is CUT (both IDLE);
##   2. each gets its secret room (2 players: the other one's lobby room),
##      the phone turns anonymous: from then on every id this client gets
##      about a line (roster, incoming / connected call, voice packets) is
##      an anonymous one — never a peer id; the synced state never holds
##      the secret table before 0:00;
##   3. the client calls the other room through the anonymous phone, the
##      host answers: the voice flows, DISGUISED by the speaker — the tone
##      each side measures is the other's test tone times the other room's
##      pitch (Radio.disguise_for);
##   4. the client puts the host behind the host's room (right), the host
##      answers nothing; 0:00 (host at 30x): +5 for the client, 0 for the
##      host;
##   5. the call made in the game holds through the reveal and back in the
##      room (relabeled to real ids when the anonymous mode ends, voice
##      still flowing); the client hangs up with G.
## Prints RESULT_MARKER.

const PORT := 28913
const TIMEOUT_SECONDS := 75.0
const SCENE := "res://scenes/minigame_radio.tscn"
const RESULT_MARKER := "RADIO_TEST_RESULT"
const TONE_TOLERANCE := 0.06  # measured / expected
const MEASURE_SECONDS := 3.0
const Radio := preload("res://scripts/minigame_radio.gd")

var _role := ""
var _finished := false
var _problems: Array[String] = []
var _notes: Array[String] = []
var _scene: Node
var _states: Array[String] = []
var _hung_up := false
var _scored := false
var _in_game := false
## Every id this client was told about while the phone was anonymous.
var _ids_seen: Array = []
var _secret_leaked := false
var _relabeled_to := -1
var _game_call_connected := false
var _rx_after_relabel_start := -1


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
	CallManager.incoming_call.connect(_on_incoming_call)
	CallManager.call_connected.connect(func(other, _c): _seen(other))
	CallManager.roster_status_changed.connect(_on_roster_status_changed)
	CallManager.call_relabeled.connect(_on_relabeled)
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


## While the phone is anonymous, every id must be an anonymous one.
func _seen(id: int) -> void:
	if CallManager.anonymous:
		_ids_seen.append(id)


var _called_in_lobby := false

func _on_roster_status_changed(peer_id: int, state: int) -> void:
	_seen(peer_id)
	if _role != "client" or _called_in_lobby or CallManager.anonymous or peer_id != 1 or state != CallManager.State.IDLE:
		return
	_called_in_lobby = true
	_log("salon : appel de l'hote")
	CallManager.request_call(1)


func _on_incoming_call(from_peer_id: int) -> void:
	_seen(from_peer_id)
	CallManager.accept_call()


func _on_relabeled(other_id: int) -> void:
	_relabeled_to = other_id
	_rx_after_relabel_start = VoiceChannel.get_stats()["rx_packets"]
	_log("appel renomme -> %d" % other_id)


func _on_local_state_changed(state: CallManager.State, other: int) -> void:
	_seen(other)
	_states.append(CallManager.State.keys()[state])
	_log("appel -> %s (%d)" % [_states[-1], other])
	if state == CallManager.State.IN_CALL and _role == "host" and not _in_game:
		await get_tree().create_timer(0.8).timeout
		_log("partie : La radio")
		GameManager._state["selected_games"] = ["Game_D"]
		GameManager.request_start_match()
	elif state == CallManager.State.IN_CALL and _in_game:
		_game_call_connected = true
	elif state == CallManager.State.IDLE and _hung_up:
		_finish_with_checks()


func _on_node_added(node: Node) -> void:
	if node.get_parent() == get_tree().root and node.scene_file_path == SCENE:
		_scene = node
		_in_game = true
		_scene.state_changed.connect(_on_game_state)
		_run_game.call_deferred()


## No secret in any state this peer receives before 0:00.
func _on_game_state() -> void:
	if _scene.state["phase"] != Radio.PHASE_REVEAL and (not _scene.state["table"].is_empty() or not _scene.state["points"].is_empty()):
		_secret_leaked = true


# =======================================================================
# In the game
# =======================================================================

func _run_game() -> void:
	var deadline := Time.get_ticks_msec() + 5000
	while (_scene.my_room <= 0 or not CallManager.anonymous) and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	_check(CallManager.local_state == CallManager.State.IDLE, "l'appel du salon n'a pas ete coupe")
	var lobby_room := 1 if _role == "host" else 2
	_check(_scene.my_room == 3 - lobby_room, "chambre secrete %d (salon %d)" % [_scene.my_room, lobby_room])
	_check(CallManager.anonymous and CallManager.anon_self_id == CallManager.anon_id(_scene.my_room), "telephone pas anonyme")
	_check(is_equal_approx(VoiceChannel.get_disguise(), Radio.disguise_for(_scene.my_room)), "voix pas deguisee (x%.2f)" % VoiceChannel.get_disguise())
	_check(_scene.state["table"].is_empty(), "table secrete dans l'etat au depart")
	var other_room := lobby_room  # 2 players: the other one has my lobby room
	_notes.append("chambre secrete %d" % _scene.my_room)

	if _role == "client":
		# Call the other room through the anonymous roster.
		deadline = Time.get_ticks_msec() + 5000
		var target := CallManager.anon_id(other_room)
		while not CallManager.roster_states.has(target) and Time.get_ticks_msec() < deadline:
			await get_tree().process_frame
		_check(CallManager.roster_states.has(target), "chambre %d absente du telephone anonyme %s" % [other_room, CallManager.roster_states.keys()])
		_log("appel de la chambre %d" % other_room)
		CallManager.request_call(target)
		# The answer: the host is behind its secret room (= my lobby room).
		_scene.submit_answers({other_room: 1})

	# Both: once in the call, measure the other's (disguised) tone.
	deadline = Time.get_ticks_msec() + 8000
	while not _game_call_connected and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	_check(_game_call_connected, "pas d'appel pendant le jeu")
	_check(CallManager.is_anon_id(CallManager.local_with) and CallManager.anon_room(CallManager.local_with) == other_room,
		"en ligne avec %d, attendu la chambre %d" % [CallManager.local_with, other_room])
	await get_tree().create_timer(MEASURE_SECONDS).timeout
	var stats := VoiceChannel.get_stats()
	var other_tone := 440.0 if _role == "client" else 660.0
	var expected := other_tone * Radio.disguise_for(other_room)
	var measured: float = stats["tone_hz"]
	_check(absf(measured / expected - 1.0) <= TONE_TOLERANCE, "voix recue %.1f Hz, attendu %.1f Hz (%d Hz x%.2f)" % [measured, expected, other_tone, Radio.disguise_for(other_room)])
	_check(absf(measured / other_tone - 1.0) > 0.1, "voix recue non modifiee (%.1f Hz)" % measured)
	_check(CallManager.is_anon_id(VoiceChannel._remote_peer_id), "la voix arrive sous un peer id (%d)" % VoiceChannel._remote_peer_id)
	_notes.append("voix recue %.0f Hz (%d x%.2f), %d paquets" % [measured, other_tone, Radio.disguise_for(other_room), stats["rx_packets"]])

	if _role == "host":
		deadline = Time.get_ticks_msec() + 4000
		var client_id := _other_id()
		while _scene._answers.get(client_id, {}).is_empty() and Time.get_ticks_msec() < deadline:
			await get_tree().process_frame
		_check(_scene._answers.get(client_id, {}) == {_scene.my_room: 1}, "reponse du client %s" % [_scene._answers.get(client_id)])
		_log("vers 0:00 en accelere")
		Engine.time_scale = 30.0
	else:
		_check(_scene.my_answers == {other_room: 1}, "ma reponse gardee par le serveur %s" % [_scene.my_answers])


func _on_match_state_changed() -> void:
	if GameManager.state["match_state"] != GameManager.MatchState.SCOREBOARD or _scored:
		return
	_scored = true
	Engine.time_scale = 1.0
	var client_id := _other_id() if _role == "host" else multiplayer.get_unique_id()
	var expected := {"1": 0, str(client_id): Radio.WIN_POINTS}
	var got := {}
	for id in GameManager.state["last_round_scores"]:
		got[str(id)] = int(GameManager.state["last_round_scores"][id])
	_check(got == expected, "scores %s, attendu %s" % [got, expected])
	_notes.append("scores %s" % got)
	await get_tree().create_timer(1.5).timeout
	# Back in the room: the call made in the game still holds, under real ids.
	_check(CallManager.local_state == CallManager.State.IN_CALL, "appel perdu a la fin du jeu")
	_check(not CallManager.anonymous, "telephone encore anonyme au salon")
	var other_real := _other_id() if _role == "host" else 1
	_check(_relabeled_to == other_real and CallManager.local_with == other_real, "appel pas renomme (%d / %d, attendu %d)" % [_relabeled_to, CallManager.local_with, other_real])
	var rx_after: int = VoiceChannel.get_stats()["rx_packets"] - _rx_after_relabel_start
	_check(_rx_after_relabel_start >= 0 and rx_after >= 30, "voix arretee apres la fin de l'anonymat (%d paquets)" % rx_after)
	_check(is_equal_approx(VoiceChannel.get_disguise(), 1.0), "voix encore deguisee au salon")
	_notes.append("appel tenu + renomme, %d paquets apres" % rx_after)
	if _role == "client":
		_log("retour au salon, raccroche (G)")
		_hung_up = true
		_press_key(KEY_G)
	else:
		_hung_up = true


# =======================================================================
# Helpers
# =======================================================================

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
	var expected := ["RINGING", "IN_CALL", "IDLE", "RINGING", "IN_CALL", "IDLE"] if _role == "host" \
		else ["CALLING", "IN_CALL", "IDLE", "CALLING", "IN_CALL", "IDLE"]
	_check(_states == expected, "etats d'appel %s, attendu %s" % [_states, expected])
	_check(_scored, "pas de tableau des scores")
	_check(not _secret_leaked, "la table secrete est arrivee avant 0:00")
	var real := _ids_seen.filter(func(id): return id != -1 and not CallManager.is_anon_id(id))
	_check(not _ids_seen.is_empty() and real.is_empty(), "ids recus pendant l'anonymat : %s (peer ids : %s)" % [_ids_seen, real])
	_notes.append("%d ids recus en anonyme, tous anonymes" % _ids_seen.size())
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
	print("[radio_test %s] %s" % [_role, msg])
