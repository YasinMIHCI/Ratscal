extends Node
## VideoSettings (autoload, 2026-11-16): the display options of the
## "Affichage" tab (options_ui.gd) — field of view, film grain, vignette,
## glow, the lamp's shadows, vsync, frame-rate cap. Saved in
## user://settings.cfg, section [video] (AudioManager keeps [audio], Controls
## [controls], GameManager [game]).
##
## Who reads what:
##   - fov        player_look.gd (its camera is in the "player_camera" group)
##   - grain, vignette   DecorKit's screen effect: ONE cached ShaderMaterial,
##                its parameters are set here
##   - glow       DecorKit.add_environment() (WorldEnvironment nodes are in
##                the "world_env" group)
##   - shadows    DecorProps.hanging_lamp() (spots in the "shadow_lamp"
##                group); in the shared house, house.gd decides which room's
##                lamp casts them (refresh_visibility)
##   - vsync, max_fps    the window / the engine, here
## Every change applies at once to what's on screen.
##
## Headless runs (the dev tests) never read the file: defaults.

signal changed

const SETTINGS_PATH := "user://settings.cfg"
const SECTION := "video"
const FOV_MIN := 60.0
const FOV_MAX := 100.0
## 0 = no limit.
const FPS_CHOICES := [0, 30, 60, 120, 144, 240]
const GRAIN_AMOUNT := 0.07
const VIGNETTE_STRENGTH := 0.6
const DEFAULTS := {
	"fov": 75.0,
	"grain": true,
	"vignette": true,
	"glow": true,
	"shadows": true,
	"vsync": true,
	"max_fps": 0,
	# Comfort (2026-12-29): Juice reads the first two, player_look.gd the third.
	"screen_shake": true,
	"flashes": true,
	"head_bob": true,
	"ui_scale": 1.0,  # the size of every menu / HUD, on top of the 1600x900 canvas
}
const UI_SCALE_MIN := 0.7
## More than this and the tallest screens (8 players' scores and results) lose
## their buttons under the bottom edge: the canvas is 900 / scale high.
const UI_SCALE_MAX := 1.1

var settings: Dictionary = DEFAULTS.duplicate()
## Tests point this elsewhere.
var settings_path := SETTINGS_PATH


func _ready() -> void:
	if DisplayServer.get_name() != "headless":
		load_settings()


func load_settings() -> void:
	settings = DEFAULTS.duplicate()
	var cfg := ConfigFile.new()
	if cfg.load(settings_path) == OK:
		for key in DEFAULTS:
			settings[key] = _clean(key, cfg.get_value(SECTION, key, DEFAULTS[key]))
	apply()


func _clean(key: String, value: Variant) -> Variant:
	match key:
		"fov":
			return clampf(float(value), FOV_MIN, FOV_MAX)
		"max_fps":
			return int(value) if FPS_CHOICES.has(int(value)) else 0
		"ui_scale":
			return clampf(float(value), UI_SCALE_MIN, UI_SCALE_MAX)
	return bool(value)


func set_setting(key: String, value: Variant) -> void:
	if not DEFAULTS.has(key):
		return
	value = _clean(key, value)
	if settings[key] == value:
		return
	settings[key] = value
	apply()
	var cfg := ConfigFile.new()
	cfg.load(settings_path)  # keep the other sections
	cfg.set_value(SECTION, key, value)
	cfg.save(settings_path)
	changed.emit()


func reset_settings() -> void:
	for key in DEFAULTS:
		set_setting(key, DEFAULTS[key])


func fov() -> float:
	return float(settings["fov"])


func shadows() -> bool:
	return bool(settings["shadows"])


func glow() -> bool:
	return bool(settings["glow"])


## Everything, to what exists now. New scenes read the settings as they build.
func apply() -> void:
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_vsync_mode(
			DisplayServer.VSYNC_ENABLED if settings["vsync"] else DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = int(settings["max_fps"])
	apply_screen_fx()
	if not is_inside_tree():
		return
	if DisplayServer.get_name() != "headless":
		get_window().content_scale_factor = float(settings["ui_scale"])
	for camera in get_tree().get_nodes_in_group("player_camera"):
		camera.fov = fov()
	for node in get_tree().get_nodes_in_group("world_env"):
		if node.environment:
			node.environment.glow_enabled = glow()
	var house := get_tree().get_first_node_in_group("house")
	if house != null:
		house.refresh_visibility(true)  # the lamp of the room I'm in
	else:
		for spot in get_tree().get_nodes_in_group("shadow_lamp"):
			spot.shadow_enabled = shadows()


## The grain / vignette of DecorKit's screen effect (one shared material).
func apply_screen_fx() -> void:
	var material: ShaderMaterial = load("res://scripts/decor/decor_kit.gd").screen_fx_material()
	material.set_shader_parameter("grain_amount", GRAIN_AMOUNT if settings["grain"] else 0.0)
	material.set_shader_parameter("vignette_strength", VIGNETTE_STRENGTH if settings["vignette"] else 0.0)
