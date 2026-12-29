extends Node3D
## A real wall mirror ("Le clown": the only way to see your own costume).
## Facing +z (its local z = the wall's normal, into the room), centered on
## its node, `size` wide / high.
##
## How (Compatibility renderer, no reflection probes worth it): a
## SubViewport sharing the scene's World3D renders the room from the
## viewer's eye REFLECTED across the mirror plane, with an off-axis
## frustum whose near plane IS the mirror rectangle (Camera3D frustum
## projection: size = its height, offset = where the mirror is seen from
## the reflected eye). So everything behind the mirror (the wall, the next
## room) is clipped, and the image maps 1:1 onto the glass, flipped
## left-right. Recomputed every frame from `viewer` (the player's camera).
##
## Layers: the glass is on GLASS_LAYER (the main camera draws it, its own
## camera doesn't: no feedback); the mirror camera draws `cull_mask` (the
## room's layer + the local player's own rat, which the main camera
## doesn't draw — rat_avatar.gd mirror_layer).

const DecorKit := preload("res://scripts/decor/decor_kit.gd")
const B := DecorKit
const GLASS_LAYER := 1 << 18
const FRAME_DEPTH := 0.04

## Set before add_child().
var size := Vector2(0.9, 1.6)
var pixels_per_m := 420.0
var viewer: Camera3D
var cull_mask := 0xFFFFF
## A small lamp above the mirror (a real light: the face you look at is
## turned away from the room's lamp). Its cull mask is the scene's to set.
var with_lamp := true
var lamp: OmniLight3D
## Shown on the glass (tests): how many frames the mirror camera followed.
var updates := 0

var viewport: SubViewport
var camera: Camera3D
var glass: MeshInstance3D


func _ready() -> void:
	viewport = SubViewport.new()
	viewport.name = "MirrorView"
	viewport.size = Vector2i(roundi(size.x * pixels_per_m), roundi(size.y * pixels_per_m))
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.msaa_3d = Viewport.MSAA_DISABLED
	add_child(viewport)
	camera = Camera3D.new()
	camera.name = "MirrorCamera"
	camera.projection = Camera3D.PROJECTION_FRUSTUM
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	camera.cull_mask = cull_mask & ~GLASS_LAYER
	camera.far = 30.0
	camera.current = true
	viewport.add_child(camera)

	glass = MeshInstance3D.new()
	glass.name = "Glass"
	var quad := QuadMesh.new()
	quad.size = size
	glass.mesh = quad
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_texture = viewport.get_texture()
	mat.albedo_color = Color(0.86, 0.9, 0.92)  # a slightly grey, old glass
	mat.uv1_scale = Vector3(-1, 1, 1)  # a mirror: left and right swapped
	mat.uv1_offset = Vector3(1, 0, 0)
	glass.material_override = mat
	glass.layers = GLASS_LAYER
	add_child(glass)

	# The frame: dark wood, a bit proud of the glass.
	var w := 0.07
	var wood := B.textured("PaintedWood005", Color(0.42, 0.28, 0.2), 1.5)
	B.merged(self, [
		[B.box(Vector3(size.x + 2 * w, w, FRAME_DEPTH)), B.xf(Vector3(0, size.y / 2.0 + w / 2.0, -FRAME_DEPTH / 2.0 + 0.012))],
		[B.box(Vector3(size.x + 2 * w, w, FRAME_DEPTH)), B.xf(Vector3(0, -size.y / 2.0 - w / 2.0, -FRAME_DEPTH / 2.0 + 0.012))],
		[B.box(Vector3(w, size.y, FRAME_DEPTH)), B.xf(Vector3(size.x / 2.0 + w / 2.0, 0, -FRAME_DEPTH / 2.0 + 0.012))],
		[B.box(Vector3(w, size.y, FRAME_DEPTH)), B.xf(Vector3(-size.x / 2.0 - w / 2.0, 0, -FRAME_DEPTH / 2.0 + 0.012))],
	], wood, "Frame")
	if with_lamp:
		var fixture := Node3D.new()
		fixture.name = "LampFixture"
		add_child(fixture)
		var top := size.y / 2.0 + w + 0.05
		B.merged(fixture, [
			[B.box(Vector3(0.36, 0.035, 0.08)), B.xf(Vector3(0, top, 0.03))],
			[B.box(Vector3(0.04, 0.05, 0.03)), B.xf(Vector3(0, top - 0.03, -0.005))],
		], B.plain(Color(0.5, 0.4, 0.25), 0.3, 0.9), "LampBar")
		B.merged(fixture, [[B.box(Vector3(0.3, 0.02, 0.05)), B.xf(Vector3(0, top - 0.025, 0.035))]],
			B.emissive(Color(1.0, 0.85, 0.6), 2.5), "LampBulb")
		lamp = OmniLight3D.new()
		lamp.name = "MirrorLamp"
		lamp.position = Vector3(0, top - 0.1, 0.45)
		lamp.light_color = Color(1.0, 0.82, 0.62)
		lamp.light_energy = 0.9
		lamp.omni_range = 2.6
		lamp.omni_attenuation = 1.3
		fixture.add_child(lamp)


func _process(_delta: float) -> void:
	if viewer == null or not is_instance_valid(viewer):
		return
	var m := global_transform.origin
	var r := global_transform.basis.x.normalized()
	var u := global_transform.basis.y.normalized()
	var n := global_transform.basis.z.normalized()
	var eye := viewer.global_transform.origin
	var d := (eye - m).dot(n)
	# Behind the mirror (shouldn't happen: it's on a wall): nothing to show.
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if d > 0.05 else SubViewport.UPDATE_DISABLED
	if d <= 0.05:
		return
	var reflected := eye - 2.0 * d * n
	var x := u.cross(-n)
	camera.global_transform = Transform3D(Basis(x, u, -n), reflected)
	var to_m := m - reflected
	camera.set_frustum(size.y, Vector2(to_m.dot(x), to_m.dot(u)), d, 30.0)
	updates += 1
