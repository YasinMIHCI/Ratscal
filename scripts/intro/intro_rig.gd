extends SkeletonModifier3D
## The intro's puppeteering on top of a rat's animation (intro_cinematic.gd
## adds one to each actor's skeleton, after rat_outfit.gd's PoseTweaks):
## where each hand goes, by analytic two-bone IK (upper arm + forearm), and
## the bouncers' bodybuilder poses.
##
##     rig.reach("Right", world_point, weight)   # the hand to a point (lever, pocket, a wrist)
##     rig.release("Right")
##     rig.pose = "biceps" / "crab" / ""           # double biceps, most muscular
##     rig.pose_weight = 0..1
##
## Skeleton space: the model faces +z, +y up, its LEFT is +x (rat_outfit.gd).

## Side -> [world target (Vector3) or null, weight 0..1].
var _targets := {"Left": [null, 0.0], "Right": [null, 0.0]}
var pose := ""
var pose_weight := 0.0


func reach(side: String, world_point: Vector3, weight := 1.0) -> void:
	_targets[side] = [world_point, clampf(weight, 0.0, 1.0)]


func release(side: String) -> void:
	_targets[side] = [null, 0.0]


func reaching(side: String) -> bool:
	return _targets[side][0] != null and _targets[side][1] > 0.0


func _process_modification_with_delta(_delta: float) -> void:
	var sk := get_skeleton()
	if sk == null:
		return
	var to_sk := sk.global_transform.affine_inverse()
	for side in ["Left", "Right"]:
		var out := 1.0 if side == "Left" else -1.0
		if pose != "" and pose_weight > 0.001:
			var spec := _pose_target(sk, side, out)
			if not spec.is_empty():
				two_bone_ik(sk, side, spec[0], spec[1], pose_weight)
			continue
		var t: Array = _targets[side]
		if t[0] != null and t[1] > 0.001:
			two_bone_ik(sk, side, to_sk * (t[0] as Vector3), Vector3(out * 0.8, -1.0, -0.4), t[1])


## [skeleton-space hand target, pole] for the current pose.
func _pose_target(sk: Skeleton3D, side: String, out: float) -> Array:
	var iu := sk.find_bone(side + "UpperArm")
	var il := sk.find_bone(side + "LowerArm")
	var ih := sk.find_bone(side + "Hand")
	if iu == -1 or il == -1 or ih == -1:
		return []
	var shoulder := sk.get_bone_global_pose(iu).origin
	var a := shoulder.distance_to(sk.get_bone_global_pose(il).origin)
	var b := sk.get_bone_global_pose(il).origin.distance_to(sk.get_bone_global_pose(ih).origin)
	match pose:
		"biceps":
			# Upper arm straight out to the side, a bit up; forearm up, fist
			# by the ear.
			return [shoulder + Vector3(out * (a * 0.85 - b * 0.3), b * 0.72, b * 0.22), Vector3(out, -1.0, -0.1)]
		"crab":
			# Most muscular: fists together in front of the belly, elbows
			# out, shoulders up.
			return [Vector3(out * a * 0.12, shoulder.y - (a + b) * 0.6, shoulder.z + a * 0.6), Vector3(out, 0.3, 0.5)]
	return []


## Upper arm + forearm of `side` so its hand reaches `target` (skeleton
## space), the elbow bending toward `pole`; blended with the animated arm by
## `weight`. Keeps the bones' scale (the bouncers' pumped arms).
static func two_bone_ik(sk: Skeleton3D, side: String, target: Vector3, pole: Vector3, weight: float) -> void:
	var iu := sk.find_bone(side + "UpperArm")
	var il := sk.find_bone(side + "LowerArm")
	var ih := sk.find_bone(side + "Hand")
	if iu == -1 or il == -1 or ih == -1:
		return
	var gu := sk.get_bone_global_pose(iu)
	var gl := sk.get_bone_global_pose(il)
	var gh := sk.get_bone_global_pose(ih)
	var a := gu.origin.distance_to(gl.origin)
	var b := gl.origin.distance_to(gh.origin)
	var to_t := target - gu.origin
	if to_t.length() < 0.0001 or a < 0.0001 or b < 0.0001:
		return
	var d := clampf(to_t.length(), absf(a - b) + 0.001, a + b - 0.001)
	var dir := to_t.normalized()
	var perp := pole - dir * pole.dot(dir)
	if perp.length() < 0.0001:
		perp = Vector3.UP - dir * dir.y
	perp = perp.normalized()
	var cos_a := clampf((a * a + d * d - b * b) / (2.0 * a * d), -1.0, 1.0)
	var elbow := gu.origin + dir * a * cos_a + perp * a * sqrt(1.0 - cos_a * cos_a)
	var hand := gu.origin + dir * d

	var q_upper := Quaternion((gl.origin - gu.origin).normalized(), (elbow - gu.origin).normalized())
	sk.set_bone_global_pose(iu, _blend(gu, Transform3D(Basis(q_upper) * gu.basis, gu.origin), weight))
	gl = sk.get_bone_global_pose(il)
	gh = sk.get_bone_global_pose(ih)
	var q_lower := Quaternion((gh.origin - gl.origin).normalized(), (hand - gl.origin).normalized())
	sk.set_bone_global_pose(il, _blend(gl, Transform3D(Basis(q_lower) * gl.basis, gl.origin), weight))


static func _blend(from: Transform3D, to: Transform3D, w: float) -> Transform3D:
	return Transform3D(Basis(from.basis.get_rotation_quaternion().slerp(to.basis.get_rotation_quaternion(), w))
		.scaled(from.basis.get_scale()), from.origin.lerp(to.origin, w))
