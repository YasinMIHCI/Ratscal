extends Node3D
## "Machine a sous" — pure gambling mini-game (Game_B).
##
## A slot machine in the middle of the standard room. Each player pulls the
## lever (E on the machine) as many times as they like during GAME_SECONDS,
## one draw at a time, and wins or loses points at random (PRIZE_WEIGHTS:
## symmetric, so a draw is worth 0 on average — playing is a choice).
## ONLY THE LAST DRAW COUNTS (owner, 2026-10-17): pull as often as you
## like until 0:00, your score is the result of your last draw (0 if you
## never played) — each new draw replaces the previous one.
## Every player has "their" machine: same scene for everyone, each client
## only animates its own draws (slot_machine_view.gd).
##
## Server authority (CLAUDE.md §5), the whole RPC flow:
##   client  E -> view.start_spin() (lever + reel spinning, result unknown)
##           -> _rpc_request_spin (any_peer, call_local: the host's own
##              draws go through the same path)
##   server  validates (playing, not already drawing, known player), draws
##           with draw_prize(), adds it to _totals right away, locks that
##           player until the animation is over, then:
##           -> _rpc_spin_result(prize, total) to THAT player only
##              (or _rpc_spin_refused(reason))
##           -> SPIN_SECONDS later (when the reel stops) "reveals" the draw
##              to everyone: state["totals"] for the score bubble, and
##              _rpc_announce to everyone for a +67 / -67
##   client  the reel decelerates onto the prize; the points appear in the
##           HUD / bubble only when it stops (no spoiler).
##
## End: at 0:00 no new draw is accepted; a draw started before 0:00 still
## counts (its points were added when it was drawn) and the mini-game waits
## for its animation to finish, then calls GameManager.finish_round() ONCE
## with every player's total (0 if they never played).

signal state_changed
## Emitted once, right before the one GameManager.finish_round() call (tests).
signal round_finished(totals: Dictionary)
## This client's own draw arrived from the server (tests).
signal spin_result_received(prize: int)

const GAME_SECONDS := 45.0
const SPIN_SECONDS := 2.0  # lever pull -> reel stopped
const RESULT_SECONDS := 1.0  # result shown before the next draw
const SPECIAL_RESULT_SECONDS := 2.5  # +67 / -67 show
const JACKPOT := 67

## THE lot table: prize -> weight (out of the sum, 1000). Symmetric, so the
## (Balance audit 2026-10-17, owner: from -5 to +5 — the ±67 and ±10 are
## gone, the machine decided 86 % of the final ranking; JACKPOT's shows
## stay in the view, unused.)
## expected value of a draw is 0. Edit here only: the server's draw, the
## reel faces and the paytable on the machine all read it.
const PRIZE_WEIGHTS := {
	-5: 15, -3: 60, -2: 120, -1: 180,
	0: 250,
	1: 180, 2: 120, 3: 60, 5: 15,
}

const PHASE_PLAY := "play"
const PHASE_CLOSING := "closing"  # time is up, last draws finishing

const DecorKit := preload("res://scripts/decor/decor_kit.gd")
const DecorLayout := preload("res://scripts/decor/decor_layout.gd")
const UiStyle := preload("res://scripts/ui_style.gd")
const RoundJuice := preload("res://scripts/round_juice.gd")
const SlotMachineView := preload("res://scripts/slot_machine_view.gd")

## At 0:00, at least this long before the scoreboard: time to see what my
## last draw is worth.
const CLOSING_SECONDS := 2.2
const MACHINE_POSITION := Vector3(0, 0, -0.35)

## Read-only server-synced mirror (same pattern as GameManager.state).
## Durations, not timestamps (see minigame_two_buttons.gd).
var state := {
	"phase": PHASE_PLAY,
	"seconds_left": GAME_SECONDS,
	"totals": {},      # peer_id(int) -> points REVEALED so far (reels stopped)
	"last_gains": {},  # peer_id(int) -> their last revealed draw
	"spins": {},       # peer_id(int) -> revealed draws count
}

# ---------------------------------------------------------------------
# Server-only authoritative data. Never read from presentation code.
# ---------------------------------------------------------------------
var _rng := RandomNumberGenerator.new()
var _totals: Dictionary = {}      # peer_id -> every accepted draw (what finish_round gets)
var _revealed: Dictionary = {}    # peer_id -> draws whose reel has stopped
var _last_gains: Dictionary = {}
var _spins: Dictionary = {}
var _busy_until: Dictionary = {}  # peer_id -> _clock when their draw's show ends
var _pending: Array = []          # [{"peer", "prize", "at"}] draws not revealed yet, by time
var _clock := 0.0                 # server game time (follows Engine.time_scale)
var _time_left := GAME_SECONDS
var _phase := PHASE_PLAY
var _closing_left := CLOSING_SECONDS
var _finished := false

# ---------------------------------------------------------------------
# Presentation (every peer)
# ---------------------------------------------------------------------
var _player: CharacterBody3D
var _view: Node3D  # slot_machine_view.gd
var _score_bubble: Node3D
var _hud: CanvasLayer
var _clock_label: Label
var _status_label: Label
var _score_label: Label
var _feedback_label: Label
var _feedback_tween: Tween
var _announce_label: Label
var _announce_tween: Tween
var _state_received_ms := 0
var _awaiting_result := false
var _shown_total := 0  # my points, as far as my own reel has shown them
var _shown_gain := 0
var _shown_spins := 0
var _spin_history: Array[int] = []  # my draws as received (tests)


func _ready() -> void:
	_build_room()
	_build_machine()
	_build_score_bubble()
	_build_player()
	_build_hud()
	RoundJuice.attach(self, {"seconds_left": _live_seconds_left, "clock": _clock_label, "best": 5,
		"my_points": func(): return _shown_total if state["phase"] == PHASE_CLOSING and not _awaiting_result and not _view.is_turning() else null,
		"reason": func(): return "votre dernier tirage" if _shown_spins > 0 else "vous n'avez pas joué"})

	state_changed.connect(_redraw)
	_state_received_ms = Time.get_ticks_msec()  # the default state's 45 s start now

	if multiplayer.is_server():
		_rng.randomize()
		for peer_id in NetworkManager.players.keys():
			_totals[peer_id] = 0
			_revealed[peer_id] = 0
			_spins[peer_id] = 0
		_broadcast_state()
	else:
		# The broadcast above left the host while this scene was still
		# loading here (an RPC to a node that doesn't exist yet is dropped):
		# ask for the current state now that it does.
		_rpc_request_state.rpc_id(1)

	_redraw()


func _process(delta: float) -> void:
	_refresh_live_hud()
	if not multiplayer.is_server() or _finished:
		return
	_clock += delta
	_srv_reveal_due()
	if _phase == PHASE_PLAY:
		_time_left -= delta
		if _time_left <= 0.0:
			_time_left = 0.0
			_phase = PHASE_CLOSING
			_broadcast_state()
	if _phase == PHASE_CLOSING:
		if _pending.is_empty():
			_closing_left -= delta  # from the last reel's stop: time to see it
		if _closing_left <= 0.0 and _pending.is_empty() and _nobody_drawing():
			_srv_finish()


# =======================================================================
# Server-side logic
# =======================================================================

## One draw from PRIZE_WEIGHTS. Static so the distribution test
## (scripts/dev/slot_distribution_test.gd) runs the server's exact code.
static func draw_prize(rng: RandomNumberGenerator) -> int:
	var roll := rng.randi_range(0, total_weight() - 1)
	for prize in PRIZE_WEIGHTS:
		roll -= PRIZE_WEIGHTS[prize]
		if roll < 0:
			return prize
	return 0


static func total_weight() -> int:
	var total := 0
	for weight in PRIZE_WEIGHTS.values():
		total += weight
	return total


func request_spin() -> void:
	_rpc_request_spin.rpc_id(1)


@rpc("any_peer", "call_local", "reliable")
func _rpc_request_spin() -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender == 0:
		sender = 1
	var refusal := _srv_refusal(sender)
	if refusal != "":
		_rpc_spin_refused.rpc_id(sender, refusal)
		return
	var prize := draw_prize(_rng)
	_totals[sender] = prize  # the last draw replaces the previous one
	var show_seconds := SPECIAL_RESULT_SECONDS if absi(prize) == JACKPOT else RESULT_SECONDS
	_busy_until[sender] = _clock + SPIN_SECONDS + show_seconds
	_pending.append({"peer": sender, "prize": prize, "at": _clock + SPIN_SECONDS})
	_rpc_spin_result.rpc_id(sender, prize, int(_totals[sender]))


func _srv_refusal(sender: int) -> String:
	if _finished or _phase != PHASE_PLAY:
		return "Temps écoulé !"
	if not NetworkManager.players.has(sender):
		return "Joueur inconnu"
	if float(_busy_until.get(sender, -1.0)) > _clock:
		return "Tirage déjà en cours..."
	return ""


## Draws whose reel has stopped become public: the bubble, and the
## jackpot announcement.
func _srv_reveal_due() -> void:
	var changed := false
	while not _pending.is_empty() and float(_pending[0]["at"]) <= _clock:
		var draw: Dictionary = _pending.pop_front()
		var peer_id: int = draw["peer"]
		var prize: int = draw["prize"]
		_revealed[peer_id] = prize
		_last_gains[peer_id] = prize
		_spins[peer_id] = int(_spins.get(peer_id, 0)) + 1
		GameManager.add_stat(peer_id, "spins")
		changed = true
		if absi(prize) == JACKPOT:
			_rpc_announce.rpc(peer_id, prize)
	if changed:
		_broadcast_state()


func _nobody_drawing() -> bool:
	for until in _busy_until.values():
		if float(until) > _clock:
			return false
	return true


func _srv_finish() -> void:
	_finished = true
	var totals := {}
	for peer_id in NetworkManager.players.keys():
		totals[peer_id] = int(_totals.get(peer_id, 0))
	for peer_id in _totals:  # someone who left mid-game keeps what they drew
		if not totals.has(peer_id):
			totals[peer_id] = int(_totals[peer_id])
	round_finished.emit(totals)
	GameManager.finish_round(totals)


func _broadcast_state() -> void:
	_sync_state.rpc(_state_snapshot())


func _state_snapshot() -> Dictionary:
	return {
		"phase": _phase,
		"seconds_left": maxf(_time_left, 0.0),
		"totals": _revealed.duplicate(),
		"last_gains": _last_gains.duplicate(),
		"spins": _spins.duplicate(),
	}


@rpc("any_peer", "call_local", "reliable")
func _rpc_request_state() -> void:
	if multiplayer.is_server():
		_sync_state.rpc_id(multiplayer.get_remote_sender_id(), _state_snapshot())


@rpc("authority", "call_local", "reliable")
func _sync_state(new_state: Dictionary) -> void:
	state = new_state
	_state_received_ms = Time.get_ticks_msec()
	state_changed.emit()


# =======================================================================
# Client side: my draws
# =======================================================================

@rpc("authority", "call_local", "reliable")
func _rpc_spin_result(prize: int, total: int) -> void:
	_awaiting_result = false
	_spin_history.append(prize)
	spin_result_received.emit(prize)
	_view.stop_on(prize, func(): _on_own_reel_stopped(prize, total))


@rpc("authority", "call_local", "reliable")
func _rpc_spin_refused(reason: String) -> void:
	_awaiting_result = false
	_view.abort_spin(reason.to_upper())
	_show_feedback(reason, UiStyle.TEXT_DIM)


## My reel stopped: now my points may show (HUD + my line in the bubble).
func _on_own_reel_stopped(prize: int, total: int) -> void:
	_shown_total = total
	_shown_gain = prize
	_shown_spins += 1
	_redraw()
	# The machine puts on its own show (slot_machine_view.gd); the screen
	# follows it for the prizes that hurt or shine.
	Juice.punch(_score_label, 0.35)
	if prize >= 3:
		Juice.confetti(0.35 if prize < 5 else 0.8)
		Juice.flash(UiStyle.GOLD, 0.12 if prize < 5 else 0.25)
		Juice.shake(0.2 if prize < 5 else 0.4)
	elif prize <= -3:
		Juice.flash(UiStyle.DANGER, 0.2 if prize > -5 else 0.4)
		Juice.shake(0.3 if prize > -5 else 0.55)


@rpc("authority", "call_local", "reliable")
func _rpc_announce(peer_id: int, prize: int) -> void:
	if peer_id == multiplayer.get_unique_id():
		return  # my own machine is already putting on the show
	var what := "JACKPOT ! +67" if prize > 0 else "DÉ-JACKPOT ! -67"
	_announce_label.text = "%s : %s" % [_name_of(peer_id), what]
	_announce_label.add_theme_color_override("font_color", UiStyle.GOLD if prize > 0 else UiStyle.DANGER)
	if _announce_tween:
		_announce_tween.kill()
	_announce_label.modulate.a = 1.0
	_announce_tween = create_tween()
	_announce_tween.tween_interval(3.0)
	_announce_tween.tween_property(_announce_label, "modulate:a", 0.0, 0.6)
	_view.play_announce(prize)


func _name_of(peer_id: int) -> String:
	var info: Dictionary = NetworkManager.players.get(peer_id, {})
	return info.get("name", "Joueur %d" % peer_id)


# =======================================================================
# Scene construction
# =======================================================================

## The standard room (shared decor kit); its middle is the machine's.
func _build_room() -> void:
	DecorKit.build_room_shell(self)
	DecorLayout.furnish_standard_room(self)
	DecorKit.add_environment(self)
	DecorKit.add_screen_fx(self)


func _build_machine() -> void:
	_view = Node3D.new()
	_view.name = "SlotMachine"
	_view.set_script(SlotMachineView)
	_view.lots = PRIZE_WEIGHTS.keys()
	_view.spin_seconds = SPIN_SECONDS
	_view.result_seconds = RESULT_SECONDS
	_view.special_result_seconds = SPECIAL_RESULT_SECONDS
	_view.group = "interactable_slot_machine"
	_view.position = MACHINE_POSITION
	add_child(_view)
	_view.set_paytable(paytable_text())


## The lots and their odds, printed on the machine's lower glass, from
## PRIZE_WEIGHTS: gains on the left, the matching losses on the right.
static func paytable_text() -> String:
	var total := float(total_weight())
	var pct := func(prize: int) -> String:
		return ("%.1f%%" % (PRIZE_WEIGHTS[prize] * 100.0 / total)).replace(".", ",")
	var gains: Array = PRIZE_WEIGHTS.keys().filter(func(p): return p > 0)
	gains.sort()
	gains.reverse()
	var lines: Array[String] = ["TABLE DES LOTS", ""]
	for prize in gains:
		var line := "%-4s%6s" % [SlotMachineView.prize_text(prize), pct.call(prize)]
		if PRIZE_WEIGHTS.has(-prize):
			line += "    %-4s%6s" % [SlotMachineView.prize_text(-prize), pct.call(-prize)]
		lines.append(line)
	if PRIZE_WEIGHTS.has(0):
		lines.append("0%10s" % pct.call(0))
	return "\n".join(lines)


## Everyone's scores, floating left of the machine (score_bubble.gd).
func _build_score_bubble() -> void:
	_score_bubble = Node3D.new()
	_score_bubble.set_script(load("res://scripts/score_bubble.gd"))
	_score_bubble.title = "SCORES  (dernier tirage)"
	_score_bubble.position = Vector3(-1.45, 1.95, -0.2)
	add_child(_score_bubble)


func _build_player() -> void:
	_player = CharacterBody3D.new()
	_player.name = "Player"
	# Script, properties and children BEFORE add_child() (CLAUDE.md §5).
	_player.set_script(load("res://scripts/player_look.gd"))
	_player.interaction_handler = self  # the machine; the phone is the controller's
	_player.show_match_overlay = false
	_player.position = Vector3(0, 0, 1.6)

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


func _build_hud() -> void:
	_hud = CanvasLayer.new()
	add_child(_hud)

	# Black TV-show band at the top: big clock, draw count under it.
	var band := PanelContainer.new()
	band.set_anchors_preset(Control.PRESET_CENTER_TOP)
	band.offset_top = 12
	band.grow_horizontal = Control.GROW_DIRECTION_BOTH
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	band.add_theme_stylebox_override("panel", UiStyle.band_box(UiStyle.GOLD))
	_hud.add_child(band)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", -8)
	band.add_child(box)
	_clock_label = UiStyle.hud_label(60)
	box.add_child(_clock_label)
	_status_label = UiStyle.hud_label(26, UiStyle.TEXT_DIM)
	box.add_child(_status_label)

	# Own score, top-left corner.
	_score_label = UiStyle.hud_label(28)
	_score_label.position = Vector2(20, 14)
	_score_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_hud.add_child(_score_label)

	# Someone else's jackpot / de-jackpot, under the band.
	_announce_label = UiStyle.hud_label(36, UiStyle.GOLD)
	_announce_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_announce_label.offset_top = 128
	_announce_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_announce_label.modulate.a = 0.0
	_hud.add_child(_announce_label)

	# Why E did nothing, lower middle of the screen.
	_feedback_label = UiStyle.hud_label(40)
	_feedback_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_feedback_label.offset_top = -170
	_feedback_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_feedback_label.modulate.a = 0.0
	_hud.add_child(_feedback_label)


# =======================================================================
# The machine, through the shared player controller (player_look.gd)
# =======================================================================

func get_interaction_prompt(target: Node) -> String:
	if not target.is_in_group("interactable_slot_machine"):
		return ""
	if not _can_play_locally():
		return "Temps écoulé"
	if _awaiting_result or _view.is_busy():
		return "Tirage en cours..."
	if _shown_spins > 0:  # only the last draw counts: that's the whole game
		return "Appuyez sur E pour retirer (vos %+d seront perdus)" % GameManager.shown(_shown_total) if _shown_total > 0 else "Appuyez sur E pour retenter votre chance"
	return "Appuyez sur E pour tirer le levier"


func interact(target: Node) -> void:
	if target.is_in_group("interactable_slot_machine"):
		on_machine_interacted()


func on_machine_interacted() -> void:
	if not _can_play_locally():
		_show_feedback("Temps écoulé !", UiStyle.TEXT_DIM)
		return
	if _awaiting_result or _view.is_busy():
		_show_feedback("Tirage déjà en cours...", UiStyle.TEXT_DIM)
		return
	_awaiting_result = true
	_view.start_spin()
	request_spin()


## Dev tools (perf_scenes.gd): the jackpot show plus the de-jackpot's
## sparks, locally, so every effect gets drawn once.
func dev_play_show() -> void:
	_view.play_result_fx(JACKPOT)
	_view._m["sparks"].restart()


func _can_play_locally() -> bool:
	return state["phase"] == PHASE_PLAY and _live_seconds_left() > 0.0


func _show_feedback(text: String, color: Color) -> void:
	_feedback_label.text = text
	_feedback_label.add_theme_color_override("font_color", color)
	if _feedback_tween:
		_feedback_tween.kill()
	_feedback_label.modulate.a = 1.0
	_feedback_tween = create_tween()
	_feedback_tween.tween_interval(1.2)
	_feedback_tween.tween_property(_feedback_label, "modulate:a", 0.0, 0.5)


# =======================================================================
# Redraw: HUD + score bubble
# =======================================================================

func _redraw() -> void:
	var my_id := multiplayer.get_unique_id()
	# Everyone's revealed points, except mine: my line follows my own reel
	# (the server reveals it at about the same moment, but never before the
	# reel on MY screen has stopped).
	var points: Dictionary = state["totals"].duplicate()
	var gains: Dictionary = state["last_gains"].duplicate()
	points[my_id] = _shown_total
	gains[my_id] = _shown_gain
	_score_bubble.set_points(points, gains)
	_score_label.text = "%d pts (dernier tirage)" % GameManager.shown(_shown_total)
	_refresh_live_hud()


## Every frame: the countdown, from the last broadcast's duration.
func _refresh_live_hud() -> void:
	var left := _live_seconds_left()
	_clock_label.text = "%d:%02d" % [ceili(left) / 60, ceili(left) % 60]
	if state["phase"] == PHASE_CLOSING:
		_status_label.text = "Temps écoulé — derniers tirages..."
	else:
		_status_label.text = "Tirages : %d" % _shown_spins


func _live_seconds_left() -> float:
	var since := (Time.get_ticks_msec() - _state_received_ms) / 1000.0 * Engine.time_scale
	return maxf(float(state["seconds_left"]) - since, 0.0)
