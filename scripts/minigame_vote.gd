extends Node3D
## "Le vote bienveillant" (Game_I) and "Le vote malveillant" (Game_J) — the
## same game, two scenes: minigame_vote_good.tscn / minigame_vote_bad.tscn
## set `malicious`. Owner's rules (2026-10-17):
##
##   - Everyone starts in the hall (the roulette's ring), doors locked; they
##     talk with the hall voice (§4c).
##   - Vote for someone: aim at their rat + E or click (the roulette's long
##     aiming ray, player_aim.gd). Changeable until the end (my choice).
##   - Each player's vote count is shown above their rat, just under their
##     name, live (public: who voted for whom isn't).
##   - One round, GAME_SECONDS (1:30). At 0:00 the most voted player(s) —
##     a tie: all of them, at least one vote — get +POINTS (benevolent) or
##     -POINTS (malicious), 2.
##
## Server authority (CLAUDE.md §5):
##   client  aim + E -> _rpc_vote(target) (any_peer, call_local); the server
##           keeps it while playing if both are players and it isn't
##           yourself, broadcasts the COUNTS (tally()), acknowledges my own
##           vote to me only (_rpc_private).
##   server  at 0:00: phase "end" FIRST (later votes refused),
##           compute_points() (static, pure), broadcast; END_SECONDS later
##           finish_round() ONCE.

signal state_changed
## Emitted once, right before the one GameManager.finish_round() call (tests).
signal round_finished(totals: Dictionary)
## My vote as the server kept it (tests).
signal vote_saved(target: int)

const GAME_SECONDS := 90.0
const FINAL_COUNTDOWN := 10
const POINTS := 2
const END_SECONDS := 5.0

const PHASE_PLAY := "play"
const PHASE_END := "end"

const DecorKit := preload("res://scripts/decor/decor_kit.gd")
const UiStyle := preload("res://scripts/ui_style.gd")
const RoundJuice := preload("res://scripts/round_juice.gd")
const House := preload("res://scripts/house/house.gd")
const PlayerAim := preload("res://scripts/house/player_aim.gd")
const Roulette := preload("res://scripts/minigame_roulette.gd")

## Set in the scene (before _ready): false = "bienveillant", true =
## "malveillant".
@export var malicious := false

## Read-only server-synced mirror. Durations, not timestamps. Counts only:
## nobody's vote.
const AnswerReminder := preload("res://scripts/answer_reminder.gd")
var reminder: CanvasLayer  # answer_reminder.gd
var state := {
	"phase": PHASE_PLAY,
	"seconds_left": GAME_SECONDS,
	"players": [],
	"names": {},
	"counts": {},  # peer -> votes received
	"top": [],  # from 0:00 on
	"points": {},
	"end_left": 0.0,
}

var house: Node3D
var my_vote := -1

# ---------------------------------------------------------------------
# Server-only authoritative data.
# ---------------------------------------------------------------------
var _players: Array = []
var _names: Dictionary = {}
var _votes: Dictionary = {}  # voter -> target
var _time_left := GAME_SECONDS
var _end_left := 0.0
var _phase := PHASE_PLAY
var _points: Dictionary = {}
var _finished := false

# ---------------------------------------------------------------------
# Presentation
# ---------------------------------------------------------------------
var _player: CharacterBody3D
var _aim: Node  # player_aim.gd
var _clock_label: Label
var _status_label: Label
var _vote_label: Label
var _hint_label: Label
var _crosshair: Label
var _end_label: Label
var _end_sub_label: Label
var _state_received_ms := 0
var _last_beep := -1
var _end_shown := false
var _awaiting := false


func _ready() -> void:
	house = House.new()  # script set before add_child (CLAUDE.md §5)
	house.name = "House"
	house.doors_allowed = false
	add_child(house)
	DecorKit.add_environment(self)
	DecorKit.add_screen_fx(self)
	_build_player()
	house.place_player(_player)
	var ids: Array = NetworkManager.players.keys()
	ids.sort()
	_player.global_transform = Roulette.ring_transform(maxi(ids.find(multiplayer.get_unique_id()), 0), ids.size())
	_player.velocity = Vector3.ZERO
	_aim = PlayerAim.new()  # script set before add_child (CLAUDE.md §5)
	_aim.name = "Aim"
	_aim.house = house
	_aim.camera = _player.get_node("Head/Camera3D")
	_aim.targetable = func(peer_id): return state["players"].has(peer_id)
	add_child(_aim)
	_build_hud()
	reminder = AnswerReminder.attach(self, live_seconds_left,
		func(): return not is_over() and my_vote == -1,
		func(): return "Vous n'avez pas voté — visez un rat + %s" % Controls.key_name("interact"))
	RoundJuice.attach(self, {"seconds_left": live_seconds_left, "clock": _clock_label, "best": POINTS,
		"my_points": func(): return int(state["points"].get(multiplayer.get_unique_id(), 0)) if is_over() else null,
		"reason": func():
			var n := int(state["counts"].get(multiplayer.get_unique_id(), 0))
			return "%d vote%s pour vous" % [n, "s" if n > 1 else ""]})

	_state_received_ms = Time.get_ticks_msec()
	if multiplayer.is_server():
		_players = ids
		for peer_id in _players:
			_names[peer_id] = str(NetworkManager.players[peer_id].get("name", "Joueur %d" % peer_id))
		_broadcast_state()
	else:
		_rpc_request_state.rpc_id(1)
	_refresh()


func _process(delta: float) -> void:
	_refresh()
	if not multiplayer.is_server() or _finished:
		return
	if _phase == PHASE_PLAY:
		_time_left -= delta
		if _time_left <= 0.0:
			_srv_end()
	else:
		_end_left -= delta
		if _end_left <= 0.0:
			_srv_finish()


# =======================================================================
# The rules — static and pure (tested offline: vote_rules_test.gd)
# =======================================================================

## Votes received per peer (only those with at least one).
static func tally(votes: Dictionary) -> Dictionary:
	var counts := {}
	for voter in votes:
		var target := int(votes[voter])
		counts[target] = int(counts.get(target, 0)) + 1
	return counts


## The most voted (several on a tie, none without votes), sorted.
static func top_voted(votes: Dictionary) -> Array:
	var counts := tally(votes)
	var best := 0
	for n in counts.values():
		best = maxi(best, int(n))
	var out: Array = []
	if best > 0:
		for peer_id in counts:
			if int(counts[peer_id]) == best:
				out.append(peer_id)
	out.sort()
	return out


## peer -> points for every peer of `players`: +POINTS (benevolent) or
## -POINTS (malicious) to the most voted, 0 to everyone else.
static func compute_points(votes: Dictionary, players: Array, is_malicious: bool) -> Dictionary:
	var points := {}
	for peer_id in players:
		points[peer_id] = 0
	for peer_id in top_voted(votes):
		points[peer_id] = -POINTS if is_malicious else POINTS
	return points


# =======================================================================
# Server
# =======================================================================

@rpc("any_peer", "call_local", "reliable")
func _rpc_vote(target: int) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender == 0:
		sender = 1
	if _phase == PHASE_PLAY and not _finished and _players.has(sender) and _players.has(target) and target != sender:
		_votes[sender] = target
		_broadcast_state()  # the counts above the rats, live
	_send_private(sender)


func _send_private(peer_id: int) -> void:
	if peer_id == 1 or multiplayer.get_peers().has(peer_id):
		_rpc_private.rpc_id(peer_id, int(_votes.get(peer_id, -1)))


func _srv_end() -> void:
	_time_left = 0.0
	_phase = PHASE_END  # FIRST: a vote arriving from now on is refused
	_end_left = END_SECONDS
	_points = compute_points(_votes, _players, malicious)
	var received := tally(_votes)
	for peer_id in received:
		GameManager.add_stat(int(peer_id), "votes_bad" if malicious else "votes_good", int(received[peer_id]))
	_broadcast_state()


func _srv_finish() -> void:
	_finished = true
	var totals := _points.duplicate()
	for peer_id in NetworkManager.players.keys():
		if not totals.has(peer_id):
			totals[peer_id] = 0
	round_finished.emit(totals)
	GameManager.finish_round(totals)


func _state_snapshot() -> Dictionary:
	var ended := _phase == PHASE_END
	return {
		"phase": _phase,
		"seconds_left": maxf(_time_left, 0.0),
		"players": _players.duplicate(),
		"names": _names.duplicate(),
		"counts": tally(_votes),
		"top": top_voted(_votes) if ended else [],
		"points": _points.duplicate() if ended else {},
		"end_left": _end_left,
	}


func _broadcast_state() -> void:
	_sync_state.rpc(_state_snapshot())


@rpc("any_peer", "call_local", "reliable")
func _rpc_request_state() -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender == 0:
		sender = 1
	_sync_state.rpc_id(sender, _state_snapshot())
	_send_private(sender)


# =======================================================================
# Every peer
# =======================================================================

@rpc("authority", "call_local", "reliable")
func _sync_state(new_state: Dictionary) -> void:
	state = new_state.duplicate(true)  # call_local: the host's own snapshot
	_state_received_ms = Time.get_ticks_msec()
	if is_over() and not _end_shown:
		_end_shown = true
		_show_end()
	state_changed.emit()
	_refresh()


@rpc("authority", "call_local", "reliable")
func _rpc_private(target: int) -> void:
	_awaiting = false
	my_vote = target
	vote_saved.emit(target)
	_refresh()


func live_seconds_left() -> float:
	return maxf(float(state["seconds_left"]) - (Time.get_ticks_msec() - _state_received_ms) / 1000.0 * Engine.time_scale, 0.0)


func is_over() -> bool:
	return state["phase"] == PHASE_END


func can_vote() -> bool:
	return not is_over() and live_seconds_left() > 0.0 and not _awaiting


func vote(target: int) -> void:
	if not can_vote() or target == multiplayer.get_unique_id() or target == my_vote:
		return
	_awaiting = true
	_rpc_vote.rpc_id(1, target)


func aim_target() -> int:
	return _aim.target() if _aim else -1


func _unhandled_input(event: InputEvent) -> void:
	if not can_vote() or _player._is_ui_open():
		return
	var key: bool = event.is_action_pressed("interact") and not event.is_echo()
	var click: bool = event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT \
		and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	if key or click:
		var target := aim_target()
		if target != -1:
			vote(target)
			get_viewport().set_input_as_handled()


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


func _accent() -> Color:
	return UiStyle.DANGER if malicious else UiStyle.OK


func _build_hud() -> void:
	var hud := CanvasLayer.new()
	add_child(hud)
	var band := PanelContainer.new()
	band.set_anchors_preset(Control.PRESET_CENTER_TOP)
	band.offset_top = 12
	band.grow_horizontal = Control.GROW_DIRECTION_BOTH
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	band.add_theme_stylebox_override("panel", UiStyle.band_box(_accent()))
	hud.add_child(band)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", -8)
	band.add_child(box)
	_clock_label = UiStyle.hud_label(60)
	box.add_child(_clock_label)
	_status_label = UiStyle.hud_label(26, _accent())
	box.add_child(_status_label)

	_vote_label = UiStyle.hud_label(26, UiStyle.GOLD)
	_vote_label.position = Vector2(20, 14)
	_vote_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	hud.add_child(_vote_label)

	_hint_label = UiStyle.hud_label(26, UiStyle.GOLD)
	_hint_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_hint_label.offset_top = -150
	_hint_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	hud.add_child(_hint_label)

	_crosshair = UiStyle.hud_label(36, UiStyle.GOLD)
	_crosshair.text = "+"
	_crosshair.set_anchors_preset(Control.PRESET_CENTER)
	_crosshair.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_crosshair.grow_vertical = Control.GROW_DIRECTION_BOTH
	hud.add_child(_crosshair)

	var end_box := VBoxContainer.new()
	end_box.set_anchors_preset(Control.PRESET_CENTER)
	end_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	end_box.grow_vertical = Control.GROW_DIRECTION_BOTH
	end_box.offset_top = 40
	end_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(end_box)
	_end_label = UiStyle.hud_label(56)
	end_box.add_child(_end_label)
	_end_sub_label = UiStyle.hud_label(30)
	end_box.add_child(_end_sub_label)


var _shown_count := 0


func _show_end() -> void:
	var top: Array = state["top"]
	var me := multiplayer.get_unique_id()
	if top.is_empty():
		_end_label.text = "PERSONNE N'A ÉTÉ VOTÉ"
		_end_label.add_theme_color_override("font_color", UiStyle.TEXT)
	else:
		var names: Array = top.map(func(p): return _name_of(int(p)) if int(p) != me else "VOUS")
		_end_label.text = "%s : %+d" % [", ".join(names).to_upper(), GameManager.shown(-POINTS if malicious else POINTS)]
		_end_label.add_theme_color_override("font_color", _accent())
	var mine := GameManager.shown(int(state["points"].get(me, 0)))
	_end_sub_label.text = "Vous : %+d" % mine if mine != 0 else "Vous : 0"
	AudioManager.play("jingle_round" if (mine > 0) else ("ui_error" if mine < 0 else "ui_close"))


# =======================================================================
# Every frame: HUD, the counts above the rats
# =======================================================================

func _refresh() -> void:
	if _clock_label == null:
		return
	var left := live_seconds_left()
	var shown := ceili(left)
	_clock_label.text = "%d:%02d" % [shown / 60, shown % 60]
	var in_final := not is_over() and shown <= FINAL_COUNTDOWN and left > 0.0
	_clock_label.add_theme_color_override("font_color", UiStyle.DANGER if in_final or is_over() else UiStyle.TEXT)
	if in_final and shown != _last_beep:
		_last_beep = shown
		AudioManager.play("countdown_tick")
	var counts: Dictionary = state["counts"]
	var me := multiplayer.get_unique_id()
	if malicious:
		_status_label.text = "Vote malveillant — le plus voté perd %d points" % POINTS
	else:
		_status_label.text = "Vote bienveillant — le plus voté gagne %d points" % POINTS
	var my_count := int(counts.get(me, 0))
	if my_count != _shown_count:
		if my_count > _shown_count:  # someone just pointed at me
			AudioManager.play("juice_pop")
			Juice.punch(_vote_label, 0.2)
			if malicious:
				Juice.shake(0.15)
		_shown_count = my_count
	_vote_label.text = "Votre vote : %s\nVotes pour vous : %d" % [_name_of(my_vote) if my_vote != -1 else "?", int(counts.get(me, 0))]
	var aimed := aim_target() if can_vote() else -1
	_crosshair.visible = not is_over()
	_crosshair.add_theme_color_override("font_color", _accent() if aimed != -1 else UiStyle.GOLD)
	if is_over():
		_hint_label.text = ""
	elif aimed != -1:
		_hint_label.text = Controls.fill("{interact} / clic : voter pour ") + _name_of(aimed) if aimed != my_vote else "Vous votez déjà pour %s" % _name_of(aimed)
	else:
		_hint_label.text = Controls.fill("Visez un joueur ({interact} / clic) pour voter — modifiable jusqu'à 0:00")
	if house.avatars:
		for peer_id in house.avatars.avatars:
			var n := int(counts.get(peer_id, 0))
			var top: bool = is_over() and state["top"].has(peer_id)
			house.avatars.avatars[peer_id].set_tag("%d vote%s" % [n, "s" if n > 1 else ""], _accent() if top else UiStyle.GOLD)


func _name_of(peer_id: int) -> String:
	var names: Dictionary = state.get("names", {})
	if names.has(peer_id):
		return str(names[peer_id])
	var info: Dictionary = NetworkManager.players.get(peer_id, {})
	return str(info.get("name", "Joueur %d" % peer_id))


# =======================================================================
# Dev tools
# =======================================================================

## perf_scenes.gd: 7 rats in the ring with their counts, me in the hall.
func dev_play_show() -> void:
	var ids: Array = house.avatars.avatars.keys()
	ids.sort()
	_dev_ring = {}
	for i in ids.size():
		_dev_ring[ids[i]] = Roulette.ring_transform(i + 1, ids.size() + 1)
	var votes := {}
	for i in ids.size():
		votes[ids[i]] = ids[(i + 1) % ids.size()]
	_sync_state({"phase": PHASE_PLAY, "seconds_left": 40.0, "players": [multiplayer.get_unique_id()] + ids, "names": {},
		"counts": tally(votes), "top": [], "points": {}, "end_left": 0.0})


var _dev_ring: Dictionary = {}
var _dev_seq := 1000


func _physics_process(_delta: float) -> void:
	if _dev_ring.is_empty():
		return
	_dev_seq += 1
	for peer_id in _dev_ring:
		var t: Transform3D = _dev_ring[peer_id]
		house.avatars.avatars[peer_id].push_snapshot({"seq": _dev_seq, "time": Time.get_ticks_msec(),
			"pos": t.origin, "yaw": t.basis.get_euler().y, "pitch": 0.0, "speed": 0.0})
