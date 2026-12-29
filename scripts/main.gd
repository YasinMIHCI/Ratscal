extends Control
## "Ratscal" main menu.
##
## Pure-code UI (no .tscn) to match the rest of this project. Three states:
##   BOOT  — waiting on NetworkManager's silent EOS login (near-instant in
##           practice, since NetworkManager kicks it off in _ready(), before
##           this scene even finishes building).
##   MENU  — big HÉBERGER / REJOINDRE choice.
##   HOST / JOIN — the two sub-panels. Join auto-searches for open rooms and
##           also accepts a typed room code, either works.
##
## On a successful connection (host or join), transitions into room.tscn —
## the multiplayer connection lives on the SceneTree's MultiplayerAPI, not on
## this scene, so it survives the scene change; only node state resets.

# ---------------------------------------------------------------------
# Palette / look: the shared lo-fi retro style (scripts/ui_style.gd) +
# a background shader.
# ---------------------------------------------------------------------
const UiStyle := preload("res://scripts/ui_style.gd")
const ShaderWarmup := preload("res://scripts/shader_warmup.gd")
const COL_BG        := UiStyle.BG
const COL_ACCENT    := UiStyle.ACCENT
const COL_TEAL      := UiStyle.TEAL
const COL_TEXT      := UiStyle.TEXT
const COL_TEXT_DIM  := UiStyle.TEXT_DIM
const COL_DANGER    := UiStyle.DANGER

var _bg: ColorRect
var _root: VBoxContainer
var _side: MarginContainer  # profile_card.gd, on the main menu
var _state_layer: Control  # whatever the current screen's root Control is

# Persistent fields (recreated per-screen, but the values should survive)
## The player's name, remembered between sessions (user://settings.cfg
## [player] name, owner 2026-10-19): the last one typed, else a random one.
const SETTINGS_PATH := "user://settings.cfg"
var _player_name := _load_player_name()
var _room_code := "ROOM-%d" % randi_range(1000, 9999)

var _status_label: Label
var _busy := false


func _ready() -> void:
	if _check_dev_scene():
		return
	set_anchors_preset(Control.PRESET_FULL_RECT)
	theme = UiStyle.theme()
	_build_background()
	_build_root()
	# Compile the 3D scenes' shaders and load every mini-game now, behind the
	# loading screen (which waits on EOS login anyway), instead of freezing on
	# first entry — see the file. Once per run of the game.
	if not ShaderWarmup.done:
		_warmup = ShaderWarmup.new()
		_warmup.finished.connect(_on_boot_step)
		add_child(_warmup)

	NetworkManager.player_list_changed.connect(_on_player_list_changed)
	NetworkManager.connected_to_server.connect(_on_connected_to_server)
	NetworkManager.connection_failed.connect(_on_connection_failed)
	NetworkManager.eos_login_failed.connect(_on_eos_login_failed)

	_check_auto_host()
	if _boot_done():
		_show_menu_screen()
	else:
		_show_boot_screen()
		NetworkManager.eos_login_succeeded.connect(_on_boot_step, CONNECT_ONE_SHOT)
		# EOS may already have failed before this scene existed (e.g. missing
		# .env in an export) — its signal fired with nobody listening.
		if not NetworkManager.last_login_error.is_empty():
			_on_eos_login_failed(NetworkManager.last_login_error)


## Everything loaded (headless: no waiting for that), and EOS has answered.
## A failed login goes to the menu too, with the reason: HÉBERGER / REJOINDRE
## try again by themselves (no network yet at launch must not be a dead end).
func _boot_done() -> bool:
	return (NetworkManager._logged_in or not NetworkManager.last_login_error.is_empty()) \
		and (ShaderWarmup.done or not ShaderWarmup.wants_loads())


func _on_boot_step() -> void:
	if _boot_bar != null and _boot_done():
		_boot_bar = null
		_show_menu_screen()


## Dev only: "-- --dev-scene=res://scripts/dev/<harness>.tscn" swaps straight
## to a test harness (e.g. scripts/dev/test_call.sh --exe). Needed because
## exported release binaries refuse a scene path on the command line.
## Restricted to res://scripts/dev/ so it can't jump into the game mid-flow;
## exclude scripts/dev/* from the export preset to remove it entirely.
func _check_dev_scene() -> bool:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--dev-scene="):
			var path := arg.get_slice("=", 1)
			if path.begins_with("res://scripts/dev/") and ResourceLoader.exists(path):
				get_tree().change_scene_to_file.call_deferred(path)
				return true
			push_error("--dev-scene refuse : %s" % path)
	return false


## Optional: "--auto-host=ROOM-CODE" clicks HÉBERGER automatically, no
## window/mouse interaction needed — lets the host run with "--headless".
func _check_auto_host() -> void:
	for arg in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		if arg.begins_with("--auto-host="):
			_room_code = arg.substr("--auto-host=".length())
			call_deferred("_do_host")
			return


# =======================================================================
# Background: a cheap animated scanline/glitch shader on a full-rect
# ColorRect. Self-contained — no image files, no imports.
# =======================================================================

const _BG_SHADER := """
shader_type canvas_item;

uniform vec4 base_color : source_color = vec4(0.045, 0.03, 0.035, 1.0);
uniform vec4 line_color : source_color = vec4(1.0, 0.24, 0.38, 0.05);
uniform vec4 glow_color : source_color = vec4(1.0, 0.24, 0.38, 1.0);

float rand(vec2 co) {
	return fract(sin(dot(co, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec2 uv = UV;
	float t = TIME;

	// vertical vignette
	float vig = smoothstep(1.1, 0.2, length((uv - 0.5) * vec2(1.2, 0.9)));

	// slow-scrolling scanlines
	float scan = sin((uv.y * 340.0) + t * 4.0) * 0.5 + 0.5;
	scan = pow(scan, 10.0);

	// occasional horizontal glitch band
	float band_seed = floor(t * 3.0);
	float band_y = rand(vec2(band_seed, 1.0));
	float band_h = 0.01 + rand(vec2(band_seed, 2.0)) * 0.02;
	float in_band = step(band_y, uv.y) * step(uv.y, band_y + band_h);
	float glitch_strength = step(0.88, rand(vec2(band_seed, 3.0))); // rare

	vec3 col = mix(base_color.rgb, base_color.rgb * 1.4, vig * 0.4);
	// the red phone lamp's glow, low and breathing, behind the menu
	float lamp = exp(-pow(length((uv - vec2(0.5, 0.42)) * vec2(1.0, 1.5)) * 2.6, 2.0));
	col += glow_color.rgb * lamp * (0.16 + 0.03 * sin(t * 1.3));
	col += line_color.rgb * scan * 0.22;
	col += line_color.rgb * in_band * glitch_strength * 2.0;

	// film grain + dark corners, like the 3D scenes' screen effect
	col += (rand(floor(FRAGCOORD.xy * 0.5) + fract(floor(t * 24.0) * 0.618)) - 0.5) * 0.05;
	col *= 1.0 - smoothstep(0.35, 0.9, length((uv - 0.5) * vec2(1.25, 1.0))) * 0.6;

	COLOR = vec4(col, 1.0);
}
"""


func _build_background() -> void:
	_bg = ColorRect.new()
	_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bg.color = COL_BG
	var shader := Shader.new()
	shader.code = _BG_SHADER
	var mat := ShaderMaterial.new()
	mat.shader = shader
	_bg.material = mat
	add_child(_bg)


# =======================================================================
# Shared widget helpers (small design system so every screen matches)
# =======================================================================

func _make_panel(glow: Color) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UiStyle.panel_box(glow))
	return p


func _make_title(text: String, size: int, color: Color) -> Label:
	var l := UiStyle.title(text, color, size)
	l.add_theme_constant_override("outline_size", 10)
	l.add_theme_color_override("font_outline_color", Color(color, 0.22))
	return l


func _make_body_label(text: String, color: Color = COL_TEXT_DIM) -> Label:
	return UiStyle.body(text, color)


func _style_field(edit: LineEdit) -> void:
	edit.custom_minimum_size.y = 44  # look: UiStyle's theme


enum ButtonStyle { PRIMARY, SECONDARY, GHOST, DANGER }

func _make_button(text: String, style: ButtonStyle = ButtonStyle.SECONDARY) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size.y = 50
	b.add_theme_font_size_override("font_size", 30)

	var accent := COL_TEAL
	match style:
		ButtonStyle.PRIMARY: accent = COL_ACCENT
		ButtonStyle.SECONDARY: accent = COL_TEAL
		ButtonStyle.GHOST: accent = COL_TEXT_DIM
		ButtonStyle.DANGER: accent = COL_DANGER
	UiStyle.style_button(b, accent)
	if style == ButtonStyle.GHOST:
		var ghost := UiStyle.button_box(Color(0, 0, 0, 0), Color(0, 0, 0, 0))
		b.add_theme_stylebox_override("normal", ghost)
		b.add_theme_color_override("font_color", COL_TEXT_DIM)
	return b


func _build_root() -> void:
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	# The current screen, and beside it (main menu only) my rat and its hat.
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 56)
	center.add_child(columns)
	_root = VBoxContainer.new()
	_root.custom_minimum_size = Vector2(520, 0)
	_root.alignment = BoxContainer.ALIGNMENT_CENTER
	_root.add_theme_constant_override("separation", 16)
	columns.add_child(_root)
	_side = MarginContainer.new()
	_side.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	columns.add_child(_side)


func _clear_root() -> void:
	for c in _root.get_children():
		c.queue_free()
	for c in _side.get_children():
		c.queue_free()
	_side.visible = false
	_state_layer = null
	Juice.pop_in(_root, 0.0, 0.96)


## The title breathes, like the lamp behind it.
func _animate_title(title: Label) -> void:
	title.resized.connect(func(): title.pivot_offset = title.size / 2.0)
	var tween := title.create_tween().set_loops().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(title, "scale", Vector2.ONE * 1.045, 1.4)
	tween.parallel().tween_property(title, "rotation", 0.012, 1.4)
	tween.tween_property(title, "scale", Vector2.ONE, 1.4)
	tween.parallel().tween_property(title, "rotation", -0.012, 1.4)


# =======================================================================
# Screen: BOOT — waiting on the silent EOS login
# =======================================================================

func _show_boot_screen() -> void:
	_clear_root()
	var title := _make_title("RATSCAL", 132, COL_ACCENT)
	_root.add_child(title)
	_animate_title(title)
	_boot_bar = ProgressBar.new()
	_boot_bar.custom_minimum_size = Vector2(520, 22)
	_boot_bar.max_value = 1.0
	_boot_bar.show_percentage = false
	_boot_bar.add_theme_stylebox_override("background", UiStyle.panel_box(UiStyle.TEXT_DIM, UiStyle.PANEL, 2))
	var fill := StyleBoxFlat.new()
	fill.bg_color = COL_ACCENT
	_boot_bar.add_theme_stylebox_override("fill", fill)
	_root.add_child(_boot_bar)
	_status_label = _make_body_label("Chargement...", COL_TEAL)
	_root.add_child(_status_label)
	_boot_tip = _make_body_label("", COL_TEXT_DIM)
	_root.add_child(_boot_tip)
	_next_tip()


## The loading screen: how far shader_warmup.gd is, then EOS if it's the last
## one; a tip every few seconds.
static func boot_tips() -> Array:
	return [
		"Conseil : un rat qui vous jure qu'il va coopérer va probablement trahir.",
		"Conseil : une ligne coupe au bout de 15 secondes. Mentez vite.",
		"Conseil : %s pour lancer du fromage. Ça ne sert à rien. Faites-le." % Controls.key_name("throw_cheese"),
		"Conseil : dans le couloir, tout le monde vous entend. Même Mamie Ginette.",
		"Conseil : ne donnez jamais votre code. Sauf celui de la partie.",
		"Conseil : %s ouvre la grille des danses. Dansez sur les perdants." % Controls.key_name("emote_grid"),
		"Conseil : le dernier tour compte double. Rien n'est jamais perdu.",
		"Conseil : %s coupe votre micro. Pratique pour rire." % Controls.key_name("mute_mic"),
		"Conseil : %s pour pousser un rat. Surtout s'il porte un fromage." % Controls.key_name("shove"),
		"Conseil : si le téléphone fait tic-tac, laissez quelqu'un d'autre décrocher.",
	]

const TIP_SECONDS := 4.0
var _warmup: ShaderWarmup
var _boot_bar: ProgressBar
var _boot_tip: Label
var _tip := randi()
var _tip_left := 0.0


func _next_tip() -> void:
	_tip += 1
	_tip_left = TIP_SECONDS
	var tips := boot_tips()
	_boot_tip.text = tips[_tip % tips.size()]


func _process(delta: float) -> void:
	if _boot_bar == null or not is_instance_valid(_boot_bar):
		return
	var loading := is_instance_valid(_warmup) and not ShaderWarmup.done
	_boot_bar.value = lerpf(_boot_bar.value, _warmup.progress if loading else 1.0, 1.0 - exp(-12.0 * delta))
	if NetworkManager.last_login_error.is_empty():
		_status_label.text = "Chargement... %d %%" % roundi(_boot_bar.value * 100.0) if loading else "Connexion au réseau..."
	_tip_left -= delta
	if _tip_left <= 0.0:
		_next_tip()


func _show_menu_screen() -> void:
	_clear_root()
	_set_busy(false)
	var title := _make_title("RATSCAL", 132, COL_ACCENT)
	_root.add_child(title)
	_animate_title(title)
	var card := PanelContainer.new()
	card.set_script(preload("res://scripts/profile_card.gd"))  # before add_child (CLAUDE.md §5)
	_side.visible = true
	_side.add_child(card)
	_root.add_child(_make_body_label("Claude, peut tu me faire une interface style neo stp", COL_TEXT_DIM))  # owner's joke, keep it
	_root.add_child(HSeparator.new())

	var name_edit := LineEdit.new()
	name_edit.placeholder_text = "Ton nom d'arnaqueur (%d caractères max)" % NetworkManager.MAX_NAME_LENGTH
	name_edit.max_length = NetworkManager.MAX_NAME_LENGTH
	name_edit.text = _player_name
	name_edit.text_changed.connect(func(t):
		_player_name = t
		_save_player_name(t))
	_style_field(name_edit)
	_root.add_child(name_edit)

	var host_btn := _make_button("HÉBERGER UNE LIGNE", ButtonStyle.PRIMARY)
	host_btn.pressed.connect(_show_host_screen)
	_root.add_child(host_btn)

	var join_btn := _make_button("REJOINDRE UNE LIGNE", ButtonStyle.SECONDARY)
	join_btn.pressed.connect(_show_join_screen)
	_root.add_child(join_btn)

	# After a crash or a lost connection: straight back into the last room
	# joined (the match goes on, the score is kept — GameManager).
	var last_room := NetworkManager.saved_last_room()
	if not last_room.is_empty():
		var back_btn := _make_button("REVENIR DANS « %s »" % last_room, ButtonStyle.SECONDARY)
		back_btn.name = "RejoinButton"
		back_btn.tooltip_text = "La dernière partie rejointe : votre score vous attend si elle est encore en cours."
		back_btn.pressed.connect(func(): _do_join(last_room, true))
		_root.add_child(back_btn)

	var options_btn := _make_button("OPTIONS", ButtonStyle.GHOST)
	options_btn.pressed.connect(_show_options_screen)
	_root.add_child(options_btn)

	var quit_btn := _make_button("QUITTER LE JEU", ButtonStyle.GHOST)
	quit_btn.name = "QuitButton"
	quit_btn.pressed.connect(get_tree().quit)
	_root.add_child(quit_btn)

	_status_label = _make_body_label("")
	_root.add_child(_status_label)
	# Back from a game (pause menu, or the host gone): say why, once.
	if not NetworkManager.last_leave_reason.is_empty():
		_status_label.text = NetworkManager.last_leave_reason
		_status_label.add_theme_color_override("font_color", COL_DANGER)
		NetworkManager.last_leave_reason = ""
	elif not NetworkManager._logged_in and not NetworkManager.last_login_error.is_empty():
		_status_label.text = "EOS : %s" % NetworkManager.last_login_error
		_status_label.add_theme_color_override("font_color", COL_DANGER)


# =======================================================================
# Screen: OPTIONS (the sound settings, scripts/options_ui.gd; in game: O)
# =======================================================================

func _show_options_screen() -> void:
	_clear_root()
	_root.add_child(_make_title("OPTIONS", 56, COL_TEAL))
	var panel := _make_panel(COL_TEAL)
	panel.custom_minimum_size.x = 640
	panel.add_child(preload("res://scripts/options_ui.gd").make_tabs())
	_root.add_child(panel)
	_root.add_child(_make_body_label("En jeu : touche %s" % Controls.key_name("options"), COL_TEXT_DIM))
	var back_btn := _make_button("< Retour", ButtonStyle.GHOST)
	back_btn.pressed.connect(_show_menu_screen)
	_root.add_child(back_btn)


# =======================================================================
# Screen: HOST
# =======================================================================

func _show_host_screen() -> void:
	_clear_root()
	_root.add_child(_make_title("HÉBERGER", 56, COL_ACCENT))

	var panel := _make_panel(COL_ACCENT)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	panel.add_child(box)
	_root.add_child(panel)

	box.add_child(_make_body_label("Code du salon (à partager avec les autres joueurs) :"))
	var code_edit := LineEdit.new()
	code_edit.text = _room_code
	code_edit.text_changed.connect(func(t): _room_code = t)
	_style_field(code_edit)
	box.add_child(code_edit)

	var go_btn := _make_button("LANCER", ButtonStyle.PRIMARY)
	go_btn.pressed.connect(_do_host)
	box.add_child(go_btn)

	_status_label = _make_body_label("")
	_root.add_child(_status_label)

	var back_btn := _make_button("< Retour", ButtonStyle.GHOST)
	back_btn.pressed.connect(_show_menu_screen)
	_root.add_child(back_btn)

	_state_layer = panel
	_state_layer.set_meta("go_btn", go_btn)
	_state_layer.set_meta("back_btn", back_btn)


func _do_host() -> void:
	if _busy:
		return
	var room_code := _room_code.strip_edges()
	if room_code.is_empty():
		_status_label.text = "Entre un code de salon."
		_status_label.add_theme_color_override("font_color", COL_DANGER)
		return
	_set_busy(true)
	NetworkManager.local_player_name = NetworkManager.clean_name(_player_name)
	_status_label.text = "Création du salon..."
	_status_label.add_theme_color_override("font_color", COL_TEAL)
	var err: Error = await NetworkManager.host_game_async(room_code)
	if err == OK:
		_status_label.text = "Salon « %s » créé — partage ce code !" % room_code
		_enter_room()
	else:
		_set_busy(false)
		_status_label.text = "Échec (%s)." % error_string(err)
		_status_label.add_theme_color_override("font_color", COL_DANGER)


# =======================================================================
# Screen: JOIN — live room list + manual code fallback
# =======================================================================

var _rooms_box: VBoxContainer

func _show_join_screen() -> void:
	_clear_root()
	_root.add_child(_make_title("REJOINDRE", 56, COL_TEAL))

	var panel := _make_panel(COL_TEAL)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)
	_root.add_child(panel)

	var list_title := HBoxContainer.new()
	var list_label := _make_body_label("Salons ouverts :", COL_TEXT)
	list_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_title.add_child(list_label)
	var refresh_btn := _make_button("Actualiser", ButtonStyle.GHOST)
	refresh_btn.custom_minimum_size = Vector2(130, 40)
	refresh_btn.pressed.connect(_refresh_rooms)
	list_title.add_child(refresh_btn)
	box.add_child(list_title)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.y = 140
	_rooms_box = VBoxContainer.new()
	_rooms_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rooms_box.add_theme_constant_override("separation", 6)
	scroll.add_child(_rooms_box)
	box.add_child(scroll)

	box.add_child(HSeparator.new())
	box.add_child(_make_body_label("Ou entre un code directement :"))

	var code_row := HBoxContainer.new()
	code_row.add_theme_constant_override("separation", 8)
	var code_edit := LineEdit.new()
	code_edit.placeholder_text = "Code du salon"
	code_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	code_edit.text_changed.connect(func(t): _room_code = t)
	_style_field(code_edit)
	code_row.add_child(code_edit)
	var join_code_btn := _make_button("OK", ButtonStyle.SECONDARY)
	join_code_btn.custom_minimum_size = Vector2(60, 40)
	join_code_btn.pressed.connect(func(): _do_join(_room_code))
	code_row.add_child(join_code_btn)
	box.add_child(code_row)

	_status_label = _make_body_label("")
	_root.add_child(_status_label)

	var back_btn := _make_button("< Retour", ButtonStyle.GHOST)
	back_btn.pressed.connect(_show_menu_screen)
	_root.add_child(back_btn)

	_refresh_rooms()


func _refresh_rooms() -> void:
	for c in _rooms_box.get_children():
		c.queue_free()
	var loading := _make_body_label("Recherche en cours...", COL_TEAL)
	_rooms_box.add_child(loading)

	var rooms: Array = await NetworkManager.search_rooms_async()

	if not is_instance_valid(_rooms_box):
		return  # player navigated away while the search was running
	for c in _rooms_box.get_children():
		c.queue_free()

	if rooms.is_empty():
		_rooms_box.add_child(_make_body_label("Aucun salon ouvert pour le moment."))
		return

	for room in rooms:
		var row := _make_button("%s   (%d/%d)" % [room["id"], room["members"], room["max_members"]], ButtonStyle.SECONDARY)
		row.custom_minimum_size.y = 36
		row.pressed.connect(func(): _do_join(room["id"]))
		_rooms_box.add_child(row)


func _do_join(room_code: String, rejoin := false) -> void:
	if _busy:
		return
	room_code = room_code.strip_edges()
	if room_code.is_empty():
		_status_label.text = "Choisis un salon ou entre un code."
		_status_label.add_theme_color_override("font_color", COL_DANGER)
		return
	_set_busy(true)
	NetworkManager.local_player_name = NetworkManager.clean_name(_player_name)
	_status_label.text = "Connexion à « %s »..." % room_code
	_status_label.add_theme_color_override("font_color", COL_TEAL)
	var err: Error = await NetworkManager.join_game_async(room_code)
	if err != OK:
		_set_busy(false)
		if rejoin:
			# That game is over: stop offering it.
			NetworkManager.save_last_room("")
			_show_menu_screen()
			_status_label.text = "Cette partie n'existe plus."
		else:
			_status_label.text = "Échec (%s)." % error_string(err)
		_status_label.add_theme_color_override("font_color", COL_DANGER)
	# On success we wait for _on_connected_to_server(), fired once the P2P
	# connection is actually up, before entering the room.


# =======================================================================
# Shared plumbing
# =======================================================================

func _on_connected_to_server() -> void:
	_status_label.text = "Connecté !"
	NetworkManager.save_last_room(NetworkManager.current_room_code)
	_enter_room()


func _on_connection_failed(reason: String) -> void:
	_set_busy(false)
	if is_instance_valid(_status_label):
		_status_label.text = reason
		_status_label.add_theme_color_override("font_color", COL_DANGER)


func _on_eos_login_failed(reason: String) -> void:
	_set_busy(false)
	_on_boot_step()  # the menu, if everything is loaded
	if is_instance_valid(_status_label):
		_status_label.text = "EOS : %s" % reason
		_status_label.add_theme_color_override("font_color", COL_DANGER)


func _on_player_list_changed() -> void:
	pass  # room.tscn's own UI (call_ui.gd) reads NetworkManager.players directly


func _set_busy(busy: bool) -> void:
	_busy = busy


static func _load_player_name() -> String:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK:
		var saved := NetworkManager.clean_name(str(cfg.get_value("player", "name", "")), "")
		if not saved.is_empty():
			return saved
	return "Joueur%d" % randi_range(100, 999)


## Saved as typed (cleaned); an empty field isn't saved (the previous name
## stays for next time).
static func _save_player_name(raw: String) -> void:
	var player_name := NetworkManager.clean_name(raw, "")
	if player_name.is_empty():
		return
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)  # keep the other sections
	cfg.set_value("player", "name", player_name)
	cfg.save(SETTINGS_PATH)


func _enter_room() -> void:
	get_tree().change_scene_to_file("res://scenes/room.tscn")
