extends Node
## Shader warm-up, run by main.gd behind the boot screen / menu.
##
## The Compatibility (OpenGL) renderer compiles a shader the first time
## something new is DRAWN, on the main thread. On a slow GPU/driver, entering
## room.tscn and then minigame_two_buttons.tscn for the first time froze the
## game long enough for Windows to show "ne répond pas" (seen on the joining
## PC, 2026-10-05). This draws the same ingredients those scenes use in a
## tiny hidden SubViewport, so the compiles happen here instead, while the
## player is still on the menu.
##
## Since the graphics overhaul (2026-10) the scenes are built from the decor
## kit (scripts/decor/), and so is this: each stage builds one REAL prop with
## the same functions — the kit's environment (glow, fog, tonemap), the
## textured triplanar materials, emissive/two-sided/metallic materials, the
## custom shaders (CRT screen, paper, screen grain), shaded and billboard
## Label3D, unshadowed omni lights and the lamp's shadowed spot light (its
## shadow pass too). A new prop or material kind added to the kit only
## needs a stage here if no existing stage already draws it.
##
## One new ingredient every STAGE_FRAMES frames rather than all at once, so
## each frame only compiles a little and the window keeps responding even on
## a slow driver.

signal finished

const DecorKit := preload("res://scripts/decor/decor_kit.gd")
const DecorProps := preload("res://scripts/decor/decor_props.gd")
const DecorFurniture := preload("res://scripts/decor/decor_furniture.gd")
const DecorLayout := preload("res://scripts/decor/decor_layout.gd")
const DecorHall := preload("res://scripts/decor/decor_hall.gd")
const House := preload("res://scripts/house/house.gd")
const Profile := preload("res://scripts/profile.gd")
const PlayerColors := preload("res://scripts/player_colors.gd")
const RatOutfit := preload("res://scripts/house/rat_outfit.gd")
const RatAvatar := preload("res://scripts/house/rat_avatar.gd")
const DecorCasino := preload("res://scripts/decor/decor_casino.gd")
const UiStyle := preload("res://scripts/ui_style.gd")

const ScoreFx := preload("res://scripts/score_fx.gd")
const SwirlBack := preload("res://scripts/swirl_back.gd")
const SpringGlove := preload("res://scripts/house/spring_glove.gd")
const GoofyBoom := preload("res://scripts/goofy_boom.gd")

const STAGE_FRAMES := 2

var _viewport: SubViewport
var _stages: Array[Callable] = []


func _ready() -> void:
	_viewport = SubViewport.new()
	_viewport.size = Vector2i(64, 64)
	_viewport.own_world_3d = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS

	# Inside the room shell, looking at the props piled up in front of it.
	var camera := Camera3D.new()
	camera.position = Vector3(0, 1.3, 1.6)
	camera.rotation.x = deg_to_rad(-15)
	camera.environment = DecorKit.make_environment()
	camera.current = true
	_viewport.add_child(camera)
	add_child(_viewport)

	var root := Node3D.new()
	_viewport.add_child(root)
	# Hidden copy of the real room: not drawn (its shaders are covered by the
	# stages above), it only fills DecorKit's mesh cache so entering the room
	# or a mini-game doesn't rebuild every mesh (~2 ms each on a real GPU).
	var cache_fill := Node3D.new()
	cache_fill.visible = false
	_viewport.add_child(cache_fill)

	_stages = [
		func(): _add_box(Vector3(0, 0.5, 0)),
		func(): _add_plane(),
		func(): _add_omni_light(),
		func(): DecorKit.build_room_shell(root),
		func(): DecorProps.hanging_lamp(root, Vector3(0, DecorKit.ROOM_SIZE.y, 0), 0.75),  # shadowed spot + fill
		func(): DecorProps.buffet(root, Vector3(0, 0, -0.3)),
		func(): DecorProps.rotary_phone(root, Vector3(0, DecorProps.BUFFET_HEIGHT, -0.3)),
		func(): DecorProps.crt_tv(root, Vector3(0.5, DecorProps.BUFFET_HEIGHT, -0.3)),
		func(): DecorProps.pinned_paper(root, Vector3(-0.4, 1.2, -0.4), Vector3.ZERO, Vector2(0.4, 0.5), "1. test", 40),
		func(): DecorProps.lost_cat_poster(root, Vector3(0.2, 1.3, -0.45), Vector3.ZERO),
		func(): DecorProps.fluorescent_tube(root, Vector3(-0.6, 1.0, -0.2)),
		func(): DecorProps.door(root, Vector3(0.6, 0, -0.5)),
		func(): DecorProps.picture_light(root, Vector3(-0.3, 1.6, -0.5)),
		func(): DecorProps.arcade_button(root, Vector3(-0.3, 0, 0.3), Color(0.15, 0.85, 0.35), "", "TEST"),
		func(): DecorProps.handset(root).position = Vector3(0.2, 1.1, 0.8),  # handset_view.gd
		func(): DecorFurniture.cobweb(root, Vector3(-0.5, 1.8, -0.6), Vector2(1, 1)),  # cobweb.gdshader
		func(): DecorFurniture.waste_bin(root, Vector3(0.4, 0, 0.4)),  # two-sided bin
		func(): DecorFurniture.armchair(root, Vector3(-0.6, 0, 0.2)),  # upholstery
		func(): DecorFurniture.chair(root, Vector3(0.6, 0, 0.3)),  # "Les chaises musicales"
		func(): DecorFurniture.framed_photo(root, Vector3(0.3, 1.4, -0.5), 0.0, Vector2(0.3, 0.4), 1.0),  # paper design 2
		func(): DecorFurniture.answering_machine(root, Vector3(0, 0.9, 0.5)),  # unshaded label, animated LED
		func(): _add_slot_machine(root),  # CPUParticles3D (instanced), always-on-top billboard label
		func(): _add_rat(root),  # skinned mesh (the house's avatars), its outfit, its name label
		func(): _add_hats(root),  # their meshes (profile.gd), a colored jacket
		func(): _add_goofy(root, cache_fill),  # a push, a cheese, the big explosion
		func(): DecorHall.exit_sign(root, Vector3(-0.3, 1.5, -0.4)),  # unshaded label on emissive
		func(): _add_spot_light(),
		func(): _add_label(true),
		func(): _add_label(false),
		func(): _add_bubble_background(),
		func(): _add_screen_fx(),
		func(): _add_score_fx(),
		func(): DecorLayout.furnish_standard_room(cache_fill),
		func(): DecorLayout.furnish_lounge(cache_fill),
		func(): _fill_hall_cache(cache_fill),
		# The intro cinematic (intro_cinematic.gd): a bouncer (its tank top
		# is a painted copy of the rat's mesh, built once on the CPU), the
		# casino's meshes into the cache, its clips, its big card fonts.
		func(): _add_rat(root, "bouncer"),
		func(): DecorCasino.build(cache_fill),
		func(): load("res://scripts/intro/intro_cinematic.gd").cine_library(),
		func(): _add_card_text(),
	]
	_run()


## Loaded here, one per frame, then KEPT: the first entry into the lobby
## compiled all the interface's scripts at once (1.2 s of freeze), and each
## mini-game's first time its own (0.3-0.5 s). Kept by the class, not by this
## node: it goes away with the menu. NOT load_threaded_request(): leaving the
## menu while a script compiled in the thread made the scene that needed it
## fail to load ("Parse Error", found by test_leave.sh, 2026-12-29).
const UI_SCRIPTS := ["res://scripts/player_look.gd", "res://scripts/call_ui.gd", "res://scripts/game_ui.gd",
	"res://scripts/options_overlay.gd", "res://scripts/scoreboard_peek.gd", "res://scripts/handset_view.gd"]
static var _kept: Dictionary = {}
## The whole warm-up ran once: coming back to the menu needs nothing more.
static var done := false
## 0..1, for main.gd's loading bar.
var progress := 0.0


static func paths_to_keep() -> Array:
	return UI_SCRIPTS + [GameManager.LOBBY_SCENE, GameManager.INTRO_SCENE] + GameManager.MINIGAME_SCENES.values()


## Headless runs (the tests) don't need smooth scene changes.
static func wants_loads() -> bool:
	return DisplayServer.get_name() != "headless"


func _run() -> void:
	var t0 := Time.get_ticks_msec()
	var paths := paths_to_keep() if wants_loads() else []
	var steps := float(paths.size() + _stages.size())
	for i in paths.size():
		if not _kept.has(paths[i]):
			_kept[paths[i]] = load(paths[i])
		progress = (i + 1) / steps
		await _frames(1)
		if not is_inside_tree():
			return  # the menu was left (auto-host, a test): the rest loads when needed
	var t_stages := Time.get_ticks_msec()
	for i in _stages.size():
		_stages[i].call()
		progress = (paths.size() + i + 1) / steps
		await _frames(STAGE_FRAMES)
		if not is_inside_tree():
			return
	print("[ShaderWarmup] termine en %d ms (dont chargements %d ms)" % [Time.get_ticks_msec() - t0, t_stages - t0])
	done = true
	finished.emit()
	queue_free()


## Waits n frames, or stops waiting once this node has left the tree.
func _frames(n: int) -> void:
	for i in n:
		if is_inside_tree():
			await get_tree().process_frame


## The slot machine with everything its jackpot / de-jackpot show draws:
## coins and sparks (CPUParticles3D = instanced meshes, a shader variant of
## their own) and the result label drawn over everything (no depth test).
func _add_slot_machine(root: Node3D) -> void:
	var m := DecorProps.slot_machine(root, Vector3(0.3, 0, -0.6), 0.0, [["+67", Color(0.85, 0.42, 0.0)]])
	m["pop"].text = "+67"
	m["pop"].visible = true
	m["screen"].text = "TEST"
	m["paytable"].text = "TEST"
	for key in ["coins", "coin_spill", "sparks"]:
		m[key].restart()


## The glove on its spring, a wedge of cheese, and the explosion of "Sonnerie
## fantôme" (~80 meshes into the cache, a fireball drawn once).
func _add_goofy(root: Node3D, cache_fill: Node3D) -> void:
	var glove: Node3D = SpringGlove.new()
	glove.position = Vector3(-0.3, 1.1, 0.4)
	root.add_child(glove)
	glove.punch(1.0)
	DecorProps.cheese_wedge(root, Vector3(-0.2, 0.9, 0.5))
	DecorProps.cheese_table(cache_fill, Vector3.ZERO)
	var boom: Node3D = GoofyBoom.new()
	cache_fill.add_child(boom)
	var small := DecorKit.merged(root, [[DecorKit.sphere(0.2, 14), DecorKit.xf(Vector3(0.2, 1.2, 0.5))]], DecorKit.emissive(Color(1.0, 0.55, 0.08), 4.0))
	small.name = "Fireball"


## A rat avatar walking with the phone at its ear (rat_avatar.gd): the
## skinned mesh's shaders, its animation, the outfit, the handset.
func _add_rat(root: Node3D, variant := "", jacket := Color(0, 0, 0, 0)) -> void:
	var rat: Node3D = RatAvatar.new()
	rat.display_name = "Rat"
	rat.jacket_color = jacket
	rat.outfit_variant = variant
	rat.position = Vector3(0.3, 0, 0.2)
	root.add_child(rat)
	rat.push_snapshot({"seq": 1, "time": Time.get_ticks_msec(), "pos": rat.position, "yaw": 0.4, "pitch": 0.2, "speed": 1.4})
	rat.outfit.phone_weight = 1.0
	rat.outfit.handset.visible = true


## Every hat once, and a rat in a player's color.
func _add_hats(root: Node3D) -> void:
	var i := 0
	for row in Profile.HATS:
		if row[0] != "":
			RatOutfit.build_hat(root, row[0], 0.1, Transform3D(Basis.IDENTITY, Vector3(-0.8 + 0.16 * i, 1.5, 0.2)))
			i += 1
	_add_rat(root, "", PlayerColors.jacket(1))


## The hall's meshes into DecorKit's cache (hidden, like the room's).
func _fill_hall_cache(parent: Node3D) -> void:
	var west := []
	var east := []
	for n in range(1, House.ROOM_COUNT + 1):
		(west if n % 2 == 1 else east).append(House.door_world_z(n))
	DecorHall.hall_shell(parent, House.HALL_SIZE, west, east)
	DecorHall.furnish_hall(parent, House.HALL_SIZE, west, east)


func _make_material() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.3, 0.3, 0.32)
	return mat


func _add_box(at: Vector3) -> void:
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(1, 1, 1)
	mesh.mesh = box
	mesh.material_override = _make_material()
	mesh.position = at
	_viewport.add_child(mesh)


func _add_plane() -> void:
	var mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(4, 4)
	mesh.mesh = plane
	mesh.material_override = _make_material()
	_viewport.add_child(mesh)


func _add_omni_light() -> void:
	var light := OmniLight3D.new()
	light.position = Vector3(0, 2.6, 0)
	light.light_energy = 0.8
	light.omni_range = 5.0
	_viewport.add_child(light)


## An unshadowed spot (shadowed: the hanging lamp's stage).
func _add_spot_light() -> void:
	var light := SpotLight3D.new()
	light.position = Vector3(0, 2.4, 0.5)
	light.rotation = Vector3(deg_to_rad(-80), 0, 0)
	light.light_energy = 1.2
	light.spot_range = 3.0
	light.spot_angle = 35.0
	_viewport.add_child(light)


## score_bubble.gd's background: unshaded, transparent, billboard quad.
func _add_bubble_background() -> void:
	var mesh := MeshInstance3D.new()
	mesh.mesh = QuadMesh.new()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.albedo_color = Color(0.08, 0.07, 0.12, 0.82)
	mesh.material_override = mat
	mesh.position = Vector3(0, 1.5, 0.5)
	_viewport.add_child(mesh)


func _add_label(billboard: bool) -> void:
	var label := Label3D.new()
	label.text = "RATSCAL"
	label.font_size = 48 if billboard else 20
	label.modulate = Color(0.15, 0.85, 0.35)
	label.position = Vector3(0, 1.2, 0.6)
	if billboard:
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	else:
		label.width = 900
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_viewport.add_child(label)


## The intro's cards: VT323 at 76 / 210 px with a wide outline (glyphs
## rasterized here, not on the cinematic's first frame).
func _add_card_text() -> void:
	for spec in [["Il était une fois un rat qui croyait en sa chance.", 76, 14], ["RATSCAL", 210, 24]]:
		var label := UiStyle.title(spec[0], UiStyle.ACCENT, spec[1])
		label.add_theme_font_override("font", DecorKit.font("ui"))
		label.add_theme_constant_override("outline_size", spec[2])
		_viewport.add_child(label)


## The fire and the paint of the points being counted (canvas_item shaders).
func _add_score_fx() -> void:
	var back := SwirlBack.make(0.02)
	_viewport.add_child(back)
	_viewport.add_child(ScoreFx.flames(Rect2(0, 0, 32, 32), 1.0))


## The film grain / vignette overlay (canvas_item shader).
func _add_screen_fx() -> void:
	var rect := DecorKit.make_screen_fx_rect()
	_viewport.add_child(rect)
