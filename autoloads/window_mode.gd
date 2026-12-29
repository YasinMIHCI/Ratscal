extends Node
## Window mode: the game starts fullscreen (project setting
## display/window/size/mode = 3, borderless fullscreen — Alt+Tab friendly);
## F11 (Controls action "fullscreen") toggles fullscreen / windowed anywhere (menu, room, mini-games).
## _input, not _unhandled_input: a focused button or an open UI can't
## swallow it. Dev harnesses that need a fixed-size window call
## force_windowed().

const WINDOWED_SIZE := Vector2i(1152, 648)


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("fullscreen") and not event.is_echo():
		toggle_fullscreen()
		get_viewport().set_input_as_handled()


func toggle_fullscreen() -> void:
	if get_window().mode == Window.MODE_FULLSCREEN or get_window().mode == Window.MODE_EXCLUSIVE_FULLSCREEN:
		force_windowed()
	else:
		get_window().mode = Window.MODE_FULLSCREEN


func force_windowed(size := WINDOWED_SIZE) -> void:
	var window := get_window()
	window.mode = Window.MODE_WINDOWED
	window.size = size
	window.move_to_center()
