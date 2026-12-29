extends Node3D
## The rat's outfit and the pose tweaks on top of its animation (child of
## rat_avatar.gd's model). Built in code, measured on the model itself (its
## skinned vertices at rest, its texture), so it fits whatever humanoid
## model rat_avatar.gd loaded:
##   - a denim jacket PAINTED on the skinned mesh: a per-vertex mask from
##     the skin weights (torso, shoulders, arms; light collar at the neck,
##     rolled cuffs) read by assets/shaders/rat_denim.gdshader, so it bends
##     with the body (one copy of the mesh + material, shared by every rat);
##   - sunglasses on the head bone, over the eyes (found in the texture: the
##     darkest head vertices);
##   - head pitch (where the player looks, up/down), after the animation;
##   - while the player is on the phone (CALLING / IN_CALL): the red handset
##     at the ear and the right hand holding it (two-bone IK);
##   - the player's own color on the jacket (`jacket_color`,
##     player_colors.gd) and the hat they chose (`hat`, profile.gd HATS,
##     build_hat());
##   - a clown costume instead of the jacket's denim and the sunglasses
##     ("Le clown", apply_costume(): COSTUME's 6 parts, each from a few
##     options);
##   - `variant` "bouncer" (the intro's two casino bouncers,
##     intro_cinematic.gd): a white ribbed tank top painted the same way
##     instead of the jacket, a gold chain, and the upper body pumped up
##     (BOUNCER_BULK: torso, shoulders, arms and neck bones scaled after the
##     animation, the head a bit smaller — the legs stay as they are).
##
## Bone axes: the import's rest fixer (humanoid retargeting) normalizes
## every bone so +Y points to its child and +Z is the model's front.

const DecorKit := preload("res://scripts/decor/decor_kit.gd")
const DecorProps := preload("res://scripts/decor/decor_props.gd")
const B := DecorKit

const DENIM := Color(0.2, 0.3, 0.47)
const DENIM_LIGHT := Color(0.42, 0.52, 0.66)
const PHONE_BLEND_SECONDS := 0.35
## Where the eyes are in the head's mesh box: height (fraction from the
## bottom) and how far forward (fraction of its front). Tuned on the
## screenshots (rat_front / rat_profile).
const EYE_HEIGHT := 0.45
const EYE_DEPTH := 0.9
const HEIGHT_HINT := 0.6  # the model's height in skeleton units, roughly (only for a small margin)

## The bouncer's tank top (the denim shader in other colors).
const TANK := Color(0.78, 0.77, 0.73)
const TANK_LIGHT := Color(0.93, 0.92, 0.88)
const TANK_SEAM := Color(0.6, 0.6, 0.58)
const GOLD := Color(1.0, 0.74, 0.24)
## "bouncer": bone -> uniform scale, applied after the animation (PoseTweaks),
## parents before children; a child joint moves with its scaled parent, so
## the skin stays in one piece.
const BOUNCER_BULK := {
	"Hips": 1.0, "Spine": 1.15, "Chest": 1.3, "UpperChest": 1.36,
	"Neck": 1.25, "Head": 0.8,
	"LeftShoulder": 1.2, "LeftUpperArm": 1.65, "LeftLowerArm": 1.4, "LeftHand": 1.1,
	"RightShoulder": 1.2, "RightUpperArm": 1.65, "RightLowerArm": 1.4, "RightHand": 1.1,
}
const BULK_ORDER := ["Hips", "Spine", "Chest", "UpperChest", "Neck", "Head",
	"LeftShoulder", "LeftUpperArm", "LeftLowerArm", "LeftHand",
	"RightShoulder", "RightUpperArm", "RightLowerArm", "RightHand"]

## Set by rat_avatar.gd before add_child().
var skeleton: Skeleton3D
var peer_id := 0
## "" = the players' rat (denim jacket); "bouncer" (see the header).
var variant := ""
## The cloth's color (alpha 0 = the plain blue denim).
var jacket_color := Color(0, 0, 0, 0)
## A hat id of profile.gd ("" = none), see set_hat().
var hat := ""
## Bone -> scale (BOUNCER_BULK for a bouncer, {} otherwise); `flex` swells
## the torso and arms on top of it (a bodybuilder's pose: 0..1).
var bulk: Dictionary = {}
var flex := 0.0
## Radians, + = looking up (player_look.gd's head rotation.x).
var head_pitch := 0.0

var handset: Node3D
var costume := {}  # apply_costume()'s look, {} = the usual jacket + sunglasses
var _glasses: Array[Node3D] = []
var _costume_nodes: Array[Node3D] = []
var _jacket_mi: MeshInstance3D
var _jacket_material: Material
var phone_weight := 0.0  # 0 = arm animated, 1 = handset at the ear
var _modifier: PoseTweaks
var _unit := 0.1  # neck -> head length, in skeleton units
var _ear_sk := Vector3.ZERO  # skeleton space, at rest
var _hand_offset := Vector3.ZERO


func _ready() -> void:
	if skeleton == null:
		return
	_unit = maxf(_bone_length("Neck", "Head"), 0.01)
	_build_jacket()
	if jacket_color.a > 0.0 and variant == "" and _jacket_mi:
		_jacket_material = _suit_material(jacket_color)
		_jacket_mi.material_override = _jacket_material
	_build_glasses()
	_build_handset()
	if hat != "" and variant == "":
		set_hat(hat)
	if variant == "bouncer":
		bulk = BOUNCER_BULK
		_build_chain()
	_modifier = PoseTweaks.new()
	_modifier.name = "PoseTweaks"
	_modifier.outfit = self
	skeleton.add_child(_modifier)


func set_on_phone(on: bool, delta: float) -> void:
	phone_weight = move_toward(phone_weight, 1.0 if on else 0.0, delta / PHONE_BLEND_SECONDS)
	if handset:
		handset.visible = phone_weight > 0.5


# =======================================================================
# Building
# =======================================================================

func _bone(name: String) -> int:
	return skeleton.find_bone(name)


func _rest_pos(name: String) -> Vector3:
	var i := _bone(name)
	return skeleton.get_bone_global_rest(i).origin if i != -1 else Vector3.ZERO


func _bone_length(from: String, to: String) -> float:
	if _bone(from) == -1 or _bone(to) == -1:
		return 0.0
	return _rest_pos(from).distance_to(_rest_pos(to))


func _attach(bone_name: String) -> BoneAttachment3D:
	var att := BoneAttachment3D.new()
	att.name = "On" + bone_name
	att.bone_name = bone_name
	skeleton.add_child(att)
	return att


## The jacket: the rat's mesh, with a vertex-color mask, drawn by the
## denim shader (see the header).
func _build_jacket() -> void:
	var mi := skinned_mesh(skeleton)
	if mi == null:
		return
	var painted := painted_mesh(skeleton, mi, "tank" if variant == "bouncer" else "jacket")
	mi.mesh = painted["mesh"]
	mi.material_override = painted["material"]
	_jacket_mi = mi
	_jacket_material = painted["material"]


static var _painted_cache: Dictionary = {}

## {"mesh": ArrayMesh with the mask in COLOR, "material": ShaderMaterial},
## cached per source mesh and kind: "jacket" (the denim jacket) or "tank"
## (the bouncers' tank top: the torso only — bare shoulders and arms, no
## collar, no cuffs, a scooped neckline).
static func painted_mesh(sk: Skeleton3D, mi: MeshInstance3D, kind := "jacket") -> Dictionary:
	var key := "%d|%s" % [mi.mesh.get_instance_id(), kind]
	if _painted_cache.has(key):
		return _painted_cache[key]
	var tank := kind == "tank"
	var src: Mesh = mi.mesh
	var rest := rest_points(sk, mi)
	var points: PackedVector3Array = rest["points"]
	var hips_y := _bone_rest_y(sk, "Hips")
	var neck_y := _bone_rest_y(sk, "Neck")
	var head_y := _bone_rest_y(sk, "Head")
	var hem_y := hips_y - (neck_y - hips_y) * (0.35 if tank else 0.7)
	# The tank's neckline: nothing above this, and its armholes: nothing
	# further out than the shoulders' joints.
	var scoop_y := lerpf(hips_y, neck_y, 0.8)
	var hips_z := sk.get_bone_global_rest(sk.find_bone("Hips")).origin.z if sk.find_bone("Hips") != -1 else 0.0
	var arm_x := absf(sk.get_bone_global_rest(sk.find_bone("LeftUpperArm")).origin.x) * 0.92 if sk.find_bone("LeftUpperArm") != -1 else INF
	var jacket_bones := {}
	var names := ["Hips", "Spine", "Chest", "UpperChest"] if tank else ["Hips", "Spine", "Chest", "UpperChest",
		"LeftShoulder", "RightShoulder", "LeftUpperArm", "RightUpperArm", "LeftLowerArm", "RightLowerArm"]
	for name in names:
		var i := sk.find_bone(name)
		if i != -1:
			jacket_bones[i] = name
	var neck := sk.find_bone("Neck")
	var cuffs := {}  # forearm bone -> [elbow, wrist] (skeleton space)
	for side in ["Left", "Right"]:
		var fore := sk.find_bone(side + "LowerArm")
		var hand := sk.find_bone(side + "Hand")
		if fore != -1 and hand != -1:
			cuffs[fore] = [sk.get_bone_global_rest(fore).origin, sk.get_bone_global_rest(hand).origin]
	var bind_bone := PackedInt32Array()
	for b in mi.skin.get_bind_count():
		var bone := mi.skin.get_bind_bone(b)
		bind_bone.append(bone if bone != -1 else sk.find_bone(mi.skin.get_bind_name(b)))
	# The tail hangs lower than the feet: its height is squeezed to end at the
	# soles' level (it would go through the floor).
	var sole := sole_y(sk, mi)
	var lowest := INF
	for p in points:
		lowest = minf(lowest, p.y)
	var squeeze := (TAIL_TOP - sole) / maxf(TAIL_TOP - lowest, 0.001)

	var out := ArrayMesh.new()
	var v0 := 0
	for s in src.get_surface_count():
		var arrays: Array = src.surface_get_arrays(s)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var bones = arrays[Mesh.ARRAY_BONES]
		var weights = arrays[Mesh.ARRAY_WEIGHTS]
		var colors := PackedColorArray()
		colors.resize(verts.size())
		var per := int(bones.size() / maxi(verts.size(), 1)) if bones != null else 0
		for v in verts.size():
			var jacket := 0.0
			var collar := 0.0
			var cuff := 0.0
			var p: Vector3 = points[v0 + v]
			if p.z < TAIL_FROM_Z and p.y < TAIL_TOP and squeeze < 1.0:
				var lift := (TAIL_TOP - p.y) * (1.0 - squeeze) * smoothstep(TAIL_FROM_Z, TAIL_FROM_Z - 0.1, p.z)
				var m := Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO)
				for k in per:
					var w: float = weights[v * per + k]
					var b := int(bones[v * per + k])
					if w > 0.0 and bind_bone[b] != -1:
						var xf: Basis = (sk.get_bone_global_rest(bind_bone[b]) * mi.skin.get_bind_pose(b)).basis
						m = Basis(m.x + xf.x * w, m.y + xf.y * w, m.z + xf.z * w)
				if absf(m.determinant()) > 0.000001:
					verts[v] += m.inverse() * Vector3(0, lift, 0)
			for k in per:
				var w: float = weights[v * per + k]
				var bone: int = bind_bone[int(bones[v * per + k])]
				if jacket_bones.has(bone):
					jacket += w
					if cuffs.has(bone):
						var seg: Array = cuffs[bone]
						var axis: Vector3 = seg[1] - seg[0]
						var t: float = (p - seg[0]).dot(axis) / maxf(axis.length_squared(), 0.000001)
						if t > 0.72:
							cuff += w
				elif bone == neck and p.y < lerpf(neck_y, head_y, 0.6):
					collar += w
			if p.y < hem_y:
				jacket = 0.0
				cuff = 0.0
			if tank:
				collar = 0.0
				cuff = 0.0
				var front := p.z > hips_z
				if absf(p.x) > arm_x or (p.y > scoop_y and (front or p.y > lerpf(scoop_y, neck_y, 0.6))):
					jacket = 0.0
			colors[v] = Color(clampf(jacket, 0.0, 1.0), clampf(collar * 1.6, 0.0, 1.0), clampf(cuff * 1.4, 0.0, 1.0))
		v0 += verts.size()
		arrays[Mesh.ARRAY_COLOR] = colors
		arrays[Mesh.ARRAY_VERTEX] = verts
		var flags := Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS if per == 8 else 0
		out.add_surface_from_arrays(src.surface_get_primitive_type(s), arrays, [], {}, flags)
	var shader_mat := ShaderMaterial.new()
	shader_mat.shader = load("res://assets/shaders/rat_denim.gdshader")
	var base: Material = mi.get_active_material(0)
	if base is BaseMaterial3D:
		if base.albedo_texture:
			shader_mat.set_shader_parameter("fur_texture", base.albedo_texture)
		shader_mat.set_shader_parameter("fur_tint", base.albedo_color)
	shader_mat.set_shader_parameter("denim", TANK if tank else DENIM)
	shader_mat.set_shader_parameter("denim_light", TANK_LIGHT if tank else DENIM_LIGHT)
	if tank:
		shader_mat.set_shader_parameter("seam", TANK_SEAM)
	_painted_cache[key] = {"mesh": out, "material": shader_mat}
	return _painted_cache[key]


## The tail, in skeleton space at rest: behind this z, below this height.
const TAIL_FROM_Z := -0.06
const TAIL_TOP := 0.15


## The feet's lowest point at rest (skeleton space).
static func sole_y(sk: Skeleton3D, mi: MeshInstance3D) -> float:
	var rest := rest_points(sk, mi)
	var points: PackedVector3Array = rest["points"]
	var bones: PackedInt32Array = rest["bones"]
	var feet := [sk.find_bone("LeftFoot"), sk.find_bone("RightFoot"), sk.find_bone("LeftToes"), sk.find_bone("RightToes")]
	var low := INF
	for i in points.size():
		if bones[i] != -1 and bones[i] in feet:
			low = minf(low, points[i].y)
	if low == INF:  # no feet: the lowest point
		for p in points:
			low = minf(low, p.y)
	return low


static func _bone_rest_y(sk: Skeleton3D, name: String) -> float:
	var i := sk.find_bone(name)
	return sk.get_bone_global_rest(i).origin.y if i != -1 else 0.0


static var _fit_cache: Dictionary = {}
static var _rest_cache: Dictionary = {}


## The skeleton's biggest skinned mesh.
static func skinned_mesh(sk: Skeleton3D) -> MeshInstance3D:
	var mi: MeshInstance3D = null
	var best := 0
	for m in sk.find_children("*", "MeshInstance3D", true, false):
		if m.skin and m.mesh and m.mesh.get_surface_count() > 0:
			var n: int = m.mesh.surface_get_array_len(0)
			if n > best:
				best = n
				mi = m
	return mi


## Every vertex of the skinned mesh at the skeleton's REST pose, in
## skeleton space (sum of weight x bone global rest x bind pose x vertex:
## exactly what the GPU skinning draws at rest), with its dominant bone.
## {"points": PackedVector3Array, "bones": PackedInt32Array}. Cached per mesh.
static func rest_points(sk: Skeleton3D, mi: MeshInstance3D) -> Dictionary:
	var key := mi.mesh.get_instance_id()
	if _rest_cache.has(key):
		return _rest_cache[key]
	var bind_xf := []
	var bind_bone := PackedInt32Array()
	for b in mi.skin.get_bind_count():
		var bone := mi.skin.get_bind_bone(b)
		if bone == -1:
			bone = sk.find_bone(mi.skin.get_bind_name(b))
		bind_bone.append(bone)
		bind_xf.append(sk.get_bone_global_rest(bone) * mi.skin.get_bind_pose(b) if bone != -1 else Transform3D())
	var points := PackedVector3Array()
	var dominant := PackedInt32Array()
	for s in mi.mesh.get_surface_count():
		var arrays: Array = mi.mesh.surface_get_arrays(s)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var bones = arrays[Mesh.ARRAY_BONES]
		var weights = arrays[Mesh.ARRAY_WEIGHTS]
		if bones == null or weights == null:
			continue
		var per := int(bones.size() / maxi(verts.size(), 1))
		for v in verts.size():
			var p := Vector3.ZERO
			var top := 0
			var total := 0.0
			for k in per:
				var w: float = weights[v * per + k]
				if w <= 0.0:
					continue
				var b := int(bones[v * per + k])
				p += (bind_xf[b] * verts[v]) * w
				total += w
				if w > weights[v * per + top]:
					top = k
			points.append(p / maxf(total, 0.0001))
			dominant.append(bind_bone[int(bones[v * per + top])] if weights[v * per + top] >= 0.5 else -1)
	_rest_cache[key] = {"points": points, "bones": dominant}
	return _rest_cache[key]


## Per bone: the AABB, in that bone's own rest space, of the vertices it
## mostly drives (skin weights), trimmed of the extreme 5 % on each axis.
## Cached per mesh.
func fit() -> Dictionary:
	var mi := skinned_mesh(skeleton)
	if mi == null:
		return {}
	var key := mi.mesh.get_instance_id()
	if _fit_cache.has(key):
		return _fit_cache[key]
	var wanted := ["Hips", "Spine", "Chest", "UpperChest", "Neck", "Head",
		"LeftUpperArm", "LeftLowerArm", "RightUpperArm", "RightLowerArm"]
	var points := {}  # bone name -> PackedVector3Array (bone local)
	var inv := {}
	for name in wanted:
		var i := skeleton.find_bone(name)
		if i != -1:
			points[name] = PackedVector3Array()
			inv[i] = [name, skeleton.get_bone_global_rest(i).affine_inverse()]
	var rest := rest_points(skeleton, mi)
	var all: PackedVector3Array = rest["points"]
	var dom: PackedInt32Array = rest["bones"]
	for v in all.size():
		if inv.has(dom[v]):
			points[inv[dom[v]][0]].append(inv[dom[v]][1] * all[v])
	var result := {}
	for name in points:
		var pts: PackedVector3Array = points[name]
		if pts.size() < 8:
			continue
		var lo := Vector3.ZERO
		var hi := Vector3.ZERO
		for axis in 3:
			var vals := PackedFloat32Array()
			for p in pts:
				vals.append(p[axis])
			vals.sort()
			lo[axis] = vals[int(vals.size() * 0.05)]
			hi[axis] = vals[int(vals.size() * 0.95) - 1]
		result[name] = AABB(lo, hi - lo)
	_fit_cache[key] = result
	return result


## The head, measured in SKELETON space at rest (the model faces +z, +y
## up — true for the whole model, whatever the head bone's own axes): the
## vertices above the base of the head and near the body's axis (the arms
## are level with it in T-pose). Its box and its two eyes (the darkest few
## percent of those vertices in the texture, left / right). Cached per mesh.
static var _head_cache: Dictionary = {}

func head_info() -> Dictionary:
	var mi := skinned_mesh(skeleton)
	var head := _bone("Head")
	if mi == null or head == -1:
		return {}
	var key := mi.mesh.get_instance_id()
	if _head_cache.has(key):
		return _head_cache[key]
	var head_pos := skeleton.get_bone_global_rest(head).origin
	var reach := _rest_pos("LeftUpperArm").distance_to(_rest_pos("RightUpperArm")) * 0.45
	var rest := rest_points(skeleton, mi)
	var pts: PackedVector3Array = rest["points"]
	var img: Image = null
	var mat: Material = mi.get_active_material(0)
	var tex: Texture2D = null
	if mat is BaseMaterial3D:
		tex = mat.albedo_texture
	elif mat is ShaderMaterial:
		tex = mat.get_shader_parameter("fur_texture")
	if tex:
		img = tex.get_image()
		if img and img.is_compressed():
			img.decompress()
	var lo := Vector3.INF
	var hi := -Vector3.INF
	var cands := []  # [luminance, position]
	var v0 := 0
	for s in mi.mesh.get_surface_count():
		var arrays: Array = mi.mesh.surface_get_arrays(s)
		var uvs = arrays[Mesh.ARRAY_TEX_UV]
		var count: int = arrays[Mesh.ARRAY_VERTEX].size()
		for v in count:
			var p := pts[v0 + v]
			if p.y < head_pos.y - 0.01 * HEIGHT_HINT or absf(p.x - head_pos.x) > reach:
				continue
			lo = lo.min(p)
			hi = hi.max(p)
			if img and uvs != null:
				var uv: Vector2 = uvs[v]
				var x := clampi(int(fposmod(uv.x, 1.0) * img.get_width()), 0, img.get_width() - 1)
				var y := clampi(int(fposmod(uv.y, 1.0) * img.get_height()), 0, img.get_height() - 1)
				cands.append([img.get_pixel(x, y).get_luminance(), p])
		v0 += count
	if lo == Vector3.INF:
		return {}
	var box := AABB(lo, hi - lo)
	var eyes := []
	cands.sort_custom(func(a, b): return a[0] < b[0])
	# The darkest few percent, minus the nose (front of the snout): two
	# clusters, split at the widest gap across x.
	var dark := []
	for i in mini(maxi(int(cands.size() * 0.04), 6), cands.size()):
		var p: Vector3 = cands[i][1]
		if cands[i][0] < 0.15 and p.z < box.end.z - box.size.z * 0.3:
			dark.append(p)
	dark.sort_custom(func(a, b): return a.x < b.x)
	var cut := -1
	var widest := 0.0
	for i in range(1, dark.size()):
		var gap: float = dark[i].x - dark[i - 1].x
		if gap > widest:
			widest = gap
			cut = i
	if cut >= 2 and dark.size() - cut >= 2 and widest > box.size.x * 0.1:
		for part in [dark.slice(cut), dark.slice(0, cut)]:  # left (+x) first
			var sum := Vector3.ZERO
			for p in part:
				sum += p
			eyes.append(sum / part.size())
	else:
		var c := Vector3(box.get_center().x, box.position.y + box.size.y * EYE_HEIGHT, box.end.z * EYE_DEPTH)
		eyes = [c + Vector3(box.size.x * 0.2, 0, 0), c - Vector3(box.size.x * 0.2, 0, 0)]
	_head_cache[key] = {"box": box, "eyes": eyes}
	return _head_cache[key]


## Parts built in skeleton space, attached to the head bone.
func _to_head(xf: Transform3D) -> Transform3D:
	return skeleton.get_bone_global_rest(_bone("Head")).affine_inverse() * xf


func _build_glasses() -> void:
	var info := head_info()
	if info.is_empty():
		return
	var box: AABB = info["box"]
	var left: Vector3 = info["eyes"][0]
	var right: Vector3 = info["eyes"][1]
	var spacing := left.distance_to(right)
	var lens_r := clampf(spacing * 0.36, box.size.y * 0.07, box.size.y * 0.16)
	var black := B.plain(Color(0.02, 0.02, 0.025), 0.3, 0.4)
	# Dark glossy lenses with a faint pink sheen, so they read in the dark.
	var glass := B.emissive(Color(0.2, 0.06, 0.1), 0.55)
	var lenses := []
	var frame := []
	var center_x := (left.x + right.x) / 2.0
	for eye in [left, right]:
		var out := signf(eye.x - center_x)
		# In front of / outside the eye, turned toward the side like a rat's
		# eyes are.
		var at: Vector3 = eye + Vector3(out * lens_r * 0.3, lens_r * 0.05, lens_r * 0.4)
		var face := Basis(Vector3.UP, out * 0.5) * Basis(Vector3.RIGHT, PI / 2.0)
		lenses.append([B.cylinder(lens_r, lens_r, lens_r * 0.15, 14), _to_head(Transform3D(face, at))])
		frame.append([B.torus(lens_r * 0.92, lens_r * 1.12, 14, 6), _to_head(Transform3D(face, at))])
		var temple_len := maxf(eye.z - box.position.z, lens_r) * 0.8
		frame.append([B.box(Vector3(lens_r * 0.16, lens_r * 0.2, temple_len)),
			_to_head(B.xf(at + Vector3(out * lens_r * 1.05, lens_r * 0.15, -temple_len / 2.0)))])
	var mid := (left + right) / 2.0 + Vector3(0, lens_r * 0.45, lens_r * 0.5)
	frame.append([B.box(Vector3(spacing * 0.6, lens_r * 0.22, lens_r * 0.2)), _to_head(B.xf(mid))])
	var att := _attach("Head")
	_glasses.append(B.merged(att, lenses, glass, "Lenses"))
	_glasses.append(B.merged(att, frame, black, "SunglassesFrame"))


## Blown up ("Sonnerie fantôme"): black from head to tail, two big eyes.
## False = nothing to do (no model, or already).
var _sooty := false
var _soot_eyes: Node3D
func set_sooty(on: bool) -> bool:
	if on == _sooty or skeleton == null:
		return false
	_sooty = on
	var soot := B.plain(Color(0.025, 0.022, 0.022), 1.0) if on else null
	for mi: MeshInstance3D in skeleton.find_children("*", "MeshInstance3D", true, false):
		if not _glasses.has(mi) and (_soot_eyes == null or not _soot_eyes.is_ancestor_of(mi)):
			if on:
				mi.set_meta("clean", mi.material_override)
			mi.material_override = soot if on else mi.get_meta("clean", null)
	for part in _glasses:
		part.visible = not on
	var info := head_info()
	if on and _soot_eyes == null and not info.is_empty():
		_soot_eyes = _attach("Head")
		_soot_eyes.name = "SootEyes"
		var r: float = clampf(info["eyes"][0].distance_to(info["eyes"][1]) * 0.3, info["box"].size.y * 0.06, info["box"].size.y * 0.2)
		var whites := []
		var pupils := []
		for eye in info["eyes"]:
			whites.append([B.sphere(r, 14), _to_head(B.xf(eye + Vector3(0, r * 0.3, r * 0.3)))])
			pupils.append([B.sphere(r * 0.42, 14), _to_head(B.xf(eye + Vector3(0, r * 0.3, r * 1.0)))])
		B.merged(_soot_eyes, whites, B.emissive(Color(0.95, 0.95, 0.9), 0.7), "Whites")
		B.merged(_soot_eyes, pupils, B.plain(Color(0.01, 0.01, 0.01), 0.4), "Pupils")
	if _soot_eyes:
		_soot_eyes.visible = on
		for mi: MeshInstance3D in _soot_eyes.get_children():
			mi.layers = skinned_mesh(skeleton).layers
	return true


# =======================================================================
# Clown costume ("Le clown", minigame_clown.gd)
# =======================================================================

## The costume's parts and their options: part -> [[id, description,
## color], ...]. The description is what a player would say on the phone.
const COSTUME := {
	"mask": [["blanc", "masque blanc", Color(0.88, 0.86, 0.8)], ["jaune", "masque jaune", Color(0.9, 0.75, 0.15)],
		["vert", "masque vert", Color(0.3, 0.62, 0.3)]],
	"nose": [["rouge", "nez rouge", Color(0.85, 0.08, 0.08)], ["bleu", "nez bleu", Color(0.12, 0.3, 0.85)],
		["noir", "nez noir", Color(0.04, 0.04, 0.04)]],
	"hat": [["pointu_rouge", "chapeau pointu rouge", Color(0.8, 0.12, 0.15)], ["pointu_bleu", "chapeau pointu bleu", Color(0.15, 0.3, 0.8)],
		["melon", "chapeau melon noir", Color(0.05, 0.05, 0.06)]],
	"ruff": [["blanche", "collerette blanche", Color(0.9, 0.9, 0.86)], ["jaune", "collerette jaune", Color(0.92, 0.78, 0.2)],
		["noire", "collerette noire", Color(0.06, 0.06, 0.07)]],
	"bow": [["jaune", "nœud jaune", Color(0.95, 0.8, 0.1)], ["vert", "nœud vert", Color(0.2, 0.7, 0.3)],
		["aucun", "pas de nœud", Color(0, 0, 0)]],
	"suit": [["rouge", "combinaison rouge", Color(0.6, 0.08, 0.1)], ["violet", "combinaison violette", Color(0.4, 0.15, 0.55)],
		["vert", "combinaison verte", Color(0.12, 0.45, 0.2)]],
}
const COSTUME_PARTS := ["mask", "nose", "hat", "ruff", "bow", "suit"]

static var _suit_cache: Dictionary = {}  # color -> the jacket shader material in that color


## The option of `look[part]` (its [id, description, color]).
static func costume_option(part: String, id: String) -> Array:
	for option in COSTUME[part]:
		if option[0] == id:
			return option
	return COSTUME[part][0]


## Puts on `look` ({part: option id}); {} = back to the jacket and glasses.
func apply_costume(look: Dictionary) -> void:
	costume = look.duplicate()
	for n in _costume_nodes:
		n.queue_free()
	_costume_nodes.clear()
	for g in _glasses:
		g.visible = look.is_empty()
	if _hat_node:
		_hat_node.visible = look.is_empty()
	if _jacket_mi:
		_jacket_mi.material_override = _jacket_material if look.is_empty() else _suit_material(costume_option("suit", look.get("suit", ""))[2])
	if look.is_empty() or skeleton == null:
		return
	var info := head_info()
	if info.is_empty():
		return
	var box: AABB = info["box"]
	var left: Vector3 = info["eyes"][0]
	var right: Vector3 = info["eyes"][1]
	var spacing := maxf(left.distance_to(right), box.size.y * 0.25)
	var eye_y := (left.y + right.y) / 2.0
	var eye_z := (left.z + right.z) / 2.0
	var cx := (left.x + right.x) / 2.0
	var head := _attach("Head")
	head.name = "CostumeHead"
	_costume_nodes.append(head)

	# The mask: a band around the head at the eyes, two black eye holes.
	var mask_color: Color = costume_option("mask", look["mask"])[2]
	var band_r := spacing * 0.78
	var band_c := Vector3(cx, eye_y, eye_z - spacing * 0.35)
	B.merged(head, [[B.cylinder(band_r, band_r * 1.04, box.size.y * 0.13, 20), _to_head(B.xf(band_c))]], B.plain(mask_color, 0.5), "Mask")
	var holes := []
	for eye in [left, right]:
		var out: Vector3 = eye - band_c
		out.y = 0.0
		var at: Vector3 = band_c + out.normalized() * band_r * 1.03 + Vector3(0, eye.y - band_c.y, 0)
		holes.append([B.sphere(spacing * 0.14, 10), _to_head(B.xf(at, Vector3.ZERO, Vector3(1, 0.8, 0.5)))])
	B.merged(head, holes, B.plain(Color(0.02, 0.02, 0.02), 0.4), "MaskHoles")

	# The nose: a big ball on the snout's tip.
	var nose: Array = costume_option("nose", look["nose"])
	B.merged(head, [[B.sphere(spacing * 0.3, 14), _to_head(B.xf(Vector3(cx, eye_y - box.size.y * 0.12, box.end.z - spacing * 0.05)))]],
		B.plain(nose[2], 0.25), "Nose")

	# The hat.
	var hat: Array = costume_option("hat", look["hat"])
	var top := Vector3(cx, box.end.y - box.size.y * 0.06, eye_z - spacing * 0.45)
	if hat[0] == "melon":
		B.merged(head, [
			[B.sphere(spacing * 0.6, 14), _to_head(B.xf(top + Vector3(0, spacing * 0.12, 0), Vector3.ZERO, Vector3(1, 0.75, 1)))],
			[B.cylinder(spacing * 0.95, spacing * 0.95, spacing * 0.06, 20), _to_head(B.xf(top))],
		], B.plain(hat[2], 0.45), "Hat")
	else:
		var cone_h := spacing * 1.5
		B.merged(head, [[B.cylinder(0.001, spacing * 0.55, cone_h, 16), _to_head(B.xf(top + Vector3(0, cone_h / 2.0, 0), Vector3(-0.2, 0, 0)))]],
			B.plain(hat[2], 0.6), "Hat")
		B.merged(head, [[B.sphere(spacing * 0.2, 10), _to_head(B.xf(top + Vector3(0, cone_h * 0.98, -cone_h * 0.2)))]],
			B.plain(Color(0.92, 0.9, 0.85), 0.8), "HatPompom")

	# The ruff, around the neck, and the bow tie under it.
	var neck_i := _bone("Neck")
	if neck_i != -1:
		var neck := _attach("Neck")
		neck.name = "CostumeNeck"
		_costume_nodes.append(neck)
		var neck_rest := skeleton.get_bone_global_rest(neck_i)
		var at := neck_rest.origin + Vector3(0, spacing * 0.15, 0)
		var to_neck := neck_rest.affine_inverse()
		var ruff: Array = costume_option("ruff", look["ruff"])
		B.merged(neck, [[B.torus(spacing * 0.5, spacing * 1.15, 16, 8), to_neck * B.xf(at, Vector3.ZERO, Vector3(1, 0.55, 1))]],
			B.plain(ruff[2], 0.7), "Ruff")
		var bow: Array = costume_option("bow", look["bow"])
		if bow[0] != "aucun":
			var front := at + Vector3(0, -spacing * 0.35, spacing * 0.95)
			B.merged(neck, [
				[B.cylinder(0.001, spacing * 0.22, spacing * 0.4, 8), to_neck * B.xf(front + Vector3(spacing * 0.2, 0, 0), Vector3(0, 0, PI / 2.0))],
				[B.cylinder(0.001, spacing * 0.22, spacing * 0.4, 8), to_neck * B.xf(front - Vector3(spacing * 0.2, 0, 0), Vector3(0, 0, -PI / 2.0))],
				[B.sphere(spacing * 0.1, 8), to_neck * B.xf(front)],
			], B.plain(bow[2], 0.5), "Bow")


# =======================================================================
# Hats (profile.gd HATS): on the head bone, over the jacket + sunglasses
# =======================================================================

var _hat_node: Node3D


## Puts on hat `id` ("" = bare head).
func set_hat(id: String) -> void:
	hat = id
	if _hat_node:
		_hat_node.queue_free()
		_hat_node = null
	var info := head_info()
	if id == "" or skeleton == null or info.is_empty():
		return
	var box: AABB = info["box"]
	var left: Vector3 = info["eyes"][0]
	var right: Vector3 = info["eyes"][1]
	var unit := maxf(left.distance_to(right), box.size.y * 0.25)
	_hat_node = _attach("Head")
	_hat_node.name = "HatOnHead"
	# Where the skull's top is, between the ears, leaning a little back like
	# the head does.
	var top := Vector3((left.x + right.x) / 2.0, box.end.y - box.size.y * 0.06, (left.z + right.z) / 2.0 - unit * 0.45)
	build_hat(_hat_node, id, unit, _to_head(Transform3D(Basis.IDENTITY, top)))
	_hat_node.visible = costume.is_empty()


## The hat `id` under `parent`; `u` = the distance between the eyes, `at` =
## the skull's top (+y up, +z the face).
static func build_hat(parent: Node3D, id: String, u: float, at: Transform3D) -> void:
	var put := func(mesh: Mesh, pos: Vector3, euler := Vector3.ZERO, size := Vector3.ONE) -> Array:
		return [mesh, at * B.xf(pos * u, euler, size)]
	match id:
		"casquette":
			var red := B.plain(Color(0.62, 0.08, 0.12), 0.75)
			B.merged(parent, [
				put.call(B.sphere(u * 0.66, 14), Vector3(0, 0.05, 0), Vector3.ZERO, Vector3(1, 0.72, 1)),
				put.call(B.cylinder(u * 0.55, u * 0.6, u * 0.07, 16), Vector3(0, 0.02, 0.62), Vector3(0.16, 0, 0), Vector3(1, 1, 1.05)),
				put.call(B.sphere(u * 0.09, 8), Vector3(0, 0.53, 0)),
			], red, "Hat")
			B.merged(parent, [put.call(B.cylinder(u * 0.24, u * 0.24, u * 0.06, 14), Vector3(0, 0.24, 0.57), Vector3(PI / 2.0 - 0.5, 0, 0))],
				B.plain(Color(0.92, 0.88, 0.78), 0.6), "HatBadge")
		"melon":
			B.merged(parent, [
				put.call(B.sphere(u * 0.62, 14), Vector3(0, 0.12, 0), Vector3.ZERO, Vector3(1, 0.82, 1)),
				put.call(B.cylinder(u * 0.95, u * 0.95, u * 0.06, 20), Vector3.ZERO),
			], B.plain(Color(0.05, 0.05, 0.06), 0.45), "Hat")
			B.merged(parent, [put.call(B.cylinder(u * 0.635, u * 0.645, u * 0.14, 18), Vector3(0, 0.1, 0))],
				B.plain(Color(0.45, 0.08, 0.14), 0.6), "HatBand")
		"fete":
			B.merged(parent, [put.call(B.cylinder(0.001, u * 0.55, u * 1.5, 16), Vector3(0, 0.72, -0.08), Vector3(-0.12, 0, 0))],
				B.plain(Color(0.85, 0.2, 0.5), 0.6), "Hat")
			var dots := []
			for i in 9:
				var a := TAU * i / 4.5
				var h := 0.22 + i * 0.13
				var r := 0.53 * (1.0 - h / 1.5)
				dots.append(put.call(B.sphere(u * 0.07, 6), Vector3(cos(a) * r, h, sin(a) * r - 0.05 - h * 0.12)))
			dots.append(put.call(B.sphere(u * 0.19, 10), Vector3(0, 1.48, -0.17)))
			B.merged(parent, dots, B.plain(Color(0.98, 0.85, 0.25), 0.6), "HatDots")
		"cowboy":
			var hide := B.plain(Color(0.42, 0.25, 0.12), 0.85)
			B.merged(parent, [
				put.call(B.cylinder(u * 0.46, u * 0.6, u * 0.62, 16), Vector3(0, 0.33, 0)),
				put.call(B.sphere(u * 0.46, 12), Vector3(0, 0.62, 0), Vector3.ZERO, Vector3(1, 0.35, 1)),
				put.call(B.cylinder(u * 1.05, u * 1.05, u * 0.06, 22), Vector3(0, 0.02, 0), Vector3.ZERO, Vector3(1, 1, 1.12)),
				put.call(B.cylinder(u * 0.34, u * 0.34, u * 1.5, 10), Vector3(1.0, 0.12, 0), Vector3(PI / 2.0, 0, 0), Vector3(0.45, 1, 0.45)),
				put.call(B.cylinder(u * 0.34, u * 0.34, u * 1.5, 10), Vector3(-1.0, 0.12, 0), Vector3(PI / 2.0, 0, 0), Vector3(0.45, 1, 0.45)),
			], hide, "Hat")
			B.merged(parent, [put.call(B.cylinder(u * 0.6, u * 0.62, u * 0.11, 16), Vector3(0, 0.1, 0))],
				B.plain(Color(0.12, 0.07, 0.04), 0.7), "HatBand")
		"chef":
			var puffs := [put.call(B.cylinder(u * 0.6, u * 0.56, u * 0.7, 16), Vector3(0, 0.3, 0))]
			for i in 7:
				var a := TAU * i / 7.0
				puffs.append(put.call(B.sphere(u * 0.36, 10), Vector3(cos(a) * 0.4, 0.82, sin(a) * 0.4)))
			puffs.append(put.call(B.sphere(u * 0.5, 10), Vector3(0, 0.95, 0)))
			B.merged(parent, puffs, B.plain(Color(0.9, 0.89, 0.85), 0.9), "Hat")
		"cone":
			B.merged(parent, [
				put.call(B.cylinder(u * 0.1, u * 0.58, u * 1.55, 16), Vector3(0, 0.76, 0)),
				put.call(B.box(Vector3(u * 1.5, u * 0.08, u * 1.5)), Vector3.ZERO),
			], B.plain(Color(0.95, 0.33, 0.06), 0.55), "Hat")
			B.merged(parent, [
				put.call(B.cylinder(u * 0.33, u * 0.42, u * 0.26, 16), Vector3(0, 0.66, 0)),
				put.call(B.cylinder(u * 0.2, u * 0.27, u * 0.2, 16), Vector3(0, 1.1, 0)),
			], B.plain(Color(0.93, 0.92, 0.88), 0.5), "HatStripes")
		"fromage":
			var wedge := CylinderMesh.new()  # a slice: a cylinder with 3 sides
			wedge.top_radius = u * 0.95
			wedge.bottom_radius = u * 0.95
			wedge.height = u * 0.55
			wedge.radial_segments = 3
			wedge.rings = 0
			B.merged(parent, [put.call(wedge, Vector3(0, 0.26, -0.05), Vector3(0, PI, 0), Vector3(0.8, 1, 1.05))],
				B.plain(Color(0.96, 0.74, 0.18), 0.6), "Hat")
			B.merged(parent, [
				put.call(B.sphere(u * 0.15, 8), Vector3(0.2, 0.5, 0.1), Vector3.ZERO, Vector3(1, 0.4, 1)),
				put.call(B.sphere(u * 0.11, 8), Vector3(-0.22, 0.5, 0.3), Vector3.ZERO, Vector3(1, 0.4, 1)),
				put.call(B.sphere(u * 0.12, 8), Vector3(-0.05, 0.5, -0.25), Vector3.ZERO, Vector3(1, 0.4, 1)),
				put.call(B.sphere(u * 0.13, 8), Vector3(0.33, 0.25, 0.22), Vector3.ZERO, Vector3(0.5, 1, 1)),
				put.call(B.sphere(u * 0.13, 8), Vector3(-0.33, 0.22, 0.22), Vector3.ZERO, Vector3(0.5, 1, 1)),
			], B.plain(Color(0.72, 0.48, 0.07), 0.7), "HatHoles")
		"telephone":
			var red := B.plain(Color(0.78, 0.05, 0.09), 0.25)
			B.merged(parent, [
				put.call(B.box(Vector3(u * 0.95, u * 0.26, u * 0.85)), Vector3(0, 0.14, 0)),
				put.call(B.box(Vector3(u * 0.62, u * 0.26, u * 0.55)), Vector3(0, 0.36, -0.06)),
				put.call(B.cylinder(u * 0.13, u * 0.13, u * 1.05, 10), Vector3(0, 0.62, -0.06), Vector3(0, 0, PI / 2.0)),
				put.call(B.sphere(u * 0.21, 10), Vector3(0.56, 0.55, -0.06), Vector3.ZERO, Vector3(0.8, 1, 1)),
				put.call(B.sphere(u * 0.21, 10), Vector3(-0.56, 0.55, -0.06), Vector3.ZERO, Vector3(0.8, 1, 1)),
			], red, "Hat")
			B.merged(parent, [put.call(B.cylinder(u * 0.24, u * 0.24, u * 0.06, 16), Vector3(0, 0.3, 0.36), Vector3(0.75, 0, 0))],
				B.plain(Color(0.93, 0.9, 0.8), 0.4), "HatDial")
		"haut_forme":
			B.merged(parent, [
				put.call(B.cylinder(u * 0.62, u * 0.56, u * 1.15, 18), Vector3(0, 0.58, 0)),
				put.call(B.cylinder(u * 0.98, u * 0.98, u * 0.06, 22), Vector3.ZERO),
			], B.plain(Color(0.04, 0.04, 0.05), 0.35), "Hat")
			B.merged(parent, [put.call(B.cylinder(u * 0.585, u * 0.575, u * 0.2, 18), Vector3(0, 0.14, 0))],
				B.plain(Color(0.7, 0.08, 0.16), 0.5), "HatBand")
		"aureole":
			B.merged(parent, [put.call(B.torus(u * 0.55, u * 0.7, 26, 8), Vector3(0, 0.62, 0), Vector3(0.18, 0, 0))],
				B.emissive(Color(1.0, 0.86, 0.45), 1.6), "Hat")
		"couronne":
			var gold := B.emissive(GOLD, 0.45)
			var spikes := [put.call(B.cylinder(u * 0.62, u * 0.58, u * 0.34, 18), Vector3(0, 0.15, 0))]
			var gems := []
			for i in 7:
				var a := TAU * i / 7.0 + PI / 2.0
				var out := Vector3(cos(a), 0, sin(a))
				spikes.append(put.call(B.cylinder(0.001, u * 0.17, u * 0.42, 6), out * 0.55 + Vector3(0, 0.5, 0)))
				spikes.append(put.call(B.sphere(u * 0.075, 6), out * 0.55 + Vector3(0, 0.72, 0)))
				gems.append(put.call(B.sphere(u * 0.085, 6), out * 0.61 + Vector3(0, 0.15, 0)))
			B.merged(parent, spikes, gold, "Hat")
			B.merged(parent, gems, B.emissive(Color(0.95, 0.1, 0.2), 0.6), "HatGems")


## The bouncer's gold chain: a thin ring around the base of the neck, tipped
## forward onto the chest, and a big "$" medallion hanging in front. On the
## upper chest (pumped up with it).
func _build_chain() -> void:
	var info := head_info()
	var neck_i := _bone("Neck")
	var chest_i := _bone("UpperChest")
	if chest_i == -1:
		chest_i = _bone("Chest")
	if info.is_empty() or neck_i == -1 or chest_i == -1:
		return
	var eyes: Array = info["eyes"]
	var spacing := maxf(eyes[0].distance_to(eyes[1]), info["box"].size.y * 0.25)
	var neck := skeleton.get_bone_global_rest(neck_i).origin
	var chest_rest := skeleton.get_bone_global_rest(chest_i)
	var to_chest := chest_rest.affine_inverse()
	var att := _attach(skeleton.get_bone_name(chest_i))
	att.name = "ChainOnChest"
	var gold := B.emissive(GOLD, 0.5)
	# Centered on the body (the rest pose leans the neck to one side).
	var mid_x := neck.x
	if _bone("LeftUpperArm") != -1 and _bone("RightUpperArm") != -1:
		mid_x = (_rest_pos("LeftUpperArm").x + _rest_pos("RightUpperArm").x) / 2.0
	var ring_c := Vector3(mid_x, neck.y - spacing * 0.45, neck.z + spacing * 0.45)
	var r := spacing * 1.25
	var front := ring_c + Basis(Vector3.RIGHT, 0.5) * Vector3(0, 0, r * 1.02)
	B.merged(att, [
		[B.torus(r * 0.93, r, 24, 5), to_chest * B.xf(ring_c, Vector3(0.5, 0, 0))],
		[B.cylinder(spacing * 0.2, spacing * 0.2, spacing * 0.05, 16), to_chest * B.xf(front + Vector3(0, -spacing * 0.22, spacing * 0.04), Vector3(PI / 2.0 + 0.2, 0, 0))],
	], gold, "GoldChain")
	var dollar := DecorProps.print_label("$", 64, Color(0.35, 0.22, 0.05))
	dollar.pixel_size = spacing * 0.006
	dollar.shaded = false
	dollar.outline_size = 0
	dollar.transform = to_chest * Transform3D(Basis(Vector3.RIGHT, -0.2), front + Vector3(0, -spacing * 0.22, spacing * 0.075))
	att.add_child(dollar)


## The jacket shader in the suit's color (light / dark shades of it).
func _suit_material(color: Color) -> Material:
	var key := color.to_html()
	if not _suit_cache.has(key) and _jacket_material is ShaderMaterial:
		var m: ShaderMaterial = _jacket_material.duplicate()
		m.set_shader_parameter("denim", Vector3(color.r, color.g, color.b))
		var light := color.lightened(0.35)
		m.set_shader_parameter("denim_light", Vector3(light.r, light.g, light.b))
		_suit_cache[key] = m
	return _suit_cache.get(key, _jacket_material)


## The red handset (same prop as the first-person one), at the right ear
## (the model faces +z: its right is -x).
func _build_handset() -> void:
	var info := head_info()
	if info.is_empty():
		return
	var box: AABB = info["box"]
	var eyes: Array = info["eyes"]
	var eye_y: float = (eyes[0].y + eyes[1].y) / 2.0
	var eye_z: float = (eyes[0].z + eyes[1].z) / 2.0
	_ear_sk = Vector3(box.position.x - box.size.x * 0.05, eye_y - box.size.y * 0.1, lerpf(box.position.z, eye_z, 0.35))
	var att := _attach("Head")
	handset = DecorProps.handset(att)
	var s := box.size.y / 0.22  # modeled for a ~0.22 m human head
	var xf := Transform3D(Basis.from_euler(Vector3(0.25, 0.0, 0.3)).scaled(Vector3.ONE * s), _ear_sk)
	handset.transform = _to_head(xf)
	handset.visible = false
	_hand_offset = Vector3(-0.02, -0.06, 0.03) * s


## Skeleton-space point the right hand reaches for (the handset's grip),
## following the head as animated.
func phone_target() -> Vector3:
	var head := _bone("Head")
	var rest := skeleton.get_bone_global_rest(head)
	var pose := skeleton.get_bone_global_pose(head)
	return pose * (rest.affine_inverse() * (_ear_sk + _hand_offset))


# =======================================================================
# Pose tweaks after the animation: head pitch, phone arm
# =======================================================================

class PoseTweaks extends SkeletonModifier3D:
	var outfit: Node3D

	func _process_modification_with_delta(_delta: float) -> void:
		var sk := get_skeleton()
		if sk == null or outfit == null:
			return
		if not outfit.bulk.is_empty():
			_pump(sk, outfit.bulk, outfit.flex)
		_pitch_head(sk)
		if outfit.phone_weight > 0.001:
			_phone_arm(sk, outfit.phone_weight)

	## The bouncer's muscles: each bone of `bulk` scaled (uniformly, so no
	## skew reaches the children), parents first; a joint keeps its place on
	## its parent's scaled bone (offset x the parent's scale). `flex` swells
	## the chest and arms a bit more (the bodybuilder's pose).
	func _pump(sk: Skeleton3D, bulk: Dictionary, flex: float) -> void:
		var old := {}
		var pumped := {}
		var scales := {}
		for name in BULK_ORDER:
			var i := sk.find_bone(name)
			if i != -1:
				old[i] = sk.get_bone_global_pose(i)
		for name in BULK_ORDER:
			var i := sk.find_bone(name)
			if i == -1:
				continue
			var s: float = bulk.get(name, 1.0)
			if flex > 0.0 and (name.ends_with("Chest") or name.ends_with("UpperArm") or name.ends_with("Shoulder")):
				s *= 1.0 + 0.1 * flex
			var g: Transform3D = old[i]
			var origin := g.origin
			var p := sk.get_bone_parent(i)
			if pumped.has(p):
				origin = pumped[p].origin + (g.origin - old[p].origin) * scales[p]
			var n := Transform3D(Basis(g.basis.get_rotation_quaternion()).scaled(Vector3.ONE * s), origin)
			pumped[i] = n
			scales[i] = s
			sk.set_bone_global_pose(i, n)

	## Looking up/down: split between the neck and the head, around the
	## model's own left-right axis (it faces +z: + pitch = up = -x turn).
	func _pitch_head(sk: Skeleton3D) -> void:
		var pitch := clampf(outfit.head_pitch, -1.1, 1.1)
		for part in [["Neck", 0.4], ["Head", 0.6]]:
			var i := sk.find_bone(part[0])
			if i == -1:
				continue
			var g := sk.get_bone_global_pose(i)
			g.basis = Basis(Vector3.RIGHT, -pitch * part[1]) * g.basis
			sk.set_bone_global_pose(i, g)

	## Analytic two-bone IK: upper arm + forearm so the hand reaches the
	## handset, elbow out and down; blended with the animated arm.
	func _phone_arm(sk: Skeleton3D, weight: float) -> void:
		var iu := sk.find_bone("RightUpperArm")
		var il := sk.find_bone("RightLowerArm")
		var ih := sk.find_bone("RightHand")
		if iu == -1 or il == -1 or ih == -1:
			return
		var gu := sk.get_bone_global_pose(iu)
		var gl := sk.get_bone_global_pose(il)
		var gh := sk.get_bone_global_pose(ih)
		var a := gu.origin.distance_to(gl.origin)
		var b := gl.origin.distance_to(gh.origin)
		var target: Vector3 = outfit.phone_target()
		var to_t := target - gu.origin
		var d := clampf(to_t.length(), absf(a - b) + 0.001, a + b - 0.001)
		var dir := to_t.normalized()
		var side := signf(gu.origin.x) if absf(gu.origin.x) > 0.0001 else -1.0
		var pole := Vector3(side * 0.8, -1.0, -0.4)  # out to the side, down, a bit back
		var perp := (pole - dir * pole.dot(dir)).normalized()
		var cos_a := clampf((a * a + d * d - b * b) / (2.0 * a * d), -1.0, 1.0)
		var elbow := gu.origin + dir * a * cos_a + perp * a * sqrt(1.0 - cos_a * cos_a)
		var hand := gu.origin + dir * d

		var q_upper := Quaternion((gl.origin - gu.origin).normalized(), (elbow - gu.origin).normalized())
		var new_u := Transform3D(Basis(q_upper) * gu.basis, gu.origin)
		new_u = _blend(gu, new_u, weight)
		sk.set_bone_global_pose(iu, new_u)
		gl = sk.get_bone_global_pose(il)
		gh = sk.get_bone_global_pose(ih)
		var q_lower := Quaternion((gh.origin - gl.origin).normalized(), (hand - gl.origin).normalized())
		var new_l := Transform3D(Basis(q_lower) * gl.basis, gl.origin)
		sk.set_bone_global_pose(il, _blend(gl, new_l, weight))
		# Palm toward the cheek: turn the hand to face the head.
		gh = sk.get_bone_global_pose(ih)
		var turned := Transform3D(Basis(Vector3.UP, -side * 1.2) * gh.basis, gh.origin)
		sk.set_bone_global_pose(ih, _blend(gh, turned, weight))

	func _blend(from: Transform3D, to: Transform3D, w: float) -> Transform3D:
		return Transform3D(Basis(from.basis.get_rotation_quaternion().slerp(to.basis.get_rotation_quaternion(), w))
			.scaled(from.basis.get_scale()), from.origin.lerp(to.origin, w))
