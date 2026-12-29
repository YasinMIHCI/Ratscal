extends Node3D
## One room's door (built by DecorProps.door(), which attaches this script):
## the leaf turns on its hinge, its collision (an AnimatableBody3D in the
## "interactable_door" group) turns with it.
##
## player_look.gd handles doors itself, like the phone (base gameplay):
## it asks get_prompt() and calls interact(). Outside the shared house
## (room.tscn, the single-room mini-games) `controller` is null and the door
## is simply locked. In the house, `controller` is house_doors.gd, which
## owns the server-synced open/closed state: interact() only ASKS it, and
## the door opens when the server's broadcast says so (set_open()).

const OPEN_ANGLE := -1.62  # radians, swings into the room (~93°)
const OPEN_SECONDS := 0.9
const SLAM_SECONDS := 0.18

## 1..8 in the house (NetworkManager.players[id]["room"]); 0 elsewhere.
var room_number := 0
## house_doors.gd in the house, null elsewhere.
var controller: Node
## Set by DecorProps.door(): the node the leaf turns around, and the leaf's
## collision body.
var hinge: Node3D
var leaf_body: AnimatableBody3D
var light_leak: Node3D

var _open := false
var _tween: Tween


func is_open() -> bool:
	return _open


## From the server's broadcast (house_doors.gd), or directly offline.
func set_open(open: bool, animate := true) -> void:
	if open == _open:
		return
	_open = open
	if _tween:
		_tween.kill()
	var angle := OPEN_ANGLE if open else 0.0
	if light_leak:
		light_leak.visible = not open
	if animate and not open and is_inside_tree():
		if _audible():
			AudioManager.play_at("door_shut", leaf_body.global_position if leaf_body else global_position, self)
		_open = true  # slam() shuts it
		slam(SLAM_SECONDS)
	elif animate and is_inside_tree():
		_tween = create_tween()
		_tween.tween_property(hinge, "rotation:y", angle, OPEN_SECONDS) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		if _audible():
			AudioManager.play_at("door_open", hinge.global_position, self)
			AudioManager.play_at("door_creak", hinge.global_position, self)
	else:
		hinge.rotation.y = angle


## Opening sounds follow what the player can SEE (owner's rule for the
## house: you know what you see): the house decides; outside it, always.
func _audible() -> bool:
	return controller == null or controller.is_audible(self)


## "" = nothing to say (an open door).
func get_prompt() -> String:
	if controller:
		return controller.prompt_for(self)
	return "Porte fermée à clé"


func interact() -> void:
	if controller:
		controller.interact_with(self)
	else:
		rattle()


## Shut with a bang in `seconds`, a little rebound: the intro cinematic's door
## (local, no controller), and set_open(false) in the only game where a door
## shuts again ("Casse du fromage", house_doors.gd `closable`).
func slam(seconds := 0.14) -> void:
	_open = false
	if light_leak:
		light_leak.visible = true
	if _tween:
		_tween.kill()
	if not is_inside_tree():
		hinge.rotation.y = 0.0
		return
	_tween = create_tween()
	_tween.tween_property(hinge, "rotation:y", 0.0, seconds).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_tween.tween_property(hinge, "rotation:y", -0.06, 0.07).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_tween.tween_property(hinge, "rotation:y", 0.0, 0.1).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)


## Local-only "it's locked" feedback: the leaf jolts against its frame.
func rattle() -> void:
	if _open or not is_inside_tree():
		return
	if _tween:
		_tween.kill()
	hinge.rotation.y = 0.0
	AudioManager.play_at("door_locked", leaf_body.global_position if leaf_body else global_position, self)
	_tween = create_tween()
	for i in 3:
		_tween.tween_property(hinge, "rotation:y", -0.025, 0.05)
		_tween.tween_property(hinge, "rotation:y", 0.0, 0.06)
