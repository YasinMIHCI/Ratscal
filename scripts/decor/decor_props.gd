extends RefCounted
## The furniture and props of every 3D scene, modeled in code from
## primitives — except the red phone, its handset and the hanging lamp's
## shade, modeled in Blender (model(), PHONE_MODEL...); see CREDITS.md for
## the textures and fonts they use. Static functions only:
##     const DecorProps := preload("res://scripts/decor/decor_props.gd")
##
## Each function builds one prop under `parent` (a Node3D placed at `pos`,
## prop_node()) and gives it its own StaticBody3D collision when the player
## should bump into it (prop_collision()). The rest of the furniture is in
## decor_furniture.gd; where everything goes is decor_layout.gd. Interactable props keep the gameplay groups (CLAUDE.md §4):
## "interactable_phone", "interactable_button_cooperate/_betray",
## "interactable_slot_machine".
##
## Every prop faces +z (toward the room's center when it stands against the
## north wall); pass `rot_y` to turn it.

const DecorKit := preload("res://scripts/decor/decor_kit.gd")
const B := DecorKit
const AmbientPlayer := preload("res://scripts/audio/ambient_player.gd")

const BUFFET_HEIGHT := 0.82
const BUFFET_DEPTH := 0.48
## The phone is modeled at real size, then shown bigger so it reads as the
## room's centerpiece (its collision box stays 0.3 x 0.22 x 0.3 m).
const PHONE_SCALE := 1.45

## Props modeled in Blender (2026-11-23), glTF in assets/models/props/, their
## source in assets/models/props_src/props_source.blend (ignored by Godot).
const PHONE_MODEL := preload("res://assets/models/props/rotary_phone.glb")
const HANDSET_MODEL := preload("res://assets/models/props/handset.glb")
const LAMP_SHADE_MODEL := preload("res://assets/models/props/lamp_shade.glb")


## Instances a modeled prop under `parent` and swaps its glTF materials for
## the kit's (`materials`: glTF material name -> Material), so it shares the
## kit's cached materials and needs no new shader warm-up kind. The meshes
## are the imported scene's own (shared by every instance).
static func model(parent: Node, scene: PackedScene, materials: Dictionary, node_name := "") -> Node3D:
	var inst := scene.instantiate() as Node3D
	if node_name != "":
		inst.name = node_name
	for mi: MeshInstance3D in inst.find_children("*", "MeshInstance3D", true, false):
		for s in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(s)
			var key := m.resource_name if m != null else ""
			if materials.has(key):
				mi.set_surface_override_material(s, materials[key])
	parent.add_child(inst)
	return inst


static func prop_node(parent: Node, node_name: String, pos: Vector3, rot_y := 0.0) -> Node3D:
	var n := Node3D.new()
	n.name = node_name
	n.position = pos
	n.rotation.y = rot_y
	parent.add_child(n)
	return n


static func prop_collision(prop: Node3D, size: Vector3, pos: Vector3, group := "") -> StaticBody3D:
	var body := StaticBody3D.new()
	if group != "":
		body.add_to_group(group)
	prop.add_child(body)
	DecorKit.add_box_collision(body, size, pos)
	return body


# =======================================================================
# Low wooden buffet: three cabinets, two doors each, round knobs
# =======================================================================

static func buffet(parent: Node, pos: Vector3, width := 2.1, rot_y := 0.0) -> Node3D:
	var prop := prop_node(parent, "Buffet", pos, rot_y)
	var h := BUFFET_HEIGHT
	var d := BUFFET_DEPTH
	B.merged(prop, [
		[B.box(Vector3(width - 0.06, 0.05, d - 0.06)), B.xf(Vector3(0, 0.025, -0.01))],  # recessed plinth
		[B.box(Vector3(width, h - 0.09, d)), B.xf(Vector3(0, 0.05 + (h - 0.09) / 2.0, 0))],  # carcass
		[B.box(Vector3(width + 0.04, 0.04, d + 0.03)), B.xf(Vector3(0, h - 0.02, 0.005))],  # top slab
	], B.textured("PaintedWood008C", Color(0.62, 0.48, 0.52), 1.4), "Carcass")

	var sections := 3
	var section_w := width / sections
	var door_h := h - 0.2
	var door_parts := []
	var knob_parts := []
	for s in sections:
		var cx := -width / 2.0 + section_w * (s + 0.5)
		for side in [-1, 1]:
			var door_w := section_w / 2.0 - 0.025
			var x: float = cx + side * (door_w / 2.0 + 0.008)
			door_parts.append([B.box(Vector3(door_w, door_h, 0.022)), B.xf(Vector3(x, 0.08 + door_h / 2.0, d / 2.0 + 0.011))])
			# Inner raised panel.
			door_parts.append([B.box(Vector3(door_w - 0.07, door_h - 0.09, 0.012)), B.xf(Vector3(x, 0.08 + door_h / 2.0, d / 2.0 + 0.026))])
			knob_parts.append([B.sphere(0.02, 10), B.xf(Vector3(cx + side * 0.045, 0.08 + door_h * 0.62, d / 2.0 + 0.045))])
	B.merged(prop, door_parts, B.textured("PaintedWood008C", Color(0.72, 0.56, 0.6), 1.4), "Doors")
	B.merged(prop, knob_parts, B.plain(Color(0.35, 0.28, 0.22), 0.35, 0.8), "Knobs")

	prop_collision(prop, Vector3(width, h, d), Vector3(0, h / 2.0, 0))
	return prop


# =======================================================================
# Red rotary phone — THE interactable of every scene
# =======================================================================

## `pos` = where it sits (bottom center). Its StaticBody3D is in the
## "interactable_phone" group, 0.3 x 0.22 x 0.3 m like before the overhaul.
static func rotary_phone(parent: Node, pos: Vector3, rot_y := 0.0) -> Node3D:
	var prop := prop_node(parent, "Phone", pos, rot_y)
	# Modeled in Blender (2026-11-23, assets/models/props_src/props_source.blend):
	# beveled body, arched handset on its forks, a real finger wheel over the
	# number plate, chrome finger stop, coiled cord. Real size, origin = bottom
	# center, front = +z; the kit's materials replace the glTF ones by name.
	var visual := model(prop, PHONE_MODEL, {
		"PhoneRed": B.plain(Color(0.72, 0.03, 0.06), 0.28),
		"PhoneCream": B.plain(Color(0.85, 0.82, 0.74), 0.4),
		"PhoneDark": B.plain(Color(0.08, 0.02, 0.03), 0.5),
		"PhoneChrome": B.plain(Color(0.75, 0.74, 0.72), 0.25, 0.9),
	}, "Visual")
	visual.scale = Vector3.ONE * PHONE_SCALE

	var body := prop_collision(prop, Vector3(0.3, 0.22, 0.3), Vector3(0, 0.11, 0), "interactable_phone")
	body.name = "PhoneCollision"
	return prop


# =======================================================================
# Hanging lamp over the phone: the room's one strong (shadowed) light
# =======================================================================

## `ceiling_pos` = where the cable hangs from; the shade ends `drop` below.
## Returns the shadowed SpotLight3D pointing straight down.
static func hanging_lamp(parent: Node, ceiling_pos: Vector3, drop := 0.65) -> SpotLight3D:
	var prop := prop_node(parent, "HangingLamp", ceiling_pos)
	B.merged(prop, [[B.cylinder(0.005, 0.005, drop, 6), B.xf(Vector3(0, -drop / 2.0, 0))]],
		B.plain(Color(0.05, 0.05, 0.05), 0.6), "Cable")
	# Enamel shade modeled in Blender: dark outside, pale inside, rolled rim,
	# brass socket; same size as the old cone (rim 0.13 m, 0.15 m tall).
	var shade := model(prop, LAMP_SHADE_MODEL, {
		"LampOuter": B.plain(Color(0.1, 0.05, 0.07), 0.45, 0.6),
		"LampInner": B.plain(Color(0.62, 0.52, 0.5), 0.35),
		"LampBrass": B.plain(Color(0.45, 0.33, 0.18), 0.35, 0.9),
	}, "Shade")
	shade.position = Vector3(0, -drop + 0.025, 0)
	B.merged(prop, [[B.sphere(0.035, 12), B.xf(Vector3(0, -drop - 0.1, 0))]],
		B.emissive(Color(1.0, 0.55, 0.6), 4.0), "Bulb")

	var spot := SpotLight3D.new()
	spot.name = "LampSpot"
	spot.position = Vector3(0, -drop - 0.12, 0)
	spot.rotation.x = -PI / 2.0
	spot.light_color = DecorKit.COL_LAMP
	spot.light_energy = 6.0
	spot.spot_range = 3.2
	spot.spot_angle = 34.0
	spot.spot_angle_attenuation = 1.4
	spot.shadow_enabled = VideoSettings.shadows()  # the "Affichage" options
	spot.add_to_group("shadow_lamp")
	spot.shadow_blur = 1.5
	prop.add_child(spot)

	# Soft pink fill around the lamp (walls, ceiling): no shadows, cheap.
	var fill := OmniLight3D.new()
	fill.name = "LampFill"
	fill.position = Vector3(0, -drop - 0.25, 0.25)
	fill.light_color = DecorKit.COL_LAMP
	fill.light_energy = 0.9
	fill.omni_range = 3.4
	fill.omni_attenuation = 1.6
	prop.add_child(fill)
	return spot


# =======================================================================
# Old CRT TV showing color bars
# =======================================================================

static func crt_tv(parent: Node, pos: Vector3, rot_y := 0.0) -> Node3D:
	var prop := prop_node(parent, "CrtTv", pos, rot_y)
	var w := 0.6
	var h := 0.45
	var d := 0.36
	B.merged(prop, [
		[B.box(Vector3(w, h, d)), B.xf(Vector3(0, h / 2.0 + 0.02, 0))],
		[B.box(Vector3(w * 0.7, h * 0.72, 0.1)), B.xf(Vector3(0, h / 2.0 + 0.02, -d / 2.0 - 0.05))],  # tube back
		[B.box(Vector3(0.05, 0.02, 0.05)), B.xf(Vector3(-w / 2.0 + 0.06, 0.01, d / 2.0 - 0.06))],  # feet
		[B.box(Vector3(0.05, 0.02, 0.05)), B.xf(Vector3(w / 2.0 - 0.06, 0.01, d / 2.0 - 0.06))],
		[B.box(Vector3(0.05, 0.02, 0.05)), B.xf(Vector3(0, 0.01, -d / 2.0 + 0.06))],
		[B.cylinder(0.035, 0.045, 0.03, 12), B.xf(Vector3(0, h + 0.035, -0.05))],  # antenna base
	], B.textured("PaintedWood005", Color(0.55, 0.5, 0.5), 2.0), "Casing")
	B.merged(prop, [
		[B.cylinder(0.004, 0.004, 0.42, 6), B.xf(Vector3(-0.1, h + 0.2, -0.05), Vector3(0, 0, deg_to_rad(28)))],
		[B.cylinder(0.004, 0.004, 0.42, 6), B.xf(Vector3(0.1, h + 0.2, -0.05), Vector3(0, 0, deg_to_rad(-28)))],
		[B.cylinder(0.024, 0.024, 0.03, 12), B.xf(Vector3(w / 2.0 - 0.07, h * 0.68, d / 2.0 + 0.01), Vector3(PI / 2.0, 0, 0))],  # knobs
		[B.cylinder(0.024, 0.024, 0.03, 12), B.xf(Vector3(w / 2.0 - 0.07, h * 0.45, d / 2.0 + 0.01), Vector3(PI / 2.0, 0, 0))],
	], B.plain(Color(0.6, 0.58, 0.55), 0.3, 0.9), "Metal")
	# Speaker grille slots under the knobs.
	var grille := []
	for i in 5:
		grille.append([B.box(Vector3(0.08, 0.006, 0.004)), B.xf(Vector3(w / 2.0 - 0.07, 0.07 + i * 0.016, d / 2.0 + 0.002))])
	B.merged(prop, grille, B.plain(Color(0.02, 0.02, 0.02), 0.9), "Grille")

	var screen := MeshInstance3D.new()
	screen.name = "Screen"
	var quad := QuadMesh.new()
	quad.size = Vector2(0.4, 0.31)
	screen.mesh = quad
	screen.position = Vector3(-0.06, h / 2.0 + 0.03, d / 2.0 + 0.002)
	AmbientPlayer.attach(prop, "amb_tv", Vector3(0, h / 2.0, d / 2.0), Vector2.ZERO, 0.8, 6.0)
	screen.material_override = B.shader_material("res://assets/shaders/crt_screen.gdshader")
	prop.add_child(screen)

	var glow := OmniLight3D.new()
	glow.name = "ScreenGlow"
	glow.position = Vector3(-0.06, h / 2.0, d / 2.0 + 0.35)
	glow.light_color = Color(0.6, 0.72, 1.0)
	glow.light_energy = 0.45
	glow.omni_range = 2.2
	prop.add_child(glow)

	prop_collision(prop, Vector3(w, h, d), Vector3(0, h / 2.0 + 0.02, 0))
	return prop


# =======================================================================
# Paper pinned to a wall (+ poster variant)
# =======================================================================

## A torn sheet with two pins (`design` 2 = a pinned sepia photo, see
## paper.gdshader). `text` (optional) is written on it by hand:
## returns that Label3D (so a scene can update it), or null without text.
## The label is LIT (shaded) — it takes the room's colored light like the
## paper does.
static func pinned_paper(parent: Node, pos: Vector3, rot: Vector3, size: Vector2, text := "",
		font_size := 40, seed := 0.0, design := 0) -> Label3D:
	var prop := _sheet(parent, "Paper", pos, rot, size, seed, design)
	if text == "":
		return null
	var margin := minf(0.07, size.x * 0.1)  # small cards keep room for text
	var label := Label3D.new()
	label.name = "Writing"
	label.text = text
	label.font = DecorKit.font("hand")
	label.font_size = font_size
	label.pixel_size = 0.001
	label.modulate = DecorKit.COL_INK
	label.outline_size = 0
	label.shaded = true
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.width = (size.x - margin * 2.0) / label.pixel_size
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	# Label3D's LEFT/TOP alignment anchors the text's top-left corner on
	# its origin.
	label.position = Vector3(-size.x / 2.0 + margin, size.y / 2.0 - margin, 0.003)
	prop.add_child(label)
	return label


## Faded "lost cat" poster — a nod to the phone theme ("call this number").
static func lost_cat_poster(parent: Node, pos: Vector3, rot: Vector3, size := Vector2(0.46, 0.64)) -> void:
	var prop := _sheet(parent, "Poster", pos, rot, size, 7.3, 1)
	var title := print_label("PERDU", 120, Color(0.95, 0.9, 0.85))
	title.position = Vector3(0, size.y * 0.38, 0.003)
	prop.add_child(title)
	var info := print_label("AVEZ-VOUS VU CE CHAT ?\nAPPELEZ LE 06 .. .. .. ..", 52, Color(0.12, 0.1, 0.1))
	info.position = Vector3(0, -size.y * 0.33, 0.003)
	prop.add_child(info)


## The paper itself (paper.gdshader quad) + two red pins.
static func _sheet(parent: Node, node_name: String, pos: Vector3, rot: Vector3, size: Vector2, seed: float, design: int) -> Node3D:
	var prop := Node3D.new()
	prop.name = node_name
	prop.position = pos
	prop.rotation = rot
	parent.add_child(prop)

	var sheet := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = size
	sheet.mesh = quad
	sheet.material_override = B.shader_material("res://assets/shaders/paper.gdshader",
		{"seed": seed, "design": design, "paper_color": B.COL_PAPER})
	prop.add_child(sheet)

	B.merged(prop, [
		[B.sphere(0.009, 8), B.xf(Vector3(-size.x * 0.4, size.y * 0.44, 0.006))],
		[B.sphere(0.009, 8), B.xf(Vector3(size.x * 0.4, size.y * 0.44, 0.006))],
	], B.plain(Color(0.75, 0.05, 0.08), 0.3), "Pins")
	return prop


static func print_label(text: String, font_size: int, color: Color) -> Label3D:
	var label := Label3D.new()
	label.text = text
	label.font = DecorKit.font("ui")
	label.font_size = font_size
	label.pixel_size = 0.001
	label.modulate = color
	label.outline_size = 0
	label.shaded = true
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return label


# =======================================================================
# Wall fluorescent tube (cold teal side light, so the room isn't pitch black)
# =======================================================================

static func fluorescent_tube(parent: Node, pos: Vector3, rot_y := 0.0, energy := 0.55) -> Node3D:
	var prop := prop_node(parent, "FluorescentTube", pos, rot_y)
	B.merged(prop, [
		[B.box(Vector3(0.95, 0.05, 0.06)), B.xf(Vector3(0, 0.035, -0.02))],
		[B.box(Vector3(0.02, 0.04, 0.05)), B.xf(Vector3(-0.45, 0.0, 0.0))],
		[B.box(Vector3(0.02, 0.04, 0.05)), B.xf(Vector3(0.45, 0.0, 0.0))],
	], B.plain(Color(0.18, 0.2, 0.2), 0.5, 0.6), "Housing")
	B.merged(prop, [[B.cylinder(0.016, 0.016, 0.88, 10), B.xf(Vector3(0, 0, 0.005), Vector3(0, 0, PI / 2.0))]],
		B.emissive(DecorKit.COL_TEAL, 3.0), "Tube")
	var light := OmniLight3D.new()
	light.position = Vector3(0, -0.1, 0.35)
	light.light_color = DecorKit.COL_TEAL
	light.light_energy = energy
	light.omni_range = 4.8
	light.omni_attenuation = 1.2
	prop.add_child(light)
	AmbientPlayer.attach(prop, "amb_fluo", Vector3(0, 0, 0.05))
	return prop


# =======================================================================
# Door: a hinged leaf in the east wall's doorway (room_door.gd)
# =======================================================================

## `pos` = bottom center, on the wall's inner face (the doorway is
## DecorKit.DOOR_SIZE, cut by build_room_shell()). Built facing +z: the
## room side is +z, the hall side -z, behind the wall (WALL_THICKNESS) and
## the hall's own wallpaper (HALL_SKIN). The leaf turns on its hinge (local
## x = -width / 2) into the room; its collision turns with it. A thin line
## of light leaks under it while it's shut. `number` > 0 puts a brass room
## number on the hall side. Returns the door node (room_door.gd).
const HALL_SKIN := 0.02
const RoomDoor := preload("res://scripts/house/room_door.gd")

static func door(parent: Node, pos: Vector3, rot_y := 0.0, number := 0) -> Node3D:
	var prop := RoomDoor.new()  # script set before add_child (CLAUDE.md §5)
	prop.name = "Door"
	prop.position = pos
	prop.rotation.y = rot_y
	var w := B.DOOR_SIZE.x
	var h := B.DOOR_SIZE.y
	var depth := B.WALL_THICKNESS + HALL_SKIN  # inner face (z = 0) -> hall face
	var leaf_t := 0.04
	var leaf_z := -0.02 - leaf_t / 2.0  # leaf center, inside the doorway

	# Casings on both faces + the jamb lining the doorway's sides and head.
	var casing := B.textured("PaintedWood005", Color(0.75, 0.65, 0.65), 1.2)
	var frame_parts := []
	for side in [1.0, -1.0]:
		var z := 0.03 if side > 0.0 else -depth - 0.015
		var cd := 0.06 if side > 0.0 else 0.03
		frame_parts.append_array([
			[B.box(Vector3(0.08, h + 0.08, cd)), B.xf(Vector3(-w / 2.0 - 0.04, (h + 0.08) / 2.0, z))],
			[B.box(Vector3(0.08, h + 0.08, cd)), B.xf(Vector3(w / 2.0 + 0.04, (h + 0.08) / 2.0, z))],
			[B.box(Vector3(w + 0.16, 0.08, cd)), B.xf(Vector3(0, h + 0.04, z))],
		])
	frame_parts.append_array([
		[B.box(Vector3(0.015, h, depth)), B.xf(Vector3(-w / 2.0 + 0.0075, h / 2.0, -depth / 2.0))],
		[B.box(Vector3(0.015, h, depth)), B.xf(Vector3(w / 2.0 - 0.0075, h / 2.0, -depth / 2.0))],
		[B.box(Vector3(w, 0.015, depth)), B.xf(Vector3(0, h - 0.0075, -depth / 2.0))],
		[B.box(Vector3(w, 0.012, depth)), B.xf(Vector3(0, 0.006, -depth / 2.0))],  # sill
	])
	B.merged(prop, frame_parts, casing, "Frame")
	prop.light_leak = B.merged(prop, [[B.box(Vector3(w - 0.06, 0.008, 0.01)), B.xf(Vector3(0, 0.016, leaf_z))]],
		B.emissive(Color(1.0, 0.75, 0.55), 2.5), "LightLeak")

	# The leaf, around its hinge: four raised panels on each face, a knob on
	# each side, and on the hall side the brass number plate and a peephole.
	var hinge := Node3D.new()
	hinge.name = "Hinge"
	hinge.position = Vector3(-w / 2.0, 0, -0.02)
	prop.add_child(hinge)
	prop.hinge = hinge
	var lz := -leaf_t / 2.0  # leaf center, relative to the hinge
	var leaf_parts := [[B.box(Vector3(w - 0.006, h - 0.004, leaf_t)), B.xf(Vector3(w / 2.0, h / 2.0, lz))]]
	for face in [1.0, -1.0]:
		var pz: float = lz + face * (leaf_t / 2.0 + 0.0075)
		for px in [-0.2, 0.2]:
			for py in [0.7, 0.26]:
				leaf_parts.append([B.box(Vector3(w * 0.32, h * 0.36, 0.015)), B.xf(Vector3(w / 2.0 + w * px, h * py, pz))])
	B.merged(hinge, leaf_parts, B.textured("PaintedWood008C", Color(0.5, 0.4, 0.42), 1.2), "Leaf")
	var brass := B.plain(Color(0.5, 0.4, 0.25), 0.3, 0.9)
	var knob_x := w - 0.1
	var hardware := [
		[B.sphere(0.03, 12), B.xf(Vector3(knob_x, 1.0, 0.06))],
		[B.cylinder(0.035, 0.035, 0.01, 12), B.xf(Vector3(knob_x, 1.0, 0.025), Vector3(PI / 2.0, 0, 0))],
		[B.box(Vector3(0.02, 0.04, 0.01)), B.xf(Vector3(knob_x, 0.93, 0.025))],  # keyhole plate
		[B.sphere(0.03, 12), B.xf(Vector3(knob_x, 1.0, -leaf_t - 0.06))],
		[B.cylinder(0.035, 0.035, 0.01, 12), B.xf(Vector3(knob_x, 1.0, -leaf_t - 0.025), Vector3(PI / 2.0, 0, 0))],
		[B.cylinder(0.012, 0.012, 0.012, 10), B.xf(Vector3(w / 2.0, 1.52, -leaf_t - 0.006), Vector3(PI / 2.0, 0, 0))],  # peephole
		[B.cylinder(0.012, 0.012, 0.012, 10), B.xf(Vector3(w / 2.0, 1.52, 0.006), Vector3(PI / 2.0, 0, 0))],
	]
	B.merged(hinge, hardware, brass, "Hardware")
	if number > 0:
		# Dark enamel plate, worn brass digits (unshaded: brass catches what
		# little light there is; metallic would just go black here).
		B.merged(hinge, [[B.box(Vector3(0.2, 0.15, 0.006)), B.xf(Vector3(w / 2.0, 1.72, -leaf_t - 0.003))]],
			B.plain(Color(0.06, 0.05, 0.04), 0.4, 0.2), "NumberPlate")
		var plate := print_label(str(number), 190, Color(0.78, 0.6, 0.32))
		plate.shaded = false
		plate.name = "Number"
		plate.position = Vector3(w / 2.0, 1.715, -leaf_t - 0.0075)
		plate.rotation.y = PI  # read from the hall
		hinge.add_child(plate)

	var body := AnimatableBody3D.new()
	body.name = "LeafBody"
	# Moved by its transform (the hinge's tween). With sync_to_physics the
	# body would keep its physics-side transform when the house reparents
	# the door, and snap back there every physics frame.
	body.sync_to_physics = false
	body.add_to_group("interactable_door")
	body.set_meta("door", prop)
	B.add_box_collision(body, Vector3(w, h, leaf_t), Vector3(w / 2.0, h / 2.0, lz))
	hinge.add_child(body)
	prop.leaf_body = body

	# Small caged wall lamp above the frame (room side), so the door reads
	# in the dark.
	B.merged(prop, [
		[B.box(Vector3(0.1, 0.1, 0.03)), B.xf(Vector3(0, h + 0.28, 0.015))],
		[B.cylinder(0.045, 0.045, 0.1, 10), B.xf(Vector3(0, h + 0.28, 0.07), Vector3(PI / 2.0, 0, 0))],
	], B.plain(Color(0.25, 0.2, 0.15), 0.4, 0.8), "Sconce")
	B.merged(prop, [[B.sphere(0.035, 10), B.xf(Vector3(0, h + 0.25, 0.1))]],
		B.emissive(Color(1.0, 0.7, 0.45), 3.0), "SconceBulb")
	var sconce := OmniLight3D.new()
	sconce.name = "SconceLight"
	sconce.position = Vector3(0, h + 0.2, 0.3)
	sconce.light_color = Color(1.0, 0.7, 0.45)
	sconce.light_energy = 0.7
	sconce.omni_range = 3.0
	sconce.omni_attenuation = 1.3
	prop.add_child(sconce)
	prop.room_number = number
	parent.add_child(prop)
	return prop


# =======================================================================
# Picture light (lights a sheet on a wall so it stays readable)
# =======================================================================

## A brass bar on the wall at `pos` (its center), shining down on what's
## under it. Unshadowed OmniLight3D.
static func picture_light(parent: Node, pos: Vector3, rot_y := 0.0, width := 0.6, energy := 1.2) -> Node3D:
	var prop := prop_node(parent, "PictureLight", pos, rot_y)
	B.merged(prop, [
		[B.box(Vector3(0.05, 0.05, 0.12)), B.xf(Vector3(0, 0, 0.06))],
		[B.cylinder(0.035, 0.035, width, 12), B.xf(Vector3(0, -0.01, 0.13), Vector3(0, 0, PI / 2.0))],
	], B.plain(Color(0.5, 0.4, 0.25), 0.3, 0.9), "Bar")
	B.merged(prop, [[B.box(Vector3(width - 0.04, 0.008, 0.03)), B.xf(Vector3(0, -0.045, 0.13))]],
		B.emissive(Color(1.0, 0.85, 0.65), 3.0), "Glow")
	var light := OmniLight3D.new()
	light.position = Vector3(0, -0.15, 0.35)
	light.light_color = Color(1.0, 0.85, 0.65)
	light.light_energy = energy
	light.omni_range = 2.2
	light.omni_attenuation = 1.2
	prop.add_child(light)
	return prop


# =======================================================================
# Big arcade button on a pedestal ("Les deux boutons")
# =======================================================================

## Returns what the mini-game's local press effect animates:
## {"mesh", "material", "color", "rest_y", "light"} — the cap MeshInstance3D
## (own, unshared material), its resting y, and an OmniLight3D that's
## hidden until pressed. The StaticBody3D (whole pedestal + cap) is in `group`.
static func arcade_button(parent: Node, base_pos: Vector3, color: Color, group: String, label_text: String) -> Dictionary:
	var prop := prop_node(parent, "ArcadeButton", base_pos)
	B.merged(prop, [
		[B.cylinder(0.19, 0.23, 0.84, 24), B.xf(Vector3(0, 0.42, 0))],
		[B.cylinder(0.25, 0.25, 0.05, 24), B.xf(Vector3(0, 0.025, 0))],  # foot
	], B.textured("PaintedWood008C", Color(0.62, 0.48, 0.52), 1.5), "Pedestal")
	B.merged(prop, [
		[B.cylinder(0.24, 0.24, 0.04, 24), B.xf(Vector3(0, 0.86, 0))],  # top plate
		[B.cylinder(0.17, 0.17, 0.05, 24), B.xf(Vector3(0, 0.905, 0))],  # bezel
	], B.plain(Color(0.12, 0.11, 0.12), 0.35, 0.7), "Bezel")
	var ring := B.torus(0.235, 0.255, 24, 6)
	B.merged(prop, [[ring, B.xf(Vector3(0, 0.86, 0))], [ring, B.xf(Vector3(0, 0.06, 0), Vector3.ZERO, Vector3(0.98, 1, 0.98))]],
		B.emissive(color, 2.0), "Ring")

	var rest_y := 0.97
	var cap_mat := StandardMaterial3D.new()  # own instance: the press effect tweens it
	cap_mat.albedo_color = color
	cap_mat.roughness = 0.25
	cap_mat.emission_enabled = true
	cap_mat.emission = color
	cap_mat.emission_energy_multiplier = 0.35
	var cap := B.merged(prop, [
		[B.cylinder(0.135, 0.14, 0.06, 24), B.xf(Vector3.ZERO)],
		[B.sphere(0.135, 20), B.xf(Vector3(0, 0.025, 0), Vector3.ZERO, Vector3(1, 0.28, 1))],
	], cap_mat, "Cap")
	cap.position.y = rest_y

	# Hidden until pressed (the press effect shows it): a hidden light
	# doesn't count toward the 8-lights-per-mesh budget.
	var light := OmniLight3D.new()
	light.position = Vector3(0, rest_y + 0.35, 0)
	light.light_color = color
	light.light_energy = 0.0
	light.omni_range = 2.5
	light.visible = false
	prop.add_child(light)

	var label := Label3D.new()
	label.text = label_text
	label.font = B.font("ui")
	label.font_size = 64
	label.pixel_size = 0.004
	label.modulate = color
	label.outline_size = 10
	label.outline_modulate = Color(0, 0, 0, 0.8)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position = Vector3(0, 1.38, 0)
	prop.add_child(label)

	var body := prop_collision(prop, Vector3(0.5, 0.2, 0.5), Vector3(0, 1.0, 0), group)
	B.add_box_collision(body, Vector3(0.44, 0.9, 0.44), Vector3(0, 0.45, 0))

	return {"mesh": cap, "material": cap_mat, "color": color, "rest_y": rest_y, "light": light}


# =======================================================================
# Slot machine ("Machine a sous" mini-game)
# =======================================================================

const SLOT_WIDTH := 0.72
const SLOT_DEPTH := 0.6
## The reel: a drum turning around x behind the window, one lot per face.
const SLOT_REEL_CENTER := Vector3(0, 1.23, 0.07)
const SLOT_REEL_RADIUS := 0.2

## An upright casino cabinet facing +z: lit paytable on the lower front,
## coin tray, console ledge, ONE reel behind a chrome window with a red
## payline, a small message screen, a marquee with chasing bulbs, pink neon
## tubes on the edges, and a lever on the right side. `reel_symbols` =
## [[text, color], ...], one per face of the drum, in order.
##
## Returns what slot_machine_view.gd animates (materials are the machine's
## OWN instances, never the kit's shared ones):
## {"visual" (everything that shakes), "reel" (the drum, rotation.x),
##  "reel_step" (radians per face), "lever" (pivot, rotation.x), "screen"
##  (Label3D), "paytable" (Label3D), "pop" (big billboard Label3D, hidden),
##  "neon", "bulbs_a", "bulbs_b", "payline" (StandardMaterial3D), "light"
##  (the machine's only OmniLight3D: color/energy tweened for flashes),
##  "coins", "coin_spill", "sparks" (CPUParticles3D, one-shot)}.
## Its StaticBody3D (cabinet + ledge + lever) is in `group`.
static func slot_machine(parent: Node, pos: Vector3, rot_y := 0.0, reel_symbols := [], group := "") -> Dictionary:
	var prop := prop_node(parent, "SlotMachine", pos, rot_y)
	var visual := prop_node(prop, "Visual", Vector3.ZERO)
	var w := SLOT_WIDTH
	var d := SLOT_DEPTH
	var front := d / 2.0
	var lacquer := B.textured("PaintedWood008C", Color(0.5, 0.1, 0.14), 1.5)
	var chrome := B.plain(Color(0.78, 0.74, 0.72), 0.22, 0.95)
	var black := B.plain(Color(0.03, 0.025, 0.03), 0.55)

	# Window opening in the reel section's front panel.
	var win := Vector2(0.4, 0.2)
	var win_y := SLOT_REEL_CENTER.y
	var upper_bottom := 0.95
	var upper_top := 1.55
	var upper_h := upper_top - upper_bottom
	var side_w := (w - win.x) / 2.0
	var below_h := win_y - win.y / 2.0 - upper_bottom
	var above_h := upper_top - (win_y + win.y / 2.0)
	B.merged(visual, [
		[B.box(Vector3(w, 0.9, d)), B.xf(Vector3(0, 0.5, 0))],  # lower cabinet
		# Reel section: two sides, back, and the front panel around the window.
		[B.box(Vector3(0.03, upper_h, d)), B.xf(Vector3(-w / 2.0 + 0.015, upper_bottom + upper_h / 2.0, 0))],
		[B.box(Vector3(0.03, upper_h, d)), B.xf(Vector3(w / 2.0 - 0.015, upper_bottom + upper_h / 2.0, 0))],
		[B.box(Vector3(w, upper_h, 0.03)), B.xf(Vector3(0, upper_bottom + upper_h / 2.0, -front + 0.015))],
		[B.box(Vector3(side_w, upper_h, 0.03)), B.xf(Vector3(-w / 2.0 + side_w / 2.0, upper_bottom + upper_h / 2.0, front - 0.015))],
		[B.box(Vector3(side_w, upper_h, 0.03)), B.xf(Vector3(w / 2.0 - side_w / 2.0, upper_bottom + upper_h / 2.0, front - 0.015))],
		[B.box(Vector3(win.x, below_h, 0.03)), B.xf(Vector3(0, upper_bottom + below_h / 2.0, front - 0.015))],
		[B.box(Vector3(win.x, above_h, 0.03)), B.xf(Vector3(0, upper_top - above_h / 2.0, front - 0.015))],
		# Marquee box and its rounded crown.
		[B.box(Vector3(w + 0.04, 0.42, d)), B.xf(Vector3(0, upper_top + 0.21, 0))],
		[B.cylinder(0.38, 0.38, d, 24), B.xf(Vector3(0, upper_top + 0.42, 0), Vector3(PI / 2.0, 0, 0), Vector3(1, 1, 0.38))],
	], lacquer, "Cabinet")
	B.merged(visual, [
		[B.box(Vector3(w + 0.04, 0.05, d + 0.04)), B.xf(Vector3(0, 0.025, 0))],  # plinth
		[B.box(Vector3(0.62, 0.36, 0.01)), B.xf(Vector3(0, 0.62, front + 0.005))],  # paytable glass
		[B.box(Vector3(0.42, 0.13, 0.012)), B.xf(Vector3(0, upper_top - above_h / 2.0, front + 0.006))],  # message screen
		[B.box(Vector3(w - 0.06, 0.3, 0.01)), B.xf(Vector3(0, upper_top + 0.22, front + 0.005))],  # marquee panel
		[B.box(Vector3(0.3, 0.09, 0.01)), B.xf(Vector3(0, 0.3, front + 0.005))],  # coin chute mouth
		[B.box(Vector3(0.06, 0.012, 0.03)), B.xf(Vector3(0.2, 0.975, front + 0.12))],  # coin slot
	], black, "Black")
	B.merged(visual, [
		# Console ledge.
		[B.box(Vector3(w + 0.06, 0.04, 0.24)), B.xf(Vector3(0, 0.94, front + 0.06))],
		# Chrome window frame.
		[B.box(Vector3(win.x + 0.05, 0.025, 0.03)), B.xf(Vector3(0, win_y + win.y / 2.0 + 0.0125, front + 0.005))],
		[B.box(Vector3(win.x + 0.05, 0.025, 0.03)), B.xf(Vector3(0, win_y - win.y / 2.0 - 0.0125, front + 0.005))],
		[B.box(Vector3(0.025, win.y, 0.03)), B.xf(Vector3(-win.x / 2.0 - 0.0125, win_y, front + 0.005))],
		[B.box(Vector3(0.025, win.y, 0.03)), B.xf(Vector3(win.x / 2.0 + 0.0125, win_y, front + 0.005))],
		# Coin tray.
		[B.box(Vector3(0.42, 0.03, 0.16)), B.xf(Vector3(0, 0.2, front + 0.08))],
		[B.box(Vector3(0.42, 0.07, 0.015)), B.xf(Vector3(0, 0.235, front + 0.155))],
		[B.box(Vector3(0.015, 0.07, 0.16)), B.xf(Vector3(-0.2, 0.235, front + 0.08))],
		[B.box(Vector3(0.015, 0.07, 0.16)), B.xf(Vector3(0.2, 0.235, front + 0.08))],
		# Reel axle hubs, inside the cabinet.
		[B.cylinder(0.05, 0.05, w - 0.06, 12), B.xf(SLOT_REEL_CENTER, Vector3(0, 0, PI / 2.0))],
		# Lever hub on the right side.
		[B.cylinder(0.055, 0.055, 0.06, 16), B.xf(Vector3(w / 2.0 + 0.03, 1.1, 0.05), Vector3(0, 0, PI / 2.0))],
	], chrome, "Chrome")
	# Two round push buttons on the ledge (decor only).
	B.merged(visual, [
		[B.cylinder(0.03, 0.03, 0.02, 14), B.xf(Vector3(-0.18, 0.97, front + 0.1))],
		[B.cylinder(0.03, 0.03, 0.02, 14), B.xf(Vector3(-0.06, 0.97, front + 0.1))],
	], B.emissive(Color(1.0, 0.72, 0.2), 1.4), "LedgeButtons")

	# The reel: a cream drum, one Label3D per face (unshaded: backlit).
	var reel := Node3D.new()
	reel.name = "Reel"
	reel.position = SLOT_REEL_CENTER
	visual.add_child(reel)
	B.merged(reel, [[B.cylinder(SLOT_REEL_RADIUS, SLOT_REEL_RADIUS, win.x - 0.02, 32), B.xf(Vector3.ZERO, Vector3(0, 0, PI / 2.0))]],
		B.emissive(Color(0.86, 0.8, 0.66), 0.35), "Drum")
	var step := TAU / maxf(reel_symbols.size(), 1)
	for i in reel_symbols.size():
		var label := Label3D.new()
		label.text = reel_symbols[i][0]
		label.font = B.font("ui")
		label.font_size = 92
		label.pixel_size = 0.001
		label.modulate = reel_symbols[i][1]
		label.outline_size = 0
		label.double_sided = false
		var basis := Basis(Vector3.RIGHT, i * step)
		label.transform = Transform3D(basis, basis * Vector3(0, 0, SLOT_REEL_RADIUS + 0.003))
		reel.add_child(label)

	# Red payline across the window, with a marker on each side.
	var payline := _own_emissive(Color(1.0, 0.16, 0.22), 2.2)
	B.merged(visual, [
		[B.box(Vector3(win.x, 0.004, 0.003)), B.xf(Vector3(0, win_y, front - 0.012))],
		[B.box(Vector3(0.022, 0.022, 0.01)), B.xf(Vector3(-win.x / 2.0 - 0.012, win_y, front + 0.022), Vector3(0, 0, PI / 4.0))],
		[B.box(Vector3(0.022, 0.022, 0.01)), B.xf(Vector3(win.x / 2.0 + 0.012, win_y, front + 0.022), Vector3(0, 0, PI / 4.0))],
	], payline, "Payline")

	# Pink neon tubes up both front edges and under the marquee.
	var neon := _own_emissive(B.COL_ACCENT, 2.0)
	B.merged(visual, [
		[B.cylinder(0.012, 0.012, 1.5, 8), B.xf(Vector3(-w / 2.0 - 0.005, 0.8, front + 0.012))],
		[B.cylinder(0.012, 0.012, 1.5, 8), B.xf(Vector3(w / 2.0 + 0.005, 0.8, front + 0.012))],
		[B.cylinder(0.012, 0.012, w + 0.04, 8), B.xf(Vector3(0, upper_top + 0.005, front + 0.015), Vector3(0, 0, PI / 2.0))],
	], neon, "Neon")

	# Chasing bulbs around the marquee panel: two alternating sets.
	var bulbs_a := _own_emissive(Color(1.0, 0.78, 0.4), 2.5)
	var bulbs_b := _own_emissive(Color(1.0, 0.78, 0.4), 0.4)
	var parts_a := []
	var parts_b := []
	for i in 9:
		var x := -0.32 + i * 0.08
		var top := [B.sphere(0.014, 8), B.xf(Vector3(x, upper_top + 0.385, front + 0.012))]
		var bottom := [B.sphere(0.014, 8), B.xf(Vector3(x, upper_top + 0.055, front + 0.012))]
		(parts_a if i % 2 == 0 else parts_b).append(top)
		(parts_b if i % 2 == 0 else parts_a).append(bottom)
	for i in 3:
		var y := upper_top + 0.135 + i * 0.085
		(parts_a if i % 2 == 0 else parts_b).append([B.sphere(0.014, 8), B.xf(Vector3(-0.355, y, front + 0.012))])
		(parts_b if i % 2 == 0 else parts_a).append([B.sphere(0.014, 8), B.xf(Vector3(0.355, y, front + 0.012))])
	B.merged(visual, parts_a, bulbs_a, "BulbsA")
	B.merged(visual, parts_b, bulbs_b, "BulbsB")

	var marquee := print_label("SCAM CASINO", 104, B.COL_ACCENT)
	marquee.shaded = false
	marquee.outline_size = 0
	marquee.position = Vector3(0, upper_top + 0.25, front + 0.012)
	visual.add_child(marquee)
	var subtitle := print_label("- JACKPOT 67 -", 44, Color(1.0, 0.78, 0.4))
	subtitle.shaded = false
	subtitle.position = Vector3(0, upper_top + 0.15, front + 0.012)
	visual.add_child(subtitle)

	var screen := print_label("", 52, B.COL_TEAL)
	screen.shaded = false
	screen.position = Vector3(0, upper_top - above_h / 2.0, front + 0.014)
	visual.add_child(screen)

	var paytable := print_label("", 38, Color(0.95, 0.86, 0.66))
	paytable.shaded = false
	paytable.position = Vector3(0, 0.62, front + 0.012)
	visual.add_child(paytable)

	# Lever: a pivot on the right side, rod pointing up, red ball on top.
	# Pulling it = rotation.x toward +PI/2 (the ball comes down at the player).
	var lever := Node3D.new()
	lever.name = "Lever"
	lever.position = Vector3(w / 2.0 + 0.065, 1.1, 0.05)
	visual.add_child(lever)
	B.merged(lever, [[B.cylinder(0.012, 0.014, 0.42, 10), B.xf(Vector3(0, 0.21, 0))]], chrome, "Rod")
	B.merged(lever, [[B.sphere(0.045, 14), B.xf(Vector3(0, 0.44, 0))]], B.plain(Color(0.75, 0.04, 0.07), 0.2), "Knob")

	# The machine's own glow (its one light, see decor_layout.gd's budget):
	# the jackpot / de-jackpot flashes animate THIS light, no extra one.
	var light := OmniLight3D.new()
	light.name = "MachineGlow"
	light.position = Vector3(0, 1.35, front + 0.45)
	light.light_color = Color(1.0, 0.45, 0.5)
	light.light_energy = 0.7
	light.omni_range = 2.6
	light.omni_attenuation = 1.3
	prop.add_child(light)

	# The big result that pops above the machine: billboard, always on top.
	var pop := Label3D.new()
	pop.name = "ResultPop"
	pop.font = B.font("ui")
	pop.font_size = 160
	pop.pixel_size = 0.0016
	pop.outline_size = 14
	pop.outline_modulate = Color(0.02, 0.01, 0.02, 0.9)
	pop.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	pop.no_depth_test = true
	pop.render_priority = 10
	pop.outline_render_priority = 9
	pop.line_spacing = -30
	pop.position = Vector3(0, 2.12, 0.35)
	pop.visible = false
	prop.add_child(pop)

	var coins := coin_burst(prop, Vector3(0, upper_top + 0.62, 0.1), Vector3(0, 1, 0.3), 45.0, Vector2(1.8, 3.2), 70, 1.8)
	var coin_spill := coin_burst(prop, Vector3(0, 0.3, front + 0.05), Vector3(0, 0.35, 1), 25.0, Vector2(1.0, 2.0), 30, 0.9)
	var sparks := spark_burst(prop, Vector3(0, win_y, front + 0.03))

	var body := prop_collision(prop, Vector3(w, upper_top + 0.55, d), Vector3(0, (upper_top + 0.55) / 2.0, 0), group)
	body.name = "SlotMachineCollision"
	B.add_box_collision(body, Vector3(w + 0.06, 0.06, 0.24), Vector3(0, 0.94, front + 0.06))
	B.add_box_collision(body, Vector3(0.1, 0.55, 0.14), Vector3(w / 2.0 + 0.065, 1.32, 0.05))  # lever

	return {
		"visual": visual, "reel": reel, "reel_step": step, "lever": lever,
		"screen": screen, "paytable": paytable, "pop": pop,
		"neon": neon, "bulbs_a": bulbs_a, "bulbs_b": bulbs_b, "payline": payline,
		"light": light, "coins": coins, "coin_spill": coin_spill, "sparks": sparks,
	}


# =======================================================================
# Casino (the intro cinematic's casino, decor_casino.gd)
# =======================================================================

const ROULETTE_TOP := 0.84

## A roulette table facing +z: two dark wooden pedestals, a green felt top
## with its padded rail, the betting layout (white lines, red / black
## cells), chip stacks, and the wheel at the left end (its bowl, a turning
## wheel of 36 red / black pockets, the chrome turret, the white ball).
## Returns {"prop", "wheel" (Node3D: turn it around y)}.
static func roulette_table(parent: Node, pos: Vector3, rot_y := 0.0) -> Dictionary:
	var prop := prop_node(parent, "RouletteTable", pos, rot_y)
	var top := ROULETTE_TOP
	var size := Vector2(2.0, 1.1)
	var wood := B.textured("PaintedWood008C", Color(0.34, 0.16, 0.1), 1.3)
	B.merged(prop, [
		[B.box(Vector3(size.x, 0.08, size.y)), B.xf(Vector3(0, top - 0.04, 0))],
		[B.box(Vector3(0.34, top - 0.08, 0.62)), B.xf(Vector3(-0.6, (top - 0.08) / 2.0, 0))],
		[B.box(Vector3(0.34, top - 0.08, 0.62)), B.xf(Vector3(0.6, (top - 0.08) / 2.0, 0))],
		[B.box(Vector3(0.5, 0.05, 0.8)), B.xf(Vector3(-0.6, 0.025, 0))],
		[B.box(Vector3(0.5, 0.05, 0.8)), B.xf(Vector3(0.6, 0.025, 0))],
		# The wheel's bowl.
		[B.cylinder(0.36, 0.34, 0.1, 28), B.xf(Vector3(-0.58, top + 0.05, 0))],
	], wood, "Wood")
	# Padded leather rail around the felt.
	B.merged(prop, [
		[B.box(Vector3(size.x, 0.06, 0.07)), B.xf(Vector3(0, top + 0.03, size.y / 2.0 - 0.035))],
		[B.box(Vector3(size.x, 0.06, 0.07)), B.xf(Vector3(0, top + 0.03, -size.y / 2.0 + 0.035))],
		[B.box(Vector3(0.07, 0.06, size.y)), B.xf(Vector3(size.x / 2.0 - 0.035, top + 0.03, 0))],
		[B.box(Vector3(0.07, 0.06, size.y)), B.xf(Vector3(-size.x / 2.0 + 0.035, top + 0.03, 0))],
	], B.plain(Color(0.09, 0.03, 0.03), 0.45), "Rail")
	B.merged(prop, [[B.box(Vector3(size.x - 0.12, 0.01, size.y - 0.12)), B.xf(Vector3(0, top + 0.005, 0))]],
		B.plain(Color(0.03, 0.24, 0.11), 0.95), "Felt")
	# Betting layout on the right part: a 3 x 12 grid, red / black cells.
	var lines := []
	var x0 := -0.16
	var cell := Vector2(0.07, 0.15)
	for c in 13:
		lines.append([B.box(Vector3(0.006, 0.003, cell.y * 3.0)), B.xf(Vector3(x0 + c * cell.x, top + 0.011, 0))])
	for r in 4:
		lines.append([B.box(Vector3(cell.x * 12.0, 0.003, 0.006)), B.xf(Vector3(x0 + cell.x * 6.0, top + 0.011, (r - 1.5) * cell.y))])
	B.merged(prop, lines, B.plain(Color(0.85, 0.82, 0.74), 0.8), "Lines")
	var reds := []
	var blacks := []
	for c in 12:
		for r in 3:
			var at := B.xf(Vector3(x0 + (c + 0.5) * cell.x, top + 0.0105, (r - 1.0) * cell.y))
			((reds if (c + r) % 2 == 0 else blacks) as Array).append([B.box(Vector3(cell.x * 0.5, 0.002, cell.y * 0.4)), at])
	B.merged(prop, reds, B.plain(Color(0.55, 0.04, 0.06), 0.8), "RedCells")
	B.merged(prop, blacks, B.plain(Color(0.03, 0.03, 0.03), 0.8), "BlackCells")
	# Chip stacks.
	var chips := {Color(0.7, 0.06, 0.08): [Vector3(0.25, 0, 0.32), Vector3(0.55, 0, -0.3)],
		Color(0.1, 0.2, 0.6): [Vector3(0.32, 0, 0.36), Vector3(0.75, 0, 0.3)],
		Color(0.85, 0.66, 0.2): [Vector3(0.62, 0, 0.36), Vector3(0.18, 0, -0.34)]}
	var k := 0
	for color in chips:
		var parts := []
		for at in chips[color]:
			var n := 3 + k % 4
			k += 1
			parts.append([B.cylinder(0.022, 0.022, 0.009 * n, 14), B.xf(at + Vector3(0, top + 0.01 + 0.0045 * n, 0))])
		B.merged(prop, parts, B.plain(color, 0.5), "Chips")

	# The wheel (turns): dark disc, 36 pockets around it, chrome turret.
	var wheel := Node3D.new()
	wheel.name = "Wheel"
	wheel.position = Vector3(-0.58, top + 0.1, 0)
	prop.add_child(wheel)
	B.merged(wheel, [[B.cylinder(0.3, 0.3, 0.025, 36), B.xf(Vector3.ZERO)]], B.plain(Color(0.2, 0.1, 0.05), 0.4), "Disc")
	var red_pockets := []
	var black_pockets := []
	for i in 36:
		var a := i * TAU / 36.0
		var at := Transform3D(Basis(Vector3.UP, a), Vector3(sin(a), 0, cos(a)) * 0.24 + Vector3(0, 0.014, 0))
		((red_pockets if i % 2 == 0 else black_pockets) as Array).append([B.box(Vector3(0.036, 0.006, 0.07)), at])
	B.merged(wheel, red_pockets, B.plain(Color(0.6, 0.04, 0.06), 0.5), "RedPockets")
	B.merged(wheel, black_pockets, B.plain(Color(0.02, 0.02, 0.02), 0.5), "BlackPockets")
	B.merged(wheel, [
		[B.cylinder(0.02, 0.09, 0.07, 16), B.xf(Vector3(0, 0.045, 0))],
		[B.sphere(0.025, 10), B.xf(Vector3(0, 0.09, 0))],
	], B.plain(Color(0.78, 0.74, 0.7), 0.22, 0.95), "Turret")
	B.merged(wheel, [[B.sphere(0.012, 8), B.xf(Vector3(0.21, 0.03, 0.08))]], B.plain(Color(0.92, 0.9, 0.86), 0.3), "Ball")

	prop_collision(prop, Vector3(size.x, top + 0.06, size.y), Vector3(0, (top + 0.06) / 2.0, 0))
	return {"prop": prop, "wheel": wheel}


## A square drain grate in the floor (the intro's last coin falls in it):
## black hole, iron frame and bars, flush with the floor.
static func floor_grate(parent: Node, pos: Vector3, size := 0.34) -> Node3D:
	var prop := prop_node(parent, "FloorGrate", pos)
	B.merged(prop, [[B.box(Vector3(size, 0.004, size)), B.xf(Vector3(0, 0.002, 0))]], B.plain(Color(0.0, 0.0, 0.0), 1.0), "Hole")
	var iron := []
	var bar := 0.018
	for s in [-1.0, 1.0]:
		iron.append([B.box(Vector3(size + bar * 2.0, 0.008, bar)), B.xf(Vector3(0, 0.005, s * (size / 2.0 + bar / 2.0)))])
		iron.append([B.box(Vector3(bar, 0.008, size)), B.xf(Vector3(s * (size / 2.0 + bar / 2.0), 0.005, 0))])
	for i in 5:
		iron.append([B.box(Vector3(0.012, 0.008, size)), B.xf(Vector3(-size / 2.0 + (i + 1) * size / 6.0, 0.005, 0))])
	B.merged(prop, iron, B.plain(Color(0.16, 0.15, 0.15), 0.55, 0.6), "Iron")
	return prop


## A casino stool: round red seat on a chrome pole, a foot ring.
static func casino_stool(parent: Node, pos: Vector3) -> Node3D:
	var prop := prop_node(parent, "Stool", pos)
	B.merged(prop, [
		[B.cylinder(0.025, 0.025, 0.62, 10), B.xf(Vector3(0, 0.33, 0))],
		[B.cylinder(0.18, 0.2, 0.03, 18), B.xf(Vector3(0, 0.015, 0))],
		[B.torus(0.15, 0.17, 18, 6), B.xf(Vector3(0, 0.25, 0))],
	], B.plain(Color(0.7, 0.68, 0.66), 0.25, 0.9), "Chrome")
	B.merged(prop, [[B.cylinder(0.19, 0.17, 0.08, 18), B.xf(Vector3(0, 0.68, 0))]], B.plain(Color(0.45, 0.04, 0.08), 0.45), "Seat")
	prop_collision(prop, Vector3(0.36, 0.72, 0.36), Vector3(0, 0.36, 0))
	return prop


## An emissive material the caller may tween (the kit's emissive() ones are
## shared by every prop using the same color/energy — never animate those).
# =======================================================================
# Old cathedral radio ("La radio", CLAUDE.md §4e): the voices' bubble comes
# out of it. Silent (the game is played on the phone); its dial and the
# cloth behind the grille glow, animated by the scene through the returned
# materials (the radio's own instances).
# =======================================================================

const RADIO_SIZE := Vector3(0.64, 1.15, 0.34)  # standing on the floor, arch included

## Returns {"prop", "dial": dial window material, "grille": the cloth's
## material (emission_energy_multiplier 0 = unlit)}. `group` goes on its
## collision body (one box, the whole radio).
static func radio(parent: Node, pos: Vector3, rot_y := 0.0, group := "") -> Dictionary:
	var prop := prop_node(parent, "Radio", pos, rot_y)
	var w := RADIO_SIZE.x
	var d := RADIO_SIZE.z
	var body_top := 0.83
	var wood := B.textured("PaintedWood008C", Color(0.55, 0.36, 0.26), 1.4)
	var dark := B.textured("PaintedWood005", Color(0.45, 0.32, 0.28), 1.5)
	B.merged(prop, [
		[B.box(Vector3(w, body_top - 0.05, d)), B.xf(Vector3(0, (body_top + 0.05) / 2.0, 0))],
		# The arch: a cylinder lying along z, its lower half inside the body.
		[B.cylinder(w / 2.0, w / 2.0, d, 28), B.xf(Vector3(0, body_top, 0), Vector3(PI / 2.0, 0, 0))],
	], wood, "Cabinet")
	var trim := []
	for x in [-1, 1]:
		trim.append([B.box(Vector3(0.05, body_top - 0.05, 0.04)), B.xf(Vector3(x * (w / 2.0 - 0.025), (body_top + 0.05) / 2.0, d / 2.0 + 0.01))])
		for z in [-1, 1]:
			trim.append([B.box(Vector3(0.07, 0.05, 0.07)), B.xf(Vector3(x * (w / 2.0 - 0.06), 0.025, z * (d / 2.0 - 0.06)))])
	trim.append([B.box(Vector3(w + 0.02, 0.03, d + 0.02)), B.xf(Vector3(0, 0.065, 0))])  # plinth
	# The grille's wooden slats, following the arch.
	var grille_r := 0.22
	var grille_y := 0.87
	for i in 5:
		var x := -0.16 + i * 0.08
		var top := grille_y + sqrt(grille_r * grille_r - x * x) - 0.015
		var bottom := 0.46
		trim.append([B.box(Vector3(0.022, top - bottom, 0.02)), B.xf(Vector3(x, (top + bottom) / 2.0, d / 2.0 + 0.012))])
	trim.append([B.box(Vector3(0.46, 0.025, 0.025)), B.xf(Vector3(0, 0.455, d / 2.0 + 0.012))])
	B.merged(prop, trim, dark, "Trim")

	# Cloth behind the slats (own material: it glows when a voice passes).
	var cloth := StandardMaterial3D.new()
	cloth.albedo_color = Color(0.3, 0.22, 0.16)
	cloth.roughness = 1.0
	cloth.emission_enabled = true
	cloth.emission = Color(1.0, 0.5, 0.2)
	cloth.emission_energy_multiplier = 0.0
	B.merged(prop, [
		[B.box(Vector3(2.0 * grille_r, grille_y - 0.46, 0.01)), B.xf(Vector3(0, (grille_y + 0.46) / 2.0, d / 2.0 + 0.002))],
		[B.cylinder(grille_r, grille_r, 0.01, 24), B.xf(Vector3(0, grille_y, d / 2.0 + 0.002), Vector3(PI / 2.0, 0, 0))],
	], cloth, "Cloth")

	# Dial: chrome bezel, lit amber window, red needle, three knobs.
	B.merged(prop, [
		[B.box(Vector3(0.38, 0.1, 0.012)), B.xf(Vector3(0, 0.34, d / 2.0 + 0.004))],
		[B.cylinder(0.006, 0.006, 0.3, 6), B.xf(Vector3(0.1, body_top + 0.42, -0.08), Vector3(0, 0, deg_to_rad(-22)))],  # antenna
	], B.plain(Color(0.62, 0.6, 0.56), 0.25, 0.9), "Chrome")
	var dial := _own_emissive(Color(1.0, 0.62, 0.26), 1.2)
	B.merged(prop, [[B.box(Vector3(0.33, 0.065, 0.01)), B.xf(Vector3(0, 0.34, d / 2.0 + 0.011))]], dial, "Dial")
	var marks := []
	for i in 9:
		marks.append([B.box(Vector3(0.004, 0.018 if i % 2 == 0 else 0.01, 0.004)), B.xf(Vector3(-0.14 + i * 0.035, 0.36, d / 2.0 + 0.017))])
	B.merged(prop, marks, B.plain(Color(0.1, 0.06, 0.04), 0.8), "DialMarks")
	B.merged(prop, [[B.box(Vector3(0.006, 0.06, 0.006)), B.xf(Vector3(0.03, 0.34, d / 2.0 + 0.02))]],
		B.plain(DecorKit.COL_ACCENT, 0.4), "Needle")
	var knobs := []
	for x in [-0.19, 0.0, 0.19]:
		knobs.append([B.cylinder(0.034, 0.038, 0.035, 14), B.xf(Vector3(x, 0.2, d / 2.0 + 0.017), Vector3(PI / 2.0, 0, 0))])
	B.merged(prop, knobs, B.plain(Color(0.12, 0.08, 0.06), 0.35), "Knobs")
	var plate := print_label("RADIO SCAM", 40, Color(0.75, 0.6, 0.3))
	plate.position = Vector3(0, 0.27, d / 2.0 + 0.012)
	prop.add_child(plate)

	prop_collision(prop, Vector3(w, RADIO_SIZE.y, d), Vector3(0, RADIO_SIZE.y / 2.0, 0), group)
	return {"prop": prop, "dial": dial, "grille": cloth}


# =======================================================================
# Revolver ("La roulette russe", CLAUDE.md §4f): six-shot, blued steel,
# wooden grip. Modeled in meters, barrel toward -z, origin where the hand
# grips it (the rat's hand, the first-person view).
# =======================================================================

## Returns {"prop", "flash": the muzzle flash (hidden; show it a few frames)}.
static func revolver(parent: Node) -> Dictionary:
	var prop := prop_node(parent, "Revolver", Vector3.ZERO)
	var steel := B.plain(Color(0.12, 0.12, 0.14), 0.32, 0.9)
	var wood := B.plain(Color(0.32, 0.16, 0.08), 0.6)
	B.merged(prop, [
		[B.cylinder(0.011, 0.011, 0.16, 12), B.xf(Vector3(0, 0.05, -0.15), Vector3(PI / 2.0, 0, 0))],  # barrel
		[B.box(Vector3(0.008, 0.014, 0.15)), B.xf(Vector3(0, 0.035, -0.14))],  # ejector rod housing
		[B.cylinder(0.024, 0.024, 0.045, 6), B.xf(Vector3(0, 0.042, -0.045), Vector3(PI / 2.0, 0, 0))],  # the six-shot drum
		[B.box(Vector3(0.024, 0.045, 0.075)), B.xf(Vector3(0, 0.035, 0.0))],  # frame
		[B.box(Vector3(0.012, 0.022, 0.02)), B.xf(Vector3(0, 0.066, 0.03), Vector3(-0.5, 0, 0))],  # hammer
		[B.box(Vector3(0.006, 0.012, 0.004)), B.xf(Vector3(0, 0.067, -0.225))],  # front sight
		[B.torus(0.016, 0.021, 12, 6), B.xf(Vector3(0, -0.002, -0.012), Vector3(0, 0, PI / 2.0))],  # trigger guard
		[B.box(Vector3(0.004, 0.022, 0.006)), B.xf(Vector3(0, 0.0, -0.012), Vector3(0.3, 0, 0))],  # trigger
	], steel, "Steel")
	B.merged(prop, [[B.box(Vector3(0.028, 0.085, 0.036)), B.xf(Vector3(0, -0.03, 0.035), Vector3(0.35, 0, 0))]], wood, "Grip")
	var flash := B.merged(prop, [
		[B.sphere(0.045, 8), B.xf(Vector3(0, 0.05, -0.27), Vector3.ZERO, Vector3(1, 1, 1.8))],
	], B.emissive(Color(1.0, 0.7, 0.3), 6.0), "MuzzleFlash")
	flash.visible = false
	return {"prop": prop, "flash": flash}


# =======================================================================
# Cartoon bomb ("La patate chaude", minigame_bomb.gd): a black ball, its
# metal cap, a short fuse and its spark. Modeled in meters, origin where
# the hand holds it (under the ball).
# =======================================================================

## Returns {"prop", "spark" (the fuse's glowing tip: flicker it)}.
static func bomb(parent: Node) -> Dictionary:
	var prop := prop_node(parent, "Bomb", Vector3.ZERO)
	var r := 0.1
	B.merged(prop, [[B.sphere(r, 16), B.xf(Vector3(0, r, 0))]], B.plain(Color(0.05, 0.05, 0.06), 0.3, 0.4), "Ball")
	B.merged(prop, [
		[B.cylinder(0.032, 0.036, 0.035, 12), B.xf(Vector3(0, r * 2.0 + 0.008, 0))],
	], B.plain(Color(0.45, 0.43, 0.4), 0.35, 0.8), "Cap")
	B.merged(prop, [
		[B.cylinder(0.006, 0.006, 0.07, 6), B.xf(Vector3(0.015, r * 2.0 + 0.055, 0), Vector3(0, 0, -0.45))],
	], B.plain(Color(0.6, 0.5, 0.32), 0.9), "Fuse")
	var spark := B.merged(prop, [[B.sphere(0.022, 8), B.xf(Vector3(0.032, r * 2.0 + 0.09, 0))]],
		B.emissive(Color(1.0, 0.62, 0.2), 6.0), "Spark")
	return {"prop": prop, "spark": spark}


## A wedge of cheese lying on its side ("Casse du fromage"), about 0.34 m;
## `gold`: the big one of the delivery.
static func cheese_wedge(parent: Node, pos: Vector3, gold := false) -> Node3D:
	var prop := prop_node(parent, "CheeseWedge", pos)
	var k := 1.5 if gold else 1.0
	var h := 0.13 * k
	var body: Material = B.emissive(Color(1.0, 0.7, 0.12), 0.55) if gold else B.plain(Color(0.95, 0.7, 0.18), 0.55)
	# A 3-sided cylinder is a wedge once squeezed.
	B.merged(prop, [[B.cylinder(0.2 * k, 0.2 * k, h, 3), B.xf(Vector3(0, h / 2.0, 0), Vector3.ZERO, Vector3(0.8, 1, 1.05))]], body, "Paste")
	var holes := []
	for hole in [[0.03, 1.0, 0.06, 0.036], [-0.05, 1.0, -0.03, 0.028], [0.05, 1.0, -0.06, 0.022], [0.0, 0.45, -0.105, 0.03], [0.085, 0.55, 0.01, 0.026], [-0.09, 0.4, 0.0, 0.03]]:
		holes.append([B.sphere(hole[3] * k, 8), B.xf(Vector3(hole[0] * k, h * hole[1], hole[2] * k), Vector3.ZERO, Vector3(1, 0.45, 1))])
	B.merged(prop, holes, B.plain(Color(0.68, 0.42, 0.08), 0.8), "Holes")
	return prop


## The little round table a room's cheeses are kept on.
static func cheese_table(parent: Node, pos: Vector3) -> Node3D:
	var prop := prop_node(parent, "CheeseTable", pos)
	B.merged(prop, [
		[B.cylinder(0.44, 0.44, 0.04, 24), B.xf(Vector3(0, 0.5, 0))],
		[B.cylinder(0.05, 0.05, 0.48, 10), B.xf(Vector3(0, 0.24, 0))],
		[B.cylinder(0.24, 0.27, 0.03, 16), B.xf(Vector3(0, 0.015, 0))],
	], B.plain(Color(0.2, 0.1, 0.07), 0.5), "Wood")
	B.merged(prop, [[B.cylinder(0.38, 0.33, 0.02, 24), B.xf(Vector3(0, 0.53, 0))]], B.plain(Color(0.86, 0.82, 0.74), 0.35), "Plate")
	prop_collision(prop, Vector3(0.6, 0.54, 0.6), Vector3(0, 0.27, 0))
	return prop


static func _own_emissive(color: Color, energy: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = energy
	return mat


static var _coin_mesh: ArrayMesh

## One-shot fountain of spinning gold coins (CPUParticles3D: the
## Compatibility renderer has no GPU particle collisions anyway, and CPU
## ones need no process shader). World-space, so they don't shake with the
## machine. Fire with restart().
static func coin_burst(parent: Node, pos: Vector3, direction: Vector3, spread: float, speed: Vector2,
		amount: int, lifetime: float) -> CPUParticles3D:
	if _coin_mesh == null:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.append_from(B.cylinder(0.026, 0.026, 0.006, 14), 0, B.xf(Vector3.ZERO, Vector3(PI / 2.0, 0, 0)))
		_coin_mesh = st.commit()
	var p := CPUParticles3D.new()
	p.name = "Coins"
	p.position = pos
	p.mesh = _coin_mesh
	p.material_override = B.emissive(Color(1.0, 0.74, 0.22), 1.1)
	p.amount = amount
	p.lifetime = lifetime
	p.one_shot = true
	p.explosiveness = 0.2
	p.emitting = false
	p.local_coords = false
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.08
	p.direction = direction
	p.spread = spread
	p.initial_velocity_min = speed.x
	p.initial_velocity_max = speed.y
	p.gravity = Vector3(0, -9.8, 0)
	p.particle_flag_rotate_y = true
	p.angular_velocity_min = 300.0
	p.angular_velocity_max = 720.0
	p.angle_max = 360.0
	parent.add_child(p)
	return p


## One-shot burst of orange sparks (streaks aligned on their velocity).
static func spark_burst(parent: Node, pos: Vector3) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.name = "Sparks"
	p.position = pos
	p.mesh = B.box(Vector3(0.008, 0.045, 0.008))
	p.material_override = B.emissive(Color(1.0, 0.55, 0.15), 5.0)
	p.amount = 46
	p.lifetime = 0.55
	p.one_shot = true
	p.explosiveness = 0.9
	p.emitting = false
	p.local_coords = false
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(0.18, 0.08, 0.01)
	p.direction = Vector3(0, 0.4, 1)
	p.spread = 70.0
	p.initial_velocity_min = 1.8
	p.initial_velocity_max = 4.2
	p.gravity = Vector3(0, -9.8, 0)
	p.particle_flag_align_y = true
	parent.add_child(p)
	return p


# =======================================================================
# Handset held in hand (first-person view during a call, handset_view.gd)
# =======================================================================

## The red phone's handset at real size, standing up: earpiece at the top
## (+y), mouthpiece at the bottom, cups facing +z, coiled cord hanging from
## the bottom. Visual only. Slightly emissive so it reads in dark rooms.
static func handset(parent: Node) -> Node3D:
	var prop := prop_node(parent, "Handset", Vector3.ZERO)
	if _handset_mat == null:
		_handset_mat = StandardMaterial3D.new()
		_handset_mat.albedo_color = Color(0.72, 0.03, 0.06)
		_handset_mat.roughness = 0.3
		_handset_mat.emission_enabled = true
		_handset_mat.emission = Color(0.72, 0.03, 0.06)
		_handset_mat.emission_energy_multiplier = 0.25
	# The phone's own handset (Blender), stood up: arched handle, cups toward
	# +z, coiled cord hanging from the mouthpiece.
	model(prop, HANDSET_MODEL, {
		"PhoneRed": _handset_mat,
		"PhoneDark": B.plain(Color(0.08, 0.02, 0.03), 0.6),
	}, "Model")
	return prop


static var _handset_mat: StandardMaterial3D
