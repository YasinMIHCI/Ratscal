extends Node
## Dev-only: one side of the two-process intro cinematic test, run by
## scripts/dev/test_intro.sh (localhost ENet through NetworkManager.use_peer,
## like the other tests — EOS can't connect two instances on one Windows
## profile, CLAUDE.md §2):
##
##     godot --headless --path . res://scripts/dev/intro_net_test.tscn -- --role=host
##     godot --headless --path . res://scripts/dev/intro_net_test.tscn -- --role=client
##
## The client calls the host, the host answers (IN_CALL, voice = test
## tones). Then:
##   1. The host starts a match with the intro on: both enter INTRO and the
##      cinematic's scene. The client holds the skip action: done, it sees
##      "En attente des autres joueurs... (1 / 2)"; the host doesn't skip:
##      the first round starts only when the host's cinematic ends (30 s).
##   2. The host ends that match by hand (to the lobby), sets a 6 s safety
##      limit and starts again; this time the HOST skips and the client
##      watches: the round starts at the limit, the client's cinematic is cut
##      mid-way.
## The call stays IN_CALL, voice flowing, through both intros; then the
## client hangs up. Prints RESULT_MARKER.

const PORT := 28950
const TIMEOUT_SECONDS := 85.0
const RESULT_MARKER := "INTRO_NET_TEST_RESULT"
const ROUND_SCENE := "res://scenes/minigame_two_buttons.tscn"
const SAFETY_SECONDS := 6.0
const MIN_RX_PER_SECOND := 20.0  # voice packets received during an intro (~50/s sent)

var _role := ""
var _finished := false
var _problems: Array[String] = []
var _notes: Array[String] = []
var _states: Array[String] = []
var _intro_count := 0
var _hung_up := false
var _called := false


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


## Same reason as call_test.gd: ENet's throttle drops unreliable packets on
## RTT jumps; the game runs on EOS P2P, which has no such throttle.
func _disable_enet_throttle(peer_id: int) -> void:
	var enet := NetworkManager.raw_peer() as ENetMultiplayerPeer
	if enet and enet.get_peer(peer_id):
		enet.get_peer(peer_id).throttle_configure(5000, 2, 0)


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
		_start_match(GameManager.INTRO_SECONDS + GameManager.INTRO_MARGIN_SECONDS)
	elif state == CallManager.State.IDLE:
		_check(_hung_up, "l'appel a coupe pendant le test (%s)" % [_states])
		_finish_with_checks()


func _start_match(safety: float) -> void:
	_log("partie, cinematique ON (limite %.0f s)" % safety)
	GameManager.intro_safety_seconds = safety
	GameManager._state["intro"] = true
	GameManager._state["selected_games"] = ["Game_A"]
	GameManager.request_start_match()


func _on_node_added(node: Node) -> void:
	if node.get_parent() != get_tree().root:
		return
	if node.scene_file_path == GameManager.INTRO_SCENE:
		_intro_count += 1
		(_phase_one if _intro_count == 1 else _phase_two).call_deferred(node)


# =======================================================================
# 1. The client skips, the host watches to the end
# =======================================================================

func _phase_one(intro: Node) -> void:
	_check(GameManager.state["match_state"] == GameManager.MatchState.INTRO, "pas en INTRO a l'arrivee dans la cinematique (%d)" % GameManager.state["match_state"])
	var rx0: int = VoiceChannel.get_stats()["rx_packets"]
	var t0 := Time.get_ticks_msec()
	if _role == "client":
		await _wait(1.5)
		_check(not intro.done, "la cinematique s'est finie toute seule")
		await _hold_skip()
		_check(intro.done and intro.skipped, "maintenir n'a pas passe la cinematique")
		# The host counts the vote: a busy PC may take more than a second.
		for i in 25:
			await _wait(0.2)
			if intro._wait_label.text.contains("(1 / 2)"):
				break
		var text: String = intro._wait_label.text
		_check(intro._wait_label.visible and text.contains("(1 / 2)"), "attente : '%s'" % text)
		_notes.append("passee a %.1f s, '%s'" % [intro.elapsed, text])
		var waited := Time.get_ticks_msec()
		await _wait_scene(ROUND_SCENE)
		var wait_s := (Time.get_ticks_msec() - waited) / 1000.0
		_check(wait_s > 20.0, "le tour a commence %.1f s apres mon passage (l'hote regardait encore)" % wait_s)
		_notes.append("tour %.1f s apres (fin de l'hote)" % wait_s)
	else:
		var seen_client_done := -1.0
		var host_done := [-1.0]
		var round_at := -1.0
		intro.finished.connect(func(skipped):
			host_done[0] = (Time.get_ticks_msec() - t0) / 1000.0
			_check(not skipped, "l'hote a passe ?"))
		while round_at < 0.0:
			var now := (Time.get_ticks_msec() - t0) / 1000.0
			if seen_client_done < 0.0 and GameManager.state["intro_done"].has(_other_id()):
				seen_client_done = now
				_check(GameManager.state["match_state"] == GameManager.MatchState.INTRO, "le tour a commence quand le client a passe")
			if GameManager.state["match_state"] == GameManager.MatchState.GAME_ROUND:
				round_at = now
			await get_tree().process_frame
		var host_done_at: float = host_done[0]
		_check(seen_client_done > 0.0 and seen_client_done < 8.0, "passage du client vu a %.1f s" % seen_client_done)
		_check(host_done_at >= GameManager.INTRO_SECONDS - 0.5 and round_at >= host_done_at, "fin de l'hote %.1f s, tour %.1f s" % [host_done_at, round_at])
		_notes.append("client fini a %.1f s, hote a %.1f s, tour a %.1f s" % [seen_client_done, host_done_at, round_at])
		await _wait_scene(ROUND_SCENE)
	var seconds := (Time.get_ticks_msec() - t0) / 1000.0
	var rx: int = VoiceChannel.get_stats()["rx_packets"] - rx0
	_check(CallManager.local_state == CallManager.State.IN_CALL, "plus en appel apres la cinematique")
	_check(rx >= MIN_RX_PER_SECOND * seconds, "voix pendant la cinematique : %d paquets en %.0f s" % [rx, seconds])
	_notes.append("appel tenu, %d paquets de voix en %.0f s" % [rx, seconds])
	if _role == "host":
		# To the lobby by hand: the match's last round, its scoreboard, the
		# results, back.
		await _wait(1.0)
		GameManager._state["current_round"] = GameManager.TOTAL_ROUNDS
		GameManager.finish_round({})
		await _wait(0.8)
		GameManager.request_next_round()
		await _wait(0.8)
		GameManager.request_return_to_lobby()
		await _wait(1.5)
		_start_match(SAFETY_SECONDS)


# =======================================================================
# 2. The host skips, the client watches: the safety limit
# =======================================================================

func _phase_two(intro: Node) -> void:
	var rx0: int = VoiceChannel.get_stats()["rx_packets"]
	var t0 := Time.get_ticks_msec()
	var cut_at := -1.0
	if _role == "host":
		await _wait(0.8)
		await _hold_skip()
		_check(intro.done and intro.skipped, "l'hote n'a pas pu passer")
	while get_tree().current_scene == intro or not is_instance_valid(get_tree().current_scene):
		if is_instance_valid(intro) and not intro.done:
			cut_at = intro.elapsed
		await get_tree().process_frame
	await _wait_scene(ROUND_SCENE)
	var after := (Time.get_ticks_msec() - t0) / 1000.0
	_check(after > SAFETY_SECONDS - 1.5 and after < SAFETY_SECONDS + 3.0, "limite de securite : tour apres %.1f s (limite %.0f s)" % [after, SAFETY_SECONDS])
	if _role == "client":
		_check(cut_at > 3.0 and cut_at < GameManager.INTRO_SECONDS - 5.0, "ma cinematique n'a pas ete coupee en cours (%.1f s)" % cut_at)
		_notes.append("limite : coupee a %.1f s, tour %.1f s apres le debut" % [cut_at, after])
	else:
		_notes.append("limite : tour %.1f s apres le debut" % after)
	var seconds := (Time.get_ticks_msec() - t0) / 1000.0
	var rx: int = VoiceChannel.get_stats()["rx_packets"] - rx0
	_check(CallManager.local_state == CallManager.State.IN_CALL and rx >= MIN_RX_PER_SECOND * seconds, "appel / voix pendant la 2e cinematique : %d paquets" % rx)
	if _role == "client":
		await _wait(1.0)
		_log("raccroche")
		_hung_up = true
		CallManager.hang_up()
	else:
		_hung_up = true


# =======================================================================
# Helpers
# =======================================================================

func _hold_skip() -> void:
	Input.action_press("skip_cinematic")
	await _wait(1.25)
	Input.action_release("skip_cinematic")
	await get_tree().process_frame


func _other_id() -> int:
	for id in NetworkManager.players:
		if id != multiplayer.get_unique_id():
			return id
	return -1


func _wait_scene(path: String) -> void:
	var deadline := Time.get_ticks_msec() + 45000
	while Time.get_ticks_msec() < deadline:
		var scene := get_tree().current_scene
		if scene and scene.scene_file_path == path:
			return
		await get_tree().process_frame
	_check(false, "scene %s jamais chargee" % path)


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _check(ok: bool, problem: String) -> void:
	if not ok:
		_problems.append(problem)
		_log("PROBLEME : " + problem)


func _finish_with_checks() -> void:
	var expected := ["RINGING", "IN_CALL", "IDLE"] if _role == "host" else ["CALLING", "IN_CALL", "IDLE"]
	_check(_states == expected, "etats d'appel %s, attendu %s" % [_states, expected])
	_check(_intro_count == 2, "%d cinematiques au lieu de 2" % _intro_count)
	_finish(_problems.is_empty(), " ; ".join(_notes) + ("" if _problems.is_empty() else " PROBLEMES: " + "; ".join(_problems)))


func _finish(ok: bool, reason: String) -> void:
	if _finished:
		return
	_finished = true
	print("%s: %s role=%s %s" % [RESULT_MARKER, "OK" if ok else "FAIL", _role, reason])
	await get_tree().create_timer(1.5 if _role == "host" else 0.2).timeout
	get_tree().quit(0 if ok else 1)


func _log(msg: String) -> void:
	print("[intro_net_test %s] %s" % [_role, msg])
