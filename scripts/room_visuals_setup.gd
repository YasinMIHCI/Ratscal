extends Node3D
## Attach this to the ROOT node of room.tscn.
##
## Builds the whole room in code from the shared decor kit
## (scripts/decor/): the room shell, the standard furnished room
## (decor_layout.gd) + the lounge corner (sofa, coffee table...), the
## environment and the screen grain/vignette. The scene file itself only
## holds the Player (player_look.gd) -> Head -> Camera3D.

const DecorKit := preload("res://scripts/decor/decor_kit.gd")
const DecorLayout := preload("res://scripts/decor/decor_layout.gd")

const SPAWN := Vector3(0, 0, 1.6)

var _player: CharacterBody3D
var _player_collision: CollisionShape3D
var _head: Node3D
var _camera: Camera3D


func _ready() -> void:
	if not _gather_nodes():
		push_error("[RoomSetup] ABORTED — one or more expected child nodes are missing.")
		return

	DecorKit.build_room_shell(self)
	DecorLayout.furnish_standard_room(self)
	DecorLayout.furnish_lounge(self)
	DecorKit.add_environment(self)
	DecorKit.add_screen_fx(self)
	_setup_player_collision()
	_setup_player_transform()

	print("[RoomSetup] Finished.")


func _gather_nodes() -> bool:
	_player = get_node_or_null("Player")
	_player_collision = get_node_or_null("Player/PlayerCollision")
	_head = get_node_or_null("Player/Head")
	_camera = get_node_or_null("Player/Head/Camera3D")

	var all_found := true
	var expected := {
		"Player": _player, "Player/PlayerCollision": _player_collision,
		"Player/Head": _head, "Player/Head/Camera3D": _camera,
	}
	for path in expected:
		if expected[path] == null:
			push_error("[RoomSetup] Missing expected child node: '%s'" % path)
			all_found = false
	return all_found


func _setup_player_collision() -> void:
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.3
	capsule.height = 1.8
	_player_collision.shape = capsule
	_player_collision.position = Vector3(0, 0.9, 0)


func _setup_player_transform() -> void:
	_player.position = SPAWN
	_player.rotation = Vector3.ZERO
	_player.scale = Vector3.ONE
	_head.position = Vector3(0, 1.6, 0)
	_head.rotation = Vector3.ZERO
	_camera.position = Vector3.ZERO
	_camera.rotation = Vector3.ZERO
	_camera.current = true
	_camera.fov = 75.0
