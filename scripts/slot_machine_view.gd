extends Node3D
## The slot machine as THIS player sees it (presentation only, no game
## logic, no networking): the cabinet from DecorProps.slot_machine(), the
## lever, the reel, the result popping above the machine, the jackpot /
## de-jackpot shows and the sounds. minigame_slot_machine.gd drives it:
##
##     start_spin()          lever + reel spinning freely (result not known yet)
##     stop_on(prize, cb)    the reel slows down and stops ON `prize` (the
##                           server's draw), then cb() and the result show
##     abort_spin(message)   the server refused: reel stops on any face
##     is_busy()             spinning or showing a result
##
## Every player has "their" machine: the scene is the same for everyone,
## but each client only animates its own draws.
##
## Set `lots` (reel faces, prize values), the durations and `group` before
## add_child().

signal reel_stopped(prize: int)

const DecorKit := preload("res://scripts/decor/decor_kit.gd")
const DecorProps := preload("res://scripts/decor/decor_props.gd")
const UiStyle := preload("res://scripts/ui_style.gd")

const JACKPOT := 67
const FREE_SPIN_SPEED := TAU * 2.2  # rad/s while waiting for the server
const MIN_DECEL_SECONDS := 1.0
const IDLE_TEXT := "TIREZ LE LEVIER"
const CHASE_PERIOD := 0.5
const LIGHT_COLOR := Color(1.0, 0.45, 0.5)
const LIGHT_ENERGY := 0.7
const NEON_ENERGY := 2.0
const BULB_ON := 2.5
const BULB_OFF := 0.4
const BULB_COLOR := Color(1.0, 0.78, 0.4)
const GOLD := Color(1.0, 0.8, 0.25)
const GLITCH_CHARS := "#%&@$!?01<>/\\"

## Kenney CC0 sounds (assets/sounds/, see CREDITS.md).
const SFX := {
	"lever": preload("res://assets/sounds/metalLatch.ogg"),
	"tick": preload("res://assets/sounds/tick_004.ogg"),
	"stop": preload("res://assets/sounds/metalClick.ogg"),
	"win_small": preload("res://assets/sounds/confirmation_004.ogg"),
	"win_big": preload("res://assets/sounds/threeTone2.ogg"),
	"zero": preload("res://assets/sounds/bong_001.ogg"),
	"lose_small": preload("res://assets/sounds/error_003.ogg"),
	"lose_big": preload("res://assets/sounds/zapThreeToneDown.ogg"),
	"coins": preload("res://assets/sounds/handleCoins.ogg"),
	"coins_short": preload("res://assets/sounds/handleCoins2.ogg"),
	"jackpot": preload("res://assets/sounds/jingles_NES12.ogg"),
	"dejackpot": preload("res://assets/sounds/jingles_NES11.ogg"),
	"boom": preload("res://assets/sounds/lowFrequency_explosion_001.ogg"),
	"alarm": preload("res://assets/sounds/forceField_000.ogg"),
}

var lots: Array = []  # prize values, one reel face each
var spin_seconds := 2.0
var result_seconds := 1.0
var special_result_seconds := 2.5
var group := ""

var _m: Dictionary  # DecorProps.slot_machine()'s handles
var _faces: Array = []  # prize per reel face, in reel order
var _step := 0.0
var _spinning := false  # free spin, result not known yet
var _decelerating := false
var _spin_clock := 0.0
var _last_face := 0
var _fx_left := 0.0
var _fx_total := 0.0
var _mode := ""  # "", "jackpot", "dejackpot": continuous effects in _process
var _clock := 0.0
var _chase_clock := 0.0
var _chase_period := CHASE_PERIOD
var _chase_on := true
var _scheduled: Array = []  # [seconds_left, Callable]: delayed effects, cancelled with the node
var _players: Array[AudioStreamPlayer3D] = []
var _next_player := 0
var _tick_player: AudioStreamPlayer3D
var _ui_player: AudioStreamPlayer
var _pop_rest := Vector3.ZERO
var _pop_tween: Tween
var _lever_tween: Tween
var _light_tween: Tween


func _ready() -> void:
	# Faces in a fixed scrambled order (same on every PC), so the reel
	# doesn't read -67, -10, -5... like a ruler.
	_faces = lots.duplicate()
	_faces.sort()
	var rng := RandomNumberGenerator.new()
	rng.seed = 67
	for i in range(_faces.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = _faces[i]
		_faces[i] = _faces[j]
		_faces[j] = tmp
	var symbols := []
	for prize in _faces:
		symbols.append([prize_text(prize), _reel_color(prize)])
	_m = DecorProps.slot_machine(self, Vector3.ZERO, 0.0, symbols, group)
	_step = _m["reel_step"]
	_pop_rest = _m["pop"].position
	_m["screen"].text = IDLE_TEXT

	for i in 4:
		var p := AudioStreamPlayer3D.new()
		p.position = Vector3(0, 1.2, 0.4)
		p.unit_size = 6.0
		p.bus = "Sfx"
		add_child(p)
		_players.append(p)
	_tick_player = AudioStreamPlayer3D.new()
	_tick_player.position = Vector3(0, 1.2, 0.4)
	_tick_player.unit_size = 6.0
	_tick_player.max_polyphony = 6
	_tick_player.stream = SFX["tick"]
	_tick_player.volume_db = -6.0
	_tick_player.bus = "Sfx"
	add_child(_tick_player)
	_ui_player = AudioStreamPlayer.new()
	_ui_player.volume_db = -8.0
	_ui_player.bus = "Sfx"
	add_child(_ui_player)


static func prize_text(prize: int) -> String:
	return "0" if prize == 0 else "%+d" % prize


func set_paytable(text: String) -> void:
	_m["paytable"].text = text


## The reel hasn't stopped on its prize yet.
func is_turning() -> bool:
	return _spinning or _decelerating


func is_busy() -> bool:
	return _spinning or _decelerating or _fx_left > 0.0


# =======================================================================
# Spin
# =======================================================================

func start_spin() -> bool:
	if is_busy():
		return false
	_spinning = true
	_spin_clock = 0.0
	_m["screen"].text = "BONNE CHANCE..."
	pull_lever()
	return true


## The lever comes down and springs back, with the token and the latch —
## start_spin() does it; the intro cinematic also pulls it again while the
## reel is still spinning (the rat pulls faster and faster).
func pull_lever(down_seconds := 0.18) -> void:
	AudioManager.play("slot_token")
	_play("lever")
	if _lever_tween:
		_lever_tween.kill()
	var lever: Node3D = _m["lever"]
	_lever_tween = create_tween()
	_lever_tween.tween_property(lever, "rotation:x", 1.15, down_seconds).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_lever_tween.tween_property(lever, "rotation:x", 0.0, 0.55).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)


## The lever's red ball, where a hand grabs it (world space).
func lever_knob() -> Vector3:
	return (_m["lever"] as Node3D).global_transform * Vector3(0, 0.44, 0)


## The small message screen's text (it goes back to IDLE_TEXT after a show).
func set_screen(text: String) -> void:
	_m["screen"].text = text


## The reel decelerates (cubic Hermite: leaves at the free-spin speed,
## arrives at rest) and stops with `prize` on the payline, at least half a
## turn later; the whole spin lasts ~spin_seconds from the lever pull.
## `on_stopped` runs when it stops — the moment the points may be shown.
func stop_on(prize: int, on_stopped := Callable()) -> void:
	if not _spinning:
		start_spin()
	_spinning = false
	_decelerating = true
	var reel: Node3D = _m["reel"]
	var face := maxi(_faces.find(prize), 0)
	var duration := maxf(spin_seconds - _spin_clock, MIN_DECEL_SECONDS)
	var momentum := FREE_SPIN_SPEED * duration
	var from := reel.rotation.x
	# Face i is on the payline when rotation.x == -i * step (mod TAU).
	var target := -face * _step
	target += ceilf((from + momentum / 2.0 - target) / TAU) * TAU
	var distance := target - from
	var hermite := func(s: float) -> void:
		reel.rotation.x = from + momentum * (s * s * s - 2.0 * s * s + s) + distance * (3.0 * s * s - 2.0 * s * s * s)
	var stopped := func() -> void:
		reel.rotation.x = fposmod(target, TAU)
		_last_face = _face_on_payline()
		_decelerating = false
		_play("stop")
		reel_stopped.emit(prize)
		if on_stopped.is_valid():
			on_stopped.call()
		play_result_fx(prize)
	var tween := create_tween()
	tween.tween_method(hermite, 0.0, 1.0, duration)
	# Little mechanical clunk past the payline and back.
	tween.tween_property(reel, "rotation:x", target + 0.05, 0.05)
	tween.tween_property(reel, "rotation:x", target, 0.1).set_trans(Tween.TRANS_SINE)
	tween.tween_callback(stopped)


## The server refused the draw: the reel stops on the nearest face, no
## result, and the screen says why.
func abort_spin(message: String) -> void:
	if not _spinning:
		return
	_spinning = false
	_decelerating = true
	var reel: Node3D = _m["reel"]
	var target := ceilf(reel.rotation.x / _step + 1.0) * _step
	var stopped := func() -> void:
		reel.rotation.x = fposmod(target, TAU)
		_decelerating = false
		_m["screen"].text = message
	var tween := create_tween()
	tween.tween_property(reel, "rotation:x", target, 0.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_callback(stopped)


func _face_on_payline() -> int:
	return posmod(-roundi(_m["reel"].rotation.x / _step), _faces.size())


# =======================================================================
# Result show
# =======================================================================

## The result: big number popping above the machine (green gain, red loss,
## neutral 0), the screen, a sound — and for +67 / -67 the full show.
## Public so the dev tools (screenshots, perf) can trigger any of them.
func play_result_fx(prize: int) -> void:
	_end_fx()
	var special := absi(prize) == JACKPOT
	_fx_total = special_result_seconds if special else result_seconds
	_fx_left = _fx_total
	_clock = 0.0
	var light: OmniLight3D = _m["light"]

	if prize == JACKPOT:
		_mode = "jackpot"
		_pop("JACKPOT !\n+67", GOLD, true)
		_m["screen"].text = "*** JACKPOT ***"
		_chase_period = 0.07
		_set_bulbs_color(Color(1.0, 0.9, 0.6))
		_m["neon"].emission = GOLD
		_m["coins"].restart()
		_schedule(0.25, func(): _m["coin_spill"].restart())
		_play("jackpot")
		_play("coins")
		_schedule(0.6, func(): _play("coins_short", 0.0, 1.1))
		_schedule(1.1, func(): _play("coins", -2.0, 0.9))
		light.light_color = GOLD
	elif prize == -JACKPOT:
		_mode = "dejackpot"
		_pop("DÉ-JACKPOT\n-67", UiStyle.DANGER, true)
		_chase_on = false
		_set_bulbs_energy(0.0, 0.0)
		light.light_color = Color(1.0, 0.08, 0.06)
		_m["payline"].emission_energy_multiplier = 0.0
		_m["sparks"].restart()
		_schedule(0.45, func(): _m["sparks"].restart())
		_schedule(0.9, func(): _m["sparks"].restart())
		_play("boom")
		_play("dejackpot", -2.0)
		for i in 3:
			_schedule(0.15 + i * 0.6, func(): _play("alarm", -3.0, 0.75))
	else:
		var color: Color = UiStyle.TEXT if prize == 0 else (UiStyle.OK if prize > 0 else UiStyle.DANGER)
		_pop(prize_text(prize), color, false)
		_m["screen"].text = "%s PT%s" % [prize_text(prize), "S" if absi(prize) > 1 else ""]
		if prize >= 10:
			_play("win_big")
			_play("coins_short")
			_chase_period = 0.1
		elif prize > 0:
			_play("win_small")
			AudioManager.play("slot_chips")
		elif prize == 0:
			_play("zero")
		elif prize <= -10:
			_play("lose_big")
			_mode = "shake"
		else:
			_play("lose_small")
		if prize != 0:
			light.light_color = Color(0.3, 1.0, 0.45) if prize > 0 else Color(1.0, 0.15, 0.12)
			light.light_energy = 2.0 if absi(prize) >= 10 else 1.1
			_light_tween = create_tween()
			_light_tween.tween_property(light, "light_energy", LIGHT_ENERGY, _fx_total * 0.8)


## Text pops up, bounces, then fades out rising (special: pulses meanwhile).
func _pop(text: String, color: Color, special: bool) -> void:
	var pop: Label3D = _m["pop"]
	if _pop_tween:
		_pop_tween.kill()
	pop.text = text
	pop.modulate = color
	pop.outline_modulate.a = 0.9
	pop.position = _pop_rest
	pop.scale = Vector3.ONE * 0.2
	pop.visible = true
	var hold := maxf(_fx_total - 0.63, 0.1)
	_pop_tween = create_tween()
	_pop_tween.tween_property(pop, "scale", Vector3.ONE * 1.25, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_pop_tween.tween_property(pop, "scale", Vector3.ONE, 0.12).set_trans(Tween.TRANS_SINE)
	if special:
		var pulses := maxi(int(hold / 0.3), 1)
		for i in pulses:
			_pop_tween.tween_property(pop, "scale", Vector3.ONE * 1.12, hold / pulses / 2.0)
			_pop_tween.tween_property(pop, "scale", Vector3.ONE, hold / pulses / 2.0)
	else:
		_pop_tween.tween_interval(hold)
	_pop_tween.tween_property(pop, "position:y", _pop_rest.y + 0.3, 0.35)
	_pop_tween.parallel().tween_property(pop, "modulate:a", 0.0, 0.35)
	_pop_tween.parallel().tween_property(pop, "outline_modulate:a", 0.0, 0.35)
	_pop_tween.tween_callback(func(): pop.visible = false)


## Back to the idle look (lights, neon, bulbs, screen, position).
func _end_fx() -> void:
	if _light_tween:
		_light_tween.kill()
	_mode = ""
	_fx_left = 0.0
	_chase_period = CHASE_PERIOD
	_chase_on = true
	var light: OmniLight3D = _m["light"]
	light.light_color = LIGHT_COLOR
	light.light_energy = LIGHT_ENERGY
	_m["neon"].emission = DecorKit.COL_ACCENT
	_m["neon"].emission_energy_multiplier = NEON_ENERGY
	_m["payline"].emission_energy_multiplier = 2.2
	_set_bulbs_color(BULB_COLOR)
	_m["visual"].position = Vector3.ZERO
	_m["pop"].position = _pop_rest
	_m["screen"].text = IDLE_TEXT


# =======================================================================
# Per frame: free spin + ticks, bulbs chase, continuous show effects
# =======================================================================

func _process(delta: float) -> void:
	if _m.is_empty():
		return
	_run_scheduled(delta)
	var reel: Node3D = _m["reel"]
	if _spinning:
		_spin_clock += delta
		reel.rotation.x += FREE_SPIN_SPEED * delta
	if _spinning or _decelerating:
		var face := _face_on_payline()
		if face != _last_face:
			_last_face = face
			_tick_player.pitch_scale = randf_range(0.95, 1.08)
			_tick_player.play()

	_chase_clock += delta
	if _chase_on and _chase_clock >= _chase_period:
		_chase_clock = 0.0
		var a_on: bool = _m["bulbs_a"].emission_energy_multiplier < 1.0
		_set_bulbs_energy(BULB_ON if a_on else BULB_OFF, BULB_OFF if a_on else BULB_ON)

	if _fx_left > 0.0:
		_fx_left -= delta
		_clock += delta
		_process_show()
		if _fx_left <= 0.0:
			_end_fx()


func _process_show() -> void:
	var light: OmniLight3D = _m["light"]
	match _mode:
		"jackpot":
			# Gold strobe, neon and payline blinking with it.
			var on := fmod(_clock, 0.2) < 0.1
			light.light_energy = 4.0 if on else 0.4
			_m["neon"].emission_energy_multiplier = 3.5 if on else 1.0
			_m["payline"].emission_energy_multiplier = 4.0 if on else 0.3
			_m["screen"].text = "*** JACKPOT ***" if fmod(_clock, 0.4) < 0.25 else "+67 +67 +67"
		"dejackpot":
			# Red rotating-beacon pulse, the machine shaking, neon dying,
			# the screen glitching.
			light.light_energy = 0.3 + 3.2 * maxf(sin(_clock * TAU * 2.5), 0.0)
			var shaking := _clock < 1.5
			_m["visual"].position = Vector3(randf_range(-1, 1), randf_range(-0.4, 0.4), randf_range(-1, 1)) * 0.014 if shaking else Vector3.ZERO
			if _clock < 0.9:
				_m["neon"].emission_energy_multiplier = NEON_ENERGY if randf() < 0.45 else 0.0
			else:
				_m["neon"].emission_energy_multiplier = 0.0
			if _clock < 1.2:
				var glitch := ""
				for i in 13:
					glitch += GLITCH_CHARS[randi() % GLITCH_CHARS.length()]
				_m["screen"].text = glitch
			else:
				_m["screen"].text = "-67 // ERREUR"
			var pop: Label3D = _m["pop"]
			if _clock < _fx_total - 0.4:
				pop.position = _pop_rest + Vector3(randf_range(-1, 1), randf_range(-1, 1), 0) * 0.03
		"shake":
			_m["visual"].position = Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)) * 0.006 if _clock < 0.4 else Vector3.ZERO


func _set_bulbs_energy(a: float, b: float) -> void:
	_m["bulbs_a"].emission_energy_multiplier = a
	_m["bulbs_b"].emission_energy_multiplier = b


func _set_bulbs_color(color: Color) -> void:
	for key in ["bulbs_a", "bulbs_b"]:
		_m[key].albedo_color = color
		_m[key].emission = color


func _schedule(seconds: float, callable: Callable) -> void:
	_scheduled.append([seconds, callable])


func _run_scheduled(delta: float) -> void:
	if _scheduled.is_empty():
		return
	var due: Array = []
	for item in _scheduled:
		item[0] -= delta
		if item[0] <= 0.0:
			due.append(item)
	for item in due:
		_scheduled.erase(item)
		item[1].call()


# =======================================================================
# Sounds
# =======================================================================

func _play(sfx: String, volume_db := 0.0, pitch := 1.0) -> void:
	var p := _players[_next_player]
	_next_player = (_next_player + 1) % _players.size()
	p.stream = SFX[sfx]
	p.volume_db = volume_db
	p.pitch_scale = pitch
	p.play()


## Another player's jackpot / de-jackpot (non-positional, quieter).
func play_announce(prize: int) -> void:
	_ui_player.stream = SFX["jackpot"] if prize > 0 else SFX["dejackpot"]
	_ui_player.play()


static func _reel_color(prize: int) -> Color:
	if prize == JACKPOT:
		return Color(0.85, 0.42, 0.0)
	if prize == -JACKPOT:
		return Color(0.06, 0.02, 0.03)
	if prize > 0:
		return Color(0.04, 0.42, 0.16)
	if prize < 0:
		return Color(0.68, 0.03, 0.08)
	return Color(0.12, 0.1, 0.18)
