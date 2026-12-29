extends Node
## Dev-only: one side of the two-process house test, run by
## scripts/dev/test_house.sh (localhost ENet, like call_test.gd — EOS can't
## connect two instances on one Windows profile, CLAUDE.md §2):
##
##     godot --headless --path . res://scripts/dev/house_test.tscn -- --role=host
##     godot --headless --path . res://scripts/dev/house_test.tscn -- --role=client
##
## Scenario: the client calls the host, the host answers (IN_CALL, voice
## flowing, test tone), then the host starts a match with Game_C ("Pair ou
## impair", minigame_pair_impair.gd: the shared house, doors allowed; its
## own rules are tested by pair_impair_test.gd). In the house:
##   - each player spawns in their own room (host 1, client 2);
##   - the client tries to open the HOST's door with a direct RPC: refused
##     by the server (not its room);
##   - the client aims at its own door and presses E: the host sees door 2
##     open (and door 1 still shut);
##   - the client walks (real physics: move_and_slide against the walls)
##     out through its door into the hall, then back into its room;
##   - on the host, the client's rat follows: poses received, interpolated
##     (smooth: more distinct positions than packets, no jump), it ends up
##     where the client stopped, in the right zone, walking then idle, and
##     it holds the handset (the client is on the phone);
##   - in the hall the client dances with the emote wheel (Ctrl, mouse,
##     release): the host's rat dances "Danse 2", and stops when it walks;
##   - on the client, the host's rat is hidden (the host is shut in room 1);
##   - the call stays IN_CALL and voice keeps flowing the whole time.
## Then the host speeds the round up to its end (the client went out alone:
## odd, -2 for it, 0 for the host), back in the room the client hangs up
## with G: both IDLE. Prints RESULT_MARKER.

const PORT := 28911
const TIMEOUT_SECONDS := 60.0
const HALL_SCENE := "res://scenes/minigame_pair_impair.tscn"
const ROOM_SCENE := "res://scenes/room.tscn"
const RESULT_MARKER := "HOUSE_TEST_RESULT"
const WALK_SPEED := 3.0
const MIN_RX_IN_HOUSE := 60  # voice packets received while in the house (~50/s)
const House := preload("res://scripts/house/house.gd")
const AvatarSync := preload("res://scripts/house/avatar_sync.gd")

var _role := ""
var _finished := false
var _problems: Array[String] = []
var _notes: Array[String] = []
var _house_scene: Node
var _states: Array[String] = []
var _rx_at_house := -1
var _rx_house := 0
var _hung_up := false
## Host: the client's rat as it moved (sampled every frame).
var _rat_track: Array = []
var _tracking := false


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
		_log("partie : Pair ou impair (la maison)")
		GameManager._state["selected_games"] = ["Game_C"]
		GameManager.request_start_match()
	elif state == CallManager.State.IDLE and _hung_up:
		_finish_with_checks()


var _scored := false

func _on_match_state_changed() -> void:
	# Once: GameManager broadcasts SCOREBOARD again when the client leaves.
	if GameManager.state["match_state"] == GameManager.MatchState.SCOREBOARD and not _scored:
		_scored = true
		Engine.time_scale = 1.0
		_rx_house = VoiceChannel.get_stats()["rx_packets"] - _rx_at_house
		# The client opened its door alone: odd, -2 for it, 0 for the host.
		var scored: Dictionary = GameManager.state["last_round_scores"]
		var expected := {"1": 0, str(_other_id() if _role == "host" else multiplayer.get_unique_id()): -2}
		var got := {}
		for id in scored:
			got[str(id)] = int(scored[id])
		_check(got == expected, "fin de manche : %s, attendu %s" % [got, expected])
		_notes.append("fin de manche %s" % got)
		if _role == "client":
			await get_tree().create_timer(1.0).timeout
			_log("retour au salon, raccroche (G)")
			_hung_up = true
			_press_key(KEY_G)
		else:
			_hung_up = true


func _on_node_added(node: Node) -> void:
	if node.get_parent() == get_tree().root and node.scene_file_path == HALL_SCENE:
		_house_scene = node
		_run_house.call_deferred()


# =======================================================================
# In the house
# =======================================================================

func _run_house() -> void:
	for i in 10:
		await get_tree().physics_frame
	var house: Node3D = _house_scene.house
	var player: CharacterBody3D = _house_scene.get_node("Player")
	_rx_at_house = VoiceChannel.get_stats()["rx_packets"]
	var my_room := 1 if _role == "host" else 2
	var zone: int = House.zone_at(player.global_position)
	_check(zone == my_room, "apparition : zone %d au lieu de la chambre %d" % [zone, my_room])
	_check(house.room_nodes[my_room].visible and not house.get_node("Hall").visible,
		"visibilite au depart : ma chambre seule devrait etre dessinee")
	var other_rat: Node3D = house.avatars.avatars.get(_other_id())
	_check(other_rat != null, "pas de rat pour l'autre joueur")

	if _role == "client":
		await _client_house(house, player)
	else:
		await _host_house(house, other_rat)


func _client_house(house: Node3D, player: CharacterBody3D) -> void:
	# The host's door, straight to the server: must be refused.
	house.doors._rpc_request_open.rpc_id(1, 1)
	await get_tree().create_timer(0.4).timeout
	_check(not house.doors.is_room_open(1), "le serveur a ouvert la porte de l'hote pour le client")

	# My door, with E, aiming at it like a player.
	var door: Node3D = house.door_nodes[2]
	var room := House.room_transform(2)
	var leaf_point: Vector3 = door.leaf_body.get_child(0).global_position
	await _aim(player, room * Vector3(2.0, 0, 1.0), leaf_point)
	var prompt: String = player._prompt_text_for(player._current_target())
	_check(prompt.contains("ouvrir"), "invite de la porte : '%s'" % prompt)
	_press_key(KEY_E)
	var deadline := Time.get_ticks_msec() + 3000
	while not door.is_open() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	_check(door.is_open(), "E n'a pas ouvert ma porte")
	await get_tree().create_timer(1.0).timeout  # the leaf swings open
	_check(house.get_node("Hall").visible, "porte ouverte : le hall devrait etre dessine")

	# Out into the hall, then back home (real collisions).
	var hall_spot := Vector3(1.0, 0, House.door_world_z(2))
	_rpc_note.rpc_id(1, "depart", player.global_position)
	await get_tree().create_timer(0.5).timeout  # the host's rat catches up with the aim teleport
	var ok := await _walk(player, [room * Vector3(2.4, 0, 1.0), room * Vector3(3.9, 0, 1.0), hall_spot])
	_check(ok, "le client n'a pas pu sortir dans le hall")
	_check(House.zone_at(player.global_position) == 0, "pas dans le hall apres la sortie")
	var host_rat: Node3D = house.avatars.avatars.get(1)
	_check(host_rat != null and not host_rat.visible, "le rat de l'hote (porte fermee) devrait etre cache")
	_rpc_note.rpc_id(1, "client au hall", player.global_position)
	await get_tree().create_timer(1.5).timeout  # the host checks the rat standing still
	# Dance, with the wheel like a player: hold Ctrl, point right, release.
	var wheel: CanvasLayer = house.emote_wheel
	_check(wheel != null, "pas de roue des danses (modele du rat absent ?)")
	if wheel:
		_press_ctrl(true)
		await get_tree().process_frame
		var motion := InputEventMouseMotion.new()
		motion.position = get_viewport().get_final_transform() * (wheel._center() + wheel._sector_dir(1) * 150.0)  # sector 1 = emote 2, "Disco" (whatever the number of emotes)
		Input.parse_input_event(motion)
		await get_tree().process_frame
		_press_ctrl(false)
		await get_tree().process_frame
		_check(house.local_emote == 2, "la roue n'a pas lance Disco (emote 2)")
	_rpc_note.rpc_id(1, "danse", player.global_position)
	await get_tree().create_timer(1.2).timeout
	ok = await _walk(player, [room * Vector3(3.9, 0, 1.0), room * Vector3(2.0, 0, 1.0), room * Vector3(0.5, 0, 0.5)])
	_check(ok, "le client n'a pas pu rentrer dans sa chambre")
	_check(House.zone_at(player.global_position) == 2, "pas revenu dans la chambre 2")
	_rpc_note.rpc_id(1, "client rentre", player.global_position)
	_notes.append("porte refusee puis ouverte (E), sortie + retour, %d poses envoyees" % house.avatars.stats["tx"])
	_check(CallManager.local_state == CallManager.State.IN_CALL, "appel perdu pendant la visite du hall")


## Client -> host: "I stopped here" (reliable), so the host compares its
## rat with the real position.
@rpc("any_peer", "call_remote", "reliable")
func _rpc_note(what: String, pos: Vector3) -> void:
	_client_notes.append([what, pos, Time.get_ticks_msec()])


var _client_notes: Array = []


func _host_house(house: Node3D, rat: Node3D) -> void:
	AudioManager.emote_music_overrides = {"disco": "res://assets/music/moil_loop.ogg"}
	var deadline := Time.get_ticks_msec() + 20000
	while _client_notes.size() < 1 and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	await get_tree().create_timer(0.45).timeout
	_tracking = true  # from the first step (the aim before it is a teleport)
	while _client_notes.size() < 2 and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	_check(house.doors.is_room_open(2), "l'hote ne voit pas la porte 2 ouverte")
	_check(not house.doors.is_room_open(1), "la porte 1 (hote) ne devrait pas etre ouverte")
	_check(house.door_nodes[2].is_open() and absf(house.door_nodes[2].hinge.rotation.y) > 1.0,
		"le battant 2 n'a pas pivote chez l'hote")
	if _client_notes.size() < 2:
		_check(false, "le client n'est jamais arrive au hall")
		return
	await get_tree().create_timer(0.6).timeout  # interpolation delay + settle
	_tracking = false
	var target: Vector3 = _client_notes[1][1]
	_check(rat.global_position.distance_to(target) < 0.3, "rat a %s, client a %s" % [rat.global_position, target])
	_check(rat.zone == 0, "rat dans la zone %d au lieu du hall" % rat.zone)
	_check(rat.current_clip == "idle", "rat arrete mais anim '%s'" % rat.current_clip)
	_check(rat.outfit.handset.visible, "le rat ne tient pas le combine (appel en cours)")
	while _client_notes.size() < 3 and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	await get_tree().create_timer(0.6).timeout
	_check(rat.is_dancing() and rat.current_clip == "emote/2", "le rat ne danse pas Disco (clip '%s')" % rat.current_clip)
	# Its music (a stand-in file for "disco"), picked from the packet's
	# emote id — silent here: the host is shut in its room (sound follows sight).
	_check(rat.emote_music != null and rat.emote_music.stream != null and not rat.emote_music.playing,
		"musique de l'emote : absente, ou entendue a travers la porte fermee")
	# The walk out: smooth = many more distinct positions than packets,
	# and no single-frame jump.
	var walked := _rat_track.filter(func(e): return e[1] == "walk" or e[1] == "jog")
	_check(walked.size() > 10, "rat jamais vu en marche (%d images)" % walked.size())
	var max_jump := 0.0
	var distinct := 0
	for i in range(1, _rat_track.size()):
		var d: float = _rat_track[i][0].distance_to(_rat_track[i - 1][0])
		max_jump = maxf(max_jump, d)
		if d > 0.0005:
			distinct += 1
	var rx: int = rat.snapshots_received
	_check(max_jump < 0.35, "saut du rat de %.2f m en une image" % max_jump)
	_check(distinct > rx, "pas d'interpolation : %d positions distinctes pour %d paquets" % [distinct, rx])
	while _client_notes.size() < 4 and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	await get_tree().create_timer(0.6).timeout
	_check(not rat.is_dancing(), "le rat danse encore apres avoir marche")
	if _client_notes.size() >= 4:
		_check(rat.global_position.distance_to(_client_notes[3][1]) < 0.3, "rat pas rentre avec le client")
		_check(rat.zone == 2, "rat rentre mais zone %d" % rat.zone)
		# The host is shut in room 1: room 2 isn't drawn here, nor its rat.
		_check(not rat.visible, "le rat de la chambre 2 devrait etre cache (hote enferme dans la 1)")
	_notes.append("danse vue puis arretee ; porte 2 vue ouverte, rat : %d paquets, %d positions distinctes, saut max %.2f m, relayes %d" % [
		rx, distinct, max_jump, house.avatars.stats["relayed"]])
	_check(CallManager.local_state == CallManager.State.IN_CALL, "appel perdu pendant la visite du hall")
	_log("fin de la manche en accelere")
	Engine.time_scale = 30.0


func _process(_delta: float) -> void:
	if _tracking and _house_scene and is_instance_valid(_house_scene):
		var rat: Node3D = _house_scene.house.avatars.avatars.get(_other_id())
		if rat:
			_rat_track.append([rat.global_position, rat.current_clip])


# =======================================================================
# Helpers
# =======================================================================

## The other player's peer id (ENet gives clients random ids).
func _other_id() -> int:
	for id in NetworkManager.players:
		if id != multiplayer.get_unique_id():
			return id
	return -1


## Walks the player through `points` with move_and_slide (headless: the
## controller itself doesn't move without a captured mouse). False when
## stuck against something.
func _walk(player: CharacterBody3D, points: Array) -> bool:
	for p in points:
		var deadline := Time.get_ticks_msec() + 4000
		while Time.get_ticks_msec() < deadline:
			await get_tree().physics_frame
			var to: Vector3 = p - player.global_position
			to.y = 0.0
			if to.length() < 0.08:
				break
			var dir := to.normalized()
			player.rotation.y = atan2(-dir.x, -dir.z)
			player.velocity = Vector3(dir.x, 0, dir.z) * minf(WALK_SPEED, to.length() * 30.0)
			player.move_and_slide()
		var left: Vector3 = p - player.global_position
		left.y = 0.0
		if left.length() > 0.15:
			_log("bloque a %s en allant vers %s" % [player.global_position, p])
			return false
	return true


func _aim(player: Node, stand_at: Vector3, target: Vector3) -> void:
	player.global_position = stand_at
	player.velocity = Vector3.ZERO
	var to_target := target - (stand_at + Vector3(0, 1.6, 0))
	player.rotation = Vector3(0, atan2(-to_target.x, -to_target.z), 0)
	player.head.rotation.x = atan2(to_target.y, Vector2(to_target.x, to_target.z).length())
	for i in 3:
		await get_tree().physics_frame


func _press_ctrl(pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_CTRL
	event.pressed = pressed
	Input.parse_input_event(event)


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
	_check(_rx_at_house >= 0, "jamais entre dans la maison")
	_check(_rx_house >= MIN_RX_IN_HOUSE, "voix interrompue dans la maison : %d paquets" % _rx_house)
	var summary := "%s ; voix dans la maison %d paquets ; appel %s ; paquet de pose %d octets" % [
		" ; ".join(_notes), _rx_house, _states, AvatarSync.PACKET_SIZE]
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
	print("[house_test %s] %s" % [_role, msg])
