extends Node
## Dev-only: one side of a two-process call test, run by
## scripts/dev/test_call.sh as:
##
##     godot --headless --path . res://scripts/dev/call_test.tscn -- --role=host
##     godot --headless --path . res://scripts/dev/call_test.tscn -- --role=client
##
## Uses a localhost ENetMultiplayerPeer instead of EOS: two EOS instances on
## one Windows profile share one device identity (CLAUDE.md §2), so they
## can't connect to each other. CallManager/VoiceChannel only talk to the
## `multiplayer` API, so they run unchanged on top of ENet.
##
## Scenario: client calls host (peer 1) -> host accepts -> both IN_CALL and
## VoiceChannel streams -> the host starts a REAL match with the two real
## mini-games (Two Buttons + the slot machine, in the shuffle bag's order):
## round 1 (host at 30x speed) -> scoreboard in room.tscn -> the host starts
## round 2 -> scoreboard -> the client hangs up with G from the room -> both
## IDLE. In the slot machine the CLIENT pulls the lever once: the draw goes
## client -> host -> client over the network and must be in that round's
## score.
## Proves the owner's rule "only a player hanging up ends a call": the call
## (and its voice) must survive every manche change and both scene changes.
## Driven through the REAL phone UI (call_ui.gd), like a player would: the
## client opens the phone and presses the host's "APPELER" button, the host
## answers with the F key, the client hangs up with G (handled by the room's
## own phone UI by then).
##
## Voice is checked too: test_call.sh gives each side a different
## --voice-test-tone (sine instead of mic) and --voice-test-rate (simulated
## 44.1 vs 48 kHz mix rate), and --expect-tone=<partner's tone>. Passing
## means enough packets arrived, voice_connected/voice_disconnected fired,
## and the tone measured on the received audio is the partner's — at the
## right frequency, so resampling between mismatched rates is correct.
##
## Prints RESULT_MARKER with everything observed, then quits.

const PORT := 28910
const TIMEOUT_SECONDS := 45.0
const MATCH_TIME_SCALE := 30.0  # host only: the 1:30 mini-game in ~3 s
const HOLD_SECONDS := 2.0  # back in the room, still talking, before hanging up
const MIN_RX_PACKETS := 100
const MIN_RX_PER_PHASE := 40  # voice must keep flowing in the mini-game AND back in the room (~50/s)
const ROOM_SCENE := "res://scenes/room.tscn"
const MINIGAME_SCENES := ["res://scenes/minigame_two_buttons.tscn", "res://scenes/minigame_slot_machine.tscn"]
const ROOM_SECONDS := 1.5  # host: scoreboard of round 1, still talking, before round 2
const TONE_TOLERANCE_HZ := 10.0
const RESULT_MARKER := "CALL_TEST_RESULT"

const EXPECTED := {
	"host": ["RINGING", "IN_CALL", "IDLE"],
	"client": ["CALLING", "IN_CALL", "IDLE"],
}

var _role := ""
var _states: Array[String] = []
var _called := false
var _finished := false
var _expect_tone_hz := 0.0
var _voice_events: Array[String] = []
var _phone: CanvasLayer
var _scenes_seen: Array[String] = []
var _phases: Array = []  # [phase name, VoiceChannel rx_packets when it began]
var _last_phase_key := ""
var _slot_prize := 0  # client: its slot machine draw (999 = asked, nothing back)
var _slot_problem := ""
var _voice_phases := ""


func _ready() -> void:
	for arg in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		if arg.begins_with("--role="):
			_role = arg.get_slice("=", 1)
		elif arg.begins_with("--expect-tone="):
			_expect_tone_hz = arg.get_slice("=", 1).to_float()
	# --expect-tone=0: real microphone (test_call.sh --real-audio), no known
	# tone to check — only packet flow and voice signals are verified.
	if not EXPECTED.has(_role) or _expect_tone_hz < 0.0:
		_finish(false, "usage: --role=host|client --expect-tone=HZ|0")
		return

	# Not the "current scene": GameManager's change_scene_to_file() will then
	# swap the game scenes in and out beside this node instead of freeing it.
	get_tree().current_scene = null
	get_tree().node_added.connect(_on_node_added)

	_phone = CanvasLayer.new()
	_phone.set_script(load("res://scripts/call_ui.gd"))
	add_child(_phone)

	VoiceChannel.voice_connected.connect(func(peer_id): _voice_events.append("connected:%d" % peer_id))
	VoiceChannel.voice_disconnected.connect(func(): _voice_events.append("disconnected"))
	CallManager.local_state_changed.connect(_on_local_state_changed)
	CallManager.incoming_call.connect(_on_incoming_call)
	CallManager.call_connected.connect(_on_call_connected)
	CallManager.call_failed.connect(func(reason): _finish(false, "call_failed: %s" % reason))
	get_tree().create_timer(TIMEOUT_SECONDS, true, false, true).timeout.connect(func(): _finish(false, "timeout"))
	GameManager.state_changed.connect(_on_match_state_changed)

	var peer := ENetMultiplayerPeer.new()
	multiplayer.peer_connected.connect(_disable_enet_throttle)
	if _role == "host":
		var err := peer.create_server(PORT, 2)
		if err != OK:
			_finish(false, "create_server: %s" % error_string(err))
			return
		NetworkManager.use_peer(peer)
		NetworkManager.is_server = true
		NetworkManager.local_player_name = "Host"
		NetworkManager._register_player(1, "Host")
		CallManager.start_session()
	else:
		var err := peer.create_client("127.0.0.1", PORT)
		if err != OK:
			_finish(false, "create_client: %s" % error_string(err))
			return
		NetworkManager.local_player_name = "Client"
		NetworkManager.use_peer(peer)
		# Call as soon as the server has told us peer 1 exists.
		CallManager.roster_status_changed.connect(_on_roster_status_changed)
	_log("started as %s" % _role)


## ENet's packet throttle silently drops UNRELIABLE packets whenever measured
## RTT jumps (e.g. a frame hitch), which with real-mic bursts cost up to 60%
## of host->client voice packets on localhost. That's an ENet-only behavior
## — the game itself runs on EOS P2P, which has no such throttle — so turn
## it off here (deceleration 0 = throttle never drops below full rate)
## instead of letting this test transport skew the voice results.
func _disable_enet_throttle(peer_id: int) -> void:
	var enet := NetworkManager.raw_peer() as ENetMultiplayerPeer
	if enet and enet.get_peer(peer_id):
		enet.get_peer(peer_id).throttle_configure(5000, 2, 0)


func _on_roster_status_changed(peer_id: int, state: int) -> void:
	if _called or peer_id != 1 or state != CallManager.State.IDLE:
		return
	_called = true
	_press_call_button(1)


## Opens the phone and presses that player's APPELER button, waiting for it
## to show up (the player list can arrive a moment after the roster).
func _press_call_button(peer_id: int) -> void:
	_phone.open()
	for attempt in 120:
		await get_tree().process_frame
		for button in _phone.find_children("*", "Button", true, false):
			if button.get_meta("peer_id", -1) == peer_id and not button.disabled and button.is_inside_tree():
				_log("phone UI: APPELER %d" % peer_id)
				button.pressed.emit()
				return
	_finish(false, "bouton APPELER introuvable pour %d" % peer_id)


func _press_key(keycode: Key) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = keycode
		event.pressed = pressed
		Input.parse_input_event(event)


func _on_incoming_call(from_peer_id: int) -> void:
	_log("incoming call from %d -> touche F" % from_peer_id)
	_press_key(KEY_F)


func _on_call_connected(other_id: int, _call_id: int) -> void:
	_log("call_connected with %d, local_state=%s" % [other_id, _state_name(CallManager.local_state)])
	# From here on the game scenes bring their own phone UI; two would both
	# react to G.
	_phone.queue_free()
	if _role == "host":
		await get_tree().create_timer(1.0).timeout  # let the voice settle
		_log("lancement d'une partie (deux boutons + machine a sous)")
		GameManager._state["selected_games"] = ["Game_A", "Game_B"]
		GameManager.request_start_match()


func _on_match_state_changed() -> void:
	var match_state: int = GameManager.state["match_state"]
	var round_number: int = GameManager.state["current_round"]
	var key := "%d:%d" % [match_state, round_number]
	if key == _last_phase_key:
		return
	_last_phase_key = key
	var rx: int = VoiceChannel.get_stats()["rx_packets"]
	if match_state == GameManager.MatchState.GAME_ROUND:
		_phases.append(["mini-jeu %d" % round_number, rx])
		if _role == "host":
			Engine.time_scale = MATCH_TIME_SCALE
	elif match_state == GameManager.MatchState.SCOREBOARD:
		_phases.append(["salon %d" % round_number, rx])
		Engine.time_scale = 1.0
		_log("retour au salon (tour %d, %s), toujours %s" % [round_number, GameManager.state["current_game_id"], _state_name(CallManager.local_state)])
		if _role == "client" and GameManager.state["current_game_id"] == "Game_B":
			var scored: int = int(GameManager.state["last_round_scores"].get(str(multiplayer.get_unique_id()), 999))
			if scored != _slot_prize:
				_slot_problem = "machine a sous : tirage %d, score du tour %d" % [_slot_prize, scored]
		if round_number == 1 and _role == "host":
			await get_tree().create_timer(ROOM_SECONDS).timeout
			_log("tour suivant")
			GameManager.request_next_round()
		elif round_number == 2 and _role == "client":
			await get_tree().create_timer(HOLD_SECONDS).timeout
			_log("hanging up depuis le salon -> touche G (telephone du salon)")
			_press_key(KEY_G)


## Client, in the slot machine: one lever pull, through the same entry point
## as the E key, once the scene is ready.
func _pull_slot_lever(scene: Node) -> void:
	for i in 5:
		await get_tree().process_frame
	if not is_instance_valid(scene):
		return
	_slot_prize = 999
	var on_result := func(prize: int) -> void:
		_slot_prize = prize
		_log("machine a sous : tirage %+d" % prize)
	scene.spin_result_received.connect(on_result)
	scene.on_machine_interacted()


func _on_node_added(node: Node) -> void:
	if node.get_parent() == get_tree().root and (node.scene_file_path == ROOM_SCENE or node.scene_file_path in MINIGAME_SCENES):
		_scenes_seen.append(node.scene_file_path.get_file().get_basename())
		_log("scene chargee : %s (appel : %s)" % [node.scene_file_path.get_file(), _state_name(CallManager.local_state)])
		if _role == "client" and node.scene_file_path.ends_with("minigame_slot_machine.tscn"):
			_pull_slot_lever(node)


func _on_local_state_changed(state: CallManager.State, other_peer_id: int) -> void:
	_states.append(_state_name(state))
	_log("local state -> %s (with %d)" % [_state_name(state), other_peer_id])
	if state == CallManager.State.IDLE and _states.has("IN_CALL"):
		# VoiceChannel's own handler for this same signal ran first (autoload,
		# connected earlier), so the call's final stats are in place.
		_finish_with_checks()


func _finish_with_checks() -> void:
	var stats := VoiceChannel.get_stats()
	var problems: Array[String] = []
	if _states != EXPECTED[_role]:
		problems.append("states attendus %s" % [EXPECTED[_role]])
	if stats["rx_packets"] < MIN_RX_PACKETS:
		problems.append("rx %d < %d paquets" % [stats["rx_packets"], MIN_RX_PACKETS])
	var games := []
	if _scenes_seen.size() == 4:
		games = [_scenes_seen[0], _scenes_seen[2]]
		games.sort()
	if _scenes_seen.size() != 4 or _scenes_seen[1] != "room" or _scenes_seen[3] != "room" \
			or games != ["minigame_slot_machine", "minigame_two_buttons"]:
		problems.append("scenes traversees %s, attendu les deux mini-jeux, chacun suivi de room" % [_scenes_seen])
	elif _phases.size() != 4:
		problems.append("phases de partie %s, attendu 4" % [_phases])
	else:
		var counts: Array[String] = []
		for i in _phases.size():
			var end: int = _phases[i + 1][1] if i + 1 < _phases.size() else stats["rx_packets"]
			var received: int = end - int(_phases[i][1])
			counts.append("%s=%d" % [_phases[i][0], received])
			if received < MIN_RX_PER_PHASE:
				problems.append("voix interrompue pendant %s : %d paquets" % [_phases[i][0], received])
		_voice_phases = " ".join(counts)
	if _slot_problem != "":
		problems.append(_slot_problem)
	if _role == "client" and _slot_prize == 999:
		problems.append("machine a sous : aucun resultat de tirage recu")
	if _expect_tone_hz > 0.0 and absf(stats["tone_hz"] - _expect_tone_hz) > TONE_TOLERANCE_HZ:
		problems.append("tonalite recue %.1f Hz, attendu %d" % [stats["tone_hz"], _expect_tone_hz])
	var partner := 1 if _role == "client" else -1
	if _voice_events.size() != 2 or not _voice_events[0].begins_with("connected:") \
			or (partner != -1 and _voice_events[0] != "connected:%d" % partner) or _voice_events[1] != "disconnected":
		problems.append("signaux voix %s" % [_voice_events])
	var summary := "scenes=%s phases=[%s] slot=%s states=%s voice=%s tx=%d rx=%d late=%d playback_full=%d tone=%.1fHz relayed=%d rejected=%d mix=%dHz" % [
		_scenes_seen, _voice_phases, ("%+d" % _slot_prize) if _role == "client" else "-", _states, _voice_events, stats["tx_packets"], stats["rx_packets"], stats["rx_late"], stats["rx_playback_full"],
		stats["tone_hz"], stats["relayed"], stats["relay_rejected"], AudioServer.get_mix_rate()]
	_finish(problems.is_empty(), summary + ("" if problems.is_empty() else " PROBLEMES: " + "; ".join(problems)))


func _finish(ok: bool, reason: String) -> void:
	if _finished:
		return
	_finished = true
	print("%s: %s role=%s %s" % [RESULT_MARKER, "OK" if ok else "FAIL", _role, reason])
	# Host lingers so its last RPCs (call ended, roster) reach the client
	# before the connection drops.
	await get_tree().create_timer(1.5 if _role == "host" else 0.2).timeout
	get_tree().quit(0 if ok else 1)


func _state_name(state: int) -> String:
	return CallManager.State.keys()[state]


func _log(msg: String) -> void:
	print("[call_test %s] %s" % [_role, msg])
