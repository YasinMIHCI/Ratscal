extends RefCounted
## Furniture and clutter that fill the room around the phone corner
## (owner's request 2026-10-12: "la salle fait un peu vide"). Same rules as
## decor_props.gd: modeled in code from primitives, built in local space
## facing +z, one merged mesh per material, own StaticBody3D when solid.
## Static functions only:
##     const DecorFurniture := preload("res://scripts/decor/decor_furniture.gd")
## Where each piece goes: decor_layout.gd.
##
## Random-looking details (books, notes) use a fixed-seed RNG, so every
## player sees the same room.

const DecorKit := preload("res://scripts/decor/decor_kit.gd")
const DecorProps := preload("res://scripts/decor/decor_props.gd")
const B := DecorKit
const P := DecorProps
const AmbientPlayer := preload("res://scripts/audio/ambient_player.gd")

const PAPER_SHADER := "res://assets/shaders/paper.gdshader"


# =======================================================================
# Shared materials
# =======================================================================

static func _wood() -> Material:
	return B.textured("PaintedWood008C", Color(0.62, 0.48, 0.52), 1.4)


static func _dark_wood() -> Material:
	return B.textured("PaintedWood005", Color(0.8, 0.7, 0.7), 1.5)


static func _brass() -> Material:
	return B.plain(Color(0.5, 0.4, 0.25), 0.3, 0.9)


static func _black_metal() -> Material:
	return B.plain(Color(0.06, 0.06, 0.06), 0.45, 0.7)


static func _cardboard() -> Material:
	return B.plain(Color(0.42, 0.31, 0.19), 0.95)


static func _paper_white() -> Material:
	return B.plain(Color(0.78, 0.74, 0.65), 0.9)


## Worn upholstery: the plaster texture's bumps and stains read as old
## velvet once tinted and tiled small.
static func _fabric(color: Color) -> Material:
	return B.textured("Plaster007", color, 3.2, 0.7)


## A thin cylinder from `a` to `b` (string, pipe, stem...).
static func _segment(a: Vector3, b: Vector3, radius: float, segments := 6) -> Array:
	var dir := b - a
	var length := dir.length()
	var y := dir / length
	var ref := Vector3.BACK if absf(y.z) < 0.9 else Vector3.RIGHT
	var x := y.cross(ref).normalized()
	var z := x.cross(y)
	return [B.cylinder(radius, radius, length, segments), Transform3D(Basis(x, y, z), (a + b) / 2.0)]


## A loose sheet of paper (paper.gdshader, barely torn), lying where it's
## put; optional handwriting on it. Faces +z: rotate x by -PI/2 to lay it
## flat on a table / the floor.
static func loose_paper(parent: Node, pos: Vector3, rot: Vector3, size: Vector2, seed: float,
		text := "", font_size := 24, design := 0) -> Node3D:
	var sheet := Node3D.new()
	sheet.name = "LoosePaper"
	sheet.position = pos
	sheet.rotation = rot
	parent.add_child(sheet)
	var mesh := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = size
	mesh.mesh = quad
	mesh.material_override = B.shader_material(PAPER_SHADER,
		{"seed": seed, "design": design, "paper_color": B.COL_PAPER, "tear": 0.012 if design != 2 else 0.0})
	sheet.add_child(mesh)
	if text != "":
		var label := _hand_label(text, font_size, B.COL_INK)
		label.width = (size.x - 0.03) / label.pixel_size
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.position = Vector3(-size.x / 2.0 + 0.015, size.y / 2.0 - 0.015, 0.002)
		sheet.add_child(label)
	return sheet


static func _hand_label(text: String, font_size: int, color: Color) -> Label3D:
	var label := Label3D.new()
	label.text = text
	label.font = B.font("hand")
	label.font_size = font_size
	label.pixel_size = 0.001
	label.modulate = color
	label.outline_size = 0
	label.shaded = true
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	return label


## Loops a property back and forth forever (stuck clock hand, blinking LED).
## Needs `node` inside the tree; silently does nothing otherwise.
static func _loop(node: Node, property: String, a: Variant, b: Variant, seconds_a: float, seconds_b: float) -> void:
	if not node.is_inside_tree():
		return
	var tween := node.create_tween().set_loops()
	tween.tween_property(node, property, b, seconds_a)
	tween.tween_property(node, property, a, seconds_b)


# =======================================================================
# Bookshelf: books, phone books, a radio, a dusty globe
# =======================================================================

static func bookshelf(parent: Node, pos: Vector3, rot_y := 0.0) -> Node3D:
	var prop := P.prop_node(parent, "Bookshelf", pos, rot_y)
	var w := 1.0
	var h := 1.95
	var d := 0.32
	var t := 0.03
	var shelf_tops := [0.06, 0.5125, 0.9625, 1.4125]  # where things stand
	var frame := [
		[B.box(Vector3(t, h, d)), B.xf(Vector3(-w / 2.0 + t / 2.0, h / 2.0, 0))],
		[B.box(Vector3(t, h, d)), B.xf(Vector3(w / 2.0 - t / 2.0, h / 2.0, 0))],
		[B.box(Vector3(w, 0.03, d)), B.xf(Vector3(0, h - 0.015, 0))],
		[B.box(Vector3(w - 0.02, 0.06, d - 0.02)), B.xf(Vector3(0, 0.03, 0))],
		[B.box(Vector3(w, h, 0.012)), B.xf(Vector3(0, h / 2.0, -d / 2.0 + 0.006))],
	]
	for y in shelf_tops.slice(1):
		frame.append([B.box(Vector3(w - 2.0 * t, 0.025, d - 0.015)), B.xf(Vector3(0, y - 0.0125, 0))])
	B.merged(prop, frame, _wood(), "Frame")

	var rng := RandomNumberGenerator.new()
	rng.seed = 1987
	var colors := [Color(0.38, 0.09, 0.1), Color(0.12, 0.2, 0.17), Color(0.42, 0.33, 0.18),
		Color(0.14, 0.14, 0.22), Color(0.55, 0.5, 0.42)]
	var groups := []
	for c in colors:
		groups.append([])
	# Shelf i: books from x_from to x_to (the rest is for objects).
	var runs := [[-0.46, 0.0], [-0.46, 0.46], [-0.46, 0.12], [-0.2, 0.46]]
	for i in 4:
		var x: float = runs[i][0]
		var leaning := false
		while x < runs[i][1] - 0.03:
			var bw := rng.randf_range(0.022, 0.05)
			var bh := rng.randf_range(0.2, 0.33)
			var bd := rng.randf_range(0.19, 0.25)
			var gap := rng.randf() < 0.07
			if gap and not leaning:
				# One book leaning on its neighbour, then a gap.
				var lean := 0.35
				groups[rng.randi() % colors.size()].append([B.box(Vector3(bw, bh, bd)),
					B.xf(Vector3(x + sin(lean) * bh / 2.0 + bw / 2.0, shelf_tops[i] + cos(lean) * bh / 2.0, 0.02), Vector3(0, 0, -lean))])
				x += sin(lean) * bh + bw + 0.04
				leaning = true
				continue
			groups[rng.randi() % colors.size()].append([B.box(Vector3(bw, bh, bd)),
				B.xf(Vector3(x + bw / 2.0, shelf_tops[i] + bh / 2.0, d / 2.0 - bd / 2.0 - 0.02))])
			x += bw + 0.002
	for g in colors.size():
		if not groups[g].is_empty():
			B.merged(prop, groups[g], B.plain(colors[g], 0.85), "Books%d" % g)

	# Bottom shelf, right: a stack of thick yellowed phone books.
	var phone_books := []
	for k in 5:
		phone_books.append([B.box(Vector3(0.3, 0.07, 0.22)),
			B.xf(Vector3(0.24 + rng.randf_range(-0.02, 0.02), 0.06 + 0.035 + k * 0.071, 0.0), Vector3(0, rng.randf_range(-0.12, 0.12), 0))])
	B.merged(prop, phone_books, B.plain(Color(0.62, 0.52, 0.22), 0.9), "PhoneBooks")
	var spine := _print_spine("ANNUAIRE", Color(0.15, 0.1, 0.05))
	spine.position = Vector3(0.24, 0.06 + 0.035 + 2 * 0.071, 0.112)
	prop.add_child(spine)

	# Third shelf, right: an old radio.
	var radio_y: float = shelf_tops[2]
	B.merged(prop, [
		[B.box(Vector3(0.3, 0.18, 0.15)), B.xf(Vector3(0.3, radio_y + 0.09, 0.0))],
		[B.cylinder(0.02, 0.02, 0.02, 10), B.xf(Vector3(0.4, radio_y + 0.06, 0.08), Vector3(PI / 2.0, 0, 0))],
		[B.cylinder(0.02, 0.02, 0.02, 10), B.xf(Vector3(0.4, radio_y + 0.12, 0.08), Vector3(PI / 2.0, 0, 0))],
	], B.plain(Color(0.3, 0.17, 0.1), 0.4), "Radio")
	B.merged(prop, [[B.box(Vector3(0.16, 0.13, 0.01)), B.xf(Vector3(0.24, radio_y + 0.09, 0.075))]],
		B.plain(Color(0.6, 0.55, 0.42), 0.9), "RadioGrille")

	# Top shelf, left: a jar and a small sepia photo leaning on the back.
	var top_y: float = shelf_tops[3]
	B.merged(prop, [[B.cylinder(0.05, 0.05, 0.16, 12), B.xf(Vector3(-0.38, top_y + 0.08, 0.0))]],
		B.plain(Color(0.35, 0.3, 0.2), 0.2, 0.1), "Jar")
	loose_paper(prop, Vector3(-0.27, top_y + 0.09, -0.05), Vector3(-0.15, 0.2, 0), Vector2(0.13, 0.17), 3.0, "", 20, 2)

	# On top: a dusty globe on its stand.
	B.merged(prop, [
		[B.cylinder(0.07, 0.08, 0.02, 12), B.xf(Vector3(0.25, h + 0.01, 0))],
		[B.cylinder(0.008, 0.008, 0.1, 6), B.xf(Vector3(0.25, h + 0.06, 0))],
	], _brass(), "GlobeStand")
	B.merged(prop, [[B.sphere(0.13, 16), B.xf(Vector3(0.25, h + 0.22, 0), Vector3(0.4, 0, 0.3))]],
		B.plain(Color(0.35, 0.4, 0.3), 0.7), "Globe")

	P.prop_collision(prop, Vector3(w, h, d), Vector3(0, h / 2.0, 0))
	return prop


static func _print_spine(text: String, color: Color) -> Label3D:
	var label := P.print_label(text, 40, color)
	return label


# =======================================================================
# The scammer's desk: typewriter (with the scam letter), lamp, mug...
# =======================================================================

static func writing_desk(parent: Node, pos: Vector3, rot_y := 0.0) -> Node3D:
	var prop := P.prop_node(parent, "WritingDesk", pos, rot_y)
	var w := 1.3
	var d := 0.6
	var h := 0.76
	var top := h
	# Right: drawer pedestal; left: two legs; back modesty panel.
	B.merged(prop, [
		[B.box(Vector3(w, 0.035, d)), B.xf(Vector3(0, h - 0.0175, 0))],
		[B.box(Vector3(0.42, h - 0.035, d - 0.04)), B.xf(Vector3(w / 2.0 - 0.23, (h - 0.035) / 2.0, 0))],
		[B.box(Vector3(0.05, h - 0.035, 0.05)), B.xf(Vector3(-w / 2.0 + 0.05, (h - 0.035) / 2.0, d / 2.0 - 0.05))],
		[B.box(Vector3(0.05, h - 0.035, 0.05)), B.xf(Vector3(-w / 2.0 + 0.05, (h - 0.035) / 2.0, -d / 2.0 + 0.05))],
		[B.box(Vector3(w - 0.5, 0.35, 0.02)), B.xf(Vector3(-0.2, h - 0.21, -d / 2.0 + 0.03))],
	], _wood(), "Body")
	var fronts := []
	var knobs := []
	for k in 3:
		var y := 0.13 + k * 0.215
		fronts.append([B.box(Vector3(0.38, 0.19, 0.02)), B.xf(Vector3(w / 2.0 - 0.23, y, d / 2.0 - 0.01))])
		knobs.append([B.box(Vector3(0.1, 0.015, 0.02)), B.xf(Vector3(w / 2.0 - 0.23, y + 0.04, d / 2.0 + 0.012))])
	B.merged(prop, fronts, B.textured("PaintedWood008C", Color(0.72, 0.56, 0.6), 1.4), "Drawers")
	B.merged(prop, knobs, _brass(), "Handles")

	_typewriter(prop, Vector3(0.05, top, 0.02))

	# Stack of paper, a notepad with a list of names.
	var stack := []
	for k in 6:
		stack.append([B.box(Vector3(0.21, 0.012, 0.29)), B.xf(Vector3(-0.42, top + 0.006 + k * 0.012, -0.1), Vector3(0, k * 0.07 - 0.15, 0))])
	B.merged(prop, stack, _paper_white(), "PaperStack")
	loose_paper(prop, Vector3(-0.32, top + 0.002, 0.17), Vector3(-PI / 2.0, 0.3, 0), Vector2(0.15, 0.2), 4.0,
		"A RAPPELER :\nMme Ginette\nM. Dupont\nTonton Gégé\nla voisine ?", 22)

	# Mug + ashtray with butts.
	mug(prop, Vector3(0.5, top, 0.15))
	ashtray(prop, Vector3(0.48, top, -0.12))

	# Green banker's lamp: the shade glows a little, no real light.
	var lamp_at := Vector3(-0.52, top, -0.18)
	B.merged(prop, [
		[B.box(Vector3(0.16, 0.025, 0.1)), B.xf(lamp_at + Vector3(0, 0.0125, 0))],
		[B.cylinder(0.008, 0.008, 0.3, 6), B.xf(lamp_at + Vector3(0, 0.16, -0.02))],
	], _brass(), "LampBrass")
	B.merged(prop, [[B.cylinder(0.055, 0.055, 0.3, 12), B.xf(lamp_at + Vector3(0, 0.32, 0.03), Vector3(0, 0, PI / 2.0), Vector3(1, 1, 0.55))]],
		B.emissive(Color(0.12, 0.42, 0.22), 0.6), "LampShade")
	B.merged(prop, [[B.box(Vector3(0.26, 0.008, 0.04)), B.xf(lamp_at + Vector3(0, 0.295, 0.03))]],
		B.emissive(Color(1.0, 0.8, 0.55), 2.5), "LampGlow")

	P.prop_collision(prop, Vector3(w, h, d), Vector3(0, h / 2.0, 0))
	return prop


static func _typewriter(parent: Node3D, at: Vector3) -> void:
	var body := B.plain(Color(0.1, 0.1, 0.1), 0.35, 0.4)
	B.merged(parent, [
		[B.box(Vector3(0.36, 0.06, 0.28)), B.xf(at + Vector3(0, 0.03, 0))],
		[B.box(Vector3(0.36, 0.07, 0.12)), B.xf(at + Vector3(0, 0.085, -0.08))],
		[B.cylinder(0.026, 0.026, 0.4, 14), B.xf(at + Vector3(0, 0.15, -0.09), Vector3(0, 0, PI / 2.0))],  # platen
		[B.cylinder(0.006, 0.006, 0.08, 6), B.xf(at + Vector3(-0.22, 0.16, -0.06), Vector3(0, 0, 0.9))],  # return lever
	], body, "Typewriter")
	var keys := []
	for row in 4:
		for col in 10:
			keys.append([B.cylinder(0.009, 0.009, 0.012, 8),
				B.xf(at + Vector3(-0.135 + col * 0.03 + row * 0.006, 0.065 + row * 0.012, 0.12 - row * 0.03))])
	B.merged(parent, keys, B.plain(Color(0.75, 0.72, 0.65), 0.5), "Keys")
	# The letter in the machine.
	loose_paper(parent, at + Vector3(0, 0.25, -0.1), Vector3(-0.18, 0, 0), Vector2(0.21, 0.2), 9.0,
		"Madame, Monsieur,\nVous avez GAGNÉ\n10 000 F !! Pour les\nrecevoir, rappelez", 20)


static func mug(parent: Node3D, at: Vector3) -> void:
	var ring := B.torus(0.02, 0.03, 10, 6)
	B.merged(parent, [
		[B.cylinder(0.04, 0.036, 0.1, 14), B.xf(at + Vector3(0, 0.05, 0))],
		[ring, B.xf(at + Vector3(0.045, 0.05, 0), Vector3(PI / 2.0, 0, 0))],
	], B.plain(Color(0.7, 0.66, 0.58), 0.35), "Mug")
	B.merged(parent, [[B.cylinder(0.034, 0.034, 0.004, 12), B.xf(at + Vector3(0, 0.085, 0))]],
		B.plain(Color(0.08, 0.04, 0.02), 0.2), "Coffee")


static func ashtray(parent: Node3D, at: Vector3) -> void:
	B.merged(parent, [[B.cylinder(0.065, 0.055, 0.025, 14), B.xf(at + Vector3(0, 0.0125, 0))]],
		B.plain(Color(0.18, 0.16, 0.15), 0.2, 0.3), "Ashtray")
	var butts := []
	for k in 4:
		var a := k * 1.7
		butts.append([B.cylinder(0.005, 0.005, 0.04, 6),
			B.xf(at + Vector3(cos(a) * 0.03, 0.03, sin(a) * 0.03), Vector3(PI / 2.0, a, 0.3))])
	B.merged(parent, butts, B.plain(Color(0.82, 0.78, 0.68), 0.9), "Butts")


# =======================================================================
# Wooden chair
# =======================================================================

static func chair(parent: Node, pos: Vector3, rot_y := 0.0) -> Node3D:
	var prop := P.prop_node(parent, "Chair", pos, rot_y)
	var s := 0.42
	var seat_y := 0.46
	var parts := [[B.box(Vector3(s + 0.02, 0.035, s)), B.xf(Vector3(0, seat_y, 0))]]
	for x in [-1, 1]:
		parts.append([B.box(Vector3(0.035, seat_y, 0.035)), B.xf(Vector3(x * (s / 2.0 - 0.02), seat_y / 2.0, s / 2.0 - 0.02))])
		parts.append([B.box(Vector3(0.035, 0.95, 0.035)), B.xf(Vector3(x * (s / 2.0 - 0.02), 0.475, -s / 2.0 + 0.02), Vector3(-0.06, 0, 0))])
	parts.append([B.box(Vector3(s, 0.07, 0.025)), B.xf(Vector3(0, 0.9, -s / 2.0 + 0.005), Vector3(-0.06, 0, 0))])
	for k in 3:
		parts.append([B.box(Vector3(0.03, 0.4, 0.015)), B.xf(Vector3(-0.1 + k * 0.1, 0.67, -s / 2.0 + 0.015), Vector3(-0.06, 0, 0))])
	B.merged(prop, parts, _wood(), "Chair")
	P.prop_collision(prop, Vector3(s, 0.95, s), Vector3(0, 0.475, 0))
	return prop


# =======================================================================
# Cork board: victims' cards, a photo, red strings between the pins
# =======================================================================

static func corkboard(parent: Node, pos: Vector3, rot_y := 0.0, size := Vector2(1.3, 0.85)) -> Node3D:
	var prop := P.prop_node(parent, "Corkboard", pos, rot_y)
	B.merged(prop, [[B.box(Vector3(size.x, size.y, 0.02)), B.xf(Vector3(0, 0, 0.01))]],
		B.plain(Color(0.5, 0.35, 0.21), 1.0), "Cork")
	var f := 0.04
	B.merged(prop, [
		[B.box(Vector3(size.x + 2.0 * f, f, 0.035)), B.xf(Vector3(0, size.y / 2.0 + f / 2.0, 0.0175))],
		[B.box(Vector3(size.x + 2.0 * f, f, 0.035)), B.xf(Vector3(0, -size.y / 2.0 - f / 2.0, 0.0175))],
		[B.box(Vector3(f, size.y, 0.035)), B.xf(Vector3(-size.x / 2.0 - f / 2.0, 0, 0.0175))],
		[B.box(Vector3(f, size.y, 0.035)), B.xf(Vector3(size.x / 2.0 + f / 2.0, 0, 0.0175))],
	], _dark_wood(), "Frame")

	# [center, size, text, design]
	var cards := [
		[Vector2(-0.43, 0.17), Vector2(0.24, 0.17), "Mme GINETTE\n06 12 .. ..\ncrédule +++", 0],
		[Vector2(0.0, 0.22), Vector2(0.2, 0.15), "M. DUPONT\nveuf, riche", 0],
		[Vector2(0.43, 0.14), Vector2(0.17, 0.22), "", 2],
		[Vector2(-0.33, -0.2), Vector2(0.22, 0.15), "CODE CB\n????", 0],
		[Vector2(0.24, -0.2), Vector2(0.26, 0.16), "LE GROS COUP\n13 octobre", 0],
	]
	var pins := []
	for i in cards.size():
		var c: Array = cards[i]
		var center: Vector2 = c[0]
		var csize: Vector2 = c[1]
		P.pinned_paper(prop, Vector3(center.x, center.y, 0.022), Vector3(0, 0, (i % 3 - 1) * 0.06), csize,
			c[2], 26, 20.0 + i, c[3])
		pins.append(Vector3(center.x, center.y + csize.y * 0.44, 0.03))
	# Red string: everything leads to the big job.
	var strings := []
	for i in [0, 1, 2, 3]:
		strings.append(_segment(pins[i], pins[4], 0.0025, 4))
	strings.append(_segment(pins[0], pins[1], 0.0025, 4))
	B.merged(prop, strings, B.plain(Color(0.7, 0.04, 0.06), 0.6), "String")
	return prop


# =======================================================================
# Framed photo (sepia, face scratched out)
# =======================================================================

static func framed_photo(parent: Node, pos: Vector3, rot_y: float, size: Vector2, seed: float) -> Node3D:
	var prop := P.prop_node(parent, "FramedPhoto", pos, rot_y)
	var f := 0.035
	B.merged(prop, [
		[B.box(Vector3(size.x + 2.0 * f, f, 0.025)), B.xf(Vector3(0, size.y / 2.0 + f / 2.0, 0.0125))],
		[B.box(Vector3(size.x + 2.0 * f, f, 0.025)), B.xf(Vector3(0, -size.y / 2.0 - f / 2.0, 0.0125))],
		[B.box(Vector3(f, size.y, 0.025)), B.xf(Vector3(-size.x / 2.0 - f / 2.0, 0, 0.0125))],
		[B.box(Vector3(f, size.y, 0.025)), B.xf(Vector3(size.x / 2.0 + f / 2.0, 0, 0.0125))],
	], _dark_wood(), "Frame")
	loose_paper(prop, Vector3(0, 0, 0.006), Vector3.ZERO, size, seed, "", 20, 2)
	return prop


# =======================================================================
# Wall clock, stopped at 3:33 — the second hand twitches in place
# =======================================================================

static func wall_clock(parent: Node, pos: Vector3, rot_y := 0.0) -> Node3D:
	var prop := P.prop_node(parent, "WallClock", pos, rot_y)
	var r := 0.17
	B.merged(prop, [[B.cylinder(r, r, 0.05, 24), B.xf(Vector3(0, 0, 0.025), Vector3(PI / 2.0, 0, 0))]],
		_dark_wood(), "Rim")
	B.merged(prop, [[B.cylinder(r - 0.02, r - 0.02, 0.004, 24), B.xf(Vector3(0, 0, 0.051), Vector3(PI / 2.0, 0, 0))]],
		B.plain(Color(0.82, 0.78, 0.68), 0.6), "Face")
	var marks := []
	for k in 12:
		var a := k * TAU / 12.0
		var len := 0.03 if k % 3 == 0 else 0.015
		marks.append([B.box(Vector3(0.008, len, 0.003)),
			B.xf(Vector3(sin(a), cos(a), 0) * (r - 0.04) + Vector3(0, 0, 0.054), Vector3(0, 0, -a))])
	# Hands: 3:33 — hour hand just past the 3, minute hand on 33.
	marks.append(_hand(deg_to_rad(90.0 + 33.0 * 0.5), 0.07, 0.012))
	marks.append(_hand(deg_to_rad(33.0 * 6.0), 0.11, 0.008))
	B.merged(prop, marks, B.plain(Color(0.05, 0.05, 0.05), 0.5), "Marks")

	var second := Node3D.new()
	second.name = "SecondHand"
	second.position = Vector3(0, 0, 0.06)
	prop.add_child(second)
	B.merged(second, [[B.box(Vector3(0.004, 0.13, 0.002)), B.xf(Vector3(0, 0.05, 0))]],
		B.plain(Color(0.7, 0.05, 0.05), 0.5), "Hand")
	second.rotation.z = -deg_to_rad(42.0)
	_loop(second, "rotation:z", -deg_to_rad(42.0), -deg_to_rad(48.0), 0.08, 0.9)
	AmbientPlayer.attach(prop, "amb_clock", Vector3(0, 0, 0.06), Vector2(0.98, 0.98), 0.8, 6.0)
	return prop


static func _hand(angle_cw: float, length: float, width: float) -> Array:
	var dir := Vector3(sin(angle_cw), cos(angle_cw), 0)
	return [B.box(Vector3(width, length, 0.003)), B.xf(dir * length / 2.0 + Vector3(0, 0, 0.057), Vector3(0, 0, -angle_cw))]


# =======================================================================
# Cast-iron radiator
# =======================================================================

static func radiator(parent: Node, pos: Vector3, rot_y := 0.0, length := 0.9) -> Node3D:
	var prop := P.prop_node(parent, "Radiator", pos, rot_y)
	var ribs := int(length / 0.075)
	var parts := []
	for k in ribs:
		var x := -length / 2.0 + 0.0375 + k * 0.075
		parts.append([B.box(Vector3(0.055, 0.56, 0.11)), B.xf(Vector3(x, 0.4, 0.07))])
	parts.append([B.cylinder(0.025, 0.025, length, 10), B.xf(Vector3(0, 0.66, 0.07), Vector3(0, 0, PI / 2.0))])
	parts.append([B.cylinder(0.025, 0.025, length, 10), B.xf(Vector3(0, 0.14, 0.07), Vector3(0, 0, PI / 2.0))])
	parts.append([B.box(Vector3(0.04, 0.12, 0.04)), B.xf(Vector3(-length / 2.0 + 0.1, 0.06, 0.07))])
	parts.append([B.box(Vector3(0.04, 0.12, 0.04)), B.xf(Vector3(length / 2.0 - 0.1, 0.06, 0.07))])
	B.merged(prop, parts, B.plain(Color(0.52, 0.48, 0.4), 0.55, 0.35), "Body")
	B.merged(prop, [
		[B.cylinder(0.012, 0.012, 0.12, 8), B.xf(Vector3(length / 2.0 + 0.04, 0.14, 0.07), Vector3(0, 0, PI / 2.0))],
		[B.cylinder(0.03, 0.03, 0.02, 10), B.xf(Vector3(length / 2.0 + 0.1, 0.14, 0.07), Vector3(0, 0, PI / 2.0))],
	], B.plain(Color(0.35, 0.22, 0.14), 0.5, 0.8), "Valve")
	P.prop_collision(prop, Vector3(length, 0.7, 0.14), Vector3(0, 0.35, 0.07))
	AmbientPlayer.attach(prop, "amb_radiator", Vector3(0, 0.4, 0.07), Vector2(18.0, 45.0))
	return prop


# =======================================================================
# Cardboard boxes (archives), labeled by hand
# =======================================================================

static func cardboard_boxes(parent: Node, pos: Vector3, rot_y := 0.0) -> Node3D:
	var prop := P.prop_node(parent, "CardboardBoxes", pos, rot_y)
	# [size, position (bottom center), yaw, label]
	var boxes := [
		[Vector3(0.52, 0.4, 0.42), Vector3(0, 0, 0), 0.05, "ANNUAIRES 87"],
		[Vector3(0.46, 0.34, 0.38), Vector3(0.02, 0.4, 0.01), -0.18, "VICTIMES A-L"],
		[Vector3(0.4, 0.3, 0.34), Vector3(0.05, 0.74, -0.02), 0.25, "NE PAS OUVRIR"],
		[Vector3(0.42, 0.32, 0.36), Vector3(0.5, 0, 0.02), -0.4, "VICTIMES M-Z"],
	]
	var card := []
	var tape := []
	for bx in boxes:
		var size: Vector3 = bx[0]
		var at: Vector3 = bx[1]
		var yaw: float = bx[2]
		var basis := Basis.from_euler(Vector3(0, yaw, 0))
		card.append([B.box(size), Transform3D(basis, at + Vector3(0, size.y / 2.0, 0))])
		tape.append([B.box(Vector3(0.06, 0.004, size.z + 0.004)), Transform3D(basis, at + Vector3(0, size.y + 0.002, 0))])
		var label := _hand_label(bx[3], 46, Color(0.1, 0.08, 0.08))
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.position = at + basis * Vector3(0, size.y * 0.55, size.z / 2.0 + 0.002)
		label.rotation.y = yaw
		prop.add_child(label)
	B.merged(prop, card, _cardboard(), "Boxes")
	B.merged(prop, tape, B.plain(Color(0.6, 0.52, 0.36), 0.4), "Tape")
	P.prop_collision(prop, Vector3(0.95, 1.05, 0.5), Vector3(0.22, 0.52, 0))
	return prop


# =======================================================================
# Velvet armchair / sofa
# =======================================================================

static func armchair(parent: Node, pos: Vector3, rot_y := 0.0, color := Color(0.17, 0.27, 0.24)) -> Node3D:
	return _seat(parent, "Armchair", pos, rot_y, color, 1)


static func sofa(parent: Node, pos: Vector3, rot_y := 0.0, color := Color(0.33, 0.11, 0.11)) -> Node3D:
	return _seat(parent, "Sofa", pos, rot_y, color, 3)


## `seats` cushions wide (0.58 m each), arms on both sides.
static func _seat(parent: Node, node_name: String, pos: Vector3, rot_y: float, color: Color, seats: int) -> Node3D:
	var prop := P.prop_node(parent, node_name, pos, rot_y)
	var inner := seats * 0.58
	var w := inner + 0.26
	var d := 0.82
	var fabric := _fabric(color)
	var body := [
		[B.box(Vector3(w, 0.26, d)), B.xf(Vector3(0, 0.25, 0))],  # base
		[B.box(Vector3(w, 0.5, 0.2)), B.xf(Vector3(0, 0.62, -d / 2.0 + 0.1), Vector3(-0.08, 0, 0))],  # back
	]
	for side in [-1, 1]:
		body.append([B.box(Vector3(0.13, 0.26, d - 0.06)), B.xf(Vector3(side * (w / 2.0 - 0.065), 0.5, 0.02))])
		body.append([B.cylinder(0.075, 0.075, d - 0.06, 12), B.xf(Vector3(side * (w / 2.0 - 0.065), 0.63, 0.02), Vector3(PI / 2.0, 0, 0))])
	for k in seats:
		var x := -inner / 2.0 + 0.29 + k * 0.58
		body.append([B.box(Vector3(0.56, 0.12, d - 0.26)), B.xf(Vector3(x, 0.44, 0.08), Vector3(0, 0, (k - 1) * 0.015))])
		body.append([B.box(Vector3(0.54, 0.4, 0.14)), B.xf(Vector3(x, 0.7, -d / 2.0 + 0.24), Vector3(-0.18, 0, 0))])
	B.merged(prop, body, fabric, "Upholstery")
	var legs := []
	for x in [-1, 1]:
		for z in [-1, 1]:
			legs.append([B.cylinder(0.025, 0.018, 0.12, 8), B.xf(Vector3(x * (w / 2.0 - 0.07), 0.06, z * (d / 2.0 - 0.07)))])
	B.merged(prop, legs, _dark_wood(), "Legs")
	P.prop_collision(prop, Vector3(w, 0.9, d), Vector3(0, 0.45, 0))
	return prop


# =======================================================================
# Floor lamp (a real, dim, warm light), dying plant, waste bin
# =======================================================================

static func floor_lamp(parent: Node, pos: Vector3, energy := 0.55) -> Node3D:
	var prop := P.prop_node(parent, "FloorLamp", pos)
	B.merged(prop, [
		[B.cylinder(0.13, 0.15, 0.03, 16), B.xf(Vector3(0, 0.015, 0))],
		[B.cylinder(0.012, 0.012, 1.45, 8), B.xf(Vector3(0, 0.75, 0))],
	], _brass(), "Stand")
	B.merged(prop, [[B.cylinder(0.13, 0.22, 0.28, 18), B.xf(Vector3(0, 1.55, 0))]],
		B.emissive(Color(0.95, 0.7, 0.45), 0.9), "Shade")
	var light := OmniLight3D.new()
	light.name = "FloorLampLight"
	light.position = Vector3(0, 1.35, 0.15)
	light.light_color = Color(1.0, 0.72, 0.45)
	light.light_energy = energy
	light.omni_range = 3.2
	light.omni_attenuation = 1.4
	prop.add_child(light)
	P.prop_collision(prop, Vector3(0.3, 1.7, 0.3), Vector3(0, 0.85, 0))
	return prop


static func potted_plant(parent: Node, pos: Vector3) -> Node3D:
	var prop := P.prop_node(parent, "PottedPlant", pos)
	B.merged(prop, [
		[B.cylinder(0.17, 0.12, 0.32, 14), B.xf(Vector3(0, 0.16, 0))],
		[B.cylinder(0.18, 0.18, 0.03, 14), B.xf(Vector3(0, 0.32, 0))],
	], B.plain(Color(0.5, 0.25, 0.16), 0.85), "Pot")
	var rng := RandomNumberGenerator.new()
	rng.seed = 33
	var stems := []
	var leaves_alive := []
	var leaves_dead := []
	for k in 7:
		var a := k * TAU / 7.0 + rng.randf_range(-0.3, 0.3)
		var tilt := rng.randf_range(0.2, 0.75)
		var length := rng.randf_range(0.45, 0.8)
		var base := Vector3(cos(a) * 0.04, 0.32, sin(a) * 0.04)
		var tip := base + Vector3(cos(a) * sin(tilt), cos(tilt), sin(a) * sin(tilt)) * length
		stems.append(_segment(base, tip, 0.008, 5))
		# Leaf drooping from the tip.
		var leaf := [B.sphere(0.07, 8), B.xf(tip + Vector3(cos(a) * 0.05, -0.04, sin(a) * 0.05), Vector3(0.5, -a, 0.6), Vector3(1.0, 0.18, 0.5))]
		if rng.randf() < 0.45:
			leaves_dead.append(leaf)
		else:
			leaves_alive.append(leaf)
	B.merged(prop, stems, B.plain(Color(0.3, 0.3, 0.14), 0.8), "Stems")
	B.merged(prop, leaves_alive, B.plain(Color(0.2, 0.3, 0.13), 0.7), "Leaves")
	# Dead leaves, a couple fallen on the floor.
	leaves_dead.append([B.sphere(0.06, 8), B.xf(Vector3(0.24, 0.006, 0.1), Vector3(0, 0.7, 0), Vector3(1.0, 0.08, 0.5))])
	leaves_dead.append([B.sphere(0.06, 8), B.xf(Vector3(-0.15, 0.006, 0.26), Vector3(0, 2.1, 0), Vector3(1.0, 0.08, 0.5))])
	B.merged(prop, leaves_dead, B.plain(Color(0.38, 0.26, 0.12), 0.9), "DeadLeaves")
	P.prop_collision(prop, Vector3(0.36, 0.9, 0.36), Vector3(0, 0.45, 0))
	return prop


static func waste_bin(parent: Node, pos: Vector3) -> Node3D:
	var prop := P.prop_node(parent, "WasteBin", pos)
	var bin := B.cylinder(0.14, 0.11, 0.32, 16, false, true)
	B.merged(prop, [[bin, B.xf(Vector3(0, 0.16, 0))]], B.plain_two_sided(Color(0.12, 0.12, 0.11), 0.5, 0.6), "Bin")
	var balls := []
	var spots := [Vector3(0.03, 0.3, 0.02), Vector3(-0.05, 0.31, -0.03), Vector3(0.0, 0.36, -0.01),
		Vector3(0.25, 0.04, 0.12), Vector3(-0.2, 0.04, 0.22)]
	for at in spots:
		balls.append([B.sphere(0.045, 6), B.xf(at, Vector3(at.x * 9.0, at.z * 7.0, 0.4))])
	B.merged(prop, balls, _paper_white(), "PaperBalls")
	P.prop_collision(prop, Vector3(0.3, 0.32, 0.3), Vector3(0, 0.16, 0))
	return prop


# =======================================================================
# Coat rack with a trench coat and a fedora
# =======================================================================

static func coat_rack(parent: Node, pos: Vector3, rot_y := 0.0) -> Node3D:
	var prop := P.prop_node(parent, "CoatRack", pos, rot_y)
	var parts := [[B.cylinder(0.02, 0.025, 1.78, 8), B.xf(Vector3(0, 0.89, 0))],
		[B.sphere(0.035, 8), B.xf(Vector3(0, 1.8, 0))]]
	for k in 3:
		var a := k * TAU / 3.0
		parts.append(_segment(Vector3(0, 0.25, 0), Vector3(cos(a) * 0.28, 0.0, sin(a) * 0.28), 0.015, 6))
	for k in 4:
		var a := k * TAU / 4.0 + 0.4
		parts.append(_segment(Vector3(0, 1.62, 0), Vector3(cos(a) * 0.13, 1.72, sin(a) * 0.13), 0.01, 6))
	B.merged(prop, parts, _dark_wood(), "Stand")

	# Trench coat hanging off the +x hook.
	var coat := _fabric(Color(0.45, 0.38, 0.25))
	B.merged(prop, [
		[B.cylinder(0.11, 0.25, 1.05, 12), B.xf(Vector3(0.14, 1.12, 0.02), Vector3(0, 0, -0.05), Vector3(1, 1, 0.55))],
		[B.cylinder(0.1, 0.1, 0.12, 10), B.xf(Vector3(0.12, 1.66, 0.02), Vector3(0, 0, -0.05), Vector3(1, 1, 0.6))],  # collar
		[B.cylinder(0.04, 0.05, 0.6, 8), B.xf(Vector3(0.36, 1.25, 0.02), Vector3(0, 0, 0.2))],  # sleeve
	], coat, "Coat")
	# Fedora on the -x hook.
	B.merged(prop, [
		[B.cylinder(0.17, 0.17, 0.012, 16), B.xf(Vector3(-0.13, 1.74, 0.03), Vector3(0.2, 0, 0.35))],
		[B.cylinder(0.085, 0.1, 0.11, 14), B.xf(Vector3(-0.15, 1.8, 0.03), Vector3(0.2, 0, 0.35))],
	], B.plain(Color(0.12, 0.1, 0.09), 0.8), "Hat")
	P.prop_collision(prop, Vector3(0.5, 1.8, 0.5), Vector3(0.05, 0.9, 0))
	return prop


# =======================================================================
# Small round side table (things go on top: at y = height)
# =======================================================================

static func side_table(parent: Node, pos: Vector3, height := 0.55) -> Node3D:
	var prop := P.prop_node(parent, "SideTable", pos)
	var parts := [
		[B.cylinder(0.22, 0.22, 0.03, 18), B.xf(Vector3(0, height - 0.015, 0))],
		[B.cylinder(0.025, 0.03, height - 0.05, 8), B.xf(Vector3(0, (height - 0.05) / 2.0 + 0.02, 0))],
	]
	for k in 3:
		var a := k * TAU / 3.0
		parts.append(_segment(Vector3(0, 0.12, 0), Vector3(cos(a) * 0.18, 0.0, sin(a) * 0.18), 0.012, 6))
	B.merged(prop, parts, _dark_wood(), "Table")
	P.prop_collision(prop, Vector3(0.44, height, 0.44), Vector3(0, height / 2.0, 0))
	return prop


# =======================================================================
# Small table lamp (a real, dim, warm light)
# =======================================================================

static func table_lamp(parent: Node, pos: Vector3, energy := 0.5) -> Node3D:
	var prop := P.prop_node(parent, "TableLamp", pos)
	B.merged(prop, [
		[B.sphere(0.07, 12), B.xf(Vector3(0, 0.08, 0), Vector3.ZERO, Vector3(1, 1.1, 1))],
		[B.cylinder(0.008, 0.008, 0.16, 6), B.xf(Vector3(0, 0.22, 0))],
	], B.plain(Color(0.3, 0.38, 0.32), 0.3), "Base")
	B.merged(prop, [[B.cylinder(0.08, 0.13, 0.15, 16), B.xf(Vector3(0, 0.33, 0))]],
		B.emissive(Color(0.95, 0.7, 0.45), 0.9), "Shade")
	var light := OmniLight3D.new()
	light.name = "TableLampLight"
	light.position = Vector3(0, 0.3, 0)
	light.light_color = Color(1.0, 0.72, 0.45)
	light.light_energy = energy
	light.omni_range = 2.8
	light.omni_attenuation = 1.4
	prop.add_child(light)
	return prop


# =======================================================================
# Coffee table with leftovers (salon)
# =======================================================================

static func coffee_table(parent: Node, pos: Vector3, rot_y := 0.0) -> Node3D:
	var prop := P.prop_node(parent, "CoffeeTable", pos, rot_y)
	var w := 1.0
	var d := 0.5
	var h := 0.42
	var parts := [[B.box(Vector3(w, 0.035, d)), B.xf(Vector3(0, h - 0.0175, 0))],
		[B.box(Vector3(w - 0.1, 0.02, d - 0.1)), B.xf(Vector3(0, 0.12, 0))]]  # lower shelf
	for x in [-1, 1]:
		for z in [-1, 1]:
			parts.append([B.box(Vector3(0.04, h, 0.04)), B.xf(Vector3(x * (w / 2.0 - 0.04), h / 2.0, z * (d / 2.0 - 0.04)))])
	B.merged(prop, parts, _dark_wood(), "Table")

	# Pizza box (lid half open would be nice; closed and greasy will do).
	B.merged(prop, [[B.box(Vector3(0.34, 0.045, 0.34)), B.xf(Vector3(-0.22, h + 0.0225, 0.02), Vector3(0, 0.3, 0))]],
		_cardboard(), "PizzaBox")
	var pizza := P.print_label("PIZZA\nNAPOLI", 44, Color(0.6, 0.08, 0.06))
	pizza.position = Vector3(-0.22, h + 0.047, 0.02)
	pizza.rotation = Vector3(-PI / 2.0, 0.3, 0)
	prop.add_child(pizza)
	mug(prop, Vector3(0.2, h, 0.1))
	mug(prop, Vector3(0.36, h, -0.12))
	ashtray(prop, Vector3(0.08, h, -0.13))
	# TV remote.
	B.merged(prop, [[B.box(Vector3(0.05, 0.02, 0.17)), B.xf(Vector3(0.38, h + 0.01, 0.12), Vector3(0, -0.5, 0))]],
		B.plain(Color(0.08, 0.08, 0.08), 0.5), "Remote")
	loose_paper(prop, Vector3(0.05, h + 0.002, 0.16), Vector3(-PI / 2.0, -0.4, 0), Vector2(0.15, 0.2), 6.0,
		"Script appel :\n1. sois gentil\n2. urgence !\n3. code ?", 20)
	# Magazines on the lower shelf.
	B.merged(prop, [
		[B.box(Vector3(0.22, 0.012, 0.3)), B.xf(Vector3(-0.2, 0.136, 0), Vector3(0, 0.1, 0))],
		[B.box(Vector3(0.22, 0.012, 0.3)), B.xf(Vector3(-0.17, 0.148, 0.01), Vector3(0, -0.2, 0))],
	], B.plain(Color(0.45, 0.2, 0.18), 0.6), "Magazines")
	P.prop_collision(prop, Vector3(w, h, d), Vector3(0, h / 2.0, 0))
	return prop


# =======================================================================
# Answering machine with a blinking red light (salon)
# =======================================================================

static func answering_machine(parent: Node, pos: Vector3, rot_y := 0.0) -> Node3D:
	var prop := P.prop_node(parent, "AnsweringMachine", pos, rot_y)
	B.merged(prop, [
		[B.box(Vector3(0.24, 0.06, 0.17)), B.xf(Vector3(0, 0.03, 0))],
		[B.box(Vector3(0.24, 0.02, 0.06)), B.xf(Vector3(0, 0.07, -0.055))],
	], B.plain(Color(0.08, 0.08, 0.09), 0.4), "Body")
	var buttons := []
	for k in 4:
		buttons.append([B.box(Vector3(0.025, 0.01, 0.02)), B.xf(Vector3(-0.07 + k * 0.035, 0.064, 0.05))])
	B.merged(prop, buttons, B.plain(Color(0.55, 0.52, 0.48), 0.5), "Buttons")
	B.merged(prop, [[B.box(Vector3(0.09, 0.004, 0.05)), B.xf(Vector3(0.06, 0.061, -0.0))]],
		B.plain(Color(0.02, 0.02, 0.03), 0.1), "Cassette")
	# Own material: its glow is animated (new message waiting...).
	var led_mat := StandardMaterial3D.new()
	led_mat.albedo_color = Color(0.4, 0.0, 0.0)
	led_mat.emission_enabled = true
	led_mat.emission = Color(1.0, 0.05, 0.05)
	led_mat.emission_energy_multiplier = 4.0
	var led := B.merged(prop, [[B.sphere(0.008, 8), B.xf(Vector3(0.1, 0.064, 0.055))]], led_mat, "Led")
	if led.is_inside_tree():
		var tween := led.create_tween().set_loops()
		tween.tween_property(led_mat, "emission_energy_multiplier", 0.0, 0.05).set_delay(0.6)
		tween.tween_property(led_mat, "emission_energy_multiplier", 4.0, 0.05).set_delay(0.6)
	var counter := P.print_label("3", 30, Color(1.0, 0.2, 0.1))
	counter.position = Vector3(-0.08, 0.0805, -0.03)
	counter.rotation.x = -0.5
	counter.shaded = false
	prop.add_child(counter)
	return prop


# =======================================================================
# Ceiling: pipes, a lazy fan, a smoke detector, cobwebs
# =======================================================================

## Pipes running along the north and west walls just under the ceiling,
## going down the north-west corner.
static func ceiling_pipes(parent: Node) -> Node3D:
	var prop := P.prop_node(parent, "Pipes", Vector3.ZERO)
	var hw := B.ROOM_SIZE.x / 2.0
	var hd := B.ROOM_SIZE.z / 2.0
	var y := B.ROOM_SIZE.y - 0.12
	var parts := [
		_segment(Vector3(-hw, y, -hd + 0.07), Vector3(hw, y, -hd + 0.07), 0.035, 10),
		_segment(Vector3(-hw + 0.07, y - 0.09, -hd), Vector3(-hw + 0.07, y - 0.09, hd), 0.025, 10),
		_segment(Vector3(-hw + 0.07, 0.0, -hd + 0.07), Vector3(-hw + 0.07, y, -hd + 0.07), 0.035, 10),
	]
	var brackets := []
	for k in 7:
		var x := -hw + 0.5 + k * 0.85
		brackets.append([B.box(Vector3(0.03, 0.12, 0.1)), B.xf(Vector3(x, y + 0.05, -hd + 0.05))])
	for k in 5:
		var z := -hd + 0.6 + k * 0.95
		brackets.append([B.box(Vector3(0.1, 0.2, 0.03)), B.xf(Vector3(-hw + 0.05, y - 0.02, z))])
	parts.append_array(brackets)
	B.merged(prop, parts, B.plain(Color(0.3, 0.2, 0.15), 0.55, 0.7), "Pipes")
	return prop


static func ceiling_fan(parent: Node, pos: Vector3, seconds_per_turn := 3.5) -> Node3D:
	var prop := P.prop_node(parent, "CeilingFan", pos)
	B.merged(prop, [
		[B.cylinder(0.06, 0.06, 0.03, 12), B.xf(Vector3(0, -0.015, 0))],
		[B.cylinder(0.012, 0.012, 0.3, 6), B.xf(Vector3(0, -0.17, 0))],
		[B.cylinder(0.09, 0.1, 0.1, 16), B.xf(Vector3(0, -0.36, 0))],
	], B.plain(Color(0.62, 0.5, 0.32), 0.3, 0.9), "Motor")
	var rotor := Node3D.new()
	rotor.name = "Rotor"
	rotor.position = Vector3(0, -0.4, 0)
	prop.add_child(rotor)
	var blades := []
	for k in 4:
		var a := k * TAU / 4.0
		blades.append([B.box(Vector3(0.55, 0.012, 0.13)), B.xf(Vector3(cos(a) * 0.34, 0, sin(a) * 0.34), Vector3(0.12, -a, 0))])
	B.merged(rotor, blades, _wood(), "Blades")
	if rotor.is_inside_tree():
		var tween := rotor.create_tween().set_loops()
		tween.tween_property(rotor, "rotation:y", TAU, seconds_per_turn).from(0.0)
	# Dirty glass bowl under the motor, a weak bulb behind it (no real
	# light: it just makes the fan readable against the dark ceiling).
	B.merged(prop, [[B.sphere(0.07, 12), B.xf(Vector3(0, -0.46, 0), Vector3.ZERO, Vector3(1, 0.6, 1))]],
		B.emissive(Color(0.95, 0.75, 0.5), 1.2), "Bowl")
	AmbientPlayer.attach(prop, "amb_fan", Vector3(0, -0.4, 0), Vector2.ZERO, 1.0, 7.0)
	return prop


static func smoke_detector(parent: Node, pos: Vector3) -> Node3D:
	var prop := P.prop_node(parent, "SmokeDetector", pos)
	B.merged(prop, [[B.cylinder(0.065, 0.07, 0.035, 16), B.xf(Vector3(0, -0.0175, 0))]],
		B.plain(Color(0.7, 0.68, 0.62), 0.5), "Body")
	B.merged(prop, [[B.sphere(0.006, 6), B.xf(Vector3(0.03, -0.035, 0))]],
		B.emissive(Color(1.0, 0.1, 0.1), 3.0), "Led")
	return prop


## A cobweb across a ceiling corner. `corner` = where the two walls meet
## the ceiling; `toward_room` = (+-1, +-1) direction into the room.
static func cobweb(parent: Node, corner: Vector3, toward_room: Vector2, width := 0.7, seed := 0.0) -> void:
	var height := width * 0.5
	var mesh := MeshInstance3D.new()
	mesh.name = "Cobweb"
	var quad := QuadMesh.new()
	quad.size = Vector2(width, height)
	mesh.mesh = quad
	mesh.material_override = B.shader_material("res://assets/shaders/cobweb.gdshader",
		{"aspect": width / height, "seed": seed})
	# Diagonal across the corner, its two side edges touching the two walls.
	mesh.position = corner + Vector3(toward_room.x, 0, toward_room.y) * width * 0.354 \
		+ Vector3(0, -height / 2.0 - 0.005, 0)
	mesh.rotation.y = atan2(toward_room.x, toward_room.y)
	parent.add_child(mesh)


# =======================================================================
# Small wall bits: power outlet, light switch, calendar
# =======================================================================

static func wall_outlet(parent: Node, pos: Vector3, rot_y := 0.0) -> void:
	var prop := P.prop_node(parent, "Outlet", pos, rot_y)
	B.merged(prop, [[B.box(Vector3(0.08, 0.08, 0.012)), B.xf(Vector3(0, 0, 0.006))]],
		B.plain(Color(0.72, 0.68, 0.6), 0.5), "Plate")
	B.merged(prop, [
		[B.cylinder(0.004, 0.004, 0.004, 6), B.xf(Vector3(-0.012, 0, 0.013), Vector3(PI / 2.0, 0, 0))],
		[B.cylinder(0.004, 0.004, 0.004, 6), B.xf(Vector3(0.012, 0, 0.013), Vector3(PI / 2.0, 0, 0))],
	], B.plain(Color(0.05, 0.05, 0.05), 0.5), "Holes")


static func light_switch(parent: Node, pos: Vector3, rot_y := 0.0) -> void:
	var prop := P.prop_node(parent, "Switch", pos, rot_y)
	B.merged(prop, [
		[B.box(Vector3(0.08, 0.12, 0.012)), B.xf(Vector3(0, 0, 0.006))],
		[B.box(Vector3(0.022, 0.04, 0.015)), B.xf(Vector3(0, 0, 0.018), Vector3(0.25, 0, 0))],
	], B.plain(Color(0.72, 0.68, 0.6), 0.5), "Plate")


## October calendar, days crossed out in red up to the 12th, the 13th
## circled by hand.
static func calendar(parent: Node, pos: Vector3, rot_y := 0.0) -> Node3D:
	var prop := P.prop_node(parent, "Calendar", pos, rot_y)
	var size := Vector2(0.38, 0.52)
	P.pinned_paper(prop, Vector3.ZERO, Vector3.ZERO, size, "", 30, 13.0)
	var header := P.print_label("OCTOBRE", 70, Color(0.55, 0.08, 0.08))
	header.position = Vector3(0, 0.19, 0.003)
	prop.add_child(header)
	# VT323 is monospaced: the cross layer lines up with the day grid.
	var grid := "L  M  M  J  V  S  D \n"
	var crosses := "                    \n"
	var first_weekday := 3  # 1 Oct 1987 was a Thursday (0 = Monday)
	var cell := 0
	grid += "   ".repeat(first_weekday)
	crosses += "   ".repeat(first_weekday)
	cell = first_weekday
	for day in range(1, 32):
		grid += "%2d " % day
		crosses += (" X " if day <= 12 else "   ")
		cell += 1
		if cell % 7 == 0:
			grid += "\n"
			crosses += "\n"
	for layer in [[grid, Color(0.15, 0.12, 0.12)], [crosses, Color(0.8, 0.05, 0.05)]]:
		var label := P.print_label(layer[0], 34, layer[1])
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
		label.position = Vector3(-0.155, 0.13, 0.003 if layer[1].r < 0.5 else 0.004)
		prop.add_child(label)
	var note := _hand_label("13 : LE GROS COUP !", 30, Color(0.7, 0.05, 0.05))
	note.position = Vector3(-0.15, -0.17, 0.004)
	prop.add_child(note)
	return prop
