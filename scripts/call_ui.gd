extends CanvasLayer
## The phone — the same in EVERY scene (room and all mini-games), created by
## the shared player controller (player_look.gd). Mini-games never build
## their own call UI; they only add their own interactables on top.
##
## Two parts:
##   - Phone panel (modal, open()/close()/is_open()): every other connected
##     player with their line status and an "Appeler" button — any player,
##     not just a mini-game's assigned partner — plus the current call's
##     controls. Opened with E on any "interactable_phone"; Escape closes.
##   - Call strip (always on screen while not IDLE, never takes the mouse):
##     who you're calling / who's calling / who you're talking to, with
##     keyboard controls, so answering never needs the cursor:
##       F = decrocher, G = refuser / annuler / raccrocher.
##
## Every line reads "Chambre N — Name" (the player's room in the house /
## lobby). In CallManager's anonymous mode ("La radio") it reads "Chambre N"
## only, N being the game's SECRET room: the ids are anonymous ones then
## (CallManager.anon_room), and no name is ever looked up.
##
## Pure view over CallManager (roster_states, local_state, local_with) and
## VoiceChannel (voice_connected); it never changes call state itself, only
## calls CallManager's request/accept/decline/hang_up.

const UiStyle := preload("res://scripts/ui_style.gd")
const COL_ACCENT   := UiStyle.ACCENT
const COL_TEXT     := UiStyle.TEXT
const COL_TEXT_DIM := UiStyle.TEXT_DIM
const COL_DANGER   := UiStyle.DANGER
const COL_OK       := UiStyle.OK
const COL_GOLD     := UiStyle.GOLD
## The line beeps once a second when a call is about to be cut.
const LAST_SECONDS := 3

const STATE_LABELS := {
	CallManager.State.IDLE: "libre",
	CallManager.State.CALLING: "appelle...",
	CallManager.State.RINGING: "sonne...",
	CallManager.State.IN_CALL: "en ligne",
}

var _modal: Control
var _content: VBoxContainer
var _strip: Label
var _strip_band: PanelContainer
var voice_meter: Control  # voice_meter.gd: the other end of my call is speaking
var _error_text := ""
var _error_until_ms := 0


func _ready() -> void:
	layer = 6  # above game_ui.gd's overlay (5)

	_modal = CenterContainer.new()
	_modal.set_anchors_preset(Control.PRESET_FULL_RECT)
	_modal.theme = UiStyle.theme()
	# Modal: clicks belong to the panel, never fall through to the 3D world
	# (see CLAUDE.md §5, mouse capture).
	_modal.mouse_filter = Control.MOUSE_FILTER_STOP
	_modal.visible = false
	add_child(_modal)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiStyle.panel_box(COL_ACCENT, Color(UiStyle.PANEL, 0.97), 26))
	panel.custom_minimum_size = Vector2(640, 0)  # "Chambre 8 — a long name — en ligne" on one line
	_modal.add_child(panel)

	_content = VBoxContainer.new()
	_content.add_theme_constant_override("separation", 10)
	panel.add_child(_content)

	# Black band under the mini-game HUD's timer, hidden while IDLE.
	_strip_band = PanelContainer.new()
	_strip_band.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_strip_band.offset_top = 112  # below the mini-game HUD's timer/score lines
	_strip_band.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_strip_band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_strip_band.add_theme_stylebox_override("panel", UiStyle.band_box(COL_ACCENT))
	add_child(_strip_band)
	var strip_row := HBoxContainer.new()
	strip_row.add_theme_constant_override("separation", 12)
	strip_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_strip_band.add_child(strip_row)
	voice_meter = Control.new()
	voice_meter.name = "VoiceMeter"
	voice_meter.set_script(load("res://scripts/voice_meter.gd"))
	voice_meter.visible = false
	strip_row.add_child(voice_meter)
	_strip = UiStyle.hud_label(28)
	strip_row.add_child(_strip)

	CallManager.local_state_changed.connect(_on_local_state_changed)
	CallManager.roster_status_changed.connect(func(_p, _s): _redraw())
	CallManager.call_failed.connect(_on_call_failed)
	CallManager.anonymous_changed.connect(func(_a): _redraw())
	CallManager.call_relabeled.connect(func(_o): _redraw())
	NetworkManager.player_list_changed.connect(_redraw)
	VoiceChannel.voice_connected.connect(func(_p): _redraw())
	VoiceChannel.voice_disconnected.connect(_redraw)
	# Methods, not lambdas: a lambda that uses nothing of this node stays
	# connected after it's gone (one more toast per scene visited).
	CallManager.call_missed.connect(_on_call_missed)
	VoiceChannel.mic_problem.connect(_on_mic_problem)
	VoiceChannel.muted_changed.connect(func(_on): _redraw())
	_redraw()


func _on_call_missed(id: int) -> void:
	Juice.toast("Appel manqué : %s" % line_label(id), COL_GOLD)


func _on_mic_problem(message: String) -> void:
	Juice.toast(message, COL_DANGER, 9.0, "ui_error")


# =======================================================================
# Public API (player_look.gd)
# =======================================================================

func open() -> void:
	if not _modal.visible:
		AudioManager.play("ui_open")
	_modal.visible = true
	Juice.open_window(_modal)
	CallManager.request_roster()  # fresh statuses for everyone, see CallManager
	_redraw()


func close() -> void:
	if _modal.visible:
		AudioManager.play("ui_close")
	_modal.visible = false


func is_open() -> bool:
	return _modal.visible


# =======================================================================
# Input: F/G work whether or not the panel is open; Escape closes it.
# _input (not _unhandled_input) so a focused button can't swallow them.
# =======================================================================

func _input(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo():
		return
	var handled := true
	var state := CallManager.local_state
	if event is InputEventKey and event.keycode == KEY_ESCAPE and is_open():
		close()
	elif event.is_action_pressed("phone_answer") and state == CallManager.State.RINGING:
		CallManager.accept_call()
	elif event.is_action_pressed("phone_hangup") and state == CallManager.State.RINGING:
		CallManager.decline_call()
	elif event.is_action_pressed("phone_hangup") and state in [CallManager.State.CALLING, CallManager.State.IN_CALL]:
		CallManager.hang_up()
	else:
		handled = false
	if handled:
		get_viewport().set_input_as_handled()


# =======================================================================
# Drawing
# =======================================================================

func _on_local_state_changed(state: CallManager.State, _other: int) -> void:
	# Once connected, get the player back to moving: talking happens while
	# walking around, the strip keeps showing the call.
	if state == CallManager.State.IN_CALL:
		close()
	_redraw()


func _on_call_failed(reason: String) -> void:
	_error_text = reason
	_error_until_ms = Time.get_ticks_msec() + 4000
	get_tree().create_timer(4.1).timeout.connect(_redraw)
	_redraw()


func _redraw() -> void:
	_redraw_strip()
	if is_open():
		_redraw_panel()


func _redraw_strip() -> void:
	var other := line_label(CallManager.local_with)
	var answer := Controls.key_name("phone_answer")
	var hang := Controls.key_name("phone_hangup")
	match CallManager.local_state:
		CallManager.State.IDLE:
			_strip.text = ""
		CallManager.State.CALLING:
			_strip.text = "Appel vers %s...   [%s] Annuler" % [other, hang]
		CallManager.State.RINGING:
			_strip.text = "Appel entrant de %s   [%s] Décrocher   [%s] Refuser" % [other, answer, hang]
		CallManager.State.IN_CALL:
			var voice := voice_status()
			var left := CallManager.call_seconds_left()
			var clock := ("   %d s" % ceili(left)) if left >= 0.0 else ""
			_strip.text = "En ligne avec %s (%s)%s   [%s] Raccrocher" % [other, voice, clock, hang]
	_strip_band.visible = not _strip.text.is_empty()
	voice_meter.peer_id = CallManager.local_with
	voice_meter.visible = CallManager.local_state == CallManager.State.IN_CALL
	var trouble := voice_trouble() != "" or VoiceChannel.muted
	_strip.add_theme_color_override("font_color", COL_DANGER if trouble else COL_TEXT)


static func voice_trouble() -> String:
	return VoiceChannel.voice_trouble() if CallManager.local_state == CallManager.State.IN_CALL else ""


## What the strip says about the voices: fine, or what's wrong and on whose
## side.
static func voice_status() -> String:
	if VoiceChannel.muted:
		return "VOTRE micro est coupé [%s]" % Controls.key_name("mute_mic")
	var trouble := voice_trouble()
	if trouble != "":
		return trouble
	return "voix OK" if VoiceChannel.is_voice_connected() else "connexion voix..."


## The call's countdown (calls last CallManager.max_call_seconds).
var _shown_left := -2
var _shown_status := ""
func _process(_delta: float) -> void:
	var in_call := CallManager.local_state == CallManager.State.IN_CALL
	var left := ceili(CallManager.call_seconds_left()) if in_call else -2
	var status := voice_status() if in_call else ""
	if left != _shown_left or status != _shown_status:
		if left != _shown_left and left > 0 and left <= LAST_SECONDS:
			AudioManager.play("juice_linebeep")
			Juice.punch(_strip_band, 0.08, 0.2)
		_shown_left = left
		_shown_status = status
		_redraw_strip()
	if CallManager.local_state == CallManager.State.RINGING and _strip_band.visible:
		# The incoming call shakes like the phone does.
		_strip_band.pivot_offset = _strip_band.size / 2.0
		var t := Time.get_ticks_msec() / 1000.0
		_strip_band.rotation = sin(t * 42.0) * 0.012 if fmod(t, 1.6) < 0.7 else 0.0
	elif _strip_band.rotation != 0.0:
		_strip_band.rotation = 0.0


func _redraw_panel() -> void:
	for c in _content.get_children():
		c.queue_free()

	_content.add_child(UiStyle.title("TÉLÉPHONE", COL_ACCENT, 44))
	if CallManager.anonymous:
		var me := CallManager.anon_room(CallManager.anon_self_id)
		_content.add_child(_label("Lignes anonymes — vous êtes la Chambre %d" % me if me > 0 else "Lignes anonymes", COL_TEXT_DIM))
	var my_state := CallManager.local_state
	if my_state != CallManager.State.IDLE:
		_content.add_child(_label(_call_status_text(), COL_TEXT))
		var row := HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_theme_constant_override("separation", 12)
		if my_state == CallManager.State.RINGING:
			row.add_child(_button("DÉCROCHER [%s]" % Controls.key_name("phone_answer"), COL_OK, CallManager.accept_call))
			row.add_child(_button("REFUSER [%s]" % Controls.key_name("phone_hangup"), COL_DANGER, CallManager.decline_call))
		else:
			row.add_child(_button("RACCROCHER [%s]" % Controls.key_name("phone_hangup"), COL_DANGER, CallManager.hang_up))
		_content.add_child(row)
	_content.add_child(HSeparator.new())

	var others := _other_players()
	if others.is_empty():
		_content.add_child(_label("Personne d'autre n'est connecté.", COL_TEXT_DIM))
	for peer_id in others:
		var their_state: int = CallManager.roster_states.get(peer_id, CallManager.State.IDLE)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		var name_label := _label("%s — %s" % [line_label(peer_id), STATE_LABELS.get(their_state, "?")],
			COL_TEXT if their_state == CallManager.State.IDLE else COL_TEXT_DIM)
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(name_label)
		var call_btn := _button("APPELER", COL_ACCENT, func(): CallManager.request_call(peer_id))
		call_btn.disabled = my_state != CallManager.State.IDLE or their_state != CallManager.State.IDLE
		call_btn.set_meta("peer_id", peer_id)  # lets scripts/dev/call_test.gd find it
		row.add_child(call_btn)
		_content.add_child(row)

	if Time.get_ticks_msec() < _error_until_ms:
		_content.add_child(_label(_error_text, COL_DANGER))
	_content.add_child(HSeparator.new())
	_content.add_child(_button("FERMER [Échap]", COL_TEXT_DIM, close))


## The panel's short version of the strip: the buttons below already show
## the keys, so no "[F]/[G]" hints here.
func _call_status_text() -> String:
	var other := line_label(CallManager.local_with)
	match CallManager.local_state:
		CallManager.State.CALLING:
			return "Appel vers %s..." % other
		CallManager.State.RINGING:
			return "Appel entrant de %s" % other
		CallManager.State.IN_CALL:
			return "En ligne avec %s (%s)" % [other, voice_status()]
	return ""


## Everyone NetworkManager knows about except us, by room number. In the
## anonymous mode: the lines the server announced (anonymous ids) except
## mine, by secret room.
func _other_players() -> Array:
	var ids: Array = []
	if CallManager.anonymous:
		for id in CallManager.roster_states.keys():
			if id != CallManager.anon_self_id and CallManager.is_anon_id(id):
				ids.append(id)
		ids.sort_custom(func(a, b): return CallManager.anon_room(a) < CallManager.anon_room(b))
		return ids
	for peer_id in NetworkManager.players.keys():
		if peer_id != multiplayer.get_unique_id():
			ids.append(peer_id)
	ids.sort_custom(func(a, b): return [_room_of(a), a] < [_room_of(b), b])
	return ids


## What the phone calls a line: "Chambre 3 — Ginette", or "Chambre 3" alone
## for an anonymous id. Never a name in the anonymous mode, even for an id
## that isn't an anonymous one (there shouldn't be any).
static func line_label(id: int) -> String:
	if CallManager.is_anon_id(id):
		return "Chambre %d" % CallManager.anon_room(id)
	if CallManager.anonymous:
		return "Ligne masquée"
	var info: Dictionary = NetworkManager.players.get(id, {})
	var player_name: String = info.get("name", "Joueur %d" % id)
	var room := int(info.get("room", -1))
	return "Chambre %d — %s" % [room, player_name] if room > 0 else player_name


static func _room_of(peer_id: int) -> int:
	return int(NetworkManager.players.get(peer_id, {}).get("room", 99))


func _label(text: String, color: Color, size: int = UiStyle.FONT_SIZE) -> Label:
	return UiStyle.body(text, color, size)


func _button(text: String, color: Color, on_pressed: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(130, 40)
	b.focus_mode = Control.FOCUS_NONE  # keyboard stays on F/G/Escape, see _input
	UiStyle.style_button(b, color)
	b.pressed.connect(on_pressed)
	return b
