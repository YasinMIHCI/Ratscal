extends Node
## Dev-only: measures how long each game scene takes to appear and how long
## its first frames take to render, with the REAL renderer (run windowed, not
## --headless — shader compilation only happens on a real GPU):
##
##     godot --path . res://scripts/dev/perf_scenes.tscn
##     Ratscal.exe -- --dev-scene=res://scripts/dev/perf_scenes.tscn
##
## Each scene is loaded twice: the first pass pays for any shader
## compilation, the second shows the cost once compiled. Prints one
## PERF line per pass, then quits.

const SCENES := ["res://scenes/room.tscn", "res://scenes/minigame_two_buttons.tscn", "res://scenes/minigame_slot_machine.tscn",
	"res://scenes/minigame_pair_impair.tscn", "res://scenes/minigame_radio.tscn", "res://scenes/minigame_roulette.tscn", "res://scenes/minigame_clown.tscn",
	"res://scenes/minigame_pair.tscn", "res://scenes/minigame_middle.tscn",
	"res://scenes/minigame_vote_bad.tscn", "res://scenes/minigame_bomb.tscn", "res://scenes/minigame_blackjack.tscn", "res://scenes/minigame_chairs.tscn",
	"res://scenes/minigame_imitator.tscn", "res://scenes/minigame_heist.tscn", "res://scenes/minigame_undercover.tscn", "res://scenes/minigame_truth.tscn",
	"res://scenes/minigame_ghost_phone.tscn", "res://scenes/intro_cinematic.tscn"]
const FRAMES_TO_WATCH := 90
const HITCH_MS := 100.0


func _ready() -> void:
	WindowMode.force_windowed()  # the game starts fullscreen; keep shots/measures comparable
	Transition.enabled = false  # scene changes at once: no fade in a shot or a timing
	_run.call_deferred()


func _run() -> void:
	await get_tree().process_frame
	print("[perf] renderer: %s / %s, fenetre %s" % [RenderingServer.get_video_adapter_name(), RenderingServer.get_video_adapter_api_version(), get_window().size])
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)  # measure the real cost, not the 60 Hz cap
	# Eight players, so the house has its seven rats.
	NetworkManager.players = {}
	for i in 8:
		NetworkManager.players[1 if i == 0 else 100 + i] = {"name": "Joueur %d" % (i + 1), "room": i + 1}
	# --warmup: run the same shader warm-up main.gd runs, first, to see how
	# much of pass 1's first-frame cost it removes.
	if "--warmup" in OS.get_cmdline_user_args():
		var warmup: Node = preload("res://scripts/shader_warmup.gd").new()
		add_child(warmup)
		await warmup.finished
	VoiceChannel._session_mic = true  # in the game the mic is open since the room was joined
	VoiceChannel._sync_mic()
	# --only=<text>: just the scenes whose path contains it.
	var only := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--only="):
			only = arg.get_slice("=", 1)
	for pass_index in 2:
		for path in SCENES:
			if only == "" or path.contains(only):
				await _measure(path, pass_index + 1)
	get_tree().quit()


func _measure(path: String, pass_number: int) -> void:
	var t0 := Time.get_ticks_usec()
	var packed: PackedScene = load(path)
	var t_load := Time.get_ticks_usec()
	var scene := packed.instantiate()
	add_child(scene)  # runs the scene's _ready()
	var t_ready := Time.get_ticks_usec()

	var frame_ms: Array[float] = []
	var last := Time.get_ticks_usec()
	for i in FRAMES_TO_WATCH:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		frame_ms.append((now - last) / 1000.0)
		last = now
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE  # the room's player captures the mouse; don't hold the user's cursor
	var hitches := frame_ms.filter(func(ms): return ms > HITCH_MS)
	# Steady state: median of the last 60 frames (vsync off, see _run()).
	var steady := frame_ms.slice(FRAMES_TO_WATCH - 60, FRAMES_TO_WATCH)
	steady.sort()
	# Scenes with a show (the slot machine's jackpot / de-jackpot: particles,
	# strobe; the house: every door open, seven rats walking in the hall)
	# play it too, so a shader it compiles late shows up as a hitch, and its
	# own steady frame rate is measured.
	var show_line := ""
	if scene.has_method("dev_play_show"):
		scene.dev_play_show()
		var show_ms: Array[float] = []
		# A show that runs until it's over (the intro cinematic, played fast:
		# every shot), or the usual 180 frames.
		var i := 0
		while i < FRAMES_TO_WATCH * 2 or (scene.has_method("dev_show_running") and scene.dev_show_running() and i < 6000):
			i += 1
			await get_tree().process_frame
			var now := Time.get_ticks_usec()
			frame_ms.append((now - last) / 1000.0)
			show_ms.append((now - last) / 1000.0)
			last = now
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		hitches = frame_ms.filter(func(ms): return ms > HITCH_MS)
		var show_steady := show_ms.slice(show_ms.size() - 90)
		show_steady.sort()
		show_line = ", spectacle : pire %.0f ms, regime %.1f ms (%d img/s)" % [show_ms.max(), show_steady[45], roundi(1000.0 / show_steady[45])]
	print("PERF pass=%d %s : load %.0f ms, _ready %.0f ms, 1ere image %.0f ms, pire image %.0f ms, %d images > %d ms (total %.0f ms), regime %.1f ms (%d img/s)%s" % [
		pass_number, path.get_file(), (t_load - t0) / 1000.0, (t_ready - t_load) / 1000.0,
		frame_ms[0], frame_ms.max(), hitches.size(), HITCH_MS, hitches.reduce(func(a, b): return a + b, 0.0),
		steady[30], roundi(1000.0 / steady[30]), show_line])

	scene.queue_free()
	await get_tree().process_frame
