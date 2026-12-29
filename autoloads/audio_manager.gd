extends Node
## AudioManager (autoload) — every sound setting, and the sounds nobody else
## owns: the music, the phone, the interface clicks, the match jingles.
##
## Buses (res://default_bus_layout.tres; recreated here if missing):
##   Music     the soundtrack (assets/music/), ducked during a call
##   Sfx       gameplay sounds: footsteps, doors, phone, mini-games
##   Ui        menus, buttons, wheels (same slider as Sfx)
##   Ambience  room tone: rain bed, tubes, fans, TVs, clocks... ducked in calls
##   Voice     the other player's voice (voice_channel.gd) + the line hiss;
##             HighPass 300 / LowPass 3400 / light overdrive = "phone line"
##             filter (setting "phone_filter")
##   VoiceCapture (muted, the mic — voice_channel.gd creates it)
##
## Sounds are named in SOUNDS (id -> files, bus, volume, pitch jitter):
##     AudioManager.play("ui_click")                         # 2D one-shot
##     AudioManager.play_at("door_open", door.global_position, door)  # 3D
## Several files = a random variant each time. Positional loops placed in the
## decor use scripts/audio/ambient_player.gd.
##
## Music: one CONTEXT per kind of scene (SCENE_CONTEXT, music_context()):
## the menu, the lobby room (lobby / scoreboard / final results) and the
## mini-games. Changing context crossfades; a track resumes where it was
## left. Jingles (round start / scoreboard / final results) duck the music.
##
## Settings (user://settings.cfg, [audio]): five volumes 0..1, the phone
## filter on voices, music during mini-games, mute when the window is in the
## background. The options screens (scripts/options_ui.gd) edit them through
## set_setting().

signal settings_changed

const SETTINGS_PATH := "user://settings.cfg"
## Ambience 0.7 -> 0.35 and music 0.55 -> 0.4 on 2026-10-19 (owner: "on
## n'entend pas les joueurs"): SETTINGS_VERSION 2 moves a saved value that
## was still the old default to the new one, once.
const DEFAULTS := {
	"master": 0.8,
	"music": 0.4,
	"sfx": 0.85,
	"ambience": 0.35,
	"voice": 1.0,
	"phone_filter": true,
	"music_in_minigames": true,
	"mute_unfocused": false,
	# The sound devices (owner 2026-10-24): names from AudioServer's lists,
	# "Default" = the system's.
	"output_device": "Default",
	"input_device": "Default",
}
const SETTINGS_VERSION := 2
const OLD_DEFAULTS_V1 := {"music": 0.55, "ambience": 0.7}
const VOLUME_KEYS := ["master", "music", "sfx", "ambience", "voice"]
const VOLUME_BUSES := {
	"master": ["Master"],
	"music": ["Music"],
	"sfx": ["Sfx", "Ui"],
	"ambience": ["Ambience"],
	"voice": ["Voice", "VoiceHall"],
}
const BUS_NAMES := ["Music", "Sfx", "Ui", "Ambience", "Voice", "VoiceHall"]
## While IN_CALL: the music and the room tone step back behind the voice.
const CALL_DUCK_DB := {"Music": -10.0, "Ambience": -6.0}
const JINGLE_DUCK_DB := -12.0
const CROSSFADE_SECONDS := 1.5

const SOUND_DIR := "res://assets/sounds/"
## id -> {"files": [name under SOUND_DIR, no extension], "bus", "db",
## "jitter" (random pitch +-), "loop"}. Credits: CREDITS.md.
const SOUNDS := {
	# Interface (Kenney Interface Sounds / UI Audio)
	"ui_click": {"files": ["click_002"], "bus": "Ui", "db": -4.0, "jitter": 0.03},
	"ui_hover": {"files": ["rollover2"], "bus": "Ui", "db": -12.0, "jitter": 0.05},
	"ui_toggle": {"files": ["switch7"], "bus": "Ui", "db": -4.0},
	"ui_back": {"files": ["back_002"], "bus": "Ui", "db": -6.0},
	"ui_open": {"files": ["open_001"], "bus": "Ui", "db": -10.0},
	"ui_close": {"files": ["close_001"], "bus": "Ui", "db": -10.0},
	"ui_error": {"files": ["error_004"], "bus": "Ui", "db": -4.0},
	"ui_confirm": {"files": ["confirmation_002"], "bus": "Ui", "db": -6.0},
	"ui_type": {"files": ["tick_002"], "bus": "Ui", "db": -16.0, "jitter": 0.15},
	"ui_tick": {"files": ["tick_001"], "bus": "Ui", "db": -12.0, "jitter": 0.1},
	"wheel_open": {"files": ["maximize_003"], "bus": "Ui", "db": -8.0},
	"wheel_close": {"files": ["minimize_003"], "bus": "Ui", "db": -10.0},
	"wheel_hover": {"files": ["tick_001"], "bus": "Ui", "db": -10.0, "jitter": 0.1},
	"wheel_pick": {"files": ["confirmation_001"], "bus": "Ui", "db": -9.0},
	# Footsteps (Kenney Impact Sounds): rooms = wood floor, hall = carpet
	"step_wood": {"files": ["footstep_wood_000", "footstep_wood_001", "footstep_wood_002", "footstep_wood_003", "footstep_wood_004"],
		"bus": "Sfx", "db": -12.0, "jitter": 0.08},
	"step_carpet": {"files": ["footstep_carpet_000", "footstep_carpet_001", "footstep_carpet_002", "footstep_carpet_003", "footstep_carpet_004"],
		"bus": "Sfx", "db": -9.0, "jitter": 0.08},
	# Doors (Kenney RPG Audio / Impact Sounds)
	"door_open": {"files": ["doorOpen_1", "doorOpen_2"], "bus": "Sfx", "db": -3.0, "jitter": 0.04},
	"door_creak": {"files": ["creak1", "creak2", "creak3"], "bus": "Sfx", "db": -6.0, "jitter": 0.1},
	"door_shut": {"files": ["impactWood_light_000", "impactWood_light_001", "impactWood_light_002"], "bus": "Sfx", "db": 3.0, "jitter": 0.05},
	"door_locked": {"files": ["impactWood_light_000", "impactWood_light_001", "impactWood_light_002"], "bus": "Sfx", "db": -4.0, "jitter": 0.1},
	# The phone (synthesized: scripts/dev/audio/synth_sounds.py; handset: Kenney)
	"phone_bell": {"files": ["synth/phone_bell"], "bus": "Sfx", "db": 0.0, "loop": true},
	"phone_ringback": {"files": ["synth/ringback"], "bus": "Sfx", "db": -12.0, "loop": true},
	"phone_busy": {"files": ["synth/busy"], "bus": "Sfx", "db": -12.0},
	"phone_dial": {"files": ["synth/rotary_dial"], "bus": "Sfx", "db": -5.0},
	"phone_line": {"files": ["synth/line_hiss"], "bus": "Voice", "db": -24.0, "loop": true},
	"phone_pickup": {"files": ["impactGeneric_light_001"], "bus": "Sfx", "db": -3.0, "jitter": 0.05},
	"phone_hangup": {"files": ["impactPlate_heavy_000"], "bus": "Sfx", "db": -5.0, "jitter": 0.05},
	# "Les deux boutons"
	"button_press": {"files": ["impactPunch_medium_000"], "bus": "Sfx", "db": -3.0, "jitter": 0.05},
	"manche_bell": {"files": ["impactBell_heavy_000"], "bus": "Sfx", "db": -8.0},
	"result_coop": {"files": ["jingles_SAX03"], "bus": "Sfx", "db": -3.0},
	"result_betrayer": {"files": ["jingles_SAX01"], "bus": "Sfx", "db": -3.0},
	"result_betrayed": {"files": ["jingles_PIZZI07"], "bus": "Sfx", "db": -9.0},
	"result_both_betray": {"files": ["bong_001"], "bus": "Sfx", "db": -4.0},
	"countdown_tick": {"files": ["tick_004"], "bus": "Sfx", "db": -6.0},
	# Slot machine extras (Kenney Casino Audio)
	"slot_token": {"files": ["chip-lay-1"], "bus": "Sfx", "db": -4.0, "jitter": 0.05},
	"slot_chips": {"files": ["chips-stack-1"], "bus": "Sfx", "db": -2.0, "jitter": 0.05},
	# "La roulette russe" (Kenney; the shot: OpenGameArt, kurt, CC0)
	"gun_click": {"files": ["metalClick"], "bus": "Sfx", "db": 0.0, "jitter": 0.04},
	"gun_bang": {"files": ["gunshot_22_magnum"], "bus": "Sfx", "db": 0.0, "jitter": 0.03},
	"gun_spin": {"files": ["impactMetal_light_000", "impactMetal_light_001", "impactMetal_light_002"], "bus": "Sfx", "db": -6.0, "jitter": 0.1},
	# "La patate chaude" (reused Kenney files)
	"bomb_tick": {"files": ["tick_004"], "bus": "Sfx", "db": -10.0, "jitter": 0.02},
	"bomb_pass": {"files": ["impactPunch_medium_000"], "bus": "Sfx", "db": -3.0, "jitter": 0.08},
	"bomb_boom": {"files": ["lowFrequency_explosion_001"], "bus": "Sfx", "db": 2.0, "jitter": 0.05},
	# Game juice (synthesized: scripts/dev/audio/synth_juice.py)
	"juice_whoosh": {"files": ["synth/juice_whoosh"], "bus": "Sfx", "db": -8.0, "jitter": 0.08},
	"juice_pop": {"files": ["synth/juice_pop"], "bus": "Sfx", "db": -8.0, "jitter": 0.1},
	"juice_slam": {"files": ["synth/juice_slam"], "bus": "Sfx", "db": -5.0, "jitter": 0.04},
	"juice_win": {"files": ["synth/juice_win"], "bus": "Sfx", "db": -5.0},
	"juice_bigwin": {"files": ["synth/juice_bigwin"], "bus": "Sfx", "db": -4.0},
	"juice_lose": {"files": ["synth/juice_lose"], "bus": "Sfx", "db": -8.0},
	"juice_coin": {"files": ["synth/juice_coin"], "bus": "Sfx", "db": -9.0, "jitter": 0.03},
	"juice_tick": {"files": ["synth/juice_tick"], "bus": "Sfx", "db": -11.0},
	"juice_drumroll": {"files": ["synth/juice_drumroll"], "bus": "Sfx", "db": -5.0},
	"juice_cymbal": {"files": ["synth/juice_cymbal"], "bus": "Sfx", "db": -8.0},
	"juice_buzzer": {"files": ["synth/juice_buzzer"], "bus": "Sfx", "db": -9.0},
	"juice_heartbeat": {"files": ["synth/juice_heartbeat"], "bus": "Sfx", "db": -3.0},
	"juice_sting": {"files": ["synth/juice_sting"], "bus": "Sfx", "db": -4.0},
	"juice_levelup": {"files": ["synth/juice_levelup"], "bus": "Sfx", "db": -5.0},
	"juice_splat": {"files": ["synth/juice_splat"], "bus": "Sfx", "db": -3.0, "jitter": 0.12},
	"juice_throw": {"files": ["synth/juice_throw"], "bus": "Sfx", "db": -7.0, "jitter": 0.1},
	"juice_jump": {"files": ["synth/juice_jump"], "bus": "Sfx", "db": -14.0, "jitter": 0.08},
	"juice_applause": {"files": ["synth/juice_applause"], "bus": "Sfx", "db": -6.0},
	# Points being counted (score_tally.gd, scoreboard_ui.gd: pitched up as
	# they climb), a rat pushed over (shove.gd): synth_goofy.py
	"juice_chip": {"files": ["synth/juice_chip"], "bus": "Sfx", "db": -6.0},
	"juice_mult": {"files": ["synth/juice_mult"], "bus": "Sfx", "db": -4.0},
	"juice_fire": {"files": ["synth/juice_fire"], "bus": "Sfx", "db": -7.0, "jitter": 0.06},
	"juice_total": {"files": ["synth/juice_total"], "bus": "Sfx", "db": -3.0},
	"goofy_boing": {"files": ["synth/goofy_boing"], "bus": "Sfx", "db": -4.0, "jitter": 0.1},
	"goofy_whistle": {"files": ["synth/goofy_whistle"], "bus": "Sfx", "db": -8.0, "jitter": 0.08},
	"goofy_thud": {"files": ["synth/goofy_thud"], "bus": "Sfx", "db": -2.0, "jitter": 0.08},
	"goofy_squeak": {"files": ["synth/goofy_squeak"], "bus": "Sfx", "db": -8.0, "jitter": 0.14},
	"goofy_birds": {"files": ["synth/goofy_birds"], "bus": "Sfx", "db": -10.0},
	# "Sonnerie fantôme" (minigame_ghost_phone.gd)
	"ghost_ring": {"files": ["synth/phone_ghost"], "bus": "Sfx", "db": 3.0, "loop": true},
	"ghost_boom": {"files": ["synth/boom_kaboom"], "bus": "Sfx", "db": 5.0},
	"ghost_bell": {"files": ["synth/boom_bell"], "bus": "Sfx", "db": -3.0},
	# "L'imitateur" (minigame_imitator.gd): with the game's own noises
	"noise_siren": {"files": ["synth/noise_siren"], "bus": "Sfx", "db": -6.0},
	"noise_mosquito": {"files": ["synth/noise_mosquito"], "bus": "Sfx", "db": -5.0},
	"noise_moped": {"files": ["synth/noise_moped"], "bus": "Sfx", "db": -4.0},
	"noise_modem": {"files": ["synth/noise_modem"], "bus": "Sfx", "db": -6.0},
	"noise_cuckoo": {"files": ["synth/noise_cuckoo"], "bus": "Sfx", "db": -5.0},
	"noise_whoopee": {"files": ["synth/noise_whoopee"], "bus": "Sfx", "db": -3.0},
	"noise_cow": {"files": ["synth/noise_cow"], "bus": "Sfx", "db": -3.0},
	"noise_laser": {"files": ["synth/noise_laser"], "bus": "Sfx", "db": -6.0},
	"juice_linebeep": {"files": ["synth/juice_linebeep"], "bus": "Sfx", "db": -8.0},
	# Match jingles (Kenney Music Jingles, sax)
	"jingle_start": {"files": ["jingles_SAX10"], "bus": "Sfx", "db": -2.0},
	"jingle_round": {"files": ["jingles_SAX14"], "bus": "Sfx", "db": -2.0},
	"jingle_final": {"files": ["jingles_SAX07"], "bus": "Sfx", "db": 0.0},
	# The intro cinematic (intro_cinematic.gd): reused files, no new asset.
	"intro_step_heavy": {"files": ["footstep_wood_000", "footstep_wood_001", "footstep_wood_002", "footstep_wood_003", "footstep_wood_004"],
		"bus": "Sfx", "db": -2.0, "jitter": 0.05},
	"intro_coin": {"files": ["impactMetal_light_000", "impactMetal_light_001", "impactMetal_light_002"], "bus": "Sfx", "db": -6.0, "jitter": 0.12},
	"intro_sad": {"files": ["jingles_PIZZI07"], "bus": "Sfx", "db": -3.0},
	"intro_flash": {"files": ["switch7"], "bus": "Sfx", "db": -2.0, "jitter": 0.05},
	"intro_grab": {"files": ["impactPunch_medium_000"], "bus": "Sfx", "db": -5.0, "jitter": 0.08},
	"intro_thud": {"files": ["impactPlate_heavy_000"], "bus": "Sfx", "db": 0.0},
	"intro_slam": {"files": ["impactWood_light_000", "impactWood_light_001", "impactWood_light_002"], "bus": "Sfx", "db": 4.0},
	"intro_boom": {"files": ["lowFrequency_explosion_001"], "bus": "Sfx", "db": -8.0},
	"intro_static": {"files": ["synth/tv_static"], "bus": "Sfx", "db": -14.0, "loop": true},
	"intro_type": {"files": ["tick_002"], "bus": "Sfx", "db": -10.0, "jitter": 0.15},
	"intro_title": {"files": ["jingles_SAX10"], "bus": "Sfx", "db": -2.0},
	# Room tone (synthesized loops + Kenney one-shots), see ambient_player.gd
	"amb_rain": {"files": ["synth/rain_bed"], "bus": "Ambience", "db": -14.0, "loop": true},
	"amb_fluo": {"files": ["synth/fluo_hum"], "bus": "Ambience", "db": -16.0, "loop": true},
	"amb_neon": {"files": ["synth/neon_buzz"], "bus": "Ambience", "db": -15.0, "loop": true},
	"amb_fan": {"files": ["synth/fan_whir"], "bus": "Ambience", "db": -12.0, "loop": true},
	"amb_tv": {"files": ["synth/tv_static"], "bus": "Ambience", "db": -22.0, "loop": true},
	"amb_clock": {"files": ["synth/clock_tock"], "bus": "Ambience", "db": -14.0, "jitter": 0.03},
	"amb_radiator": {"files": ["impactMetal_light_000", "impactMetal_light_001", "impactMetal_light_002"], "bus": "Ambience", "db": -12.0, "jitter": 0.12},
	"amb_creak": {"files": ["creak1", "creak2", "creak3"], "bus": "Ambience", "db": -14.0, "jitter": 0.15},
}

## CC0 tracks (OpenGameArt), trimmed / normalized to -20 LUFS / crossfaded
## into seamless loops (CREDITS.md).
const MUSIC := {
	"moil": "res://assets/music/moil_loop.ogg",
	"saloon": "res://assets/music/drunken_saloon_loop.ogg",
}
## Context -> track + its level (dB on top of the Music bus). "" = silence.
const CONTEXTS := {
	"menu": {"track": "moil", "db": -2.0},
	"lobby": {"track": "saloon", "db": 0.0},
	"game": {"track": "moil", "db": -8.0},
	# The intro cinematic: the saloon tune carries on into the casino; the
	# cinematic fades it out itself when the bouncers come (set_music_context("")).
	"intro": {"track": "saloon", "db": -3.0},
}
## The emotes' music (owner's own OST, 2026-10-20): one file per emote, named
## after its id in RatAvatar.EMOTES ("disco.ogg", "boxe.mp3"...; see the
## README in the folder). No file = that emote dances in silence.
const EMOTE_MUSIC_DIR := "res://assets/music/emotes/"
const EMOTE_MUSIC_EXTENSIONS := ["ogg", "mp3", "wav"]
const SCENE_CONTEXT := {
	"res://scenes/main.tscn": "menu",
	"res://scenes/room.tscn": "lobby",
	"res://scenes/intro_cinematic.tscn": "intro",
}

var settings: Dictionary = DEFAULTS.duplicate()
## Tests point this elsewhere.
var settings_path := SETTINGS_PATH
## id -> times played (tests), and the last one.
var counts: Dictionary = {}
var last_played := ""
var music_context_name := ""
var music_track := ""

var _streams: Dictionary = {}  # file path -> AudioStream
var _pool: Array[AudioStreamPlayer] = []
var _pool_next := 0
var _loops: Dictionary = {}  # key -> AudioStreamPlayer (phone tones, rain bed)
var _music: Array[AudioStreamPlayer] = []
var _music_active := 0
var _music_tweens: Dictionary = {}
var _music_positions: Dictionary = {}  # track -> seconds, to resume
var _duck := 0.0  # 0..1, the call duck
var _jingle_duck := 0.0
var _duck_tween: Tween
var _jingle_tween: Tween
var _unfocused := false
var _scene: Node
var _throttle_ms: Dictionary = {}
var _call_state := 0  # CallManager.State
var _ended_from := 0
var _bell_3d: AudioStreamPlayer3D
var _last_match_state := -1
var _save_at_ms := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ensure_buses()
	for i in 16:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_pool.append(p)
	for i in 2:
		var m := AudioStreamPlayer.new()
		m.bus = "Music"
		add_child(m)
		_music.append(m)
	load_settings()

	get_tree().node_added.connect(_on_node_added)
	CallManager.local_state_changed.connect(_on_call_state)
	CallManager.call_ended_local.connect(_on_call_ended)
	CallManager.call_failed.connect(func(_reason): play("phone_busy"))
	GameManager.state_changed.connect(_on_match_state)
	GameManager.match_start_failed.connect(func(_reason): play("ui_error"))
	_last_match_state = GameManager.state["match_state"]


func _process(_delta: float) -> void:
	var scene := get_tree().current_scene
	if scene != _scene:
		_scene = scene
		var ctx := music_context(scene.scene_file_path if scene else "")
		if ctx != "":
			set_music_context(ctx)
			# The rain against the building: under every 3D scene, not the menu.
			if ctx == "menu":
				stop_loop("rain")
			else:
				start_loop("rain", "amb_rain")
	if _save_at_ms > 0 and Time.get_ticks_msec() >= _save_at_ms:
		_save_at_ms = 0
		save_settings()


func _notification(what: int) -> void:
	if (what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_PREDELETE) and _save_at_ms > 0:
		_save_at_ms = 0
		save_settings()
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_unfocused = what == NOTIFICATION_APPLICATION_FOCUS_OUT
		_apply_volumes()


# =======================================================================
# Settings
# =======================================================================

func load_settings() -> void:
	settings = DEFAULTS.duplicate()
	var cfg := ConfigFile.new()
	if cfg.load(settings_path) == OK:
		for key in DEFAULTS:
			var value = cfg.get_value("audio", key, DEFAULTS[key])
			if typeof(value) == typeof(DEFAULTS[key]) or (DEFAULTS[key] is float and value is int):
				settings[key] = clampf(float(value), 0.0, 1.0) if DEFAULTS[key] is float else value
		if int(cfg.get_value("audio", "version", 1)) < SETTINGS_VERSION:
			for key in OLD_DEFAULTS_V1:
				if is_equal_approx(float(settings[key]), OLD_DEFAULTS_V1[key]):
					settings[key] = DEFAULTS[key]
			save_settings()
	_apply_all()


func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.load(settings_path)  # keep other sections
	for key in settings:
		cfg.set_value("audio", key, settings[key])
	cfg.set_value("audio", "version", SETTINGS_VERSION)
	cfg.save(settings_path)


func set_setting(key: String, value: Variant) -> void:
	if not DEFAULTS.has(key):
		return
	if DEFAULTS[key] is float:
		settings[key] = clampf(float(value), 0.0, 1.0)
	elif DEFAULTS[key] is String:
		settings[key] = str(value)
	else:
		settings[key] = bool(value)
	_apply_all()
	_save_at_ms = Time.get_ticks_msec() + 400  # a dragged slider saves once, when it stops
	settings_changed.emit()


func reset_settings() -> void:
	settings = DEFAULTS.duplicate()
	_apply_all()
	save_settings()
	settings_changed.emit()


func _apply_all() -> void:
	_apply_volumes()
	_apply_devices()
	var voice := AudioServer.get_bus_index("Voice")
	if voice != -1:
		for i in AudioServer.get_bus_effect_count(voice):
			AudioServer.set_bus_effect_enabled(voice, i, bool(settings["phone_filter"]))
	if music_context_name == "game":
		set_music_context("game")  # "music during mini-games" may have changed


## The chosen speakers / microphone, if they still exist (else the system's).
func _apply_devices() -> void:
	var out := str(settings["output_device"])
	if not AudioServer.get_output_device_list().has(out):
		out = "Default"
	if AudioServer.output_device != out:
		AudioServer.output_device = out
	var mic := str(settings["input_device"])
	if not AudioServer.get_input_device_list().has(mic):
		mic = "Default"
	if AudioServer.input_device != mic:
		AudioServer.input_device = mic
		VoiceChannel.mic_changed()


func _apply_volumes() -> void:
	for key in VOLUME_KEYS:
		var linear: float = settings[key]
		for bus in VOLUME_BUSES[key]:
			var idx := AudioServer.get_bus_index(bus)
			if idx == -1:
				continue
			var db := linear_to_db(maxf(linear, 0.0001)) + float(CALL_DUCK_DB.get(bus, 0.0)) * _duck
			if bus == "Music":
				db += JINGLE_DUCK_DB * _jingle_duck
			AudioServer.set_bus_volume_db(idx, db)
			AudioServer.set_bus_mute(idx, linear <= 0.001 or (bus == "Master" and _unfocused and settings["mute_unfocused"]))


## The bus layout normally comes from default_bus_layout.tres; this only
## fills in a missing bus (a broken / deleted layout) so routing never fails.
func _ensure_buses() -> void:
	for bus in BUS_NAMES:
		if AudioServer.get_bus_index(bus) == -1:
			AudioServer.add_bus()
			var idx := AudioServer.get_bus_count() - 1
			AudioServer.set_bus_name(idx, bus)
			AudioServer.set_bus_send(idx, "Master")
			push_warning("[AudioManager] bus %s absent du layout, recree" % bus)


## The bus a volume slider shows, in dB (tests).
func bus_db(bus: String) -> float:
	return AudioServer.get_bus_volume_db(AudioServer.get_bus_index(bus))


# =======================================================================
# Sounds
# =======================================================================

func has_sound(id: String) -> bool:
	return SOUNDS.has(id)


## The stream for `id` (a random variant), loaded once.
func stream_for(id: String) -> AudioStream:
	var entry: Dictionary = SOUNDS.get(id, {})
	if entry.is_empty():
		push_warning("[AudioManager] son inconnu : %s" % id)
		return null
	var files: Array = entry["files"]
	var path: String = SOUND_DIR + files[randi() % files.size()] + ".ogg"
	if not _streams.has(path):
		var stream: AudioStream = load(path)
		if stream and entry.get("loop", false) and "loop" in stream:
			stream = stream.duplicate()
			stream.loop = true
		_streams[path] = stream
	return _streams[path]


func _setup(player: Node, id: String, db_offset: float, pitch: float) -> bool:
	var stream := stream_for(id)
	if stream == null:
		return false
	var entry: Dictionary = SOUNDS[id]
	var jitter: float = entry.get("jitter", 0.0)
	player.stream = stream
	player.bus = entry["bus"]
	player.volume_db = float(entry["db"]) + db_offset
	player.pitch_scale = pitch * (1.0 + randf_range(-jitter, jitter))
	counts[id] = int(counts.get(id, 0)) + 1
	last_played = id
	return true


## Sets up a player of your own (a loop you keep, a 3D source) for `id`.
func configure(player: Node, id: String, db_offset := 0.0) -> bool:
	var ok := _setup(player, id, db_offset, 1.0)
	if ok:
		counts[id] = int(counts[id]) - 1  # set up, not played yet
	return ok


## Non-positional one-shot.
func play(id: String, db_offset := 0.0, pitch := 1.0) -> AudioStreamPlayer:
	var p := _pool[_pool_next]
	for i in _pool.size():
		var candidate := _pool[(_pool_next + i) % _pool.size()]
		if not candidate.playing:
			p = candidate
			break
	_pool_next = (_pool.find(p) + 1) % _pool.size()
	if not _setup(p, id, db_offset, pitch):
		return null
	p.play()
	return p


## Positional one-shot at `pos`, under `parent` (moves with it) or the
## current scene; freed when done.
func play_at(id: String, pos: Vector3, parent: Node = null, db_offset := 0.0, max_distance := 18.0) -> AudioStreamPlayer3D:
	var host: Node = parent if parent and parent.is_inside_tree() else get_tree().current_scene
	if host == null:
		host = get_tree().root
	var p := AudioStreamPlayer3D.new()
	if not _setup(p, id, db_offset, 1.0):
		p.free()
		return null
	p.unit_size = 3.0
	p.max_distance = max_distance
	host.add_child(p)
	p.global_position = pos
	p.finished.connect(p.queue_free)
	p.play()
	return p


## Plays `id` at most once per `min_seconds` (typing, sliders).
func play_throttled(id: String, min_seconds: float, db_offset := 0.0, pitch := 1.0) -> void:
	var now := Time.get_ticks_msec()
	if now - int(_throttle_ms.get(id, -100000)) < min_seconds * 1000.0:
		return
	_throttle_ms[id] = now
	play(id, db_offset, pitch)


## A named non-positional loop (one at a time per key).
func start_loop(key: String, id: String, db_offset := 0.0) -> void:
	if not _loops.has(key):
		var p := AudioStreamPlayer.new()
		add_child(p)
		_loops[key] = p
	var player: AudioStreamPlayer = _loops[key]
	if player.playing and player.get_meta("id", "") == id:
		return
	if _setup(player, id, db_offset, 1.0):
		player.set_meta("id", id)
		player.play()


func stop_loop(key: String) -> void:
	if _loops.has(key):
		_loops[key].stop()


func is_loop_playing(key: String) -> bool:
	return _loops.has(key) and _loops[key].playing


## A short tune over the music: the music steps back while it plays.
func play_jingle(id: String) -> void:
	var p := play(id)
	if p == null:
		return
	var seconds := p.stream.get_length() if p.stream else 1.5
	if _jingle_tween:
		_jingle_tween.kill()
	_jingle_tween = create_tween()
	_jingle_tween.tween_method(_set_jingle_duck, _jingle_duck, 1.0, 0.15)
	_jingle_tween.tween_interval(seconds)
	_jingle_tween.tween_method(_set_jingle_duck, 1.0, 0.0, 0.8)


func _set_jingle_duck(v: float) -> void:
	_jingle_duck = v
	_apply_volumes()


func _set_duck(v: float) -> void:
	_duck = v
	_apply_volumes()


# =======================================================================
# Music
# =======================================================================

## The context a scene asks for ("" = keep the current music: test
## harnesses, unknown scenes).
static func music_context(scene_path: String) -> String:
	if SCENE_CONTEXT.has(scene_path):
		return SCENE_CONTEXT[scene_path]
	if scene_path.begins_with("res://scenes/minigame_"):
		return "game"
	return ""


func set_music_context(ctx: String) -> void:
	music_context_name = ctx
	var want: Dictionary = CONTEXTS.get(ctx, {})
	if ctx == "game" and not settings["music_in_minigames"]:
		want = {}
	var track: String = want.get("track", "")
	var db: float = want.get("db", 0.0)
	var current := _music[_music_active]
	if track != "" and track == music_track and current.playing:
		_fade_music(current, db, CROSSFADE_SECONDS, false)
		return
	if music_track != "" and current.playing:
		_music_positions[music_track] = current.get_playback_position()
		_fade_music(current, -60.0, CROSSFADE_SECONDS, true)
	music_track = track
	if track == "":
		return
	_music_active = 1 - _music_active
	var next := _music[_music_active]
	if not _streams.has(MUSIC[track]):
		var stream: AudioStream = load(MUSIC[track])
		if stream and "loop" in stream:
			stream = stream.duplicate()
			stream.loop = true
		_streams[MUSIC[track]] = stream
	next.stream = _streams[MUSIC[track]]
	next.volume_db = -40.0
	var resume: float = _music_positions.get(track, 0.0)
	next.play(resume if next.stream and resume < next.stream.get_length() - 1.0 else 0.0)
	_fade_music(next, db, CROSSFADE_SECONDS, false)


## Tests: emote id -> a file to use instead of EMOTE_MUSIC_DIR's.
var emote_music_overrides: Dictionary = {}
var _emote_music_cache: Dictionary = {}  # id -> AudioStream or null


## The music of emote `id` (looping), or null when the owner hasn't put a
## file for it in EMOTE_MUSIC_DIR.
func emote_music(id: String) -> AudioStream:
	if id.is_empty():
		return null
	if _emote_music_cache.has(id) and not emote_music_overrides.has(id):
		return _emote_music_cache[id]
	var path := emote_music_path(id)
	var stream: AudioStream = null
	if path != "":
		stream = load(path) as AudioStream
		if stream:
			stream = stream.duplicate()
			if "loop" in stream:
				stream.loop = true
			elif stream is AudioStreamWAV:
				stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
				stream.loop_end = int(stream.get_length() * stream.mix_rate)
	_emote_music_cache[id] = stream
	return stream


## Where emote `id`'s music file is ("" = none).
func emote_music_path(id: String) -> String:
	if emote_music_overrides.has(id):
		return emote_music_overrides[id]
	for ext in EMOTE_MUSIC_EXTENSIONS:
		var path: String = EMOTE_MUSIC_DIR + id + "." + ext
		if ResourceLoader.exists(path):
			return path
	return ""


func is_music_playing() -> bool:
	return _music[_music_active].playing and music_track != ""


func _fade_music(player: AudioStreamPlayer, to_db: float, seconds: float, stop_after: bool) -> void:
	if _music_tweens.has(player) and _music_tweens[player].is_valid():
		_music_tweens[player].kill()
	var tween := create_tween()
	tween.tween_property(player, "volume_db", to_db, seconds)
	if stop_after:
		tween.tween_callback(player.stop)
	_music_tweens[player] = tween


# =======================================================================
# The phone (local player): dial, ringback, bell, line, hang-up
# =======================================================================

func _on_call_state(state: int, _other: int) -> void:
	var prev := _call_state
	_call_state = state
	match state:
		CallManager.State.CALLING:
			_stop_bell()
			play("phone_pickup")
			var dial := play("phone_dial")
			if dial:
				dial.finished.connect(_on_dial_done, CONNECT_ONE_SHOT)
		CallManager.State.RINGING:
			_start_bell()
		CallManager.State.IN_CALL:
			_stop_phone_loops()
			if prev == CallManager.State.RINGING:
				play("phone_pickup")
			start_loop("line", "phone_line")
		_:
			_ended_from = prev
			_stop_phone_loops()
	_duck_to(1.0 if state == CallManager.State.IN_CALL else 0.0)


func _on_dial_done() -> void:
	if _call_state == CallManager.State.CALLING:
		start_loop("ringback", "phone_ringback")


## Call over: the handset goes down; if the OTHER side ended it (hung up,
## refused, left), the busy tone.
func _on_call_ended(_reason: String) -> void:
	if _ended_from == CallManager.State.CALLING or _ended_from == CallManager.State.IN_CALL:
		play("phone_hangup")
		if not CallManager.ended_by_me:
			play("phone_busy")


func _stop_phone_loops() -> void:
	_stop_bell()
	stop_loop("ringback")
	stop_loop("line")
	for p in _pool:
		if p.playing and p.stream == stream_for("phone_dial"):
			p.stop()


func is_ringing() -> bool:
	return is_loop_playing("bell")


## My phone rings: from the phone itself (3D) and, quieter, everywhere (2D)
## so it's heard from the hall too.
func _start_bell() -> void:
	start_loop("bell", "phone_bell", -14.0)
	var phone := local_phone()
	if phone:
		_bell_3d = AudioStreamPlayer3D.new()
		_setup(_bell_3d, "phone_bell", 0.0, 1.0)
		_bell_3d.unit_size = 3.0
		_bell_3d.max_distance = 30.0
		phone.add_child(_bell_3d)
		_bell_3d.play()


func _stop_bell() -> void:
	stop_loop("bell")
	if _bell_3d and is_instance_valid(_bell_3d):
		_bell_3d.queue_free()
	_bell_3d = null


## The local player's phone: in the shared house, the one in MY room;
## elsewhere the one nearest the camera.
func local_phone() -> Node3D:
	var phones: Array = get_tree().get_nodes_in_group("interactable_phone").filter(
		func(n): return n is Node3D and n.is_inside_tree() and n.get_viewport() == get_tree().root)
	if phones.is_empty():
		return null
	for house in get_tree().get_nodes_in_group("house"):
		var room: Node = house.room_nodes.get(house.local_room())
		for phone in phones:
			if room and room.is_ancestor_of(phone):
				return phone
	var camera := get_tree().root.get_camera_3d()
	if camera == null:
		return phones[0]
	phones.sort_custom(func(a, b): return a.global_position.distance_squared_to(camera.global_position) < b.global_position.distance_squared_to(camera.global_position))
	return phones[0]


func _duck_to(target: float) -> void:
	if is_equal_approx(_duck, target):
		return
	if _duck_tween:
		_duck_tween.kill()
	_duck_tween = create_tween()
	_duck_tween.tween_method(_set_duck, _duck, target, 0.6)


# =======================================================================
# Match jingles
# =======================================================================

func _on_match_state() -> void:
	var match_state: int = GameManager.state["match_state"]
	if match_state == _last_match_state:
		return
	_last_match_state = match_state
	match match_state:
		GameManager.MatchState.GAME_ROUND:
			play_jingle("jingle_start")
		GameManager.MatchState.SCOREBOARD:
			play_jingle("jingle_round")
		GameManager.MatchState.FINAL_RESULTS:
			play_jingle("jingle_final")


# =======================================================================
# Interface: every button / checkbox / slider / text field, automatically
# =======================================================================

func _on_node_added(node: Node) -> void:
	if node.has_meta("_ui_sfx") or not node is Control:
		return
	if node is BaseButton:
		node.set_meta("_ui_sfx", true)
		if node.toggle_mode:
			node.toggled.connect(func(_on): play("ui_toggle"))
		else:
			node.pressed.connect(func(): play("ui_click"))
		node.mouse_entered.connect(func():
			if is_instance_valid(node) and not node.disabled:
				play_throttled("ui_hover", 0.05))
	elif node is Slider:
		node.set_meta("_ui_sfx", true)
		node.value_changed.connect(func(_v): play_throttled("ui_tick", 0.06))
	elif node is LineEdit:
		node.set_meta("_ui_sfx", true)
		node.text_changed.connect(func(_t): play_throttled("ui_type", 0.03))
