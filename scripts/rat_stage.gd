extends SubViewportContainer
## Rats on a little stage of their own, inside the UI (2026-12-29): MY rat
## turning in the main menu while I choose its hat, the podium at the end of
## a match. Its own 3D world (nothing of the room shows, nothing of it shows
## in the room), transparent background, rendered only while visible.
##
##     var stage := RatStage.new()       # script set before add_child
##     add_child(stage)
##     stage.set_rats([{"hat": "melon", "jacket": Color(...), "at": Vector3.ZERO,
##                      "yaw": 0.0, "clip": "emote/1"}])
##
## The rats are plain rat_avatar.gd puppets (no network, no name label, no
## footsteps), as in the intro.

const RatAvatar := preload("res://scripts/house/rat_avatar.gd")
const DecorKit := preload("res://scripts/decor/decor_kit.gd")

## Turn on themselves, radians per second (0 = still).
var spin := 0.0
var viewport: SubViewport
var camera: Camera3D
var rats: Array = []  # the avatars, in set_rats() order
var _root: Node3D
var _fov := 34.0
var _min_aspect := 0.0


func _init() -> void:
	stretch = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _ready() -> void:
	viewport = SubViewport.new()
	viewport.own_world_3d = true
	viewport.transparent_bg = true
	viewport.msaa_3d = Viewport.MSAA_4X
	viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	viewport.gui_disable_input = true
	add_child(viewport)
	_root = Node3D.new()
	viewport.add_child(_root)
	camera = Camera3D.new()
	camera.fov = 34.0
	_root.add_child(camera)
	look(Vector3(0, 1.25, -3.6), Vector3(0, 0.95, 0))
	resized.connect(_fit)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0, 0, 0, 0)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color("5a4a52")
	e.ambient_light_energy = 0.9
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	_root.add_child(env)
	# A warm key from the front left, the phone's red-pink from behind.
	_light(Vector3(-1.8, 2.6, -2.6), Color("ffe2b8"), 3.2, 7.0)
	_light(Vector3(2.4, 1.4, -1.2), Color("5ee0c8"), 0.9, 6.0)
	_light(Vector3(1.2, 2.3, 2.0), Color("ff3d61"), 4.5, 6.0)


func _light(at: Vector3, color: Color, energy: float, reach: float) -> void:
	var l := OmniLight3D.new()
	l.position = at
	l.light_color = color
	l.light_energy = energy
	l.omni_range = reach
	_root.add_child(l)


## `min_aspect`: the width / height the picture was composed for; a narrower
## stage (16:10, 4:3 screens) steps back instead of cutting the sides.
func look(from: Vector3, at: Vector3, fov := 34.0, min_aspect := 0.0) -> void:
	camera.position = from
	camera.look_at_from_position(from, at)
	_fov = fov
	_min_aspect = min_aspect
	_fit()


func _fit() -> void:
	var aspect := size.x / maxf(size.y, 1.0)
	var wider := maxf(_min_aspect / aspect, 1.0) if aspect > 0.0 else 1.0
	camera.fov = clampf(rad_to_deg(2.0 * atan(tan(deg_to_rad(_fov) / 2.0) * wider)), 5.0, 120.0)


## Where things of the stage go (the podium's steps).
func stage_root() -> Node3D:
	return _root


func clear_rats() -> void:
	for r in rats:
		if is_instance_valid(r):
			r.queue_free()
	rats.clear()


func set_rats(list: Array) -> void:
	clear_rats()
	for d in list:
		add_rat(d)


## {"hat", "jacket", "at", "yaw", "clip", "size"} — see the header.
func add_rat(d: Dictionary) -> Node3D:
	var rat := Node3D.new()
	rat.set_script(RatAvatar)  # script and settings before add_child (CLAUDE.md §5)
	rat.display_name = ""  # no label over the head
	rat.hat = str(d.get("hat", ""))
	rat.jacket_color = d.get("jacket", Color(0, 0, 0, 0))
	rat.position = d.get("at", Vector3.ZERO)
	rat.rotation.y = float(d.get("yaw", 0.0))
	rat.scale = Vector3.ONE * float(d.get("size", 1.0))
	_root.add_child(rat)
	var clip := str(d.get("clip", ""))
	if clip != "" and rat.anim.has_animation(clip):  # a puppet: no pose packets choose its clip
		rat.current_clip = clip
		rat.anim.play(clip, 0.2)
	rats.append(rat)
	return rat


func _process(delta: float) -> void:
	if spin != 0.0 and is_visible_in_tree():
		for r in rats:
			r.rotation.y += spin * delta
