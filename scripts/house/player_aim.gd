extends Node
## Pointing at another player in the house, from afar (the revolver in "La
## roulette russe", the votes in "Le vote"): a ray from the local camera,
## RANGE long, stopped by the walls, that sees a body on every rat (on
## TARGET_LAYER only: the player's own capsule walks through them, the
## usual 2.5 m interaction ray doesn't see them).
##
##     aim = PlayerAim.new(); aim.house = house; aim.camera = camera
##     aim.targetable = func(peer_id): return true   # optional
##     add_child(aim)
##     aim.target()   # the peer aimed at, -1 = nobody
##
## Rats appearing later (late joiners) get their body on the next frame.

const TARGET_GROUP := "player_target"
const TARGET_LAYER := 2
const RANGE := 12.0

## Set before add_child().
var house: Node3D
var camera: Camera3D
## peer_id -> bool: who may be aimed at now (bodies off for the others).
var targetable: Callable
## How far it reaches (m): RANGE, or less ("La patate chaude": hand to hand).
var reach := RANGE

var ray: RayCast3D


func _ready() -> void:
	ray = RayCast3D.new()
	ray.name = "AimRay"
	ray.target_position = Vector3(0, 0, -reach)
	ray.collision_mask = 1 | TARGET_LAYER
	camera.add_child(ray)


func _process(_delta: float) -> void:
	if house == null or house.avatars == null:
		return
	for peer_id in house.avatars.avatars:
		var rat: Node3D = house.avatars.avatars[peer_id]
		var body: StaticBody3D = rat.get_node_or_null("AimBody")
		if body == null:
			body = StaticBody3D.new()
			body.name = "AimBody"
			body.collision_layer = TARGET_LAYER
			body.collision_mask = 0
			body.add_to_group(TARGET_GROUP)
			body.set_meta("peer_id", peer_id)
			var shape := CollisionShape3D.new()
			var capsule := CapsuleShape3D.new()
			capsule.radius = 0.35
			capsule.height = 1.7
			shape.shape = capsule
			shape.position = Vector3(0, 0.85, 0)
			body.add_child(shape)
			rat.add_child(body)
		var off: bool = targetable.is_valid() and not targetable.call(peer_id)
		var shape_node: CollisionShape3D = body.get_child(0)
		if shape_node.disabled != off:
			shape_node.disabled = off


## The player aimed at (-1: nobody, or not targetable).
func target() -> int:
	if ray == null or not ray.is_colliding() or (house and house.shove.is_down(multiplayer.get_unique_id())):
		return -1
	var hit: Object = ray.get_collider()
	if hit is Node and hit.is_in_group(TARGET_GROUP):
		var peer_id: int = hit.get_meta("peer_id")
		if peer_id != multiplayer.get_unique_id() and (not targetable.is_valid() or targetable.call(peer_id)):
			return peer_id
	return -1
