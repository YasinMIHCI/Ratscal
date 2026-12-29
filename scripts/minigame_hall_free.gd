extends Node3D
## "Hall libre" — a demo of the shared house (owner, 2026-10-13). It was
## Game_C until "Pair ou impair" (minigame_pair_impair.gd) replaced it in
## the pool; interaction_test and screenshot_ui still load it directly for
## their house checks / shots. Everyone starts in
## their own room, doors ALLOWED (E opens yours), walk around, see the other
## rats, call each other. Ends after GAME_SECONDS with 0 points for all.
##
## The whole mini-game is the house (scripts/house/house.gd) + a clock. The
## clock follows the usual pattern (minigame_slot_machine.gd): the server's
## duration is broadcast, every peer counts down locally, a late-loading
## client asks for the state; GameManager.finish_round() ONCE, server side.

signal state_changed
## Emitted once, right before the one GameManager.finish_round() call (tests).
signal round_finished(totals: Dictionary)

const GAME_SECONDS := 90.0

const DecorKit := preload("res://scripts/decor/decor_kit.gd")
const UiStyle := preload("res://scripts/ui_style.gd")
const House := preload("res://scripts/house/house.gd")

## Read-only server-synced mirror.
var state := {"seconds_left": GAME_SECONDS}

var house: Node3D  # house.gd
var _player: CharacterBody3D
var _clock_label: Label
var _status_label: Label
var _state_received_ms := 0
var _time_left := GAME_SECONDS  # server
var _finished := false


func _ready() -> void:
	house = House.new()  # script set before add_child (CLAUDE.md §5)
	house.name = "House"
	house.doors_allowed = true
	add_child(house)
	DecorKit.add_environment(self)
	DecorKit.add_screen_fx(self)
	_build_player()
	house.place_player(_player)
	_build_hud()

	_state_received_ms = Time.get_ticks_msec()
	if multiplayer.is_server():
		_broadcast_state()
	else:
		_rpc_request_state.rpc_id(1)
	_refresh_hud()


func _process(delta: float) -> void:
	_refresh_hud()
	if not multiplayer.is_server() or _finished:
		return
	_time_left -= delta
	if _time_left <= 0.0:
		_srv_finish()


func _srv_finish() -> void:
	_finished = true
	var totals := {}
	for peer_id in NetworkManager.players.keys():
		totals[peer_id] = 0
	round_finished.emit(totals)
	GameManager.finish_round(totals)


func _broadcast_state() -> void:
	_sync_state.rpc({"seconds_left": maxf(_time_left, 0.0)})


@rpc("any_peer", "call_local", "reliable")
func _rpc_request_state() -> void:
	if multiplayer.is_server():
		_sync_state.rpc_id(multiplayer.get_remote_sender_id(), {"seconds_left": maxf(_time_left, 0.0)})


@rpc("authority", "call_local", "reliable")
func _sync_state(new_state: Dictionary) -> void:
	state = new_state
	_state_received_ms = Time.get_ticks_msec()
	state_changed.emit()


# =======================================================================
# Player + HUD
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
	_status_label.text = "Hall libre — E : ouvrir votre porte"
	box.add_child(_status_label)


func _refresh_hud() -> void:
	var left := live_seconds_left()
	_clock_label.text = "%d:%02d" % [ceili(left) / 60, ceili(left) % 60]


## Dev tools (perf_scenes.gd): the worst case for the renderer — every
## door open, me in the middle of the hall looking down it, every other rat
## walking up and down the hall (their poses faked locally).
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


func live_seconds_left() -> float:
	var since := (Time.get_ticks_msec() - _state_received_ms) / 1000.0 * Engine.time_scale
	return maxf(float(state["seconds_left"]) - since, 0.0)
