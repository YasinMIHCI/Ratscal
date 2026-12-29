extends AudioStreamPlayer3D
## A positional room-tone source placed in the decor (a tube's hum, the
## fan, the TV's snow, the stopped clock, the radiator...), on the Ambience
## bus. Built by the decor kit's props through attach():
##
##     AmbientPlayer.attach(prop, "amb_fluo", Vector3(0, -0.05, 0))            # loop
##     AmbientPlayer.attach(prop, "amb_radiator", pos, Vector2(18, 40))        # a shot every 18-40 s
##     AmbientPlayer.attach(prop, "amb_clock", pos, Vector2(0.98, 0.98))       # metronome
##
## Only plays in the game's own world: the shader warm-up builds the same
## props in a hidden SubViewport (shader_warmup.gd), they stay silent there.
## Loops start at a random point so eight rooms' hums never line up. The
## shared house pauses the sources of zones that aren't drawn (house.gd
## set_zone_audible()): a closed room's TV isn't heard from the hall.

const MAX_DISTANCE := 9.0

## AudioManager sound id.
var sound_id := ""
## (min, max) seconds between shots; (0, 0) = a loop.
var every := Vector2.ZERO
var audible := true

var _next_shot := 0.0
var _active := false  # in the game's world (not the warm-up's SubViewport)


static func attach(parent: Node3D, id: String, pos: Vector3, shots_every := Vector2.ZERO,
		unit := 1.2, max_distance := MAX_DISTANCE) -> AudioStreamPlayer3D:
	var p = load("res://scripts/audio/ambient_player.gd").new()  # script set before add_child (CLAUDE.md §5)
	p.name = "Ambient_" + id
	p.sound_id = id
	p.every = shots_every
	p.position = pos
	p.unit_size = unit
	p.max_distance = max_distance
	p.bus = "Ambience"
	parent.add_child(p)
	return p


func _ready() -> void:
	if get_viewport() != get_tree().root or not AudioManager.has_sound(sound_id):
		set_process(false)
		return
	_active = true
	var entry: Dictionary = AudioManager.SOUNDS[sound_id]
	volume_db = float(entry["db"])
	if every == Vector2.ZERO:
		stream = AudioManager.stream_for(sound_id)
		set_process(false)
		if audible:
			_start_loop()
	else:
		_next_shot = randf_range(0.0, every.y)


func _start_loop() -> void:
	play(randf() * maxf(stream.get_length() - 0.1, 0.0) if stream else 0.0)


func _process(delta: float) -> void:
	_next_shot -= delta
	if _next_shot > 0.0:
		return
	_next_shot += randf_range(every.x, every.y) if every.x > 0.0 else 1.0
	if audible:
		var jitter: float = AudioManager.SOUNDS[sound_id].get("jitter", 0.0)
		stream = AudioManager.stream_for(sound_id)
		pitch_scale = 1.0 + randf_range(-jitter, jitter)
		play()


## house.gd: a zone that isn't drawn isn't heard either. A loop stops and
## restarts (stream_paused set right after play() doesn't hold).
func set_audible(on: bool) -> void:
	audible = on
	if not _active or every != Vector2.ZERO:
		return
	if on and not playing:
		_start_loop()
	elif not on and playing:
		stop()
