extends RefCounted
## Shared look of every 3D scene (graphics overhaul, 2026-10): materials,
## environment, screen effects, mesh helpers and the room shell. The props
## themselves (buffet, phone, TV...) are in decor_props.gd.
##
## Used as a preloaded script, static functions only:
##     const DecorKit := preload("res://scripts/decor/decor_kit.gd")
##
## shader_warmup.gd builds its sample scene with these SAME functions, so a
## new material/light/effect added here is warmed up automatically as long
## as it goes through this file (see that file's header).
##
## Renderer is Compatibility (OpenGL 3.3): no decals, no volumetric fog, no
## SSR/SDFGI. Glow, depth fog, tonemapping and adjustments are supported.
## Lighting budget per room: one shadowed SpotLight3D (the phone's lamp),
## a few unshadowed OmniLight3Ds.

const TEX_DIR := "res://assets/textures/%s/%s_1K-JPG_%s.jpg"

## The room every scene is built in (x: width, y: height, z: depth). The
## phone's buffet stands against the north wall (-z), the door is on the
## east wall (+x): a real opening (DOOR_*), which opens onto the hall in the
## shared house (scripts/house/).
const ROOM_SIZE := Vector3(6.0, 2.8, 5.0)
const WALL_THICKNESS := 0.1
## The doorway in the east wall: its center along z, and its width/height.
const DOOR_CENTER_Z := 1.0
const DOOR_SIZE := Vector2(0.9, 2.05)

# Palette shared with the UI (lo-fi: near-black, desaturated, red-pink accent).
const COL_ACCENT := Color(1.0, 0.24, 0.38)       # phone red-pink
const COL_LAMP := Color(1.0, 0.36, 0.48)         # the phone lamp's light
const COL_TEAL := Color(0.35, 0.95, 0.82)        # the fluorescent tube
const COL_PAPER := Color(0.86, 0.82, 0.72)
const COL_INK := Color(0.1, 0.1, 0.22)

static var _materials := {}
static var _fonts := {}
## Primitives by their parameters, merged ArrayMeshes by their content: see
## merged(). Kept for the whole session, so a prop's meshes are built (and
## sent to the GPU) once, not on every scene load.
static var _meshes := {}


# =======================================================================
# Materials (cached: identical materials share one shader + one draw state)
# =======================================================================

## World-triplanar PBR material from an ambientCG texture set in
## assets/textures/<asset>/ (Color + NormalGL + Roughness). Triplanar means
## no UVs needed on the procedural boxes; `tiles_per_m` sets the density.
static func textured(asset: String, tint: Color, tiles_per_m: float, normal_scale := 1.0) -> StandardMaterial3D:
	var key := "tex|%s|%s|%s|%s" % [asset, tint.to_html(), tiles_per_m, normal_scale]
	if _materials.has(key):
		return _materials[key]
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = load(TEX_DIR % [asset, asset, "Color"])
	mat.albedo_color = tint
	mat.normal_enabled = true
	mat.normal_texture = load(TEX_DIR % [asset, asset, "NormalGL"])
	mat.normal_scale = normal_scale
	mat.roughness_texture = load(TEX_DIR % [asset, asset, "Roughness"])
	mat.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GRAYSCALE
	mat.uv1_triplanar = true
	mat.uv1_world_triplanar = true
	mat.uv1_scale = Vector3.ONE * tiles_per_m
	_materials[key] = mat
	return mat


static func plain(color: Color, roughness := 0.8, metallic := 0.0) -> StandardMaterial3D:
	var key := "plain|%s|%s|%s" % [color.to_html(), roughness, metallic]
	if _materials.has(key):
		return _materials[key]
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = roughness
	mat.metallic = metallic
	_materials[key] = mat
	return mat


## Glows on its own (bulbs, tubes, the phone's soft red). energy > 1 feeds
## the environment's glow (bloom).
static func emissive(color: Color, energy: float) -> StandardMaterial3D:
	var key := "emit|%s|%s" % [color.to_html(), energy]
	if _materials.has(key):
		return _materials[key]
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = energy
	_materials[key] = mat
	return mat


## Double-sided variant of plain() (lamp shade seen from below).
static func plain_two_sided(color: Color, roughness := 0.6, metallic := 0.0) -> StandardMaterial3D:
	var key := "plain2|%s|%s|%s" % [color.to_html(), roughness, metallic]
	if _materials.has(key):
		return _materials[key]
	var mat := plain(color, roughness, metallic).duplicate()
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_materials[key] = mat
	return mat


static func shader_material(path: String, params := {}) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = load(path)
	for p in params:
		mat.set_shader_parameter(p, params[p])
	return mat


# =======================================================================
# Fonts
# =======================================================================

## "ui" = VT323 (retro terminal), "hand" = Caveat semi-bold (handwriting).
static func font(kind: String) -> Font:
	if _fonts.has(kind):
		return _fonts[kind]
	var f: Font
	if kind == "hand":
		var v := FontVariation.new()
		v.base_font = load("res://assets/fonts/Caveat-Variable.ttf")
		v.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): 600}
		f = v
	else:
		f = load("res://assets/fonts/VT323-Regular.ttf")
	_fonts[kind] = f
	return f


# =======================================================================
# Environment + screen effects
# =======================================================================

static func make_environment() -> Environment:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.0, 0.0, 0.0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.42, 0.34, 0.46)
	env.ambient_light_energy = 0.28
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.1
	env.glow_enabled = VideoSettings.glow()  # the "Affichage" options
	env.glow_intensity = 0.9
	env.glow_strength = 1.0
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 0.85
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	env.fog_enabled = true
	env.fog_light_color = Color(0.03, 0.015, 0.03)
	env.fog_density = 0.05
	env.adjustment_enabled = true
	env.adjustment_saturation = 0.82
	env.adjustment_contrast = 1.1
	return env


static func add_environment(parent: Node) -> WorldEnvironment:
	var node := WorldEnvironment.new()
	node.name = "WorldEnvironment"
	node.environment = make_environment()
	node.add_to_group("world_env")  # VideoSettings: glow on / off, live
	parent.add_child(node)
	return node


## Film grain + vignette over the 3D view, under every UI layer (they use
## layers 1+; call_ui 6, game_ui 5).
static func add_screen_fx(parent: Node) -> CanvasLayer:
	var layer := CanvasLayer.new()
	layer.name = "ScreenFX"
	layer.layer = 0
	layer.add_child(make_screen_fx_rect())
	parent.add_child(layer)
	return layer


static func make_screen_fx_rect() -> ColorRect:
	var rect := ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.material = screen_fx_material()
	return rect


static var _screen_fx_material: ShaderMaterial


## ONE material for every scene's grain + vignette: VideoSettings sets its
## parameters (the "Affichage" options), live.
static func screen_fx_material() -> ShaderMaterial:
	if _screen_fx_material == null:
		_screen_fx_material = shader_material("res://assets/shaders/screen_fx.gdshader")
		VideoSettings.apply_screen_fx()
	return _screen_fx_material


# =======================================================================
# Mesh helpers
# =======================================================================

static func xf(pos: Vector3, rot := Vector3.ZERO, scl := Vector3.ONE) -> Transform3D:
	return Transform3D(Basis.from_euler(rot) * Basis.from_scale(scl), pos)


## Primitives are SHARED (cached by parameters): never modify the returned
## mesh — pass the parameters instead (e.g. cylinder caps).
static func box(size: Vector3) -> BoxMesh:
	var key := "box|%s" % size
	if not _meshes.has(key):
		var m := BoxMesh.new()
		m.size = size
		_meshes[key] = m
	return _meshes[key]


static func cylinder(top_r: float, bottom_r: float, height: float, segments := 16,
		cap_top := true, cap_bottom := true) -> CylinderMesh:
	var key := "cyl|%s|%s|%s|%d|%s|%s" % [top_r, bottom_r, height, segments, cap_top, cap_bottom]
	if not _meshes.has(key):
		var m := CylinderMesh.new()
		m.top_radius = top_r
		m.bottom_radius = bottom_r
		m.height = height
		m.radial_segments = segments
		m.rings = 1
		m.cap_top = cap_top
		m.cap_bottom = cap_bottom
		_meshes[key] = m
	return _meshes[key]


static func sphere(radius: float, segments := 12) -> SphereMesh:
	var key := "sph|%s|%d" % [radius, segments]
	if not _meshes.has(key):
		var m := SphereMesh.new()
		m.radius = radius
		m.height = radius * 2.0
		m.radial_segments = segments
		m.rings = maxi(segments / 2, 4)
		_meshes[key] = m
	return _meshes[key]


static func torus(inner_r: float, outer_r: float, rings := 8, ring_segments := 6) -> TorusMesh:
	var key := "tor|%s|%s|%d|%d" % [inner_r, outer_r, rings, ring_segments]
	if not _meshes.has(key):
		var m := TorusMesh.new()
		m.inner_radius = inner_r
		m.outer_radius = outer_r
		m.rings = rings
		m.ring_segments = ring_segments
		_meshes[key] = m
	return _meshes[key]


## Merges [[PrimitiveMesh, Transform3D], ...] into ONE MeshInstance3D with
## one material: a prop is a handful of draw calls, not dozens.
##
## Building + uploading a mesh costs ~2 ms each with a real GPU (nothing
## headless), so the result is cached by content (the cached primitives'
## ids + transforms): the next scene load reuses it. shader_warmup.gd builds
## the whole room once behind the menu to fill this cache.
static func merged(parent: Node, parts: Array, material: Material, node_name := "") -> MeshInstance3D:
	var key_parts := PackedStringArray()
	for part in parts:
		key_parts.append("%d%s" % [part[0].get_instance_id(), part[1]])
	var key := "|".join(key_parts)
	var mesh: ArrayMesh = _meshes.get(key)
	if mesh == null:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for part in parts:
			st.append_from(part[0], 0, part[1])
		mesh = st.commit()
		_meshes[key] = mesh
	var mi := MeshInstance3D.new()
	if node_name != "":
		mi.name = node_name
	mi.mesh = mesh
	mi.material_override = material
	parent.add_child(mi)
	return mi


static func add_box_collision(body: StaticBody3D, size: Vector3, pos: Vector3) -> void:
	var shape := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = size
	shape.shape = b
	shape.position = pos
	body.add_child(shape)


# =======================================================================
# Room shell: floor, ceiling, walls, baseboards + their collision
# =======================================================================

## Builds the room (centered on the origin, floor at y = 0) and returns the
## StaticBody3D holding the floor/wall collision, so callers can add their
## furniture's collision boxes to it. The east wall has the doorway in it
## (DOOR_*); DecorProps.door() fills it with the hinged leaf.
static func build_room_shell(parent: Node3D) -> StaticBody3D:
	var w := ROOM_SIZE.x
	var h := ROOM_SIZE.y
	var d := ROOM_SIZE.z
	var t := WALL_THICKNESS
	var walls := [
		[Vector3(w + t * 2.0, h, t), Vector3(0, h / 2.0, -d / 2.0 - t / 2.0)],  # north
		[Vector3(w + t * 2.0, h, t), Vector3(0, h / 2.0, d / 2.0 + t / 2.0)],   # south
		[Vector3(t, h, d), Vector3(-w / 2.0 - t / 2.0, h / 2.0, 0)],            # west
	]
	walls.append_array(wall_with_doorway(w / 2.0 + t / 2.0, t, h, d))  # east

	var shell := Node3D.new()
	shell.name = "RoomShell"
	parent.add_child(shell)

	merged(shell, [[box(Vector3(w, 0.02, d)), xf(Vector3(0, -0.01, 0))]],
		textured("WoodFloor064", Color(0.55, 0.45, 0.42), 0.55), "Floor")
	merged(shell, [[box(Vector3(w, 0.02, d)), xf(Vector3(0, h + 0.01, 0))]],
		textured("Plaster007", Color(0.42, 0.38, 0.4), 0.5), "Ceiling")
	var wall_parts := []
	for wall in walls:
		wall_parts.append([box(wall[0]), xf(wall[1])])
	merged(shell, wall_parts, textured("Wallpaper001C", Color(0.62, 0.46, 0.52), 0.8, 1.6), "Walls")

	# Dark baseboards, 10 cm high, along the four walls (not across the
	# doorway).
	var bb := 0.1
	var bt := 0.025
	var gap_n := DOOR_CENTER_Z - DOOR_SIZE.x / 2.0 - 0.08  # outer edge of the door casing
	var gap_s := DOOR_CENTER_Z + DOOR_SIZE.x / 2.0 + 0.08
	merged(shell, [
		[box(Vector3(w, bb, bt)), xf(Vector3(0, bb / 2.0, -d / 2.0 + bt / 2.0))],
		[box(Vector3(w, bb, bt)), xf(Vector3(0, bb / 2.0, d / 2.0 - bt / 2.0))],
		[box(Vector3(bt, bb, gap_n + d / 2.0)), xf(Vector3(w / 2.0 - bt / 2.0, bb / 2.0, (gap_n - d / 2.0) / 2.0))],
		[box(Vector3(bt, bb, d / 2.0 - gap_s)), xf(Vector3(w / 2.0 - bt / 2.0, bb / 2.0, (gap_s + d / 2.0) / 2.0))],
		[box(Vector3(bt, bb, d)), xf(Vector3(-w / 2.0 + bt / 2.0, bb / 2.0, 0))],
	], textured("PaintedWood005", Color(0.7, 0.6, 0.6), 1.0), "Baseboards")

	var body := StaticBody3D.new()
	body.name = "RoomCollision"
	parent.add_child(body)
	add_box_collision(body, Vector3(w, 0.1, d), Vector3(0, -0.05, 0))
	add_box_collision(body, Vector3(w, 0.1, d), Vector3(0, h + 0.05, 0))  # players jump, cheese flies
	for wall in walls:
		add_box_collision(body, wall[0], wall[1])
	return body


## A wall running along z at x = `center_x` (`thickness` thick, `length`
## long, centered on z = 0), with the doorway cut out: three boxes, as
## [[size, center], ...] (north part, south part, lintel).
static func wall_with_doorway(center_x: float, thickness: float, height: float, length: float,
		door_z := DOOR_CENTER_Z, door := DOOR_SIZE) -> Array:
	var north_end := door_z - door.x / 2.0
	var south_end := door_z + door.x / 2.0
	return [
		[Vector3(thickness, height, north_end + length / 2.0), Vector3(center_x, height / 2.0, (north_end - length / 2.0) / 2.0)],
		[Vector3(thickness, height, length / 2.0 - south_end), Vector3(center_x, height / 2.0, (south_end + length / 2.0) / 2.0)],
		[Vector3(thickness, height - door.y, door.x), Vector3(center_x, (height + door.y) / 2.0, door_z)],
	]

