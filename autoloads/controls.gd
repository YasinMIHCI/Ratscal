extends Node
## Controls (7th autoload, 2026-10-19, owner: "bind ses touches et sa
## sensibilité"): every key of the game is an InputMap action, rebindable in
## the options (scripts/controls_ui.gd), plus the mouse sensitivity and
## invert Y. Saved in user://settings.cfg, section [controls] (AudioManager
## keeps [audio], GameManager [game]).
##
## Code reads actions, never keycodes: event.is_action_pressed("interact"),
## Input.is_action_pressed("scoreboard"). Escape stays fixed (it closes
## every window). The dev tests send keycode events (KEY_E, KEY_F...): they
## match the default bindings below.
##
## A binding is ONE key or mouse button per action ("key:69", "mouse:2");
## the defaults may have several (Z and W both walk forward: AZERTY and
## QWERTY). Rebinding replaces them all with the new one.

signal changed

const SETTINGS_PATH := "user://settings.cfg"
const SECTION := "controls"
## Base radians per mouse pixel; the "sensitivity" setting multiplies it.
const BASE_SENSITIVITY := 0.003
const SENSITIVITY_MIN := 0.1
const SENSITIVITY_MAX := 3.0
const NONE := "none"  # a binding taken away by another action: no input

## [action, label, default keys (a "mouse:N" string = a mouse button)].
## move_* also exist in project.godot (the
## editor); these defaults replace them at startup.
const ACTIONS := [
	["move_forward", "Avancer", [KEY_Z, KEY_W]],
	["move_back", "Reculer", [KEY_S]],
	["move_left", "Aller à gauche", [KEY_Q, KEY_A]],
	["move_right", "Aller à droite", [KEY_D]],
	["jump", "Sauter", [KEY_SPACE]],
	["throw_cheese", "Lancer du fromage", [KEY_T, "mouse:2"]],
	["shove", "Pousser un autre rat", [KEY_C]],
	["interact", "Interagir (téléphone, portes, boutons...)", [KEY_E]],
	["phone_answer", "Décrocher", [KEY_F]],
	["phone_hangup", "Raccrocher / refuser", [KEY_G]],
	["mute_mic", "Couper / rouvrir mon micro", [KEY_M]],
	["shoot_self", "Roulette : tirer sur soi", [KEY_R]],
	["spectate", "Roulette, mort : regarder le hall", [KEY_V]],
	["scoreboard", "Scores (maintenir en jeu)", [KEY_TAB]],
	["emotes", "Roue des emotes (maintenir)", [KEY_CTRL]],
	["emote_grid", "Grille des emotes", [KEY_H]],
	["options", "Options", [KEY_O]],
	["skip_cinematic", "Passer la cinématique (maintenir)", [KEY_SPACE]],
	["fullscreen", "Plein écran", [KEY_F11]],
]

## These may have the same key: never used at the same time.
const MAY_SHARE := ["jump", "skip_cinematic"]
const KEY_NAMES := {
	KEY_SPACE: "Espace", KEY_ENTER: "Entrée", KEY_KP_ENTER: "Entrée (pavé)", KEY_SHIFT: "Maj",
	KEY_CAPSLOCK: "Verr. maj", KEY_BACKSPACE: "Retour arrière", KEY_DELETE: "Suppr", KEY_INSERT: "Inser",
	KEY_HOME: "Début", KEY_END: "Fin", KEY_PAGEUP: "Page préc.", KEY_PAGEDOWN: "Page suiv.",
	KEY_UP: "Haut", KEY_DOWN: "Bas", KEY_LEFT: "Gauche", KEY_RIGHT: "Droite",
}

## sensitivity: multiplier of BASE_SENSITIVITY; invert_y: mouse up = look down.
var settings := {"sensitivity": 1.0, "invert_y": false}
## action -> the saved binding ("" = the defaults).
var _bindings: Dictionary = {}
var settings_path := SETTINGS_PATH


func _ready() -> void:
	load_settings()


func load_settings() -> void:
	settings = {"sensitivity": 1.0, "invert_y": false}
	_bindings = {}
	var cfg := ConfigFile.new()
	if cfg.load(settings_path) == OK:
		settings["sensitivity"] = clampf(float(cfg.get_value(SECTION, "sensitivity", 1.0)), SENSITIVITY_MIN, SENSITIVITY_MAX)
		settings["invert_y"] = bool(cfg.get_value(SECTION, "invert_y", false))
		for row in ACTIONS:
			var saved: String = str(cfg.get_value(SECTION, "bind_" + row[0], ""))
			if saved == NONE or _event_from_text(saved) != null:
				_bindings[row[0]] = saved
	_apply()


func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.load(settings_path)  # keep the other sections
	if cfg.has_section(SECTION):
		cfg.erase_section(SECTION)
	cfg.set_value(SECTION, "sensitivity", settings["sensitivity"])
	cfg.set_value(SECTION, "invert_y", settings["invert_y"])
	for action in _bindings:
		cfg.set_value(SECTION, "bind_" + action, _bindings[action])
	cfg.save(settings_path)


func _apply() -> void:
	for row in ACTIONS:
		var action: String = row[0]
		if not InputMap.has_action(action):
			InputMap.add_action(action, 0.2)
		InputMap.action_erase_events(action)
		if _bindings.has(action):
			if _bindings[action] != NONE:
				InputMap.action_add_event(action, _event_from_text(_bindings[action]))
		else:
			for key in row[2]:
				# A key the player gave to something else stays theirs (a new
				# action's default must not land on it).
				if not _taken(_default_text(key), action):
					InputMap.action_add_event(action, _event_from_text(_default_text(key)))
	changed.emit()


## Has the player bound `text` to another action than `action`?
func _taken(text: String, action: String) -> bool:
	for other in _bindings:
		if other != action and _bindings[other] == text and not _share(other, action):
			return true
	return false


static func _share(a: String, b: String) -> bool:
	return a in MAY_SHARE and b in MAY_SHARE


# =======================================================================
# API
# =======================================================================

## Radians per mouse pixel, for the camera.
func mouse_sensitivity() -> float:
	return BASE_SENSITIVITY * float(settings["sensitivity"])


func invert_y() -> bool:
	return bool(settings["invert_y"])


func set_setting(key: String, value: Variant) -> void:
	match key:
		"sensitivity":
			settings[key] = clampf(float(value), SENSITIVITY_MIN, SENSITIVITY_MAX)
		"invert_y":
			settings[key] = bool(value)
		_:
			return
	save_settings()
	changed.emit()


## Binds `action` to the key / mouse button of `event` (one input). Any
## other action that used that same input loses it (an action left with
## nothing shows "—" until rebound or reset).
func rebind(action: String, event: InputEvent) -> void:
	var text := _event_to_text(event)
	if text.is_empty() or not _is_known(action):
		return
	for other in _bindings.keys():
		if other != action and _bindings[other] == text and not _share(other, action):
			_bindings[other] = NONE
	# A default binding of another action using that input is taken away too.
	for row in ACTIONS:
		if row[0] != action and not _bindings.has(row[0]) and not _share(row[0], action):
			for key in row[2]:
				if text == _default_text(key):
					var keep: Array = row[2].filter(func(k): return _default_text(k) != text)
					_bindings[row[0]] = _default_text(keep[0]) if not keep.is_empty() else NONE
	_bindings[action] = text
	_apply()
	save_settings()


func reset_defaults() -> void:
	_bindings = {}
	settings = {"sensitivity": 1.0, "invert_y": false}
	_apply()
	save_settings()


## What to print for an action's binding: "E", "Tab", "Clic droit", "Z / W".
func key_name(action: String) -> String:
	if not InputMap.has_action(action):
		return "?"
	var names: Array[String] = []
	for event in InputMap.action_get_events(action):
		names.append(event_name(event))
	return " / ".join(names) if not names.is_empty() else "—"


## "{interact} sur la radio" -> "E sur la radio", with the key actually bound.
func fill(text: String) -> String:
	for row in ACTIONS:
		if text.contains("{" + row[0] + "}"):
			text = text.replace("{" + row[0] + "}", key_name(row[0]))
	return text


static func event_name(event: InputEvent) -> String:
	if event is InputEventKey:
		var code: Key = event.keycode if event.keycode != KEY_NONE else event.physical_keycode
		if KEY_NAMES.has(code):
			return KEY_NAMES[code]
		return OS.get_keycode_string(code) if code != KEY_NONE else "?"
	if event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_LEFT: return "Clic gauche"
			MOUSE_BUTTON_RIGHT: return "Clic droit"
			MOUSE_BUTTON_MIDDLE: return "Clic molette"
			MOUSE_BUTTON_WHEEL_UP: return "Molette haut"
			MOUSE_BUTTON_WHEEL_DOWN: return "Molette bas"
			_: return "Souris %d" % event.button_index
	return "?"


## A default of ACTIONS as a binding's text: KEY_E -> "key:69".
static func _default_text(key: Variant) -> String:
	return key if key is String else "key:%d" % int(key)


func _is_known(action: String) -> bool:
	for row in ACTIONS:
		if row[0] == action:
			return true
	return false


static func _event_to_text(event: InputEvent) -> String:
	if event is InputEventKey:
		var code: Key = event.keycode if event.keycode != KEY_NONE else event.physical_keycode
		return "key:%d" % code if code != KEY_NONE else ""
	if event is InputEventMouseButton:
		return "mouse:%d" % event.button_index
	return ""


static func _event_from_text(text: String) -> InputEvent:
	var parts := text.split(":")
	if parts.size() != 2 or not parts[1].is_valid_int():
		return null
	if parts[0] == "key":
		var event := InputEventKey.new()
		event.keycode = int(parts[1]) as Key
		return event
	if parts[0] == "mouse":
		var mouse := InputEventMouseButton.new()
		mouse.button_index = int(parts[1]) as MouseButton
		return mouse
	return null
