extends Node
## Dev-only: one side of the two-process "La patate chaude" test, run by
## scripts/dev/test_bomb.sh (localhost ENet, like house_test.gd — EOS can't
## connect two instances on one Windows profile, CLAUDE.md §2):
##
##     godot --headless --path . res://scripts/dev/bomb_test.tscn -- --role=host
##     godot --headless --path . res://scripts/dev/bomb_test.tscn -- --role=client
##
## The client calls the host, the host answers (IN_CALL, voice = test tones
## the whole game), the host starts a match with Game_K only:
##   1. each spawns in its own room, doors shut; the server gives the bomb
##      to the CLIENT (a long fuse), and the fuse never reaches the client;
##   2. the client opens its door (E), walks out into the hall, opens the
##      HOST's door with E (only this game allows it: the host sees room 1
##      open), walks into room 1 and, close to the host's rat, aims + E: the
##      host has the bomb (and its rat holds it on the client's screen);
##   3. the host shortens the fuse: it goes off in the host's hands —
##      burnt, and the client right next to it too (the blast: the server
##      reads the client's position from its rat); scores {host: -3,
##      client: -3}; back in the lobby the client hangs up. Prints
##      RESULT_MARKER.

const PORT := 28951
const TIMEOUT_SECONDS := 70.0
const SCENE := "res://scenes/minigame_bomb.tscn"
const RESULT_MARKER := "BOMB_TEST_RESULT"
const WALK_SPEED := 3.0
const House := preload("res://scripts/house/house.gd")
const Bomb := preload("res://scripts/minigame_bomb.gd")

var _role := ""
var _finished := false
var _problems: Array[String] = []
var _notes: Array[String] = []
var _scene: Node
var _states: Array[String] = []
var _scored := false
var _hung_up := false
var _fuse_leaked := false
var _rx_at_game := -1
var _rx_game := 0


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
	_log("appel de l'hote")
	CallManager.request_call(1)


func _on_local_state_changed(state: CallManager.State, _other: int) -> void:
	_states.append(CallManager.State.keys()[state])
	_log("appel -> %s" % _states[-1])
	if state == CallManager.State.IN_CALL and _role == "host":
		await get_tree().create_timer(0.8).timeout
		_log("partie : La patate chaude")
		GameManager._state["selected_games"] = ["Game_K"]
		GameManager.request_start_match()
	elif state == CallManager.State.IDLE:
		_check(_hung_up, "l'appel a coupe pendant le jeu")
		_finish_with_checks()


func _on_node_added(node: Node) -> void:
	if node.get_parent() == get_tree().root and node.scene_file_path == SCENE:
		_scene = node
		_scene.state_changed.connect(func(): _fuse_leaked = _fuse_leaked or _scene.state.has("fuse"))
		_run_game.call_deferred()


func _run_game() -> void:
	for i in 10:
		await get_tree().physics_frame
	_rx_at_game = VoiceChannel.get_stats()["rx_packets"]
	var house: Node3D = _scene.house
	var player: CharacterBody3D = _scene.get_node("Player")
	var my_room := 1 if _role == "host" else 2
	_check(House.zone_at(player.global_position) == my_room and not house.door_nodes[my_room].is_open(), "pas dans ma chambre porte fermee")
	if _role == "host":
		await _host_game(house)
	else:
		await _client_game(house, player)


func _host_game(house: Node3D) -> void:
	var client := _other_id()
	_scene._g = {"holder": client, "from": -1, "no_return_left": 0.0, "fuse": 60.0, "in": [1, client], "burnt": [], "bombs": 0, "total": 1}
	_scene._broadcast_state()
	_log("bombe au client, meche longue")
	var deadline := Time.get_ticks_msec() + 30000
	while _scene.state["holder"] != 1 and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	_check(house.doors.is_room_open(1) and house.doors.is_room_open(2), "portes vues par l'hote : %s" % [house.doors.open_rooms])
	_check(_scene.state["holder"] == 1 and _scene.state["from"] == client, "la bombe n'est pas arrivee (%s)" % [_scene.state])
	await get_tree().process_frame
	_check(_scene._fp_bomb.visible, "pas de bombe dans ma main")
	_notes.append("porte 1 ouverte par le client, bombe recue")
	await get_tree().create_timer(0.8).timeout
	_scene._g["fuse"] = 0.3
	_log("meche raccourcie")


func _client_game(house: Node3D, player: CharacterBody3D) -> void:
	var deadline := Time.get_ticks_msec() + 6000
	while not _scene.is_holder() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	_check(_scene.is_holder(), "le client n'a pas la bombe")
	var room2 := House.room_transform(2)
	var room1 := House.room_transform(1)
	# My door, with E.
	var door2: Node3D = house.door_nodes[2]
	await _aim(player, room2 * Vector3(2.0, 0, 1.0), door2.leaf_body.get_child(0).global_position)
	_press_key(KEY_E)
	deadline = Time.get_ticks_msec() + 3000
	while not door2.is_open() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	_check(door2.is_open(), "E n'a pas ouvert ma porte")
	await get_tree().create_timer(1.0).timeout
	var ok := await _walk(player, [room2 * Vector3(2.4, 0, 1.0), room2 * Vector3(3.9, 0, 1.0), Vector3(-1.0, 0, House.door_world_z(1))])
	_check(ok and House.zone_at(player.global_position) == 0, "pas sorti dans le hall")
	# The HOST's door, with E: only this game allows it.
	var door1: Node3D = house.door_nodes[1]
	await _aim(player, Vector3(-1.0, 0, House.door_world_z(1)), door1.leaf_body.get_child(0).global_position)
	var prompt: String = player._prompt_text_for(player._current_target())
	_check(prompt.contains("chambre 1"), "invite sur la porte de l'hote '%s'" % prompt)
	_press_key(KEY_E)
	deadline = Time.get_ticks_msec() + 3000
	while not door1.is_open() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	_check(door1.is_open(), "E n'a pas ouvert la porte de l'hote")
	await get_tree().create_timer(1.0).timeout
	ok = await _walk(player, [room1 * Vector3(3.9, 0, 1.0), room1 * Vector3(2.0, 0, 1.0), room1 * Vector3(1.0, 0, 1.4)])
	_check(ok and House.zone_at(player.global_position) == 1, "pas entre dans la chambre de l'hote")
	await get_tree().create_timer(0.5).timeout
	var rat: Node3D = house.avatars.avatars[1]
	_check(rat.visible, "le rat de l'hote invisible dans sa chambre")
	await _aim(player, player.global_position, rat.global_position + Vector3(0, 1.1, 0))
	await get_tree().process_frame
	_check(_scene._hint_label.text.contains("donner la bombe à Hote"), "invite sur le rat de l'hote '%s'" % _scene._hint_label.text)
	_press_key(KEY_E)
	deadline = Time.get_ticks_msec() + 3000
	while _scene.state["holder"] != 1 and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	await get_tree().process_frame
	_check(_scene.state["holder"] == 1 and rat.holding_bomb and not _scene._fp_bomb.visible, "bombe pas donnee a l'hote (%s)" % [_scene.state["holder"]])
	_notes.append("sorti, porte de l'hote ouverte (E), bombe donnee de pres")
	deadline = Time.get_ticks_msec() + 8000
	while _scene.state["burnt"].is_empty() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	await get_tree().process_frame
	_check(_scene.state["burnt"] == [1, multiplayer.get_unique_id()] and rat.tag_text() == "BRÛLÉ",
		"l'hote + moi (souffle) pas brules chez moi (%s, '%s')" % [_scene.state["burnt"], rat.tag_text()])


func _on_match_state_changed() -> void:
	if GameManager.state["match_state"] != GameManager.MatchState.SCOREBOARD or _scored:
		return
	_scored = true
	_rx_game = VoiceChannel.get_stats()["rx_packets"] - _rx_at_game
	var client_id := _other_id() if _role == "host" else multiplayer.get_unique_id()
	var expected := {"1": Bomb.BOOM_POINTS, str(client_id): Bomb.BOOM_POINTS}  # the client was in the blast
	var got := {}
	for id in GameManager.state["last_round_scores"]:
		got[str(id)] = int(GameManager.state["last_round_scores"][id])
	_check(got == expected, "scores %s, attendu %s" % [got, expected])
	_notes.append("scores %s" % got)
	_check(not _fuse_leaked, "la meche est arrivee dans l'etat synchronise")
	_check(CallManager.local_state == CallManager.State.IN_CALL and _rx_game >= 200, "appel / voix pendant le jeu : %d paquets" % _rx_game)
	_notes.append("appel tenu, %d paquets de voix" % _rx_game)
	if _role == "client":
		await get_tree().create_timer(1.0).timeout
		_log("salon : raccroche")
		_hung_up = true
		CallManager.hang_up()
	else:
		_hung_up = true


func _other_id() -> int:
	for id in NetworkManager.players:
		if id != multiplayer.get_unique_id():
			return id
	return -1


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
	_finish(_problems.is_empty(), " ; ".join(_notes) + ("" if _problems.is_empty() else " PROBLEMES: " + "; ".join(_problems)))


func _finish(ok: bool, reason: String) -> void:
	if _finished:
		return
	_finished = true
	print("%s: %s role=%s %s" % [RESULT_MARKER, "OK" if ok else "FAIL", _role, reason])
	await get_tree().create_timer(1.5 if _role == "host" else 0.2).timeout
	get_tree().quit(0 if ok else 1)


func _log(msg: String) -> void:
	print("[bomb_test %s] %s" % [_role, msg])
