extends CharacterBody3D
## The ONE player controller, shared by every scene: room.tscn attaches it
## in the editor, mini-games build a CharacterBody3D procedurally and
## set_script() it (before add_child(), see CLAUDE.md §5).
##
## Base gameplay, identical everywhere:
##   - ZQSD/WASD movement (Input Map move_*) + mouse-look.
##   - Interaction raycast from the camera + "Appuyez sur E" prompt.
##   - The phone: E on anything in the "interactable_phone" group opens the
##     shared phone UI (call_ui.gd) — full roster, call anyone.
##   - Doors: E on a room's door ("interactable_door", room_door.gd) — the
##     door itself says what happens (locked outside the shared house; in
##     the house, house_doors.gd decides).
##   - Footsteps (AudioManager "step_<surface>"), from the distance actually
##     walked; the surface comes from `footstep_surface` (the shared house:
##     carpet in the hall), wood elsewhere.
##   - O: the options (options_overlay.gd: sound, controls), modal like the phone.
##   - Tab held: the match scores + every player's voice volume
##     (scoreboard_peek.gd; in room.tscn once the lobby overlay is hidden).
##   - Every key is a Controls action (rebindable); mouse sensitivity and
##     invert Y come from Controls too.
##   - Space: jump; T / right click: throw cheese (cheese.gd); M: mute my
##     microphone (VoiceChannel).
##   - Feel (2026-12-29): the feet have a little weight (ACCEL / FRICTION),
##     the head bobs with the steps and dips on landing (option "head_bob"),
##     a dot in the middle of the screen opens up on what E would use.
##   - The round's surprise event (event_fx.gd), in mini-games.
##
## Scene-specific interactables (e.g. "The Two Buttons" pedestals) are
## delegated to `interaction_handler`, which may implement:
##     func get_interaction_prompt(target: Node) -> String  # "" = not interactable
##     func interact(target: Node) -> void
##     func is_modal_open() -> bool  # its own modal window (counts in _is_ui_open)
##
## Every modal UI must be listed in _is_ui_open() (CLAUDE.md §5): while one
## is open the cursor is shown and camera/movement input is ignored.
##
## Expects children Head (Node3D) -> Camera3D.

signal phone_interacted

const UiStyle := preload("res://scripts/ui_style.gd")
const EasterEgg := preload("res://scripts/easter_egg.gd")
const EventFx := preload("res://scripts/event_fx.gd")
const Cheese := preload("res://scripts/cheese.gd")

## Radians per mouse pixel; < 0 = the player's setting (Controls).
@export var mouse_sensitivity: float = -1.0
@export var pitch_limit_degrees: float = 89.0
@export var move_speed: float = 3.5
@export var interact_distance: float = 2.5

## Set by mini-games before add_child(); see the header comment.
var interaction_handler: Node
## The emote wheel (emote_wheel.gd, Ctrl) and grid (emote_grid.gd, H), set
## by the shared house (house.gd).
var emote_wheel: CanvasLayer
var emote_grid: CanvasLayer
## The Lobby/Scoreboard/Final Results overlay only belongs in room.tscn;
## mini-games set this to false.
var show_match_overlay := true
## (position) -> "wood" / "carpet"; set by the shared house (house.gd).
var footstep_surface: Callable
## Footsteps played so far (tests).
var footsteps := 0
## True while the player watches through another camera (the shared house's
## spectator view, house.gd): no movement, no camera look, no interaction —
## the phone's F / G and the menus still work.
var frozen := false

## Lighter than 1 = floating (event_fx.gd, "moon").
var gravity_scale := 1.0

const ACCEL := 26.0  # m/s2 on the ground: full speed in ~0.13 s
const FRICTION := 32.0
const AIR_ACCEL := 9.0
const JUMP_SPEED := 4.1  # ~0.85 m high
const BOB_HEIGHT := 0.028
const BOB_SIDE := 0.018
const STRIDE_M := 1.3  # one footstep every STRIDE_M walked (~2.7 per second at move_speed)

@onready var head: Node3D = $Head

var _pitch: float = 0.0
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)
var _interact_ray: RayCast3D
## Things one picks up: E finds them, nobody bumps into them.
const PICK_LAYER := 8
var _call_ui: CanvasLayer
var _game_ui: CanvasLayer
var _options_ui: CanvasLayer
var _prompt_box: HBoxContainer
var _prompt_key: Label
var _prompt_cap: PanelContainer
var _prompt_label: Label
var _dot: Control  # the crosshair (crosshair_dot.gd)
var _mute_label: Label
var _was_ui_open := false
var _bob := 0.0  # 0..1: how much of the step's movement the head follows
var _dip := 0.0  # m the camera sinks after a landing
var _fall_speed := 0.0
var _was_on_floor := true
var _stride := 0.0
var _last_step_pos := Vector3.INF


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	add_to_group("local_player")
	# The field of view is the player's setting (VideoSettings, live).
	var view: Camera3D = head.get_node("Camera3D")
	view.fov = VideoSettings.fov()
	view.add_to_group("player_camera")
	_setup_interaction_ray()
	_setup_interaction_prompt()
	_call_ui = _add_ui_layer("res://scripts/call_ui.gd")
	if show_match_overlay:
		_game_ui = _add_ui_layer("res://scripts/game_ui.gd")
	_options_ui = _add_ui_layer("res://scripts/options_overlay.gd")
	_peek = _add_ui_layer("res://scripts/scoreboard_peek.gd")
	_peek.game_ui = _game_ui  # room.tscn: only once Tab has hidden the lobby overlay
	if EasterEgg.is_flipped(NetworkManager.local_player_name):
		_add_ui_layer("res://scripts/flip_screen.gd")
	# Handset in hand during calls (first-person, under the camera).
	var handset_view := Node3D.new()
	handset_view.name = "HandsetView"
	handset_view.set_script(load("res://scripts/handset_view.gd"))
	head.get_node("Camera3D").add_child(handset_view)
	if not show_match_overlay:
		EventFx.attach(self)


func _add_ui_layer(script_path: String) -> CanvasLayer:
	var layer := CanvasLayer.new()
	layer.set_script(load(script_path))
	add_child(layer)
	return layer


func _setup_interaction_ray() -> void:
	var camera: Camera3D = head.get_node("Camera3D")
	_interact_ray = RayCast3D.new()
	_interact_ray.collision_mask = 1 | PICK_LAYER
	_interact_ray.target_position = Vector3(0, 0, -interact_distance)
	_interact_ray.enabled = true
	camera.add_child(_interact_ray)


func _setup_interaction_prompt() -> void:
	var prompt_layer := CanvasLayer.new()
	add_child(prompt_layer)

	var strip := CenterContainer.new()
	strip.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	strip.offset_top = -100
	strip.offset_bottom = -36
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	strip.theme = UiStyle.theme()
	prompt_layer.add_child(strip)

	# [E]  utiliser le téléphone
	_prompt_box = HBoxContainer.new()
	_prompt_box.add_theme_constant_override("separation", 14)
	_prompt_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prompt_box.visible = false
	strip.add_child(_prompt_box)
	_prompt_cap = PanelContainer.new()
	var cap := UiStyle.panel_box(UiStyle.TEXT, Color(UiStyle.PANEL, 0.92), 4)
	cap.content_margin_left = 14
	cap.content_margin_right = 14
	cap.border_width_bottom = 6
	_prompt_cap.add_theme_stylebox_override("panel", cap)
	_prompt_cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prompt_box.add_child(_prompt_cap)
	_prompt_key = UiStyle.hud_label(36)
	_prompt_cap.add_child(_prompt_key)
	_prompt_label = UiStyle.hud_label(34)
	_prompt_box.add_child(_prompt_label)

	_dot = Control.new()
	_dot.name = "Crosshair"
	_dot.set_script(load("res://scripts/crosshair_dot.gd"))
	prompt_layer.add_child(_dot)

	_mute_label = UiStyle.hud_label(26, UiStyle.DANGER)
	_mute_label.name = "MuteLabel"
	_mute_label.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_mute_label.offset_left = 24
	_mute_label.offset_top = -56
	_mute_label.visible = false
	prompt_layer.add_child(_mute_label)


# =======================================================================
# Interaction
# =======================================================================

func _current_target() -> Node:
	if not _interact_ray or not _interact_ray.is_colliding():
		return null
	var collider: Object = _interact_ray.get_collider()
	return collider if collider is Node else null


func _prompt_text_for(target: Node) -> String:
	if target == null:
		return ""
	if target.is_in_group("interactable_phone"):
		# "Sonnerie fantôme": the phones are the game's (phone_prompt(), phone_picked()).
		if interaction_handler and interaction_handler.has_method("phone_prompt"):
			return interaction_handler.phone_prompt(target)
		return "Appuyez sur E pour utiliser le téléphone"
	if target.is_in_group("interactable_door"):
		return target.get_meta("door").get_prompt()
	if interaction_handler and interaction_handler.has_method("get_interaction_prompt"):
		return interaction_handler.get_interaction_prompt(target)
	return ""


func _try_interact() -> void:
	if is_down():
		return
	var target := _current_target()
	if target == null or _prompt_text_for(target).is_empty():
		return
	if target.is_in_group("interactable_phone") and interaction_handler and interaction_handler.has_method("phone_prompt"):
		interaction_handler.phone_picked(target)
	elif target.is_in_group("interactable_phone"):
		_call_ui.open()
		phone_interacted.emit()
	elif target.is_in_group("interactable_door"):
		target.get_meta("door").interact()
	elif interaction_handler and interaction_handler.has_method("interact"):
		interaction_handler.interact(target)


# =======================================================================
# Per-frame: prompt + mouse mode follow whatever UI is open
# =======================================================================

func _process(_delta: float) -> void:
	var text := "" if _is_ui_open() or frozen or is_down() else _prompt_text_for(_current_target())
	_show_prompt(text)
	if text.is_empty():
		_show_push_prompt()
	_mute_label.visible = VoiceChannel.muted
	if _mute_label.visible:
		_mute_label.text = "MICRO COUPÉ  [%s]" % Controls.key_name("mute_mic")
	_update_dot(not text.is_empty())
	_sync_mouse_mode_to_ui()
	_update_camera_feel(_delta)


## "Appuyez sur E pour ouvrir votre porte" -> the key actually bound
## (Controls) on a keycap, then what it does. Anything else: just the text.
func _show_prompt(text: String) -> void:
	const PREFIX := "Appuyez sur E pour "
	var has_key := text.begins_with(PREFIX)
	var shown := text.trim_prefix(PREFIX)
	if has_key:
		shown = shown.left(1).to_upper() + shown.substr(1)
	if shown == _prompt_label.text and _prompt_box.visible == not text.is_empty():
		return
	_prompt_label.text = shown
	_prompt_cap.visible = has_key
	_prompt_key.text = Controls.key_name("interact")
	_prompt_box.visible = not text.is_empty()
	if _prompt_box.visible:
		Juice.punch(_prompt_box, 0.12, 0.18)


## "[C] Pousser" when a rat is within reach and nothing else is offered
## (a mini-game's own aim keeps the screen to itself).
func _show_push_prompt() -> void:
	if _is_ui_open() or frozen or _own_crosshair():
		return
	var node := _shove_node()
	if node == null or not node.can_push() or node.target() == 0:
		return
	_prompt_label.text = "Pousser"
	_prompt_cap.visible = true
	_prompt_key.text = Controls.key_name("shove")
	_prompt_box.visible = true


func _own_crosshair() -> bool:
	var own: Variant = interaction_handler.get("_crosshair") if interaction_handler != null else null
	return own is Control and own.visible


## Hidden behind a window, a cinematic view or a mini-game's own crosshair.
func _update_dot(on_target: bool) -> void:
	var camera: Camera3D = head.get_node("Camera3D")
	_dot.visible = not _is_ui_open() and not frozen and camera.current and not _own_crosshair()
	_dot.active = on_target


## Steps and landings, on the camera only (never the body or the aim).
func _update_camera_feel(delta: float) -> void:
	var camera: Camera3D = head.get_node("Camera3D")
	var walking := is_on_floor() and Vector2(velocity.x, velocity.z).length() > 0.6
	_bob = move_toward(_bob, 1.0 if walking else 0.0, delta * 6.0)
	_dip = lerpf(_dip, 0.0, 1.0 - exp(-11.0 * delta))
	_lunge = move_toward(_lunge, 0.0, delta * 4.0)
	if not VideoSettings.settings["head_bob"]:
		camera.position = Vector3.ZERO
		return
	var phase := _stride / STRIDE_M
	camera.position = Vector3(
		sin(TAU * phase * 0.5 + (PI if footsteps % 2 == 1 else 0.0)) * BOB_SIDE * _bob,
		-absf(sin(PI * phase)) * BOB_HEIGHT * _bob - _dip, -sin(_lunge * PI) * 0.16)


func _sync_mouse_mode_to_ui() -> void:
	var ui_open := _is_ui_open()
	if ui_open and not _was_ui_open:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif _was_ui_open and not ui_open:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_was_ui_open = ui_open


var _peek: CanvasLayer  # scoreboard_peek.gd


func _is_ui_open() -> bool:
	if _peek != null and _peek.is_shown():
		return true
	if _call_ui != null and _call_ui.is_open():
		return true
	if _game_ui != null and _game_ui.is_blocking():
		return true
	if emote_wheel != null and emote_wheel.is_open():
		return true
	if emote_grid != null and emote_grid.is_open():
		return true
	if _options_ui != null and _options_ui.is_open():
		return true
	if interaction_handler != null and interaction_handler.has_method("is_modal_open") and interaction_handler.is_modal_open():
		return true
	return false


func _unhandled_input(event: InputEvent) -> void:
	# Fully defer to the open UI's own input handling, so the "click
	# recaptures the mouse" convenience below doesn't fight with clicking
	# its buttons.
	if _is_ui_open() or frozen:
		return

	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var sensitivity := mouse_sensitivity if mouse_sensitivity >= 0.0 else Controls.mouse_sensitivity()
		var dy: float = -event.relative.y if Controls.invert_y() else event.relative.y
		rotate_y(-event.relative.x * sensitivity)
		_pitch = clampf(
			_pitch - dy * sensitivity,
			deg_to_rad(-pitch_limit_degrees),
			deg_to_rad(pitch_limit_degrees)
		)
		head.rotation.x = _pitch

	if event.is_action_pressed("jump") and not event.is_echo():
		jump()
	elif event.is_action_pressed("shove") and not event.is_echo():
		shove()
	elif event.is_action_pressed("throw_cheese") and not event.is_echo() and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		throw_cheese()

	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event.is_action_pressed("interact") and not event.is_echo():
		if event is InputEventMouseButton and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		else:
			_try_interact()
	elif event is InputEventMouseButton and event.pressed:
		if Input.mouse_mode == Input.MOUSE_MODE_VISIBLE:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		elif event.button_index == MOUSE_BUTTON_LEFT:
			_try_interact()


## True when the feet left the floor.
func jump() -> bool:
	if not is_on_floor() or not is_physics_processing() or is_down():
		return false
	velocity.y = JUMP_SPEED * (0.8 if gravity_scale < 0.5 else 1.0)
	AudioManager.play("juice_jump")
	return true


func throw_cheese() -> bool:
	var camera: Camera3D = head.get_node("Camera3D")
	if not camera.current:
		return false
	return Cheese.find(self).throw_from(camera)


## Pushing the others (shove.gd): only in the shared house, where they are.
func shove() -> bool:
	var node := _shove_node()
	if node == null or is_down() or not is_physics_processing():
		return false
	if not node.push():
		return false
	_lunge = 1.0
	return true


func _shove_node() -> Node3D:
	var house := get_tree().get_first_node_in_group("house")
	return house.shove if house else null


## Pushed over: sent sliding at `velocity_` for `flight` s, on the ground
## until `down` s (no moving, no interacting; the phone's keys still work).
func knock_down(velocity_: Vector3, flight: float, down: float) -> void:
	falls += 1
	_knock = velocity_
	_flight_until_ms = Time.get_ticks_msec() + int(flight * 1000.0)
	_down_until_ms = Time.get_ticks_msec() + int(down * 1000.0)


func is_down() -> bool:
	return Time.get_ticks_msec() < _down_until_ms


## Blown away ("Sonnerie fantôme"): carried along `path`, through whatever
## stands in the way, then on my back until `down` seconds have passed.
func launch(path: Curve3D, flight: float, down: float) -> void:
	knock_down(Vector3.ZERO, flight, down)
	_path = path
	_path_from_ms = Time.get_ticks_msec()


func is_flying() -> bool:
	return _path != null


var _path: Curve3D
var _path_from_ms := 0


var falls := 0  # so far (tests)
var _knock := Vector3.ZERO
var _flight_until_ms := 0
var _down_until_ms := 0
var _lunge := 0.0  # 1 -> 0: my head goes with my push


## _input, not _unhandled_input: the microphone's key works everywhere, over
## the lobby or a mini-game's sheet too — except while typing.
func _input(event: InputEvent) -> void:
	if event.is_action_pressed("mute_mic") and not event.is_echo():
		if get_viewport().gui_get_focus_owner() is LineEdit:
			return
		VoiceChannel.set_muted(not VoiceChannel.muted)


func _physics_process(delta: float) -> void:
	if _path != null:
		var u := (Time.get_ticks_msec() - _path_from_ms) / float(maxi(_flight_until_ms - _path_from_ms, 1))
		global_position = _path.sample_baked(clampf(u, 0.0, 1.0) * _path.get_baked_length())
		velocity = Vector3.ZERO
		if u >= 1.0:
			_path = null
		return
	if not is_on_floor():
		velocity.y -= _gravity * gravity_scale * delta
		_fall_speed = maxf(_fall_speed, -velocity.y)
	elif not _was_on_floor:
		if _fall_speed > 1.5:
			_dip = clampf(_fall_speed * 0.022, 0.0, 0.16)
			AudioManager.play("step_" + _surface(), 2.0)
		_fall_speed = 0.0
	_was_on_floor = is_on_floor()

	if is_down():
		if Time.get_ticks_msec() > _flight_until_ms:
			_knock = _knock.move_toward(Vector3.ZERO, FRICTION * 0.5 * delta)
		velocity.x = _knock.x
		velocity.z = _knock.z
	elif Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and not frozen:
		var input_dir := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		var move_direction := (transform.basis * Vector3(input_dir.x, 0, input_dir.y)).normalized()
		var flat := Vector2(velocity.x, velocity.z)
		var wanted := Vector2(move_direction.x, move_direction.z) * move_speed
		var rate := AIR_ACCEL if not is_on_floor() else (FRICTION if wanted.is_zero_approx() else ACCEL)
		flat = flat.move_toward(wanted, rate * delta)
		velocity.x = flat.x
		velocity.z = flat.y
	else:
		# A UI (or Escape) is showing the cursor — freeze horizontal movement
		# but keep gravity/grounding active.
		velocity.x = 0.0
		velocity.z = 0.0

	move_and_slide()
	_update_footsteps(delta)


## From the distance really covered on the ground (whatever moved the body:
## the keyboard, or a test's move_and_slide); a teleport isn't a step.
func _update_footsteps(delta: float) -> void:
	var moved := global_position - _last_step_pos if _last_step_pos != Vector3.INF else Vector3.ZERO
	_last_step_pos = global_position
	var step := Vector2(moved.x, moved.z).length()
	if step > 1.0 or not is_on_floor() or step < 0.5 * delta or is_down():
		_stride = STRIDE_M * 0.6  # the first step comes quickly
		return
	_stride += step
	if _stride >= STRIDE_M:
		_stride -= STRIDE_M
		footsteps += 1
		AudioManager.play("step_" + _surface())


func _surface() -> String:
	return footstep_surface.call(global_position) if footstep_surface.is_valid() else "wood"
