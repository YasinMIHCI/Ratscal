extends Node3D
## "Pair ou impair" (Game_C) — the first real mini-game in the shared house
## (scripts/house/house.gd). Owner's rules and choices (2026-10-13):
##
##   - "Going out" = opening your own room's door (E, doors allowed). Once
##     open it stays open and you count as out, whatever you do next (back
##     in your room, in the hall, in someone else's room): positions are
##     never looked at.
##   - At 0:00 the open doors are counted. An EVEN number: everyone who
##     opened gets +POINTS. ODD: everyone who opened gets -POINTS. A shut
##     door: 0. Nobody opened: 0 for all (0 is even, but nobody's concerned).
##   - One GAME_SECONDS round, a beep per second over the last
##     FINAL_COUNTDOWN seconds. No live counter: players only know what they
##     see (rats in the hall, open doors) and what they say on the phone.
##   - The end: the doors lock, then they're counted one by one on the HUD
##     and in the bubble (suspense), then PAIR / IMPAIR and everyone's ±2.
##   - One rule bubble per room (score_bubble.gd in free-text mode), which
##     shows the count and the result at the end.
##   - A player who opened and then left still counts in the parity and
##     keeps their points.
##
## Server authority (CLAUDE.md §5), the whole flow:
##   client  E on MY door -> house_doors.gd (_rpc_request_open, any_peer +
##           call_local) -> the server checks allowed / my room / shut,
##           records it in open_rooms and broadcasts it (the leaf swings).
##           This mini-game sends NO "I opened" of its own.
##   server  at 0:00: house.doors.set_allowed(false) FIRST (any request
##           arriving later is refused — the server decides on arrival
##           time), THEN the score from ITS open_rooms and the rooms of the
##           players it saw at the start (compute_points(), static and
##           pure), phase "counting" broadcast with the opened doors in
##           room order + everyone's points; count_seconds() later,
##           GameManager.finish_round() ONCE with every player.
##   client  plays the count locally from the broadcast's elapsed time
##           (durations, never timestamps; a late loader asks
##           _rpc_request_state).

signal state_changed
## Emitted once, right before the one GameManager.finish_round() call (tests).
signal round_finished(totals: Dictionary)

const GAME_SECONDS := 60.0
const FINAL_COUNTDOWN := 10  # last seconds: red clock + a beep per second
const POINTS := 2
const COUNT_INTRO_SECONDS := 1.5  # "doors locked" before the first door
const COUNT_STEP_SECONDS := 1.0  # per open door
const VERDICT_SECONDS := 4.5  # PAIR / IMPAIR on screen before the scoreboard

const PHASE_PLAY := "play"
const PHASE_COUNTING := "counting"

## Each room's bubble, room-local: in the middle (the mini-game's space),
## between the spawn and the phone, under the ceiling.
const BUBBLE_POSITION := Vector3(0, 1.95, -0.3)
const BUBBLE_WIDTH_M := 1.75
const RULE_LINES := [
	"PAIR OU IMPAIR ?",
	"Ouvrir sa porte = sortir",
	"(pas de retour en arrière)",
	"À 0:00, portes ouvertes :",
	" nombre PAIR    sortis +%d" % POINTS,
	" nombre IMPAIR  sortis -%d" % POINTS,
	"Porte fermée : 0",
]

const DecorKit := preload("res://scripts/decor/decor_kit.gd")
const UiStyle := preload("res://scripts/ui_style.gd")
const RoundJuice := preload("res://scripts/round_juice.gd")
const House := preload("res://scripts/house/house.gd")

const SOUNDS := {
	"tick": preload("res://assets/sounds/tick_004.ogg"),
	"lock": preload("res://assets/sounds/metalLatch.ogg"),
	"door": preload("res://assets/sounds/metalClick.ogg"),
	"even": preload("res://assets/sounds/threeTone2.ogg"),
	"odd": preload("res://assets/sounds/zapThreeToneDown.ogg"),
	"none": preload("res://assets/sounds/bong_001.ogg"),
}

## Read-only server-synced mirror. Durations, not timestamps.
var state := {
	"phase": PHASE_PLAY,
	"seconds_left": GAME_SECONDS,
	"count_elapsed": 0.0,
	"opened": [],  # [{"peer", "room", "name"}] by room number, from 0:00 on
	"points": {},  # peer_id(int) -> points, from 0:00 on
}

var house: Node3D  # house.gd

# ---------------------------------------------------------------------
# Server-only authoritative data.
# ---------------------------------------------------------------------
var _rooms: Dictionary = {}  # peer_id -> room, the players present at the start
var _names: Dictionary = {}  # peer_id -> name (kept for players who leave)
var _time_left := GAME_SECONDS
var _count_elapsed := 0.0
var _phase := PHASE_PLAY
var _opened: Array = []
var _points: Dictionary = {}
var _finished := false

# ---------------------------------------------------------------------
# Presentation (every peer)
# ---------------------------------------------------------------------
var _player: CharacterBody3D
var bubbles: Dictionary = {}  # room number -> score_bubble.gd
var _clock_label: Label
var _status_label: Label
var _door_label: Label
var _count_label: Label
var _count_sub_label: Label
var _audio: Array[AudioStreamPlayer] = []
var _state_received_ms := 0
var _last_beep := -1  # last countdown second beeped
var _shown_doors := -1  # doors counted on screen so far (-1 = not counting)
var _verdict_shown := false
var _bubble_key := ""


func _ready() -> void:
	house = House.new()  # script set before add_child (CLAUDE.md §5)
	house.name = "House"
	house.doors_allowed = true
	add_child(house)
	DecorKit.add_environment(self)
	DecorKit.add_screen_fx(self)
	_build_player()
	house.place_player(_player)
	_build_bubbles()
	_build_hud()
	RoundJuice.attach(self, {"seconds_left": live_seconds_left, "clock": _clock_label,
		"reveal": _is_counting, "time_up": "PORTES VERROUILLÉES",
		"my_points": func(): return int(state["points"].get(multiplayer.get_unique_id(), 0)) if verdict_reached() else null,
		"reason": func(): return verdict_text(state["opened"].size())})

	_state_received_ms = Time.get_ticks_msec()
	if multiplayer.is_server():
		for peer_id in NetworkManager.players:
			_rooms[peer_id] = int(NetworkManager.players[peer_id].get("room", -1))
			_names[peer_id] = str(NetworkManager.players[peer_id].get("name", "Joueur %d" % peer_id))
		_broadcast_state()
	else:
		# The host's first broadcast left while this scene was still loading
		# here (an RPC to a node that doesn't exist yet is dropped).
		_rpc_request_state.rpc_id(1)
	_refresh()


func _process(delta: float) -> void:
	_refresh()
	if not multiplayer.is_server() or _finished:
		return
	if _phase == PHASE_PLAY:
		_time_left -= delta
		if _time_left <= 0.0:
			_srv_start_count()
	else:
		_count_elapsed += delta
		if _count_elapsed >= count_seconds(_opened.size()):
			_srv_finish()


# =======================================================================
# The rule — static and pure (tested offline: pair_impair_score_test.gd)
# =======================================================================

## `open_rooms`: the rooms whose door is open (house_doors.gd's server
## state). `rooms`: peer_id -> room number, every player to score.
## Returns peer_id -> points for EVERY peer of `rooms`: +POINTS to those
## whose door is open if the number of open doors is even, -POINTS if it's
## odd, 0 to the others (and to everyone when nobody opened).
static func compute_points(open_rooms: Array, rooms: Dictionary) -> Dictionary:
	var opened := opened_peers(open_rooms, rooms)
	var gain := POINTS if opened.size() % 2 == 0 else -POINTS
	var points := {}
	for peer_id in rooms:
		points[peer_id] = gain if opened.has(peer_id) else 0
	return points


## The peers of `rooms` whose door is open, by room number.
static func opened_peers(open_rooms: Array, rooms: Dictionary) -> Array:
	var opened: Array = rooms.keys().filter(func(peer_id): return open_rooms.has(int(rooms[peer_id])))
	opened.sort_custom(func(a, b): return int(rooms[a]) < int(rooms[b]))
	return opened


## How long the end lasts with `doors` open: lock, one door at a time, verdict.
static func count_seconds(doors: int) -> float:
	return COUNT_INTRO_SECONDS + doors * COUNT_STEP_SECONDS + VERDICT_SECONDS


# =======================================================================
# Server
# =======================================================================

func _srv_start_count() -> void:
	_time_left = 0.0
	# Lock FIRST: a request arriving from now on is refused by house_doors.
	house.doors.set_allowed(false)
	var open_now: Array = house.doors.open_rooms.duplicate()
	_points = compute_points(open_now, _rooms)
	_opened = []
	for peer_id in opened_peers(open_now, _rooms):
		_opened.append({"peer": peer_id, "room": int(_rooms[peer_id]), "name": _names[peer_id]})
	_phase = PHASE_COUNTING
	_count_elapsed = 0.0
	_broadcast_state()


func _srv_finish() -> void:
	_finished = true
	var totals := _points.duplicate()  # includes whoever opened and then left
	for peer_id in NetworkManager.players.keys():
		if not totals.has(peer_id):
			totals[peer_id] = 0
	round_finished.emit(totals)
	GameManager.finish_round(totals)


func _state_snapshot() -> Dictionary:
	return {
		"phase": _phase,
		"seconds_left": maxf(_time_left, 0.0),
		"count_elapsed": _count_elapsed,
		"opened": _opened.duplicate(true),
		"points": _points.duplicate(),
	}


func _broadcast_state() -> void:
	_sync_state.rpc(_state_snapshot())


@rpc("any_peer", "call_local", "reliable")
func _rpc_request_state() -> void:
	if multiplayer.is_server():
		_sync_state.rpc_id(multiplayer.get_remote_sender_id(), _state_snapshot())


@rpc("authority", "call_local", "reliable")
func _sync_state(new_state: Dictionary) -> void:
	var was_counting: bool = state["phase"] == PHASE_COUNTING
	state = new_state.duplicate(true)  # call_local: the host's own snapshot
	_state_received_ms = Time.get_ticks_msec()
	if state["phase"] == PHASE_COUNTING and not was_counting:
		_play("lock")
	state_changed.emit()
	_refresh()


# =======================================================================
# Every peer: what time it is
# =======================================================================

func live_seconds_left() -> float:
	return maxf(float(state["seconds_left"]) - _since_state(), 0.0)


func live_count_elapsed() -> float:
	return float(state["count_elapsed"]) + _since_state()


func _since_state() -> float:
	return (Time.get_ticks_msec() - _state_received_ms) / 1000.0 * Engine.time_scale


## Doors counted on screen so far, from the elapsed counting time.
func shown_doors() -> int:
	var n: int = state["opened"].size()
	var t := live_count_elapsed() - COUNT_INTRO_SECONDS
	if t < 0.0:
		return 0
	return mini(floori(t / COUNT_STEP_SECONDS) + 1, n)


func verdict_reached() -> bool:
	var n: int = state["opened"].size()
	return live_count_elapsed() >= COUNT_INTRO_SECONDS + n * COUNT_STEP_SECONDS


func _is_counting() -> bool:
	return state["phase"] == PHASE_COUNTING


# =======================================================================
# Scene construction
# =======================================================================

func _build_player() -> void:
	_player = CharacterBody3D.new()
	_player.name = "Player"
	# Script, properties and children BEFORE add_child() (CLAUDE.md §5).
	_player.set_script(load("res://scripts/player_look.gd"))
	_player.show_match_overlay = false

	var collision := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.3
	capsule.height = 1.8
	collision.shape = capsule
	collision.position = Vector3(0, 0.9, 0)
	_player.add_child(collision)

	var head := Node3D.new()
	head.name = "Head"
	head.position = Vector3(0, 1.6, 0)
	_player.add_child(head)

	var camera := Camera3D.new()
	camera.name = "Camera3D"
	camera.current = true
	camera.fov = 75.0
	head.add_child(camera)

	add_child(_player)


## One rule bubble per room, in that room's zone (drawn with it).
func _build_bubbles() -> void:
	for n in house.room_nodes:
		var bubble := Node3D.new()
		bubble.name = "RuleBubble"
		bubble.set_script(load("res://scripts/score_bubble.gd"))
		bubble.width_m = BUBBLE_WIDTH_M
		bubble.position = BUBBLE_POSITION
		house.room_nodes[n].add_child(bubble)
		house.assign_zone(bubble, n)
		bubbles[n] = bubble


func _build_hud() -> void:
	var hud := CanvasLayer.new()
	add_child(hud)

	# Black TV band at the top: big clock, status under it.
	var band := PanelContainer.new()
	band.set_anchors_preset(Control.PRESET_CENTER_TOP)
	band.offset_top = 12
	band.grow_horizontal = Control.GROW_DIRECTION_BOTH
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	band.add_theme_stylebox_override("panel", UiStyle.band_box(UiStyle.ACCENT))
	hud.add_child(band)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", -8)
	band.add_child(box)
	_clock_label = UiStyle.hud_label(60)
	box.add_child(_clock_label)
	_status_label = UiStyle.hud_label(26, UiStyle.TEXT_DIM)
	box.add_child(_status_label)

	# My door, top-left corner.
	_door_label = UiStyle.hud_label(28)
	_door_label.position = Vector2(20, 14)
	_door_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	hud.add_child(_door_label)

	# The count, then the verdict, under the band.
	var count_box := VBoxContainer.new()
	count_box.set_anchors_preset(Control.PRESET_CENTER_TOP)
	count_box.offset_top = 108
	count_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	count_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(count_box)
	_count_label = UiStyle.hud_label(56)
	count_box.add_child(_count_label)
	_count_sub_label = UiStyle.hud_label(32)
	count_box.add_child(_count_sub_label)

	for i in 3:
		var p := AudioStreamPlayer.new()
		p.bus = "Sfx"
		add_child(p)
		_audio.append(p)


func _play(sound: String) -> void:
	for p in _audio:
		if not p.playing:
			p.stream = SOUNDS[sound]
			p.play()
			return


# =======================================================================
# Every frame: HUD, bubbles, sounds
# =======================================================================

func _refresh() -> void:
	if _clock_label == null:
		return
	var left := live_seconds_left()
	var shown := ceili(left)
	_clock_label.text = "%d:%02d" % [shown / 60, shown % 60]
	var in_final := not _is_counting() and shown <= FINAL_COUNTDOWN and left > 0.0
	_clock_label.add_theme_color_override("font_color", UiStyle.DANGER if in_final or _is_counting() else UiStyle.TEXT)
	# Last seconds: the clock jumps on each new second, then settles.
	var bump := 0
	if in_final:
		bump = roundi(16.0 * maxf(0.0, 1.0 - (shown - left) * 3.0))
		if shown != _last_beep:
			_last_beep = shown
			_play("tick")
	_clock_label.add_theme_font_size_override("font_size", 60 + bump)

	var my_open: bool = house.doors.is_room_open(house.local_room())
	if my_open:
		_door_label.text = "Porte ouverte : vous êtes dehors"
		_door_label.add_theme_color_override("font_color", UiStyle.GOLD)
	else:
		_door_label.text = "Porte fermée : vous êtes dedans"
		_door_label.add_theme_color_override("font_color", UiStyle.TEXT)

	if _is_counting():
		_status_label.text = "Portes verrouillées — on compte !"
		_refresh_count()
	else:
		_status_label.text = "Pair ou impair — à 0:00 on compte les portes" if my_open else Controls.fill("Pair ou impair — {interact} : ouvrir votre porte")
		_count_label.text = ""
		_count_sub_label.text = ""
		_set_bubble_lines(RULE_LINES)


func _refresh_count() -> void:
	var opened: Array = state["opened"]
	var n := opened.size()
	var doors := shown_doors()
	if doors != _shown_doors:
		if doors > _shown_doors and doors > 0:
			_play("door")
			Juice.punch(_count_label, 0.35)
			Juice.shake(0.12)
		_shown_doors = doors
	var verdict := verdict_reached()
	if verdict and not _verdict_shown:
		_verdict_shown = true
		_play("none" if n == 0 else ("even" if n % 2 == 0 else "odd"))

	if not verdict:
		_count_label.text = _doors_text(doors)
		_count_label.add_theme_color_override("font_color", UiStyle.TEXT)
		if doors > 0:
			var last: Dictionary = opened[doors - 1]
			_count_sub_label.text = "Chambre %d — %s" % [last["room"], last["name"]]
		else:
			_count_sub_label.text = "On compte les portes ouvertes..."
		_count_sub_label.add_theme_color_override("font_color", UiStyle.TEXT_DIM)
	else:
		_count_label.text = verdict_text(n)
		_count_label.add_theme_color_override("font_color", verdict_color(n))
		var mine := int(state["points"].get(multiplayer.get_unique_id(), 0))
		_count_sub_label.text = "Vous : %+d" % GameManager.shown(mine) if mine != 0 else "Vous : 0 (porte fermée)"
		_count_sub_label.add_theme_color_override("font_color", UiStyle.OK if mine > 0 else (UiStyle.DANGER if mine < 0 else UiStyle.TEXT))

	var lines: Array = ["DÉCOMPTE DES PORTES" if not verdict else verdict_text(n)]
	for i in doors:
		var row: Dictionary = opened[i]
		var line := "Ch.%d  %-14s" % [row["room"], str(row["name"]).left(14)]
		# " ??" until the verdict: same width, so the centered lines line up.
		line += " %+d" % GameManager.shown(int(state["points"].get(row["peer"], 0))) if verdict else " ??"
		lines.append(line)
	if verdict:
		lines.append("Porte fermée : 0" if n > 0 else "Personne dehors : 0 pour tous")
	elif doors == 0:
		lines.append("...")
	_set_bubble_lines(lines)


func _set_bubble_lines(lines: Array) -> void:
	var key := "\n".join(lines)
	if key == _bubble_key:
		return
	_bubble_key = key
	for bubble in bubbles.values():
		bubble.set_lines(lines)


static func _doors_text(doors: int) -> String:
	if doors == 0:
		return "0 porte ouverte"
	return "%d porte%s ouverte%s" % [doors, "s" if doors > 1 else "", "s" if doors > 1 else ""]


static func verdict_text(doors: int) -> String:
	if doors == 0:
		return "AUCUNE PORTE OUVERTE"
	return "%s : %s !" % [_doors_text(doors).to_upper(), "PAIR" if doors % 2 == 0 else "IMPAIR"]


static func verdict_color(doors: int) -> Color:
	if doors == 0:
		return UiStyle.TEXT
	return UiStyle.OK if doors % 2 == 0 else UiStyle.DANGER


# =======================================================================
# Dev tools
# =======================================================================

## perf_scenes.gd: the worst case for the renderer — every door open, me
## in the middle of the hall looking down it, every other rat walking up
## and down the hall (their poses faked locally).
func dev_play_show() -> void:
	for room in house.door_nodes:
		if not house.doors.open_rooms.has(room):
			house.doors.open_rooms.append(room)
	house.doors._broadcast()
	_player.global_position = Vector3(0.4, 0, 8.5)
	_player.rotation.y = 0.0
	_dev_walkers = house.avatars.avatars.values()
	_dev_t0 = Time.get_ticks_msec()


var _dev_walkers: Array = []
var _dev_t0 := 0
var _dev_seq := 1000


func _physics_process(_delta: float) -> void:
	if _dev_walkers.is_empty():
		return
	var t := (Time.get_ticks_msec() - _dev_t0) / 1000.0
	_dev_seq += 1
	for i in _dev_walkers.size():
		var lane := -1.4 + 0.45 * i
		var z := -8.0 + fmod(t * 1.4 + i * 2.3, 14.0)
		_dev_walkers[i].push_snapshot({"seq": _dev_seq, "time": Time.get_ticks_msec(),
			"pos": Vector3(lane, 0, z), "yaw": PI, "pitch": 0.0, "speed": 1.4})
