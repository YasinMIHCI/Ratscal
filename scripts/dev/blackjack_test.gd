extends Node
## Dev-only: one side of the two-process "Le Black Jack du rat" test, run by
## scripts/dev/test_blackjack.sh (localhost ENet, like the other tests).
##
## The client calls the host, the host answers (IN_CALL, voice = test tones
## the whole game), the host starts a match with Game_L only, then deals
## known hands (host 10 + 6, client 9 + 8, next card a 5):
##   1. the client, in its hand sheet, offers its 8 to the host; the host
##      sees "Client vous propose son 8" and gives its 10 with its own sheet:
##      client 9 + 10 = 19, host 8 + 6 = 14 — each sees only its own hand,
##      no hand in the synced state;
##   2. the host draws (a 5: 19); both stand: the reveal comes at once,
##      19 = 19 -> {host 3, client 3}; back in the lobby the client hangs
##      up. Prints RESULT_MARKER.

const PORT := 28952
const TIMEOUT_SECONDS := 60.0
const SCENE := "res://scenes/minigame_blackjack.tscn"
const RESULT_MARKER := "BLACKJACK_TEST_RESULT"
const BJ := preload("res://scripts/minigame_blackjack.gd")

var _role := ""
var _finished := false
var _problems: Array[String] = []
var _notes: Array[String] = []
var _scene: Node
var _states: Array[String] = []
var _scored := false
var _hung_up := false
var _hands_leaked := false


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
		_log("partie : Le Black Jack du rat")
		GameManager._state["selected_games"] = ["Game_L"]
		GameManager.request_start_match()
	elif state == CallManager.State.IDLE:
		_check(_hung_up, "l'appel a coupe pendant le jeu")
		_finish_with_checks()


func _on_node_added(node: Node) -> void:
	if node.get_parent() == get_tree().root and node.scene_file_path == SCENE:
		_scene = node
		_scene.state_changed.connect(func(): _hands_leaked = _hands_leaked or (not _scene.is_revealing() and not _scene.state["hands"].is_empty()))
		_run_game.call_deferred()


func _run_game() -> void:
	for i in 10:
		await get_tree().physics_frame
	if _role == "host":
		await _host_game()
	else:
		await _client_game()


func _press(name: String) -> bool:
	_scene._redraw_sheet()
	var b: Button = _scene._sheet_box.find_child(name, true, false)
	if b == null or b.is_queued_for_deletion():
		await get_tree().process_frame
		b = _scene._sheet_box.find_child(name, true, false)
	if b == null:
		_check(false, "pas de bouton %s dans la feuille" % name)
		return false
	b.pressed.emit()
	return true


func _host_game() -> void:
	var client := _other_id()
	_scene._g["hands"] = {1: [10, 6], client: [9, 8]}
	_scene._g["deck"] = [3, 5]
	_scene._broadcast_state()
	_scene._send_private(1)
	_scene._send_private(client)
	_scene.open_sheet()
	_log("mains : hote 10 + 6, client 9 + 8")
	var deadline := Time.get_ticks_msec() + 15000
	while _scene.offer_in.is_empty() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	_check(int(_scene.offer_in.get("from", -1)) == client and int(_scene.offer_in.get("card", -1)) == 8, "proposition recue %s" % [_scene.offer_in])
	_check(_scene._hint_label.text.contains("propose"), "pas d'avis de proposition '%s'" % _scene._hint_label.text)
	await get_tree().process_frame
	await _press("Give0")  # my 10
	deadline = Time.get_ticks_msec() + 3000
	while _scene.my_hand != [8, 6] and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	_check(_scene.my_hand == [8, 6], "ma main apres l'echange %s" % [_scene.my_hand])
	_notes.append("proposition du client (son 8) recue, donne mon 10")
	await get_tree().process_frame
	await _press("Hit")
	deadline = Time.get_ticks_msec() + 3000
	while _scene.my_hand.size() < 3 and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	_check(_scene.my_hand == [8, 6, 5] and BJ.hand_total(_scene.my_hand) == 19, "TIRER : %s" % [_scene.my_hand])
	await get_tree().process_frame
	await _press("Stand")


func _client_game() -> void:
	var deadline := Time.get_ticks_msec() + 8000
	while _scene.my_hand != [9, 8] and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	_check(_scene.my_hand == [9, 8], "ma main de depart %s" % [_scene.my_hand])
	_scene.open_sheet()
	await get_tree().process_frame
	await _press("Card1")
	await get_tree().process_frame
	await _press("OfferTo1")
	deadline = Time.get_ticks_msec() + 15000
	while _scene.my_hand != [9, 10] and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	_check(_scene.my_hand == [9, 10], "ma main apres l'echange %s" % [_scene.my_hand])
	_notes.append("propose mon 8, recu le 10 de l'hote (19)")
	await get_tree().process_frame
	await _press("Stand")
	deadline = Time.get_ticks_msec() + 3000
	while _scene.my_status() != BJ.STOOD and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	_check(_scene.my_status() == BJ.STOOD, "RESTER : %s" % _scene.my_status())


func _on_match_state_changed() -> void:
	if GameManager.state["match_state"] != GameManager.MatchState.SCOREBOARD or _scored:
		return
	_scored = true
	var client_id := _other_id() if _role == "host" else multiplayer.get_unique_id()
	var expected := {"1": BJ.POINTS, str(client_id): BJ.POINTS}
	var got := {}
	for id in GameManager.state["last_round_scores"]:
		got[str(id)] = int(GameManager.state["last_round_scores"][id])
	_check(got == expected, "scores %s, attendu %s (19 = 19)" % [got, expected])
	_notes.append("scores %s" % got)
	_check(not _hands_leaked, "des mains dans l'etat synchronise avant la fin")
	_check(CallManager.local_state == CallManager.State.IN_CALL, "plus en appel apres le jeu")
	if _role == "client":
		await get_tree().create_timer(1.0).timeout
		_hung_up = true
		CallManager.hang_up()
	else:
		_hung_up = true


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
	print("[blackjack_test %s] %s" % [_role, msg])
