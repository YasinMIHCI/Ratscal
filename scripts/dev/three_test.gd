extends Node
## Dev-only: one side of a THREE-process test, run by scripts/dev/test_three.sh:
##
##     godot --headless --path . res://scripts/dev/three_test.tscn -- --role=host
##     godot --headless --path . res://scripts/dev/three_test.tscn -- --role=a ...
##     godot --headless --path . res://scripts/dev/three_test.tscn -- --role=b ...
##
## Localhost ENet wrapped in the game's FragmentingPeer (NetworkManager.
## use_peer), like the other two-instance tests. Covers what two instances
## can't, both found in a real 4-player match (2026-10-19):
##   1. CLIENT <-> CLIENT call: "A talks to B, B to C, but A not to C". A
##      calls B (two clients) with the call action (F) on B's side; the voice
##      goes A -> host -> B and back. Each side measures the other's test
##      tone (A 440 Hz, B 660 Hz) — the host relays, it isn't in the call.
##   2. A MATCH STATE BIGGER THAN EOS'S 1170-BYTE PACKET: the host broadcasts
##      FINAL_RESULTS with a 10-round history (the real one never reached
##      the clients: "the final scoreboard only showed for the host"). Both
##      clients must get it whole, through reassembled pieces.
##
## Prints RESULT_MARKER with what was observed, then quits.

const PORT := 28930
const TIMEOUT_SECONDS := 40.0
const MIN_RX_PACKETS := 120
const TONE_TOLERANCE_HZ := 10.0
const EOS_PACKET_LIMIT := 1170
const RESULT_MARKER := "THREE_TEST_RESULT"
const NAMES := {"host": "Host", "a": "Alice", "b": "Bob"}

var _role := ""
var _expect_tone_hz := 0.0
var _finished := false
var _called := false
var _states: Array[String] = []
var _big_sent := false
var _big_size := 0
var _final_ok := ""  # client: what the received final state looked like ("" = not yet)
var _hung_up := false


func _ready() -> void:
	for arg in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		if arg.begins_with("--role="):
			_role = arg.get_slice("=", 1)
		elif arg.begins_with("--expect-tone="):
			_expect_tone_hz = arg.get_slice("=", 1).to_float()
	if not NAMES.has(_role):
		_finish(false, "usage: --role=host|a|b")
		return
	get_tree().current_scene = null
	get_tree().create_timer(TIMEOUT_SECONDS, true, false, true).timeout.connect(func(): _finish(false, "timeout (%s)" % _summary()))
	CallManager.local_state_changed.connect(_on_local_state_changed)
	CallManager.call_failed.connect(func(reason): _finish(false, "call_failed: %s" % reason))
	GameManager.state_changed.connect(_on_match_state)

	var peer := ENetMultiplayerPeer.new()
	multiplayer.peer_connected.connect(_disable_enet_throttle)
	NetworkManager.local_player_name = NAMES[_role]
	if _role == "host":
		var err := peer.create_server(PORT, 3)
		if err != OK:
			_finish(false, "create_server: %s" % error_string(err))
			return
		NetworkManager.use_peer(peer)
		NetworkManager.is_server = true
		NetworkManager._register_player(1, NAMES[_role])
		CallManager.start_session()
		multiplayer.peer_disconnected.connect(func(_id): _check_host_done())
	else:
		var err := peer.create_client("127.0.0.1", PORT)
		if err != OK:
			_finish(false, "create_client: %s" % error_string(err))
			return
		NetworkManager.use_peer(peer)
		var phone := CanvasLayer.new()  # the real phone UI: F / G go through it
		phone.set_script(load("res://scripts/call_ui.gd"))
		add_child(phone)
		if _role == "a":
			CallManager.roster_status_changed.connect(func(_id, _st): _try_call())
		else:
			CallManager.incoming_call.connect(func(from_id): _log("appel entrant de %d -> F" % from_id); _press_key(KEY_F))
	_log("started")


func _disable_enet_throttle(peer_id: int) -> void:
	var enet := NetworkManager.raw_peer() as ENetMultiplayerPeer
	if enet and enet.get_peer(peer_id):
		enet.get_peer(peer_id).throttle_configure(5000, 2, 0)


func _process(_delta: float) -> void:
	if _finished:
		return
	if _role == "host":
		_host_tick()
	elif _states.has("IN_CALL") and not _hung_up and _final_ok != "" \
			and VoiceChannel.get_stats()["rx_packets"] >= MIN_RX_PACKETS and _role == "a":
		_hung_up = true
		_log("assez de voix + etat final recu -> G")
		_press_key(KEY_G)


# =======================================================================
# Host: relays the call, then broadcasts the big state
# =======================================================================

func _host_tick() -> void:
	if _big_sent:
		return
	var a := _peer_named("Alice")
	var b := _peer_named("Bob")
	if a == -1 or b == -1 or not CallManager.is_in_call_with(a, b):
		return
	if VoiceChannel.get_stats()["relayed"] < 100:
		return
	_big_sent = true
	var history: Array = []
	var game_ids: Array = GameManager.MINIGAME_SCENES.keys()
	for i in GameManager.TOTAL_ROUNDS:
		var scores := {}
		for peer_id in NetworkManager.players:
			scores[str(peer_id)] = (i * 7 + peer_id) % 9 - 3
		history.append({"round": i + 1, "game_id": game_ids[i % game_ids.size()], "scores": scores})
	var totals := {}
	var names := {}
	for peer_id in NetworkManager.players:
		totals[str(peer_id)] = 10 + peer_id % 5
		names[str(peer_id)] = NetworkManager.players[peer_id]["name"]
	GameManager._state["match_state"] = GameManager.MatchState.FINAL_RESULTS
	GameManager._state["current_round"] = GameManager.TOTAL_ROUNDS
	GameManager._state["history"] = history
	GameManager._state["scores"] = totals
	GameManager._state["names"] = names
	_big_size = var_to_bytes(GameManager._state).size()
	_log("etat FINAL_RESULTS diffuse : %d octets" % _big_size)
	GameManager._broadcast_state()


func _check_host_done() -> void:
	if _role != "host" or multiplayer.get_peers().size() > 0:
		return
	var stats := VoiceChannel.get_stats()
	var wrapper = multiplayer.multiplayer_peer
	var problems: Array[String] = []
	if not _big_sent:
		problems.append("etat final jamais diffuse")
	elif _big_size <= EOS_PACKET_LIMIT:
		problems.append("etat final de %d octets : ne teste pas la limite EOS" % _big_size)
	if wrapper.stats["split"] < 1:
		problems.append("aucun paquet decoupe")
	if stats["relayed"] < 2 * MIN_RX_PACKETS:
		problems.append("relais voix %d < %d" % [stats["relayed"], 2 * MIN_RX_PACKETS])
	if stats["relay_rejected"] > 4:
		problems.append("relais rejetes %d" % stats["relay_rejected"])
	_finish(problems.is_empty(), "etat=%d octets decoupes=%d morceaux=%d relayes=%d rejetes=%d%s" % [
		_big_size, wrapper.stats["split"], wrapper.stats["pieces"], stats["relayed"], stats["relay_rejected"],
		"" if problems.is_empty() else " PROBLEMES: " + "; ".join(problems)])


# =======================================================================
# Clients
# =======================================================================

func _try_call() -> void:
	if _called:
		return
	var b := _peer_named("Bob")
	if b == -1 or CallManager.roster_states.get(b, -1) != CallManager.State.IDLE:
		return
	_called = true
	_log("appel client -> client : Alice -> Bob (%d)" % b)
	CallManager.request_call(b)


func _on_match_state() -> void:
	if _role == "host" or GameManager.state["match_state"] != GameManager.MatchState.FINAL_RESULTS:
		return
	var history: Array = GameManager.state.get("history", [])
	_final_ok = "historique %d tours, %d noms, %d octets, morceaux reassembles %d" % [
		history.size(), GameManager.state.get("names", {}).size(), var_to_bytes(GameManager.state).size(),
		multiplayer.multiplayer_peer.stats["joined"]]
	_log("etat final recu : " + _final_ok)


func _on_local_state_changed(state: CallManager.State, other: int) -> void:
	_states.append(CallManager.State.keys()[state])
	_log("etat d'appel -> %s (%d)" % [_states[-1], other])
	if state == CallManager.State.IDLE and _states.has("IN_CALL") and _role != "host":
		_finish_client()


func _finish_client() -> void:
	var stats := VoiceChannel.get_stats()
	var problems: Array[String] = []
	var expected := ["CALLING", "IN_CALL", "IDLE"] if _role == "a" else ["RINGING", "IN_CALL", "IDLE"]
	if _states != expected:
		problems.append("etats %s, attendu %s" % [_states, expected])
	if stats["rx_packets"] < MIN_RX_PACKETS:
		problems.append("voix recue %d < %d paquets" % [stats["rx_packets"], MIN_RX_PACKETS])
	if absf(stats["tone_hz"] - _expect_tone_hz) > TONE_TOLERANCE_HZ:
		problems.append("tonalite recue %.1f Hz, attendu %d" % [stats["tone_hz"], _expect_tone_hz])
	var history: Array = GameManager.state.get("history", [])
	if GameManager.state["match_state"] != GameManager.MatchState.FINAL_RESULTS or history.size() != GameManager.TOTAL_ROUNDS \
			or GameManager.state.get("names", {}).size() != 3:
		problems.append("etat final non recu en entier (%s)" % (_final_ok if _final_ok != "" else "rien"))
	elif multiplayer.multiplayer_peer.stats["joined"] < 1:
		problems.append("etat final recu sans reassemblage ?")
	_finish(problems.is_empty(), "%s voix rx=%d tonalite=%.1fHz final=[%s]%s" % [
		_states, stats["rx_packets"], stats["tone_hz"], _final_ok,
		"" if problems.is_empty() else " PROBLEMES: " + "; ".join(problems)])


# =======================================================================
# Helpers
# =======================================================================

func _peer_named(player_name: String) -> int:
	for peer_id in NetworkManager.players:
		if NetworkManager.players[peer_id]["name"] == player_name:
			return peer_id
	return -1


func _press_key(keycode: Key) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = keycode
		event.pressed = pressed
		Input.parse_input_event(event)


func _summary() -> String:
	return "etats=%s voix=%s final=%s" % [_states, VoiceChannel.get_stats().get("rx_packets", 0), _final_ok]


func _finish(ok: bool, reason: String) -> void:
	if _finished:
		return
	_finished = true
	print("%s: %s role=%s %s" % [RESULT_MARKER, "OK" if ok else "FAIL", _role, reason])
	await get_tree().create_timer(1.0 if _role == "host" else 0.5).timeout
	get_tree().quit(0 if ok else 1)


func _log(msg: String) -> void:
	print("[three_test %s] %s" % [_role, msg])
