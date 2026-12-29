extends CanvasLayer
## The in-game menu (owner, 2026-10-19): Escape (or O, Controls action
## "options") opens it in every scene with a player; Escape closes it.
## Left: REPRENDRE, QUITTER LA PARTIE (back to the main menu without
## quitting the program — NetworkManager.leave_session()), QUITTER LE JEU.
## Right: every setting, the same tabs as the main menu's OPTIONS
## (Son / Commandes / Affichage, options_ui.gd make_tabs()). The match does
## NOT pause (it's networked): the menu says so.
##
## Created by the shared player controller (player_look.gd), listed in its
## _is_ui_open() (modal: cursor shown, camera frozen; the full-rect root
## STOPs the mouse, CLAUDE.md §5). Escape only OPENS it when no other
## window is open (the phone, a mini-game's sheet, the dances wheel close
## themselves on Escape); the lobby / scoreboard overlay doesn't count: the
## menu goes over it. Leaving / quitting asks for a second click (and warns
## the host that leaving ends the game for everyone).

const UiStyle := preload("res://scripts/ui_style.gd")
const OptionsUi := preload("res://scripts/options_ui.gd")

var _modal: Control
var _leave_btn: Button
var _quit_btn: Button
var _armed := ""  # "leave" / "quit": waiting for the confirming click


func _ready() -> void:
	layer = 7  # above the phone (6) and the match overlay (5)
	_modal = Control.new()
	_modal.name = "PauseMenu"
	_modal.set_anchors_preset(Control.PRESET_FULL_RECT)
	_modal.theme = UiStyle.theme()
	_modal.mouse_filter = Control.MOUSE_FILTER_STOP
	_modal.visible = false
	add_child(_modal)
	var dim := ColorRect.new()  # the world behind, darkened
	dim.color = Color(0, 0, 0, 0.45)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_modal.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_modal.add_child(center)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiStyle.panel_box(UiStyle.TEAL, Color(UiStyle.PANEL, 0.97), 22))
	center.add_child(panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 22)
	panel.add_child(row)

	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 260
	left.add_theme_constant_override("separation", 12)
	row.add_child(left)
	left.add_child(UiStyle.title("MENU", UiStyle.TEAL, 52))
	left.add_child(UiStyle.body("La partie continue pendant ce menu.", UiStyle.TEXT_DIM, 20))
	left.add_child(_button("ResumeButton", "REPRENDRE [Échap]", UiStyle.OK, close))
	_leave_btn = _button("LeaveButton", "", UiStyle.ACCENT, _on_leave_pressed)
	left.add_child(_leave_btn)
	_quit_btn = _button("QuitButton", "", UiStyle.DANGER, _on_quit_pressed)
	left.add_child(_quit_btn)
	var hint := UiStyle.body("", UiStyle.TEXT_DIM, 20)
	hint.name = "Hint"
	left.add_child(hint)

	_row = row
	_refresh_buttons()


var _row: HBoxContainer
var _tabs: TabContainer

## The settings are built the first time the menu opens: every scene creates
## this overlay, and they cost 60 ms.
func _build_tabs() -> void:
	if _tabs:
		return
	_tabs = OptionsUi.make_tabs()
	_tabs.custom_minimum_size = Vector2(600, 0)
	_row.add_child(_tabs)


func _button(node_name: String, text: String, accent: Color, action: Callable) -> Button:
	var b := Button.new()
	b.name = node_name
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size.y = 48
	b.add_theme_font_size_override("font_size", 26)
	UiStyle.style_button(b, accent)
	b.pressed.connect(action)
	return b


func is_open() -> bool:
	return _modal.visible


func open() -> void:
	if not _modal.visible:
		_build_tabs()
		_modal.visible = true
		Juice.open_window(_modal)
		_armed = ""
		_refresh_buttons()
		AudioManager.play("ui_open")


func close() -> void:
	if _modal.visible:
		_modal.visible = false
		_armed = ""
		AudioManager.play("ui_close")


## Leaves the game, back to the main menu (a second click confirms).
func _on_leave_pressed() -> void:
	if _armed != "leave":
		_armed = "leave"
		_refresh_buttons()
		return
	close()
	NetworkManager.leave_session()


## Quits the program (a second click confirms). NetworkManager._exit_tree
## closes the EOS lobby on the way out.
func _on_quit_pressed() -> void:
	if _armed != "quit":
		_armed = "quit"
		_refresh_buttons()
		return
	get_tree().quit()


func _refresh_buttons() -> void:
	var host := multiplayer.get_unique_id() == 1
	_leave_btn.text = "CONFIRMER ?" if _armed == "leave" else "QUITTER LA PARTIE"
	_leave_btn.disabled = not NetworkManager.in_session()
	_quit_btn.text = "CONFIRMER ?" if _armed == "quit" else "QUITTER LE JEU"
	var hint: Label = _modal.find_child("Hint", true, false)
	if _armed == "leave":
		hint.text = "Vous êtes l'hôte : la partie s'arrête pour tout le monde." if host else "Retour au menu principal."
	elif _armed == "quit":
		hint.text = "Fermer Ratscal."
	else:
		hint.text = ""
	hint.add_theme_color_override("font_color", UiStyle.DANGER if _armed != "" else UiStyle.TEXT_DIM)


## _input: before the GUI and the player controller. The controls tab
## waiting for a key gets it first (a deeper node), so Escape there cancels
## the binding, not the menu.
func _input(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo():
		return
	var escape: bool = event is InputEventKey and event.keycode == KEY_ESCAPE
	if not escape and not event.is_action_pressed("options"):
		return
	if is_open():
		close()
	elif escape and _other_window_open():
		return  # its own Escape closes it
	else:
		open()
	get_viewport().set_input_as_handled()


## Another modal window of the player (not the lobby / scoreboard overlay,
## which the menu simply covers).
func _other_window_open() -> bool:
	var player := get_parent()
	if player == null or not player.has_method("_is_ui_open"):
		return false
	if player._call_ui != null and player._call_ui.is_open():
		return true
	if player.emote_wheel != null and player.emote_wheel.is_open():
		return true
	if player.emote_grid != null and player.emote_grid.is_open():
		return true
	var handler: Node = player.interaction_handler
	return handler != null and handler.has_method("is_modal_open") and handler.is_modal_open()
