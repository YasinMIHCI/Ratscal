extends Node3D
## Another player, as everyone else sees them in the house: a big rat
## standing on two legs, with a denim jacket and sunglasses, their name above
## the head, the red handset to the ear while they're on the phone. Pure
## view: avatar_sync.gd feeds it the player's poses (push_snapshot()); no
## collision, no gameplay.
##
## Model: MODEL_SCENES, the first one present (the rat; Quaternius's CC0
## mannequin as a stand-in). Both are imported with Godot's humanoid
## retargeting (their .import files -> a BoneMap, scripts/dev/
## make_bone_maps.gd), so the skeleton is "%GeneralSkeleton" with
## SkeletonProfileHumanoid bone names and the Quaternius Universal
## Animation Library clips (idle, walk, jog) play on it as they are.
##
## Motion: snapshots are timestamped by the sender; this estimates the
## sender's clock offset (the lowest one seen, drifting up slowly) and shows
## the pose INTERP_DELAY in the past, interpolated between the two
## snapshots around it, so 20 Hz unreliable packets look smooth.
##
## Emotes (EMOTES, 2026-10-20 owner: "la danse du rat + 4"): 1 = the rat
## model's own 18 s Mixamo dance (exported 4 times, identical: the first,
## whole), 2..5 = Quaternius clips (disco, boxing, the invisible chair,
## playing dead). emote_library() = "emote/1".."emote/5"; they loop (playing
## dead holds its last frame) until the player moves. Chosen on the Ctrl
## wheel (emote_wheel.gd) or the H grid (emote_grid.gd), sent in the pose's
## flags byte (avatar_sync.gd): low 4 bits = emote 1..15 (0 = none), high 4
## bits = a counter, so dancing the same one again restarts it. Each emote
## may have its music (the owner's files in AudioManager.EMOTE_MUSIC_DIR):
## played from the rat while it dances and is drawn (sound follows sight).
##
## The revolver ("La roulette russe", minigame_roulette.gd drives it):
## set_holding_gun() puts DecorProps.revolver() in the right hand and the
## idle becomes Quaternius's pistol aim; play_shot() the recoil (+ muzzle
## flash when it's a real bullet); play_death() falls (UAL "Death01") and
## stays down.
##
## Layers: like everything that moves in the house, the rat takes its
## zone's render layer (house.gd), so it's lit by the room (or hall) it is
## in, and hidden when that zone isn't drawn.

const DecorKit := preload("res://scripts/decor/decor_kit.gd")
const DecorProps := preload("res://scripts/decor/decor_props.gd")
const RatOutfit := preload("res://scripts/house/rat_outfit.gd")

const MODEL_SCENES := [
	"res://assets/models/rat/rat.gltf",
	"res://assets/models/ual/AnimationLibrary_Godot_Standard.glb",
]
const ANIM_SCENE := "res://assets/models/ual/AnimationLibrary_Godot_Standard.glb"
## Imported clip -> our name ("ual/<name>" in the AnimationPlayer).
const CLIPS := {"Idle": "idle", "Walk": "walk", "Jog_Fwd": "jog",
	"Pistol_Aim_Neutral": "pistol_aim", "Pistol_Shoot": "pistol_shoot", "Death01": "death",
	"Jump": "jump", "Hit_Head": "hit", "Punch_Cross": "punch"}
## Played once, not looped.
const ONE_SHOT_CLIPS := ["pistol_shoot", "death", "hit", "punch"]
const AIR_HEIGHT := 0.12  # feet higher than this above the floor: the jump clip
const LABEL_PIXEL := 0.0028
## A label keeps about the same size on the screen: its scale per meter of
## distance, and its bounds (up close it used to fill the view).
const LABEL_REF_DISTANCE := 4.0
const LABEL_MIN := 0.34
const LABEL_MAX := 1.7
const PlayerColors := preload("res://scripts/player_colors.gd")
const SpringGlove := preload("res://scripts/house/spring_glove.gd")
## The revolver in the right hand, in the hand bone's space (+Y = toward the
## fingers): tuned on the screenshots (roulette_*).
const GUN_IN_HAND_EULER := Vector3(PI / 2.0, 0.0, 0.0)
const GUN_IN_HAND_POS := Vector3(0, 0.06, 0.02)
const GUN_SCALE := 1.6  # a bit bigger than life: readable from across the hall
const FLASH_SECONDS := 0.08
const HEIGHT := 1.72  # the top of the head; the player's eyes are at 1.6
const INTERP_DELAY_MS := 110.0
const MAX_EXTRAPOLATE_MS := 250.0
const BUFFER_SIZE := 32
const WALK_SPEED := 0.4  # m/s: below this, idle
const JOG_SPEED := 2.6  # m/s: above this, jog instead of walk
## Ground speed the clips were authored for (speed_scale = actual / this).
const CLIP_SPEED := {"walk": 1.45, "jog": 3.3}
const BLEND_SECONDS := 0.2
## [id (the music file's name too), label, source clip ("" = the rat's own
## dance, else a Quaternius UAL clip), loops]. The index + 1 is what the
## pose packet carries: append new ones at the END (max 15).
const EMOTES := [
	["danse_du_rat", "La danse du rat", "", true],
	["disco", "Disco", "Dance", true],
	["boxe", "La boxe", "Punch_Jab", true],
	["chaise", "La chaise invisible", "Sitting_Idle", true],
	["mort", "Faire le mort", "Death01", false],
	["dragon", "La danse du dragon", "@sway", true],
]
const EMOTE_COUNT := 6
const EMOTE_LABELS: Array[String] = ["La danse du rat", "Disco", "La boxe", "La chaise invisible", "Faire le mort", "La danse du dragon"]
const EMOTE_FPS := 30.0
const EMOTE_MUSIC_UNIT := 4.0  # full volume within ~4 m of the dancer
const EMOTE_MUSIC_RANGE := 22.0

static var _anim_library: AnimationLibrary
static var _emote_library: AnimationLibrary
static var _emote_checked := false

## Set by avatar_sync.gd before add_child().
var peer_id := 0
var house: Node3D
var display_name := ""
## Set before add_child(): MY OWN rat, seen only in a mirror (mirror.gd):
## on `mirror_layer` only (the main camera doesn't draw it), no name,
## posed every frame by show_local() instead of snapshots.
var mirror_layer := 0
## Set before add_child(): MY OWN rat in third person (house.gd, emotes):
## no name, no footsteps, no emote music (house.gd plays mine, 2D).
var is_self := false
## Set before add_child(): rat_outfit.gd's variant ("bouncer": the intro's
## casino bouncers, intro_cinematic.gd).
var outfit_variant := ""
## Set before add_child() (dress_as()): the jacket's color (alpha 0 = plain
## denim), the hat (profile.gd), the name's color.
var jacket_color := Color(0, 0, 0, 0)
var hat := ""
var name_color := Color(0.95, 0.9, 0.85)
## Set before add_child(): more clips, {library name: AnimationLibrary}
## (the intro's "cine"), added with the others before anything plays.
var extra_libraries: Dictionary = {}

var zone := -1
var model: Node3D
var skeleton: Skeleton3D
var anim: AnimationPlayer
var outfit: Node3D  # rat_outfit.gd
var current_clip := ""
## Last applied (interpolated) state, for tests.
var shown_speed := 0.0
var shown_pitch := 0.0
var snapshots_received := 0

var _snaps: Array = []  # [{"t": sender ms, "pos", "yaw", "pitch", "speed"}], oldest first
var _offset_ms := INF  # local ms - sender ms (lowest seen, drifting up)
var _offset_at_ms := 0
var _last_seq := -1
var _emote_flags := 0
## A mini-game's clip that replaces idle / walk / emotes while set ("" =
## none, set_pose_override()): "Les chaises musicales" seats the rat
## ("emote/4", sitting).
var pose_override := ""


## Before add_child(): `id`'s color and hat (NetworkManager.players).
func dress_as(id: int) -> void:
	jacket_color = PlayerColors.jacket(id)
	name_color = PlayerColors.of(id).lightened(0.25)
	hat = str(NetworkManager.players.get(id, {}).get("hat", ""))


func set_pose_override(clip: String) -> void:
	if clip == pose_override:
		return
	if clip == "" and current_clip == pose_override:
		current_clip = ""  # idle / walk / emotes take over again
	pose_override = clip
## The current emote's music (EMOTES' id -> AudioManager.emote_music), or null.
var emote_music: AudioStreamPlayer3D
var _name_label: Label3D
## "<))" above the name while this player's voice reaches me (the hall
## voice, or my phone call with them): VoiceChannel.is_speaking().
var _speak_label: Label3D
var _tag_label: Label3D  # set_tag(): a line just under the name ("Le vote": the votes)
## The revolver ("La roulette russe").
var holding_gun := false
var dead := false
var gun: Node3D  # DecorProps.revolver()'s prop, in the right hand
var _gun_flash: Node3D
var _flash_until_ms := 0
var _action_until_ms := 0  # a one-shot clip (the shot) plays until then
## Drawn for its first frames whatever its zone: a skinned mesh's first draw
## costs ~20 ms (GPU skinning setup), better paid at the scene load than
## when 7 rats walk into view at once. Unseen anyway: it's at its spawn, in
## its own room, behind the local player's room walls.
var _prime_frames := 3


func _ready() -> void:
	add_to_group("rats")  # event_fx.gd
	model = _instance_model()
	_pivot = Node3D.new()  # tumble() turns the whole body, whatever else moves it
	_pivot.name = "Pivot"
	add_child(_pivot)
	_pivot.add_child(model)
	var inst: Node = model.get_child(0)  # the imported scene: owns %GeneralSkeleton
	skeleton = inst.find_child("GeneralSkeleton", true, false) as Skeleton3D
	anim = inst.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if anim == null:
		anim = AnimationPlayer.new()
		inst.add_child(anim)
	anim.root_node = anim.get_path_to(inst)
	anim.add_animation_library("ual", animation_library())
	anim.add_animation_library("emote", emote_library())
	for lib_name in extra_libraries:
		anim.add_animation_library(lib_name, extra_libraries[lib_name])
	_play("idle", 0.0)

	outfit = Node3D.new()
	outfit.name = "Outfit"
	outfit.set_script(RatOutfit)
	outfit.skeleton = skeleton
	outfit.peer_id = peer_id
	outfit.variant = outfit_variant
	outfit.jacket_color = jacket_color
	outfit.hat = hat
	model.add_child(outfit)

	_name_label = Label3D.new()
	_name_label.name = "NameLabel"
	_name_label.text = display_name
	_name_label.font = DecorKit.font("ui")
	_name_label.font_size = 64
	_name_label.pixel_size = 0.0028
	_name_label.outline_size = 10
	_name_label.outline_modulate = Color(0, 0, 0, 0.85)
	_name_label.modulate = name_color
	_name_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_name_label.position = Vector3(0, HEIGHT + 0.28, 0)
	_name_label.visible = mirror_layer == 0 and not display_name.is_empty()
	add_child(_name_label)
	if _name_label.visible and not is_self:
		_speak_label = Label3D.new()
		_speak_label.name = "SpeakLabel"
		_speak_label.text = "<))"
		_speak_label.font = DecorKit.font("ui")
		_speak_label.font_size = 64
		_speak_label.pixel_size = 0.0028
		_speak_label.outline_size = 10
		_speak_label.outline_modulate = Color(0, 0, 0, 0.85)
		_speak_label.modulate = Color(0.45, 0.95, 0.6)
		_speak_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_speak_label.position = Vector3(0, HEIGHT + 0.46, 0)
		_speak_label.visible = false
		add_child(_speak_label)
	refresh_zone(true)


## The labels' size follows the camera's distance, in steps (each change
## rebuilds the text's mesh).
func _scale_labels() -> void:
	if not visible or not _name_label.visible:
		return
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var d := camera.global_position.distance_to(global_position + Vector3(0, HEIGHT, 0))
	var k := snappedf(clampf(d / LABEL_REF_DISTANCE, LABEL_MIN, LABEL_MAX), 0.08)
	if is_equal_approx(k, _label_scale):
		return
	_label_scale = k
	var top := HEIGHT * _event_scale + (0.16 if hat == "" else 0.36) + _head_extra
	for row in [[_tag_label, 0.0], [_name_label, 0.17], [_speak_label, 0.36]]:
		if row[0]:
			row[0].pixel_size = LABEL_PIXEL * k
			row[0].position.y = top + (0.0 if row[1] == 0.0 else row[1] * k)


var _label_scale := 0.0
var _event_scale := 1.0
var _head_extra := 0.0


## The round's surprise event on this body (event_fx.gd): "big_heads",
## "mini_rats".
func set_event_look(event: String) -> void:
	match event:
		"big_heads":
			outfit.bulk = {"Head": 2.0, "Neck": 1.15}
			_head_extra = 0.42
		"mini_rats":
			_event_scale = 0.52
			model.scale = Vector3.ONE * _event_scale
	_label_scale = 0.0


## Squash and stretch: the body reacts to a jump, a landing, a hit.
func bounce(y: float, seconds := 0.3) -> void:
	if model == null or DisplayServer.get_name() == "headless":
		return
	model.scale = Vector3(1.0 + (1.0 - y) * 0.6, y, 1.0 + (1.0 - y) * 0.6) * _event_scale
	var tween := create_tween().set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(model, "scale", Vector3.ONE * _event_scale, seconds * 1.6)


## A cheese in the face (cheese.gd): the head goes back, and it sticks there
## for a while.
var cheese_hits := 0
func take_cheese(_from: Vector3) -> void:
	cheese_hits += 1
	if not dead and pose_override == "" and not is_dancing() and not holding_gun:
		current_clip = "hit"
		anim.speed_scale = 1.4
		anim.play("ual/hit", 0.05)
		_action_until_ms = Time.get_ticks_msec() + int(anim.current_animation_length * 1000.0 / 1.4)
	bounce(0.86)
	var info: Dictionary = outfit.head_info()
	if info.is_empty():
		return
	var box: AABB = info["box"]
	var att := BoneAttachment3D.new()
	att.name = "CheeseOnHead"
	att.bone_name = "Head"
	skeleton.add_child(att)
	var at := Vector3(box.get_center().x + randf_range(-0.2, 0.2) * box.size.x, box.position.y + box.size.y * randf_range(0.45, 0.7), box.end.z * 0.72)
	var r := box.size.y * 0.17
	DecorKit.merged(att, [
		[DecorKit.sphere(r, 10), outfit._to_head(DecorKit.xf(at, Vector3.ZERO, Vector3(1.3, 1.1, 0.5)))],
		[DecorKit.sphere(r * 0.5, 8), outfit._to_head(DecorKit.xf(at + Vector3(r * 1.3, -r * 0.7, -r * 0.2)))],
		[DecorKit.sphere(r * 0.4, 8), outfit._to_head(DecorKit.xf(at + Vector3(-r * 1.2, r * 0.6, -r * 0.2)))],
	], DecorKit.plain(Color(0.93, 0.68, 0.13), 0.6), "Cheese")
	if house and zone >= 0:
		house.assign_zone(att, zone)
	var bye := att.create_tween()  # dies with the rat if the scene goes first
	bye.tween_interval(7.0)
	bye.tween_callback(att.queue_free)


## A line just under the name ("" = none): "3 votes" in "Le vote".
func set_tag(text: String, color := Color(0.95, 0.76, 0.3)) -> void:
	if _tag_label == null:
		if text.is_empty():
			return
		_tag_label = Label3D.new()
		_tag_label.name = "TagLabel"
		_tag_label.font = DecorKit.font("ui")
		_tag_label.font_size = 56
		_tag_label.pixel_size = 0.0028
		_tag_label.outline_size = 10
		_tag_label.outline_modulate = Color(0, 0, 0, 0.85)
		_tag_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_tag_label.position = Vector3(0, HEIGHT + 0.12, 0)
		add_child(_tag_label)
		_label_scale = 0.0  # placed with the others on the next frame
		if house and zone >= 0:
			house.assign_zone(_tag_label, zone)
	if _tag_label.text != text:
		_tag_label.text = text
	_tag_label.modulate = color
	_tag_label.visible = not text.is_empty() and mirror_layer == 0


func tag_text() -> String:
	return _tag_label.text if _tag_label else ""


## The clown costume ({} = the usual jacket), on the right layers.
func set_costume(look: Dictionary) -> void:
	outfit.apply_costume(look)
	if mirror_layer != 0:
		house._set_layers(model, mirror_layer, false)
	elif zone >= 0:
		house.assign_zone(model, zone)


## My own rat (mirror_layer): at my player's pose, now.
func show_local(pos: Vector3, yaw: float, pitch: float, speed: float, flags := 0) -> void:
	_apply_pose({"pos": pos, "yaw": yaw, "pitch": pitch, "speed": speed, "flags": flags})


## The model, scaled to HEIGHT and turned to face -z (the players' forward;
## glTF characters face +z).
##
## `_model_scene` KEEPS the imported scene (2026-12-29): with nobody holding
## it, every rat read the glTF from the disk again, with a NEW mesh each time,
## so rat_outfit.gd's per-mesh caches never hit: 65 ms per rat, half a second
## of freeze at 8 players.
static var _model_scene: PackedScene
static var _model_fit := {}  # {"scale", "position"} of the imported scene

func _instance_model() -> Node3D:
	if _model_scene == null:
		for candidate in MODEL_SCENES:
			if ResourceLoader.exists(candidate):
				_model_scene = load(candidate)
				break
	var root := Node3D.new()
	root.name = "Model"
	root.rotation.y = PI
	var inst: Node3D = _model_scene.instantiate()
	root.add_child(inst)
	if not _model_fit.is_empty():
		inst.scale = _model_fit["scale"]
		inst.position = _model_fit["position"]
		return root
	# Height from the skinned mesh at rest, in the imported scene's space
	# (the skeleton may sit under scaled / rotated nodes).
	var sk := inst.find_child("GeneralSkeleton", true, false) as Skeleton3D
	var mi := RatOutfit.skinned_mesh(sk)
	var to_inst := Transform3D()
	var n: Node = sk
	while n != inst:
		to_inst = (n as Node3D).transform * to_inst
		n = n.get_parent()
	var lo := Vector3.INF
	var hi := -Vector3.INF
	for p in RatOutfit.rest_points(sk, mi)["points"]:
		var q: Vector3 = to_inst * p
		lo = lo.min(q)
		hi = hi.max(q)
	# The soles, not the lowest point: that's the TAIL's tip, and every rat
	# floated 30 cm above the floor (found 2026-12-29). rat_outfit.gd lifts the
	# tail to the soles' level.
	lo.y = (to_inst * Vector3(0, RatOutfit.sole_y(sk, mi), 0)).y
	var s := HEIGHT / maxf(hi.y - lo.y, 0.001)
	inst.scale = Vector3.ONE * s
	# Feet on the floor, hips over the avatar's origin (not the bounding
	# box's center: the tail would push the body forward).
	var hips: Vector3 = to_inst * sk.get_bone_global_rest(sk.find_bone("Hips")).origin
	inst.position = Vector3(-hips.x * s, -lo.y * s, -hips.z * s)
	_model_fit = {"scale": inst.scale, "position": inst.position}
	return root


## Idle / walk / jog from the Quaternius library, shared by every rat.
static func animation_library() -> AnimationLibrary:
	if _anim_library:
		return _anim_library
	_anim_library = AnimationLibrary.new()
	var source: Node = load(ANIM_SCENE).instantiate()
	var player: AnimationPlayer = source.find_child("AnimationPlayer", true, false)
	for clip in CLIPS:
		var a: Animation = player.get_animation(clip).duplicate(true)
		a.loop_mode = Animation.LOOP_NONE if CLIPS[clip] in ONE_SHOT_CLIPS else Animation.LOOP_LINEAR
		_strip_root_motion(a)
		_anim_library.add_animation(CLIPS[clip], a)
	source.free()
	return _anim_library


## EMOTES as clips "1".."5": the rat's dance resampled at EMOTE_FPS (absent
## when the rat model or its dance isn't there), the UAL ones duplicated,
## root motion stripped. Shared by every rat.
static func emote_library() -> AnimationLibrary:
	if _emote_checked:
		return _emote_library
	_emote_checked = true
	_emote_library = AnimationLibrary.new()
	var dance: Animation = null
	if ResourceLoader.exists(MODEL_SCENES[0]):
		var source: Node = load(MODEL_SCENES[0]).instantiate()
		var player: AnimationPlayer = source.find_child("AnimationPlayer", true, false)
		if player and not player.get_animation_list().is_empty():
			dance = player.get_animation(player.get_animation_list()[0])
			dance = _cut(dance, 0.0, dance.length)
		source.free()
	var ual: Node = load(ANIM_SCENE).instantiate()
	var ual_player: AnimationPlayer = ual.find_child("AnimationPlayer", true, false)
	for i in EMOTES.size():
		var clip: String = EMOTES[i][2]
		var a: Animation = dance
		if clip == "@sway":
			a = _sway_dance(ual, ual_player)
		elif clip != "":
			a = ual_player.get_animation(clip).duplicate(true) if ual_player.has_animation(clip) else null
			if a:
				_strip_root_motion(a)
		if a == null:
			continue
		a.loop_mode = Animation.LOOP_LINEAR if EMOTES[i][3] else Animation.LOOP_NONE
		_emote_library.add_animation(str(i + 1), a)
	ual.free()
	return _emote_library


# =======================================================================
# "La danse du dragon" (owner 2026-11-16: the side-to-side bounce of the
# dancing-dragon meme): no clip exists for it, so it is BUILT here, once,
# on the animation library's own skeleton — an original keyframed loop,
# nothing imported. Each frame starts from the Idle clip's first pose and
# turns bones in SKELETON space (+y up, +z the character's front, +x its
# left): the hips roll and shift, the spine counters, chest / neck / head
# lean further, both forepaws are held up and pump in turn, the knees
# bounce on every beat, and the hips are lowered by exactly what keeps the
# lower foot on the floor. Baked at EMOTE_FPS; bones it doesn't drive keep
# the Idle pose (one key).
# =======================================================================

const SWAY_BEAT := 0.42  # seconds per side: left on one beat, right on the next
const SWAY_BEATS := 8  # the loop: four left-right swings
const SWAY_BONES := ["Hips", "Spine", "Chest", "UpperChest", "Neck", "Head",
	"LeftUpperArm", "LeftLowerArm", "RightUpperArm", "RightLowerArm",
	"LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "RightUpperLeg", "RightLowerLeg", "RightFoot"]


static func _sway_dance(source: Node, player: AnimationPlayer) -> Animation:
	var sk := source.find_child("GeneralSkeleton", true, false) as Skeleton3D
	if sk == null or not player.has_animation("Idle"):
		return null
	var idle: Animation = player.get_animation("Idle")
	# The Idle pose at t = 0, and how its tracks name the bones.
	var prefix := ""
	var base_rot := {}  # bone -> Quaternion
	var base_pos := {}  # bone -> Vector3
	for t in idle.get_track_count():
		var path := str(idle.track_get_path(t))
		var bone_name := path.get_slice(":", path.get_slice_count(":") - 1)
		var bone := sk.find_bone(bone_name)
		if bone == -1 or bone_name == "Root":
			continue
		prefix = path.left(path.length() - bone_name.length())
		if idle.track_get_type(t) == Animation.TYPE_ROTATION_3D:
			base_rot[bone] = idle.rotation_track_interpolate(t, 0.0)
		elif idle.track_get_type(t) == Animation.TYPE_POSITION_3D:
			base_pos[bone] = idle.position_track_interpolate(t, 0.0)
	var hips := sk.find_bone("Hips")
	if hips == -1 or prefix == "":
		return null
	var driven := {}  # bone -> its rotation track in `out`
	var out := Animation.new()
	out.length = SWAY_BEAT * SWAY_BEATS
	for bone_name in SWAY_BONES:
		var bone := sk.find_bone(bone_name)
		if bone == -1:
			continue
		var track := out.add_track(Animation.TYPE_ROTATION_3D)
		out.track_set_path(track, NodePath(prefix + bone_name))
		driven[bone] = track
	var hips_pos_track := out.add_track(Animation.TYPE_POSITION_3D)
	out.track_set_path(hips_pos_track, NodePath(prefix + "Hips"))
	# Everything else: held at the Idle pose.
	for bone in base_rot:
		if not driven.has(bone):
			var track := out.add_track(Animation.TYPE_ROTATION_3D)
			out.track_set_path(track, NodePath(prefix + sk.get_bone_name(bone)))
			out.rotation_track_insert_key(track, 0.0, base_rot[bone])
	for bone in base_pos:
		if bone != hips:
			var track := out.add_track(Animation.TYPE_POSITION_3D)
			out.track_set_path(track, NodePath(prefix + sk.get_bone_name(bone)))
			out.position_track_insert_key(track, 0.0, base_pos[bone])

	var set_base := func() -> void:
		sk.reset_bone_poses()
		for bone in base_rot:
			sk.set_bone_pose_rotation(bone, base_rot[bone])
		for bone in base_pos:
			sk.set_bone_pose_position(bone, base_pos[bone])
	set_base.call()
	var idle_basis := {}  # bone -> its skeleton-space basis in the Idle pose
	for bone in driven:
		idle_basis[bone] = sk.get_bone_global_pose(bone).basis.orthonormalized()
	var feet: Array = []
	for bone_name in ["LeftFoot", "RightFoot"]:
		if sk.find_bone(bone_name) != -1:
			feet.append(sk.find_bone(bone_name))
	var floor_y := INF
	for foot in feet:
		floor_y = minf(floor_y, sk.get_bone_global_pose(foot).origin.y)
	var hips_base: Vector3 = sk.get_bone_pose_position(hips)
	var hips_height: float = sk.get_bone_global_pose(hips).origin.y
	var hips_parent := sk.get_bone_parent(hips)
	var to_hips_parent := Basis.IDENTITY
	if hips_parent != -1:
		to_hips_parent = sk.get_bone_global_pose(hips_parent).basis.orthonormalized().inverse()

	# `bone`'s skeleton-space orientation becomes `basis`.
	var aim := func(bone_name: String, basis: Basis) -> void:
		var bone := sk.find_bone(bone_name)
		if bone == -1:
			return
		var parent := sk.get_bone_parent(bone)
		var parent_basis := Basis.IDENTITY
		if parent != -1:
			parent_basis = sk.get_bone_global_pose(parent).basis.orthonormalized()
		sk.set_bone_pose_rotation(bone, (parent_basis.inverse() * basis).orthonormalized().get_rotation_quaternion())
	# `bone` turns by `delta` (skeleton space) from where its parents left it.
	var turn := func(bone_name: String, delta: Basis) -> void:
		var bone := sk.find_bone(bone_name)
		if bone != -1:
			aim.call(bone_name, delta * sk.get_bone_global_pose(bone).basis.orthonormalized())
	var rx := func(a: float) -> Basis: return Basis(Vector3.RIGHT, a)
	var ry := func(a: float) -> Basis: return Basis(Vector3.UP, a)
	var rz := func(a: float) -> Basis: return Basis(Vector3.BACK, a)

	var steps := int(round(out.length * EMOTE_FPS))
	for k in steps + 1:
		var t := minf(k / EMOTE_FPS, out.length)
		var p := TAU * t / (SWAY_BEAT * 2.0)
		var s := sin(p)  # -1 = leaning one way, +1 the other
		var bounce := s * s  # 1 on each beat (the extremes), 0 passing the middle
		var big := 0.75 + 0.25 * sin(p / 4.0 + 0.6)  # the swing breathes over the loop
		set_base.call()
		sk.set_bone_pose_position(hips, hips_base + to_hips_parent * Vector3(0.05 * hips_height * s * big, 0.0, 0.0))
		# The body: an S from the hips to the head.
		turn.call("Hips", rz.call(0.15 * s * big) * ry.call(0.14 * s))
		turn.call("Spine", rz.call(-0.11 * s * big))
		turn.call("Chest", rz.call(0.10 * s * big) * rx.call(0.06 * bounce))
		turn.call("UpperChest", rz.call(0.07 * s * big))
		turn.call("Neck", rz.call(0.10 * s))
		turn.call("Head", rz.call(0.20 * s * big) * rx.call(0.16 * bounce - 0.05) * ry.call(-0.10 * s))
		# The forepaws: up and out, elbows bent, pumping in turn.
		for side: float in [1.0, -1.0]:  # +1 = the character's left (+x)
			var arm: String = "Left" if side > 0.0 else "Right"
			var lift: float = 0.55 + 0.30 * s * side
			turn.call(arm + "UpperArm", rz.call(side * lift) * rx.call(-0.15))
			turn.call(arm + "LowerArm", rz.call(side * 0.20) * rx.call(-(0.85 + 0.40 * bounce)))
		# The legs stay under the body, knees bouncing on the beat (a little
		# more on the side the weight is on).
		for side: float in [1.0, -1.0]:
			var leg: String = "Left" if side > 0.0 else "Right"
			var knee: float = 0.10 + 0.26 * bounce + 0.10 * maxf(s * side, 0.0)
			for part: Array in [["UpperLeg", -knee], ["LowerLeg", knee], ["Foot", 0.0]]:
				var bone: int = sk.find_bone(leg + part[0])
				if bone != -1:
					aim.call(leg + part[0], rx.call(part[1]) * idle_basis[bone])
		# Down by what keeps the lower foot on the floor.
		var lowest := INF
		for foot in feet:
			lowest = minf(lowest, sk.get_bone_global_pose(foot).origin.y)
		if lowest != INF:
			sk.set_bone_pose_position(hips, sk.get_bone_pose_position(hips) + to_hips_parent * Vector3(0.0, floor_y - lowest, 0.0))
		for bone in driven:
			out.rotation_track_insert_key(driven[bone], t, sk.get_bone_pose_rotation(bone))
		out.position_track_insert_key(hips_pos_track, t, sk.get_bone_pose_position(hips))
	sk.reset_bone_poses()
	return out


## EMOTES[index - 1]'s id ("" out of range).
static func emote_id(index: int) -> String:
	return EMOTES[index - 1][0] if index >= 1 and index <= EMOTES.size() else ""


static func emote_seconds(index: int) -> float:
	var lib := emote_library()
	return lib.get_animation(str(index)).length if lib and lib.has_animation(str(index)) else 0.0


## [from, from + length] of `a`, as a new clip starting at 0.
static func _cut(a: Animation, from: float, length: float) -> Animation:
	var out := Animation.new()
	out.length = length
	var steps := int(ceil(length * EMOTE_FPS))
	for t in a.get_track_count():
		var type := a.track_get_type(t)
		if type != Animation.TYPE_ROTATION_3D and type != Animation.TYPE_POSITION_3D and type != Animation.TYPE_SCALE_3D:
			continue
		var nt := out.add_track(type)
		out.track_set_path(nt, a.track_get_path(t))
		for k in steps + 1:
			var at := minf(k / EMOTE_FPS, length)
			match type:
				Animation.TYPE_ROTATION_3D:
					out.rotation_track_insert_key(nt, at, a.rotation_track_interpolate(t, from + at))
				Animation.TYPE_POSITION_3D:
					out.position_track_insert_key(nt, at, a.position_track_interpolate(t, from + at))
				Animation.TYPE_SCALE_3D:
					out.scale_track_insert_key(nt, at, a.scale_track_interpolate(t, from + at))
	return out


## The clips are in place, but keep the hips from drifting sideways/forward
## anyway (the avatar's position comes from the network, not the clip).
static func _strip_root_motion(a: Animation) -> void:
	for t in range(a.get_track_count() - 1, -1, -1):
		var path := str(a.track_get_path(t))
		if a.track_get_type(t) == Animation.TYPE_POSITION_3D and path.ends_with(":Root"):
			a.remove_track(t)


# =======================================================================
# Snapshots -> smooth motion
# =======================================================================

func push_snapshot(pose: Dictionary) -> void:
	var seq: int = pose["seq"]
	if seq <= _last_seq and _last_seq - seq < 1000:
		return  # late or duplicate (unreliable channel)
	_last_seq = seq
	snapshots_received += 1
	var now := Time.get_ticks_msec()
	var sample: float = now - float(pose["time"])
	# The lowest offset seen = the fastest packet; let it drift up slowly
	# (2 ms per second) so a lasting latency increase is followed too.
	_offset_ms = minf(sample, _offset_ms + (now - _offset_at_ms) * 0.002) if _offset_ms != INF else sample
	_offset_at_ms = now
	_snaps.append({"t": float(pose["time"]), "pos": pose["pos"], "yaw": pose["yaw"],
		"pitch": pose["pitch"], "speed": pose["speed"], "flags": int(pose.get("flags", 0))})
	if _snaps.size() > BUFFER_SIZE:
		_snaps.pop_front()


func _process(delta: float) -> void:
	if not _snaps.is_empty():
		_apply_pose(_sample(Time.get_ticks_msec() - _offset_ms - INTERP_DELAY_MS))
	refresh_zone(false)
	_update_tumble()
	_scale_labels()
	_refresh_emote_music()
	if _speak_label:
		_speak_label.visible = VoiceChannel.is_speaking(peer_id)
	outfit.set_on_phone(_on_phone(), delta)
	if _gun_flash and _gun_flash.visible and Time.get_ticks_msec() > _flash_until_ms:
		_gun_flash.visible = false
	# The hand bone's own axes vary with the clip: the barrel follows where
	# the rat faces instead (the grip stays in the hand).
	if gun and gun.visible:
		var scale_now := gun.global_transform.basis.get_scale()
		gun.global_transform.basis = global_transform.basis.orthonormalized().scaled(scale_now)
	if bomb and bomb.visible:
		# Upright, whatever the hand bone's axes (the fuse up).
		var bomb_scale := bomb.global_transform.basis.get_scale()
		bomb.global_transform.basis = global_transform.basis.orthonormalized().scaled(bomb_scale)


func _sample(t: float) -> Dictionary:
	var last: Dictionary = _snaps[-1]
	if t >= last["t"]:
		# Past the newest snapshot: carry on at its speed for a moment.
		if _snaps.size() >= 2:
			var prev: Dictionary = _snaps[-2]
			var dt: float = maxf(last["t"] - prev["t"], 1.0)
			var ahead := minf(t - last["t"], MAX_EXTRAPOLATE_MS)
			var vel: Vector3 = (last["pos"] - prev["pos"]) / dt
			if last["speed"] > WALK_SPEED:
				return _with(last, last["pos"] + vel * ahead)
		return last
	for i in range(_snaps.size() - 1, 0, -1):
		var a: Dictionary = _snaps[i - 1]
		var b: Dictionary = _snaps[i]
		if t >= a["t"]:
			var k := clampf((t - a["t"]) / maxf(b["t"] - a["t"], 1.0), 0.0, 1.0)
			return {
				"pos": a["pos"].lerp(b["pos"], k),
				"yaw": lerp_angle(a["yaw"], b["yaw"], k),
				"pitch": lerpf(a["pitch"], b["pitch"], k),
				"speed": lerpf(a["speed"], b["speed"], k),
				"flags": b["flags"],
			}
	return _snaps[0]


func _with(pose: Dictionary, pos: Vector3) -> Dictionary:
	var p := pose.duplicate()
	p["pos"] = pos
	return p


func _apply_pose(p: Dictionary) -> void:
	_footsteps(p["pos"])
	position = p["pos"]
	rotation.y = p["yaw"]
	shown_speed = p["speed"]
	shown_pitch = p["pitch"]
	outfit.head_pitch = shown_pitch
	if dead or is_down() or Time.get_ticks_msec() < _action_until_ms:
		return
	if pose_override != "":
		if current_clip != pose_override and anim.has_animation(pose_override):
			current_clip = pose_override
			anim.speed_scale = 1.0
			anim.play(pose_override, 0.25)
		return
	if _update_emote(int(p.get("flags", 0))):
		return
	var in_air: bool = p["pos"].y > AIR_HEIGHT and not _on_something()
	if in_air != _in_air:
		_in_air = in_air
		bounce(1.12 if in_air else 0.84)
	if in_air:
		_play("jump", 0.1)
		anim.speed_scale = 1.0
		return
	if shown_speed > JOG_SPEED:
		_play("jog", BLEND_SECONDS)
	elif shown_speed > WALK_SPEED:
		_play("walk", BLEND_SECONDS)
	else:
		_play("pistol_aim" if holding_gun else "idle", BLEND_SECONDS)
	if CLIP_SPEED.has(current_clip):
		anim.speed_scale = clampf(shown_speed / CLIP_SPEED[current_clip], 0.6, 1.8)
	else:
		anim.speed_scale = 1.0


## Standing on a chair, a buffet... (only asked above the floor).
func _on_something() -> bool:
	var feet := global_position
	var query := PhysicsRayQueryParameters3D.create(feet + Vector3(0, 0.1, 0), feet - Vector3(0, AIR_HEIGHT, 0), 1)
	for body in get_tree().get_nodes_in_group("local_player"):
		query.exclude = [body.get_rid()]
	return not get_world_3d().direct_space_state.intersect_ray(query).is_empty()


var _in_air := false
const STRIDE_M := 1.25
var _stride := 0.0
## Footsteps heard so far (tests).
var footsteps := 0


## A step every STRIDE_M walked, on the carpet of the hall or the rooms'
## wood; only while this rat is drawn (sound follows sight, house.gd).
func _footsteps(to: Vector3) -> void:
	var d := Vector2(to.x - position.x, to.z - position.z).length()
	if house == null or d > 1.0 or is_dancing() or not visible or _prime_frames > 0 or mirror_layer != 0 or is_self:
		return
	_stride += d
	if _stride >= STRIDE_M:
		_stride -= STRIDE_M
		footsteps += 1
		AudioManager.play_at("step_" + house.surface_at(to), to, self, -1.0, 14.0)


## True while dancing (locomotion clips wait).
func _update_emote(flags: int) -> bool:
	if flags != _emote_flags:
		_emote_flags = flags
		var id := flags & 0x0F
		if id > 0 and anim.has_animation("emote/%d" % id):
			current_clip = "emote/%d" % id
			anim.speed_scale = 1.0
			anim.play(current_clip, 0.3)
			anim.seek(0.0)
			_set_emote_music(AudioManager.emote_music(emote_id(id)))
		elif current_clip.begins_with("emote/"):
			current_clip = ""  # back to idle / walk below
			_set_emote_music(null)
	return current_clip.begins_with("emote/")


## The dance's music, from the rat (positional, bus Music), from the top.
func _set_emote_music(stream: AudioStream) -> void:
	if stream == null:
		if emote_music:
			emote_music.stop()
			emote_music.stream = null
		return
	if emote_music == null:
		emote_music = AudioStreamPlayer3D.new()
		emote_music.name = "EmoteMusic"
		emote_music.bus = "Music"
		emote_music.unit_size = EMOTE_MUSIC_UNIT
		emote_music.max_distance = EMOTE_MUSIC_RANGE
		emote_music.position = Vector3(0, 1.2, 0)
		add_child(emote_music)
	emote_music.stream = stream
	emote_music.stop()
	_refresh_emote_music()


## Heard while it dances AND is drawn (sound follows sight, house.gd).
func _refresh_emote_music() -> void:
	if emote_music == null or emote_music.stream == null:
		return
	var want := is_dancing() and visible and mirror_layer == 0 and not is_self
	if want and not emote_music.playing:
		emote_music.play()
	elif not want and emote_music.playing:
		emote_music.stop()


func is_dancing() -> bool:
	return current_clip.begins_with("emote/")


func _play(clip: String, blend: float) -> void:
	if clip == current_clip:
		return
	current_clip = clip
	anim.play("ual/" + clip, blend)


# =======================================================================
# Pushed over (shove.gd): a backflip, the legs running in the air, stars
# =======================================================================

const BODY_MIDDLE := 0.85  # what the body turns around, m above the soles
const LYING := 0.24  # its height once on its back
const FLIP_TURNS := 1.25
const HOP := 0.75
const GET_UP_SECONDS := 0.36

## Falls so far (tests).
var tumbles := 0
var _pivot: Node3D
var _fall := {}  # {"at" ms, "dir" (world), "flight" s, "down" s}
var _stars: Node3D


func is_down() -> bool:
	return not _fall.is_empty()


## Sent flying toward `dir` (world, flat). The position is the network's, as
## always: this only turns the body around.
## `turns`: whole ones + a quarter, or it doesn't land on its back.
func tumble(dir: Vector3, flight: float, down: float, turns := FLIP_TURNS) -> void:
	if dead:
		return
	tumbles += 1
	_fall = {"at": Time.get_ticks_msec(), "dir": dir, "flight": flight, "down": down, "turns": turns, "landed": false}
	current_clip = "tumble"
	anim.speed_scale = 3.2
	anim.play("ual/jog", 0.05)


func play_push() -> void:
	if dead:
		return
	if _glove == null:
		_glove = SpringGlove.new()
		_glove.position = Vector3(0.05, 1.12, -0.18)
		add_child(_glove)
	if house:
		house.assign_zone(_glove, maxi(zone, 0))
	_glove.punch(1.3)
	bounce(1.12, 0.25)
	if pose_override == "" and not is_dancing() and not is_down():
		current_clip = "punch"
		anim.speed_scale = 1.6
		anim.play("ual/punch", 0.04)
		_action_until_ms = Time.get_ticks_msec() + int(anim.current_animation_length * 1000.0 / 1.6)


var _glove: Node3D


## [the middle's height, the angle from standing] at `t` seconds of the fall
## (pure): one turn and a quarter, a small bounce, still, then up with a hop.
static func tumble_pose(t: float, flight: float, down: float, turns := FLIP_TURNS) -> Array:
	var lying := PI / 2.0
	if t < flight:
		var u := t / flight
		return [lerpf(BODY_MIDDLE, LYING, u) + 4.0 * HOP * u * (1.0 - u), u * TAU * turns]
	if t < flight + 0.2:
		var b := (t - flight) / 0.2
		return [LYING + 0.5 * b * (1.0 - b), lying]
	var up := down - GET_UP_SECONDS
	if t < up:
		return [LYING + 0.012 * sin(t * 40.0), lying + 0.05 * sin(t * 22.0)]
	var g := clampf((t - up) / GET_UP_SECONDS, 0.0, 1.0)
	return [lerpf(LYING, BODY_MIDDLE, sin(g * PI / 2.0)) + 0.9 * g * (1.0 - g), lying * (1.0 - g) * (1.0 - g) - 0.25 * sin(g * PI)]


func _update_tumble() -> void:
	if _fall.is_empty():
		return
	var t: float = (Time.get_ticks_msec() - int(_fall["at"])) / 1000.0
	if t >= _fall["down"] or dead:
		_fall = {}
		_pivot.transform = Transform3D.IDENTITY
		current_clip = ""
		if _stars:
			_stars.visible = false
		bounce(1.2)
		return
	var dir: Vector3 = (global_basis.inverse() * Vector3(_fall["dir"])).normalized()
	var pose := tumble_pose(t, _fall["flight"], _fall["down"], _fall["turns"])
	var middle := Vector3(0, BODY_MIDDLE * _event_scale, 0)
	var turn := Basis(Vector3.UP.cross(dir).normalized(), pose[1])
	_pivot.transform = Transform3D(turn, Vector3(0, pose[0] * _event_scale, 0) - turn * middle)
	if t >= _fall["flight"] and not _fall["landed"]:
		_fall["landed"] = true
		anim.speed_scale = 1.7
		bounce(0.7, 0.35)
		_puff()
		_show_stars()
	if _stars and t > _fall["down"] - GET_UP_SECONDS:
		_stars.visible = false
	if _stars and _stars.visible:
		_stars.position = dir * 0.72 * _event_scale + Vector3(0, 0.52, 0)
		_stars.rotation.y = t * 7.0


## Charred for a while: all black, two white eyes blinking, smoking.
var _soot: Node3D
func set_sooty(seconds: float) -> void:
	if outfit == null or not outfit.set_sooty(true):
		return
	if _soot == null:
		_soot = Node3D.new()
		_soot.name = "Smoke"
		add_child(_soot)
		for i in 5:
			var puff := DecorKit.merged(_soot, [[DecorKit.sphere(0.11, 14), DecorKit.xf(Vector3.ZERO)]], DecorKit.plain(Color(0.3, 0.29, 0.3), 1.0), "Puff%d" % i)
			puff.set_meta("i", i)
	if house:
		house.assign_zone(_soot, maxi(zone, 0))
	_soot.visible = true
	var tween := create_tween()
	tween.tween_method(func(t: float):
		for puff in _soot.get_children():
			var u := fmod(t / 1.3 + float(puff.get_meta("i")) / 5.0, 1.0)
			var a := float(puff.get_meta("i")) * 2.4 + t
			puff.position = Vector3(cos(a) * 0.22, 0.7 + u * 1.3, sin(a) * 0.22)
			puff.scale = Vector3.ONE * (0.3 + 1.3 * u) * clampf((1.0 - u) * 4.0, 0.02, 1.0), 0.0, seconds, seconds)
	tween.tween_callback(func():
		_soot.visible = false
		outfit.set_sooty(false))


## Gold stars around the head.
func _show_stars() -> void:
	if _stars == null:
		_stars = Node3D.new()
		_stars.name = "Stars"
		add_child(_stars)
		var parts: Array = []
		for i in 5:
			var a := TAU * i / 5.0
			for k in 3:
				parts.append([DecorKit.box(Vector3(0.1, 0.03, 0.025)), DecorKit.xf(Vector3(cos(a) * 0.27, 0.03 * (i % 2), sin(a) * 0.27), Vector3(0, -a, PI * k / 3.0))])
		DecorKit.merged(_stars, parts, DecorKit.emissive(Color(1.0, 0.82, 0.25), 1.6), "Ring")
	if house:
		house.assign_zone(_stars, maxi(zone, 0))
	_stars.visible = true


## Dust where it lands.
func _puff() -> void:
	if DisplayServer.get_name() == "headless" or not visible:
		return
	var puff := Node3D.new()
	add_child(puff)
	var parts: Array = []
	for i in 9:
		var a := TAU * i / 9.0
		parts.append([DecorKit.sphere(0.05 if i % 2 else 0.075, 14), DecorKit.xf(Vector3(cos(a) * 0.5, 0.06, sin(a) * 0.5))])
	DecorKit.merged(puff, parts, DecorKit.plain(Color(0.62, 0.55, 0.5), 1.0), "Dust")
	if house:
		house.assign_zone(puff, maxi(zone, 0))
	puff.scale = Vector3(0.4, 0.8, 0.4)
	var tween := puff.create_tween()
	tween.tween_property(puff, "scale", Vector3(1.9, 1.2, 1.9), 0.2).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	tween.tween_property(puff, "scale", Vector3(2.4, 0.02, 2.4), 0.25)
	tween.tween_callback(puff.queue_free)


# =======================================================================
# The revolver ("La roulette russe")
# =======================================================================

## "La patate chaude": the bomb in the right hand (minigame_bomb.gd).
var holding_bomb := false
var bomb: Node3D
var _bomb_spark: Node3D


func set_holding_bomb(on: bool) -> void:
	holding_bomb = on
	if on and bomb == null and skeleton and skeleton.find_bone("RightHand") != -1:
		var att := BoneAttachment3D.new()
		att.name = "BombInHand"
		att.bone_name = "RightHand"
		skeleton.add_child(att)
		var parts: Dictionary = DecorProps.bomb(att)
		bomb = parts["prop"]
		_bomb_spark = parts["spark"]
		var k := skeleton.global_transform.basis.get_scale().x / maxf(global_transform.basis.get_scale().x, 0.0001)
		bomb.transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 1.4 / maxf(k, 0.0001)), Vector3(0, 0.08, 0.05) / maxf(k, 0.0001))
		if house:
			house.assign_zone(bomb, maxi(zone, 0))
	if bomb:
		bomb.visible = on
		if on and _bomb_spark:
			_bomb_spark.visible = fmod(Time.get_ticks_msec() / 90.0, 2.0) < 1.4


func set_holding_gun(on: bool) -> void:
	holding_gun = on and not dead
	if holding_gun and gun == null:
		_build_gun()
	if gun:
		gun.visible = holding_gun


func _build_gun() -> void:
	if skeleton == null or skeleton.find_bone("RightHand") == -1:
		return
	var att := BoneAttachment3D.new()
	att.name = "OnRightHand"
	att.bone_name = "RightHand"
	skeleton.add_child(att)
	var parts: Dictionary = DecorProps.revolver(att)
	gun = parts["prop"]
	_gun_flash = parts["flash"]
	# The skeleton sits under the model's scale (and the glTF's own): the
	# gun is modeled in meters.
	var k := skeleton.global_transform.basis.get_scale().x / maxf(global_transform.basis.get_scale().x, 0.0001)
	gun.transform = Transform3D(Basis.from_euler(GUN_IN_HAND_EULER).scaled(Vector3.ONE * GUN_SCALE / maxf(k, 0.0001)), GUN_IN_HAND_POS / maxf(k, 0.0001))
	if house:
		house.assign_zone(gun, maxi(zone, 0))


## The shot: recoil, and the muzzle flash if `real`.
func play_shot(real: bool) -> void:
	if dead:
		return
	current_clip = "pistol_shoot"
	anim.speed_scale = 1.0
	anim.play("ual/pistol_shoot", 0.05)
	_action_until_ms = Time.get_ticks_msec() + int(anim.current_animation_length * 1000.0)
	if real and _gun_flash:
		_gun_flash.visible = true
		_flash_until_ms = Time.get_ticks_msec() + int(FLASH_SECONDS * 1000.0)


## Shot dead: falls and stays down (until the scene ends).
func play_death() -> void:
	if dead:
		return
	set_holding_gun(false)
	dead = true
	current_clip = "death"
	anim.speed_scale = 1.0
	anim.play("ual/death", 0.1)


func _on_phone() -> bool:
	var state: int = CallManager.roster_states.get(peer_id, CallManager.State.IDLE)
	return state == CallManager.State.CALLING or state == CallManager.State.IN_CALL


# =======================================================================
# Zone: light layer + visibility (house.gd)
# =======================================================================

func refresh_zone(force: bool) -> void:
	if house == null:
		return
	if mirror_layer != 0:
		if model.get_meta("mirror_layered", false) == false:
			model.set_meta("mirror_layered", true)
			house._set_layers(model, mirror_layer, false)
		visible = true
		return
	var z: int = house.zone_at(global_position)
	if z == -1:
		z = maxi(zone, 0)
	if _prime_frames > 0:
		_prime_frames -= 1
		visible = true
		force = force or _prime_frames == 0
	if z != zone or force:
		if z != zone:
			zone = z
			house.assign_zone(model, zone)
		visible = house.is_zone_visible(zone) or _prime_frames > 0
