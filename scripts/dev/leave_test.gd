extends Node
## Dev-only: one side of a two-process test of the in-game menu's "Quitter
## la partie" (options_overlay.gd + NetworkManager.leave_session), run by
## scripts/dev/test_leave.sh. Localhost ENet through NetworkManager.use_peer
## like the other tests.
##
##   1. Both in room.tscn. The CLIENT presses Escape: the menu opens (modal);
##      QUITTER LA PARTIE twice (confirm) -> main menu, no session, no
##      players; the host sees it leave (players back to 1).
##   2. The client joins again (a fresh connection after leaving works) and
##      goes back to room.tscn.
##   3. The HOST leaves through its own menu: back to its main menu; the
##      client is sent back to its main menu too, with a reason.
## Prints RESULT_MARKER, then quits.

const PORT := 28940
const TIMEOUT_SECONDS := 40.0
const ROOM_SCENE := "res://scenes/room.tscn"
const MENU_SCENE := "res://scenes/main.tscn"
const RESULT_MARKER := "LEAVE_TEST_RESULT"

var _role := ""
var _finished := false
var _steps: Array[String] = []
var _host_saw_leave := false
var _host_saw_rejoin := false
var _client_reason := ""


func _ready() -> void:
	for arg in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		if arg.begins_with("--role="):
			_role = arg.get_slice("=", 1)
	if _role != "host" and _role != "client":
		_finish(false, "usage: --role=host|client")
		return
	get_tree().current_scene = null
	get_tree().create_timer(TIMEOUT_SECONDS, true, false, true).timeout.connect(func(): _finish(false, "timeout, etapes %s" % [_steps]))
	if _role == "host":
		var peer := ENetMultiplayerPeer.new()
		var err := peer.create_server(PORT, 2)
		if err != OK:
			_finish(false, "create_server: %s" % error_string(err))
			return
		NetworkManager.local_player_name = "Host"
		NetworkManager.use_peer(peer)
		NetworkManager.is_server = true
		NetworkManager._register_player(1, "Host")
		CallManager.start_session()
		NetworkManager.player_list_changed.connect(_on_host_players)
		get_tree().change_scene_to_file(ROOM_SCENE)
		_run_host()
	else:
		NetworkManager.server_disconnected.connect(func(): _client_reason = "deconnecte")
		_run_client()


# =======================================================================
# Client
# =======================================================================

func _run_client() -> void:
	if not await _connect_client():
		return
	await _wait_scene(ROOM_SCENE)
	await _wait(1.0)
	var player := await _room_player()
	_press_escape()
	await _frames(3)
	var menu = player._options_ui
	if not (menu.is_open() and player._is_ui_open()):
		_finish(false, "Echap n'ouvre pas le menu")
		return
	_step("Echap -> menu")
	var leave: Button = menu._modal.find_child("LeaveButton", true, false)
	leave.pressed.emit()
	if not NetworkManager.in_session():
		_finish(false, "un seul clic a quitte (pas de confirmation)")
		return
	leave.pressed.emit()
	await _wait_scene(MENU_SCENE)
	if NetworkManager.in_session() or not NetworkManager.players.is_empty():
		_finish(false, "toujours en partie apres QUITTER (players %s)" % [NetworkManager.players])
		return
	_step("quitter -> menu principal, plus de session")
	await _wait(1.5)
	if not await _connect_client():
		return
	await _wait_scene(ROOM_SCENE)
	_step("rejoint")
	# Now the host leaves: back to the menu, with a reason.
	await _wait_scene(MENU_SCENE)
	if NetworkManager.in_session():
		_finish(false, "toujours en session apres le depart de l'hote")
		return
	_step("hote parti -> menu principal (%s)" % ("raison donnee" if _client_reason != "" else "sans signal"))
	_finish(_client_reason != "", " -> ".join(_steps))


func _connect_client() -> bool:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client("127.0.0.1", PORT)
	if err != OK:
		_finish(false, "create_client: %s" % error_string(err))
		return false
	NetworkManager.local_player_name = "Client"
	NetworkManager.use_peer(peer)
	await multiplayer.connected_to_server
	get_tree().change_scene_to_file(ROOM_SCENE)
	return true


# =======================================================================
# Host
# =======================================================================

func _on_host_players() -> void:
	var n := NetworkManager.players.size()
	if n == 1 and _steps.has("client arrive"):
		_host_saw_leave = true
	elif n == 2:
		if _host_saw_leave:
			_host_saw_rejoin = true
		elif not _steps.has("client arrive"):
			_step("client arrive")


func _run_host() -> void:
	while not _host_saw_rejoin and not _finished:
		await get_tree().process_frame
	_step("client parti puis revenu")
	await _wait(2.0)
	var player := await _room_player()
	_press_escape()
	await _frames(3)
	var leave: Button = player._options_ui._modal.find_child("LeaveButton", true, false)
	leave.pressed.emit()
	leave.pressed.emit()
	await _wait_scene(MENU_SCENE)
	if NetworkManager.in_session() or multiplayer.multiplayer_peer is not OfflineMultiplayerPeer:
		_finish(false, "hote toujours en session")
		return
	_step("hote quitte -> menu principal")
	_finish(true, " -> ".join(_steps))


# =======================================================================
# Helpers
# =======================================================================

func _room_player() -> Node:
	for i in 200:
		var scene := get_tree().current_scene
		if scene and scene.scene_file_path == ROOM_SCENE and scene.has_node("Player"):
			return scene.get_node("Player")
		await get_tree().process_frame
	_finish(false, "pas de joueur dans room.tscn")
	return null


func _wait_scene(path: String) -> void:
	for i in 600:
		var scene := get_tree().current_scene
		if scene and scene.scene_file_path == path:
			await _frames(5)
			return
		await get_tree().process_frame
	_finish(false, "scene %s jamais chargee (etapes %s)" % [path, _steps])


func _press_escape() -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = KEY_ESCAPE
		event.pressed = pressed
		Input.parse_input_event(event)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _step(text: String) -> void:
	_steps.append(text)
	print("[leave_test %s] %s" % [_role, text])


func _finish(ok: bool, reason: String) -> void:
	if _finished:
		return
	_finished = true
	print("%s: %s role=%s %s" % [RESULT_MARKER, "OK" if ok else "FAIL", _role, reason])
	await get_tree().create_timer(0.5).timeout
	get_tree().quit(0 if ok else 1)
