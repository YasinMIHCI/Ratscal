extends Node
## NetworkManager — Epic Online Services edition.
##
## Handles the network session that carries game state: player registry and
## room assignment. Also the signaling channel voice calls use to set up
## their private link (see CallManager / VoiceChannel).
##
## Networking is now EOS P2P instead of raw ENet:
##   - host_game_async(room_code) -> creates an EOS lobby (you become lobby
##     owner) and starts an EOSMultiplayerPeer server on it. The host IS a
##     player too, same as the old "quick local host" mode — there's no
##     dedicated-server path here, see the NOTE at the bottom of this file.
##   - join_game_async(room_code) -> joins that lobby by its id and connects
##     an EOSMultiplayerPeer client straight to the lobby owner.
##
## "room_code" IS the EOS lobby's id: the host picks one (main.gd suggests a
## random one, editable) and shares it with whoever should join — out of
## band, e.g. in chat. No IP, no port, no port forwarding, no Tailscale.
##
## Everything from "_on_peer_connected" down is UNCHANGED from the LAN
## version: CallManager and call_ui.gd only ever talk to Godot's high-level
## multiplayer API (multiplayer.is_server(), multiplayer.peer_connected,
## .rpc_id(), ...), which doesn't know or care whether the MultiplayerPeer
## underneath is ENet or EOS. That's why the swap happens here and nowhere
## else — CallManager.gd and call_ui.gd are untouched.

signal player_list_changed
const Profile := preload("res://scripts/profile.gd")

signal player_registered(peer_id: int, player_name: String, room_number: int)
signal connection_failed(reason: String)
signal connected_to_server
signal server_disconnected
signal eos_login_succeeded
signal eos_login_failed(reason: String)

# ---- EOS product settings ----------------------------------------------
# Get these from https://dev.epicgames.com/portal for YOUR product /
# sandbox / deployment / client (see SETUP_EOS.md). Put real values in a
# "res://.env" file next to project.godot — one KEY=value per line — and
# add ".env" to .gitignore, rather than editing the fallback consts below:
#
#   PRODUCT_ID=xxxxxxxx
#   SANDBOX_ID=xxxxxxxx
#   DEPLOYMENT_ID=xxxxxxxx
#   CLIENT_ID=xxxxxxxx
#   CLIENT_SECRET=xxxxxxxx
#   ENCRYPTION_KEY=xxxxxxxx   (any 64 hex chars; only needs to match itself)
#
# The consts below are only the fallback used when "res://.env" is absent.
const PRODUCT_NAME := "Ratscal"
const PRODUCT_VERSION := "1.0"
const _DEFAULT_PRODUCT_ID := ""
const _DEFAULT_SANDBOX_ID := ""
const _DEFAULT_DEPLOYMENT_ID := ""
const _DEFAULT_CLIENT_ID := ""
const _DEFAULT_CLIENT_SECRET := ""
const _DEFAULT_ENCRYPTION_KEY := ""

const SOCKET_ID := "RatscalCall"     # EOS P2P "port". Must be alphanumeric only (no hyphens/underscores/spaces) and under 32 chars — the plugin's EOSSocket constructor silently produces an empty socket name otherwise, which is why an old hyphenated socket name failed with ERR_CANT_CREATE the moment you tried it for real. A constant is fine here — it just has to match on both ends, and it always does.
const LOBBY_BUCKET_ID := "RatscalRooms"
const MAX_PLAYERS := 8
## Longest player name (main.gd's field; the server truncates whatever it
## gets, so a modified client can't send a novel).
const MAX_NAME_LENGTH := 16
const FragmentingPeer := preload("res://scripts/net/fragmenting_peer.gd")

# EOS caches the anonymous "device id" credential per machine/OS user, NOT per
# process — this is documented behavior (Epic's own Connect interface docs:
# "The EOS SDK stores the Device ID credential locally in the keychain of the
# currently logged-in player of the local device"), not something a cache
# directory setting changes. A PREVIOUS version of this file tried isolating
# it via EOSPlatform_Options.cache_directory keyed on the OS process id — that
# was wrong: it does change where the SDK's general file cache lives, but not
# where this specific credential is looked up, and testing confirmed it: two
# instances launched with two different cache directories still produced the
# identical Product User Id. Sorry for the churn — leaving the setting in
# since it's harmless, but it is NOT what fixes local multi-instance testing.
#
# The actual, Epic-documented fix for testing several identities on one PC is
# the EOS Dev Auth Tool: Tools/EOS_DevAuthTool.exe in the full EOS SDK
# download from https://dev.epicgames.com/portal (a separate download from
# GD-EOS). Run it once, log it into a real Epic account of yours, and inside
# it register one named credential per test "player" (e.g. "user1", "user2").
# It serves them locally (default localhost:8888). Then launch each test
# instance with two extra arguments (Godot editor: Debug > Customize Run
# Instances > Launch Arguments, one line per instance):
#   --dev-auth-id=localhost:8888 --dev-auth-token=user1
#   --dev-auth-id=localhost:8888 --dev-auth-token=user2
# and each instance logs in as a genuinely distinct user. Leave both args off
# (the default) and the game logs in anonymously via device id, same as
# before — real players never need the tool or these arguments.
const UNIQUE_CACHE_PER_PROCESS := true

## peer_id (int) -> { "name": String, "room": int, "hat": String }. "hat" (a
## profile.gd id, "" = none) is cosmetic: what that player's rat wears.
var players: Dictionary = {}
var local_player_name: String = "Player"
var is_server: bool = false
var current_room_code: String = ""   # what the host shares; what the client typed in

var _local_user_id: EOSProductUserId
var _eos_ready := false
var _logged_in := false
var _peer: EOSMultiplayerPeer
var _cache_dir_used: String = ""  # for diagnostics — see eos_diagnostic.gd
## Last init/login failure, kept so a UI created AFTER it happened (main.gd is
## built after this autoload's _ready()) can still show it — the
## eos_login_failed signal alone fires before anyone is listening.
var last_login_error: String = ""
## Why the last session ended ("" = left on purpose / none): main.gd shows
## it on the menu once, then clears it.
var last_leave_reason: String = ""
var _leaving := false

const MENU_SCENE := "res://scenes/main.tscn"


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	_eos_ready = _init_eos()
	if _eos_ready:
		login_async()  # fire-and-forget: starts now so it's likely already
						# done by the time the player picks Host/Join, but
						# both of those still safely `await` it themselves.


## Logs any frame that blocks the game for HITCH_LOG_MS or more, with the
## scene it happened in — the long freezes players see ("ne répond pas") then
## show up in user://logs/godot.log with a cause to look at. Lives here
## because this autoload runs for the whole session, across scene changes.
const HITCH_LOG_MS := 500
var _last_frame_usec := 0


func _process(_delta: float) -> void:
	var now := Time.get_ticks_usec()
	if _last_frame_usec != 0:
		var frame_ms := (now - _last_frame_usec) / 1000
		if frame_ms >= HITCH_LOG_MS:
			var scene := get_tree().current_scene
			print("[Perf] image bloquee %d ms (scene : %s)" % [frame_ms, scene.scene_file_path if scene else "?"])
	_last_frame_usec = now


func _exit_tree() -> void:
	if not is_instance_valid(_local_user_id) or current_room_code.is_empty():
		return
	if is_server:
		EOSLobby.destroy_lobby(_local_user_id, current_room_code)
	else:
		EOSLobby.leave_lobby(_local_user_id, current_room_code)


# -------------------------------------------------------------------
# EOS bring-up: SDK init + platform (both synchronous), then anonymous
# "device id" login (async — host/join call this for you; you don't need
# to call it yourself).
# -------------------------------------------------------------------

func _init_eos() -> bool:
	var init_options := EOSInitializeOptions.new()
	init_options.product_name = PRODUCT_NAME
	init_options.product_version = PRODUCT_VERSION
	var init_result: EOS.Result = EOS.initialize(init_options)
	if init_result != EOS.Success:
		return _init_failed("EOS.initialize a échoué : %s" % EOS.result_to_string(init_result))

	EOS.set_logging_callback(_eos_log_callback)
	EOS.set_log_level(EOS.LC_ALL_CATEGORIES, EOS.LOG_Info)

	var create_options := EOSPlatform_Options.new()
	create_options.product_id = _cfg("PRODUCT_ID", _DEFAULT_PRODUCT_ID)
	create_options.sandbox_id = _cfg("SANDBOX_ID", _DEFAULT_SANDBOX_ID)
	create_options.deployment_id = _cfg("DEPLOYMENT_ID", _DEFAULT_DEPLOYMENT_ID)
	create_options.client_credentials = EOSPlatform_ClientCredentials.new()
	create_options.client_credentials.client_id = _cfg("CLIENT_ID", _DEFAULT_CLIENT_ID)
	create_options.client_credentials.client_secret = _cfg("CLIENT_SECRET", _DEFAULT_CLIENT_SECRET)
	create_options.encryption_key = _cfg("ENCRYPTION_KEY", _DEFAULT_ENCRYPTION_KEY)
	create_options.rtc_options = EOSPlatform_RTCOptions.new()
	create_options.flags = EOSPlatform.PF_DISABLE_OVERLAY

	if UNIQUE_CACHE_PER_PROCESS:
		_remove_stale_eos_caches()
		var cache_dir := ProjectSettings.globalize_path("user://") + "eos_cache_%d" % OS.get_process_id()
		DirAccess.make_dir_recursive_absolute(cache_dir)
		create_options.cache_directory = cache_dir
		_cache_dir_used = cache_dir

	if create_options.product_id.is_empty() or create_options.deployment_id.is_empty():
		return _init_failed("identifiants manquants (res://.env absent ou incomplet — dans un export, vérifie que le preset l'inclut).")

	var platform_result: EOS.Result = EOSPlatform.platform_create(create_options)
	if platform_result != EOS.Success:
		return _init_failed("EOSPlatform.platform_create a échoué : %s" % EOS.result_to_string(platform_result))

	print("[NetworkManager] EOS initialise (SDK %s)." % EOS.get_eos_version())
	return true


## Each run makes its own user://eos_cache_<pid>, and nothing ever removed
## them (118 had piled up by 2026-10-05). Delete the ones whose process is
## gone; a still-running instance (two on one PC while testing) keeps its own.
func _remove_stale_eos_caches() -> void:
	var user_dir := ProjectSettings.globalize_path("user://")
	for dir_name in DirAccess.get_directories_at(user_dir):
		if not dir_name.begins_with("eos_cache_"):
			continue
		var pid_text := dir_name.trim_prefix("eos_cache_")
		if not pid_text.is_valid_int():
			continue
		var pid := pid_text.to_int()
		if pid == OS.get_process_id() or OS.is_process_running(pid):
			continue
		_remove_dir_recursive(user_dir.path_join(dir_name))


func _remove_dir_recursive(path: String) -> void:
	for sub in DirAccess.get_directories_at(path):
		_remove_dir_recursive(path.path_join(sub))
	for file in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(file))
	DirAccess.remove_absolute(path)


func _init_failed(reason: String) -> bool:
	push_error("EOS: " + reason)
	last_login_error = reason
	return false


func _login_failed(reason: String) -> bool:
	last_login_error = reason
	eos_login_failed.emit(reason)
	return false


## Anonymous device-id login — no Epic account needed from the player.
## Idempotent: a no-op if we're already logged in.
## Set directly by main.gd's optional "Dev Auth Token" field — simpler than
## the --dev-auth-id/--dev-auth-token command-line flags below, since it
## doesn't depend on Godot's per-instance "Launch Arguments" (Debug >
## Customize Run Instances) actually reaching this process, which testing
## showed can silently not happen. Non-empty here always wins.
var dev_auth_token_override: String = ""
const DEV_AUTH_DEFAULT_ID := "localhost:8888"  # EOS_DevAuthTool.exe's default address

## Reads --dev-auth-id=... and --dev-auth-token=... from the command line
## (see the big comment on UNIQUE_CACHE_PER_PROCESS above). Both empty means
## "use the normal anonymous device-id login." dev_auth_token_override, if
## set, takes priority over both of these.
##
## Checks get_cmdline_args() AND get_cmdline_user_args(): Godot's own docs
## point at get_cmdline_args() for anything set via Debug > Customize Run
## Instances > Launch Arguments, and testing confirmed it — typing the flags
## into that field with no literal "--" in front makes them show up in
## get_cmdline_args() only. Checking both means it works whichever way you
## typed it.
func _dev_auth_args() -> Dictionary:
	if not dev_auth_token_override.is_empty():
		return {"id": DEV_AUTH_DEFAULT_ID, "token": dev_auth_token_override}
	var id := ""
	var token := ""
	for arg in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		if arg.begins_with("--dev-auth-id="):
			id = arg.substr("--dev-auth-id=".length())
		elif arg.begins_with("--dev-auth-token="):
			token = arg.substr("--dev-auth-token=".length())
	return {"id": id, "token": token}


func login_async() -> bool:
	if _logged_in:
		return true
	if not _eos_ready:
		return _login_failed(last_login_error if not last_login_error.is_empty() else "EOS non initialisé (voir la console pour le détail).")

	var credentials := EOSConnect_Credentials.new()
	var login_info := EOSConnect_UserLoginInfo.new()
	var dev_auth := _dev_auth_args()

	if not dev_auth["id"].is_empty() and not dev_auth["token"].is_empty():
		print("[NetworkManager] Dev Auth Tool login : id='%s' token='%s'" % [dev_auth["id"], dev_auth["token"]])
		# -- Developer-credential login, local multi-instance testing only --
		var auth_credentials := EOSAuth_Credentials.new()
		auth_credentials.type = EOSAuth.LCT_Developer
		auth_credentials.external_type = EOS.ECT_EPIC
		auth_credentials.id = dev_auth["id"]
		auth_credentials.token = dev_auth["token"]

		var auth_result: EOSAuth_LoginCallbackInfo = await EOSAuth.login(
			auth_credentials, EOSAuth.AS_BasicProfile, 0
		)
		if auth_result.result_code != EOS.Success:
			return _login_failed("Connexion Dev Auth Tool échouée ('%s' sur %s) : %s" % [dev_auth["token"], dev_auth["id"], EOS.result_to_string(auth_result.result_code)])

		var id_token := EOSAuth.copy_id_token(auth_result.local_user_id)
		if not is_instance_valid(id_token):
			return _login_failed("Récupération du id token Epic échouée : %s" % EOS.result_to_string(EOS.get_last_result_code()))

		credentials.type = EOS.ECT_EPIC_ID_TOKEN
		credentials.token = id_token.json_web_token
	else:
		print("[NetworkManager] Anonymous device-id login (no --dev-auth-id/--dev-auth-token found).")
		# -- Anonymous device-id login, the default for real players --
		var device_result: EOS.Result = await EOSConnect.create_device_id(OS.get_name() + ":" + OS.get_unique_id())
		if not device_result in [EOS.Success, EOS.DuplicateNotAllowed]:
			return _login_failed("Création du device id échouée : %s" % EOS.result_to_string(device_result))

		credentials.type = EOS.ECT_DEVICEID_ACCESS_TOKEN
		var display_name := OS.get_unique_id()
		if display_name.length() > EOSConnect.CONNECT_USERLOGININFO_DISPLAYNAME_MAX_LENGTH:
			display_name = display_name.substr(0, EOSConnect.CONNECT_USERLOGININFO_DISPLAYNAME_MAX_LENGTH)
		login_info.display_name = display_name

	# -- shared continuation, same for either login path above --
	var login_result: EOSConnect_LoginCallbackInfo = await EOSConnect.login(credentials, login_info)
	if login_result.result_code == EOS.InvalidUser:
		# No product user id linked to this identity yet — create one, like
		# the GD-EOS demo does for a first-time Epic account login.
		var create_result: EOSConnect_CreateUserCallbackInfo = await EOSConnect.create_user(login_result.continuance_token)
		if create_result.result_code != EOS.Success:
			return _login_failed("Création du compte EOS échouée : %s" % EOS.result_to_string(create_result.result_code))
		_local_user_id = create_result.local_user_id
	elif login_result.result_code != EOS.Success:
		return _login_failed("Connexion EOS échouée : %s" % EOS.result_to_string(login_result.result_code))
	else:
		_local_user_id = login_result.local_user_id

	_logged_in = true
	last_login_error = ""
	eos_login_succeeded.emit()
	print("[NetworkManager] Connecte a EOS, product user id = ", _local_user_id.to_string())
	return true


# -------------------------------------------------------------------
# Hosting / joining a P2P lobby
# -------------------------------------------------------------------

## room_code is required — it becomes the EOS lobby's id verbatim, so both
## sides must use the exact same string. (EOS can auto-generate one if you
## omit it, but that path is untested here — see SETUP_EOS.md — so this
## always asks for an explicit code, same as the reference GD-EOS demo.)
func host_game_async(room_code: String) -> Error:
	if room_code.is_empty():
		return ERR_INVALID_PARAMETER
	if not await login_async():
		return ERR_UNAUTHORIZED

	var create_options := EOSLobby_CreateLobbyOptions.new()
	create_options.lobby_id = room_code
	create_options.local_user_id = _local_user_id
	create_options.max_lobby_members = MAX_PLAYERS
	create_options.bucket_id = LOBBY_BUCKET_ID
	create_options.permission_level = EOSLobby.LPL_PUBLICADVERTISED  # searchable/listable, not just join-by-code
	create_options.presence_enabled = false
	create_options.enable_join_by_id = true

	var create_result: EOSLobby_CreateLobbyCallbackInfo = await EOSLobby.create_lobby(create_options)
	if create_result.result_code != EOS.Success:
		push_error("Création du salon EOS échouée : %s" % EOS.result_to_string(create_result.result_code))
		return ERR_CANT_CREATE

	current_room_code = create_result.lobby_id
	print("[NetworkManager] Salon EOS cree : '%s' (owner = %s)" % [current_room_code, _local_user_id.to_string()])

	_peer = EOSMultiplayerPeer.new()
	var peer_err := _peer.create_server(SOCKET_ID)
	if peer_err != OK:
		push_error("EOSMultiplayerPeer.create_server a échoué (%s)" % error_string(peer_err))
		EOSLobby.destroy_lobby(_local_user_id, current_room_code)
		current_room_code = ""
		return peer_err

	print("[NetworkManager] EOSMultiplayerPeer (server) demarre sur le socket '%s'." % SOCKET_ID)
	use_peer(_peer)
	is_server = true
	_register_player(1, local_player_name)
	submit_hat(Profile.hat())
	return OK


func join_game_async(room_code: String) -> Error:
	if room_code.is_empty():
		return ERR_INVALID_PARAMETER
	if not await login_async():
		return ERR_UNAUTHORIZED

	var join_options := EOSLobby_JoinLobbyByIdOptions.new()
	join_options.lobby_id = room_code
	join_options.local_user_id = _local_user_id
	join_options.presence_enabled = false

	var join_result: EOSLobby_JoinLobbyByIdCallbackInfo = await EOSLobby.join_lobby_by_id(join_options)
	if join_result.result_code != EOS.Success:
		push_error("Impossible de rejoindre '%s' : %s" % [room_code, EOS.result_to_string(join_result.result_code)])
		return ERR_CANT_CONNECT

	var details := EOSLobby.copy_lobby_details(join_result.lobby_id, _local_user_id)
	if not is_instance_valid(details):
		push_error("Details du salon introuvables : %s" % EOS.result_to_string(EOS.get_last_result_code()))
		return ERR_CANT_CONNECT
	var owner_id := details.get_lobby_owner()

	current_room_code = join_result.lobby_id
	print("[NetworkManager] Salon '%s' rejoint. Owner product user id = %s" % [current_room_code, owner_id.to_string()])

	_peer = EOSMultiplayerPeer.new()
	var peer_err := _peer.create_client(SOCKET_ID, owner_id)
	if peer_err != OK:
		push_error("EOSMultiplayerPeer.create_client a échoué (%s)" % error_string(peer_err))
		EOSLobby.leave_lobby(_local_user_id, current_room_code)
		current_room_code = ""
		return peer_err

	print("[NetworkManager] EOSMultiplayerPeer (client) connecte au socket '%s'." % SOCKET_ID)
	use_peer(_peer)
	is_server = false
	return OK


## Returns open rooms as an Array of {"id": String, "members": int,
## "max_members": int}, newest search each call (does not cache). Empty
## array on failure or if nothing is open right now — not distinguished,
## since the UI treats both the same way ("no games found").
func search_rooms_async() -> Array:
	if not await login_async():
		return []

	var search := EOSLobby.create_lobby_search(20)
	if not is_instance_valid(search):
		return []
	var bucket_attr := EOSLobby_AttributeData.make(EOSLobby.get_LOBBY_SEARCH_BUCKET_ID(), LOBBY_BUCKET_ID)
	search.set_parameter(bucket_attr, EOS.CO_EQUAL)

	# find() has no dedicated result struct in this plugin version (unlike
	# create_lobby/join_lobby_by_id) — same pattern as create_device_id, so
	# it resolves straight to an EOS.Result. Results themselves are then
	# pulled from the search object with the calls below.
	var find_result: EOS.Result = await search.find(_local_user_id)
	if find_result != EOS.Success:
		push_error("Recherche de salons échouée : %s" % EOS.result_to_string(find_result))
		return []

	var rooms: Array = []
	for i in search.get_search_result_count():
		var details := search.copy_search_result_by_index(i)
		if not is_instance_valid(details):
			continue
		var info := details.copy_info()
		if not is_instance_valid(info):
			continue
		rooms.append({
			"id": info.lobby_id,
			"members": info.max_members - info.available_slots,
			"max_members": info.max_members,
		})
	return rooms


## Installs `peer` as the session's transport, wrapped so packets over
## EOS's 1170-byte limit are split instead of lost (fragmenting_peer.gd).
## The dev tests pass their ENet peer here too: same stack as the game.
func use_peer(peer: MultiplayerPeer) -> void:
	multiplayer.multiplayer_peer = FragmentingPeer.new(peer)


## The transport under the wrapper (an ENet test's throttle settings).
func raw_peer() -> MultiplayerPeer:
	var peer := multiplayer.multiplayer_peer
	return peer.inner if peer is FragmentingPeer else peer


## What a player may be called: trimmed, no line breaks, MAX_NAME_LENGTH
## characters at most, never empty.
static func clean_name(raw: String, fallback: String = "Joueur") -> String:
	var text := raw.replace("
", " ").replace("
", " ").replace("	", " ").strip_edges()
	text = text.left(MAX_NAME_LENGTH).strip_edges()
	return text if not text.is_empty() else fallback


# -------------------------------------------------------------------
# UNCHANGED from the LAN version.
# -------------------------------------------------------------------

func _on_peer_connected(id: int) -> void:
	print("[NetworkManager] peer_connected : ", id)


func _on_peer_disconnected(id: int) -> void:
	print("[NetworkManager] peer_disconnected : ", id)
	if players.has(id):
		players.erase(id)
		player_list_changed.emit()
	if is_server:
		CallManager.handle_peer_disconnected(id)


func _on_connected_to_server() -> void:
	connected_to_server.emit()
	_submit_name.rpc_id(1, local_player_name)
	submit_hat(Profile.hat())


func _on_connection_failed() -> void:
	connection_failed.emit("La connexion P2P a échoué.")


func _on_server_disconnected() -> void:
	server_disconnected.emit()
	players.clear()
	# Deferred: this fires from inside SceneMultiplayer's poll, don't swap
	# the peer under it.
	leave_session.call_deferred("La connexion avec l'hôte a été perdue (il a peut-être quitté la partie).")


## Leaves the current game WITHOUT quitting (the pause menu's "Quitter la
## partie", or the host gone): closes the connection, leaves the EOS lobby
## (the host destroys it: everyone else is sent back too), resets the
## match and the phone, back to the main menu. `reason` is shown there.
func leave_session(reason: String = "") -> void:
	if _leaving:
		return
	_leaving = true
	last_leave_reason = reason
	Transition.cancel()  # a scene change still fading must not load a game scene now
	if reason.is_empty():
		save_last_room("")  # left on purpose: nothing to come back to
	print("[NetworkManager] quitte la partie%s" % ("" if reason.is_empty() else " : " + reason))
	if is_instance_valid(_local_user_id) and not current_room_code.is_empty():
		if is_server:
			EOSLobby.destroy_lobby(_local_user_id, current_room_code)
		else:
			EOSLobby.leave_lobby(_local_user_id, current_room_code)
	current_room_code = ""
	var peer := multiplayer.multiplayer_peer
	if peer != null and not peer is OfflineMultiplayerPeer:
		peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	_peer = null
	is_server = false
	players.clear()
	player_list_changed.emit()
	CallManager.reset_session()
	GameManager.reset_session()
	Engine.time_scale = 1.0
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().change_scene_to_file(MENU_SCENE)
	_leaving = false


## The room this player last JOINED (user://settings.cfg [player]
## last_room), so the menu can offer to go back into it after a crash or a
## lost connection (main.gd, GameManager's RECONNECTION). "" = none; cleared
## when leaving on purpose. Never read or written headless (the dev tests).
const SETTINGS_PATH := "user://settings.cfg"


static func saved_last_room() -> String:
	if DisplayServer.get_name() == "headless":
		return ""
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return ""
	return str(cfg.get_value("player", "last_room", ""))


static func save_last_room(room_code: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)  # keep the other sections
	cfg.set_value("player", "last_room", room_code)
	cfg.save(SETTINGS_PATH)


## True while connected to a game (host or client).
func in_session() -> bool:
	var peer := multiplayer.multiplayer_peer
	return peer != null and not peer is OfflineMultiplayerPeer 		and peer.get_connection_status() != MultiplayerPeer.CONNECTION_DISCONNECTED


@rpc("any_peer", "call_local", "reliable")
func _submit_name(player_name: String) -> void:
	if not multiplayer.is_server():
		return
	var sender_id := multiplayer.get_remote_sender_id()
	if sender_id == 0:
		sender_id = 1
	_register_player(sender_id, player_name)


## My hat, for everyone (after my name; again whenever I change it).
func submit_hat(hat: String) -> void:
	_submit_hat.rpc_id(1, hat)


@rpc("any_peer", "call_local", "reliable")
func _submit_hat(hat: String) -> void:
	if not multiplayer.is_server():
		return
	var sender_id := multiplayer.get_remote_sender_id()
	if sender_id == 0:
		sender_id = 1
	hat = Profile.clean_hat(hat.left(24))
	if not players.has(sender_id) or players[sender_id].get("hat", "") == hat:
		return
	players[sender_id]["hat"] = hat
	_sync_player_list.rpc(players)


func _register_player(peer_id: int, player_name: String) -> void:
	player_name = clean_name(player_name, "Joueur %d" % (players.size() + 1))
	var room := _next_free_room()
	players[peer_id] = {"name": player_name, "room": room, "hat": ""}
	player_registered.emit(peer_id, player_name, room)
	_sync_player_list.rpc(players)


func _next_free_room() -> int:
	var used := []
	for p in players.values():
		used.append(p["room"])
	var room := 1
	while room in used:
		room += 1
	return room


@rpc("authority", "call_local", "reliable")
func _sync_player_list(new_players: Dictionary) -> void:
	players = new_players
	player_list_changed.emit()


# -------------------------------------------------------------------
# res://.env helper — same pattern GD-EOS's own demo uses, so real
# credentials never have to live in a script that might get committed.
# -------------------------------------------------------------------

func _cfg(key: String, fallback: String) -> String:
	var cfg_file := "res://.env"
	if not FileAccess.file_exists(cfg_file):
		return fallback
	var content := FileAccess.get_file_as_string(cfg_file)
	for line in content.split("\n"):
		line = line.strip_edges()
		if line.is_empty() or line.begins_with("#"):
			continue
		var kv := line.split("=", true, 1)
		if kv.size() != 2:
			continue
		if kv[0].strip_edges() == key:
			var v := kv[1].strip_edges()
			if v.length() >= 2 and v.begins_with("\"") and v.ends_with("\""):
				v = v.substr(1, v.length() - 2)
			return v
	return fallback


static func _eos_log_callback(category: String, message: String, level: EOS.LogLevel) -> void:
	var msg := "[%s]: %s" % [category, message]
	if level >= EOS.LOG_Info:
		print(msg)
	elif level >= EOS.LOG_Warning:
		print_rich("[color=yellow]%s[/color]" % msg)
	elif level >= EOS.LOG_Error:
		print_rich("[color=orange]%s[/color]" % msg)
	else:
		printerr(msg)

## NOTE on scripts/server.gd (the headless dedicated server):
## That script called NetworkManager.host_game(port, false) to run a
## SERVER-ONLY process — not itself a player, so it didn't take one of the
## game's slots. EOS's P2P lobby model doesn't have a direct equivalent:
## host_game_async() above always makes the host a player too, matching
## the old "quick local host" mode, not the dedicated-server mode. A real
## dedicated server on EOS is a separate, bigger piece of work (either
## EOSPlatform_Options.is_server plus the Sessions API instead of P2P
## Lobbies, or a hybrid that keeps a lobby but never spawns a Player for
## peer id 1). scripts/server.gd is left exactly as it was and will NOT
## run correctly against this file — say the word if you want a
## dedicated-server variant next.
