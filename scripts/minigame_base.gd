extends Node3D
## What the mini-games of 2026-12-29 share ("L'imitateur", "Casse du
## fromage", "Le mot de travers", "Vérité ou arnaque", "Sonnerie fantôme"):
## the house, the player, the HUD, a modal sheet, the state broadcast. The
## older ones each carry their own copy; a new one starts here.
##
##   func _ready():
##       build_house(false); build_player(); build_hud(UiStyle.TEAL)
##       if multiplayer.is_server(): srv_begin(); ...; broadcast()
##       else: ask_state()
##
## Overridden by the game:
##   _snapshot() / _snapshot_for(peer)  the synced state (host)
##   _on_state(before)                  a new state arrived (every peer)
##   _late_loader(peer)                 what that peer needs besides it (host)
##   refresh()                          the HUD, every frame
##
## Server authority (CLAUDE.md §5): the state only goes host -> everyone; the
## game's own RPCs go to the host (any_peer, call_local), who checks them with
## sender(). finish() calls GameManager.finish_round() ONCE.

signal state_changed
## Emitted once, right before the one GameManager.finish_round() call (tests).
signal round_finished(totals: Dictionary)

const DecorKit := preload("res://scripts/decor/decor_kit.gd")
const DecorProps := preload("res://scripts/decor/decor_props.gd")
const UiStyle := preload("res://scripts/ui_style.gd")
const RoundJuice := preload("res://scripts/round_juice.gd")
const AnswerReminder := preload("res://scripts/answer_reminder.gd")
const PlayerColors := preload("res://scripts/player_colors.gd")
const House := preload("res://scripts/house/house.gd")

const RADIO_POSITION := Vector3(0, 0, -0.55)
const BUBBLE_POSITION := Vector3(0, 1.9, -0.6)

## Read-only mirror of the host's state (durations, never timestamps).
var state: Dictionary = {}
var house: Node3D
var bubble: Node3D  # score_bubble.gd, above my radio (build_radio())
var radio: Dictionary = {}

# Host only
var players: Array = []  # those who started the round, sorted
var names: Dictionary = {}
var finished := false

# Presentation
var clock_label: Label
var status_label: Label
var corner_label: Label
var hint_label: Label
var big_label: Label
var big_sub_label: Label
var hud: CanvasLayer
var _player: CharacterBody3D
var _state_received_ms := 0
var _sheets: Array = []
var _bubble_key := ""


# =======================================================================
# Building
# =======================================================================

func build_house(doors_allowed: bool, any_room := false) -> void:
	house = House.new()  # script set before add_child (CLAUDE.md §5)
	house.name = "House"
	house.doors_allowed = doors_allowed
	house.doors_any_room = any_room
	add_child(house)
	DecorKit.add_environment(self)
	DecorKit.add_screen_fx(self)


func build_player() -> void:
	_player = CharacterBody3D.new()
	_player.name = "Player"
	# Script, properties and children BEFORE add_child() (CLAUDE.md §5).
	_player.set_script(load("res://scripts/player_look.gd"))
	_player.interaction_handler = self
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
	house.place_player(_player)


## The radio in the middle of MY room (E on it, group "interactable_radio")
## and the bubble above it.
func build_radio(width := 2.1) -> void:
	var n: int = house.local_room()
	var room: Node3D = house.room_nodes[n]
	radio = DecorProps.radio(room, RADIO_POSITION, 0.0, "interactable_radio")
	house.assign_zone(radio["prop"], n)
	radio["grille"].emission_energy_multiplier = 0.25
	bubble = Node3D.new()
	bubble.name = "Bubble"
	bubble.set_script(load("res://scripts/score_bubble.gd"))
	bubble.width_m = width
	bubble.position = BUBBLE_POSITION
	room.add_child(bubble)
	house.assign_zone(bubble, n)


func set_bubble(lines: Array) -> void:
	var key := "\n".join(lines)
	if bubble != null:
		bubble.visible = not Juice.banner_up()  # they're at the same place
	if bubble != null and key != _bubble_key:
		_bubble_key = key
		bubble.set_lines(lines)


## The clock's band, the corner (top left), the hint (bottom) and the big
## message low on the screen (the bubble is in the middle).
func build_hud(accent: Color) -> void:
	hud = CanvasLayer.new()
	hud.name = "Hud"
	add_child(hud)
	var band := PanelContainer.new()
	band.set_anchors_preset(Control.PRESET_CENTER_TOP)
	band.offset_top = 12
	band.grow_horizontal = Control.GROW_DIRECTION_BOTH
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	band.add_theme_stylebox_override("panel", UiStyle.band_box(accent))
	hud.add_child(band)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", -8)
	band.add_child(box)
	clock_label = UiStyle.hud_label(60)
	box.add_child(clock_label)
	status_label = UiStyle.hud_label(26, UiStyle.TEXT_DIM)
	box.add_child(status_label)

	corner_label = UiStyle.hud_label(28, UiStyle.GOLD)
	corner_label.position = Vector2(20, 14)
	corner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	hud.add_child(corner_label)

	hint_label = UiStyle.hud_label(24, UiStyle.TEXT_DIM)
	hint_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	hint_label.offset_top = -130
	hint_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	hud.add_child(hint_label)

	var low := VBoxContainer.new()
	low.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	low.offset_top = -270
	low.offset_bottom = -140  # above the hint
	low.grow_horizontal = Control.GROW_DIRECTION_BOTH
	low.grow_vertical = Control.GROW_DIRECTION_BEGIN
	low.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(low)
	low.add_theme_constant_override("separation", -8)
	big_label = UiStyle.hud_label(50)
	low.add_child(big_label)
	big_sub_label = UiStyle.hud_label(28)
	low.add_child(big_sub_label)


## The big message ("" = none); punches when it changes.
func say(text: String, sub := "", color := UiStyle.TEXT) -> void:
	if big_label.text != text:
		big_label.text = text
		if text != "":
			Juice.punch(big_label, 0.25)
	big_sub_label.text = sub
	big_label.add_theme_color_override("font_color", color)


func set_clock(seconds: float, urgent := false) -> void:
	var shown := ceili(maxf(seconds, 0.0))
	clock_label.text = "%d:%02d" % [shown / 60, shown % 60]
	clock_label.add_theme_color_override("font_color", UiStyle.DANGER if urgent else UiStyle.TEXT)


## A modal sheet: {"root", "box"} — fill "box", then open_sheet(root).
func make_sheet(title: String, color: Color, width := 560.0) -> Dictionary:
	var layer := CanvasLayer.new()
	layer.layer = 6
	add_child(layer)
	var root := CenterContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.theme = UiStyle.theme()
	root.mouse_filter = Control.MOUSE_FILTER_STOP  # modal (CLAUDE.md §5)
	root.visible = false
	layer.add_child(root)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiStyle.panel_box(color, Color(UiStyle.PANEL, 0.97), 26))
	panel.custom_minimum_size = Vector2(width, 0)
	root.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)
	var head := UiStyle.title(title, color, 40)
	box.add_child(head)
	_sheets.append(root)
	return {"root": root, "box": box, "title": head}


func make_button(text: String, color: Color, pressed: Callable, size := Vector2(200, 44)) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = size
	b.focus_mode = Control.FOCUS_NONE
	UiStyle.style_button(b, color)
	b.pressed.connect(pressed)
	return b


func open_sheet(root: Control) -> void:
	if not root.visible:
		AudioManager.play("ui_open")
	root.visible = true
	Juice.open_window(root)


func close_sheets() -> void:
	for root in _sheets:
		if root.visible:
			AudioManager.play("ui_close")
			root.visible = false
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit:
		focus.release_focus()


## player_look.gd asks (CLAUDE.md §5).
func is_modal_open() -> bool:
	return _sheets.any(func(root): return root.visible)


func _input(event: InputEvent) -> void:
	if is_modal_open() and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		close_sheets()
		get_viewport().set_input_as_handled()


# =======================================================================
# Host
# =======================================================================

## Who plays: everybody connected now (a newcomer watches).
func srv_begin() -> void:
	players = NetworkManager.players.keys()
	players.sort()
	for peer_id in players:
		names[peer_id] = str(NetworkManager.players[peer_id].get("name", "Joueur %d" % peer_id))


func is_here(peer_id: int) -> bool:
	return NetworkManager.players.has(peer_id)


## Inside an any_peer RPC on the host: who sent it.
func sender() -> int:
	var id := multiplayer.get_remote_sender_id()
	return id if id != 0 else 1


func can_reach(peer_id: int) -> bool:
	return peer_id == multiplayer.get_unique_id() or multiplayer.get_peers().has(peer_id)


## Where that player stands, as the host knows it (INF = nowhere).
func srv_position(peer_id: int) -> Vector3:
	return house.shove.feet(peer_id)


func broadcast() -> void:
	for peer_id in NetworkManager.players:
		if can_reach(peer_id):
			_sync_state.rpc_id(peer_id, _snapshot_for(peer_id))


func finish(totals: Dictionary) -> void:
	if finished:
		return
	finished = true
	var out := totals.duplicate()
	for peer_id in NetworkManager.players:
		if not out.has(peer_id):
			out[peer_id] = 0
	round_finished.emit(out)
	GameManager.finish_round(out)


func _snapshot() -> Dictionary:
	return {}


func _snapshot_for(_peer_id: int) -> Dictionary:
	return _snapshot()


func _late_loader(_peer_id: int) -> void:
	pass


@rpc("any_peer", "call_local", "reliable")
func _rpc_request_state() -> void:
	if not multiplayer.is_server():
		return
	var who := sender()
	_sync_state.rpc_id(who, _snapshot_for(who))
	_late_loader(who)


# =======================================================================
# Every peer
# =======================================================================

## A client's first state: the host's first broadcast may leave before this
## scene exists here.
func ask_state() -> void:
	_rpc_request_state.rpc_id(1)


@rpc("authority", "call_local", "reliable")
func _sync_state(new_state: Dictionary) -> void:
	var before := state
	state = new_state.duplicate(true)  # call_local: the host's own snapshot
	_state_received_ms = Time.get_ticks_msec()
	_on_state(before)
	state_changed.emit()
	refresh()


func _on_state(_before: Dictionary) -> void:
	pass


func refresh() -> void:
	pass


func since_state() -> float:
	return (Time.get_ticks_msec() - _state_received_ms) / 1000.0 * Engine.time_scale


## A synced duration, counted down here.
func live(key: String) -> float:
	return maxf(float(state.get(key, 0.0)) - since_state(), 0.0)


func me() -> int:
	return multiplayer.get_unique_id()


func name_of(peer_id: int) -> String:
	var known: Dictionary = state.get("names", {})
	if known.has(peer_id):
		return str(known[peer_id])
	return str(NetworkManager.players.get(peer_id, {}).get("name", "Joueur %d" % peer_id))


## My points once the state gives them (RoundJuice's "my_points").
func my_final_points() -> Variant:
	return int(state["points"].get(me(), 0)) if state.has("points") and not state["points"].is_empty() else null
