extends RefCounted
## Lo-fi retro look shared by every 2D surface (graphics overhaul, 2026-10):
## main menu, phone (call_ui), match overlay (game_ui), mini-game HUDs,
## the "Appuyez sur E" prompt. Near-black panels with square corners and a
## hard drop shadow, paper-cream text in VT323, the phone's red-pink as the
## accent (same palette as the 3D decor, scripts/decor/decor_kit.gd).
##
## Static functions only:
##     const UiStyle := preload("res://scripts/ui_style.gd")
##     some_root_control.theme = UiStyle.theme()   # font, sizes, defaults
##     UiStyle.style_button(button, UiStyle.ACCENT)

const DecorKit := preload("res://scripts/decor/decor_kit.gd")

const BG := Color("0b0809")
const PANEL := Color("140f11")
const PANEL_HI := Color("22181b")
const ACCENT := Color("ff3d61")     # the red phone
const TEAL := Color("5ee0c8")       # the fluorescent tube (secondary accent)
const TEXT := Color("ecdfc8")       # paper cream
const TEXT_DIM := Color("8f7f7a")
const OK := Color("6fd38f")
const DANGER := Color("ff5a4f")
const GOLD := Color("f2c14e")
const INK := Color("1a1418")        # dark text on cream (speech bubbles)

## VT323 is a small-looking pixel font: sizes here are ~1.5x what the old
## default font used for the same visual size.
const FONT_SIZE := 26
const SHADOW_OFFSET := Vector2(5, 5)

static var _theme: Theme


## A square check box in the palette: cream outline, filled with `fill` when
## checked (pixel-art, like the font).
static func _box_icon(checked: bool, fill: Color) -> ImageTexture:
	var size := 20
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y in size:
		for x in size:
			var edge := x < 2 or y < 2 or x >= size - 2 or y >= size - 2
			if edge:
				img.set_pixel(x, y, TEXT)
			elif checked and x >= 5 and y >= 5 and x < size - 5 and y < size - 5:
				img.set_pixel(x, y, fill)
	return ImageTexture.create_from_image(img)


static func theme() -> Theme:
	if _theme:
		return _theme
	var t := Theme.new()
	t.default_font = DecorKit.font("ui")
	t.default_font_size = FONT_SIZE

	t.set_color("font_color", "Label", TEXT)

	t.set_stylebox("normal", "Button", button_box(ACCENT))
	t.set_stylebox("hover", "Button", button_box(ACCENT, ACCENT))
	t.set_stylebox("pressed", "Button", button_box(ACCENT, ACCENT.darkened(0.35)))
	t.set_stylebox("disabled", "Button", button_box(TEXT_DIM.darkened(0.3), PANEL))
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_hover_color", "Button", BG)
	t.set_color("font_pressed_color", "Button", BG)
	t.set_color("font_focus_color", "Button", TEXT)
	t.set_color("font_disabled_color", "Button", TEXT_DIM)

	var field := StyleBoxFlat.new()
	field.bg_color = Color("0e0a0c")
	field.border_color = TEXT_DIM
	field.set_border_width_all(2)
	field.set_content_margin_all(10)
	var field_focus := field.duplicate()
	field_focus.border_color = ACCENT
	t.set_stylebox("normal", "LineEdit", field)
	t.set_stylebox("focus", "LineEdit", field_focus)
	t.set_color("font_color", "LineEdit", TEXT)
	t.set_color("font_placeholder_color", "LineEdit", TEXT_DIM)
	t.set_color("caret_color", "LineEdit", ACCENT)
	t.set_color("selection_color", "LineEdit", Color(ACCENT, 0.4))

	# CheckBox inherits Button's boxes otherwise (filled when checked).
	for box_name in ["normal", "pressed", "hover", "hover_pressed", "focus", "disabled"]:
		t.set_stylebox(box_name, "CheckBox", StyleBoxEmpty.new())
	t.set_color("font_color", "CheckBox", TEXT)
	t.set_color("font_hover_color", "CheckBox", ACCENT)
	t.set_color("font_pressed_color", "CheckBox", TEXT)
	t.set_color("font_hover_pressed_color", "CheckBox", ACCENT)
	# The engine's default box icons are dark grey: invisible on our panels.
	t.set_icon("checked", "CheckBox", _box_icon(true, ACCENT))
	t.set_icon("unchecked", "CheckBox", _box_icon(false, ACCENT))
	t.set_icon("checked_disabled", "CheckBox", _box_icon(true, TEXT_DIM))
	t.set_icon("unchecked_disabled", "CheckBox", _box_icon(false, TEXT_DIM))

	var line := StyleBoxLine.new()
	line.color = Color(TEXT_DIM, 0.45)
	line.thickness = 2
	t.set_stylebox("separator", "HSeparator", line)
	t.set_constant("separation", "HSeparator", 12)

	t.set_stylebox("panel", "PanelContainer", panel_box(ACCENT))
	_theme = t
	return t


## Dark panel, square corners, `accent` border, hard drop shadow.
static func panel_box(accent: Color, bg := PANEL, margin := 22) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = accent
	sb.set_border_width_all(2)
	sb.set_content_margin_all(margin)
	sb.shadow_color = Color(0, 0, 0, 0.75)
	sb.shadow_size = 1
	sb.shadow_offset = SHADOW_OFFSET
	return sb


static func button_box(accent: Color, bg := PANEL_HI) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = accent
	sb.set_border_width_all(2)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	return sb


## Per-button accent: border in `accent`, filled with it on hover (dark
## text). Disabled buttons fade to the dim border whatever their accent.
static func style_button(b: Button, accent: Color) -> void:
	b.add_theme_stylebox_override("normal", button_box(accent))
	b.add_theme_stylebox_override("hover", button_box(accent, accent))
	b.add_theme_stylebox_override("pressed", button_box(accent, accent.darkened(0.35)))
	b.add_theme_stylebox_override("disabled", button_box(TEXT_DIM.darkened(0.3), PANEL))


static func title(text: String, color: Color, size := 40) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_constant_override("shadow_offset_x", 3)
	l.add_theme_constant_override("shadow_offset_y", 3)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	return l


static func body(text: String, color := TEXT_DIM, size := FONT_SIZE) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


## A HUD text line drawn straight over the 3D view: cream with a dark
## outline so it reads on any background.
static func hud_label(size := FONT_SIZE, color := TEXT) -> Label:
	var l := Label.new()
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_override("font", DecorKit.font("ui"))
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("outline_size", 8)
	return l


## Black band used behind HUD text (timer, call strip): slightly skewed,
## like the timer band of a TV game show.
static func band_box(accent := ACCENT) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.02, 0.015, 0.02, 0.88)
	sb.border_color = accent
	sb.border_width_bottom = 3
	sb.skew = Vector2(0.25, 0)
	sb.content_margin_left = 28
	sb.content_margin_right = 28
	sb.content_margin_top = 2
	sb.content_margin_bottom = 4
	return sb
