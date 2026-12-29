extends Node3D
## "Le nombre du milieu" (Game_H) — closest to the average wins. Owner's
## rules (2026-10-17):
##
##   - Everyone stays shut in their own room (the house, doors locked).
##   - E on the radio in the middle of your room: put a NUMBER on it,
##     between MIN_NUMBER and MAX_NUMBER (-100..100, owner 2026-10-19 — it
##     was "aucune limite" until then), negative and decimals accepted,
##     changeable until the end.
##   - One round, GAME_SECONDS (2:30). At 0:00 the average of every number
##     given is computed; the player(s) closest to it win POINTS (3) — a
##     tie: all of them. Owner's example (before the limit): 1, 70, 80,
##     1000 -> average 287.75 -> 80 wins. No number: not in the average, no
##     points.
##   - The phone is the game: agree on numbers, or bluff.
##
## Server authority (CLAUDE.md §5):
##   client  E on the radio -> the sheet (a text field) -> parse_number()
##           -> _rpc_submit(value) (any_peer, call_local); the server keeps
##           it while playing if it's a finite number of the game's
##           players; acknowledged to the sender ONLY (_rpc_private):
##           nobody sees anyone else's number before 0:00.
##   server  at 0:00: phase "reveal" FIRST (later numbers refused),
##           compute_points() (static, pure), broadcast once WITH every
##           number and the average; reveal_seconds() later finish_round()
##           ONCE.

signal state_changed
## Emitted once, right before the one GameManager.finish_round() call (tests).
signal round_finished(totals: Dictionary)
## My number as the server kept it (tests): `has` false = none.
signal number_saved(has: bool, value: float)

const GAME_SECONDS := 150.0
const FINAL_COUNTDOWN := 10
const POINTS := 3
const MIN_NUMBER := -100.0
const MAX_NUMBER := 100.0
const MAX_DIGITS := 12  # "-100" plus a few decimals
const REVEAL_INTRO_SECONDS := 1.5
const REVEAL_STEP_SECONDS := 0.8  # per number
const VERDICT_SECONDS := 5.0

const PHASE_PLAY := "play"
const PHASE_REVEAL := "reveal"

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

## Read-only server-synced mirror. Durations, not timestamps. The numbers
## only from 0:00 on.
const AnswerReminder := preload("res://scripts/answer_reminder.gd")
var reminder: CanvasLayer  # answer_reminder.gd
var state := {
	"phase": PHASE_PLAY,
	"seconds_left": GAME_SECONDS,
	"players": [],
	"names": {},
	"reveal_elapsed": 0.0,
	"numbers": {},  # peer -> float, from 0:00 on
	"average": 0.0,
	"points": {},
}

var house: Node3D
var bubble: Node3D
var has_number := false
var my_number := 0.0

# ---------------------------------------------------------------------
# Server-only authoritative data.
# ---------------------------------------------------------------------
var _players: Array = []
var _names: Dictionary = {}
var _numbers: Dictionary = {}  # peer -> float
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
var _number_label: Label
var _hint_label: Label
var _reveal_label: Label
var _reveal_sub_label: Label
var _sheet_modal: Control
var _field: LineEdit
var _sheet_error: Label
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
		func(): return not is_revealing() and not has_number,
		func(): return "Vous n'avez donné aucun nombre — %s sur la radio" % Controls.key_name("interact"))
	_build_sheet()
	RoundJuice.attach(self, {"seconds_left": live_seconds_left, "clock": _clock_label,
		"reveal": is_revealing, "best": POINTS,
		"my_points": func(): return int(state["points"].get(multiplayer.get_unique_id(), 0)) if verdict_reached() else null,
		"reason": func(): return "moyenne : %s — vous : %s" % [format_number(float(state["average"])), format_number(my_number)] if has_number else "aucun nombre donné"})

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
		if _reveal_elapsed >= reveal_seconds(_numbers.size()):
			_srv_finish()


# =======================================================================
# The rules — static and pure (tested offline: middle_rules_test.gd)
# =======================================================================

## What the player typed -> {"ok": bool, "value": float, "error": String}.
## Digits with an optional sign and ONE decimal separator ("," or "."),
## spaces ignored, up to MAX_DIGITS digits, from MIN_NUMBER to MAX_NUMBER:
## "-12", "3,5", "100".
static func parse_number(text: String) -> Dictionary:
	var t := text.strip_edges().replace(" ", "").replace(",", ".")
	var digits := 0
	var dots := 0
	for i in t.length():
		var ch := t[i]
		if ch >= "0" and ch <= "9":
			digits += 1
		elif ch == ".":
			dots += 1
		elif (ch == "-" or ch == "+") and i == 0:
			pass
		else:
			return {"ok": false, "value": 0.0, "error": "Ce n'est pas un nombre"}
	if digits == 0 or dots > 1:
		return {"ok": false, "value": 0.0, "error": "Ce n'est pas un nombre"}
	var value := t.to_float()
	if digits > MAX_DIGITS:
		return {"ok": false, "value": 0.0, "error": "Trop de chiffres"}
	if not in_range(value):
		return {"ok": false, "value": 0.0, "error": range_text()}
	return {"ok": true, "value": value, "error": ""}


static func in_range(value: float) -> bool:
	return not is_nan(value) and value >= MIN_NUMBER and value <= MAX_NUMBER


static func range_text() -> String:
	return "Entre %d et %d" % [int(MIN_NUMBER), int(MAX_NUMBER)]


static func average(numbers: Dictionary) -> float:
	if numbers.is_empty():
		return 0.0
	# Each term divided first: no overflow with numbers near the double's limit.
	var avg := 0.0
	for v in numbers.values():
		avg += float(v) / numbers.size()
	return avg


## The peers whose number is closest to the average (several on a tie,
## none without numbers), sorted.
static func winners(numbers: Dictionary) -> Array:
	if numbers.is_empty():
		return []
	var avg := average(numbers)
	var best := INF
	for v in numbers.values():
		best = minf(best, absf(float(v) - avg))
	# "Equally close" up to the double's rounding on huge numbers.
	var tolerance := maxf(absf(avg), 1.0) * 1e-12
	var out: Array = []
	for peer_id in numbers:
		if absf(float(numbers[peer_id]) - avg) <= best + tolerance:
			out.append(peer_id)
	out.sort()
	return out


## peer -> points for every peer of `players`: POINTS to the winners, 0 to
## everyone else (no number: 0).
static func compute_points(numbers: Dictionary, players: Array) -> Dictionary:
	var points := {}
	for peer_id in players:
		points[peer_id] = 0
	for peer_id in winners(numbers):
		points[peer_id] = POINTS
	return points


## How a number is shown: whole numbers without decimals, decimals with a
## comma (French), huge ones in scientific notation.
static func format_number(v: float) -> String:
	if absf(v) >= 1e15:
		return ("%.4e" % v).replace(".", ",")
	if is_equal_approx(v, roundf(v)):
		return str(int(roundf(v)))
	var s := ("%.4f" % v).rstrip("0").rstrip(".")
	return s.replace(".", ",")


static func reveal_seconds(numbers: int) -> float:
	return REVEAL_INTRO_SECONDS + numbers * REVEAL_STEP_SECONDS + VERDICT_SECONDS


# =======================================================================
# Server
# =======================================================================

@rpc("any_peer", "call_local", "reliable")
func _rpc_submit(value: float) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender == 0:
		sender = 1
	if _phase == PHASE_PLAY and not _finished and _players.has(sender) and in_range(value):
		_numbers[sender] = value
	_send_private(sender)  # what's kept (unchanged if refused)


func _send_private(peer_id: int) -> void:
	if peer_id == 1 or multiplayer.get_peers().has(peer_id):
		_rpc_private.rpc_id(peer_id, _numbers.has(peer_id), float(_numbers.get(peer_id, 0.0)))


func _srv_reveal() -> void:
	_time_left = 0.0
	_phase = PHASE_REVEAL  # FIRST: a number arriving from now on is refused
	_reveal_elapsed = 0.0
	_points = compute_points(_numbers, _players)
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
	var revealed := _phase == PHASE_REVEAL
	return {
		"phase": _phase,
		"seconds_left": maxf(_time_left, 0.0),
		"players": _players.duplicate(),
		"names": _names.duplicate(),
		"reveal_elapsed": _reveal_elapsed,
		"numbers": _numbers.duplicate() if revealed else {},
		"average": average(_numbers) if revealed else 0.0,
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
	_refresh()


@rpc("authority", "call_local", "reliable")
func _rpc_private(has: bool, value: float) -> void:
	has_number = has
	my_number = value
	number_saved.emit(has, value)
	_refresh()


func live_seconds_left() -> float:
	return maxf(float(state["seconds_left"]) - _since_state(), 0.0)


func live_reveal_elapsed() -> float:
	return float(state["reveal_elapsed"]) + _since_state()


func _since_state() -> float:
	return (Time.get_ticks_msec() - _state_received_ms) / 1000.0 * Engine.time_scale


func is_revealing() -> bool:
	return state["phase"] == PHASE_REVEAL


## The text field's content -> the server (false: not a number).
func submit_text(text: String) -> bool:
	var parsed := parse_number(text)
	if not parsed["ok"] or is_revealing() or live_seconds_left() <= 0.0:
		return false
	has_number = true
	my_number = parsed["value"]  # shown at once; the server's ack follows
	_rpc_submit.rpc_id(1, my_number)
	return true


## The numbers in the order they're revealed (by player).
func revealed_order() -> Array:
	return state["players"].filter(func(p): return state["numbers"].has(p))


func shown_steps() -> int:
	var t := live_reveal_elapsed() - REVEAL_INTRO_SECONDS
	if t < 0.0:
		return 0
	return mini(floori(t / REVEAL_STEP_SECONDS) + 1, revealed_order().size())


func verdict_reached() -> bool:
	return live_reveal_elapsed() >= REVEAL_INTRO_SECONDS + revealed_order().size() * REVEAL_STEP_SECONDS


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


func _build_my_room() -> void:
	var n: int = house.local_room()
	var room: Node3D = house.room_nodes[n]
	var radio: Dictionary = DecorProps.radio(room, RADIO_POSITION, 0.0, "interactable_radio")
	house.assign_zone(radio["prop"], n)
	radio["grille"].emission_energy_multiplier = 0.25
	bubble = Node3D.new()
	bubble.name = "MiddleBubble"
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
	band.add_theme_stylebox_override("panel", UiStyle.band_box(UiStyle.TEAL))
	hud.add_child(band)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", -8)
	band.add_child(box)
	_clock_label = UiStyle.hud_label(60)
	box.add_child(_clock_label)
	_status_label = UiStyle.hud_label(26, UiStyle.TEXT_DIM)
	box.add_child(_status_label)

	_number_label = UiStyle.hud_label(28, UiStyle.GOLD)
	_number_label.position = Vector2(20, 14)
	_number_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	hud.add_child(_number_label)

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
# The number sheet (modal: player_look.gd asks is_modal_open())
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
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)
	box.add_child(UiStyle.title("VOTRE NOMBRE", UiStyle.GOLD, 40))
	box.add_child(UiStyle.body("Entre %d et %d — le plus proche de la moyenne gagne +%d" % [int(MIN_NUMBER), int(MAX_NUMBER), POINTS], UiStyle.TEXT_DIM))
	_field = LineEdit.new()
	_field.name = "NumberField"
	_field.placeholder_text = "ex. 42, -7, 3,5 (de %d à %d)" % [int(MIN_NUMBER), int(MAX_NUMBER)]
	_field.custom_minimum_size = Vector2(0, 48)
	_field.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_field.max_length = MAX_DIGITS + 4
	_field.add_theme_font_size_override("font_size", 34)
	_field.text_submitted.connect(func(_t): _validate())
	_field.text_changed.connect(_filter_field)
	box.add_child(_field)
	_sheet_error = UiStyle.body("", UiStyle.DANGER)
	box.add_child(_sheet_error)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
	box.add_child(row)
	for spec in [["VALIDER [Entrée]", UiStyle.OK, _validate], ["FERMER [Échap]", UiStyle.ACCENT, close_sheet]]:
		var b := Button.new()
		b.text = spec[0]
		b.custom_minimum_size = Vector2(200, 40)
		b.focus_mode = Control.FOCUS_NONE
		UiStyle.style_button(b, spec[1])
		b.pressed.connect(spec[2])
		row.add_child(b)
	box.add_child(UiStyle.body("Modifiable jusqu'à 0:00", UiStyle.TEXT_DIM))


## Only what a number is made of can be typed (owner 2026-10-24): digits, a
## leading minus, one decimal comma / point. Anything else is dropped as
## it's typed (or pasted).
static func number_chars(text: String) -> String:
	var out := ""
	var sep := false
	for i in text.length():
		var ch := text[i]
		if ch >= "0" and ch <= "9":
			out += ch
		elif ch == "-" and out.is_empty():
			out += ch
		elif (ch == "," or ch == ".") and not sep:
			sep = true
			out += ch
	return out


func _filter_field(text: String) -> void:
	var clean := number_chars(text)
	if clean != text:
		var caret := _field.caret_column - (text.length() - clean.length())
		_field.text = clean
		_field.caret_column = clampi(caret, 0, clean.length())


func _validate() -> void:
	if submit_text(_field.text):
		_sheet_error.text = ""
		close_sheet()
	else:
		_sheet_error.text = parse_number(_field.text)["error"]
		AudioManager.play("ui_error")


func is_modal_open() -> bool:
	return _sheet_modal != null and _sheet_modal.visible


func open_sheet() -> void:
	if is_revealing():
		return
	if not _sheet_modal.visible:
		AudioManager.play("ui_open")
	_sheet_modal.visible = true
	Juice.open_window(_sheet_modal)
	_sheet_error.text = ""
	_field.text = format_number(my_number).replace(",", ".") if has_number and absf(my_number) < 1e15 else ""
	_field.grab_focus()
	_field.select_all()


func close_sheet() -> void:
	if _sheet_modal == null or not _sheet_modal.visible:
		return
	AudioManager.play("ui_close")
	_sheet_modal.visible = false
	_field.release_focus()


func _input(event: InputEvent) -> void:
	if is_modal_open() and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		close_sheet()
		get_viewport().set_input_as_handled()


func get_interaction_prompt(target: Node) -> String:
	if not target.is_in_group("interactable_radio"):
		return ""
	if is_revealing() or live_seconds_left() <= 0.0:
		return "Nombres verrouillés"
	return "Appuyez sur E pour donner votre nombre"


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
	var mine := format_number(my_number) if has_number else "?"
	_number_label.text = "Votre nombre : %s" % mine
	if is_revealing():
		_status_label.text = "Nombres verrouillés — quelle est la moyenne ?"
		_hint_label.text = ""
		_refresh_reveal()
		return
	_status_label.text = "Le nombre du milieu — le plus proche de la moyenne gagne"
	_hint_label.text = Controls.fill("{interact} sur la radio : donner votre nombre")
	_reveal_label.text = ""
	_reveal_sub_label.text = ""
	_set_bubble_lines(["LE NOMBRE DU MILIEU", "(de %d à %d)" % [int(MIN_NUMBER), int(MAX_NUMBER)], "", "Votre nombre :", mine, "", "Le plus proche de la", "moyenne : +%d" % POINTS])


func _refresh_reveal() -> void:
	var order := revealed_order()
	var numbers: Dictionary = state["numbers"]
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
	var lines: Array = ["LES NOMBRES"]
	for i in steps:
		var peer_id: int = order[i]
		var line := "%s : %s" % [_name_of(peer_id).left(14), format_number(float(numbers[peer_id])).left(18)]
		if verdict and int(state["points"].get(peer_id, 0)) > 0:
			line += "  +%d" % GameManager.shown(POINTS)
		lines.append(line)
	if order.is_empty():
		lines.append("Aucun nombre")
	if verdict and not order.is_empty():
		lines.append("")
		lines.append("MOYENNE : %s" % format_number(float(state["average"])))
	_set_bubble_lines(lines)
	if not verdict:
		_reveal_label.text = "Nombres verrouillés" if steps == 0 else "%d / %d nombres" % [steps, order.size()]
		_reveal_label.add_theme_color_override("font_color", UiStyle.TEXT)
		_reveal_sub_label.text = ""
		return
	var names: Array = winners(numbers).map(func(p): return _name_of(int(p)))
	if names.is_empty():
		_reveal_label.text = "PERSONNE N'A DONNÉ DE NOMBRE"
	else:
		_reveal_label.text = "MOYENNE %s : %s" % [format_number(float(state["average"])), ", ".join(names).to_upper()]
	_reveal_label.add_theme_color_override("font_color", UiStyle.GOLD)
	_reveal_sub_label.text = "Vous : +%d" % GameManager.shown(mine) if mine > 0 else ("Vous : 0" if numbers.has(me) else "Vous : 0 (aucun nombre)")
	_reveal_sub_label.add_theme_color_override("font_color", UiStyle.OK if mine > 0 else UiStyle.TEXT)


func _set_bubble_lines(lines: Array) -> void:
	var key := "\n".join(lines)
	if key == _bubble_key or bubble == null:
		return
	_bubble_key = key
	bubble.set_lines(lines)


func _name_of(peer_id: int) -> String:
	var names: Dictionary = state.get("names", {})
	if names.has(peer_id):
		return str(names[peer_id])
	var info: Dictionary = NetworkManager.players.get(peer_id, {})
	return str(info.get("name", "Joueur %d" % peer_id))


## perf_scenes.gd: nothing heavier than the room itself.
func dev_play_show() -> void:
	var t := House.room_transform(house.local_room())
	_player.global_position = t * Vector3(0.2, 0, 1.4)
