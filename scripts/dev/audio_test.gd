extends Node
## Dev-only: the sound system, headless (Dummy audio driver: nothing is
## heard, but players, buses and streams behave):
##
##     godot --headless --path . res://scripts/dev/audio_test.tscn
##
##   - the buses (Music, Sfx, Ui, Ambience, Voice + its 3 "phone line"
##     effects); every sound of AudioManager.SOUNDS and both music tracks
##     load, loops loop;
##   - settings: a volume moves its bus, the phone filter switches the Voice
##     effects, save + load round trip (in a test file, never the player's);
##   - music: the context of each scene, crossfade, "no music in mini-games";
##   - the phone: ringing (2D + from MY phone in 3D), dial then ringback,
##     in call (line hiss, music / ambience ducked), the other side hangs up
##     (handset down + busy tone), I hang up (no busy tone);
##   - interface: a button click, a checkbox toggle, the O options overlay
##     (modal, blocks the camera);
##   - the room: ambient sources playing, footsteps on wood when walking;
##   - the house: carpet in the hall, a closed room's sources paused, the
##     other doors not heard from my shut room but mine is, a locked door
##     rattles, another player's phone rings in their room (paused unseen);
##   - match jingles; the Two Buttons' result sounds.
## Prints RESULT_MARKER, then quits.

const RESULT_MARKER := "AUDIO_TEST_RESULT"
const TEST_SETTINGS := "user://audio_test_settings.cfg"
const House := preload("res://scripts/house/house.gd")
const TwoButtons := preload("res://scripts/minigame_two_buttons.gd")

var _problems: Array[String] = []
var _notes: Array[String] = []


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	NetworkManager.players = {1: {"name": "Moi", "room": 1}, 2: {"name": "Autre", "room": 2}}
	var saved_path: String = AudioManager.settings_path
	AudioManager.settings_path = TEST_SETTINGS
	AudioManager.reset_settings()

	_check_assets()
	await _check_settings()
	await _check_music()
	await _check_ui()
	await _check_room_and_phone()
	await _check_house()
	_check_jingles_and_results()

	AudioManager.reset_settings()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SETTINGS))
	AudioManager.settings_path = saved_path
	AudioManager.load_settings()
	if _problems.is_empty():
		print("%s: OK %s" % [RESULT_MARKER, " ; ".join(_notes)])
	else:
		print("%s: FAIL %s" % [RESULT_MARKER, "; ".join(_problems)])
	get_tree().quit(0 if _problems.is_empty() else 1)


func _check_assets() -> void:
	for bus in AudioManager.BUS_NAMES:
		_check(AudioServer.get_bus_index(bus) != -1, "bus %s absent" % bus)
	var voice := AudioServer.get_bus_index("Voice")
	_check(voice != -1 and AudioServer.get_bus_effect_count(voice) == 3, "bus Voice : 3 effets attendus")
	var files := 0
	for id in AudioManager.SOUNDS:
		var entry: Dictionary = AudioManager.SOUNDS[id]
		_check(AudioServer.get_bus_index(entry["bus"]) != -1, "%s : bus %s inconnu" % [id, entry["bus"]])
		for f in entry["files"]:
			var stream: AudioStream = load(AudioManager.SOUND_DIR + f + ".ogg")
			_check(stream != null and stream.get_length() > 0.0, "%s : %s ne se charge pas" % [id, f])
			files += 1
		if entry.get("loop", false):
			var s := AudioManager.stream_for(id)
			_check(s != null and s.loop, "%s : devrait boucler" % id)
	for track in AudioManager.MUSIC:
		var m: AudioStream = load(AudioManager.MUSIC[track])
		_check(m != null and m.get_length() > 120.0, "musique %s absente ou trop courte" % track)
	_notes.append("%d sons (%d fichiers) + %d musiques" % [AudioManager.SOUNDS.size(), files, AudioManager.MUSIC.size()])


func _check_settings() -> void:
	AudioManager.set_setting("master", 0.5)
	_check(absf(AudioManager.bus_db("Master") - linear_to_db(0.5)) < 0.05, "volume general : bus a %.1f dB" % AudioManager.bus_db("Master"))
	AudioManager.set_setting("music", 0.0)
	_check(AudioServer.is_bus_mute(AudioServer.get_bus_index("Music")), "musique a 0 : bus pas coupe")
	AudioManager.set_setting("phone_filter", false)
	var voice := AudioServer.get_bus_index("Voice")
	_check(not AudioServer.is_bus_effect_enabled(voice, 0), "filtre telephone desactive mais effet actif")
	AudioManager.set_setting("sfx", 0.3)
	AudioManager.save_settings()
	AudioManager.settings = AudioManager.DEFAULTS.duplicate()
	AudioManager.load_settings()
	_check(is_equal_approx(AudioManager.settings["sfx"], 0.3) and is_equal_approx(AudioManager.settings["master"], 0.5)
		and AudioManager.settings["phone_filter"] == false, "reglages non relus : %s" % AudioManager.settings)
	_check(AudioServer.is_bus_effect_enabled(voice, 0) == false, "filtre telephone pas reapplique au chargement")
	AudioManager.reset_settings()
	_check(AudioServer.is_bus_effect_enabled(voice, 0), "filtre telephone pas reactive par defaut")
	await get_tree().process_frame


func _check_music() -> void:
	_check(AudioManager.music_context("res://scenes/main.tscn") == "menu", "contexte du menu")
	_check(AudioManager.music_context("res://scenes/room.tscn") == "lobby", "contexte du salon")
	_check(AudioManager.music_context("res://scenes/minigame_pair_impair.tscn") == "game", "contexte d'un mini-jeu")
	_check(AudioManager.music_context("res://scripts/dev/audio_test.tscn") == "", "un harnais de test ne doit pas changer la musique")
	AudioManager.set_music_context("lobby")
	await get_tree().create_timer(0.2).timeout
	_check(AudioManager.is_music_playing() and AudioManager.music_track == "saloon", "salon : pas de musique (%s)" % AudioManager.music_track)
	AudioManager.set_music_context("game")
	_check(AudioManager.music_track == "moil", "mini-jeu : piste %s" % AudioManager.music_track)
	AudioManager.set_setting("music_in_minigames", false)
	_check(AudioManager.music_track == "", "musique coupee en mini-jeu attendue")
	AudioManager.set_setting("music_in_minigames", true)
	_check(AudioManager.music_track == "moil", "musique pas revenue en mini-jeu")


func _check_ui() -> void:
	var button := Button.new()
	add_child(button)
	var before := int(AudioManager.counts.get("ui_click", 0))
	button.pressed.emit()
	_check(int(AudioManager.counts.get("ui_click", 0)) == before + 1, "clic de bouton sans son")
	var box := CheckBox.new()
	add_child(box)
	before = int(AudioManager.counts.get("ui_toggle", 0))
	box.button_pressed = true
	_check(int(AudioManager.counts.get("ui_toggle", 0)) == before + 1, "case a cocher sans son")
	button.queue_free()
	box.queue_free()
	await get_tree().process_frame


func _check_room_and_phone() -> void:
	var room: Node = load("res://scenes/room.tscn").instantiate()
	add_child(room)
	for i in 5:
		await get_tree().physics_frame
	var player: CharacterBody3D = room.get_node("Player")
	var ambients := room.find_children("Ambient_*", "AudioStreamPlayer3D", true, false)
	var loops := ambients.filter(func(p): return p.every == Vector2.ZERO)
	_check(loops.size() >= 3 and loops.all(func(p): return p.playing), "salon : %d sources d'ambiance en boucle (lecture %s)" % [loops.size(), loops.map(func(p): return p.playing)])
	_check(ambients.any(func(p): return p.sound_id == "amb_clock"), "salon : pas de tic-tac de l'horloge")

	# Options overlay: O opens it (modal), O closes it.
	await _press_key(KEY_O)
	_check(player._options_ui.is_open() and player._is_ui_open(), "O n'ouvre pas les options (ou elles ne bloquent pas la camera)")
	await _press_key(KEY_O)
	_check(not player._options_ui.is_open(), "O ne ferme pas les options")

	# Footsteps on the wooden floor.
	player._game_ui._hidden_by_player = true
	player._game_ui._redraw()
	var steps_before := int(AudioManager.counts.get("step_wood", 0))
	player.global_position = Vector3(-1.5, 0, 0.6)
	for i in 3:
		await get_tree().physics_frame
	await _walk(player, [Vector3(1.5, 0, 0.6), Vector3(1.5, 0, -0.6)])
	var steps := int(AudioManager.counts.get("step_wood", 0)) - steps_before
	_check(player.footsteps >= 3 and steps == player.footsteps, "pas sur le parquet : %d joues, %d comptes" % [steps, player.footsteps])

	# The phone rings: everywhere (2D) and from MY phone (3D).
	CallManager._set_local(CallManager.State.RINGING, 2)
	await get_tree().process_frame
	var phone := AudioManager.local_phone()
	_check(AudioManager.is_ringing(), "telephone qui sonne : pas de sonnerie")
	_check(phone != null and phone.find_children("*", "AudioStreamPlayer3D", false, false).size() == 1, "pas de sonnerie 3D sur le telephone")
	# I pick up: in call, line hiss, the music and the room tone step back.
	var music_db := AudioManager.bus_db("Music")
	var amb_db := AudioManager.bus_db("Ambience")
	var pickups := int(AudioManager.counts.get("phone_pickup", 0))
	CallManager._set_local(CallManager.State.IN_CALL, 2)
	await get_tree().create_timer(0.8).timeout
	_check(not AudioManager.is_ringing() and AudioManager.is_loop_playing("line"), "en ligne : sonnerie / souffle de ligne")
	_check(int(AudioManager.counts.get("phone_pickup", 0)) == pickups + 1, "decroche sans bruit de combine")
	_check(AudioManager.bus_db("Music") < music_db - 8.0 and AudioManager.bus_db("Ambience") < amb_db - 4.0,
		"pas d'attenuation pendant l'appel (musique %.1f -> %.1f dB)" % [music_db, AudioManager.bus_db("Music")])
	# The other side hangs up: handset down + busy tone.
	var busy := int(AudioManager.counts.get("phone_busy", 0))
	var hangups := int(AudioManager.counts.get("phone_hangup", 0))
	CallManager.ended_by_me = false
	CallManager._notify_call_ended("Raccroché")
	await get_tree().create_timer(0.8).timeout
	_check(int(AudioManager.counts.get("phone_hangup", 0)) == hangups + 1 and int(AudioManager.counts.get("phone_busy", 0)) == busy + 1,
		"l'autre raccroche : combine %d / occupe %d" % [int(AudioManager.counts.get("phone_hangup", 0)) - hangups, int(AudioManager.counts.get("phone_busy", 0)) - busy])
	_check(not AudioManager.is_loop_playing("line") and absf(AudioManager.bus_db("Music") - music_db) < 0.5, "fin d'appel : ligne / musique pas revenues")
	# I call: dial, then the ringback; I hang up myself: no busy tone.
	var dials := int(AudioManager.counts.get("phone_dial", 0))
	CallManager._set_local(CallManager.State.CALLING, 2)
	await get_tree().process_frame
	_check(int(AudioManager.counts.get("phone_dial", 0)) == dials + 1 and not AudioManager.is_loop_playing("ringback"), "appel : pas de cadran")
	var deadline := Time.get_ticks_msec() + 6000
	while not AudioManager.is_loop_playing("ringback") and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	_check(AudioManager.is_loop_playing("ringback"), "appel : pas de tonalite de retour apres le cadran")
	busy = int(AudioManager.counts.get("phone_busy", 0))
	CallManager.ended_by_me = true
	CallManager._notify_call_ended("Raccroché")
	await get_tree().process_frame
	_check(not AudioManager.is_loop_playing("ringback") and int(AudioManager.counts.get("phone_busy", 0)) == busy,
		"je raccroche : la tonalite continue ou occupe joue")
	CallManager.ended_by_me = false
	_notes.append("salon : %d sources d'ambiance, %d pas, telephone (sonnerie 2D+3D, cadran, retour, ligne, attenuation, occupe)" % [ambients.size(), steps])
	room.queue_free()
	await get_tree().process_frame


func _check_house() -> void:
	NetworkManager.players = {1: {"name": "Moi", "room": 1}, 2: {"name": "Autre", "room": 2}, 3: {"name": "Tiers", "room": 3}}
	var scene: Node = load("res://scenes/minigame_hall_free.tscn").instantiate()
	add_child(scene)
	for i in 5:
		await get_tree().physics_frame
	var house: Node3D = scene.house
	var player: CharacterBody3D = scene.get_node("Player")
	# Loops only (the clock / radiator shots just skip while unheard).
	var is_loop := func(p): return p.every == Vector2.ZERO
	var mine: Array = house.room_nodes[1].find_children("Ambient_*", "AudioStreamPlayer3D", true, false).filter(is_loop)
	var theirs: Array = house.room_nodes[2].find_children("Ambient_*", "AudioStreamPlayer3D", true, false).filter(is_loop)
	var hall: Array = house.get_node("Hall").find_children("Ambient_*", "AudioStreamPlayer3D", true, false).filter(is_loop)
	_check(not mine.is_empty() and mine.all(func(p): return p.playing), "maison : ma chambre devrait s'entendre")
	_check(not theirs.is_empty() and theirs.all(func(p): return not p.playing), "maison : la chambre 2 fermee ne devrait pas s'entendre")
	_check(not hall.is_empty() and hall.all(func(p): return not p.playing), "maison : le hall ne devrait pas s'entendre porte fermee")

	# Another player's phone rings in their room (unseen: paused).
	CallManager._notify_roster_status(2, CallManager.State.RINGING)
	_check(house.remote_bell_rooms() == [2], "telephone de la chambre 2 : pas de sonnerie (%s)" % [house.remote_bell_rooms()])
	if house.remote_bell_rooms() == [2]:
		_check(not house._remote_bells[2].playing, "sonnerie de la chambre 2 entendue porte fermee")
	CallManager._notify_roster_status(2, CallManager.State.IDLE)
	_check(house.remote_bell_rooms().is_empty(), "la sonnerie de la chambre 2 ne s'arrete pas")

	# Door 3 opens while I'm shut in: not heard. Mine: heard.
	var opens := int(AudioManager.counts.get("door_open", 0))
	house.doors.open_rooms.append(3)
	house.doors._broadcast()
	await get_tree().process_frame
	_check(int(AudioManager.counts.get("door_open", 0)) == opens, "une porte entendue depuis ma chambre fermee")
	var locked := int(AudioManager.counts.get("door_locked", 0))
	house.door_nodes[1].rattle()
	_check(int(AudioManager.counts.get("door_locked", 0)) == locked + 1, "porte verrouillee sans bruit")
	house.doors.interact_with(house.door_nodes[1])
	await get_tree().create_timer(1.0).timeout
	_check(int(AudioManager.counts.get("door_open", 0)) == opens + 1, "ma porte s'ouvre sans bruit")
	_check(hall.all(func(p): return p.playing), "porte ouverte : le hall devrait s'entendre")

	# Out into the hall: carpet.
	var carpet_before := int(AudioManager.counts.get("step_carpet", 0))
	var room := House.room_transform(1)
	await _walk(player, [room * Vector3(2.4, 0, 1.0), room * Vector3(3.9, 0, 1.0), Vector3(-1.0, 0, House.door_world_z(1)),
		Vector3(-1.0, 0, House.door_world_z(1) + 3.0)])
	var carpet := int(AudioManager.counts.get("step_carpet", 0)) - carpet_before
	_check(House.zone_at(player.global_position) == 0 and carpet >= 2, "hall : %d pas sur la moquette" % carpet)
	# Another player's rat walking down the hall in front of me: its steps.
	var rat: Node3D = house.avatars.avatars[2]
	var z0: float = player.global_position.z + 1.5
	var t0 := Time.get_ticks_msec()
	var seq: int = rat._last_seq + 1
	while Time.get_ticks_msec() - t0 < 2500:
		var t := (Time.get_ticks_msec() - t0) / 1000.0
		rat.push_snapshot({"seq": seq, "time": Time.get_ticks_msec(), "pos": Vector3(0.8, 0, z0 + t * 1.4), "yaw": PI, "pitch": 0.0, "speed": 1.4})
		seq += 1
		await get_tree().create_timer(0.05).timeout
	_check(rat.visible and rat.footsteps >= 2, "rat qui marche dans le hall : %d pas (visible %s)" % [rat.footsteps, rat.visible])
	_notes.append("maison : sources par zone, sonnerie d'un autre (coupee hors vue), portes entendues seulement vues, %d pas moquette, %d pas de rat" % [carpet, rat.footsteps])
	scene.queue_free()
	await get_tree().process_frame


func _check_jingles_and_results() -> void:
	var saved: Dictionary = GameManager.state.duplicate(true)
	var before := int(AudioManager.counts.get("jingle_round", 0))
	GameManager.state["match_state"] = GameManager.MatchState.SCOREBOARD
	GameManager.state_changed.emit()
	GameManager.state_changed.emit()  # the same state again: no second jingle
	_check(int(AudioManager.counts.get("jingle_round", 0)) == before + 1, "tableau des scores : jingle %d fois" % (int(AudioManager.counts.get("jingle_round", 0)) - before))
	GameManager.state = saved
	GameManager.state_changed.emit()
	var c := TwoButtons.CHOICE_COOPERATE
	var b := TwoButtons.CHOICE_BETRAY
	_check(TwoButtons.result_sound(c, c) == "result_coop" and TwoButtons.result_sound(b, c) == "result_betrayer"
		and TwoButtons.result_sound(c, b) == "result_betrayed" and TwoButtons.result_sound(b, b) == "result_both_betray"
		and TwoButtons.result_sound(TwoButtons.CHOICE_ABSENT, c) == "result_both_betray" and TwoButtons.result_sound(c, TwoButtons.CHOICE_ABSENT) == "result_coop",
		"deux boutons : sons de resultat")
	for id in ["result_coop", "result_betrayer", "result_betrayed", "result_both_betray"]:
		_check(AudioManager.has_sound(id), "son %s absent" % id)
	_notes.append("jingles + resultats des deux boutons")


## Walks the player with move_and_slide (headless: the controller doesn't
## move without a captured mouse), like interaction_test.gd.
func _walk(player: CharacterBody3D, points: Array) -> void:
	for p in points:
		var deadline := Time.get_ticks_msec() + 4000
		while Time.get_ticks_msec() < deadline:
			await get_tree().physics_frame
			var to: Vector3 = p - player.global_position
			to.y = 0.0
			if to.length() < 0.08:
				break
			var dir := to.normalized()
			player.velocity = Vector3(dir.x, 0, dir.z) * minf(3.0, to.length() * 30.0)
			player.move_and_slide()


func _press_key(keycode: Key) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = keycode
		event.pressed = pressed
		Input.parse_input_event(event)
	for i in 2:
		await get_tree().process_frame


func _check(ok: bool, problem: String) -> void:
	if not ok:
		_problems.append(problem)
