extends CanvasLayer
## Juice (autoload, 2026-12-29): every bit of "game feel" shared by the whole
## game, in one place — screen shake, flashes, confetti, big stamped banners,
## the "+3" that flies up, toasts, the red heartbeat of the last seconds, the
## cheese on my screen, buttons that react under the mouse.
##
##     Juice.banner("C'EST PARTI !", UiStyle.GOLD)
##     Juice.points(3, "le plus proche")       # what I just won / lost
##     Juice.toast("Appel manqué de Bob")
##     Juice.shake(0.4); Juice.flash(UiStyle.DANGER, 0.35)
##
## Purely local and cosmetic: nothing is networked, nothing here decides
## anything. Mini-games mostly go through scripts/round_juice.gd (start,
## last seconds, time up, my result), which calls this.
##
## Rules it follows (docs/AUDIT_2026-12.md): the feedback says what happened
## (won / lost / nothing), entrances ease out, nothing disappears abruptly,
## impacts are short, and the strongest effects are kept for the rare
## moments. No Engine.time_scale tricks: the game is networked.
##
## Options (VideoSettings, "Affichage"): screen_shake, flashes. Headless (the
## dev tests) nothing is drawn, but every call is counted in `counts`.

const UiStyle := preload("res://scripts/ui_style.gd")

const CONFETTI_COLORS := [Color("ff3d61"), Color("5ee0c8"), Color("f2c14e"), Color("6fd38f"), Color("ecdfc8"), Color("b07cff")]
## Shake: "trauma" 0..1, falling by SHAKE_DECAY per second; the offset goes
## with its square, so small knocks stay small.
const SHAKE_DECAY := 1.5
const SHAKE_OFFSET := 0.09  # camera h/v offset (m) at full trauma
const SHAKE_ROLL := 0.035  # radians
const TOAST_SECONDS := 4.0
const MAX_TOASTS := 4

const TENSION_SHADER := """
shader_type canvas_item;
uniform float level = 0.0;
uniform vec3 tint = vec3(0.75, 0.02, 0.06);

void fragment() {
	float d = length((UV - vec2(0.5)) * vec2(1.0, 0.9)) * 1.55;
	float edge = smoothstep(0.62, 1.15, d);
	COLOR = vec4(tint, edge * level);
}
"""

## name of the effect -> how many times it was asked for (tests).
var counts: Dictionary = {}
## Drawing at all: false headless.
var enabled := DisplayServer.get_name() != "headless"

var _scene: Node
var _trauma := 0.0
var _noise := FastNoiseLite.new()
var _shaken: Camera3D  # the camera I moved last frame (put back when it changes)
var _flash: ColorRect
var _flash_tween: Tween
var _tension: ColorRect
var _tension_level := 0.0
var _tension_kick := 0.0
var _splats: Control
var _particles: Node2D
var _banner_box: VBoxContainer
var _banner: Label
var _banner_sub: Label
var _banner_tween: Tween
var _points_root: Control
var _toasts: VBoxContainer
var _dot: Texture2D


func _ready() -> void:
	layer = 40  # over every HUD and window (<= 7), under Transition (100)
	process_mode = Node.PROCESS_MODE_ALWAYS
	_noise.frequency = 1.0
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	get_tree().node_added.connect(_on_node_added)
	if enabled:
		build()


## The layers the effects are drawn on (not headless, unless a test asks).
func build() -> void:
	if _tension:
		return
	_tension = _full_rect(ColorRect.new())
	var shader := Shader.new()
	shader.code = TENSION_SHADER
	var material := ShaderMaterial.new()
	material.shader = shader
	_tension.material = material
	_tension.visible = false
	_splats = _full_rect(Control.new())
	_flash = _full_rect(ColorRect.new())
	_flash.color = Color(1, 1, 1, 0)
	_particles = Node2D.new()
	add_child(_particles)
	_points_root = _full_rect(Control.new())

	_banner_box = VBoxContainer.new()
	_banner_box.theme = UiStyle.theme()
	_banner_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	_banner_box.anchor_bottom = BANNER_Y * 2.0  # centered between the TV band and the rooms' bubble
	_banner_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_banner_box.add_theme_constant_override("separation", -6)
	_banner_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_box.visible = false
	add_child(_banner_box)
	_banner = UiStyle.hud_label(104)
	_banner.add_theme_constant_override("outline_size", 22)
	_banner_box.add_child(_banner)
	_banner_sub = UiStyle.hud_label(38)
	_banner_sub.add_theme_constant_override("outline_size", 12)
	_banner_box.add_child(_banner_sub)

	_toasts = VBoxContainer.new()
	_toasts.theme = UiStyle.theme()
	_toasts.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_toasts.offset_left = -470
	_toasts.offset_right = -18
	_toasts.offset_top = 18
	_toasts.add_theme_constant_override("separation", 8)
	_toasts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_toasts)

	var img := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	img.fill(Color.WHITE)
	_dot = ImageTexture.create_from_image(img)


func _full_rect(c: Control) -> Control:
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(c)
	return c


func _count(what: String) -> void:
	counts[what] = int(counts.get(what, 0)) + 1


func count(what: String) -> int:
	return int(counts.get(what, 0))


func _screen() -> Vector2:
	return get_viewport().get_visible_rect().size


## Everything off (a scene change, leaving the session).
func clear() -> void:
	set_tension(0.0)
	_trauma = 0.0
	if not enabled:
		return
	if _banner_tween:
		_banner_tween.kill()
	_banner_box.visible = false
	for root in [_splats, _points_root, _particles]:
		for c in root.get_children():
			c.queue_free()


# =======================================================================
# Shake + flash
# =======================================================================

## 0.15 = a tap, 0.4 = a blow, 0.8 = an explosion in my hands.
func shake(amount: float) -> void:
	_count("shake")
	if enabled and VideoSettings.settings["screen_shake"]:
		_trauma = minf(_trauma + amount, 1.0)


func flash(color: Color, alpha := 0.35, seconds := 0.3) -> void:
	_count("flash")
	if not enabled or not VideoSettings.settings["flashes"]:
		return
	if _flash_tween:
		_flash_tween.kill()
	_flash.color = Color(color, alpha)
	_flash_tween = create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_flash_tween.tween_property(_flash, "color:a", 0.0, seconds)


func _process(delta: float) -> void:
	if get_tree().current_scene != _scene:
		_scene = get_tree().current_scene
		if _scene != null:
			clear()  # nothing of the last scene hangs over the next one
	if not enabled:
		return
	_update_shake(delta)
	_update_tension(delta)


func _update_shake(delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if _shaken != null and is_instance_valid(_shaken) and (_shaken != camera or _trauma <= 0.0):
		_shaken.h_offset = 0.0
		_shaken.v_offset = 0.0
		_shaken.rotation.z = 0.0
		_shaken = null
	if _trauma <= 0.0 or camera == null:
		return
	_shaken = camera
	var power := _trauma * _trauma
	var t := Time.get_ticks_msec() / 1000.0 * 22.0
	camera.h_offset = _noise.get_noise_2d(t, 0.0) * SHAKE_OFFSET * power * 2.0
	camera.v_offset = _noise.get_noise_2d(t, 50.0) * SHAKE_OFFSET * power * 2.0
	camera.rotation.z = _noise.get_noise_2d(t, 100.0) * SHAKE_ROLL * power * 2.0
	_trauma = maxf(_trauma - SHAKE_DECAY * delta, 0.0)


# =======================================================================
# Tension: the red edges that beat during the last seconds
# =======================================================================

## 0 = off, 1 = the very last second. beat() makes them jump once.
func set_tension(level: float) -> void:
	_tension_level = clampf(level, 0.0, 1.0)


func tension() -> float:
	return _tension_level


func beat() -> void:
	_count("beat")
	_tension_kick = 1.0


func _update_tension(delta: float) -> void:
	_tension_kick = move_toward(_tension_kick, 0.0, delta * 2.2)
	var shown: float = _tension.get_meta("shown", 0.0)
	shown = move_toward(shown, _tension_level, delta * 1.5)
	_tension.set_meta("shown", shown)
	_tension.visible = shown > 0.005
	if _tension.visible:
		_tension.material.set_shader_parameter("level", shown * (0.35 + 0.55 * _tension_kick))


# =======================================================================
# Banner: a few big words stamped on the screen
# =======================================================================

func banner_up() -> bool:
	return _banner_box != null and _banner_box.visible


## Its middle, as a part of the screen's height.
const BANNER_Y := 0.205

func banner(text: String, color := UiStyle.TEXT, sub := "", hold := 1.1, sound := "juice_slam") -> void:
	_count("banner")
	set_meta("last_banner", text)
	if sound != "":
		AudioManager.play(sound)
	if not enabled:
		return
	if _banner_tween:
		_banner_tween.kill()
	_banner.text = text
	# A long line shrinks rather than leaving the screen.
	var width := _screen().x * 0.92
	var size := 92
	var font := _banner.get_theme_font("font")
	while size > 40 and font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > width:
		size -= 4
	_banner.add_theme_font_size_override("font_size", size)
	_banner.add_theme_color_override("font_color", color)
	_banner_sub.text = sub
	_banner_sub.visible = not sub.is_empty()
	_banner_box.visible = true
	_banner_box.modulate = Color(1, 1, 1, 0)
	_banner_box.pivot_offset = Vector2(_screen().x / 2.0, _screen().y * BANNER_Y)
	_banner_box.scale = Vector2.ONE * 1.9
	_banner_box.rotation = randf_range(-0.03, 0.03)
	_banner_tween = create_tween()
	_banner_tween.tween_property(_banner_box, "modulate:a", 1.0, 0.07)
	_banner_tween.parallel().tween_property(_banner_box, "scale", Vector2.ONE, 0.26).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_banner_tween.tween_property(_banner_box, "scale", Vector2.ONE * 1.04, hold)
	_banner_tween.tween_property(_banner_box, "scale", Vector2(1.3, 0.6), 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_banner_tween.parallel().tween_property(_banner_box, "modulate:a", 0.0, 0.16)
	_banner_tween.tween_callback(func(): _banner_box.visible = false)


# =======================================================================
# My result: "+3" (or "-2", or nothing), the screen that goes with it
# =======================================================================

const POINTS_X := 0.835  # the middle of the "+3", in screen widths

## `big` = the best possible outcome (the fanfare). `factor` = the round's
## multiplier, already in `n`: 6 with a factor of 2 is counted "3, x2, 6".
## The counting itself: score_tally.gd.
func points(n: int, reason := "", big := false, factor := 1) -> void:
	_count("points_won" if n > 0 else ("points_lost" if n < 0 else "points_none"))
	set_meta("last_points", n)
	var sound := "ui_back"
	if n > 0:
		sound = "juice_bigwin" if big else "juice_win"
	elif n < 0:
		sound = "juice_lose"
	if not enabled:
		AudioManager.play(sound)
		return
	var tally := Control.new()
	tally.name = "Tally"
	tally.set_script(load("res://scripts/score_tally.gd"))  # before add_child (CLAUDE.md §5)
	tally.points = n / maxi(factor, 1)
	tally.factor = maxi(factor, 1)
	tally.reason = reason
	tally.big = big
	tally.final_sound = sound
	# On the right: the middle is where the games tell the result (the room's
	# bubble, the verdict under it), the left has the player lists.
	tally.position = Vector2(_screen().x * POINTS_X - 235.0, _screen().y * 0.3)
	_points_root.add_child(tally)


## Squares of colored paper from both bottom corners. `strength` 0..1.
func confetti(strength := 1.0) -> void:
	_count("confetti")
	if not enabled:
		return
	var size := _screen()
	for side in [0, 1]:
		var p := CPUParticles2D.new()
		p.texture = _dot
		p.position = Vector2(-10 if side == 0 else size.x + 10, size.y * 0.92)
		p.amount = maxi(int(90 * strength), 12)
		p.one_shot = true
		p.explosiveness = 0.93
		p.lifetime = 2.6
		p.direction = Vector2(0.62 if side == 0 else -0.62, -1.0)
		p.spread = 24.0
		p.gravity = Vector2(0, size.y * 0.95)
		p.initial_velocity_min = size.y * 0.75
		p.initial_velocity_max = size.y * 1.5
		p.damping_min = 40.0
		p.damping_max = 160.0
		p.angular_velocity_min = -540.0
		p.angular_velocity_max = 540.0
		p.angle_max = 360.0
		p.scale_amount_min = 0.8
		p.scale_amount_max = 2.4
		var ramp := Gradient.new()
		ramp.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CONSTANT
		ramp.offsets = PackedFloat32Array(range(CONFETTI_COLORS.size()).map(func(i): return float(i) / CONFETTI_COLORS.size()))
		ramp.colors = PackedColorArray(CONFETTI_COLORS)
		p.color_initial_ramp = ramp
		var fade := Gradient.new()
		fade.set_color(0, Color.WHITE)
		fade.add_point(0.8, Color.WHITE)
		fade.set_color(fade.get_point_count() - 1, Color(1, 1, 1, 0))
		p.color_ramp = fade
		_particles.add_child(p)
		p.emitting = true
		p.finished.connect(p.queue_free)


# =======================================================================
# Toasts: small news, top right
# =======================================================================

func toast(text: String, color := UiStyle.TEAL, seconds := TOAST_SECONDS, sound := "juice_pop") -> void:
	_count("toast")
	set_meta("last_toast", text)
	if sound != "":
		AudioManager.play(sound)
	if not enabled:
		return
	while _toasts.get_child_count() >= MAX_TOASTS:
		var oldest := _toasts.get_child(0)
		_toasts.remove_child(oldest)
		oldest.queue_free()
	var holder := PanelContainer.new()
	var sb := UiStyle.panel_box(color, Color(UiStyle.PANEL, 0.94), 10)
	sb.border_width_left = 8
	holder.add_theme_stylebox_override("panel", sb)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.size_flags_horizontal = Control.SIZE_SHRINK_END
	var label := UiStyle.body(text, UiStyle.TEXT, 24)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	label.custom_minimum_size.x = 400
	holder.add_child(label)
	_toasts.add_child(holder)
	holder.modulate.a = 0.0
	var tween := holder.create_tween()
	tween.tween_property(holder, "modulate:a", 1.0, 0.15)
	tween.tween_interval(seconds)
	tween.tween_property(holder, "modulate:a", 0.0, 0.35)
	tween.tween_callback(holder.queue_free)


# =======================================================================
# Something thrown in my face (cheese.gd)
# =======================================================================

func splat(color := Color(0.96, 0.74, 0.16), seconds := 2.6) -> void:
	_count("splat")
	AudioManager.play("juice_splat")
	shake(0.45)
	if not enabled:
		return
	var blob := Control.new()
	blob.set_script(load("res://scripts/splat_blob.gd"))
	blob.color = color
	blob.seconds = seconds
	blob.position = Vector2(_screen().x * randf_range(0.3, 0.7), _screen().y * randf_range(0.28, 0.6))
	_splats.add_child(blob)


# =======================================================================
# Helpers for any Control
# =======================================================================

## A quick jump in size (a value just changed).
func punch(c: Control, amount := 0.25, seconds := 0.28) -> void:
	_count("punch")
	if not enabled or c == null or not c.is_inside_tree():
		return
	c.pivot_offset = c.size / 2.0
	c.scale = Vector2.ONE * (1.0 + amount)
	var tween := c.create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(c, "scale", Vector2.ONE, seconds)


## Appears by growing (panels, rows): call right after adding it.
func pop_in(c: Control, delay := 0.0, from := 0.82) -> void:
	_count("pop_in")
	if not enabled or c == null or not c.is_inside_tree():
		return
	c.modulate.a = 0.0
	var tween := c.create_tween()
	# The container lays it out first (it resets scale when it does).
	tween.tween_interval(maxf(delay, 0.02))
	tween.tween_callback(func():
		c.pivot_offset = c.size / 2.0
		c.scale = Vector2.ONE * from)
	tween.tween_property(c, "scale", Vector2.ONE, 0.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(c, "modulate:a", 1.0, 0.12)


## A window has just been shown (`modal` = its full-rect root): its panel pops.
func open_window(modal: Control) -> void:
	if not enabled or modal == null:
		return
	var panels := modal.find_children("*", "PanelContainer", true, false)
	pop_in(panels[0] if not panels.is_empty() else modal, 0.0, 0.88)


## A 3D thing that has just been touched.
func punch_3d(n: Node3D, amount := 0.12, seconds := 0.25) -> void:
	_count("punch_3d")
	if not enabled or n == null or not n.is_inside_tree():
		return
	var base: Vector3 = n.get_meta("juice_scale", n.scale)
	n.set_meta("juice_scale", base)
	n.scale = base * (1.0 + amount)
	var tween := n.create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(n, "scale", base, seconds)


# =======================================================================
# Every button of the game answers the mouse (like AudioManager's clicks)
# =======================================================================

func _on_node_added(node: Node) -> void:
	if not enabled or not node is BaseButton or node.has_meta("_ui_juice") or node is CheckBox:
		return
	node.set_meta("_ui_juice", true)
	node.mouse_entered.connect(func(): _button_to(node, 1.045, 0.1))
	node.mouse_exited.connect(func(): _button_to(node, 1.0, 0.12))
	node.button_down.connect(func(): _button_to(node, 0.94, 0.05))
	node.button_up.connect(func(): _button_to(node, 1.045 if node.is_hovered() else 1.0, 0.16))


func _button_to(b: BaseButton, scale_to: float, seconds: float) -> void:
	if not is_instance_valid(b) or not b.is_inside_tree() or (b.disabled and scale_to != 1.0):
		return
	b.pivot_offset = b.size / 2.0
	var tween := b.create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(b, "scale", Vector2.ONE * scale_to, seconds)
