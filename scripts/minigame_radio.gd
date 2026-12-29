extends Node3D
## "La radio" (Game_D) — who's behind which room? Owner's rules and choices
## (2026-10-16, docs/PROMPT_RADIO.md):
##
##   - Every player gets a SECRET room for this game, drawn by the host:
##     the rooms of the lobby, shuffled so that nobody gets their own back
##     (the normal phone shows "Chambre N — Name", that would give it away).
##   - The phone becomes anonymous (CallManager.set_anonymous): it lists
##     "Chambre N" only, you call a room, you're called by a room. Every
##     voice is disguised (VoiceChannel.set_disguise, a pitch per secret
##     room, applied by the speaker's own client before sending).
##   - A call still going on when the game starts is cut (this game only).
##   - Goal: find who is in which room, from how people talk. E on the old
##     radio in the middle of the room = the answers sheet (one name per
##     room, changeable until 0:00). The radio makes no sound: it only
##     explains the bubble above it (the voices "come out of it").
##   - One round, game_seconds(): 1:30 up to 4 players, 2:00 above (you
##     have to call everyone). Last FINAL_COUNTDOWN seconds: red clock,
##     a beep per second.
##   - At 0:00 the answers are locked, the rooms are revealed one by one,
##     then the verdict: the player(s) with the most right answers (at
##     least one) get WIN_POINTS, everyone else 0. A tie: they all get them.
##     Your own room never counts (you know it).
##
## Server authority (CLAUDE.md §5):
##   server  _ready(): draw_rooms() (static, pure), end_all_calls(),
##           set_anonymous(secret) — the table never leaves the server
##           before 0:00; each client gets ITS OWN room only (_rpc_private).
##   client  E on the radio -> answers sheet -> every change goes to
##           _rpc_submit_answers (any_peer, call_local), the server cleans
##           it (playing, known rooms and players, not my own room) and
##           acknowledges what it kept (_rpc_private).
##   server  at 0:00: phase "reveal" FIRST (anything arriving later is
##           refused), compute_points() (static, pure) from ITS answers,
##           broadcast once with the table; reveal_seconds() later
##           set_anonymous({}) and GameManager.finish_round() ONCE with
##           every player.
##   client  plays the reveal from the broadcast's elapsed time (durations,
##           a late loader asks _rpc_request_state).

signal state_changed
## Emitted once, right before the one GameManager.finish_round() call (tests).
signal round_finished(totals: Dictionary)
## This client's answers as the server kept them (tests).
signal answers_saved(answers: Dictionary)

const FINAL_COUNTDOWN := 10
const WIN_POINTS := 5
const REVEAL_INTRO_SECONDS := 1.5  # "answers locked" before the first room
const REVEAL_STEP_SECONDS := 1.0  # per room
const VERDICT_SECONDS := 5.0
## The disguise of each secret room's voice (pitch_scale), alternately
## lower and higher than the real voice — never close to 1.0.
const DISGUISE_PITCHES := [0.78, 1.28, 0.84, 1.2, 0.72, 1.34, 0.8, 1.24]

const PHASE_PLAY := "play"
const PHASE_REVEAL := "reveal"

const RADIO_POSITION := Vector3(0, 0, -0.35)
const BUBBLE_POSITION := Vector3(0, 1.85, -0.4)  # 8 rooms: its bottom stays above the radio
const BUBBLE_WIDTH_M := 1.9
const NAME_CHARS := 14

const DecorKit := preload("res://scripts/decor/decor_kit.gd")
const DecorLayout := preload("res://scripts/decor/decor_layout.gd")
const DecorProps := preload("res://scripts/decor/decor_props.gd")
const UiStyle := preload("res://scripts/ui_style.gd")
const RoundJuice := preload("res://scripts/round_juice.gd")

const SOUNDS := {
	"tick": preload("res://assets/sounds/tick_004.ogg"),
	"lock": preload("res://assets/sounds/metalLatch.ogg"),
	"room": preload("res://assets/sounds/metalClick.ogg"),
	"win": preload("res://assets/sounds/threeTone2.ogg"),
	"lose": preload("res://assets/sounds/bong_001.ogg"),
}

## Read-only server-synced mirror. Durations, not timestamps. No secret in
## it before the reveal.
const AnswerReminder := preload("res://scripts/answer_reminder.gd")
var reminder: CanvasLayer  # answer_reminder.gd
var state := {
	"phase": PHASE_PLAY,
	"seconds_left": 0.0,
	"rooms": [],  # the secret rooms in play, sorted
	"reveal_elapsed": 0.0,
	"table": [],  # [{"room", "peer", "name"}] by room — from 0:00 on only
	"correct": {},  # peer_id -> right answers — from 0:00 on
	"points": {},  # peer_id -> points — from 0:00 on
}

# ---------------------------------------------------------------------
# Server-only authoritative data. Never read from presentation code.
# ---------------------------------------------------------------------
var _rng := RandomNumberGenerator.new()
var _secret: Dictionary = {}  # peer_id -> secret room (kept for leavers)
var _names: Dictionary = {}  # peer_id -> name (kept for leavers)
var _answers: Dictionary = {}  # peer_id -> {room: peer_id}
var _time_left := 0.0
var _reveal_elapsed := 0.0
var _phase := PHASE_PLAY
var _points: Dictionary = {}
var _correct: Dictionary = {}
var _table: Array = []
var _finished := false

# ---------------------------------------------------------------------
# Presentation (every peer)
# ---------------------------------------------------------------------
var my_room := -1  # my secret room (from the server, _rpc_private)
var my_answers: Dictionary = {}  # room -> peer_id, as last sent / kept
var _player: CharacterBody3D
var _radio: Dictionary  # DecorProps.radio()
var bubble: Node3D  # score_bubble.gd, free-text mode
var _clock_label: Label
var _status_label: Label
var _room_label: Label
var _answers_label: Label
var _reveal_label: Label
var _reveal_sub_label: Label
var _answers_layer: CanvasLayer
var _answers_modal: Control
var _answers_box: VBoxContainer
var _audio: Array[AudioStreamPlayer] = []
var _state_received_ms := 0
var _last_beep := -1
var _shown_rooms := -1
var _verdict_shown := false
var _bubble_key := ""
var _glow := 0.0
var _time := 0.0
var _dev_voice := false  # perf: as if a voice were passing


func _ready() -> void:
	_build_room()
	_build_radio()
	_build_bubble()
	_build_player()
	_build_hud()
	reminder = AnswerReminder.attach(self, live_seconds_left,
		func(): return not is_revealing() and my_answers.size() < maxi(state["rooms"].size() - 1, 0),
		func(): return "Fiche incomplète : %d / %d — %s sur la radio" % [my_answers.size(), maxi(state["rooms"].size() - 1, 0), Controls.key_name("interact")])
	_build_answers_sheet()
	RoundJuice.attach(self, {"seconds_left": live_seconds_left, "clock": _clock_label,
		"reveal": is_revealing, "best": WIN_POINTS,
		"my_points": func(): return int(state["points"].get(multiplayer.get_unique_id(), 0)) if verdict_reached() else null,
		"reason": func():
			var right := int(state["correct"].get(multiplayer.get_unique_id(), 0))
			return "%d bonne%s réponse%s sur %d" % [right, "s" if right > 1 else "", "s" if right > 1 else "", maxi(state["table"].size() - 1, 0)]})
	NetworkManager.player_list_changed.connect(_on_players_changed)

	_state_received_ms = Time.get_ticks_msec()
	if multiplayer.is_server():
		_rng.randomize()
		var lobby_rooms := {}
		for peer_id in NetworkManager.players:
			lobby_rooms[peer_id] = int(NetworkManager.players[peer_id].get("room", -1))
			_names[peer_id] = str(NetworkManager.players[peer_id].get("name", "Joueur %d" % peer_id))
		_secret = draw_rooms(lobby_rooms, _rng)
		_time_left = game_seconds(_secret.size())
		# A call from the lobby would tell me who is behind a room: cut.
		CallManager.end_all_calls("Ligne coupée : la radio commence")
		CallManager.set_anonymous(_secret)
		_broadcast_state()
		_send_private(1)
	else:
		# The host's broadcasts left while this scene was still loading here.
		_rpc_request_state.rpc_id(1)
	_refresh()


func _exit_tree() -> void:
	VoiceChannel.set_disguise(1.0)
	if multiplayer.is_server() and CallManager.is_anonymous_active():
		CallManager.set_anonymous({})


func _process(delta: float) -> void:
	_time += delta
	_refresh()
	_animate_radio(delta)
	if not multiplayer.is_server() or _finished:
		return
	if _phase == PHASE_PLAY:
		_time_left -= delta
		if _time_left <= 0.0:
			_srv_start_reveal()
	else:
		_reveal_elapsed += delta
		if _reveal_elapsed >= reveal_seconds(_table.size()):
			_srv_finish()


# =======================================================================
# The rules — static and pure (tested offline: radio_score_test.gd)
# =======================================================================

## 1:30 up to 4 players, 2:00 above (owner, 2026-10-16: "il faut appeler
## tout le monde").
static func game_seconds(players: int) -> float:
	return 90.0 if players <= 4 else 120.0


## `lobby_rooms`: peer_id -> room in the lobby. Returns peer_id -> secret
## room: the same rooms, shuffled, nobody on their own (a uniform
## derangement, by rejection: ~2.7 tries on average). Doesn't touch its
## argument. Fewer than 2 players: unchanged (nothing to shuffle).
static func draw_rooms(lobby_rooms: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var peers: Array = lobby_rooms.keys()
	peers.sort()
	var rooms: Array = peers.map(func(p): return int(lobby_rooms[p]))
	var drawn: Array = rooms.duplicate()
	if peers.size() >= 2:
		for attempt in 1000:
			for i in range(drawn.size() - 1, 0, -1):
				var j := rng.randi_range(0, i)
				var tmp = drawn[i]
				drawn[i] = drawn[j]
				drawn[j] = tmp
			var ok := true
			for i in drawn.size():
				if drawn[i] == rooms[i]:
					ok = false
					break
			if ok:
				break
	var secret := {}
	for i in peers.size():
		secret[peers[i]] = drawn[i]
	return secret


## Right answers per player. `secret`: peer_id -> secret room (every player
## to score); `answers`: peer_id -> {room: guessed peer_id}. A player's own
## room never counts. Pure.
static func correct_counts(secret: Dictionary, answers: Dictionary) -> Dictionary:
	var owner_of := {}
	for peer_id in secret:
		owner_of[int(secret[peer_id])] = int(peer_id)
	var counts := {}
	for peer_id in secret:
		var right := 0
		var mine: Dictionary = answers.get(peer_id, {})
		for room in mine:
			if int(room) != int(secret[peer_id]) and owner_of.has(int(room)) and owner_of[int(room)] == int(mine[room]):
				right += 1
		counts[peer_id] = right
	return counts


## peer_id -> points for EVERY peer of `secret`: WIN_POINTS to the player(s)
## with the most right answers (ties all win), if that's at least one; 0
## to everyone else. Pure.
static func compute_points(secret: Dictionary, answers: Dictionary) -> Dictionary:
	var counts := correct_counts(secret, answers)
	var best := 0
	for n in counts.values():
		best = maxi(best, int(n))
	var points := {}
	for peer_id in counts:
		points[peer_id] = WIN_POINTS if best > 0 and int(counts[peer_id]) == best else 0
	return points


static func disguise_for(room: int) -> float:
	return DISGUISE_PITCHES[posmod(room - 1, DISGUISE_PITCHES.size())]


## The whole end with `rooms` rooms: lock, one room at a time, verdict.
static func reveal_seconds(rooms: int) -> float:
	return REVEAL_INTRO_SECONDS + rooms * REVEAL_STEP_SECONDS + VERDICT_SECONDS


# =======================================================================
# Server
# =======================================================================

func _srv_clean_answers(sender: int, answers: Dictionary) -> Dictionary:
	var rooms: Array = _secret.values()
	var clean := {}
	for room in answers:
		var r := int(room)
		var guess := int(answers[room])
		if rooms.has(r) and r != int(_secret[sender]) and _secret.has(guess) and guess != sender:
			clean[r] = guess
	return clean


@rpc("any_peer", "call_local", "reliable")
func _rpc_submit_answers(answers: Dictionary) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender == 0:
		sender = 1
	if _phase != PHASE_PLAY or _finished or not _secret.has(sender):
		_send_private(sender)  # what's kept stays as it was
		return
	_answers[sender] = _srv_clean_answers(sender, answers)
	_send_private(sender)


func _send_private(peer_id: int) -> void:
	if peer_id == 1 or multiplayer.get_peers().has(peer_id):
		_rpc_private.rpc_id(peer_id, int(_secret.get(peer_id, -1)), _answers.get(peer_id, {}).duplicate())


func _srv_start_reveal() -> void:
	_time_left = 0.0
	# Phase FIRST: an answer arriving from now on is refused.
	_phase = PHASE_REVEAL
	_reveal_elapsed = 0.0
	_points = compute_points(_secret, _answers)
	_correct = correct_counts(_secret, _answers)
	_table = []
	for peer_id in _secret:
		_table.append({"room": int(_secret[peer_id]), "peer": peer_id, "name": _names[peer_id]})
	_table.sort_custom(func(a, b): return a["room"] < b["room"])
	_broadcast_state()


func _srv_finish() -> void:
	_finished = true
	CallManager.set_anonymous({})
	var totals := _points.duplicate()  # includes whoever left mid-game
	for peer_id in NetworkManager.players.keys():
		if not totals.has(peer_id):
			totals[peer_id] = 0
	round_finished.emit(totals)
	GameManager.finish_round(totals)


func _state_snapshot() -> Dictionary:
	var rooms: Array = _secret.values()
	rooms.sort()
	var revealed := _phase == PHASE_REVEAL
	return {
		"phase": _phase,
		"seconds_left": maxf(_time_left, 0.0),
		"rooms": rooms,
		"reveal_elapsed": _reveal_elapsed,
		"table": _table.duplicate(true) if revealed else [],
		"correct": _correct.duplicate() if revealed else {},
		"points": _points.duplicate() if revealed else {},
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


@rpc("authority", "call_local", "reliable")
func _sync_state(new_state: Dictionary) -> void:
	var was_reveal: bool = state["phase"] == PHASE_REVEAL
	state = new_state.duplicate(true)  # call_local: the host's own snapshot
	_state_received_ms = Time.get_ticks_msec()
	if state["phase"] == PHASE_REVEAL and not was_reveal:
		_play("lock")
		close_answers()
	state_changed.emit()
	_refresh()


## Mine only: my secret room and my answers as the server kept them.
@rpc("authority", "call_local", "reliable")
func _rpc_private(room: int, answers: Dictionary) -> void:
	if room != my_room:
		my_room = room
		VoiceChannel.set_disguise(disguise_for(room) if room > 0 else 1.0)
	my_answers = answers.duplicate()
	answers_saved.emit(my_answers)
	_redraw_answers()
	_refresh()


# =======================================================================
# Every peer: what time it is
# =======================================================================

func live_seconds_left() -> float:
	return maxf(float(state["seconds_left"]) - _since_state(), 0.0)


func live_reveal_elapsed() -> float:
	return float(state["reveal_elapsed"]) + _since_state()


func _since_state() -> float:
	return (Time.get_ticks_msec() - _state_received_ms) / 1000.0 * Engine.time_scale


func is_revealing() -> bool:
	return state["phase"] == PHASE_REVEAL


## Rooms revealed on screen so far.
func shown_rooms() -> int:
	var n: int = state["table"].size()
	var t := live_reveal_elapsed() - REVEAL_INTRO_SECONDS
	if t < 0.0:
		return 0
	return mini(floori(t / REVEAL_STEP_SECONDS) + 1, n)


func verdict_reached() -> bool:
	return live_reveal_elapsed() >= REVEAL_INTRO_SECONDS + state["table"].size() * REVEAL_STEP_SECONDS


func winners() -> Array:
	var names: Array = []
	for row in state["table"]:
		if int(state["points"].get(row["peer"], 0)) > 0:
			names.append(str(row["name"]))
	return names


# =======================================================================
# Scene construction
# =======================================================================

## The standard room (shared decor kit); its middle is the radio's.
func _build_room() -> void:
	DecorKit.build_room_shell(self)
	DecorLayout.furnish_standard_room(self)
	DecorKit.add_environment(self)
	DecorKit.add_screen_fx(self)


func _build_radio() -> void:
	_radio = DecorProps.radio(self, RADIO_POSITION, 0.0, "interactable_radio")


func _build_bubble() -> void:
	bubble = Node3D.new()
	bubble.name = "RadioBubble"
	bubble.set_script(load("res://scripts/score_bubble.gd"))
	bubble.width_m = BUBBLE_WIDTH_M
	bubble.position = BUBBLE_POSITION
	add_child(bubble)


func _build_player() -> void:
	_player = CharacterBody3D.new()
	_player.name = "Player"
	# Script, properties and children BEFORE add_child() (CLAUDE.md §5).
	_player.set_script(load("res://scripts/player_look.gd"))
	_player.interaction_handler = self  # the radio (+ its answers sheet)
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
	var hud := CanvasLayer.new()
	add_child(hud)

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

	# My secret room and my answers, top-left.
	var corner := VBoxContainer.new()
	corner.position = Vector2(20, 14)
	corner.add_theme_constant_override("separation", -4)
	corner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(corner)
	_room_label = UiStyle.hud_label(28, UiStyle.GOLD)
	_room_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	corner.add_child(_room_label)
	_answers_label = UiStyle.hud_label(24, UiStyle.TEXT_DIM)
	_answers_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	corner.add_child(_answers_label)

	# The reveal, low on the screen: the bubble (center) already lists the
	# rooms, this must not cover it.
	var reveal_box := VBoxContainer.new()
	reveal_box.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	reveal_box.offset_top = -190
	reveal_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	reveal_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	reveal_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(reveal_box)
	_reveal_label = UiStyle.hud_label(52)
	reveal_box.add_child(_reveal_label)
	_reveal_sub_label = UiStyle.hud_label(30)
	reveal_box.add_child(_reveal_sub_label)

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
# The answers sheet (modal: player_look.gd asks is_modal_open())
# =======================================================================

func _build_answers_sheet() -> void:
	_answers_layer = CanvasLayer.new()
	_answers_layer.layer = 6  # with the phone's (never open at the same time)
	add_child(_answers_layer)
	_answers_modal = CenterContainer.new()
	_answers_modal.set_anchors_preset(Control.PRESET_FULL_RECT)
	_answers_modal.theme = UiStyle.theme()
	_answers_modal.mouse_filter = Control.MOUSE_FILTER_STOP  # modal (CLAUDE.md §5)
	_answers_modal.visible = false
	_answers_layer.add_child(_answers_modal)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiStyle.panel_box(UiStyle.ACCENT, Color(UiStyle.PANEL, 0.97), 26))
	panel.custom_minimum_size = Vector2(560, 0)
	_answers_modal.add_child(panel)
	_answers_box = VBoxContainer.new()
	_answers_box.add_theme_constant_override("separation", 8)
	panel.add_child(_answers_box)


func is_modal_open() -> bool:
	return _answers_modal != null and _answers_modal.visible


func open_answers() -> void:
	if is_revealing() or my_room <= 0:
		return
	if not _answers_modal.visible:
		AudioManager.play("ui_open")
	_answers_modal.visible = true
	Juice.open_window(_answers_modal)
	_redraw_answers()


func close_answers() -> void:
	if _answers_modal == null or not _answers_modal.visible:
		return
	AudioManager.play("ui_close")
	_answers_modal.visible = false


func _input(event: InputEvent) -> void:
	if is_modal_open() and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		close_answers()
		get_viewport().set_input_as_handled()


## The other players, by name (who I can put behind a room).
func _candidates() -> Array:
	var ids: Array = []
	for peer_id in NetworkManager.players:
		if peer_id != multiplayer.get_unique_id():
			ids.append(peer_id)
	ids.sort_custom(func(a, b): return _name_of(a).naturalnocasecmp_to(_name_of(b)) < 0)
	return ids


## One room's answer: "?" -> each other player -> "?" (step +1 / -1).
func cycle_answer(room: int, step: int) -> void:
	var options: Array = [-1] + _candidates()
	var index := options.find(int(my_answers.get(room, -1)))
	var next: int = options[posmod(index + step, options.size())]
	var answers := my_answers.duplicate()
	if next == -1:
		answers.erase(room)
	else:
		answers[room] = next
	submit_answers(answers)


func submit_answers(answers: Dictionary) -> void:
	my_answers = answers.duplicate()  # shown at once; the server's ack follows
	_redraw_answers()
	_rpc_submit_answers.rpc_id(1, answers)


func _redraw_answers() -> void:
	if _answers_box == null or not is_modal_open():
		return
	for c in _answers_box.get_children():
		_answers_box.remove_child(c)  # now: the new rows keep their names
		c.queue_free()
	_answers_box.add_child(UiStyle.title("VOS RÉPONSES", UiStyle.ACCENT, 40))
	_answers_box.add_child(UiStyle.body("Vous : Chambre %d. Et derrière les autres ?" % my_room, UiStyle.TEXT_DIM))
	_answers_box.add_child(HSeparator.new())
	for room in state["rooms"]:
		if int(room) == my_room:
			continue
		var row := HBoxContainer.new()
		row.name = "Room_%d" % room
		row.add_theme_constant_override("separation", 10)
		var label := UiStyle.body("Chambre %d" % room, UiStyle.TEXT)
		label.custom_minimum_size = Vector2(150, 0)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		row.add_child(label)
		row.add_child(_button("<", func(): cycle_answer(int(room), -1), 44))
		var guess := int(my_answers.get(int(room), -1))
		var guess_label := UiStyle.body(_name_of(guess) if guess != -1 else "?", UiStyle.GOLD if guess != -1 else UiStyle.TEXT_DIM)
		guess_label.name = "Guess"
		guess_label.custom_minimum_size = Vector2(230, 0)
		row.add_child(guess_label)
		row.add_child(_button(">", func(): cycle_answer(int(room), 1), 44))
		_answers_box.add_child(row)
	_answers_box.add_child(HSeparator.new())
	_answers_box.add_child(UiStyle.body("Modifiable jusqu'à 0:00 — le plus juste : +%d" % WIN_POINTS, UiStyle.TEXT_DIM))
	_answers_box.add_child(_button("FERMER [Échap]", close_answers, 160))


func _button(text: String, on_pressed: Callable, width: int) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(width, 40)
	b.focus_mode = Control.FOCUS_NONE
	UiStyle.style_button(b, UiStyle.ACCENT)
	b.pressed.connect(on_pressed)
	return b


func _on_players_changed() -> void:
	_redraw_answers()


func _name_of(peer_id: int) -> String:
	var info: Dictionary = NetworkManager.players.get(peer_id, {})
	return str(info.get("name", "Joueur %d" % peer_id))


# =======================================================================
# The radio, through the shared player controller (player_look.gd)
# =======================================================================

func get_interaction_prompt(target: Node) -> String:
	if not target.is_in_group("interactable_radio"):
		return ""
	if is_revealing() or live_seconds_left() <= 0.0:
		return "Réponses verrouillées"
	return "Appuyez sur E pour donner vos réponses"


func interact(target: Node) -> void:
	if target.is_in_group("interactable_radio"):
		open_answers()


# =======================================================================
# Every frame: HUD, bubble, radio glow, sounds
# =======================================================================

func _refresh() -> void:
	if _clock_label == null:
		return
	var left := live_seconds_left()
	var shown := ceili(left)
	_clock_label.text = "%d:%02d" % [shown / 60, shown % 60]
	var in_final := not is_revealing() and shown <= FINAL_COUNTDOWN and left > 0.0
	_clock_label.add_theme_color_override("font_color", UiStyle.DANGER if in_final or is_revealing() else UiStyle.TEXT)
	var bump := 0
	if in_final:
		bump = roundi(16.0 * maxf(0.0, 1.0 - (shown - left) * 3.0))
		if shown != _last_beep:
			_last_beep = shown
			_play("tick")
	_clock_label.add_theme_font_size_override("font_size", 60 + bump)

	var others := maxi(state["rooms"].size() - 1, 0)
	_room_label.text = "Vous êtes la Chambre %d" % my_room if my_room > 0 else ""
	_answers_label.text = "Réponses : %d / %d — %s sur la radio" % [my_answers.size(), others, Controls.key_name("interact")] if not is_revealing() else ""

	if is_revealing():
		_status_label.text = "Réponses verrouillées — qui était qui ?"
		_refresh_reveal()
	else:
		_status_label.text = "La radio — appelez les chambres, trouvez qui est qui"
		_reveal_label.text = ""
		_reveal_sub_label.text = ""
		var lines: Array = ["QUI EST QUI ?"]
		for room in state["rooms"]:
			lines.append("Chambre %d   %s" % [room, "VOUS" if int(room) == my_room else "??????"])
		lines.append("Le plus juste : +%d" % WIN_POINTS)
		_set_bubble_lines(lines)


func _refresh_reveal() -> void:
	var table: Array = state["table"]
	var n := table.size()
	var rooms := shown_rooms()
	if rooms != _shown_rooms:
		if rooms > _shown_rooms and rooms > 0:
			_play("room")
			Juice.punch(_reveal_label, 0.3)
			Juice.shake(0.1)
		_shown_rooms = rooms
	var verdict := verdict_reached()
	var me := multiplayer.get_unique_id()
	var mine := int(state["points"].get(me, 0))
	if verdict and not _verdict_shown:
		_verdict_shown = true
		_play("win" if mine > 0 else "lose")

	if not verdict:
		if rooms > 0:
			var row: Dictionary = table[rooms - 1]
			_reveal_label.text = "Chambre %d : %s" % [row["room"], row["name"]]
		else:
			_reveal_label.text = "Réponses verrouillées"
		_reveal_label.add_theme_color_override("font_color", UiStyle.TEXT)
		_reveal_sub_label.text = ""
	else:
		_reveal_label.text = verdict_text(winners())
		_reveal_label.add_theme_color_override("font_color", UiStyle.GOLD if not winners().is_empty() else UiStyle.TEXT)
		var right := int(state["correct"].get(me, 0))
		_reveal_sub_label.text = "Vous : %d bonne%s réponse%s sur %d — %s" % [right, "s" if right > 1 else "", "s" if right > 1 else "",
			maxi(n - 1, 0), "+%d" % GameManager.shown(mine) if mine > 0 else "0"]
		_reveal_sub_label.add_theme_color_override("font_color", UiStyle.OK if mine > 0 else UiStyle.TEXT)

	var lines: Array = ["RÉVÉLATION"]
	for i in n:
		var row: Dictionary = table[i]
		var who := str(row["name"]).left(NAME_CHARS) if i < rooms else "??????"
		if i < rooms and int(row["peer"]) == me:
			who += " (vous)"
		lines.append("Chambre %d   %s" % [row["room"], who])
	if verdict:
		lines.append(verdict_text(winners()))
	_set_bubble_lines(lines)


static func verdict_text(winner_names: Array) -> String:
	if winner_names.is_empty():
		return "PERSONNE N'A TROUVÉ"
	if winner_names.size() == 1:
		return "GAGNANT : %s (+%d)" % [winner_names[0], GameManager.shown(WIN_POINTS)]
	return "ÉGALITÉ : %s (+%d)" % [", ".join(winner_names), GameManager.shown(WIN_POINTS)]


func _set_bubble_lines(lines: Array) -> void:
	var key := "\n".join(lines)
	if key == _bubble_key:
		return
	_bubble_key = key
	bubble.set_lines(lines)


## The dial flickers like an old tube; the cloth behind the grille lights
## up while a voice passes through MY phone (my call is connected).
func _animate_radio(delta: float) -> void:
	if _radio.is_empty():
		return
	var voice := _dev_voice or VoiceChannel.is_voice_connected()
	var target := 1.4 + 0.5 * sin(_time * 9.0) * sin(_time * 3.1) if voice else 0.12
	_glow = lerpf(_glow, target, minf(1.0, delta * 6.0))
	_radio["grille"].emission_energy_multiplier = _glow
	_radio["dial"].emission_energy_multiplier = 1.1 + 0.15 * sin(_time * 23.0) * sin(_time * 1.7) + 0.6 * _glow


# =======================================================================
# Dev tools
# =======================================================================

## perf_scenes.gd / screenshots: a voice passing (the radio lit) and, with
## `reveal`, a full reveal of 8 rooms played locally.
func dev_play_show(reveal := true) -> void:
	_dev_voice = true
	if not reveal:
		return
	var table := []
	var names := ["Ginette", "Bernard", "Jojo", "Mamie Lou", "Kevin", "Sandra", "Dédé", "Moi"]
	for i in 8:
		table.append({"room": i + 1, "peer": 100 + i if i < 7 else multiplayer.get_unique_id(), "name": names[i]})
	_sync_state({"phase": PHASE_REVEAL, "seconds_left": 0.0, "rooms": [1, 2, 3, 4, 5, 6, 7, 8],
		"reveal_elapsed": REVEAL_INTRO_SECONDS + 8 * REVEAL_STEP_SECONDS, "table": table,
		"correct": {100: 4, multiplayer.get_unique_id(): 4, 103: 2}, "points": {100: WIN_POINTS, multiplayer.get_unique_id(): WIN_POINTS}})
