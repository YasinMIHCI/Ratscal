extends Node3D
## "On fait la paire" (Game_G) — find your other half. Owner's rules
## (2026-10-17):
##
##   - Everyone stays shut in their own room (the house, doors locked).
##   - E on the radio in the middle of your room: put ONE other player's
##     name on it, changeable until the end of the round.
##   - Points only for a MUTUAL choice: A named B and B named A -> both
##     +POINTS (2). A named B but B named C and C named B: A gets nothing,
##     B and C get 2 each.
##   - One round, GAME_SECONDS (2:30). The phone is the game: agree on a
##     pair... or promise it to several people.
##
## Server authority (CLAUDE.md §5):
##   client  E on the radio -> the sheet -> _rpc_choose(peer) (any_peer,
##           call_local); the server keeps it while playing, if both are
##           players of the game and it isn't yourself; acknowledged to
##           the sender only (_rpc_private): nobody sees anyone else's
##           choice before 0:00.
##   server  at 0:00: phase "reveal" FIRST (later choices refused),
##           compute_points() (static, pure), broadcast once WITH every
##           choice; REVEAL_SECONDS later finish_round() ONCE.

signal state_changed
## Emitted once, right before the one GameManager.finish_round() call (tests).
signal round_finished(totals: Dictionary)
## My choice as the server kept it (tests).
signal choice_saved(choice: int)

const GAME_SECONDS := 150.0
const FINAL_COUNTDOWN := 10
const POINTS := 2
const REVEAL_INTRO_SECONDS := 1.5  # "Choix verrouillés"
const REVEAL_STEP_SECONDS := 0.8  # per player's choice
const VERDICT_SECONDS := 4.5

const PHASE_PLAY := "play"
const PHASE_REVEAL := "reveal"

## Room-local: the radio and its bubble, in the middle of my room.
const RADIO_POSITION := Vector3(0, 0, -0.55)
const BUBBLE_POSITION := Vector3(0, 1.9, -0.6)
const BUBBLE_WIDTH_M := 2.1

const DecorKit := preload("res://scripts/decor/decor_kit.gd")
const DecorProps := preload("res://scripts/decor/decor_props.gd")
const UiStyle := preload("res://scripts/ui_style.gd")
const RoundJuice := preload("res://scripts/round_juice.gd")
const House := preload("res://scripts/house/house.gd")

const SOUNDS := {
	"tick": preload("res://assets/sounds/tick_004.ogg"),
	"lock": preload("res://assets/sounds/metalLatch.ogg"),
	"step": preload("res://assets/sounds/metalClick.ogg"),
	"win": preload("res://assets/sounds/threeTone2.ogg"),
	"lose": preload("res://assets/sounds/bong_001.ogg"),
}

## Read-only server-synced mirror. Durations, not timestamps. The choices
## only from 0:00 on.
const AnswerReminder := preload("res://scripts/answer_reminder.gd")
var reminder: CanvasLayer  # answer_reminder.gd
var state := {
	"phase": PHASE_PLAY,
	"seconds_left": GAME_SECONDS,
	"players": [],  # every player at the start (they can be named)
	"names": {},
	"reveal_elapsed": 0.0,
	"choices": {},  # peer -> chosen peer, from 0:00 on
	"points": {},
}

var house: Node3D
var bubble: Node3D  # score_bubble.gd, above my radio
var my_choice := -1

# ---------------------------------------------------------------------
# Server-only authoritative data.
# ---------------------------------------------------------------------
var _players: Array = []
var _names: Dictionary = {}
var _choices: Dictionary = {}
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
var _choice_label: Label
var _hint_label: Label
var _reveal_label: Label
var _reveal_sub_label: Label
var _sheet_modal: Control
var _sheet_box: VBoxContainer
var _audio: Array[AudioStreamPlayer] = []
var _state_received_ms := 0
var _last_beep := -1
var _shown_steps := -1
var _verdict_shown := false
var _bubble_key := ""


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
		func(): return not is_revealing() and my_choice == -1,
		func(): return "Vous n'avez choisi personne — %s sur la radio" % Controls.key_name("interact"))
	_build_sheet()
	RoundJuice.attach(self, {"seconds_left": live_seconds_left, "clock": _clock_label,
		"reveal": is_revealing,
		"my_points": func(): return int(state["points"].get(multiplayer.get_unique_id(), 0)) if verdict_reached() else null,
		"reason": func(): return "la paire avec %s" % _name_of(my_choice) if int(state["points"].get(multiplayer.get_unique_id(), 0)) > 0 else ("%s vous a laissé tomber" % _name_of(my_choice) if my_choice != -1 else "personne choisi")})

	_state_received_ms = Time.get_ticks_msec()
	if multiplayer.is_server():
		_players = NetworkManager.players.keys()
		_players.sort()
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
			_srv_reveal()
	else:
		_reveal_elapsed += delta
		if _reveal_elapsed >= reveal_seconds(_players.size()):
			_srv_finish()


# =======================================================================
# The rule — static and pure (tested offline: pair_rules_test.gd)
# =======================================================================

## The mutual pairs of `choices` (peer -> chosen peer), each [a, b] with
## a < b, sorted. Someone choosing themselves never counts.
static func mutual_pairs(choices: Dictionary) -> Array:
	var pairs: Array = []
	for a in choices:
		var b := int(choices[a])
		if int(a) < b and int(choices.get(b, -1)) == int(a):
			pairs.append([int(a), b])
	pairs.sort_custom(func(x, y): return x[0] < y[0])
	return pairs


## peer -> points for every peer of `players`: POINTS to both members of a
## mutual pair, 0 to everyone else (a choice that isn't returned: nothing).
static func compute_points(choices: Dictionary, players: Array) -> Dictionary:
	var points := {}
	for peer_id in players:
		points[peer_id] = 0
	for pair in mutual_pairs(choices):
		for peer_id in pair:
			points[peer_id] = POINTS
	return points


## The whole end with `players` players: lock, each choice, the verdict.
static func reveal_seconds(players: int) -> float:
	return REVEAL_INTRO_SECONDS + players * REVEAL_STEP_SECONDS + VERDICT_SECONDS


# =======================================================================
# Server
# =======================================================================

@rpc("any_peer", "call_local", "reliable")
func _rpc_choose(target: int) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender == 0:
		sender = 1
	if _phase == PHASE_PLAY and not _finished and _players.has(sender) and _players.has(target) and target != sender:
		_choices[sender] = target
	_send_private(sender)  # what's kept (unchanged if refused)


func _send_private(peer_id: int) -> void:
	if peer_id == 1 or multiplayer.get_peers().has(peer_id):
		_rpc_private.rpc_id(peer_id, int(_choices.get(peer_id, -1)))


func _srv_reveal() -> void:
	_time_left = 0.0
	_phase = PHASE_REVEAL  # FIRST: a choice arriving from now on is refused
	_reveal_elapsed = 0.0
	_points = compute_points(_choices, _players)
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
	return {
		"phase": _phase,
		"seconds_left": maxf(_time_left, 0.0),
		"players": _players.duplicate(),
		"names": _names.duplicate(),
		"reveal_elapsed": _reveal_elapsed,
		"choices": _choices.duplicate() if revealed else {},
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
	state_changed.emit()
	_redraw_sheet()
	_refresh()


## Mine only: my choice as the server kept it.
@rpc("authority", "call_local", "reliable")
func _rpc_private(choice: int) -> void:
	my_choice = choice
	choice_saved.emit(choice)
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
	if is_revealing() or live_seconds_left() <= 0.0 or target == multiplayer.get_unique_id():
		return
	my_choice = target  # shown at once; the server's ack follows
	_redraw_sheet()
	_rpc_choose.rpc_id(1, target)


## Choices shown so far during the reveal (in player order).
func shown_steps() -> int:
	var t := live_reveal_elapsed() - REVEAL_INTRO_SECONDS
	if t < 0.0:
		return 0
	return mini(floori(t / REVEAL_STEP_SECONDS) + 1, state["players"].size())


func verdict_reached() -> bool:
	return live_reveal_elapsed() >= REVEAL_INTRO_SECONDS + state["players"].size() * REVEAL_STEP_SECONDS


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
	head.add_child(camera)

	add_child(_player)


## In MY room only (the others are never seen: doors locked).
func _build_my_room() -> void:
	var n: int = house.local_room()
	var room: Node3D = house.room_nodes[n]
	var radio: Dictionary = DecorProps.radio(room, RADIO_POSITION, 0.0, "interactable_radio")
	house.assign_zone(radio["prop"], n)
	radio["grille"].emission_energy_multiplier = 0.25
	bubble = Node3D.new()
	bubble.name = "PairBubble"
	bubble.set_script(load("res://scripts/score_bubble.gd"))
	bubble.width_m = BUBBLE_WIDTH_M
	bubble.position = BUBBLE_POSITION
	room.add_child(bubble)
	house.assign_zone(bubble, n)


func _build_hud() -> void:
	var hud := CanvasLayer.new()
	add_child(hud)
	var band := PanelContainer.new()
	band.set_anchors_preset(Control.PRESET_CENTER_TOP)
	band.offset_top = 12
	band.grow_horizontal = Control.GROW_DIRECTION_BOTH
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	band.add_theme_stylebox_override("panel", UiStyle.band_box(UiStyle.OK))
	hud.add_child(band)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", -8)
	band.add_child(box)
	_clock_label = UiStyle.hud_label(60)
	box.add_child(_clock_label)
	_status_label = UiStyle.hud_label(26, UiStyle.TEXT_DIM)
	box.add_child(_status_label)

	_choice_label = UiStyle.hud_label(28, UiStyle.GOLD)
	_choice_label.position = Vector2(20, 14)
	_choice_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	hud.add_child(_choice_label)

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
# The choice sheet (modal: player_look.gd asks is_modal_open())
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
	panel.add_theme_stylebox_override("panel", UiStyle.panel_box(UiStyle.OK, Color(UiStyle.PANEL, 0.97), 26))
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
	_sheet_box.add_child(UiStyle.title("VOTRE PAIRE", UiStyle.OK, 40))
	_sheet_box.add_child(UiStyle.body("Avec qui faites-vous la paire ? (+%d si c'est réciproque)" % POINTS, UiStyle.TEXT_DIM))
	_sheet_box.add_child(HSeparator.new())
	var me := multiplayer.get_unique_id()
	for peer_id in state["players"]:
		if int(peer_id) == me:
			continue
		var chosen := int(peer_id) == my_choice
		var b := Button.new()
		b.name = "Pick_%d" % peer_id
		b.text = ("> " if chosen else "") + _name_of(int(peer_id))
		b.custom_minimum_size = Vector2(0, 40)
		b.focus_mode = Control.FOCUS_NONE
		UiStyle.style_button(b, UiStyle.OK if chosen else UiStyle.TEXT_DIM)
		b.pressed.connect(func(): choose(int(peer_id)))
		_sheet_box.add_child(b)
	_sheet_box.add_child(HSeparator.new())
	_sheet_box.add_child(UiStyle.body("Modifiable jusqu'à 0:00", UiStyle.TEXT_DIM))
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
		return "Choix verrouillés"
	return "Appuyez sur E pour choisir votre paire"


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
	var choice := "?" if my_choice == -1 else _name_of(my_choice)
	_choice_label.text = "Votre paire : %s" % choice
	if is_revealing():
		_status_label.text = "Choix verrouillés — qui a fait la paire ?"
		_hint_label.text = ""
		_refresh_reveal()
		return
	_status_label.text = "On fait la paire — mettez-vous d'accord au téléphone"
	_hint_label.text = Controls.fill("{interact} sur la radio : choisir votre paire")
	_reveal_label.text = ""
	_reveal_sub_label.text = ""
	_set_bubble_lines(["ON FAIT LA PAIRE ?", "", "Votre choix :", choice, "", "Choix réciproque : +%d chacun" % POINTS])


func _refresh_reveal() -> void:
	var players: Array = state["players"]
	var choices: Dictionary = state["choices"]
	var steps := shown_steps()
	if steps != _shown_steps:
		if steps > _shown_steps and steps > 0:
			_play("step")
			Juice.punch(_reveal_label, 0.25)
		_shown_steps = steps
	var verdict := verdict_reached()
	var me := multiplayer.get_unique_id()
	var mine := int(state["points"].get(me, 0))
	if verdict and not _verdict_shown:
		_verdict_shown = true
		_play("win" if mine > 0 else "lose")
	var pairs := mutual_pairs(choices)
	var lines: Array = ["LES CHOIX"]
	for i in steps:
		var a := int(players[i])
		var b := int(choices.get(a, -1))
		var line := "%s -> %s" % [_name_of(a).left(14), _name_of(b).left(14) if b != -1 else "personne"]
		if verdict and int(state["points"].get(a, 0)) > 0:
			line += "  +%d" % GameManager.shown(POINTS)
		lines.append(line)
	if verdict:
		lines.append("")
		if pairs.is_empty():
			lines.append("Aucune paire")
		for pair in pairs:
			lines.append("PAIRE : %s + %s" % [_name_of(pair[0]), _name_of(pair[1])])
	_set_bubble_lines(lines)
	if not verdict:
		_reveal_label.text = "Choix verrouillés" if steps == 0 else "%d / %d choix" % [steps, players.size()]
		_reveal_label.add_theme_color_override("font_color", UiStyle.TEXT)
		_reveal_sub_label.text = ""
		return
	_reveal_label.text = "%d PAIRE%s" % [pairs.size(), "S" if pairs.size() > 1 else ""] if not pairs.is_empty() else "AUCUNE PAIRE"
	_reveal_label.add_theme_color_override("font_color", UiStyle.OK if not pairs.is_empty() else UiStyle.TEXT)
	if mine > 0:
		_reveal_sub_label.text = "Vous : +%d (paire avec %s)" % [GameManager.shown(mine), _name_of(int(choices.get(me, -1)))]
	elif my_choice != -1:
		_reveal_sub_label.text = "Vous : 0 (%s a choisi %s)" % [_name_of(my_choice), _name_of(int(choices.get(my_choice, -1))) if choices.has(my_choice) else "personne"]
	else:
		_reveal_sub_label.text = "Vous : 0 (aucun choix)"
	_reveal_sub_label.add_theme_color_override("font_color", UiStyle.OK if mine > 0 else UiStyle.TEXT)


func _set_bubble_lines(lines: Array) -> void:
	var key := "\n".join(lines)
	if key == _bubble_key or bubble == null:
		return
	_bubble_key = key
	bubble.set_lines(lines)


## A player's name (from the server's list: kept for leavers).
func _name_of(peer_id: int) -> String:
	var names: Dictionary = state.get("names", {})
	if names.has(peer_id):
		return str(names[peer_id])
	var info: Dictionary = NetworkManager.players.get(peer_id, {})
	return str(info.get("name", "Joueur %d" % peer_id))


## perf_scenes.gd: nothing heavier than the room itself; look at the bubble.
func dev_play_show() -> void:
	var t := House.room_transform(house.local_room())
	_player.global_position = t * Vector3(0.2, 0, 1.4)
