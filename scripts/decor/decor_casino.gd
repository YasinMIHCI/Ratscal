extends RefCounted
## The SCAM CASINO, where the intro cinematic starts (intro_cinematic.gd): a
## small gaming room built in code like the rest of the decor (decor_kit.gd
## rules: primitives, one merged mesh per material, cached). Static only:
##     const DecorCasino := preload("res://scripts/decor/decor_casino.gd")
##
## Casino frame: floor center at the origin, the back wall north (-z), the
## camera side open-ish (south wall far behind). build() makes the shell and
## the furniture; the hero slot machine (slot_machine_view.gd, its own glow)
## is added by the cinematic at HERO_MACHINE.
##
## Lights (budget, CLAUDE.md §8): the hanging lamp over the hero machine
## (the ONE shadowed spot + its pink fill), the roulette table's lamp, a
## purple wash by the neon sign, + the hero machine's glow = 5. The other
## slot machines lose their glow light (emission only).

const DecorKit := preload("res://scripts/decor/decor_kit.gd")
const DecorProps := preload("res://scripts/decor/decor_props.gd")
const DecorFurniture := preload("res://scripts/decor/decor_furniture.gd")
const AmbientPlayer := preload("res://scripts/audio/ambient_player.gd")
const B := DecorKit
const P := DecorProps

const SIZE := Vector3(8.0, 3.3, 7.0)
const HERO_MACHINE := Vector3(0, 0, -2.6)
const ROULETTE := Vector3(-2.35, 0, -0.5)
const GRATE := Vector3(1.0, 0, -1.25)
const NEON_PINK := Color(1.0, 0.24, 0.5)
const NEON_PURPLE := Color(0.62, 0.3, 1.0)


## Builds the casino under `parent`. Returns {"wheel": the roulette's wheel
## (turned by the caller), "grate": the floor grate, "machines": the decor
## machines' handles (DecorProps.slot_machine), "sign": the big neon label}.
static func build(parent: Node3D) -> Dictionary:
	var w := SIZE.x
	var h := SIZE.y
	var d := SIZE.z
	var t := B.WALL_THICKNESS
	var shell := Node3D.new()
	shell.name = "CasinoShell"
	parent.add_child(shell)
	B.merged(shell, [[B.box(Vector3(w, 0.02, d)), B.xf(Vector3(0, -0.01, 0))]],
		B.textured("Carpet008", Color(0.5, 0.18, 0.42), 0.9, 1.6), "Carpet")
	B.merged(shell, [[B.box(Vector3(w, 0.02, d)), B.xf(Vector3(0, h + 0.01, 0))]],
		B.textured("Plaster007", Color(0.16, 0.1, 0.14), 0.5), "Ceiling")
	B.merged(shell, [
		[B.box(Vector3(w + t * 2.0, h, t)), B.xf(Vector3(0, h / 2.0, -d / 2.0 - t / 2.0))],
		[B.box(Vector3(w + t * 2.0, h, t)), B.xf(Vector3(0, h / 2.0, d / 2.0 + t / 2.0))],
		[B.box(Vector3(t, h, d)), B.xf(Vector3(-w / 2.0 - t / 2.0, h / 2.0, 0))],
		[B.box(Vector3(t, h, d)), B.xf(Vector3(w / 2.0 + t / 2.0, h / 2.0, 0))],
	], B.textured("Wallpaper002C", Color(0.42, 0.12, 0.16), 0.6, 1.4), "Walls")
	# Dark wood wainscot all around, a brass-ish rail on top of it.
	var wain := 1.0
	B.merged(shell, [
		[B.box(Vector3(w, wain, 0.03)), B.xf(Vector3(0, wain / 2.0, -d / 2.0 + 0.015))],
		[B.box(Vector3(w, wain, 0.03)), B.xf(Vector3(0, wain / 2.0, d / 2.0 - 0.015))],
		[B.box(Vector3(0.03, wain, d)), B.xf(Vector3(-w / 2.0 + 0.015, wain / 2.0, 0))],
		[B.box(Vector3(0.03, wain, d)), B.xf(Vector3(w / 2.0 - 0.015, wain / 2.0, 0))],
	], B.textured("PaintedWood008C", Color(0.45, 0.22, 0.16), 1.2), "Wainscot")
	B.merged(shell, [
		[B.box(Vector3(w, 0.03, 0.05)), B.xf(Vector3(0, wain, -d / 2.0 + 0.03))],
		[B.box(Vector3(0.05, 0.03, d)), B.xf(Vector3(-w / 2.0 + 0.03, wain, 0))],
		[B.box(Vector3(0.05, 0.03, d)), B.xf(Vector3(w / 2.0 - 0.03, wain, 0))],
	], B.plain(Color(0.55, 0.42, 0.22), 0.35, 0.5), "Rail")
	# Neon strips along the top of the walls: pink at the back, purple on
	# the sides.
	B.merged(shell, [[B.cylinder(0.014, 0.014, w - 0.2, 8), B.xf(Vector3(0, h - 0.18, -d / 2.0 + 0.04), Vector3(0, 0, PI / 2.0))]],
		B.emissive(NEON_PINK, 2.4), "NeonBack")
	B.merged(shell, [
		[B.cylinder(0.014, 0.014, d - 0.2, 8), B.xf(Vector3(-w / 2.0 + 0.04, h - 0.18, 0), Vector3(PI / 2.0, 0, 0))],
		[B.cylinder(0.014, 0.014, d - 0.2, 8), B.xf(Vector3(w / 2.0 - 0.04, h - 0.18, 0), Vector3(PI / 2.0, 0, 0))],
	], B.emissive(NEON_PURPLE, 2.2), "NeonSides")

	# The big sign over the machines, framed by a neon rectangle.
	var sign := P.print_label("SCAM CASINO", 260, NEON_PINK)
	sign.name = "CasinoSign"
	sign.shaded = false
	sign.outline_size = 0
	sign.pixel_size = 0.004
	sign.position = Vector3(0, 2.62, -d / 2.0 + 0.02)
	shell.add_child(sign)
	var star := P.print_label("* JACKPOT 67 * TOUS LES SOIRS *", 90, Color(1.0, 0.78, 0.4))
	star.shaded = false
	star.outline_size = 0
	star.pixel_size = 0.004
	star.position = Vector3(0, 2.2, -d / 2.0 + 0.02)
	shell.add_child(star)
	var fw := 4.2
	var fh := 1.0
	var fy := 2.48
	B.merged(shell, [
		[B.cylinder(0.012, 0.012, fw, 8), B.xf(Vector3(0, fy + fh / 2.0, -d / 2.0 + 0.03), Vector3(0, 0, PI / 2.0))],
		[B.cylinder(0.012, 0.012, fw, 8), B.xf(Vector3(0, fy - fh / 2.0, -d / 2.0 + 0.03), Vector3(0, 0, PI / 2.0))],
		[B.cylinder(0.012, 0.012, fh, 8), B.xf(Vector3(-fw / 2.0, fy, -d / 2.0 + 0.03))],
		[B.cylinder(0.012, 0.012, fh, 8), B.xf(Vector3(fw / 2.0, fy, -d / 2.0 + 0.03))],
	], B.emissive(Color(1.0, 0.78, 0.4), 2.0), "SignFrame")

	# Decor slot machines on both sides of the hero one (no glow light).
	var machines := []
	for x in [-2.2, -1.1, 1.1, 2.2]:
		var symbols := [["7", Color(0.68, 0.03, 0.08)], ["$", Color(0.04, 0.42, 0.16)], ["0", Color(0.12, 0.1, 0.18)]]
		var m: Dictionary = P.slot_machine(parent, Vector3(x, 0, HERO_MACHINE.z), 0.0, symbols)
		m["light"].free()
		m["screen"].text = ["BONNE CHANCE", "MISE MINI 100$", "GAGNEZ !", "ENCORE !"][machines.size()]
		m["reel"].rotation.x = machines.size() * 1.3
		m["paytable"].text = "7 7 7\n= JACKPOT"
		machines.append(m)
	for x in [-2.2, -1.1, 1.1, 2.2]:
		P.casino_stool(parent, Vector3(x, 0, HERO_MACHINE.z + 0.95))

	# The roulette table on the left, under its own lamp.
	var roulette: Dictionary = P.roulette_table(parent, ROULETTE, PI / 2.0)
	var shade_y := h - 0.75
	B.merged(parent, [
		[B.cylinder(0.006, 0.006, 0.75, 6), B.xf(ROULETTE + Vector3(0, h - 0.375, 0))],
		[B.cylinder(0.18, 0.5, 0.22, 20, false, true), B.xf(ROULETTE + Vector3(0, shade_y, 0))],
	], B.plain(Color(0.05, 0.2, 0.1), 0.5), "RouletteShade")
	B.merged(parent, [[B.sphere(0.07, 10), B.xf(ROULETTE + Vector3(0, shade_y - 0.08, 0))]],
		B.emissive(Color(1.0, 0.85, 0.6), 3.0), "RouletteBulb")
	var table_lamp := OmniLight3D.new()
	table_lamp.name = "RouletteLight"
	table_lamp.position = ROULETTE + Vector3(0, shade_y - 0.25, 0)
	table_lamp.light_color = Color(1.0, 0.82, 0.55)
	table_lamp.light_energy = 1.1
	table_lamp.omni_range = 2.6
	table_lamp.omni_attenuation = 1.4
	parent.add_child(table_lamp)

	# Right side: velvet ropes, a potted palm that's seen better days.
	var posts := [Vector3(2.6, 0, 0.2), Vector3(2.6, 0, 1.4), Vector3(2.6, 0, 2.6)]
	var chrome := []
	for at in posts:
		chrome.append([B.cylinder(0.025, 0.025, 0.9, 10), B.xf(at + Vector3(0, 0.45, 0))])
		chrome.append([B.cylinder(0.14, 0.16, 0.04, 16), B.xf(at + Vector3(0, 0.02, 0))])
		chrome.append([B.sphere(0.04, 10), B.xf(at + Vector3(0, 0.92, 0))])
	B.merged(parent, chrome, B.plain(Color(0.62, 0.5, 0.25), 0.3, 0.8), "RopePosts")
	var ropes := []
	for i in posts.size() - 1:
		var a: Vector3 = posts[i]
		var b: Vector3 = posts[i + 1]
		for k in 6:
			var s := (k + 0.5) / 6.0
			var sag := sin(s * PI) * 0.12
			ropes.append([B.cylinder(0.022, 0.022, a.distance_to(b) / 6.0 + 0.01, 8),
				B.xf(a.lerp(b, s) + Vector3(0, 0.82 - sag, 0), Vector3(PI / 2.0, 0, 0))])
	B.merged(parent, ropes, B.plain(Color(0.4, 0.02, 0.06), 0.8), "VelvetRopes")
	DecorFurniture.potted_plant(parent, Vector3(w / 2.0 - 0.4, 0, -d / 2.0 + 0.4))
	DecorFurniture.potted_plant(parent, Vector3(-w / 2.0 + 0.4, 0, -d / 2.0 + 0.4))
	var wash := OmniLight3D.new()
	wash.name = "NeonWash"
	wash.position = Vector3(0, h - 0.4, -d / 2.0 + 0.6)
	wash.light_color = NEON_PURPLE.lerp(NEON_PINK, 0.4)
	wash.light_energy = 0.9
	wash.omni_range = 5.5
	wash.omni_attenuation = 1.2
	parent.add_child(wash)

	# The floor drain right in front of the machines (the last coin's end).
	var grate := P.floor_grate(parent, GRATE)
	# Over the hero machine: the strong red-pink lamp (the room's shadows).
	P.hanging_lamp(parent, Vector3(HERO_MACHINE.x + 0.2, h, HERO_MACHINE.z + 0.9), 0.9)
	AmbientPlayer.attach(shell, "amb_neon", Vector3(0, h - 0.3, -d / 2.0 + 0.3))
	return {"wheel": roulette["wheel"], "grate": grate, "machines": machines, "sign": sign}
