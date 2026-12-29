extends Node3D
## The intro cinematic (owner's brief: docs/PROMPT_CINEMATIQUE.md, CLAUDE.md
## §4k): 30 s, played by every player when the match starts (GameManager's
## INTRO state), each on their own — nothing is synced while it runs, it's
## deterministic — and skippable by holding the "skip_cinematic" action
## (Space by default) for SKIP_HOLD_SECONDS.
##
## Story: our rat — the players' rat, no name — loses everything at the
## SCAM CASINO's slot machine; two bodybuilder rats (the bouncers: the same
## rat pumped up, rat_outfit.gd's "bouncer" variant) carry him off to HIS
## room in the house, throw him in and slam the door; the room's radio tells
## him through its bubble that his freedom is the game.
##
## Built in code like the mini-games: the casino (decor_casino.gd; the hero
## machine is slot_machine_view.gd, with its DÉ-JACKPOT show), the house's
## hall (decor_hall.gd) with the 8 doors, and ONE furnished room — the local
## player's own (NetworkManager.players' room number) — three rats
## (rat_avatar.gd as puppets: no snapshots, the clips played from here, +
## intro_rig.gd for their hands), one camera.
##
## Timeline = SHOTS: a cut runs _enter_shot(), then _tick_shot() every frame
## with the time spent in the shot; one-off cues inside a shot fire once
## (_cue()), so a frame that jumps past them (dev_speed) still plays them.
## The coin and the radio's text are functions of the global time.
##
## End (played out or skipped): `finished` once, then
## GameManager.request_intro_done(); skipping is a VOTE: the cinematic
## goes on for that player, and it stops for everyone when ALL have voted
## (or watched it to the end). Meanwhile it shows the votes "(n / N)"
## until the server starts the first round (it changes the scene).
##
## Layers (the house's rule, house.gd): the hall = render layer bit 0, its
## lights light only that; the room = its own bit; the doors both. The
## casino (far away, CASINO_ORIGIN) and the house are only drawn when the
## camera is in them. Lights: casino 5 (decor_casino.gd), hall 6, room 6;
## nothing new — the radio glows by emission.

signal finished(skipped: bool)

const DecorKit := preload("res://scripts/decor/decor_kit.gd")
const DecorProps := preload("res://scripts/decor/decor_props.gd")
const DecorLayout := preload("res://scripts/decor/decor_layout.gd")
const DecorHall := preload("res://scripts/decor/decor_hall.gd")
const DecorCasino := preload("res://scripts/decor/decor_casino.gd")
const House := preload("res://scripts/house/house.gd")
const RatAvatar := preload("res://scripts/house/rat_avatar.gd")
const IntroRig := preload("res://scripts/intro/intro_rig.gd")
const SlotView := preload("res://scripts/slot_machine_view.gd")
const UiStyle := preload("res://scripts/ui_style.gd")
const EasterEgg := preload("res://scripts/easter_egg.gd")

const SKIP_HOLD_SECONDS := 1.0
## A late loader with less than this before the server's safety limit goes
## straight to the waiting screen.
const MIN_SECONDS_TO_PLAY := 4.0
const CASINO_ORIGIN := Vector3(0, 0, 80)
const HALL_BIT := 1
## [start (s), shot]. The last one lasts until the end (GameManager.INTRO_SECONDS).
const SHOTS := [
	[0.0, "card"],
	[2.0, "casino_wide"],
	[4.4, "casino_close"],
	[6.5, "dejackpot"],
	[8.7, "pockets"],
	[9.4, "coin"],
	[10.6, "broke"],
	[12.4, "bouncers_in"],
	[13.9, "pose_a"],
	[14.6, "pose_b"],
	[15.3, "lift"],
	[16.7, "hall"],
	[18.3, "throw"],
	[19.7, "slam"],
	[20.9, "radio_on"],
	[22.1, "message"],
	[25.3, "face"],
	[26.9, "message2"],
	[28.9, "phone"],
	[29.7, "title"],
]
const CARD_TEXT := "Il était une fois un rat\nqui croyait en sa chance."
## The radio's message (the bubble), typed from TYPE_START at TYPE_CPS
## characters a second, LINE_PAUSE between lines.
const RADIO_LINES := [
	"ICI LES VIDEURS DU SCAM CASINO.",
	"TU NOUS DOIS 1 000 000 DE FROMAGES.",
	"TA LIBERTÉ ? GAGNE LE JEU.",
	"LES AUTRES RATS AUSSI : UN SEUL SORTIRA.",
	"BONNE CHANCE. (ON RIGOLE : Y'EN A PAS.)",
]
const TYPE_START := 22.1
const TYPE_CPS := 36.0
const LINE_PAUSE := 0.22
## The SOLDE counter: one bet per lever pull.
const START_MONEY := 1000
const BUBBLE_WIDTH_M := 2.5
## Casino frame (decor_casino.gd): where our rat plays.
const RAT_AT := Vector3(0.22, 0, -1.98)
## Room frame: the radio, where the rat lands, the phone.
const RADIO_AT := Vector3(-0.65, 0, -0.45)
const LAND_AT := Vector3(1.0, 0, -0.55)  # on the rug
const PHONE_AT := Vector3(0, 0.95, -2.2)
const HALL_X := 5.37  # the hall's center line, in a room's frame
const CINE_CLIPS := {"Interact": false, "Fixing_Kneeling": true, "Walk_Formal": true, "Push": false,
	"Crouch_Idle": true, "Hit_Chest": false, "Death01": false, "Jog_Fwd": true, "Idle": true, "A_TPose": true}

static var _cine_library: AnimationLibrary

## Dev tools: >1 plays it faster (perf_scenes), 0 holds it (screenshots).
var dev_speed := 1.0
## Time since the start (s).
var elapsed := 0.0
var done := false
var skipped := false
## How many times `finished` was emitted (tests: exactly once).
var finish_count := 0
var skip_hold := 0.0
var shot_name := ""
var room_number := 1

var _shot := -1
var _shot_start := 0.0
var _cues := {}
var _world: Node3D
var _casino: Node3D
var _house: Node3D
var _hall: Node3D
var _room: Node3D
var _room_xf := Transform3D()
var _camera: Camera3D
var _cam_a := [Vector3.ZERO, Vector3.FORWARD]
var _cam_b := [Vector3.ZERO, Vector3.FORWARD]
var _cam_seconds := 1.0
var _shake := 0.0
var _shake_amp := 0.0
var rat: Node3D
var bouncer_a: Node3D
var bouncer_b: Node3D
var slot: Node3D  # slot_machine_view.gd
var door: Node3D  # room_door.gd
var bubble: Node3D  # score_bubble.gd
var _radio: Dictionary
var _wheel: Node3D
var _coin: Node3D
var _pockets: Array[Node3D] = []
var _static: AudioStreamPlayer3D
var _bell: AudioStreamPlayer3D
var _typed := -1
var _money := float(START_MONEY)
var _money_target := float(START_MONEY)
## UI
var _card: ColorRect
var _card_label: Label
var _title_label: Label
var _money_label: Label
var _flash: ColorRect
var _skip_ring: Control
var _skip_label: Label
var _wait_label: Label
var _options_ui: CanvasLayer
var _menu_was_open := false


func _ready() -> void:
	var players: Dictionary = NetworkManager.players
	room_number = int(players.get(multiplayer.get_unique_id(), {}).get("room", 1))
	room_number = clampi(room_number, 1, House.ROOM_COUNT)
	_room_xf = House.room_transform(room_number)
	_world = Node3D.new()
	_world.name = "World"
	add_child(_world)
	DecorKit.add_environment(self)
	DecorKit.add_screen_fx(self)
	_build_casino()
	_build_house()
	_build_actors()
	_camera = Camera3D.new()
	_camera.name = "Camera"
	_camera.current = true
	_world.add_child(_camera)
	_build_ui()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_update(0.0)
	# Arrived too late (the others are nearly done): straight to the wait.
	if GameManager.state["match_state"] == GameManager.MatchState.INTRO and GameManager.intro_seconds_left() < MIN_SECONDS_TO_PLAY:
		_finish(true)


func _process(delta: float) -> void:
	_sync_mouse()
	if not done:
		_read_skip(delta)
	# Skipping is a VOTE (owner 2026-10-24): the cinematic goes on until
	# everyone has skipped (the server then changes the scene) or its end.
	if elapsed < GameManager.INTRO_SECONDS:
		elapsed += delta * dev_speed
		_update(minf(elapsed, GameManager.INTRO_SECONDS))
		if elapsed >= GameManager.INTRO_SECONDS:
			_finish(false)
	_wait_label.visible = done
	if done:
		var progress := GameManager.intro_progress()
		if elapsed < GameManager.INTRO_SECONDS:
			_wait_label.text = "Vous passez — elle s'arrête quand tout le monde passe (%d / %d)" % progress
		else:
			_wait_label.text = "En attente des autres joueurs... (%d / %d)" % progress


## Hold to skip: the ring fills in SKIP_HOLD_SECONDS; let go = it empties.
func _read_skip(delta: float) -> void:
	var holding: bool = Input.is_action_pressed("skip_cinematic") and not (_options_ui and _options_ui.is_open())
	skip_hold = skip_hold + delta if holding else 0.0
	_skip_ring.set("progress", clampf(skip_hold / SKIP_HOLD_SECONDS, 0.0, 1.0))
	_skip_ring.queue_redraw()
	if skip_hold >= SKIP_HOLD_SECONDS:
		_finish(true)


func _finish(was_skipped: bool) -> void:
	if done:
		return
	done = true
	skipped = was_skipped
	finish_count += 1
	_skip_ring.visible = false
	_skip_label.visible = false
	print("[Intro] %s a %.1f s" % ["passee" if skipped else "terminee", elapsed])
	finished.emit(skipped)
	GameManager.request_intro_done()


## The cursor shows while the Escape menu is open (on change only, like
## player_look.gd: nothing fights another script over it every frame).
func _sync_mouse() -> void:
	var menu: bool = _options_ui != null and _options_ui.is_open()
	if menu != _menu_was_open:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if menu else Input.MOUSE_MODE_CAPTURED
	_menu_was_open = menu


# =======================================================================
# Timeline
# =======================================================================

func _update(t: float) -> void:
	var index := 0
	for i in SHOTS.size():
		if t >= SHOTS[i][0]:
			index = i
	while _shot < index:
		if _shot >= 0:
			_tick_shot(SHOTS[_shot][1], _shot_end(_shot) - SHOTS[_shot][0])  # its cues, even if skipped over
		_shot += 1
		_shot_start = SHOTS[_shot][0]
		shot_name = SHOTS[_shot][1]
		_enter_shot(shot_name)
	_tick_shot(shot_name, t - _shot_start)
	_update_coin(t)
	_update_radio_text(t)
	_update_camera(t - _shot_start)
	_update_hud(t)
	if _wheel:
		_wheel.rotation.y = t * 1.4


func _shot_end(i: int) -> float:
	return SHOTS[i + 1][0] if i + 1 < SHOTS.size() else GameManager.INTRO_SECONDS


## True once per `key`, when the shot's time `lt` reaches `at`.
func _cue(key: String, lt: float, at: float) -> bool:
	if lt < at or _cues.has(key):
		return false
	_cues[key] = true
	return true


func _enter_shot(shot: String) -> void:
	var in_casino := shot in ["casino_wide", "casino_close", "dejackpot", "pockets", "coin", "broke", "bouncers_in", "pose_a", "pose_b", "lift"]
	var in_house := shot in ["hall", "throw", "slam", "radio_on", "message", "face", "message2", "phone"]
	_casino.visible = in_casino
	_house.visible = in_house
	_set_audible(_casino, in_casino)
	_set_audible(_house, in_house)
	_card.visible = shot == "card" or shot == "title"
	_card_label.visible = shot == "card"
	_title_label.visible = shot == "title"
	match shot:
		"card":
			_cam(_cw(Vector3(2.7, 1.65, 1.6)), _cw(Vector3(0, 1.25, -2.2)), 0.0)
		"casino_wide":
			_place(rat, _cw(RAT_AT), 0.0)
			_clip(rat, "Idle", 0.0)
			_cam(_cw(Vector3(3.3, 2.0, 2.4)), _cw(Vector3(0.0, 1.2, -2.2)), 55.0,
				_cw(Vector3(2.2, 1.55, -1.0)), _cw(Vector3(0.1, 1.3, -2.25)))
		"casino_close":
			_cam(_cw(Vector3(1.6, 1.58, -2.12)), _cw(Vector3(0.18, 1.42, -2.05)), 42.0,
				_cw(Vector3(1.5, 1.56, -2.1)), _cw(Vector3(0.2, 1.44, -2.05)))
		"dejackpot":
			_cam(_cw(Vector3(-1.0, 1.35, 0.1)), _cw(Vector3(0.05, 1.55, -2.45)), 55.0,
				_cw(Vector3(-0.85, 1.4, -0.3)), _cw(Vector3(0.05, 1.55, -2.45)))
		"pockets":
			_rig(rat).release("Right")
			_place(rat, _cw(RAT_AT), PI)
			_clip(rat, "Idle", 0.0)
			rat.outfit.head_pitch = -0.25
			_cam(_cw(Vector3(0.32, 1.15, 0.55)), _cw(Vector3(0.22, 1.0, -1.98)), 50.0,
				_cw(Vector3(0.3, 1.1, 0.2)), _cw(Vector3(0.22, 0.98, -1.98)))
		"coin":
			_cam(_cw(Vector3(0.62, 0.12, -0.85)), _cw(Vector3(0.82, 0.02, -1.42)), 48.0,
				_cw(Vector3(0.68, 0.1, -0.9)), _cw(Vector3(0.98, 0.0, -1.28)))
		"broke":
			for side in ["Left", "Right"]:
				_rig(rat).release(side)
			for p in _pockets:
				p.visible = true
			_clip(rat, "Fixing_Kneeling", 0.0)
			rat.outfit.head_pitch = -0.35
			slot.set_screen("FAUCHÉ")
			AudioManager.set_music_context("")  # the saloon tune fades out: silence for the bouncers
			_cam(_cw(Vector3(0.6, 1.05, -0.05)), _cw(Vector3(0.15, 0.85, -2.1)), 50.0,
				_cw(Vector3(0.52, 1.0, -0.4)), _cw(Vector3(0.17, 0.86, -2.1)))
		"bouncers_in":
			_cam(_cw(Vector3(0.2, 1.0, 1.35)), _cw(Vector3(0.2, 1.1, -2.0)), 58.0)
			for b in [bouncer_a, bouncer_b]:
				b.visible = true
				_clip(b, "Walk_Formal", 0.0, 1.35)
		"pose_a":
			for b in [bouncer_a, bouncer_b]:
				_clip(b, "Idle", 0.15)
			_place(bouncer_a, _cw(Vector3(-0.55, 0, -1.8)), PI)
			_place(bouncer_b, _cw(Vector3(1.0, 0, -1.8)), PI)
			_cam(_cw(Vector3(-0.5, 0.95, 0.55)), _cw(Vector3(-0.55, 1.55, -1.8)), 50.0,
				_cw(Vector3(-0.5, 0.9, 0.15)), _cw(Vector3(-0.55, 1.6, -1.8)))
		"pose_b":
			_cam(_cw(Vector3(1.05, 0.95, 0.55)), _cw(Vector3(1.0, 1.55, -1.8)), 50.0,
				_cw(Vector3(1.05, 0.9, 0.15)), _cw(Vector3(1.0, 1.6, -1.8)))
		"lift":
			for b in [bouncer_a, bouncer_b]:
				_rig(b).pose = ""
				_rig(b).pose_weight = 0.0
				b.outfit.flex = 0.0
			for p in _pockets:
				p.visible = false
			_clip(rat, "Jog_Fwd", 0.15, 2.4)
			rat.outfit.head_pitch = 0.1
			_cam(_cw(Vector3(0.25, 1.3, 1.1)), _cw(Vector3(0.22, 1.45, -1.9)), 55.0,
				_cw(Vector3(0.25, 1.35, 0.75)), _cw(Vector3(0.22, 1.5, -1.6)))
		"hall":
			_set_layers(rat, HALL_BIT)
			for b in [bouncer_a, bouncer_b]:
				_set_layers(b, HALL_BIT)
				_clip(b, "Walk_Formal", 0.0, 1.1)
			_clip(rat, "Jog_Fwd", 0.0, 2.6)
		"throw":
			_clip(bouncer_a, "Push", 0.1, 1.4)
			_clip(bouncer_b, "Idle", 0.2)
			_clip(rat, "A_TPose", 0.15)
			for side in ["Left", "Right"]:
				_rig(rat).release(side)
				_rig(bouncer_a).release(side)
				_rig(bouncer_b).release(side)
			_cam(_rw(Vector3(-0.9, 1.4, 1.9)), _rw(Vector3(2.2, 0.9, 0.4)), 60.0,
				_rw(Vector3(-0.75, 1.35, 1.75)), _rw(Vector3(2.0, 0.8, 0.3)))
		"slam":
			_cam(_rw(Vector3(-1.3, 0.6, 0.2)), _rw(Vector3(3.0, 1.0, 0.8)), 56.0,
				_rw(Vector3(-1.15, 0.6, 0.2)), _rw(Vector3(3.0, 1.05, 0.85)))
		"radio_on":
			_cam(_rw(Vector3(2.3, 1.75, 1.9)), _rw(Vector3(0.15, 1.05, -0.5)), 60.0,
				_rw(Vector3(2.15, 1.7, 1.7)), _rw(Vector3(0.1, 1.15, -0.5)))
		"message":
			_cam(_rw(Vector3(2.25, 1.65, -0.2)), _rw(Vector3(-0.65, 1.95, -0.45)), 55.0,
				_rw(Vector3(2.05, 1.62, -0.25)), _rw(Vector3(-0.65, 1.95, -0.45)))
		"face":
			_cam(_rw(Vector3(-0.05, 1.45, -0.25)), _rw(Vector3(LAND_AT.x, 1.52, LAND_AT.z)), 44.0,
				_rw(Vector3(0.1, 1.48, -0.3)), _rw(Vector3(LAND_AT.x, 1.54, LAND_AT.z)))
		"message2":
			_cam(_rw(Vector3(2.4, 1.9, 1.6)), _rw(Vector3(-0.5, 1.75, -0.5)), 58.0,
				_rw(Vector3(2.2, 1.85, 1.35)), _rw(Vector3(-0.5, 1.75, -0.5)))
		"phone":
			_cam(_rw(Vector3(2.3, 1.5, -0.1)), _rw(PHONE_AT), 52.0,
				_rw(Vector3(2.15, 1.48, -0.3)), _rw(PHONE_AT))
		"title":
			_world.visible = false
			_card.color = Color.BLACK
			if _bell:
				_bell.stop()
			if _static:
				_static.stop()
			AudioManager.play("intro_title")


func _tick_shot(shot: String, lt: float) -> void:
	match shot:
		"card":
			# The neon card: flickers on, holds, flickers off.
			var on := lt > 0.15 and fmod(lt * 13.0, 1.0) > (0.6 if lt < 0.6 or lt > 1.75 else -1.0)
			_card_label.modulate.a = 1.0 if on else 0.15
		"casino_wide":
			_card_label.visible = false
			_card.visible = lt < 0.25
			_card.color.a = 1.0 - lt / 0.25
			if lt >= 0.3:
				_rig(rat).reach("Right", _knob_grip(), clampf((lt - 0.3) / 0.22, 0.0, 1.0) if lt < 1.25 else clampf(1.0 - (lt - 1.25) / 0.3, 0.0, 1.0))
			if _cue("pull1", lt, 0.55):
				slot.spin_seconds = 1.4
				slot.result_seconds = 0.3
				slot.start_spin()
				_bet(300)
			if _cue("stop1", lt, 0.95):
				slot.stop_on(-2)
			rat.outfit.head_pitch = -0.12
		"casino_close":
			_rig(rat).reach("Right", _knob_grip(), 1.0)
			# Faster and faster, the head twitching with every pull.
			if _cue("pull2", lt, 0.1):
				if not slot.start_spin():
					slot.pull_lever()
				_bet(250)
			for pull in [[0.85, 200, 0.16], [1.35, 150, 0.13], [1.75, 80, 0.11]]:
				if _cue("pull%.2f" % pull[0], lt, pull[0]):
					slot.pull_lever(pull[2])
					_bet(pull[1])
			rat.outfit.head_pitch = -0.08 + sin(lt * 23.0) * 0.06 * minf(lt, 1.0)
		"dejackpot":
			_rig(rat).reach("Right", _knob_grip(), 1.0 if lt < 1.15 else 0.0)
			if _cue("pull_last", lt, 0.1):
				slot.pull_lever(0.1)
				_bet(20)
			if _cue("stop_last", lt, 0.15):
				slot.stop_on(-67, func(): _on_dejackpot())
			rat.outfit.head_pitch = -0.05
		"pockets":
			# Hands to the pockets, they pop out (empty), then a shrug.
			var rig := _rig(rat)
			for i in 2:
				var side: String = ["Left", "Right"][i]
				var s := -1.0 if side == "Left" else 1.0  # the rat's own frame: its right is +x, its front -z
				var pocket := rat.global_transform * Vector3(s * 0.17, 0.8, -0.1)
				var shrug := rat.global_transform * Vector3(s * 0.48, 1.05, -0.28)
				var k := clampf((lt - 0.35) / 0.25, 0.0, 1.0)
				rig.reach(side, pocket.lerp(shrug, k), clampf(lt / 0.15, 0.0, 1.0))
			if _cue("pockets_out", lt, 0.3):
				AudioManager.play("intro_flash", -8.0, 0.7)
				for p in _pockets:
					p.visible = true
					p.scale = Vector3.ONE * 0.1
					var tw := p.create_tween()
					tw.tween_property(p, "scale", Vector3.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			rat.outfit.head_pitch = -0.25 + 0.2 * clampf((lt - 0.35) / 0.3, 0.0, 1.0)
		"broke":
			if _cue("sad", lt, 0.15):
				AudioManager.play("intro_sad")
			rat.outfit.head_pitch = -0.35 - 0.1 * sin(lt * 2.0)
		"bouncers_in":
			var k := _ease_out(clampf(lt / 1.35, 0.0, 1.0))
			_place(bouncer_a, _cw(Vector3(lerpf(-3.3, -0.55, k), 0, -1.8)), -PI / 2.0)
			_place(bouncer_b, _cw(Vector3(lerpf(3.3, 1.0, k), 0, -1.8)), PI / 2.0)
			for i in 4:
				if _cue("step%d" % i, lt, 0.12 + i * 0.36):
					for b in [bouncer_a, bouncer_b]:
						var step := AudioManager.play_at("intro_step_heavy", b.global_position, b, 0.0, 20.0)
						if step:
							step.pitch_scale *= 0.62
			if _cue("bouncers_stop", lt, 1.35):
				for b in [bouncer_a, bouncer_b]:
					_clip(b, "Idle", 0.25)
		"pose_a":
			_pose(bouncer_a, "biceps", lt)
		"pose_b":
			_pose(bouncer_b, "crab", lt)
			_rig(bouncer_a).pose_weight = 0.0
		"lift":
			_tick_lift(lt)
		"hall":
			_tick_hall(lt)
		"throw":
			_tick_throw(lt)
		"slam":
			if _cue("slam", lt, 0.2):
				door.slam(0.13)
			if _cue("slam_hit", lt, 0.33):
				AudioManager.play_at("intro_slam", _rw(Vector3(3.0, 1.0, 1.0)), _room)
				AudioManager.play("intro_thud", -6.0, 0.8)
				_shake_for(0.45, 0.05)
				for b in [bouncer_a, bouncer_b]:
					b.visible = false
		"radio_on":
			_tick_radio_on(lt)
		"message", "message2":
			rat.outfit.head_pitch = 0.28
			_radio_glow(elapsed)
		"face":
			rat.outfit.head_pitch = 0.32 + 0.03 * sin(lt * 3.0)
			_radio_glow(elapsed)
		"phone":
			var k := _ease_out(clampf(lt / 0.5, 0.0, 1.0))
			var to_phone := PHONE_AT - LAND_AT
			var to_radio := RADIO_AT - LAND_AT
			_place(rat, _rw(LAND_AT), _room_yaw() + lerp_angle(atan2(-to_radio.x, -to_radio.z), atan2(-to_phone.x, -to_phone.z), k))
			rat.outfit.head_pitch = lerpf(0.28, -0.05, k)
			_radio_glow(elapsed)
			if _cue("ring", lt, 0.35):
				_bell.play()


## Lever pull: the bet leaves the SOLDE.
func _bet(amount: int) -> void:
	_money_target = maxf(_money_target - amount, 0.0)


## Where the rat's right hand holds the lever's ball.
func _knob_grip() -> Vector3:
	return slot.lever_knob() + Vector3(0, -0.03, 0.04)


func _on_dejackpot() -> void:
	_clip(rat, "Hit_Chest", 0.05)
	_shake_for(0.7, 0.035)
	AudioManager.play("intro_boom", -2.0)


## A bouncer's bodybuilder pose: in fast, then held in "slow motion" (the
## muscles pump slowly), a camera flash.
func _pose(b: Node3D, kind: String, lt: float) -> void:
	var rig := _rig(b)
	rig.pose = kind
	rig.pose_weight = _ease_out(clampf(lt / 0.18, 0.0, 1.0))
	b.outfit.flex = clampf((lt - 0.1) / 0.5, 0.0, 1.0) * (0.85 + 0.15 * sin(lt * 9.0))
	b.outfit.head_pitch = -0.55
	if _cue("flash_" + kind, lt, 0.1):
		AudioManager.play("intro_flash")
		_flash.color.a = 0.85
		var tw := _flash.create_tween()
		tw.tween_property(_flash, "color:a", 0.0, 0.3)


## The carry formation: the rat lifted between the two, each holding one of
## his wrists. `origin` = the floor point under the rat, `yaw` = where all
## three face; `lift` = how high his feet are.
func _carry(origin: Vector3, yaw: float, lift: float, grip: float) -> void:
	var facing := Basis(Vector3.UP, yaw)
	var right := facing * Vector3.RIGHT  # everyone's right (facing -z at yaw 0: +x)
	_place(rat, origin + Vector3(0, lift, 0), yaw)
	_place(bouncer_a, origin - right * 0.86, yaw)  # on the rat's left
	_place(bouncer_b, origin + right * 0.86, yaw)  # on his right
	# The rat's arms up and out, his wrists in the bouncers' inner hands.
	var hand_y := 1.45 + lift
	var left_grip := origin - right * 0.56 + Vector3(0, hand_y, 0) + facing * Vector3(0, 0, -0.05)
	var right_grip := origin + right * 0.56 + Vector3(0, hand_y, 0) + facing * Vector3(0, 0, -0.05)
	_rig(rat).reach("Left", left_grip, grip)
	_rig(rat).reach("Right", right_grip, grip)
	_rig(bouncer_a).reach("Right", left_grip, grip)  # A's inner hand is its right one
	_rig(bouncer_b).reach("Left", right_grip, grip)


func _tick_lift(lt: float) -> void:
	# Facing the camera (+z: yaw PI) the rat's left is +x... his right is -x.
	var origin := _cw(RAT_AT)
	var grip := clampf((lt - 0.1) / 0.2, 0.0, 1.0)
	var lift := 0.45 * _ease_out(clampf((lt - 0.3) / 0.35, 0.0, 1.0))
	var walk := clampf((lt - 0.85) / 0.55, 0.0, 1.0)
	origin += Vector3(0, 0, 0.9 * walk * walk)
	_carry(origin, PI, lift + 0.03 * sin(lt * 14.0) * signf(lift), grip)
	rat.outfit.head_pitch = 0.15 * sin(lt * 9.0)
	if _cue("grab", lt, 0.15):
		AudioManager.play("intro_grab")
		AudioManager.play("intro_grab", -3.0, 0.85)
	if _cue("walk_out", lt, 0.85):
		for b in [bouncer_a, bouncer_b]:
			_clip(b, "Walk_Formal", 0.25, 1.1)


## Down the hall to his door (room frame: the hall's center line is x =
## HALL_X, the door at z = DOOR_CENTER_Z), the camera backing up ahead.
func _tick_hall(lt: float) -> void:
	var dir := _hall_dir()
	var k := clampf(lt / 1.6, 0.0, 1.0)
	var along := lerpf(4.0, 1.25, k)
	var origin_local := Vector3(HALL_X, 0, DecorKit.DOOR_CENTER_Z + dir * along)
	var yaw_local := 0.0 if dir > 0.0 else PI  # walking toward -dir z
	_carry(_rw(origin_local), _room_yaw() + yaw_local, 0.42 + 0.04 * sin(lt * 11.0), 1.0)
	rat.outfit.head_pitch = 0.1 * sin(lt * 7.0)
	var cam_local := origin_local + Vector3(0, 1.55, -dir * 2.9) + Vector3(0.3, 0, 0)
	_camera_at(_rw(cam_local), _rw(origin_local + Vector3(0, 1.45, 0)), 58.0)
	for i in 4:
		if _cue("hstep%d" % i, lt, 0.1 + i * 0.4):
			var step := AudioManager.play_at("intro_step_heavy", bouncer_a.global_position, bouncer_a, -4.0, 20.0)
			if step:
				step.pitch_scale *= 0.62


## The throw: from the doorway (hall side) into the room, a flip in the
## air, flat on the floor at LAND_AT.
func _tick_throw(lt: float) -> void:
	var dir := _hall_dir()
	var door_local := Vector3(3.0, 0, DecorKit.DOOR_CENTER_Z)
	# The bouncers in the hall, the pusher right at the doorway.
	_place(bouncer_a, _rw(Vector3(3.75, 0, DecorKit.DOOR_CENTER_Z)), _room_yaw() + PI / 2.0)
	_place(bouncer_b, _rw(Vector3(4.6, 0, DecorKit.DOOR_CENTER_Z + dir * 0.9)), _room_yaw() + PI / 2.0)
	var fly := 0.62
	var k := clampf((lt - 0.12) / fly, 0.0, 1.0)
	var from := door_local + Vector3(0.95, 1.25, 0)
	var to := LAND_AT
	if k < 1.0:
		var p := from.lerp(to, k) + Vector3(0, sin(k * PI) * 0.75, 0)
		_place(rat, _rw(p), _room_yaw() + PI / 2.0)
		rat.rotation.x = -k * TAU * 0.85
		_set_layers(rat, HALL_BIT if p.x > 3.05 else House.zone_bit(room_number))
	elif _cue("land", lt, 0.12 + fly):
		rat.rotation.x = 0.0
		_place(rat, _rw(to), _room_yaw() - PI / 2.0)
		_set_layers(rat, House.zone_bit(room_number))
		_clip(rat, "Death01", 0.0, 1.0, 1.75)
		AudioManager.play_at("intro_thud", _rw(to), _room)
		_shake_for(0.4, 0.04)
	if _cue("whoosh", lt, 0.1):
		AudioManager.play("intro_grab", -4.0, 0.7)


func _tick_radio_on(lt: float) -> void:
	if _cue("radio", lt, 0.15):
		_static.play()
	var k := clampf((lt - 0.15) / 0.6, 0.0, 1.0)
	var flicker := 1.0 if k >= 1.0 else (1.0 if fmod(lt * 17.0, 1.0) > 0.45 else 0.1)
	_radio["dial"].emission_energy_multiplier = 2.2 * k * flicker
	_radio["grille"].emission_energy_multiplier = 1.0 * k * flicker
	if _cue("bubble", lt, 1.0):
		bubble.visible = true
		bubble.scale = Vector3.ONE * 0.2
		var tw := bubble.create_tween()
		tw.tween_property(bubble, "scale", Vector3.ONE, 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	# Up off the floor, turning toward the radio.
	if _cue("crouch", lt, 0.35):
		_clip(rat, "Crouch_Idle", 0.5)
	if _cue("stand", lt, 0.85):
		_clip(rat, "Idle", 0.4)
	var to_radio := RADIO_AT - LAND_AT
	var turn := _ease_out(clampf((lt - 0.4) / 0.6, 0.0, 1.0))
	_place(rat, _rw(LAND_AT), _room_yaw() + lerp_angle(-PI / 2.0, atan2(-to_radio.x, -to_radio.z), turn))
	rat.outfit.head_pitch = 0.25 * turn


## The radio's dial and cloth breathe with the voice.
func _radio_glow(t: float) -> void:
	var talk := 0.7 + 0.3 * absf(sin(t * 11.0)) * absf(sin(t * 3.7))
	_radio["dial"].emission_energy_multiplier = 2.2 * talk
	_radio["grille"].emission_energy_multiplier = 1.2 * talk


## The text the radio has typed by time `t` (pure: tests and screenshots).
static func radio_text_at(t: float) -> Array:
	var lines: Array = []
	var clock := TYPE_START
	for line in RADIO_LINES:
		if t < clock:
			break
		var n := mini(int((t - clock) * TYPE_CPS), line.length())
		lines.append(line.substr(0, n))
		clock += line.length() / TYPE_CPS + LINE_PAUSE
	return lines


func _update_radio_text(t: float) -> void:
	var lines := radio_text_at(t)
	var count := 0
	for line in lines:
		count += line.length()
	if count == _typed:
		return
	if count > _typed and _typed >= 0 and count % 2 == 0:
		AudioManager.play("intro_type")
	_typed = count
	var shown := lines.duplicate()
	if shown.is_empty():
		shown = ["..."]
	elif not done and shown[-1].length() < RADIO_LINES[shown.size() - 1].length():
		shown[-1] += "_"
	bubble.set_lines(shown)


## The last coin: out of the right pocket, two bounces, rolls on its edge
## to the drain, wobbles, drops in. Casino frame, function of time.
const COIN_T0 := 9.15
func _update_coin(t: float) -> void:
	var lt := t - COIN_T0
	if lt < 0.0 or lt > 1.75:
		_coin.visible = false
		return
	_coin.visible = true
	var start := Vector3(RAT_AT.x - 0.17, 0.8, RAT_AT.z + 0.1)
	var b1 := Vector3(0.36, 0.013, -1.76)
	var b2 := Vector3(0.47, 0.013, -1.66)
	var roll_from := Vector3(0.53, 0.026, -1.6)
	var grate := DecorCasino.GRATE + Vector3(0, 0.026, 0)
	var p := Vector3.ZERO
	var tilt := 0.0
	var spin := 0.0
	if lt < 0.38:  # falls
		var k := lt / 0.38
		p = start.lerp(b1, k)
		p.y = lerpf(start.y, b1.y, k * k)
		spin = lt * 30.0
	elif lt < 0.66:  # first bounce
		var k := (lt - 0.38) / 0.28
		p = b1.lerp(b2, k) + Vector3(0, sin(k * PI) * 0.12, 0)
		spin = lt * 24.0
	elif lt < 0.82:  # second, smaller
		var k := (lt - 0.66) / 0.16
		p = b2.lerp(roll_from, k) + Vector3(0, sin(k * PI) * 0.035, 0)
		spin = lt * 20.0
	elif lt < 1.5:  # rolls on its edge, curving to the drain
		var k := (lt - 0.82) / 0.68
		var ctrl := Vector3(1.0, 0.026, -1.62)
		p = roll_from.lerp(ctrl, k).lerp(ctrl.lerp(grate, k), k)
		tilt = PI / 2.0
		spin = k * 18.0
	else:  # wobbles over the bars, drops in
		var k := (lt - 1.5) / 0.25
		p = grate + Vector3(0, -k * k * 0.12, 0)
		tilt = PI / 2.0 - k * 0.8
		spin = 18.0 + k * 3.0
	_coin.position = CASINO_ORIGIN + p
	_coin.rotation = Vector3(tilt, spin, 0)
	for cue in [["c1", 0.38], ["c2", 0.66], ["c3", 0.82]]:
		if _cue(cue[0], lt, cue[1]):
			AudioManager.play_at("intro_coin", _coin.global_position, _casino, -2.0)
	if _cue("plink", lt, 1.55):
		AudioManager.play_at("intro_coin", _coin.global_position, _casino, 2.0)
	if _cue("plink_echo", lt, 1.72):
		var echo := AudioManager.play_at("intro_coin", _coin.global_position, _casino, -10.0)
		if echo:
			echo.pitch_scale *= 0.7


# =======================================================================
# Camera
# =======================================================================

## A shot's camera: from (pos, look) to (pos2, look2) over the shot,
## smoothstepped; no second pair = a fixed shot.
func _cam(pos: Vector3, look: Vector3, fov: float, pos2 := Vector3.INF, look2 := Vector3.INF) -> void:
	_cam_a = [pos, look]
	_cam_b = [pos if pos2 == Vector3.INF else pos2, look if look2 == Vector3.INF else look2]
	if fov > 0.0:
		_camera.fov = fov
	_cam_seconds = maxf(_shot_end(_shot) - SHOTS[_shot][0], 0.01)
	_camera_at(pos, look, 0.0)


func _update_camera(lt: float) -> void:
	if shot_name == "hall":
		pass  # _tick_hall() places it (it follows the walk)
	else:
		var k := smoothstep(0.0, 1.0, clampf(lt / _cam_seconds, 0.0, 1.0))
		_camera_at(_cam_a[0].lerp(_cam_b[0], k), _cam_a[1].lerp(_cam_b[1], k), 0.0)
	if _shake > 0.0:
		_shake -= get_process_delta_time() * dev_speed
		var amp := _shake_amp * clampf(_shake / 0.3, 0.0, 1.0)
		_camera.position += Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * amp


func _camera_at(pos: Vector3, look: Vector3, fov: float) -> void:
	_camera.position = pos
	if not pos.is_equal_approx(look):
		_camera.look_at(look, Vector3.UP)
	if fov > 0.0:
		_camera.fov = fov


func _shake_for(seconds: float, amplitude: float) -> void:
	_shake = seconds
	_shake_amp = amplitude


# =======================================================================
# Helpers
# =======================================================================

## Casino frame -> world.
func _cw(p: Vector3) -> Vector3:
	return CASINO_ORIGIN + p


## Room frame (the local player's room, house.gd's plan) -> world.
func _rw(p: Vector3) -> Vector3:
	return _room_xf * p


func _room_yaw() -> float:
	return _room_xf.basis.get_euler().y


## Which way along the hall (room frame z) the bouncers come from: the side
## with room to walk.
func _hall_dir() -> float:
	var probe := _room_xf * Vector3(HALL_X, 0, DecorKit.DOOR_CENTER_Z + 4.5)
	return 1.0 if absf(probe.z) < House.HALL_SIZE.z / 2.0 - 0.6 else -1.0


func _place(actor: Node3D, pos: Vector3, yaw: float) -> void:
	actor.position = pos
	actor.rotation.y = yaw


func _rig(actor: Node3D) -> IntroRig:
	return actor.get_meta("rig")


func _clip(actor: Node3D, clip: String, blend := 0.2, speed := 1.0, from := 0.0) -> void:
	var anim: AnimationPlayer = actor.anim
	var full := "cine/" + clip
	actor.current_clip = full
	anim.speed_scale = speed
	anim.play(full, blend)
	if from > 0.0:
		anim.seek(from, true)


static func _ease_out(k: float) -> float:
	return 1.0 - (1.0 - k) * (1.0 - k)


func _set_layers(node: Node, mask: int, lights_too := false) -> void:
	if node is VisualInstance3D:
		node.layers = mask
	if lights_too and node is Light3D:
		node.light_cull_mask = mask
	for child in node.get_children():
		_set_layers(child, mask, lights_too)


## Sound follows sight (house.gd's rule): a set that isn't drawn isn't heard.
func _set_audible(root: Node, on: bool) -> void:
	for p in root.find_children("Ambient_*", "AudioStreamPlayer3D", true, false):
		p.set_audible(on)


# =======================================================================
# Building
# =======================================================================

func _build_casino() -> void:
	_casino = Node3D.new()
	_casino.name = "Casino"
	_casino.position = CASINO_ORIGIN
	_world.add_child(_casino)
	var parts := DecorCasino.build(_casino)
	_wheel = parts["wheel"]
	slot = Node3D.new()
	slot.name = "HeroSlotMachine"
	slot.set_script(SlotView)  # script + properties before add_child (CLAUDE.md §5)
	slot.lots = [-67, -5, -3, -2, -1, 0, 1, 2, 3, 5, 67]
	slot.position = DecorCasino.HERO_MACHINE
	_casino.add_child(slot)
	slot.set_paytable("+5 ... 1,5 %\n+67 ... BIENTÔT\n(promis)")
	var coin_mat := DecorKit.emissive(Color(1.0, 0.74, 0.22), 1.1)  # the coin fountains' material
	_coin = DecorKit.merged(_world, [[DecorKit.cylinder(0.026, 0.026, 0.006, 14), DecorKit.xf(Vector3.ZERO)]], coin_mat, "LastCoin")
	_coin.visible = false


func _build_house() -> void:
	_house = Node3D.new()
	_house.name = "House"
	_world.add_child(_house)
	_hall = Node3D.new()
	_hall.name = "Hall"
	_house.add_child(_hall)
	var west := []
	var east := []
	for n in range(1, House.ROOM_COUNT + 1):
		(west if n % 2 == 1 else east).append(House.door_world_z(n))
	DecorHall.hall_shell(_hall, House.HALL_SIZE, west, east)
	DecorHall.furnish_hall(_hall, House.HALL_SIZE, west, east)
	_set_layers(_hall, HALL_BIT, true)

	var room_bit := House.zone_bit(room_number)
	for n in range(1, House.ROOM_COUNT + 1):
		if n != room_number:
			# The other rooms: only their (shut) door, seen from the hall.
			var holder := Node3D.new()
			holder.name = "Door%d" % n
			holder.transform = House.room_transform(n)
			_house.add_child(holder)
			var other: Node3D = DecorProps.door(holder, Vector3(DecorLayout.EAST, 0, DecorKit.DOOR_CENTER_Z), -PI / 2.0, n)
			other.get_node("SconceLight").free()
			_set_layers(holder, HALL_BIT, true)
	_room = Node3D.new()
	_room.name = "Room%d" % room_number
	_room.transform = _room_xf
	_house.add_child(_room)
	DecorKit.build_room_shell(_room)
	door = DecorLayout.furnish_standard_room(_room, room_number)
	door.set_open(true, false)  # they carry him in
	_radio = DecorProps.radio(_room, RADIO_AT, atan2(LAND_AT.x - RADIO_AT.x, LAND_AT.z - RADIO_AT.z))
	_radio["dial"].emission_energy_multiplier = 0.0
	bubble = Node3D.new()
	bubble.name = "RadioBubble"
	bubble.set_script(load("res://scripts/score_bubble.gd"))
	bubble.width_m = BUBBLE_WIDTH_M
	bubble.position = RADIO_AT + Vector3(0, 2.02, 0)
	bubble.visible = false
	_room.add_child(bubble)
	_static = AudioStreamPlayer3D.new()
	_static.name = "RadioStatic"
	AudioManager.configure(_static, "intro_static")
	_static.unit_size = 3.0
	_radio["prop"].add_child(_static)
	_static.position = Vector3(0, 0.6, 0.2)
	_bell = AudioStreamPlayer3D.new()
	_bell.name = "PhoneRing"
	AudioManager.configure(_bell, "phone_bell", -4.0)
	_bell.unit_size = 3.0
	_room.add_child(_bell)
	_bell.position = PHONE_AT
	_set_layers(_room, room_bit, true)
	_set_layers(door, HALL_BIT | room_bit, false)


func _build_actors() -> void:
	rat = _make_rat("", 1.0)
	bouncer_a = _make_rat("bouncer", 1.22)
	bouncer_b = _make_rat("bouncer", 1.22)
	for b in [bouncer_a, bouncer_b]:
		b.visible = false
		b.outfit.head_pitch = -0.6  # chin down: the rig's rest pose looks up
		_place(b, _cw(Vector3(0, 0, 3.0)), 0.0)
	_place(rat, _cw(RAT_AT), 0.0)
	# The pockets turned out (cream lining), hanging at his hips; hidden
	# until the gag.
	for side in [-1.0, 1.0]:
		var pocket := Node3D.new()
		pocket.name = "Pocket"
		pocket.position = Vector3(side * 0.2, 0.82, -0.1)
		DecorKit.merged(pocket, [[DecorKit.box(Vector3(0.12, 0.15, 0.012)), DecorKit.xf(Vector3(side * 0.03, -0.07, -0.03), Vector3(0.3, 0, side * 0.35))]],
			DecorKit.plain(Color(0.82, 0.78, 0.68), 0.9), "Lining")
		pocket.visible = false
		rat.add_child(pocket)
		_pockets.append(pocket)


func _make_rat(variant: String, size: float) -> Node3D:
	var actor: Node3D = RatAvatar.new()  # properties before add_child (CLAUDE.md §5)
	actor.name = "Bouncer" if variant == "bouncer" else "Rat"
	actor.outfit_variant = variant
	actor.extra_libraries = {"cine": cine_library()}
	actor.scale = Vector3.ONE * size
	if variant == "":
		actor.dress_as(multiplayer.get_unique_id())  # MY rat: my color, my hat
	_world.add_child(actor)
	var rig := IntroRig.new()
	rig.name = "IntroRig"
	actor.skeleton.add_child(rig)
	actor.set_meta("rig", rig)
	return actor


## The Quaternius clips the intro plays (CINE_CLIPS: clip -> loops), shared.
static func cine_library() -> AnimationLibrary:
	if _cine_library:
		return _cine_library
	_cine_library = AnimationLibrary.new()
	var source: Node = load(RatAvatar.ANIM_SCENE).instantiate()
	var player: AnimationPlayer = source.find_child("AnimationPlayer", true, false)
	for clip in CINE_CLIPS:
		if not player.has_animation(clip):
			push_warning("[Intro] clip absent : %s" % clip)
			continue
		var a: Animation = player.get_animation(clip).duplicate(true)
		a.loop_mode = Animation.LOOP_LINEAR if CINE_CLIPS[clip] else Animation.LOOP_NONE
		RatAvatar._strip_root_motion(a)
		_cine_library.add_animation(clip, a)
	source.free()
	return _cine_library


# =======================================================================
# UI: letterbox, cards, the SOLDE, the flash, skip, wait
# =======================================================================

func _build_ui() -> void:
	var bars := CanvasLayer.new()
	bars.name = "Letterbox"
	bars.layer = 1
	add_child(bars)
	for top in [true, false]:
		var bar := ColorRect.new()
		bar.color = Color.BLACK
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.anchor_left = 0.0
		bar.anchor_right = 1.0
		bar.anchor_top = 0.0 if top else 0.885
		bar.anchor_bottom = 0.115 if top else 1.0
		bars.add_child(bar)

	var hud := CanvasLayer.new()
	hud.name = "IntroHud"
	hud.layer = 2
	add_child(hud)
	_money_label = UiStyle.hud_label(46)
	_money_label.name = "Money"
	_money_label.anchor_top = 0.13
	_money_label.anchor_bottom = 0.13
	_money_label.offset_left = 48
	_money_label.offset_top = 6
	hud.add_child(_money_label)
	_flash = ColorRect.new()
	_flash.color = Color(1, 1, 1, 0)
	_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(_flash)

	var cards := CanvasLayer.new()
	cards.name = "Cards"
	cards.layer = 3
	add_child(cards)
	_card = ColorRect.new()
	_card.theme = UiStyle.theme()
	_card.color = Color.BLACK
	_card.set_anchors_preset(Control.PRESET_FULL_RECT)
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cards.add_child(_card)
	_card_label = UiStyle.title(CARD_TEXT, UiStyle.ACCENT, 76)
	_card_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_card_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_card_label.add_theme_color_override("font_outline_color", Color(1.0, 0.24, 0.38, 0.35))
	_card_label.add_theme_constant_override("outline_size", 14)
	_card.add_child(_card_label)
	_title_label = UiStyle.title("RATSCAL", UiStyle.ACCENT, 210)
	_title_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_title_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_title_label.add_theme_color_override("font_outline_color", Color(1.0, 0.24, 0.38, 0.35))
	_title_label.add_theme_constant_override("outline_size", 24)
	_title_label.visible = false
	_card.add_child(_title_label)

	var skip := CanvasLayer.new()
	skip.name = "Skip"
	skip.layer = 4
	add_child(skip)
	var corner := HBoxContainer.new()
	corner.anchor_left = 1.0
	corner.anchor_right = 1.0
	corner.anchor_top = 1.0
	corner.anchor_bottom = 1.0
	corner.offset_left = -470
	corner.offset_right = -28
	corner.offset_top = -66
	corner.offset_bottom = -18
	corner.alignment = BoxContainer.ALIGNMENT_END
	corner.add_theme_constant_override("separation", 12)
	corner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	corner.theme = UiStyle.theme()
	skip.add_child(corner)
	_skip_label = UiStyle.body("Maintenir %s pour passer" % skip_key_name(), UiStyle.TEXT_DIM, 28)
	_skip_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	corner.add_child(_skip_label)
	_skip_ring = SkipRing.new()
	_skip_ring.custom_minimum_size = Vector2(40, 40)
	corner.add_child(_skip_ring)
	_wait_label = UiStyle.title("", UiStyle.TEXT, 38)
	_wait_label.name = "Waiting"
	_wait_label.theme = UiStyle.theme()
	_wait_label.anchor_left = 0.0
	_wait_label.anchor_right = 1.0
	_wait_label.anchor_top = 0.885
	_wait_label.anchor_bottom = 1.0
	_wait_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_wait_label.visible = false
	skip.add_child(_wait_label)

	# The base gameplay's windows that make sense here: the phone's call
	# strip (F / G: a call goes on during the intro), the Escape menu, and
	# the easter egg's upside-down world.
	for path in ["res://scripts/call_ui.gd", "res://scripts/options_overlay.gd"]:
		var layer := CanvasLayer.new()
		layer.set_script(load(path))
		add_child(layer)
		if path.ends_with("options_overlay.gd"):
			_options_ui = layer
	if EasterEgg.is_flipped(NetworkManager.local_player_name):
		var flip := CanvasLayer.new()
		flip.set_script(load("res://scripts/flip_screen.gd"))
		add_child(flip)


func _update_hud(t: float) -> void:
	var show_money := t >= 2.0 and t < 12.2
	_money_label.visible = show_money
	if not show_money:
		return
	_money = move_toward(_money, _money_target, get_process_delta_time() * dev_speed * 900.0)
	var broke := _money <= 0.5
	_money_label.text = "SOLDE : %s $" % _thousands(roundi(_money))
	var blink := broke and fmod(t * 3.0, 1.0) < 0.5
	_money_label.add_theme_color_override("font_color", UiStyle.DANGER if broke else UiStyle.GOLD)
	_money_label.modulate.a = 0.35 if blink else 1.0


## The skip key as players read it ("ESPACE", not Godot's "Space").
static func skip_key_name() -> String:
	var key := Controls.key_name("skip_cinematic")
	return {"Space": "ESPACE", "Enter": "ENTRÉE", "Escape": "ÉCHAP"}.get(key, key.to_upper())


static func _thousands(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = " " + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if n < 0 else "") + s + out


## Dev tools (perf_scenes.gd): the whole cinematic, fast.
func dev_play_show() -> void:
	dev_speed = 6.0


func dev_show_running() -> bool:
	return not done


## The ring that fills while the skip key is held.
class SkipRing extends Control:
	var progress := 0.0

	func _draw() -> void:
		var c := size / 2.0
		var r := minf(size.x, size.y) / 2.0 - 3.0
		draw_arc(c, r, 0.0, TAU, 40, Color(1, 1, 1, 0.25), 3.0, true)
		if progress > 0.0:
			draw_arc(c, r, -PI / 2.0, -PI / 2.0 + TAU * progress, 40, UiStyle.ACCENT, 5.0, true)
