extends Node3D
## "Le clown" (Game_F) — who's the odd clown out? Owner's rules and choices
## (2026-10-17):
##
##   - Every rat is dressed as a clown (rat_outfit.gd COSTUME: mask, nose,
##     hat, ruff, bow tie, suit), all the same — except ONE player, drawn by
##     the host. Between "one detail" (too hard) and "everything" (too
##     easy): ODD_CHANGES (3) of the 6 parts differ. The common look itself
##     is drawn each game.
##   - Everyone is shut in their own room (doors locked): you see nobody,
##     only yourself, in the MIRROR on your room's south wall (behind you
##     at the start: mirror.gd + your own rat, seen only in it). Calls are
##     the base gameplay: phone people, ask them to describe themselves.
##   - E on the radio in the middle of your room: name the odd clown (any
##     player, yourself included), changeable until 0:00. The bubble above
##     it shows your answer.
##   - One round, GAME_SECONDS (3:30). At 0:00 the answers lock, the odd
##     clown is revealed with what was different; everyone who named them
##     gets WIN_POINTS (5), the others 0.
##
## Server authority (CLAUDE.md §5):
##   server  _ready(): draw_looks() (static, pure). The table (who is odd,
##           who wears what) stays on the server until 0:00: each client
##           gets ITS OWN look only (_rpc_private, also the ack of its
##           answer).
##   client  E on the radio -> the sheet -> _rpc_answer(peer) (any_peer,
##           call_local), the server keeps it if playing and a player.
##   server  at 0:00: phase "reveal" FIRST (later answers refused),
##           compute_points() (static, pure), broadcast once WITH the odd
##           one and the two looks; REVEAL_SECONDS later finish_round() ONCE.

signal state_changed
## Emitted once, right before the one GameManager.finish_round() call (tests).
signal round_finished(totals: Dictionary)
## This client's look / answer as the server sent them (tests).
signal private_received(look: Dictionary, answer: int)

const GAME_SECONDS := 210.0
const FINAL_COUNTDOWN := 10
const ODD_CHANGES := 3
const WIN_POINTS := 5
const REVEAL_INTRO_SECONDS := 2.0  # "Et le clown différent est..."
const REVEAL_SECONDS := 9.0  # the whole end, then the scoreboard
const SELF_LAYER := 1 << 19  # my own rat: only the mirror camera draws it

const PHASE_PLAY := "play"
const PHASE_REVEAL := "reveal"

## Room-local: the mirror on the south wall (behind the spawn), the radio
## and its bubble in the middle.
const MIRROR_POSITION := Vector3(0, 1.17, 2.43)
const MIRROR_SIZE := Vector2(0.9, 1.6)
const RADIO_POSITION := Vector3(0, 0, -0.55)
const BUBBLE_POSITION := Vector3(0, 1.9, -0.6)
const BUBBLE_WIDTH_M := 2.15

const DecorKit := preload("res://scripts/decor/decor_kit.gd")
const DecorProps := preload("res://scripts/decor/decor_props.gd")
const UiStyle := preload("res://scripts/ui_style.gd")
const RoundJuice := preload("res://scripts/round_juice.gd")
const House := preload("res://scripts/house/house.gd")
const RatAvatar := preload("res://scripts/house/rat_avatar.gd")
const RatOutfit := preload("res://scripts/house/rat_outfit.gd")
const Mirror := preload("res://scripts/house/mirror.gd")

const SOUNDS := {
	"tick": preload("res://assets/sounds/tick_004.ogg"),
	"lock": preload("res://assets/sounds/metalLatch.ogg"),
	"win": preload("res://assets/sounds/threeTone2.ogg"),
	"lose": preload("res://assets/sounds/bong_001.ogg"),
}

## Read-only server-synced mirror. Durations, not timestamps. The odd one
## and the looks only from 0:00 on.
const AnswerReminder := preload("res://scripts/answer_reminder.gd")
var reminder: CanvasLayer  # answer_reminder.gd
var state := {
	"phase": PHASE_PLAY,
	"seconds_left": GAME_SECONDS,
	"players": [],  # every player at the start (they can be named)
	"reveal_elapsed": 0.0,
	"odd": -1,
	"base_look": {},
	"odd_look": {},
	"answers": {},  # peer -> named peer
	"points": {},
}

var house: Node3D
var mirror: Node3D  # mirror.gd, in my room
var self_rat: Node3D  # rat_avatar.gd, my own body (mirror only)
var bubble: Node3D  # score_bubble.gd, above my radio
var my_look: Dictionary = {}
var my_answer := -1

# ---------------------------------------------------------------------
# Server-only authoritative data.
# ---------------------------------------------------------------------
var _rng := RandomNumberGenerator.new()
var _draw: Dictionary = {}  # draw_looks()
var _names: Dictionary = {}
var _answers: Dictionary = {}  # peer -> named peer
var _time_left := GAME_SECONDS
var _reveal_elapsed := 0.0
var _phase := PHASE_PLAY
var _points: Dictionary = {}
var _finished := false

# ---------------------------------------------------------------------
# Presentation
# ---------------------------------------------------------------------
var _player: CharacterBody3D
var _clock_label: Label
var _status_label: Label
var _answer_label: Label
var _hint_label: Label
var _reveal_label: Label
var _reveal_sub_label: Label
var _sheet_modal: Control
var _sheet_box: VBoxContainer
var _audio: Array[AudioStreamPlayer] = []
var _state_received_ms := 0
var _last_beep := -1
var _verdict_shown := false
var _bubble_key := ""
var _last_pos := Vector3.INF


func _ready() -> void:
	house = House.new()  # script set before add_child (CLAUDE.md §5)
	house.name = "House"
	house.doors_allowed = false
	add_child(house)
	DecorKit.add_environment(self)
	DecorKit.add_screen_fx(self)
	_build_player()
	house.place_player(_player)
	_build_my_room()
	_build_hud()
	reminder = AnswerReminder.attach(self, live_seconds_left,
		func(): return not is_revealing() and my_answer == -1,
		func(): return "Aucun clown désigné — %s sur la radio" % Controls.key_name("interact"))
	_build_sheet()
	RoundJuice.attach(self, {"seconds_left": live_seconds_left, "clock": _clock_label,
		"reveal": is_revealing, "best": WIN_POINTS,
		"my_points": func(): return int(state["points"].get(multiplayer.get_unique_id(), 0)) if _verdict_shown else null,
		"reason": func(): return "clown démasqué !" if int(state["points"].get(multiplayer.get_unique_id(), 0)) > 0 else "raté, c'était %s" % (_line_name(int(state["odd"])) if int(state["odd"]) != multiplayer.get_unique_id() else "VOUS")})

	_state_received_ms = Time.get_ticks_msec()
	if multiplayer.is_server():
		_rng.randomize()
		var players: Array = NetworkManager.players.keys()
		for peer_id in players:
			_names[peer_id] = str(NetworkManager.players[peer_id].get("name", "Joueur %d" % peer_id))
		_draw = draw_looks(players, _rng)
		_broadcast_state()
		for peer_id in players:
			_send_private(peer_id)
	else:
		_rpc_request_state.rpc_id(1)
	_refresh()


func _process(delta: float) -> void:
	_pose_self_rat(delta)
	_refresh()
	if not multiplayer.is_server() or _finished:
		return
	if _phase == PHASE_PLAY:
		_time_left -= delta
		if _time_left <= 0.0:
			_srv_reveal()
	else:
		_reveal_elapsed += delta
		if _reveal_elapsed >= REVEAL_SECONDS:
			_srv_finish()


# =======================================================================
# The rules — static and pure (tested offline: clown_rules_test.gd)
# =======================================================================

## A random look: one option per costume part.
static func random_look(rng: RandomNumberGenerator) -> Dictionary:
	var look := {}
	for part in RatOutfit.COSTUME_PARTS:
		var options: Array = RatOutfit.COSTUME[part]
		look[part] = options[rng.randi_range(0, options.size() - 1)][0]
	return look


## {"odd": the odd player, "base": everyone else's look, "odd_look": theirs
## (ODD_CHANGES parts with another option), "changed": those parts,
## "looks": peer -> look}. Doesn't touch `players`.
static func draw_looks(players: Array, rng: RandomNumberGenerator) -> Dictionary:
	var base := random_look(rng)
	var parts: Array = RatOutfit.COSTUME_PARTS.duplicate()
	for i in range(parts.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = parts[i]
		parts[i] = parts[j]
		parts[j] = tmp
	var changed: Array = parts.slice(0, ODD_CHANGES)
	var odd_look := base.duplicate()
	for part in changed:
		var others: Array = RatOutfit.COSTUME[part].filter(func(o): return o[0] != base[part])
		odd_look[part] = others[rng.randi_range(0, others.size() - 1)][0]
	var odd: int = players[rng.randi_range(0, players.size() - 1)] if not players.is_empty() else -1
	var looks := {}
	for peer_id in players:
		looks[peer_id] = odd_look.duplicate() if peer_id == odd else base.duplicate()
	return {"odd": odd, "base": base, "odd_look": odd_look, "changed": changed, "looks": looks}


## The parts where two looks differ.
static func differences(a: Dictionary, b: Dictionary) -> Array:
	return RatOutfit.COSTUME_PARTS.filter(func(part): return a.get(part) != b.get(part))


## What a player would say about a look, part by part.
static func describe(look: Dictionary, parts: Array = RatOutfit.COSTUME_PARTS) -> Array:
	var out: Array = []
	for part in parts:
		if look.has(part):
			out.append(RatOutfit.costume_option(part, look[part])[1])
	return out


## peer -> points for every peer of `players`: WIN_POINTS to whoever named
## `odd`, 0 to the others.
static func compute_points(answers: Dictionary, odd: int, players: Array) -> Dictionary:
	var points := {}
	for peer_id in players:
		points[peer_id] = WIN_POINTS if odd != -1 and int(answers.get(peer_id, -1)) == odd else 0
	return points


# =======================================================================
# Server
# =======================================================================

@rpc("any_peer", "call_local", "reliable")
func _rpc_answer(target: int) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender == 0:
		sender = 1
	var players: Array = _draw.get("looks", {}).keys()
	if _phase == PHASE_PLAY and not _finished and players.has(sender) and players.has(target):
		_answers[sender] = target
	_send_private(sender)  # what's kept (unchanged if refused)


func _send_private(peer_id: int) -> void:
	if peer_id == 1 or multiplayer.get_peers().has(peer_id):
		_rpc_private.rpc_id(peer_id, _draw.get("looks", {}).get(peer_id, {}).duplicate(), int(_answers.get(peer_id, -1)))


func _srv_reveal() -> void:
	_time_left = 0.0
	_phase = PHASE_REVEAL  # FIRST: an answer arriving from now on is refused
	_reveal_elapsed = 0.0
	_points = compute_points(_answers, int(_draw["odd"]), _draw["looks"].keys())
	_broadcast_state()


func _srv_finish() -> void:
	_finished = true
	var totals := _points.duplicate()  # includes whoever left
	for peer_id in NetworkManager.players.keys():
		if not totals.has(peer_id):
			totals[peer_id] = 0
	round_finished.emit(totals)
	GameManager.finish_round(totals)


func _state_snapshot() -> Dictionary:
	var revealed := _phase == PHASE_REVEAL
	var players: Array = _draw.get("looks", {}).keys()
	players.sort()
	return {
		"phase": _phase,
		"seconds_left": maxf(_time_left, 0.0),
		"players": players,
		"names": _names.duplicate(),
		"reveal_elapsed": _reveal_elapsed,
		"odd": int(_draw["odd"]) if revealed else -1,
		"base_look": _draw["base"].duplicate() if revealed else {},
		"odd_look": _draw["odd_look"].duplicate() if revealed else {},
		"answers": _answers.duplicate() if revealed else {},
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


# =======================================================================
# Every peer
# =======================================================================

@rpc("authority", "call_local", "reliable")
func _sync_state(new_state: Dictionary) -> void:
	var was_reveal: bool = state["phase"] == PHASE_REVEAL
	state = new_state.duplicate(true)  # call_local: the host's own snapshot
	_state_received_ms = Time.get_ticks_msec()
	if is_revealing() and not was_reveal:
		_play("lock")
		close_sheet()
		# Now everyone may know: the other rats wear their real costumes.
		for peer_id in house.avatars.avatars:
			house.avatars.avatars[peer_id].set_costume(state["odd_look"] if peer_id == int(state["odd"]) else state["base_look"])
	state_changed.emit()
	_redraw_sheet()
	_refresh()


## Mine only: my look and my answer as the server kept it.
@rpc("authority", "call_local", "reliable")
func _rpc_private(look: Dictionary, answer: int) -> void:
	if look != my_look:
		my_look = look.duplicate()
		if self_rat:
			self_rat.set_costume(my_look)
	my_answer = answer
	private_received.emit(my_look, my_answer)
	_redraw_sheet()
	_refresh()


func live_seconds_left() -> float:
	return maxf(float(state["seconds_left"]) - _since_state(), 0.0)


func live_reveal_elapsed() -> float:
	return float(state["reveal_elapsed"]) + _since_state()


func _since_state() -> float:
	return (Time.get_ticks_msec() - _state_received_ms) / 1000.0 * Engine.time_scale


func is_revealing() -> bool:
	return state["phase"] == PHASE_REVEAL


func choose(target: int) -> void:
	if is_revealing() or live_seconds_left() <= 0.0:
		return
	my_answer = target  # shown at once; the server's ack follows
	_redraw_sheet()
	_rpc_answer.rpc_id(1, target)


# =======================================================================
# Scene construction
# =======================================================================

func _build_player() -> void:
	_player = CharacterBody3D.new()
	_player.name = "Player"
	# Script, properties and children BEFORE add_child() (CLAUDE.md §5).
	_player.set_script(load("res://scripts/player_look.gd"))
	_player.interaction_handler = self  # the radio (+ its sheet)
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
	camera.cull_mask &= ~SELF_LAYER  # my own rat: only in the mirror
	head.add_child(camera)

	add_child(_player)


## In MY room only (the others are never seen: doors locked): the mirror,
## my own rat for it, the radio and its bubble.
func _build_my_room() -> void:
	var n: int = house.local_room()
	var room: Node3D = house.room_nodes[n]
	var camera: Camera3D = _player.get_node("Head/Camera3D")

	mirror = Node3D.new()
	mirror.name = "Mirror"
	mirror.set_script(Mirror)
	mirror.size = MIRROR_SIZE
	mirror.viewer = camera
	mirror.cull_mask = House.zone_bit(n) | SELF_LAYER
	mirror.position = MIRROR_POSITION
	mirror.rotation.y = PI  # facing into the room (-z, room-local)
	room.add_child(mirror)
	house.assign_zone(mirror.get_node("Frame"), n)
	house.assign_zone(mirror.get_node("LampFixture"), n)
	# The room's lights also light my own rat.
	for light in room.find_children("*", "Light3D", true, false):
		light.light_cull_mask |= SELF_LAYER

	self_rat = RatAvatar.new()  # script set before add_child (CLAUDE.md §5)
	self_rat.name = "SelfRat"
	self_rat.peer_id = multiplayer.get_unique_id()
	self_rat.house = house
	self_rat.mirror_layer = SELF_LAYER
	self_rat.dress_as(self_rat.peer_id)
	self_rat.transform = _player.transform
	add_child(self_rat)
	if not my_look.is_empty():
		self_rat.set_costume(my_look)

	var radio: Dictionary = DecorProps.radio(room, RADIO_POSITION, 0.0, "interactable_radio")
	house.assign_zone(radio["prop"], n)
	radio["grille"].emission_energy_multiplier = 0.25

	bubble = Node3D.new()
	bubble.name = "ClownBubble"
	bubble.set_script(load("res://scripts/score_bubble.gd"))
	bubble.width_m = BUBBLE_WIDTH_M
	bubble.position = BUBBLE_POSITION
	room.add_child(bubble)
	house.assign_zone(bubble, n)


## My own rat follows me (for the mirror), no network.
func _pose_self_rat(delta: float) -> void:
	if self_rat == null or not is_instance_valid(_player):
		return
	var pos := _player.global_position
	var speed := 0.0
	if _last_pos != Vector3.INF and delta > 0.0:
		speed = Vector2(pos.x - _last_pos.x, pos.z - _last_pos.z).length() / delta
		if speed > 12.0:
			speed = 0.0
	_last_pos = pos
	self_rat.show_local(pos, _player.rotation.y, _player.head.rotation.x, speed)


func _build_hud() -> void:
	var hud := CanvasLayer.new()
	add_child(hud)
	var band := PanelContainer.new()
	band.set_anchors_preset(Control.PRESET_CENTER_TOP)
	band.offset_top = 12
	band.grow_horizontal = Control.GROW_DIRECTION_BOTH
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	band.add_theme_stylebox_override("panel", UiStyle.band_box(UiStyle.GOLD))
	hud.add_child(band)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", -8)
	band.add_child(box)
	_clock_label = UiStyle.hud_label(60)
	box.add_child(_clock_label)
	_status_label = UiStyle.hud_label(26, UiStyle.TEXT_DIM)
	box.add_child(_status_label)

	var corner := VBoxContainer.new()
	corner.position = Vector2(20, 14)
	corner.add_theme_constant_override("separation", -4)
	corner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(corner)
	_answer_label = UiStyle.hud_label(28, UiStyle.GOLD)
	_answer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	corner.add_child(_answer_label)
	_hint_label = UiStyle.hud_label(24, UiStyle.TEXT_DIM)
	_hint_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_hint_label.offset_top = -130
	_hint_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	hud.add_child(_hint_label)

	var reveal_box := VBoxContainer.new()
	reveal_box.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	reveal_box.offset_top = -190
	reveal_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	reveal_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	reveal_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(reveal_box)
	_reveal_label = UiStyle.hud_label(50)
	reveal_box.add_child(_reveal_label)
	_reveal_sub_label = UiStyle.hud_label(28)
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
# The answer sheet (modal: player_look.gd asks is_modal_open())
# =======================================================================

func _build_sheet() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 6
	add_child(layer)
	_sheet_modal = CenterContainer.new()
	_sheet_modal.set_anchors_preset(Control.PRESET_FULL_RECT)
	_sheet_modal.theme = UiStyle.theme()
	_sheet_modal.mouse_filter = Control.MOUSE_FILTER_STOP  # modal (CLAUDE.md §5)
	_sheet_modal.visible = false
	layer.add_child(_sheet_modal)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiStyle.panel_box(UiStyle.GOLD, Color(UiStyle.PANEL, 0.97), 26))
	panel.custom_minimum_size = Vector2(560, 0)
	_sheet_modal.add_child(panel)
	_sheet_box = VBoxContainer.new()
	_sheet_box.add_theme_constant_override("separation", 8)
	panel.add_child(_sheet_box)


func is_modal_open() -> bool:
	return _sheet_modal != null and _sheet_modal.visible


func open_sheet() -> void:
	if is_revealing():
		return
	if not _sheet_modal.visible:
		AudioManager.play("ui_open")
	_sheet_modal.visible = true
	Juice.open_window(_sheet_modal)
	_redraw_sheet()


func close_sheet() -> void:
	if _sheet_modal == null or not _sheet_modal.visible:
		return
	AudioManager.play("ui_close")
	_sheet_modal.visible = false


func _input(event: InputEvent) -> void:
	if is_modal_open() and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		close_sheet()
		get_viewport().set_input_as_handled()


func _redraw_sheet() -> void:
	if _sheet_box == null or not is_modal_open():
		return
	for c in _sheet_box.get_children():
		_sheet_box.remove_child(c)
		c.queue_free()
	_sheet_box.add_child(UiStyle.title("LE CLOWN DIFFÉRENT", UiStyle.GOLD, 40))
	_sheet_box.add_child(UiStyle.body("Qui n'est pas habillé comme les autres ?", UiStyle.TEXT_DIM))
	_sheet_box.add_child(HSeparator.new())
	var me := multiplayer.get_unique_id()
	for peer_id in state["players"]:
		var chosen := int(peer_id) == my_answer
		var label := _line_name(int(peer_id)) + (" (vous)" if int(peer_id) == me else "")
		var b := Button.new()
		b.name = "Pick_%d" % peer_id
		b.text = ("> " if chosen else "") + label
		b.custom_minimum_size = Vector2(0, 40)
		b.focus_mode = Control.FOCUS_NONE
		UiStyle.style_button(b, UiStyle.GOLD if chosen else UiStyle.TEXT_DIM)
		b.pressed.connect(func(): choose(int(peer_id)))
		_sheet_box.add_child(b)
	_sheet_box.add_child(HSeparator.new())
	_sheet_box.add_child(UiStyle.body("Modifiable jusqu'à 0:00 — trouvé : +%d" % WIN_POINTS, UiStyle.TEXT_DIM))
	var close := Button.new()
	close.text = "FERMER [Échap]"
	close.custom_minimum_size = Vector2(160, 40)
	close.focus_mode = Control.FOCUS_NONE
	UiStyle.style_button(close, UiStyle.ACCENT)
	close.pressed.connect(close_sheet)
	_sheet_box.add_child(close)


func get_interaction_prompt(target: Node) -> String:
	if not target.is_in_group("interactable_radio"):
		return ""
	if is_revealing() or live_seconds_left() <= 0.0:
		return "Réponses verrouillées"
	return "Appuyez sur E pour désigner le clown différent"


func interact(target: Node) -> void:
	if target.is_in_group("interactable_radio"):
		open_sheet()


# =======================================================================
# Every frame: HUD, bubble, sounds
# =======================================================================

func _refresh() -> void:
	if _clock_label == null:
		return
	var left := live_seconds_left()
	var shown := ceili(left)
	_clock_label.text = "%d:%02d" % [shown / 60, shown % 60]
	var in_final := not is_revealing() and shown <= FINAL_COUNTDOWN and left > 0.0
	_clock_label.add_theme_color_override("font_color", UiStyle.DANGER if in_final or is_revealing() else UiStyle.TEXT)
	if in_final and shown != _last_beep:
		_last_beep = shown
		_play("tick")

	var answer := "?" if my_answer == -1 else _line_name(my_answer)
	if is_revealing():
		_status_label.text = "Réponses verrouillées — qui était le clown différent ?"
		_answer_label.text = "Votre réponse : %s" % answer
		_hint_label.text = ""
		_refresh_reveal()
		return
	_status_label.text = "Le clown — appelez les autres, faites-vous décrire"
	_answer_label.text = "Votre réponse : %s" % answer
	_hint_label.text = Controls.fill("Votre tenue : le miroir, derrière vous — {interact} sur la radio : répondre")
	_reveal_label.text = ""
	_reveal_sub_label.text = ""
	_set_bubble_lines(["QUI EST LE CLOWN", "DIFFÉRENT ?", "", "Votre réponse :", answer, "", "Trouvé : +%d" % WIN_POINTS])


func _refresh_reveal() -> void:
	var odd := int(state["odd"])
	var t := live_reveal_elapsed()
	var me := multiplayer.get_unique_id()
	if t < REVEAL_INTRO_SECONDS:
		_reveal_label.text = "Et le clown différent est..."
		_reveal_label.add_theme_color_override("font_color", UiStyle.TEXT)
		_reveal_sub_label.text = ""
		_set_bubble_lines(["LE CLOWN DIFFÉRENT", "EST...", "", "?"])
		return
	var mine := int(state["points"].get(me, 0))
	if not _verdict_shown:
		_verdict_shown = true
		_play("win" if mine > 0 else "lose")
	var diff := differences(state["base_look"], state["odd_look"])
	var name := _line_name(odd) if odd != me else "VOUS"
	_reveal_label.text = "LE CLOWN DIFFÉRENT : %s" % name.to_upper()
	_reveal_label.add_theme_color_override("font_color", UiStyle.GOLD)
	_reveal_sub_label.text = "Vous : +%d (trouvé)" % GameManager.shown(mine) if mine > 0 else "Vous : 0"
	_reveal_sub_label.add_theme_color_override("font_color", UiStyle.OK if mine > 0 else UiStyle.TEXT)
	var lines: Array = ["LE CLOWN DIFFÉRENT", _line_name(odd).to_upper(), ""]
	lines.append_array(describe(state["odd_look"], diff))
	lines.append("(les autres : %s)" % ", ".join(describe(state["base_look"], diff)))
	var finders: Array = []
	for peer_id in state["points"]:
		if int(state["points"][peer_id]) > 0:
			finders.append(_line_name(int(peer_id)))
	lines.append("")
	lines.append("Trouvé par : %s" % (", ".join(finders) if not finders.is_empty() else "personne"))
	_set_bubble_lines(lines)


func _set_bubble_lines(lines: Array) -> void:
	var key := "\n".join(lines)
	if key == _bubble_key or bubble == null:
		return
	_bubble_key = key
	bubble.set_lines(lines)


## A player's name (from the server's list: kept for leavers).
func _line_name(peer_id: int) -> String:
	var names: Dictionary = state.get("names", {})
	if names.has(peer_id):
		return str(names[peer_id])
	var info: Dictionary = NetworkManager.players.get(peer_id, {})
	return str(info.get("name", "Joueur %d" % peer_id))


# =======================================================================
# Dev tools
# =======================================================================

## perf_scenes.gd: the worst case is the mirror drawing the room again,
## looked at from close up.
func dev_play_show() -> void:
	var t := House.room_transform(house.local_room())
	_player.global_position = t * Vector3(0.2, 0, 1.5)
	_player.rotation.y = t.basis.get_euler().y + PI
	if my_look.is_empty():
		_rpc_private(random_look(_rng), -1)
