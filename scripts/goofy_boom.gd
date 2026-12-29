extends Node3D
## KABOOOM: the trapped phone of "Sonnerie fantôme" (owner, 2026-12-29: "je
## veux que l'explosion soit ENORME et goofy"). A fireball fills the room, a
## chain of them bursts through the doorway and rolls down the whole hall both
## ways, a comic star says it, then a
## mushroom cloud with a stupid grin wobbles in the hall while springs,
## handsets and cheeses rain down.
##
## Everything is built once, hidden (_ready), and shown as a function of the
## time since fire(): nothing is loaded or compiled at the worst moment, and a
## screenshot can ask for any instant. Emissive / plain kit materials only:
## no new shader (shader_warmup.gd fills the mesh cache).

const DecorKit := preload("res://scripts/decor/decor_kit.gd")
const DecorProps := preload("res://scripts/decor/decor_props.gd")

const SECONDS := 6.0
const CLOUD_FROM := 0.8
const CLOUD_UNTIL := 4.4
const JET := 7
const WAVE := 7  # fireballs rolling down the hall, each way
const HALL_HALF := 9.6
const DEBRIS := 30
const FLASH_ENERGY := 16.0

## Set before add_child(): (node, zone) -> void, house.assign_zone.
var assign: Callable
var running := false
var fired := 0  # so far (tests)

var _t := 0.0
var _from := Vector3.ZERO
var _path: Array = []  # the phone, the doorway, the middle of the hall
var _core: Node3D
var _jet: Array = []
var _wave: Array = []
var _star: Node3D
var _cloud: Node3D
var _cap: Node3D
var _stem: Node3D
var _ring: Node3D
var _light: OmniLight3D
var _smoke: Array = []
var _debris: Array = []  # {"node", "v", "spin", "rest"}
var _rng := RandomNumberGenerator.new()

static var _star_meshes: Dictionary = {}


func _ready() -> void:
	name = "GoofyBoom"
	_core = _fireball("Core", 1.0)
	for i in JET:
		_jet.append(_fireball("Jet%d" % i, 0.55 + 0.07 * i))
	for i in WAVE * 2:
		_wave.append(_fireball("Wave%d" % i, 0.95))
	_build_star()
	_build_cloud()
	_ring = DecorKit.merged(self, [[DecorKit.torus(0.86, 1.0, 40, 8), DecorKit.xf(Vector3.ZERO, Vector3.ZERO, Vector3(1, 0.5, 1))]],
		DecorKit.emissive(Color(1.0, 0.75, 0.3), 5.0), "Ring")
	_light = OmniLight3D.new()
	_light.name = "BoomLight"
	_light.light_color = Color(1.0, 0.62, 0.28)
	_light.omni_range = 13.0
	_light.shadow_enabled = false
	add_child(_light)
	for i in 14:
		var shade := 0.2 + 0.07 * (i % 4)
		_smoke.append(DecorKit.merged(self, [
			[DecorKit.sphere(0.34, 14), DecorKit.xf(Vector3.ZERO)],
			[DecorKit.sphere(0.25, 14), DecorKit.xf(Vector3(0.24, 0.1, 0.05))],
			[DecorKit.sphere(0.22, 14), DecorKit.xf(Vector3(-0.2, 0.14, -0.08))],
		], DecorKit.plain(Color(shade, shade * 0.95, shade), 1.0), "Smoke%d" % i))
	for i in DEBRIS:
		var node := _debris_node(i)
		node.name = "Debris%d" % i
		_debris.append({"node": node, "v": Vector3.ZERO, "spin": Vector3.ZERO})
	_hide_all()


# =======================================================================
# Building
# =======================================================================

func _fireball(node_name: String, r: float) -> Node3D:
	var ball := Node3D.new()
	ball.name = node_name
	add_child(ball)
	# Lumps, not a perfect ball: a cartoon explosion.
	for k in 3:
		var parts: Array = [[DecorKit.sphere(r * (0.62 - 0.16 * k), 14), DecorKit.xf(Vector3(0, 0, 0))]]
		for i in 9:
			var a := TAU * i / 9.0 + k
			var up := 0.55 * sin(i * 2.3 + k)
			parts.append([DecorKit.sphere(r * (0.42 - 0.1 * k), 14), DecorKit.xf(Vector3(cos(a), up, sin(a)) * r * (0.6 - 0.06 * k))])
		var color: Color = [Color(1.0, 0.22, 0.04), Color(1.0, 0.55, 0.08), Color(1.0, 0.92, 0.55)][k]
		var layer := DecorKit.merged(ball, parts, DecorKit.emissive(color, 2.4 + 1.6 * k), "Layer%d" % k)
		layer.scale = Vector3.ONE * (1.0 + 0.09 * k)
	return ball


## A flat comic star facing +z.
static func star_mesh(points: int, r_out: float, r_in: float) -> Mesh:
	var key := "%d/%.2f/%.2f" % [points, r_out, r_in]
	if not _star_meshes.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.set_normal(Vector3(0, 0, 1))
		var ring: Array = []
		for i in points * 2:
			var a := PI * i / points
			var r := (r_out * (0.86 + 0.14 * sin(i * 5.1))) if i % 2 == 0 else r_in
			ring.append(Vector3(sin(a) * r * 1.45, cos(a) * r, 0))
		for i in ring.size():
			st.add_vertex(Vector3.ZERO)
			st.add_vertex(ring[i])
			st.add_vertex(ring[(i + 1) % ring.size()])
		_star_meshes[key] = st.commit()
	return _star_meshes[key]


func _build_star() -> void:
	_star = Node3D.new()
	_star.name = "Star"
	add_child(_star)
	var layers := [[1.5, 0.98, Color(0.85, 0.05, 0.05), 1.6], [1.3, 0.86, Color(1.0, 0.5, 0.05), 2.2], [1.12, 0.74, Color(1.0, 0.88, 0.25), 2.4]]
	for i in layers.size():
		var mi := MeshInstance3D.new()
		mi.mesh = star_mesh(13, layers[i][0], layers[i][1])
		mi.material_override = DecorKit.emissive(layers[i][2], layers[i][3])
		mi.position.z = 0.02 * i
		mi.rotation.z = 0.09 * i
		_star.add_child(mi)
	var label := Label3D.new()
	label.name = "Word"
	label.text = "KABOOOM !"
	label.font = DecorKit.font("ui")
	label.font_size = 190
	label.pixel_size = 0.0034
	label.modulate = Color(0.75, 0.02, 0.05)
	label.outline_modulate = Color(1, 1, 1)
	label.outline_size = 34
	label.position.z = 0.09
	label.rotation.z = 0.1
	_star.add_child(label)


## Stem, cap, and a face that's very pleased with itself.
func _build_cloud() -> void:
	_cloud = Node3D.new()
	_cloud.name = "Cloud"
	add_child(_cloud)
	_stem = Node3D.new()
	_cloud.add_child(_stem)
	var smoke := DecorKit.plain(Color(0.46, 0.38, 0.36), 1.0)
	var fire := DecorKit.emissive(Color(1.0, 0.4, 0.08), 2.2)
	var column: Array = []
	var glow: Array = []
	for i in 5:
		var y := 0.18 + 0.36 * i
		var r := 0.5 - 0.055 * i + (0.24 if i == 0 else 0.0)
		for k in 5:
			var a := TAU * k / 5.0 + i * 0.7
			column.append([DecorKit.sphere(r * 0.62, 14), DecorKit.xf(Vector3(cos(a) * r * 0.55, y, sin(a) * r * 0.55))])
		glow.append([DecorKit.torus(r * 0.75, r * 1.12, 18, 8), DecorKit.xf(Vector3(0, y + 0.16, 0))])
	DecorKit.merged(_stem, column, smoke, "Column")
	DecorKit.merged(_stem, glow, fire, "Glow")
	_cap = Node3D.new()
	_cap.position.y = 2.15
	_cloud.add_child(_cap)
	var cap: Array = [[DecorKit.sphere(0.78, 16), DecorKit.xf(Vector3(0, 0.12, 0), Vector3.ZERO, Vector3(1.35, 0.85, 1.1))]]
	for i in 11:
		var a := TAU * i / 11.0
		cap.append([DecorKit.sphere(0.4 + 0.08 * (i % 3), 14), DecorKit.xf(Vector3(cos(a) * 1.02, 0.02 + 0.08 * (i % 2), sin(a) * 0.78))])
	for i in 6:
		var a := TAU * i / 6.0 + 0.4
		cap.append([DecorKit.sphere(0.36, 14), DecorKit.xf(Vector3(cos(a) * 0.55, 0.52, sin(a) * 0.45))])
	DecorKit.merged(_cap, cap, DecorKit.plain(Color(0.6, 0.5, 0.46), 1.0), "Smoke")
	DecorKit.merged(_cap, [[DecorKit.torus(0.5, 1.12, 24, 10), DecorKit.xf(Vector3(0, -0.24, 0), Vector3.ZERO, Vector3(1, 0.6, 0.85))]], fire, "Under")
	var face := Node3D.new()
	face.name = "Face"
	face.position = Vector3(0, 0.12, 0.98)
	_cap.add_child(face)
	var white := DecorKit.emissive(Color(1.0, 0.98, 0.9), 0.9)
	var black := DecorKit.plain(Color(0.03, 0.02, 0.02), 0.5)
	DecorKit.merged(face, [
		[DecorKit.sphere(0.25, 16), DecorKit.xf(Vector3(-0.3, 0.2, 0.02), Vector3.ZERO, Vector3(0.85, 1.25, 0.6))],
		[DecorKit.sphere(0.25, 16), DecorKit.xf(Vector3(0.3, 0.2, 0.02), Vector3.ZERO, Vector3(1.0, 1.5, 0.6))],
	], white, "Eyes")
	DecorKit.merged(face, [
		[DecorKit.sphere(0.085, 14), DecorKit.xf(Vector3(-0.22, 0.14, 0.15))],
		[DecorKit.sphere(0.085, 14), DecorKit.xf(Vector3(0.22, 0.3, 0.15))],
	], black, "Pupils")
	# A grin: an arc of dark lumps with teeth in it.
	var mouth: Array = []
	var teeth: Array = []
	for i in 9:
		var u := i / 8.0 * 2.0 - 1.0
		var at := Vector3(u * 0.55, -0.3 + 0.2 * u * u, 0.12 - 0.12 * u * u)
		mouth.append([DecorKit.sphere(0.125, 14), DecorKit.xf(at)])
		if i > 0 and i < 8:
			teeth.append([DecorKit.box(Vector3(0.095, 0.12, 0.05)), DecorKit.xf(at + Vector3(0, 0.03, 0.11), Vector3(0, 0, u * 0.35))])
	DecorKit.merged(face, mouth, black, "Mouth")
	DecorKit.merged(face, teeth, white, "Teeth")


func _debris_node(i: int) -> Node3D:
	match i % 6:
		0:
			var handset := DecorProps.handset(self)
			handset.scale = Vector3.ONE * 1.6
			return handset
		1:
			return DecorProps.cheese_wedge(self, Vector3.ZERO, false)
		2, 4:
			var coils: Array = []
			for k in 6:
				coils.append([DecorKit.torus(0.07, 0.095, 14, 6), DecorKit.xf(Vector3(0, k * 0.05, 0), Vector3(0.18, 0, 0))])
			return DecorKit.merged(self, coils, DecorKit.plain(Color(0.75, 0.74, 0.72), 0.25, 0.9), "Spring")
		3:
			return DecorKit.merged(self, [[DecorKit.cylinder(0.1, 0.1, 0.03, 16), DecorKit.xf(Vector3.ZERO)],
				[DecorKit.cylinder(0.03, 0.03, 0.05, 12), DecorKit.xf(Vector3.ZERO)]], DecorKit.plain(Color(0.72, 0.03, 0.06), 0.28), "Wheel")
	return DecorKit.merged(self, [[DecorKit.cylinder(0.05, 0.05, 0.012, 14), DecorKit.xf(Vector3.ZERO)]], DecorKit.emissive(Color(1.0, 0.74, 0.22), 1.1), "Coin")


# =======================================================================
# Playing
# =======================================================================

## `path`: the phone, the doorway, where the cloud stands in the hall.
func fire(path: Array, rng_seed := 1) -> void:
	fired += 1
	_rng.seed = rng_seed
	_path = path
	_from = path[0]
	_t = 0.0
	running = true
	var to_hall: Vector3 = (path[2] - path[1]).normalized()
	for i in _debris.size():
		var d: Dictionary = _debris[i]
		var node: Node3D = d["node"]
		node.visible = true
		node.position = path[2] + Vector3(_rng.randf_range(-0.4, 0.4), _rng.randf_range(0.6, 1.6), _rng.randf_range(-0.4, 0.4))
		node.rotation = Vector3(_rng.randf() * TAU, _rng.randf() * TAU, 0)
		var along := _rng.randf_range(-5.5, 5.5)
		d["v"] = Vector3(to_hall.x * _rng.randf_range(-0.8, 1.6), _rng.randf_range(2.2, 5.6), along)
		d["spin"] = Vector3(_rng.randf_range(-14, 14), _rng.randf_range(-14, 14), _rng.randf_range(-9, 9))
		d["scale"] = node.scale
		_layer(node, 0)
	for node in [_cloud, _star, _ring]:
		_layer(node, 0)
	show_at(0.0, 0.0)


func _layer(node: Node, zone: int) -> void:
	if assign.is_valid():
		assign.call(node, zone)


func _process(delta: float) -> void:
	if not running:
		return
	_t += delta
	show_at(_t, delta)
	if _t >= SECONDS:
		running = false
		_hide_all()


func _hide_all() -> void:
	for node in [_core, _star, _cloud, _ring, _light] + _jet + _wave + _smoke:
		node.visible = false
	for d in _debris:
		d["node"].visible = false


## 0 -> overshoot -> 1, like rubber.
static func spring_in(u: float) -> float:
	if u <= 0.0:
		return 0.0
	if u >= 1.0:
		return 1.0
	return 1.0 + exp(-6.0 * u) * -cos(u * 15.0)


func show_at(t: float, delta: float) -> void:
	# The room's fireball.
	_core.visible = t < 0.95
	_core.position = _from
	_core.scale = Vector3.ONE * maxf(1.9 * spring_in(t / 0.4) * (1.0 - smoothstep(0.45, 0.95, t)), 0.01)
	_core.rotation = Vector3(t * 2.0, t * 5.0, 0)
	# The chain, through the doorway.
	for i in _jet.size():
		var u := i / float(_jet.size() - 1)
		var at: Vector3 = _path[0].lerp(_path[1], u * 2.0) if u < 0.5 else _path[1].lerp(_path[2], u * 2.0 - 1.0)
		var lt := t - 0.05 * i
		var ball: Node3D = _jet[i]
		ball.visible = lt > 0.0 and lt < 0.7
		ball.position = at + Vector3(0, 0.25 + 0.5 * lt, 0)
		ball.scale = Vector3.ONE * maxf(1.2 * spring_in(lt / 0.3) * (1.0 - smoothstep(0.3, 0.7, lt)), 0.01)
		ball.rotation.y = t * 6.0 + i
	# A wall of fire rolls away from the doorway, over everybody's head.
	for i in _wave.size():
		var n := i / 2 + 1
		var side := 1.0 if i % 2 else -1.0
		var lt := t - 0.12 - 0.085 * n
		var ball: Node3D = _wave[i]
		var z: float = _path[2].z + side * 1.35 * n
		ball.visible = lt > 0.0 and lt < 0.75 and absf(z) < HALL_HALF and _far_enough(Vector3(0, 1.6, z), 1.5)
		ball.position = Vector3(0.5 * sin(n * 2.4), 1.25 + 0.35 * sin(n * 1.7) + 0.5 * lt, z)
		ball.scale = Vector3.ONE * maxf(1.35 * spring_in(lt / 0.32) * (1.0 - smoothstep(0.32, 0.75, lt)), 0.01)
		ball.rotation = Vector3(side * t * 7.0, n, 0)
	_light.visible = t < 2.6
	_light.position = _path[2] + Vector3(0, 1.6, 0)
	_light.light_energy = FLASH_ENERGY * exp(-1.6 * t) * (0.75 + 0.25 * sin(t * 60.0))
	# The ring along the floor.
	_ring.visible = t > 0.1 and t < 0.75
	_ring.position = _path[2] + Vector3(0, 0.12, 0)
	_ring.scale = Vector3.ONE * lerpf(0.3, 9.0, smoothstep(0.1, 0.75, t))
	# The word.
	var pop := spring_in((t - 0.06) / 0.5)
	_star.visible = t > 0.06 and t < 1.75 and _far_enough(_star.global_position, 2.6)
	_star.position = _path[2] + Vector3(0, 1.75 + 0.1 * sin(t * 31.0), 0)
	_star.scale = Vector3.ONE * maxf(1.05 * pop * (1.0 - smoothstep(1.45, 1.75, t)), 0.01)
	_star.rotation = Vector3(0, _to_camera(_star.global_position), 0.12 * sin(t * 24.0) * exp(-1.6 * t))
	# The cloud: up like a jelly, wobbles, then deflates.
	var c := t - CLOUD_FROM
	_cloud.visible = c > 0.0 and t < CLOUD_UNTIL
	_cloud.position = _path[2] - Vector3(0, _path[2].y, 0)
	_cloud.rotation.y = _to_camera(_cloud.global_position)
	var up := spring_in(c / 1.1)
	var gone := 1.0 - smoothstep(CLOUD_UNTIL - 0.45, CLOUD_UNTIL, t)
	var wobble := 0.07 * sin(c * 9.0)
	_stem.scale = Vector3(1.0 - wobble, maxf(up, 0.02), 1.0 - wobble) * maxf(gone, 0.01)
	_cap.position.y = 2.15 * up * maxf(gone, 0.05) + 0.06 * sin(c * 9.0)
	_cap.scale = Vector3(1.0 + wobble, 1.0 - wobble, 1.0 + wobble) * maxf(minf(up, 1.12) * gone, 0.01)
	_cap.rotation.z = 0.1 * sin(c * 5.5)
	for i in _smoke.size():
		var lt := t - 0.35 - 0.06 * i
		var life := 3.4 + 0.12 * (i % 5)
		var puff: Node3D = _smoke[i]
		puff.visible = lt > 0.0 and lt < life
		var a := i * 2.4
		var base: Vector3 = _path[0] if i % 2 else _path[2]
		var spread := 0.5 + 1.0 * smoothstep(0.0, 1.0, lt)
		puff.position = base + Vector3(cos(a) * spread, 0.2 + minf(lt * 0.55, 1.6) + 0.1 * (i % 3), sin(a) * spread * 1.4)
		puff.scale = Vector3.ONE * maxf(1.35 * spring_in(lt / 0.6) * (1.0 - smoothstep(life - 1.4, life, lt)), 0.01)
	_rain(t, delta)


## It bounces off the hall's floor and walls.
func _rain(t: float, delta: float) -> void:
	for i in _debris.size():
		var d: Dictionary = _debris[i]
		var node: Node3D = d["node"]
		if delta > 0.0:
			var v: Vector3 = d["v"]
			v.y -= 9.8 * delta
			var p := node.position + v * delta
			if p.y < 0.06 and v.y < 0.0:
				p.y = 0.06
				v = Vector3(v.x * 0.7, -v.y * 0.52 if v.y < -1.0 else 0.0, v.z * 0.7)
				d["spin"] = Vector3(d["spin"]) * 0.6
			if absf(p.x) > 2.05:
				p.x = signf(p.x) * 2.05
				v.x *= -0.6
			node.position = p
			node.rotation += Vector3(d["spin"]) * delta
			d["v"] = v
		var left := 1.0 - smoothstep(4.6 + 0.04 * (i % 7), 5.4 + 0.08 * (i % 7), t)
		node.visible = left > 0.02
		node.scale = Vector3(d.get("scale", Vector3.ONE)) * maxf(left, 0.02)


## Not when it would only be a wall of color in front of my eyes.
func _far_enough(at: Vector3, meters: float) -> bool:
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	return camera == null or camera.global_position.distance_to(at) > meters


func _to_camera(at: Vector3) -> float:
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	if camera == null:
		return 0.0
	return atan2(camera.global_position.x - at.x, camera.global_position.z - at.z)
