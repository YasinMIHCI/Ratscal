extends RefCounted
## The shared hall of the house (scripts/house/house.gd): a seedy motel
## corridor between the two rows of rooms. Same rules as decor_props.gd:
## modeled in code from primitives, built in local space facing +z, one
## merged mesh per material, own collision when solid. Static functions only:
##     const DecorHall := preload("res://scripts/decor/decor_hall.gd")
##
## Hall frame: origin at the hall's floor center, x across (the room doors
## are in the long walls at x = -/+ size.x / 2), z along. furnish_hall()
## keeps the MIDDLE FREE (|x| < size.x / 2 - 0.6) for future mini-games:
## everything stands against a wall, in a corner or on the ceiling.
##
## Lights (budget, CLAUDE.md §8): the hall has 6, all unshadowed — the five
## ceiling neons (one flickers) and the green EXIT sign. The wall sconces
## only glow (emissive), they don't light anything.

const DecorKit := preload("res://scripts/decor/decor_kit.gd")
const DecorProps := preload("res://scripts/decor/decor_props.gd")
const DecorFurniture := preload("res://scripts/decor/decor_furniture.gd")
const B := DecorKit
const P := DecorProps
const F := DecorFurniture
const AmbientPlayer := preload("res://scripts/audio/ambient_player.gd")

const WAINSCOT_HEIGHT := 0.95
## The neons, all at once (2026-12-29: +35 %, players complained about games
## where they can't see each other).
const BRIGHTNESS := 1.35
const NEON_COLOR := Color(0.78, 0.95, 0.86)
const EXIT_GREEN := Color(0.25, 1.0, 0.45)


static func _wall_paper() -> Material:
	return B.textured("Wallpaper002C", Color(0.6, 0.48, 0.34), 0.55, 1.4)


static func _carpet() -> Material:
	return B.textured("Carpet008", Color(0.72, 0.28, 0.3), 0.8, 1.6)


static func _dark_wood() -> Material:
	return B.textured("PaintedWood008C", Color(1.0, 0.76, 0.62), 1.2)


# =======================================================================
# Shell: floor, ceiling, the two long walls' hall faces, the end walls
# =======================================================================

## `west_doors` / `east_doors`: the z of each doorway in the long walls
## (DecorKit.DOOR_SIZE). The long walls themselves (and their collision)
## are the rooms' east walls; the hall only adds its own wallpaper over
## them (DecorProps.HALL_SKIN thick, no collision) plus a dark wainscot.
## Returns the hall's StaticBody3D (floor, ceiling, end walls).
static func hall_shell(parent: Node3D, size: Vector3, west_doors: Array, east_doors: Array) -> StaticBody3D:
	var shell := Node3D.new()
	shell.name = "HallShell"
	parent.add_child(shell)
	var hw := size.x / 2.0
	var hl := size.z / 2.0
	var skin := P.HALL_SKIN
	var t := B.WALL_THICKNESS

	B.merged(shell, [[B.box(Vector3(size.x, 0.02, size.z)), B.xf(Vector3(0, -0.01, 0))]], _carpet(), "Carpet")
	B.merged(shell, [[B.box(Vector3(size.x, 0.02, size.z)), B.xf(Vector3(0, size.y + 0.01, 0))]],
		B.textured("Plaster007", Color(0.36, 0.34, 0.3), 0.5), "Ceiling")

	var walls := []
	for side in [-1.0, 1.0]:
		var doors: Array = west_doors if side < 0.0 else east_doors
		for seg in _segments_between(doors, hl, B.DOOR_SIZE.x / 2.0):
			walls.append(_z_box(side * (hw + skin / 2.0), skin, size.y, seg, 0.0))
	walls.append([B.box(Vector3(size.x + 2.0 * skin, size.y, t)), B.xf(Vector3(0, size.y / 2.0, -hl - t / 2.0))])
	walls.append([B.box(Vector3(size.x + 2.0 * skin, size.y, t)), B.xf(Vector3(0, size.y / 2.0, hl + t / 2.0))])
	# Above the doorways (between the door head and the ceiling).
	for side in [-1.0, 1.0]:
		var doors: Array = west_doors if side < 0.0 else east_doors
		for z in doors:
			walls.append([B.box(Vector3(skin, size.y - B.DOOR_SIZE.y, B.DOOR_SIZE.x)),
				B.xf(Vector3(side * (hw + skin / 2.0), (size.y + B.DOOR_SIZE.y) / 2.0, z))])
	B.merged(shell, walls, _wall_paper(), "Walls")

	# Dark wood wainscot + chair rail on the long walls (not across the
	# door casings), baseboard on the end walls.
	var wood := []
	for side in [-1.0, 1.0]:
		var doors: Array = west_doors if side < 0.0 else east_doors
		var x: float = side * (hw - 0.01)
		for seg in _segments_between(doors, hl, B.DOOR_SIZE.x / 2.0 + 0.08):
			wood.append(_z_box(x, 0.02, WAINSCOT_HEIGHT, seg, 0.0))
			wood.append(_z_box(side * (hw - 0.025), 0.03, 0.04, seg, WAINSCOT_HEIGHT))
	for end in [-1.0, 1.0]:
		wood.append([B.box(Vector3(size.x, 0.12, 0.025)), B.xf(Vector3(0, 0.06, end * (hl - 0.0125)))])
	B.merged(shell, wood, _dark_wood(), "Wainscot")

	var body := StaticBody3D.new()
	body.name = "HallCollision"
	parent.add_child(body)
	B.add_box_collision(body, Vector3(size.x, 0.1, size.z), Vector3(0, -0.05, 0))
	B.add_box_collision(body, Vector3(size.x, 0.1, size.z), Vector3(0, size.y + 0.05, 0))
	B.add_box_collision(body, Vector3(size.x, size.y, t), Vector3(0, size.y / 2.0, -hl - t / 2.0))
	B.add_box_collision(body, Vector3(size.x, size.y, t), Vector3(0, size.y / 2.0, hl + t / 2.0))
	return body


## The parts of [-half_length, half_length] not covered by the doorways
## (each `doors[i]` +- `half_gap`), as [from_z, to_z] pairs.
static func _segments_between(doors: Array, half_length: float, half_gap: float) -> Array:
	var sorted := doors.duplicate()
	sorted.sort()
	var segs := []
	var from := -half_length
	for z in sorted:
		if z - half_gap > from:
			segs.append([from, z - half_gap])
		from = z + half_gap
	if half_length > from:
		segs.append([from, half_length])
	return segs


## A box along z from seg[0] to seg[1], `thick` along x at `x`, from
## y = `bottom` up `height`.
static func _z_box(x: float, thick: float, height: float, seg: Array, bottom: float) -> Array:
	var length: float = seg[1] - seg[0]
	return [B.box(Vector3(thick, height, length)), B.xf(Vector3(x, bottom + height / 2.0, (seg[0] + seg[1]) / 2.0))]


# =======================================================================
# Ceiling neon fixture (cold, tired light; one of them flickers)
# =======================================================================

## Hangs from the ceiling at `pos` (ceiling height). Returns its
## OmniLight3D. `flicker`: the tube stutters every few seconds (own
## material + looping tween, needs the node in the tree to run).
static func neon_fixture(parent: Node, pos: Vector3, flicker := false, energy := 0.75) -> OmniLight3D:
	var prop := P.prop_node(parent, "Neon", pos, PI / 2.0)
	B.merged(prop, [
		[B.box(Vector3(1.25, 0.06, 0.2)), B.xf(Vector3(0, -0.05, 0))],
		[B.box(Vector3(0.02, 0.05, 0.2)), B.xf(Vector3(-0.62, -0.1, 0))],
		[B.box(Vector3(0.02, 0.05, 0.2)), B.xf(Vector3(0.62, -0.1, 0))],
	], B.plain(Color(0.22, 0.22, 0.2), 0.5, 0.6), "Housing")
	var tube_mat: Material = P._own_emissive(NEON_COLOR, 2.6) if flicker else B.emissive(NEON_COLOR, 2.6)
	var tubes := B.merged(prop, [
		[B.cylinder(0.016, 0.016, 1.18, 10), B.xf(Vector3(0, -0.1, -0.05), Vector3(0, 0, PI / 2.0))],
		[B.cylinder(0.016, 0.016, 1.18, 10), B.xf(Vector3(0, -0.1, 0.05), Vector3(0, 0, PI / 2.0))],
	], tube_mat, "Tubes")
	# A few dead flies in the diffuser lip.
	B.merged(prop, [
		[B.box(Vector3(0.012, 0.004, 0.008)), B.xf(Vector3(-0.3, -0.077, 0.08))],
		[B.box(Vector3(0.012, 0.004, 0.008)), B.xf(Vector3(0.41, -0.077, -0.07), Vector3(0, 0.8, 0))],
	], B.plain(Color(0.02, 0.02, 0.02), 1.0), "Flies")
	var light := OmniLight3D.new()
	light.name = "NeonLight"
	light.position = Vector3(0, -0.3, 0)
	light.light_color = NEON_COLOR
	light.light_energy = energy * BRIGHTNESS
	light.omni_range = 5.2
	light.omni_attenuation = 1.1
	prop.add_child(light)
	if flicker:
		_flicker(prop, light, tube_mat, energy, 2.6, 4.0)
	AmbientPlayer.attach(prop, "amb_neon", Vector3(0, -0.1, 0), Vector2.ZERO, 1.0, 7.0)
	return light


## Looping stutter: on, then a burst of dropouts, then on for a while.
## Needs `prop` inside the tree (like DecorFurniture's looping tweens).
static func _flicker(prop: Node3D, light: Light3D, mat: StandardMaterial3D, energy: float, glow: float, period: float) -> void:
	if not prop.is_inside_tree():
		return
	var tw := prop.create_tween().set_loops()
	var steps := [[0.06, 0.15], [0.05, 1.0], [0.12, 0.05], [0.04, 0.8], [0.25, 0.1], [period, 1.0]]
	for step in steps:
		tw.tween_callback(func():
			light.light_energy = energy * BRIGHTNESS * step[1]
			mat.emission_energy_multiplier = glow * maxf(step[1], 0.08))
		tw.tween_interval(step[0])


# =======================================================================
# Green "SORTIE" sign over the exit (buzzes)
# =======================================================================

static func exit_sign(parent: Node, pos: Vector3, rot_y := 0.0) -> OmniLight3D:
	var prop := P.prop_node(parent, "ExitSign", pos, rot_y)
	B.merged(prop, [[B.box(Vector3(0.52, 0.2, 0.06)), B.xf(Vector3(0, 0, 0.03))]],
		B.plain(Color(0.12, 0.12, 0.12), 0.5, 0.4), "Box")
	var face := P._own_emissive(EXIT_GREEN, 2.2)
	B.merged(prop, [[B.box(Vector3(0.46, 0.15, 0.005)), B.xf(Vector3(0, 0, 0.062))]], face, "Face")
	var label := P.print_label("SORTIE", 120, Color(0.02, 0.1, 0.04))
	label.shaded = false
	label.position = Vector3(0, -0.004, 0.066)
	prop.add_child(label)
	var light := OmniLight3D.new()
	light.name = "ExitLight"
	light.position = Vector3(0, -0.15, 0.35)
	light.light_color = EXIT_GREEN
	light.light_energy = 0.5
	light.omni_range = 2.6
	light.omni_attenuation = 1.5
	prop.add_child(light)
	_flicker(prop, light, face, 0.5, 2.2, 2.3)
	return light


# =======================================================================
# Small props
# =======================================================================

## Wall sconce, glow only (no light: the hall's budget is the neons).
static func sconce(parent: Node, pos: Vector3, rot_y: float) -> Node3D:
	var prop := P.prop_node(parent, "Sconce", pos, rot_y)
	B.merged(prop, [
		[B.box(Vector3(0.1, 0.16, 0.02)), B.xf(Vector3(0, 0, 0.01))],
		[B.cylinder(0.01, 0.01, 0.1, 6), B.xf(Vector3(0, -0.02, 0.06), Vector3(PI / 2.0, 0, 0))],
	], B.plain(Color(0.45, 0.36, 0.22), 0.35, 0.85), "Bracket")
	B.merged(prop, [[B.cylinder(0.05, 0.085, 0.13, 12, false, false), B.xf(Vector3(0, 0.04, 0.12))]],
		B.plain_two_sided(Color(0.55, 0.42, 0.3), 0.6), "Shade")
	B.merged(prop, [[B.sphere(0.032, 10), B.xf(Vector3(0, 0.01, 0.12))]],
		B.emissive(Color(1.0, 0.68, 0.42), 2.2), "Bulb")
	return prop


## A strip of wallpaper peeling off the wall at `pos` (on the wall's face,
## facing +z), the bare plaster showing behind it.
static func peeling_wallpaper(parent: Node, pos: Vector3, rot_y: float, height := 0.6, seed := 0.0) -> Node3D:
	var prop := P.prop_node(parent, "PeelingPaper", pos, rot_y)
	var w := 0.28 + fmod(seed * 0.37, 0.12)
	B.merged(prop, [[B.box(Vector3(w, height, 0.004)), B.xf(Vector3(0, 0, 0.002))]],
		B.textured("Plaster007", Color(0.78, 0.72, 0.6), 1.2), "Bare")
	# The strip hangs from its top edge and curls away from the wall.
	var parts := []
	var seg_h := height / 3.0
	var y := height / 2.0
	var z := 0.006
	var angle := 0.0
	for i in 3:
		angle += 0.1 + 0.16 * i
		var cy := y - cos(angle) * seg_h / 2.0
		var cz := z + sin(angle) * seg_h / 2.0
		parts.append([B.box(Vector3(w * (1.0 - 0.08 * i), seg_h, 0.003)), B.xf(Vector3(0.01 * i, cy, cz), Vector3(angle, 0, 0.03 * i))])
		y -= cos(angle) * seg_h
		z += sin(angle) * seg_h
	B.merged(prop, parts, B.plain_two_sided(Color(0.66, 0.6, 0.48), 0.95), "Strip")
	return prop


## Fire extinguisher on a wall bracket at `pos` (wall face).
static func fire_extinguisher(parent: Node, pos: Vector3, rot_y: float) -> Node3D:
	var prop := P.prop_node(parent, "Extinguisher", pos, rot_y)
	B.merged(prop, [
		[B.cylinder(0.075, 0.075, 0.5, 14), B.xf(Vector3(0, 0.25, 0.1))],
		[B.sphere(0.075, 12), B.xf(Vector3(0, 0.5, 0.1), Vector3.ZERO, Vector3(1, 0.5, 1))],
	], B.plain(Color(0.6, 0.06, 0.08), 0.35, 0.3), "Body")
	B.merged(prop, [
		[B.box(Vector3(0.05, 0.09, 0.05)), B.xf(Vector3(0, 0.58, 0.1))],
		[B.cylinder(0.012, 0.012, 0.42, 6), B.xf(Vector3(0.09, 0.4, 0.12), Vector3(0, 0, 0.12))],
		[B.box(Vector3(0.16, 0.03, 0.06)), B.xf(Vector3(0, 0.35, 0.03))],
	], B.plain(Color(0.06, 0.06, 0.06), 0.6, 0.2), "Hose")
	var tag := P.print_label("INCENDIE", 46, Color(0.9, 0.85, 0.75))
	tag.position = Vector3(0, 0.25, 0.177)
	prop.add_child(tag)
	return prop


## Office water cooler: cabinet, a big blue bottle upside down, cups.
static func water_cooler(parent: Node, pos: Vector3, rot_y: float) -> Node3D:
	var prop := P.prop_node(parent, "WaterCooler", pos, rot_y)
	B.merged(prop, [
		[B.box(Vector3(0.32, 0.95, 0.32)), B.xf(Vector3(0, 0.475, 0))],
		[B.box(Vector3(0.3, 0.04, 0.3)), B.xf(Vector3(0, 0.97, 0))],
	], B.plain(Color(0.62, 0.6, 0.55), 0.5, 0.1), "Cabinet")
	B.merged(prop, [
		[B.box(Vector3(0.16, 0.12, 0.02)), B.xf(Vector3(0, 0.72, 0.165))],  # tap recess
		[B.box(Vector3(0.26, 0.2, 0.005)), B.xf(Vector3(0, 0.3, 0.161))],  # stained vent
	], B.plain(Color(0.12, 0.11, 0.1), 0.8), "Recess")
	B.merged(prop, [
		[B.cylinder(0.14, 0.14, 0.34, 18), B.xf(Vector3(0, 1.17, 0))],
		[B.cylinder(0.05, 0.14, 0.07, 18), B.xf(Vector3(0, 1.0, 0))],
	], B.plain(Color(0.32, 0.5, 0.62), 0.08, 0.0), "Bottle")
	B.merged(prop, [
		[B.box(Vector3(0.03, 0.03, 0.04)), B.xf(Vector3(-0.04, 0.74, 0.18))],
		[B.box(Vector3(0.03, 0.03, 0.04)), B.xf(Vector3(0.04, 0.74, 0.18))],
	], B.plain(Color(0.65, 0.12, 0.12), 0.4), "Taps")
	# Paper cups: a stack in the holder on the side, two crushed on the floor.
	B.merged(prop, [
		[B.cylinder(0.035, 0.028, 0.22, 10, false, true), B.xf(Vector3(0.2, 0.7, 0))],
		[B.cylinder(0.033, 0.025, 0.07, 8), B.xf(Vector3(0.3, 0.02, 0.25), Vector3(PI / 2.0, 0.6, 0))],
		[B.cylinder(0.033, 0.025, 0.07, 8), B.xf(Vector3(-0.22, 0.02, 0.3), Vector3(PI / 2.0, 2.2, 0))],
	], B.plain_two_sided(Color(0.85, 0.83, 0.76), 0.9), "Cups")
	P.prop_collision(prop, Vector3(0.34, 1.35, 0.34), Vector3(0, 0.675, 0))
	return prop


## A plant that gave up long ago: brown stalks in a cracked pot.
static func dead_plant(parent: Node, pos: Vector3) -> Node3D:
	var prop := P.prop_node(parent, "DeadPlant", pos)
	B.merged(prop, [
		[B.cylinder(0.2, 0.15, 0.42, 14), B.xf(Vector3(0, 0.21, 0))],
		[B.cylinder(0.21, 0.21, 0.03, 14), B.xf(Vector3(0, 0.42, 0))],
	], B.plain(Color(0.3, 0.28, 0.25), 0.9), "Pot")
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var stalks := []
	var leaves := []
	for k in 6:
		var a := k * TAU / 6.0 + rng.randf_range(-0.3, 0.3)
		var length := rng.randf_range(0.5, 1.0)
		var tilt := rng.randf_range(0.1, 0.5)
		var base := Vector3(cos(a) * 0.05, 0.42, sin(a) * 0.05)
		var dir := Vector3(cos(a) * sin(tilt), cos(tilt), sin(a) * sin(tilt))
		var mid := base + dir * length
		stalks.append([B.cylinder(0.006, 0.01, length, 5), Transform3D(Basis(Quaternion(Vector3.UP, dir)), (base + mid) / 2.0)])
		# The top bends over and hangs.
		var hang := Vector3(cos(a) * 0.9, -0.45, sin(a) * 0.9).normalized()
		var tip := mid + hang * 0.22
		stalks.append([B.cylinder(0.004, 0.006, 0.22, 5), Transform3D(Basis(Quaternion(Vector3.UP, hang)), (mid + tip) / 2.0)])
		leaves.append([B.sphere(0.05, 8), B.xf(tip, Vector3(0.8, -a, 0.4), Vector3(1.0, 0.12, 0.45))])
	B.merged(prop, stalks, B.plain(Color(0.3, 0.22, 0.12), 0.9), "Stalks")
	for i in 4:
		var a := i * 1.7
		leaves.append([B.sphere(0.055, 8), B.xf(Vector3(cos(a) * 0.32, 0.006, sin(a) * 0.3), Vector3(0, a, 0), Vector3(1.0, 0.08, 0.5))])
	B.merged(prop, leaves, B.plain(Color(0.36, 0.25, 0.12), 0.95), "DeadLeaves")
	P.prop_collision(prop, Vector3(0.42, 1.0, 0.42), Vector3(0, 0.5, 0))
	return prop


## A boarded-up window on a wall (`pos` = center, on the wall face).
static func boarded_window(parent: Node, pos: Vector3, rot_y: float) -> Node3D:
	var prop := P.prop_node(parent, "BoardedWindow", pos, rot_y)
	B.merged(prop, [[B.box(Vector3(1.1, 0.9, 0.01)), B.xf(Vector3(0, 0, 0.005))]],
		B.plain(Color(0.02, 0.02, 0.03), 0.2, 0.0), "Glass")
	B.merged(prop, [
		[B.box(Vector3(1.22, 0.07, 0.06)), B.xf(Vector3(0, 0.485, 0.03))],
		[B.box(Vector3(1.22, 0.1, 0.1)), B.xf(Vector3(0, -0.5, 0.05))],
		[B.box(Vector3(0.07, 0.9, 0.06)), B.xf(Vector3(-0.585, 0, 0.03))],
		[B.box(Vector3(0.07, 0.9, 0.06)), B.xf(Vector3(0.585, 0, 0.03))],
	], _dark_wood(), "Frame")
	B.merged(prop, [
		[B.box(Vector3(1.35, 0.13, 0.025)), B.xf(Vector3(0, 0.22, 0.075), Vector3(0, 0, 0.08))],
		[B.box(Vector3(1.3, 0.12, 0.025)), B.xf(Vector3(0.02, -0.05, 0.075), Vector3(0, 0, -0.12))],
		[B.box(Vector3(1.32, 0.14, 0.025)), B.xf(Vector3(-0.03, -0.3, 0.075), Vector3(0, 0, 0.05))],
	], B.textured("PaintedWood008C", Color(0.45, 0.4, 0.33), 1.3), "Planks")
	return prop


## Flat dark stain on the carpet / the ceiling (`pos` on the surface).
static func stains(parent: Node, spots: Array, node_name: String) -> void:
	var parts := []
	for s in spots:  # [position, radius, stretch, yaw]
		parts.append([B.cylinder(1.0, 1.0, 0.002, 14), B.xf(s[0], Vector3(0, s[3], 0), Vector3(s[1] * s[2], 1.0, s[1]))])
	B.merged(parent, parts, B.plain(Color(0.22, 0.12, 0.08), 1.0), node_name)


# =======================================================================
# Where everything goes
# =======================================================================

## Everything along the walls, in the corners and on the ceiling; the
## middle stays free. 6 lights: the five neons and the exit sign.
static func furnish_hall(parent: Node3D, size: Vector3, west_doors: Array, east_doors: Array) -> void:
	var hw := size.x / 2.0
	var hl := size.z / 2.0
	var h := size.y

	# Ceiling neons down the middle, the fourth one flickers.
	for i in 5:
		neon_fixture(parent, Vector3(0, h, (i - 2) * size.z / 5.0), i == 3)
	F.smoke_detector(parent, Vector3(0.9, h, -6.0))
	F.smoke_detector(parent, Vector3(-0.9, h, 6.3))
	stains(parent, [
		[Vector3(1.2, h - 0.001, -2.1), 0.45, 1.4, 0.4],
		[Vector3(-1.4, h - 0.001, 5.0), 0.3, 1.0, 0.0],
		[Vector3(0.5, h - 0.001, 9.2), 0.55, 1.6, 1.1],
	], "CeilingStains")
	stains(parent, [
		[Vector3(-0.6, 0.002, -5.3), 0.35, 1.8, 0.7],
		[Vector3(0.9, 0.002, 2.4), 0.22, 1.2, 2.0],
		[Vector3(-1.1, 0.002, 7.6), 0.4, 1.3, 0.2],
		[Vector3(0.2, 0.002, -9.0), 0.28, 2.2, 1.4],
	], "CarpetStains")

	# North end: the exit (locked: a door without its own lamp) under the
	# buzzing SORTIE sign, a dead plant and an overflowing bin.
	var exit := P.door(parent, Vector3(0, 0, -hl + 0.06), 0.0)
	exit.name = "ExitDoor"
	exit.get_node("SconceLight").free()
	exit_sign(parent, Vector3(0, B.DOOR_SIZE.y + 0.32, -hl + 0.005))
	dead_plant(parent, Vector3(hw - 0.35, 0, -hl + 0.35))
	F.waste_bin(parent, Vector3(-hw + 0.3, 0, -hl + 0.3))
	P.pinned_paper(parent, Vector3(-1.25, 1.5, -hl + 0.006), Vector3(0, 0, -0.03), Vector2(0.42, 0.3),
		"PLAN D'ÉVACUATION\n(vous êtes ici)\n... bonne chance", 28, 61.0)

	# South end: the boarded window, the water cooler.
	boarded_window(parent, Vector3(0, 1.5, hl - 0.005), PI)
	water_cooler(parent, Vector3(-hw + 0.3, 0, hl - 0.3), PI)
	F.waste_bin(parent, Vector3(-hw + 0.75, 0, hl - 0.25))
	# The old building settles: a creak somewhere along the ceiling now and then.
	AmbientPlayer.attach(parent, "amb_creak", Vector3(0, size.y - 0.3, 0), Vector2(25.0, 60.0), 2.0, 14.0)
	P.pinned_paper(parent, Vector3(1.3, 1.45, hl - 0.006), Vector3(0, PI, 0.04), Vector2(0.36, 0.26),
		"FONTAINE\nHORS SERVICE\n(la direction)", 30, 62.0)

	# Long walls: sconces between the doors, peeling paper, the extinguisher,
	# a radiator, a "no smoking" sign.
	for z in [-4.2, 1.0, 6.2]:
		sconce(parent, Vector3(-hw, 2.05, z), PI / 2.0)
	for z in [-6.2, -1.0, 4.2]:
		sconce(parent, Vector3(hw, 2.05, z), -PI / 2.0)
	peeling_wallpaper(parent, Vector3(-hw + 0.001, 2.35, -9.1), PI / 2.0, 0.7, 1.0)
	peeling_wallpaper(parent, Vector3(-hw + 0.001, 2.6, 5.4), PI / 2.0, 0.5, 2.0)
	peeling_wallpaper(parent, Vector3(hw - 0.001, 2.45, -5.0), -PI / 2.0, 0.65, 3.0)
	peeling_wallpaper(parent, Vector3(hw - 0.001, 2.3, 9.0), -PI / 2.0, 0.8, 4.0)
	peeling_wallpaper(parent, Vector3(-hw + 0.001, 2.5, -0.4), PI / 2.0, 0.45, 5.0)
	fire_extinguisher(parent, Vector3(-hw + 0.02, 1.0, -8.3), PI / 2.0)
	F.radiator(parent, Vector3(hw - 0.06, 0, -2.0), -PI / 2.0, 1.2)
	P.pinned_paper(parent, Vector3(hw - 0.006, 1.55, 0.0), Vector3(0, -PI / 2.0, -0.02), Vector2(0.3, 0.2),
		"DÉFENSE\nDE FUMER", 34, 63.0)
	for z in [-9.4, 2.4]:
		F.wall_outlet(parent, Vector3(-hw + 0.001, 0.3, z), PI / 2.0)
	F.cobweb(parent, Vector3(-hw, h, -hl), Vector2(1, 1), 0.9, 7.0)
	F.cobweb(parent, Vector3(hw, h, hl), Vector2(-1, -1), 0.8, 8.0)
	F.cobweb(parent, Vector3(hw, h, -hl), Vector2(-1, 1), 0.6, 9.0)
