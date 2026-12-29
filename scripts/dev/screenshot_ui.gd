extends Node
## Dev-only: saves screenshots of the phone UI so its layout can be checked
## without playing (run WINDOWED — headless has no renderer):
##
##     godot --path . res://scripts/dev/screenshot_ui.tscn
##
## Writes user://screenshots/phone_room.png and phone_minigame.png: the
## phone open with fake players, during a fake incoming call (so the call
## strip shows too). Offline, nothing is sent anywhere.

const Profile := preload("res://scripts/profile.gd")
const MatchAwards := preload("res://scripts/match_awards.gd")
const SCENES := {
	"phone_room": "res://scenes/room.tscn",
	"phone_minigame": "res://scenes/minigame_two_buttons.tscn",
}

## Decor views without any UI: [scene, player feet position, point looked at].
const VIEWS := {
	"view_room_spawn": ["res://scenes/room.tscn", Vector3(0, 0, 1.6), Vector3(0, 1.1, -2.5)],
	"view_room_phone": ["res://scenes/room.tscn", Vector3(0.1, 0, -1.0), Vector3(0, 1.1, -2.3)],
	"view_room_phone_close": ["res://scenes/room.tscn", Vector3(0.35, 0, -1.45), Vector3(0, 0.92, -2.22)],
	"view_room_lamp": ["res://scenes/room.tscn", Vector3(0.3, 0, -0.9), Vector3(0, 2.0, -2.0)],
	"view_room_door": ["res://scenes/room.tscn", Vector3(-1.5, 0, 0.5), Vector3(3.0, 1.0, 1.0)],
	"view_room_back": ["res://scenes/room.tscn", Vector3(0.5, 0, -1.2), Vector3(-1.0, 1.0, 2.5)],
	"view_room_west": ["res://scenes/room.tscn", Vector3(0.6, 0, 0.6), Vector3(-3.0, 1.1, -0.5)],
	"view_room_desk": ["res://scenes/room.tscn", Vector3(-1.5, 0, -0.2), Vector3(-3.0, 1.0, -0.5)],
	"view_room_northwest": ["res://scenes/room.tscn", Vector3(0.3, 0, 0.3), Vector3(-2.4, 1.1, -2.4)],
	"view_room_northeast": ["res://scenes/room.tscn", Vector3(-0.6, 0, 0.9), Vector3(2.6, 1.0, -1.5)],
	"view_room_lounge": ["res://scenes/room.tscn", Vector3(1.0, 0, -0.6), Vector3(-1.4, 0.8, 2.3)],
	"view_room_ceiling": ["res://scenes/room.tscn", Vector3(0.5, 0, -1.6), Vector3(-0.5, 2.6, 1.5)],
	"view_minigame_spawn": ["res://scenes/minigame_two_buttons.tscn", Vector3(0, 0, 1.6), Vector3(0, 1.0, -2.5)],
	"view_minigame_sign": ["res://scenes/minigame_two_buttons.tscn", Vector3(0, 0, -1.2), Vector3(0, 1.4, 2.5)],
	"view_slots_spawn": ["res://scenes/minigame_slot_machine.tscn", Vector3(0, 0, 1.6), Vector3(0, 1.0, -2.5)],
	"view_slots_side": ["res://scenes/minigame_slot_machine.tscn", Vector3(1.6, 0, 0.9), Vector3(0, 1.1, -0.35)],
	"view_slots_back": ["res://scenes/minigame_slot_machine.tscn", Vector3(0.4, 0, -1.6), Vector3(-0.5, 1.2, 2.5)],
}

## Slot machine shows, all from the same spot in front of the machine:
## slot_idle, slot_spin (reel mid-deceleration), slot_result (+5 popping),
## slot_jackpot, slot_dejackpot, slot_announce (someone else's jackpot).
const SLOT_SCENE := "res://scenes/minigame_slot_machine.tscn"
const SLOT_STAND := Vector3(0.3, 0, 1.75)
const SLOT_LOOK := Vector3(0, 1.4, -0.35)


func _ready() -> void:
	# The game starts fullscreen; keep shots comparable (--size=1920x1080 for another size).
	var size := Vector2i(1280, 720)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--size="):
			var wh := arg.get_slice("=", 1).split("x")
			size = Vector2i(int(wh[0]), int(wh[1]))
	WindowMode.force_windowed(size)
	Transition.enabled = false  # scene changes at once: no fade in a shot or a timing
	_run.call_deferred()


func _run() -> void:
	var out_dir := ProjectSettings.globalize_path("user://screenshots")
	DirAccess.make_dir_recursive_absolute(out_dir)
	if "--house-only" in OS.get_cmdline_user_args():
		await _house_shots(out_dir)
		await _pair_shots(out_dir)
		get_tree().quit()
		return
	if "--pair-only" in OS.get_cmdline_user_args():
		await _pair_shots(out_dir)
		get_tree().quit()
		return
	if "--recap-only" in OS.get_cmdline_user_args():
		await _recap_shots(out_dir)
		get_tree().quit()
		return
	if "--shove-only" in OS.get_cmdline_user_args():
		await _shove_shots(out_dir)
		get_tree().quit()
		return
	if "--score-only" in OS.get_cmdline_user_args():
		await _score_shots(out_dir)
		get_tree().quit()
		return
	if "--vote-only" in OS.get_cmdline_user_args():
		await _vote_shots(out_dir)
		get_tree().quit()
		return
	if "--middle-only" in OS.get_cmdline_user_args():
		await _middle_shots(out_dir)
		get_tree().quit()
		return
	if "--paire-only" in OS.get_cmdline_user_args():
		await _paire_shots(out_dir)
		get_tree().quit()
		return
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--party="):  # the mini-games of 2026-12-29
			var party := Node.new()
			party.set_script(load("res://scripts/dev/party_shots.gd"))
			party.ui = self
			party.out_dir = out_dir
			add_child(party)
			await party.run(arg.get_slice("=", 1))
			get_tree().quit()
			return
	if "--clown-only" in OS.get_cmdline_user_args():
		await _clown_shots(out_dir)
		get_tree().quit()
		return
	if "--roulette-only" in OS.get_cmdline_user_args():
		await _roulette_shots(out_dir)
		get_tree().quit()
		return
	if "--radio-only" in OS.get_cmdline_user_args():
		await _radio_shots(out_dir)
		get_tree().quit()
		return
	if "--chairs-only" in OS.get_cmdline_user_args():
		await _chairs_shots(out_dir)
		get_tree().quit()
		return
	if "--blackjack-only" in OS.get_cmdline_user_args():
		await _blackjack_shots(out_dir)
		get_tree().quit()
		return
	if "--bomb-only" in OS.get_cmdline_user_args():
		await _bomb_shots(out_dir)
		get_tree().quit()
		return
	if "--intro-only" in OS.get_cmdline_user_args():
		await _intro_shots(out_dir)
		get_tree().quit()
		return
	NetworkManager.players = {1: {"name": "Moi", "room": 1}, 2: {"name": "Arnaqueur_42", "room": 2}}
	if "--menu-only" in OS.get_cmdline_user_args():
		await _menu_shots(out_dir)
		get_tree().quit()
		return
	if "--options-only" in OS.get_cmdline_user_args():
		await _options_shots(out_dir)
		get_tree().quit()
		return
	if "--lobby-only" in OS.get_cmdline_user_args():
		await _lobby_shots(out_dir)
		get_tree().quit()
		return

	await _menu_shots(out_dir)
	await _options_shots(out_dir)

	# The room with its match overlay (lobby screen) up.
	var lobby: Node = load("res://scenes/room.tscn").instantiate()
	add_child(lobby)
	await _save(out_dir, "ui_lobby", 20)
	await _lobby_shots(out_dir)

	# Same room, overlay hidden, calling someone: handset in hand + bubble.
	var lobby_player: Node = lobby.get_node("Player")
	lobby_player._game_ui._hidden_by_player = true
	lobby_player._game_ui._redraw()
	CallManager._set_local(CallManager.State.CALLING, 2)
	await _save(out_dir, "ui_call_handset", 30)
	CallManager._set_local(CallManager.State.IDLE, -1)
	lobby.queue_free()
	await get_tree().process_frame

	for view_name in VIEWS:
		var v: Array = VIEWS[view_name]
		var scene: Node = load(v[0]).instantiate()
		add_child(scene)
		var player: Node = scene.get_node("Player")
		for i in 3:
			await get_tree().process_frame
		if player._game_ui:
			player._game_ui._hidden_by_player = true
			player._game_ui._redraw()
		player.global_position = v[1]
		var to_target: Vector3 = v[2] - (v[1] + Vector3(0, 1.6, 0))
		player.rotation = Vector3(0, atan2(-to_target.x, -to_target.z), 0)
		player.head.rotation.x = atan2(to_target.y, Vector2(to_target.x, to_target.z).length())
		for i in 20:  # let shadows / glow settle
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var view_path := out_dir.path_join(view_name + ".png")
		get_viewport().get_texture().get_image().save_png(view_path)
		print("SCREENSHOT ", view_path)
		scene.queue_free()
		await get_tree().process_frame
	await _slot_shots(out_dir)
	await _house_shots(out_dir)
	await _pair_shots(out_dir)
	await _radio_shots(out_dir)
	await _roulette_shots(out_dir)
	await _clown_shots(out_dir)
	await _paire_shots(out_dir)
	await _middle_shots(out_dir)
	await _vote_shots(out_dir)
	await _recap_shots(out_dir)
	await _bomb_shots(out_dir)
	await _blackjack_shots(out_dir)
	await _chairs_shots(out_dir)
	await _intro_shots(out_dir)
	if "--views-only" in OS.get_cmdline_user_args():
		get_tree().quit()
		return

	NetworkManager.players = {
		1: {"name": "Moi", "room": 1},
		2: {"name": "Arnaqueur_42", "room": 2},
		3: {"name": "Mamie Ginette", "room": 3},
	}
	CallManager.roster_states = {1: CallManager.State.RINGING, 2: CallManager.State.CALLING, 3: CallManager.State.IDLE}

	for shot_name in SCENES:
		var scene: Node = load(SCENES[shot_name]).instantiate()
		add_child(scene)
		var player: Node = scene.get_node("Player")
		for i in 5:
			await get_tree().process_frame
		if player._game_ui:
			player._game_ui._hidden_by_player = true
			player._game_ui._redraw()
		CallManager._set_local(CallManager.State.RINGING, 2)  # fake incoming call from player 2
		player._call_ui.open()
		for i in 5:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var path := out_dir.path_join(shot_name + ".png")
		get_viewport().get_texture().get_image().save_png(path)
		print("SCREENSHOT ", path)
		CallManager._set_local(CallManager.State.IDLE, -1)
		scene.queue_free()
		await get_tree().process_frame

	# The score bubble, as seen from the mini-game's spawn point, with fake
	# match totals (before this mini-game) and points made in it.
	GameManager.state["scores"] = {"1": 30, "2": 42, "3": 12}
	var minigame: Node = load("res://scenes/minigame_two_buttons.tscn").instantiate()
	add_child(minigame)
	for i in 5:
		await get_tree().process_frame
	minigame._score_bubble.set_points({1: 9, 2: 3, 3: 6}, {1: 3, 2: 0, 3: 6})
	minigame._play_press_effect(minigame.CHOICE_COOPERATE)  # captured mid-flash (no redraw over the fake scores)
	for i in 5:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var bubble_path := out_dir.path_join("score_bubble.png")
	get_viewport().get_texture().get_image().save_png(bubble_path)
	print("SCREENSHOT ", bubble_path)
	get_tree().quit()


## The main menu (forced to its menu screen, whatever the EOS login is
## doing), my rat with a hat, then a locked one.
func _menu_shots(out_dir: String) -> void:
	Profile.persistent = false
	Profile._data = {"xp": 640, "hat": "cowboy", "matches": 4, "wins": 1}
	var menu: Control = load("res://scenes/main.tscn").instantiate()
	add_child(menu)
	await get_tree().process_frame
	# The login finishing would rebuild the screen under our feet.
	menu._show_boot_screen()
	menu.set_process(false)
	menu._boot_bar.value = 0.64
	menu._status_label.text = "Chargement... 64 %"
	await _save(out_dir, "ui_boot", 5)
	menu._boot_bar = null  # not to be redrawn when EOS answers or the loading ends
	menu._show_menu_screen()
	await _save(out_dir, "ui_menu", 40)
	var card: Node = menu._side.get_child(menu._side.get_child_count() - 1)
	card.stage.spin = 0.0
	for i in Profile.HATS.size():
		card.show_hat(i)
		card.stage.rats[0].outfit.set_hat(Profile.HATS[i][0])
		card.stage.rats[0].rotation.y = 0.5
		await get_tree().create_timer(0.6).timeout
		await _save(out_dir, "ui_hat_%02d" % i, 2)
	menu.queue_free()
	Profile.read_again()
	await get_tree().process_frame


## The lobby with its game tiles (one taken out: dimmed), and the
## scoreboard with the played game's icon. Fake state, restored after.
func _lobby_shots(out_dir: String) -> void:
	var saved_players: Dictionary = NetworkManager.players.duplicate(true)
	var saved_state: Dictionary = GameManager.state.duplicate(true)
	NetworkManager.players = {
		1: {"name": "Moi", "room": 1}, 2: {"name": "Arnaqueur_42", "room": 2},
		3: {"name": "Mamie Ginette", "room": 3}, 4: {"name": "Le Neveu", "room": 4},
		5: {"name": "Tyron", "room": 5}, 6: {"name": "Kazurudo", "room": 6}, 7: {"name": "NeneKiffeur", "room": 7}, 8: {"name": "Crystal_Enjoy_16", "room": 8},
	}
	GameManager.state["selected_games"] = GameManager.MINIGAME_SCENES.keys().slice(0, 11)
	var saved_code := NetworkManager.current_room_code
	NetworkManager.current_room_code = "ROOM-4821"
	var lobby: Node = load("res://scenes/room.tscn").instantiate()
	add_child(lobby)
	await _save(out_dir, "ui_lobby_tiles", 40)
	GameManager.state["match_state"] = GameManager.MatchState.SCOREBOARD
	GameManager.state["current_round"] = 3
	GameManager.state["current_game_id"] = "Game_C"
	GameManager.state["scores"] = {"1": 24, "2": 22, "3": 9, "4": 12, "5": 3, "6": 17, "7": 0, "8": 11}
	GameManager.state["last_round_scores"] = {"1": 10, "2": 0, "3": -2, "4": -2, "5": 0, "6": 4, "7": 0, "8": 2}
	GameManager.state["event"] = "double"
	GameManager.state["ready"] = [2, 5]
	GameManager.state["scoreboard_seconds_left"] = 22.0
	GameManager._state_received_ms = Time.get_ticks_msec()
	GameManager.state_changed.emit()
	await get_tree().create_timer(1.2).timeout
	await _save(out_dir, "ui_scoreboard_gains", 1)
	await get_tree().create_timer(2.6).timeout
	await _save(out_dir, "ui_scoreboard_icon", 1)
	# The tutorial before a round (2026-10-19): the next game's rules.
	GameManager.state["match_state"] = GameManager.MatchState.TUTORIAL
	GameManager.state["current_round"] = 4
	GameManager.state["current_game_id"] = "Game_E"
	GameManager.state["tutorial_seconds_left"] = 12.0
	GameManager._state_received_ms = Time.get_ticks_msec()
	GameManager.state_changed.emit()
	GameManager.state["event"] = "big_heads"
	GameManager.state_changed.emit()
	await _save(out_dir, "ui_tutorial", 40)
	NetworkManager.current_room_code = saved_code
	lobby.queue_free()
	await get_tree().process_frame
	GameManager.state = saved_state
	NetworkManager.players = saved_players


## The sound options: the main menu's OPTIONS screen, and the in-game
## overlay (O) over the lobby room.
func _options_shots(out_dir: String) -> void:
	var menu: Control = load("res://scenes/main.tscn").instantiate()
	add_child(menu)
	await get_tree().process_frame
	menu._show_options_screen()
	await _save(out_dir, "ui_options_menu", 10)
	var tabs: TabContainer = menu.find_child("OptionsTabs", true, false)
	tabs.current_tab = 1
	await _save(out_dir, "ui_options_controls", 10)
	tabs.current_tab = 2
	await _save(out_dir, "ui_options_display", 10)
	menu.queue_free()
	await get_tree().process_frame
	var lobby: Node = load("res://scenes/room.tscn").instantiate()
	add_child(lobby)
	for i in 5:
		await get_tree().process_frame
	var player: Node = lobby.get_node("Player")
	player._game_ui._hidden_by_player = true
	player._game_ui._redraw()
	player._options_ui.open()
	await _save(out_dir, "ui_options_game", 20)
	lobby.queue_free()
	await get_tree().process_frame
	# Tab held in a mini-game: the match scores + the voices (scoreboard_peek.gd).
	var saved_state: Dictionary = GameManager.state.duplicate(true)
	NetworkManager.players = {1: {"name": "Moi", "room": 1}, 2: {"name": "Arnaqueur_42", "room": 2}, 3: {"name": "Mamie Ginette", "room": 3}}
	GameManager.state["current_round"] = 5
	GameManager.state["current_game_id"] = "Game_A"
	GameManager.state["match_state"] = GameManager.MatchState.GAME_ROUND  # the rules column
	GameManager.state["scores"] = {"1": 14, "2": 22, "3": 9}
	var game: Node = load("res://scenes/minigame_two_buttons.tscn").instantiate()
	add_child(game)
	for i in 10:
		await get_tree().process_frame
	await _save(out_dir, "two_buttons_bubble", 10)
	Input.action_press("scoreboard")
	await _save(out_dir, "ui_scoreboard_peek", 10)
	Input.action_release("scoreboard")
	game.queue_free()
	await get_tree().process_frame
	GameManager.state = saved_state


func _slot_shots(out_dir: String) -> void:
	GameManager.state["scores"] = {"1": 30, "2": 42}
	var shows := {
		"slot_idle": func(_v): pass,
		"slot_spin": func(v):
			v.start_spin()
			await get_tree().create_timer(0.3).timeout
			v.stop_on(5)
			await get_tree().create_timer(0.8).timeout,
		"slot_result": func(v):
			v.start_spin()
			v.stop_on(5)
			await v.reel_stopped
			await get_tree().create_timer(0.3).timeout,
		"slot_jackpot": func(v):
			v.play_result_fx(67)
			await get_tree().create_timer(0.55).timeout,
		"slot_dejackpot": func(v):
			v.play_result_fx(-67)
			await get_tree().create_timer(0.45).timeout,
	}
	for shot_name in shows:
		var scene := await _slot_scene()
		await shows[shot_name].call(scene._view)
		await _save(out_dir, shot_name, 0)
		scene.queue_free()
		await get_tree().process_frame
	var scene := await _slot_scene()
	scene._rpc_announce(2, 67)
	await _save(out_dir, "slot_announce", 10)
	scene.queue_free()
	await get_tree().process_frame


func _slot_scene() -> Node:
	var scene: Node = load(SLOT_SCENE).instantiate()
	add_child(scene)
	var player: Node = scene.get_node("Player")
	for i in 3:
		await get_tree().process_frame
	scene._sync_state({"phase": "play", "seconds_left": 31.0, "totals": {2: 12}, "last_gains": {2: 5}, "spins": {2: 4}})
	player.global_position = SLOT_STAND
	var to_target: Vector3 = SLOT_LOOK - (SLOT_STAND + Vector3(0, 1.6, 0))
	player.rotation = Vector3(0, atan2(-to_target.x, -to_target.z), 0)
	player.head.rotation.x = atan2(to_target.y, Vector2(to_target.x, to_target.z).length())
	for i in 20:
		await get_tree().process_frame
	return scene


func _save(out_dir: String, shot_name: String, frames: int) -> void:
	for i in frames:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var path := out_dir.path_join(shot_name + ".png")
	get_viewport().get_texture().get_image().save_png(path)
	print("SCREENSHOT ", path)


# =======================================================================
# The shared house (hall + rooms, doors, rats) — the "Hall libre" scene
# =======================================================================

const HALL_SCENE := "res://scenes/minigame_hall_free.tscn"
const House := preload("res://scripts/house/house.gd")
const RatAvatar := preload("res://scripts/house/rat_avatar.gd")


func _house_shots(out_dir: String) -> void:
	NetworkManager.players = {
		1: {"name": "Moi", "room": 1},
		2: {"name": "Arnaqueur_42", "room": 2},
		3: {"name": "Mamie Ginette", "room": 3},
	}
	var scene: Node = load(HALL_SCENE).instantiate()
	add_child(scene)
	for i in 3:
		await get_tree().process_frame
	var house: Node3D = scene.house
	var player: Node = scene.get_node("Player")
	# Doors 1 (mine, through the real request) and 2 open, 3 shut.
	house.doors.interact_with(house.door_nodes[1])
	house.doors.open_rooms.append(2)
	house.doors._broadcast()
	for i in 60:  # the leaves finish swinging
		await get_tree().process_frame
	var d1: float = House.door_world_z(1)
	var d3: float = House.door_world_z(3)
	var r1: Transform3D = House.room_transform(1)
	var shots := [
		["house_hall_from_door", Vector3(-1.7, 0, d1), Vector3(1.0, 1.3, 9.0)],
		["house_hall_end_to_end", Vector3(0.3, 0, -9.7), Vector3(0, 1.4, 10.4)],
		["house_hall_reverse", Vector3(-0.3, 0, 9.6), Vector3(0, 1.8, -10.4)],
		["house_door_open_hall_side", Vector3(0.6, 0, d1 + 0.4), Vector3(-2.3, 1.1, d1)],
		["house_door_open_room_side", r1 * Vector3(0.6, 0, 1.4), r1 * Vector3(3.0, 1.0, 0.9)],
		["house_door_closed_hall_side", Vector3(0.5, 0, d3 - 0.4), Vector3(-2.3, 1.3, d3)],
		["house_room_from_hall", Vector3(1.2, 0, d1 - 0.2), r1 * Vector3(-1.0, 1.0, -1.5)],
	]
	for shot in shots:
		await _house_view(player, shot[1], shot[2])
		await _save(out_dir, shot[0], 0)

	# Rats: Arnaqueur_42 in the hall, in front of me.
	var rat: Node3D = house.avatars.avatars[2]
	var me := Vector3(0.0, 0, 2.7)
	await _house_view(player, me, Vector3(0, 1.05, 4.4))
	# yaw 0 = facing -z, toward me.
	for shot in [["rat_front", 0.0, 0.0, false], ["rat_profile", -PI / 2.0, 0.0, false],
			["rat_look_up", 0.3, 0.6, false], ["rat_phone", 0.5, 0.0, true]]:
		CallManager.roster_states[2] = CallManager.State.IN_CALL if shot[3] else CallManager.State.IDLE
		await _hold_rat(rat, Vector3(0, 0, 4.4), shot[1], shot[2], 0.0, 1.0)
		await _save(out_dir, shot[0], 0)
	CallManager.roster_states[2] = CallManager.State.IDLE
	# Close-up of the face (jacket collar, sunglasses).
	await _house_view(player, Vector3(0.15, 0, 3.55), Vector3(0, 1.45, 4.4))
	await _hold_rat(rat, Vector3(0, 0, 4.4), 0.25, 0.1, 0.0, 1.0)
	await _save(out_dir, "rat_closeup", 0)
	await _house_view(player, me, Vector3(0, 1.05, 4.4))
	# Every emote (flags as avatar_sync.gd sends them), mid-way.
	for i in range(1, RatAvatar.EMOTE_COUNT + 1):
		await _hold_rat(rat, Vector3(0, 0, 4.4), 0.3, 0.0, 0.0, 1.8, (i << 4) | i)
		await _save(out_dir, "rat_emote_%d_%s" % [i, RatAvatar.emote_id(i)], 0)
		await _hold_rat(rat, Vector3(0, 0, 4.4), 0.3, 0.0, 0.0, 0.3, 0)
	# "La danse du dragon" is built in code: both ends of its swing, and the middle.
	for shot in [["left", 0.42], ["middle", 0.63], ["right", 0.84]]:
		await _hold_rat(rat, Vector3(0, 0, 4.4), 0.3, 0.0, 0.0, 0.3, 0)
		await _hold_rat(rat, Vector3(0, 0, 4.4), 0.3, 0.0, 0.0, 0.3 + shot[1], (7 << 4) | 6)
		await _save(out_dir, "rat_dragon_%s" % shot[0], 0)
	await _hold_rat(rat, Vector3(0, 0, 4.4), 0.3, 0.0, 0.0, 0.3, 0)
	# The wheel, held open on "Disco"; then the H grid.
	var wheel: CanvasLayer = house.emote_wheel
	if wheel:
		wheel.open()
		for i in 3:  # open() warps the mouse (a motion event): select after it
			await get_tree().process_frame
		wheel.select_at(wheel._center() + wheel._sector_dir(1) * 150.0)
		await _save(out_dir, "ui_emote_wheel", 0)
		wheel.close(false)
	var grid: CanvasLayer = house.emote_grid
	if grid:
		grid.open()
		await _save(out_dir, "ui_emote_grid", 3)
		grid.close()
	# Walking across, seen from the side.
	await _walk_rat(rat, Vector3(-1.6, 0, 4.4), Vector3(1.6, 0, 4.4), 1.4, 1.2)
	await _save(out_dir, "rat_walk", 0)
	await _walk_rat(rat, Vector3(1.8, 0, 6.5), Vector3(-1.8, 0, 3.0), 3.5, 0.75)
	await _save(out_dir, "rat_run", 0)
	scene.queue_free()
	await get_tree().process_frame


# =======================================================================
# "Pair ou impair" (minigame_pair_impair.gd): the rule in my room's bubble,
# the hall during the round (final countdown), the count, both verdicts.
# =======================================================================

const PAIR_SCENE := "res://scenes/minigame_pair_impair.tscn"


func _pair_shots(out_dir: String) -> void:
	NetworkManager.players = {
		1: {"name": "Moi", "room": 1},
		2: {"name": "Arnaqueur_42", "room": 2},
		3: {"name": "Mamie Ginette", "room": 3},
	}
	GameManager.state["scores"] = {"1": 12, "2": 18, "3": 7}
	var scene: Node = load(PAIR_SCENE).instantiate()
	add_child(scene)
	for i in 3:
		await get_tree().process_frame
	scene._time_left = 999.0  # the offline "server" never reaches 0:00 by itself here
	var pi_script: Script = scene.get_script()
	var house: Node3D = scene.house
	var player: Node = scene.get_node("Player")
	var r1: Transform3D = House.room_transform(1)
	var spawn: Vector3 = House.spawn_transform(1).origin
	var bubble_at: Vector3 = r1 * pi_script.BUBBLE_POSITION + Vector3(0, -0.1, 0)

	# The rule, from my spawn point.
	scene._sync_state(_pair_state(pi_script, "play", 41.0, 0.0, 0))
	await _house_view(player, spawn, bubble_at)
	await _save(out_dir, "pair_rule_bubble", 5)

	# The hall during the round: my door and 2, 3 open, two rats out, the
	# last seconds (red clock).
	house.doors.interact_with(house.door_nodes[1])
	house.doors.open_rooms.append(2)
	house.doors.open_rooms.append(3)
	house.doors._broadcast()
	for i in 60:  # the leaves finish swinging
		await get_tree().process_frame
	var d1: float = House.door_world_z(1)
	CallManager.roster_states = {2: CallManager.State.IN_CALL, 3: CallManager.State.IN_CALL}
	var rats := [[house.avatars.avatars[2], Vector3(0.4, 0, d1 + 2.6), 0.2], [house.avatars.avatars[3], Vector3(-0.8, 0, d1 + 4.6), -0.5]]
	for i in 25:
		for r in rats:
			r[0].push_snapshot({"seq": r[0]._last_seq + 1, "time": Time.get_ticks_msec(), "pos": r[1], "yaw": r[2], "pitch": 0.0, "speed": 0.0})
		if i == 10:
			scene._sync_state(_pair_state(pi_script, "play", 7.35, 0.0, 0))
		await get_tree().create_timer(0.05).timeout
	await _house_view(player, Vector3(-0.9, 0, d1 + 0.2), Vector3(0.6, 1.1, d1 + 8.0))
	await _save(out_dir, "pair_hall_round", 0)
	CallManager.roster_states = {}

	# Back in my room: the count (2 of 3 doors so far), then the verdicts.
	await _house_view(player, spawn, bubble_at)
	var step: float = pi_script.COUNT_STEP_SECONDS
	var intro: float = pi_script.COUNT_INTRO_SECONDS
	scene._sync_state(_pair_state(pi_script, "counting", 0.0, intro + step * 1.3, 3))
	await _save(out_dir, "pair_count", 5)
	scene._sync_state(_pair_state(pi_script, "counting", 0.0, intro + step * 3 + 0.6, 3))
	await _save(out_dir, "pair_verdict_odd", 5)
	scene._sync_state(_pair_state(pi_script, "counting", 0.0, intro + step * 2 + 0.6, 2))
	await _save(out_dir, "pair_verdict_even", 5)
	scene.queue_free()
	await get_tree().process_frame


# =======================================================================
# "La radio" (minigame_radio.gd): the radio and its bubble (a voice
# passing: lit), the answers sheet, the anonymous phone (+ an incoming call
# from a room), the reveal, the verdict; and the normal phone ("Chambre N —
# Name") for comparison.
# =======================================================================

const RADIO_SCENE := "res://scenes/minigame_radio.tscn"
const RADIO_STAND := Vector3(0.35, 0, 1.75)
const RADIO_LOOK := Vector3(0, 1.45, -0.4)


func _radio_shots(out_dir: String) -> void:
	NetworkManager.players = {
		1: {"name": "Moi", "room": 1},
		2: {"name": "Arnaqueur_42", "room": 2},
		3: {"name": "Mamie Ginette", "room": 3},
		4: {"name": "Jojo la Frite", "room": 4},
		5: {"name": "Dédé", "room": 5},
	}
	GameManager.state["scores"] = {}
	# The normal phone first: every line "Chambre N — Name".
	var room: Node = load("res://scenes/room.tscn").instantiate()
	add_child(room)
	for i in 5:
		await get_tree().process_frame
	var room_player: Node = room.get_node("Player")
	room_player._game_ui._hidden_by_player = true
	room_player._game_ui._redraw()
	CallManager.roster_states = {1: CallManager.State.IDLE, 2: CallManager.State.IN_CALL, 3: CallManager.State.IDLE, 4: CallManager.State.IDLE, 5: CallManager.State.CALLING}
	CallManager._set_local(CallManager.State.RINGING, 3)
	room_player._call_ui.open()
	await _save(out_dir, "radio_phone_named", 5)
	CallManager._set_local(CallManager.State.IDLE, -1)
	room.queue_free()
	await get_tree().process_frame

	var scene: Node = load(RADIO_SCENE).instantiate()
	add_child(scene)
	for i in 3:
		await get_tree().process_frame
	scene._time_left = 999.0  # the offline "server" never reaches 0:00 by itself here
	var player: Node = scene.get_node("Player")
	var radio_script: Script = scene.get_script()
	var play_state := {"phase": "play", "seconds_left": 74.0, "rooms": [1, 2, 3, 4, 5], "reveal_elapsed": 0.0,
		"table": [], "correct": {}, "points": {}}
	scene._sync_state(play_state)
	scene._rpc_private(3, {1: 4, 4: 2})
	scene.dev_play_show(false)  # a voice passing: the radio lit
	await _house_view(player, RADIO_STAND, RADIO_LOOK)
	await _save(out_dir, "radio_bubble", 20)

	# The answers sheet.
	scene.open_answers()
	await _save(out_dir, "radio_answers", 5)
	scene.close_answers()

	# The anonymous phone, someone calling from room 4.
	CallManager.anonymous = true
	CallManager.anon_self_id = CallManager.anon_id(3)
	CallManager.roster_states = {}
	for r in [1, 2, 3, 4, 5]:
		CallManager.roster_states[CallManager.anon_id(r)] = CallManager.State.IN_CALL if r == 2 else CallManager.State.IDLE
	CallManager._set_local(CallManager.State.RINGING, CallManager.anon_id(4))
	player._call_ui.open()
	await _save(out_dir, "radio_phone_anonymous", 5)
	player._call_ui.close()
	# In call (VoiceChannel unhooked: no real microphone for a screenshot).
	CallManager.local_state_changed.disconnect(VoiceChannel._on_call_state_changed)
	CallManager._set_local(CallManager.State.IN_CALL, CallManager.anon_id(4))
	await _save(out_dir, "radio_in_call", 10)
	CallManager._set_local(CallManager.State.IDLE, -1)
	CallManager.local_state_changed.connect(VoiceChannel._on_call_state_changed)
	for i in 40:  # the handset slides away
		await get_tree().process_frame
	CallManager.anonymous = false
	CallManager.anon_self_id = -1
	CallManager.roster_states = {}

	# The reveal (3 of 5 rooms so far), then the verdict (a tie).
	var table := []
	var secret := {1: 3, 2: 5, 3: 1, 4: 2, 5: 4}  # peer -> secret room
	for peer_id in secret:
		table.append({"room": secret[peer_id], "peer": peer_id, "name": NetworkManager.players[peer_id]["name"]})
	table.sort_custom(func(a, b): return a["room"] < b["room"])
	var intro: float = radio_script.REVEAL_INTRO_SECONDS
	var step: float = radio_script.REVEAL_STEP_SECONDS
	var reveal := {"phase": "reveal", "seconds_left": 0.0, "rooms": [1, 2, 3, 4, 5], "table": table,
		"correct": {1: 3, 2: 1, 3: 3, 4: 0, 5: 2}, "points": {1: radio_script.WIN_POINTS, 3: radio_script.WIN_POINTS}}
	reveal["reveal_elapsed"] = intro + step * 2.4
	scene._sync_state(reveal)
	await _save(out_dir, "radio_reveal", 5)
	reveal["reveal_elapsed"] = intro + step * 5 + 0.5
	scene._sync_state(reveal)
	await _save(out_dir, "radio_verdict", 5)
	scene.queue_free()
	await get_tree().process_frame


# =======================================================================
# "La roulette russe" (minigame_roulette.gd): the ring in the hall with a
# rat holding the gun, me holding it and aiming, a rat's gun close up, the
# bang (a rat falling), me dead in my room.
# =======================================================================

const ROULETTE_SCENE := "res://scenes/minigame_roulette.tscn"


func _roulette_shots(out_dir: String) -> void:
	NetworkManager.players = {
		1: {"name": "Moi", "room": 1},
		2: {"name": "Arnaqueur_42", "room": 2},
		3: {"name": "Mamie Ginette", "room": 3},
		4: {"name": "Jojo la Frite", "room": 4},
		5: {"name": "Dédé", "room": 5},
	}
	var scene: Node = load(ROULETTE_SCENE).instantiate()
	add_child(scene)
	for i in 3:
		await get_tree().process_frame
	var script: Script = scene.get_script()
	var player: Node = scene.get_node("Player")
	var rats: Dictionary = scene.house.avatars.avatars
	scene._turn_left = 999.0  # the offline "server" never fires by itself here
	var ring := {}
	for id in [2, 3, 4, 5]:
		ring[id] = script.ring_transform(id - 1, 5)
	var hold := func(seconds: float) -> void:
		var until := Time.get_ticks_msec() + int(seconds * 1000.0)
		var seq := 7000
		while Time.get_ticks_msec() < until:
			seq += 1
			for id in ring:
				var t: Transform3D = ring[id]
				rats[id].push_snapshot({"seq": seq, "time": Time.get_ticks_msec(), "pos": t.origin,
					"yaw": t.basis.get_euler().y, "pitch": 0.0, "speed": 0.0})
			await get_tree().create_timer(0.05).timeout
	var me: Transform3D = script.ring_transform(0, 5)
	var set_game := func(holder: int, shots: int, alive: Array, dead: Array) -> void:
		scene._g = {"holder": holder, "shots": shots, "bullet": 5, "alive": alive, "dead": dead}
		scene._show_left = 0.0
		scene._turn_left = 7.4
		scene._broadcast_state()
		scene._turn_left = 999.0

	# The ring: Arnaqueur_42 has the gun, 2 blanks fired (25 %).
	set_game.call(2, 2, [1, 2, 3, 4, 5], [])
	await hold.call(1.0)
	await _house_view(player, me.origin, Vector3(0, 1.2, 0))
	await _save(out_dir, "roulette_ring", 0)

	# Close up of the rat holding it.
	var r2: Vector3 = ring[2].origin
	await _house_view(player, r2 + (Vector3.ZERO - r2).normalized() * 1.6 + Vector3(0.5, 0, 0), r2 + Vector3(0, 1.2, 0))
	await hold.call(0.3)
	await _save(out_dir, "roulette_rat_gun", 0)

	# I hold it (4 blanks: 50 %), aiming at Mamie Ginette.
	set_game.call(1, 4, [1, 2, 3, 4, 5], [])
	await _house_view(player, me.origin, ring[3].origin + Vector3(0, 1.0, 0))
	await hold.call(0.4)
	await _save(out_dir, "roulette_holder_aim", 0)

	# Bang: I shot Jojo, the real one.
	await _house_view(player, me.origin, ring[4].origin + Vector3(0, 0.9, 0))
	scene._g = {"holder": 1, "shots": 4, "bullet": 4, "alive": [1, 2, 3, 4, 5], "dead": []}
	scene._show_left = 0.0
	scene._srv_shoot(1, 4)
	await hold.call(0.9)
	await _save(out_dir, "roulette_bang", 0)

	# Me, dead in my room.
	scene._show_left = 0.0
	scene._g = {"holder": 2, "shots": 0, "bullet": 0, "alive": [1, 2, 3, 5], "dead": [4]}
	scene._srv_shoot(2, 1)
	await hold.call(script.TELEPORT_DELAY + 1.0)
	await _save(out_dir, "roulette_dead_room", 0)
	scene.queue_free()
	await get_tree().process_frame


# =======================================================================
# "Le clown" (minigame_clown.gd): me in the mirror, the common costume next
# to the odd one (two rats brought into my room), the answer sheet, the
# reveal.
# =======================================================================

const CLOWN_SCENE := "res://scenes/minigame_clown.tscn"


func _clown_shots(out_dir: String) -> void:
	NetworkManager.players = {
		1: {"name": "Moi", "room": 1},
		2: {"name": "Arnaqueur_42", "room": 2},
		3: {"name": "Mamie Ginette", "room": 3},
		4: {"name": "Jojo la Frite", "room": 4},
	}
	var scene: Node = load(CLOWN_SCENE).instantiate()
	add_child(scene)
	for i in 3:
		await get_tree().process_frame
	var script: Script = scene.get_script()
	scene._time_left = 999.0
	var base := {"mask": "blanc", "nose": "rouge", "hat": "pointu_rouge", "ruff": "blanche", "bow": "jaune", "suit": "violet"}
	var odd := {"mask": "blanc", "nose": "bleu", "hat": "melon", "ruff": "blanche", "bow": "aucun", "suit": "violet"}
	scene._draw = {"odd": 3, "base": base, "odd_look": odd, "changed": ["nose", "hat", "bow"],
		"looks": {1: base, 2: base, 3: odd, 4: base}}
	scene._names = {1: "Moi", 2: "Arnaqueur_42", 3: "Mamie Ginette", 4: "Jojo la Frite"}
	scene._broadcast_state()
	scene._send_private(1)
	var player: Node = scene.get_node("Player")
	var r1 := House.room_transform(1)

	# Me in the mirror (south wall, behind the spawn).
	await _house_view(player, r1 * Vector3(0.1, 0, 1.25), r1 * Vector3(0, 1.4, 2.45))
	for i in 20:
		await get_tree().process_frame
	await _save(out_dir, "clown_mirror", 0)

	# The common costume and the odd one, side by side in my room.
	var rats: Dictionary = scene.house.avatars.avatars
	rats[2].set_costume(base)
	rats[3].set_costume(odd)
	var spots := {2: r1 * Vector3(-0.6, 0, -0.2), 3: r1 * Vector3(0.6, 0, -0.2)}
	await _house_view(player, r1 * Vector3(0, 0, 1.9), r1 * Vector3(0, 1.3, -0.2))
	for k in 20:
		for id in spots:
			rats[id].push_snapshot({"seq": 9000 + k, "time": Time.get_ticks_msec(), "pos": spots[id], "yaw": r1.basis.get_euler().y + PI, "pitch": 0.0, "speed": 0.0})
		await get_tree().create_timer(0.05).timeout
	await _save(out_dir, "clown_costumes", 0)
	await _house_view(player, r1 * Vector3(0.35, 0, 0.75), r1 * Vector3(0.6, 1.5, -0.2))
	await _save(out_dir, "clown_closeup", 5)
	for id in spots:
		rats[id].push_snapshot({"seq": 9100, "time": Time.get_ticks_msec(), "pos": House.spawn_transform(id).origin, "yaw": 0.0, "pitch": 0.0, "speed": 0.0})
	await get_tree().create_timer(0.4).timeout

	# The radio, its bubble, the answer sheet.
	scene._rpc_answer(3)
	await _house_view(player, r1 * Vector3(0.2, 0, 1.4), r1 * Vector3(0, 1.4, -0.6))
	await _save(out_dir, "clown_radio", 5)
	scene.open_sheet()
	await _save(out_dir, "clown_sheet", 5)
	scene.close_sheet()

	# The reveal.
	scene._srv_reveal()
	scene._reveal_elapsed = script.REVEAL_INTRO_SECONDS + 0.5
	scene._broadcast_state()
	scene._reveal_elapsed = -999.0
	await _save(out_dir, "clown_reveal", 10)
	scene.queue_free()
	await get_tree().process_frame


# =======================================================================
# "On fait la paire" (minigame_pair.gd): the radio and its bubble, the
# sheet, the reveal (one pair, one choice not returned).
# =======================================================================

func _paire_shots(out_dir: String) -> void:
	NetworkManager.players = {
		1: {"name": "Moi", "room": 1},
		2: {"name": "Arnaqueur_42", "room": 2},
		3: {"name": "Mamie Ginette", "room": 3},
		4: {"name": "Jojo la Frite", "room": 4},
	}
	var scene: Node = load("res://scenes/minigame_pair.tscn").instantiate()
	add_child(scene)
	for i in 3:
		await get_tree().process_frame
	var script: Script = scene.get_script()
	scene._time_left = 74.0
	scene._broadcast_state()
	scene._time_left = 999.0
	var player: Node = scene.get_node("Player")
	var r1 := House.room_transform(1)
	scene._rpc_choose(3)
	await _house_view(player, r1 * Vector3(0.2, 0, 1.4), r1 * Vector3(0, 1.4, -0.6))
	await _save(out_dir, "paire_radio", 5)
	scene.open_sheet()
	await _save(out_dir, "paire_sheet", 5)
	scene.close_sheet()
	scene._choices = {1: 3, 3: 1, 2: 3, 4: 2}
	scene._srv_reveal()
	scene._reveal_elapsed = script.reveal_seconds(4) - script.VERDICT_SECONDS + 0.5
	scene._broadcast_state()
	scene._reveal_elapsed = -999.0
	await _save(out_dir, "paire_reveal", 10)
	scene.queue_free()
	await get_tree().process_frame


# =======================================================================
# "Le nombre du milieu" (minigame_middle.gd): the radio + bubble, the
# sheet, the reveal with the owner's example (1, 70, 80, 1000).
# =======================================================================

func _middle_shots(out_dir: String) -> void:
	NetworkManager.players = {
		1: {"name": "Moi", "room": 1},
		2: {"name": "Arnaqueur_42", "room": 2},
		3: {"name": "Mamie Ginette", "room": 3},
		4: {"name": "Jojo la Frite", "room": 4},
	}
	var scene: Node = load("res://scenes/minigame_middle.tscn").instantiate()
	add_child(scene)
	for i in 3:
		await get_tree().process_frame
	var script: Script = scene.get_script()
	scene._time_left = 74.0
	scene._broadcast_state()
	scene._time_left = 999.0
	var player: Node = scene.get_node("Player")
	var r1 := House.room_transform(1)
	scene.submit_text("80")
	await _house_view(player, r1 * Vector3(0.2, 0, 1.4), r1 * Vector3(0, 1.4, -0.6))
	await _save(out_dir, "middle_radio", 5)
	scene.open_sheet()
	scene._field.text = "80"
	await _save(out_dir, "middle_sheet", 5)
	scene.close_sheet()
	scene._numbers = {1: 80.0, 2: 1.0, 3: 70.0, 4: 1000.0}
	scene._srv_reveal()
	scene._reveal_elapsed = script.reveal_seconds(4) - script.VERDICT_SECONDS + 0.5
	scene._broadcast_state()
	scene._reveal_elapsed = -999.0
	await _house_view(player, r1 * Vector3(0.2, 0, 1.4), r1 * Vector3(0, 1.4, -0.6))
	await _save(out_dir, "middle_reveal", 10)
	scene.queue_free()
	await get_tree().process_frame


# =======================================================================
# "Le vote" (minigame_vote.gd): the ring with the counts under the names
# (benevolent, aiming), the malicious end.
# =======================================================================

func _vote_shots(out_dir: String) -> void:
	NetworkManager.players = {
		1: {"name": "Moi", "room": 1},
		2: {"name": "Arnaqueur_42", "room": 2},
		3: {"name": "Mamie Ginette", "room": 3},
		4: {"name": "Jojo la Frite", "room": 4},
		5: {"name": "Dédé", "room": 5},
	}
	for bad in [false, true]:
		var scene: Node = load("res://scenes/minigame_vote_bad.tscn" if bad else "res://scenes/minigame_vote_good.tscn").instantiate()
		add_child(scene)
		for i in 3:
			await get_tree().process_frame
		scene._time_left = 999.0
		var script: Script = scene.get_script()
		var player: Node = scene.get_node("Player")
		scene.dev_play_show()
		scene._votes = {1: 3, 2: 3, 4: 3, 3: 5, 5: 2}
		if bad:
			scene._srv_end()
			scene._end_left = 999.0
		else:
			scene._broadcast_state()
		var me := Roulette.ring_transform(0, 5)
		await get_tree().create_timer(0.6).timeout
		await get_tree().create_timer(0.3).timeout
		await _house_view(player, me.origin, scene._dev_ring[3].origin + Vector3(0, 1.0, 0))
		await _save(out_dir, "vote_bad_end" if bad else "vote_good_aim", 2)
		scene.queue_free()
		await get_tree().process_frame


const Roulette := preload("res://scripts/minigame_roulette.gd")


# =======================================================================
# The end-of-match recap (recap_ui.gd): three round pages and the ranking.
# =======================================================================

## Pushing (shove.gd): my glove, a rat's flight and landing, a rat pushing
## another one, then me on the floor (third person).
func _shove_shots(out_dir: String) -> void:
	NetworkManager.players = {1: {"name": "Moi", "room": 1}, 2: {"name": "Arnaqueur_42", "room": 2}, 3: {"name": "Mamie Ginette", "room": 3}}
	var scene: Node = load(HALL_SCENE).instantiate()
	add_child(scene)
	for i in 12:
		await get_tree().process_frame
	var house: Node3D = scene.house
	var player: Node = scene.get_node("Player")
	player.global_position = Vector3(0, 0, 3.0)
	player.rotation.y = 0.0
	house.avatars.avatars[2].position = Vector3(0.1, 0, 1.3)
	house.avatars.avatars[2].rotation.y = PI
	house.avatars.avatars[3].position = Vector3(-1.3, 0, 0.2)
	house.avatars.avatars[3].rotation.y = -PI / 2.0
	house.refresh_visibility(true)
	await get_tree().create_timer(0.6).timeout
	await _save(out_dir, "shove_prompt", 1)
	house.shove._rpc_push_down(1, 2, Vector3(0, 0, -1))
	player._lunge = 1.0
	for shot in [[0.1, "shove_glove"], [0.14, "shove_flight"], [0.2, "shove_flip"], [0.18, "shove_landing"], [0.4, "shove_stars"], [0.5, "shove_up"]]:
		await get_tree().create_timer(shot[0]).timeout
		if house.avatars.avatars[2].is_down():
			house.avatars.avatars[2].position.z = maxf(house.avatars.avatars[2].position.z - 0.7, -0.9)
		await _save(out_dir, shot[1], 1)
	house.avatars.avatars[2].position = Vector3(0.3, 0, 0.2)
	house.shove._rpc_push_down(3, 2, Vector3(1, 0, 0))
	await get_tree().create_timer(0.12).timeout
	await _save(out_dir, "shove_other", 1)
	await get_tree().create_timer(0.8).timeout
	house.shove._rpc_push_down(2, 1, Vector3(0, 0, 1))
	for shot in [[0.25, "shove_me_flying"], [0.6, "shove_me_down"]]:
		await get_tree().create_timer(shot[0]).timeout
		await _save(out_dir, shot[1], 1)
	scene.queue_free()
	await get_tree().process_frame


## The points being counted (2026-12-29): the scoreboard at several moments,
## then my result over a room (score_tally.gd): a gain, doubled, a loss.
func _score_shots(out_dir: String) -> void:
	var names := ["Moi", "Arnaqueur_42", "Mamie Ginette", "Le Neveu", "Tyron", "Kazurudo", "NeneKiffeur", "Crystal_Enjoy_16"]
	NetworkManager.players = {}
	for i in 8:
		NetworkManager.players[i + 1] = {"name": names[i], "room": i + 1}
	add_child(load("res://scenes/room.tscn").instantiate())
	await get_tree().process_frame
	var last := {"1": 6, "2": 0, "3": -2, "4": 4, "5": 10, "6": 4, "7": 0, "8": 2}
	GameManager.state.merge({"match_state": GameManager.MatchState.SCOREBOARD, "current_round": 4, "current_game_id": "Game_C",
		"scores": {"1": 28, "2": 22, "3": 9, "4": 12, "5": 25, "6": 17, "7": 0, "8": 11}, "last_round_scores": last, "event": "double",
		"history": [{"round": 1, "game_id": "Game_A", "scores": {"1": 8, "2": 9, "6": 3}}, {"round": 2, "game_id": "Game_B", "scores": {"1": 9, "2": 9, "6": 4}},
			{"round": 3, "game_id": "Game_E", "scores": {"1": 5, "2": 4, "6": 6}}, {"round": 4, "game_id": "Game_C", "scores": last}],
		"ready": [2, 5], "scoreboard_seconds_left": 22.0}, true)
	GameManager._state_received_ms = Time.get_ticks_msec()
	GameManager.state_changed.emit()
	for i in 6:
		await get_tree().create_timer(0.75).timeout
		await _save(out_dir, "score_board_%d" % i, 1)
	GameManager.state["match_state"] = GameManager.MatchState.GAME_ROUND
	GameManager.state_changed.emit()
	for shot in [["gain", 5, "le plus proche", true, 1], ["double", 6, "paire avec Bob — POINTS DOUBLÉS", false, 2], ["loss", -3, "brûlé", false, 1]]:
		Juice.clear()
		Juice.points(shot[1], shot[2], shot[3], shot[4])
		await get_tree().create_timer(0.75).timeout
		await _save(out_dir, "tally_%s_a" % shot[0], 1)
		await get_tree().create_timer(0.65 if shot[4] == 1 else 0.5).timeout
		await _save(out_dir, "tally_%s_b" % shot[0], 1)
		await get_tree().create_timer(2.0).timeout


func _recap_shots(out_dir: String) -> void:
	var names := {"1": "Crystal_Enjoy", "2": "Chao", "3": "NeneKiffeur", "4": "Kazurudo", "5": "Tyron"}
	NetworkManager.players = {}
	for key in names:
		NetworkManager.players[int(key)] = {"name": names[key], "room": int(key)}
	var history := [
		{"round": 1, "game_id": "Game_E", "scores": {"1": 5}},
		{"round": 2, "game_id": "Game_F", "scores": {"2": 5, "4": 5}},
		{"round": 3, "game_id": "Game_B", "scores": {"1": -10, "2": 3, "3": 67, "5": -2}},
		{"round": 4, "game_id": "Game_G", "scores": {"1": 2, "2": 2, "4": 2, "5": 2}},
	]
	var totals := {}
	for entry in history:
		for key in entry["scores"]:
			totals[key] = int(totals.get(key, 0)) + int(entry["scores"][key])
	for key in names:
		totals[key] = int(totals.get(key, 0))
	GameManager.state = {"match_state": GameManager.MatchState.FINAL_RESULTS, "current_round": 4, "selected_games": [],
		"current_game_id": "", "scores": totals, "last_round_scores": {}, "history": history, "names": names,
		"awards": MatchAwards.compute(history, {"1": {"betray": 4}, "4": {"burnt": 2}, "5": {"splats_taken": 7}}, names, totals)}
	NetworkManager.players[1]["hat"] = "couronne"
	NetworkManager.players[2]["hat"] = "cowboy"
	NetworkManager.players[3]["hat"] = "telephone"
	NetworkManager.players[4]["hat"] = "cone"
	Profile.persistent = false
	Profile._data = {"xp": 430, "hat": "couronne", "matches": 4, "wins": 1}
	var ui := CanvasLayer.new()
	ui.set_script(load("res://scripts/game_ui.gd"))
	add_child(ui)
	await get_tree().process_frame
	var recap: Control = ui.recap
	recap.auto_advance = false
	for shot in [[0, "recap_roulette"], [1, "recap_clown"], [2, "recap_slots"], [4, "recap_ranking"]]:
		recap.go_to(shot[0])
		await get_tree().create_timer(recap.PAGE_INTRO_SECONDS + recap.MAX_BLOCKS * recap.BLOCK_SECONDS + 0.4).timeout
		await _save(out_dir, shot[1], 2)
	await get_tree().create_timer(2.4).timeout
	await _save(out_dir, "recap_podium_win", 2)
	await get_tree().create_timer(3.0).timeout
	await _save(out_dir, "recap_podium_xp", 2)
	ui.queue_free()
	Profile.read_again()
	GameManager._reset_state()
	await get_tree().process_frame


## A fake server state: `doors` of rooms 1..3 open (me first).
# =======================================================================
# The intro cinematic (intro_cinematic.gd): one shot per key moment, the
# scene played at its real speed and frozen for each capture
# =======================================================================

## [time (s), shot name]. --intro-at=T1,T2 captures those times instead.
const INTRO_MOMENTS := [
	[1.2, "intro_card"], [3.1, "intro_casino_wide"], [5.4, "intro_casino_close"], [8.15, "intro_dejackpot"],
	[9.25, "intro_pockets"], [10.35, "intro_coin"], [11.6, "intro_broke"], [13.3, "intro_bouncers_in"],
	[14.35, "intro_pose_biceps"], [15.1, "intro_pose_crab"], [16.25, "intro_lift"], [17.6, "intro_hall"],
	[18.7, "intro_throw"], [20.4, "intro_slam"], [21.85, "intro_radio_on"], [24.8, "intro_message"],
	[26.1, "intro_face"], [28.6, "intro_message_full"], [29.5, "intro_phone"], [29.95, "intro_title"],
]


func _intro_shots(out_dir: String) -> void:
	var saved_players: Dictionary = NetworkManager.players.duplicate(true)
	NetworkManager.players = {1: {"name": "Moi", "room": 3}, 2: {"name": "Autre", "room": 2}}
	var moments: Array = INTRO_MOMENTS
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--intro-at="):
			moments = []
			for t in arg.get_slice("=", 1).split(","):
				moments.append([float(t), "intro_at_%s" % t])
	var intro: Node = load("res://scenes/intro_cinematic.tscn").instantiate()
	add_child(intro)
	for moment in moments:
		while intro.elapsed < moment[0] and not intro.done:
			await get_tree().process_frame
		intro.dev_speed = 0.0
		intro.get_node("World").process_mode = Node.PROCESS_MODE_DISABLED
		await _save(out_dir, moment[1], 2)
		intro.get_node("World").process_mode = Node.PROCESS_MODE_INHERIT
		intro.dev_speed = 1.0
	intro.queue_free()
	NetworkManager.players = saved_players
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await get_tree().process_frame


# =======================================================================
# "La patate chaude" (minigame_bomb.gd): the bomb in my hand, another rat
# holding it, the explosion
# =======================================================================

## "Les chaises musicales": rats walking around the chairs during the
## music, then the STOP with one of them seated.
func _chairs_shots(out_dir: String) -> void:
	var saved_players: Dictionary = NetworkManager.players.duplicate(true)
	NetworkManager.players = {}
	for i in 6:
		NetworkManager.players[1 if i == 0 else 100 + i] = {"name": ["Moi", "Arnaqueur_42", "Mamie Ginette", "Bob", "Rita", "Zézette"][i], "room": i + 1}
	var scene: Node = load("res://scenes/minigame_chairs.tscn").instantiate()
	add_child(scene)
	for i in 5:
		await get_tree().process_frame
	scene.dev_play_show()
	var player: Node = scene.get_node("Player")
	await _house_view(player, Vector3(0.6, 0, 5.2), Vector3(0, 0.8, 0))
	await _save(out_dir, "chairs_music", 30)
	scene._dev_ids = []
	var st: Dictionary = scene.state.duplicate(true)
	st["phase"] = scene.PHASE_STOP
	st["seats"] = {0: 101, 2: 103}
	scene._sync_state(st)
	await _save(out_dir, "chairs_stop", 20)
	scene.queue_free()
	NetworkManager.players = saved_players
	await get_tree().process_frame


## "Le Black Jack du rat": the bubble over the radio, the hand sheet with an
## offer waiting, the reveal.
func _blackjack_shots(out_dir: String) -> void:
	var saved_players: Dictionary = NetworkManager.players.duplicate(true)
	NetworkManager.players = {1: {"name": "Moi", "room": 1}, 2: {"name": "Arnaqueur_42", "room": 2}, 3: {"name": "Mamie Ginette", "room": 3}}
	var scene: Node = load("res://scenes/minigame_blackjack.tscn").instantiate()
	add_child(scene)
	for i in 5:
		await get_tree().process_frame
	scene._g["hands"] = {1: [1, 6], 2: [10, 5, 3], 3: [13, 12]}
	scene._g["status"][3] = scene.STOOD
	scene._broadcast_state()
	scene._send_private(1)
	var player: Node = scene.get_node("Player")
	var t := House.room_transform(1)
	await _house_view(player, t * Vector3(0.3, 0, 1.4), t * Vector3(0, 1.9, -0.6))
	await _save(out_dir, "blackjack_bubble", 5)
	scene._g = scene.offer(scene._g, 2, 1, 1)
	scene._send_private(1)
	scene.open_sheet()
	await _save(out_dir, "blackjack_sheet_offer", 5)
	scene.close_sheet()
	scene._srv_reveal()
	scene._reveal_elapsed = 0.0
	await get_tree().create_timer(scene.reveal_seconds(3) - 1.0).timeout
	await _save(out_dir, "blackjack_reveal", 2)
	scene.queue_free()
	NetworkManager.players = saved_players
	await get_tree().process_frame


func _bomb_shots(out_dir: String) -> void:
	var saved_players: Dictionary = NetworkManager.players.duplicate(true)
	NetworkManager.players = {1: {"name": "Moi", "room": 1}, 2: {"name": "Arnaqueur_42", "room": 2}, 3: {"name": "Mamie Ginette", "room": 3}}
	var scene: Node = load("res://scenes/minigame_bomb.tscn").instantiate()
	add_child(scene)
	for i in 5:
		await get_tree().process_frame
	var player: Node = scene.get_node("Player")
	await _save(out_dir, "bomb_room_start", 10)
	# Me holding it, in the hall, the other rat near.
	for n in scene.house.door_nodes:
		scene.house.door_nodes[n].set_open(true, false)
	scene.house.refresh_visibility(true)
	var rat: Node3D = scene.house.avatars.avatars[2]
	await _hold_rat(rat, Vector3(0, 0, 3.0), PI, 0.0, 0.0, 0.6)
	await _house_view(player, Vector3(0, 0, 4.8), Vector3(0, 1.2, 3.0))
	scene._sync_state({"phase": "play", "holder": 1, "from": -1, "no_return_left": 0.0, "in": [1, 2, 3], "burnt": [],
		"bombs": 0, "total": 2, "show_left": 0.0, "last": {"id": 0}, "end_left": 0.0})
	await _save(out_dir, "bomb_in_my_hand", 6)
	scene._sync_state({"phase": "play", "holder": 2, "from": 1, "no_return_left": 3.0, "in": [1, 2, 3], "burnt": [],
		"bombs": 0, "total": 2, "show_left": 0.0, "last": {"id": 1, "kind": "pass", "from": 1, "to": 2, "holder_after": 2}, "end_left": 0.0})
	await _hold_rat(rat, Vector3(0, 0, 3.0), PI, 0.0, 0.0, 0.5)
	await _save(out_dir, "bomb_rat_holds", 4)
	scene._sync_state({"phase": "play", "holder": -1, "from": -1, "no_return_left": 0.0, "in": [1, 3], "burnt": [2],
		"bombs": 1, "total": 2, "show_left": 3.0, "last": {"id": 2, "kind": "boom", "burnt": 2, "holder_after": -1}, "end_left": 0.0})
	await _save(out_dir, "bomb_boom", 5)
	scene.queue_free()
	NetworkManager.players = saved_players
	await get_tree().process_frame


func _pair_state(pi_script: Script, phase: String, seconds_left: float, elapsed: float, doors: int) -> Dictionary:
	var rooms := {1: 1, 2: 2, 3: 3}
	var open := [1, 2, 3].slice(0, doors)
	var opened := []
	for peer_id in pi_script.opened_peers(open, rooms):
		opened.append({"peer": peer_id, "room": rooms[peer_id], "name": NetworkManager.players[peer_id]["name"]})
	return {"phase": phase, "seconds_left": seconds_left, "count_elapsed": elapsed, "opened": opened,
		"points": pi_script.compute_points(open, rooms) if phase == "counting" else {}}


func _house_view(player: Node, stand: Vector3, look: Vector3) -> void:
	player.global_position = stand
	player.velocity = Vector3.ZERO
	var to_target: Vector3 = look - (stand + Vector3(0, 1.6, 0))
	player.rotation = Vector3(0, atan2(-to_target.x, -to_target.z), 0)
	player.head.rotation.x = atan2(to_target.y, Vector2(to_target.x, to_target.z).length())
	for i in 15:
		await get_tree().process_frame


## Feeds the rat a still pose (as avatar_sync.gd would) for `seconds`.
func _hold_rat(rat: Node3D, pos: Vector3, yaw: float, pitch: float, speed: float, seconds: float, flags := 0) -> void:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	var seq: int = rat._last_seq + 1
	while Time.get_ticks_msec() < end:
		rat.push_snapshot({"seq": seq, "time": Time.get_ticks_msec(), "pos": pos, "yaw": yaw, "pitch": pitch, "speed": speed, "flags": flags})
		seq += 1
		await get_tree().create_timer(0.05).timeout


## Moves the rat from `a` to `b` at `speed` m/s, 20 snapshots/s, then
## leaves it `frac` of the way (mid-stride for the capture).
func _walk_rat(rat: Node3D, a: Vector3, b: Vector3, speed: float, seconds: float) -> void:
	var dir := (b - a).normalized()
	var yaw := atan2(-dir.x, -dir.z)
	var t0 := Time.get_ticks_msec()
	var seq: int = rat._last_seq + 1
	while Time.get_ticks_msec() - t0 < seconds * 1000.0:
		var t := (Time.get_ticks_msec() - t0) / 1000.0
		rat.push_snapshot({"seq": seq, "time": Time.get_ticks_msec(), "pos": a + dir * speed * t, "yaw": yaw, "pitch": 0.0, "speed": speed})
		seq += 1
		await get_tree().create_timer(0.05).timeout
