extends SceneTree
## Dev-only, run once per model (writes .tres files, then re-import):
##
##     godot --headless --path . -s res://scripts/dev/make_bone_maps.gd
##
## Writes the BoneMap resources the avatar models' .import files point to
## (retarget/bone_map). Godot's import retargeting then renames both
## skeletons to SkeletonProfileHumanoid's bone names and normalizes their
## rests, so the Quaternius animations (Rigify rig) play on the rat
## (Mixamo rig) unchanged. See scripts/house/rat_avatar.gd.

const OUT := {
	"res://assets/models/ual/ual_bone_map.tres": "rigify",
	"res://assets/models/rat/rat_bone_map.tres": "mixamo",
}

const FINGERS := {"Thumb": "thumb", "Index": "f_index", "Middle": "f_middle", "Ring": "f_ring", "Little": "f_pinky"}
const MIXAMO_FINGERS := {"Thumb": "Thumb", "Index": "Index", "Middle": "Middle", "Ring": "Ring", "Little": "Pinky"}


func _init() -> void:
	for path in OUT:
		var map := BoneMap.new()
		map.profile = SkeletonProfileHumanoid.new()
		var names: Dictionary = _rigify() if OUT[path] == "rigify" else _mixamo()
		for profile_bone in names:
			map.set_skeleton_bone_name(profile_bone, names[profile_bone])
		DirAccess.make_dir_recursive_absolute(path.get_base_dir())
		var err := ResourceSaver.save(map, path)
		print("bone map %s (%d os) : %s" % [path, names.size(), error_string(err)])
	quit()


## Quaternius Universal Animation Library (Rigify DEF- bones).
func _rigify() -> Dictionary:
	var m := {
		"Root": "root", "Hips": "DEF-hips", "Spine": "DEF-spine.001", "Chest": "DEF-spine.002",
		"UpperChest": "DEF-spine.003", "Neck": "DEF-neck", "Head": "DEF-head",
	}
	for side in ["Left", "Right"]:
		var s := ".L" if side == "Left" else ".R"
		m[side + "Shoulder"] = "DEF-shoulder" + s
		m[side + "UpperArm"] = "DEF-upper_arm" + s
		m[side + "LowerArm"] = "DEF-forearm" + s
		m[side + "Hand"] = "DEF-hand" + s
		m[side + "UpperLeg"] = "DEF-thigh" + s
		m[side + "LowerLeg"] = "DEF-shin" + s
		m[side + "Foot"] = "DEF-foot" + s
		m[side + "Toes"] = "DEF-toe" + s
		for finger in FINGERS:
			var parts := ["Metacarpal", "Proximal", "Distal"] if finger == "Thumb" else ["Proximal", "Intermediate", "Distal"]
			for i in 3:
				m[side + finger + parts[i]] = "DEF-%s.0%d%s" % [FINGERS[finger], i + 1, s]
	return m


## Mixamo rig, as on the Sketchfab rat: its glTF names joints like
## "mixamorig:Hips_01" (Sketchfab adds a number), which Godot's importer
## turns into "mixamorig_Hips_01". The names are read from the glTF itself.
const RAT_GLTF := "res://assets/models/rat/rat.gltf"


func _mixamo() -> Dictionary:
	var actual := {}  # "Hips" -> "mixamorig_Hips_01"
	var json = JSON.parse_string(FileAccess.get_file_as_string(RAT_GLTF))
	if json == null:
		push_error("glTF du rat illisible : " + RAT_GLTF)
		return {}
	for node in json["nodes"]:
		var name: String = node.get("name", "")
		if not name.begins_with("mixamorig:"):
			continue
		var base := name.trim_prefix("mixamorig:")
		var cut := base.rfind("_")
		if cut != -1 and base.substr(cut + 1).is_valid_int():
			base = base.substr(0, cut)
		actual[base] = name.replace(":", "_")
	var wanted := {
		"Hips": "Hips", "Spine": "Spine", "Chest": "Spine1", "UpperChest": "Spine2",
		"Neck": "Neck", "Head": "Head",
	}
	for side in ["Left", "Right"]:
		wanted[side + "Shoulder"] = side + "Shoulder"
		wanted[side + "UpperArm"] = side + "Arm"
		wanted[side + "LowerArm"] = side + "ForeArm"
		wanted[side + "Hand"] = side + "Hand"
		wanted[side + "UpperLeg"] = side + "UpLeg"
		wanted[side + "LowerLeg"] = side + "Leg"
		wanted[side + "Foot"] = side + "Foot"
		wanted[side + "Toes"] = side + "ToeBase"
		for finger in MIXAMO_FINGERS:
			var parts := ["Metacarpal", "Proximal", "Distal"] if finger == "Thumb" else ["Proximal", "Intermediate", "Distal"]
			for i in 3:
				wanted[side + finger + parts[i]] = "%sHand%s%d" % [side, MIXAMO_FINGERS[finger], i + 1]
	var m := {}
	for profile_bone in wanted:
		if actual.has(wanted[profile_bone]):
			m[profile_bone] = actual[wanted[profile_bone]]
		else:
			print("  (pas d'os %s dans le rat)" % wanted[profile_bone])
	return m
