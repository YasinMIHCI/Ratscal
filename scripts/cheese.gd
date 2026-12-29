extends Node3D
## Throwing cheese (2026-12-29): the rats' answer to a bad line. T or right
## click throws a lump; it bounces nothing, splats on walls and on rats, and
## on the screen of whoever takes it in the face. Something to do while
## waiting, and a way to answer back — it never changes a score or a state.
##
## In the shared house (house.gd adds one, name "Cheese"): networked.
##   thrower -> _rpc_throw_up(origin, velocity) (reliable, call_local)
##   host    checks (known player, COOLDOWN, finite, speed, thrown from where
##           that player stands) -> _rpc_throw_down(id, thrower, ...) to all
##   everyone flies the same lump (same gravity, same walls); the HOST alone
##           decides who it hits, from the positions it knows (its player, the
##           others' rats) -> _rpc_hit(id, victim) to all.
## Elsewhere (alone in a room: the lobby, "Les deux boutons"...) a local one
## is made on the first throw: same thing, nobody else sees it.
##
## player_look.gd calls throw_from().

const DecorKit := preload("res://scripts/decor/decor_kit.gd")

const COOLDOWN := 0.9
const SPEED := 12.5
const LIFT := 1.6  # added upward speed (m/s)
const GRAVITY := 9.8
const LIFETIME := 4.0
const MAX_SPLATS := 24
const SPLAT_SECONDS := 14.0
## A player's body for a hit: a standing capsule.
const BODY_RADIUS := 0.42
const BODY_HEIGHT := 1.8
## The splat on the victim's screen: at most this often.
const SCREEN_SECONDS := 4.0
const MAX_ORIGIN_DISTANCE := 3.0
const COLOR := Color(0.93, 0.68, 0.13)

## Set before add_child(): the shared house, or null (local only).
var house: Node3D
## Counters (tests).
var stats := {"thrown": 0, "refused": 0, "hits": 0, "walls": 0}

var _lumps: Dictionary = {}  # id -> {"node", "pos", "vel", "age", "thrower"}
var _splats: Array[Node3D] = []
var _next_id := 1
var _last_throw_ms: Dictionary = {}  # peer -> ms (server)
var _my_last_ms := -10000
var _my_screen_ms := -100000


func _ready() -> void:
	name = "Cheese"
	add_to_group("cheese")


## The cheese thrower of the current scene (made on the spot outside the house).
static func find(from: Node) -> Node3D:
	var found := from.get_tree().get_first_node_in_group("cheese")
	if found:
		return found
	var node := Node3D.new()
	node.set_script(load("res://scripts/cheese.gd"))
	from.get_tree().current_scene.add_child(node)
	return node


## `camera`: the thrower's eyes. False while the arm rests.
func throw_from(camera: Camera3D) -> bool:
	var now := Time.get_ticks_msec()
	if now - _my_last_ms < COOLDOWN * 1000.0:
		return false
	_my_last_ms = now
	var forward := -camera.global_transform.basis.z
	var origin := camera.global_position + forward * 0.35 + camera.global_transform.basis.x * 0.16 + Vector3(0, -0.12, 0)
	origin = _clear_of_walls(camera.global_position, origin)
	var velocity := forward * SPEED + Vector3(0, LIFT, 0)
	AudioManager.play("juice_throw")
	if house == null:
		_launch(_next_id, multiplayer.get_unique_id(), origin, velocity)
		_next_id += 1
	else:
		_rpc_throw_up.rpc_id(1, origin, velocity)
	return true


# =======================================================================
# Network (the house only)
# =======================================================================

@rpc("any_peer", "call_local", "reliable")
func _rpc_throw_up(origin: Vector3, velocity: Vector3) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender == 0:
		sender = 1
	var now := Time.get_ticks_msec()
	var at := _player_position(sender)
	if not NetworkManager.players.has(sender) or not origin.is_finite() or not velocity.is_finite() \
			or velocity.length() > SPEED + LIFT + 0.5 or at == Vector3.INF \
			or origin.distance_to(at + Vector3(0, 1.4, 0)) > MAX_ORIGIN_DISTANCE \
			or now - int(_last_throw_ms.get(sender, -10000)) < COOLDOWN * 700.0:
		stats["refused"] += 1
		return
	_last_throw_ms[sender] = now
	_rpc_throw_down.rpc(_next_id, sender, _clear_of_walls(at + Vector3(0, 1.5, 0), origin), velocity)
	_next_id += 1


## Where a lump thrown from `eye` really starts: on my side of whatever stands
## before `origin` (nose against a shut door, it came out in the hall).
func _clear_of_walls(eye: Vector3, origin: Vector3) -> Vector3:
	var hit := _wall_between(eye, origin)
	return origin if hit.is_empty() else hit["position"] + hit["normal"] * 0.05


func _wall_between(from: Vector3, to: Vector3) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(from, to, 1)
	query.exclude = _players_rids()
	return get_world_3d().direct_space_state.intersect_ray(query)


@rpc("authority", "call_local", "reliable")
func _rpc_throw_down(id: int, thrower: int, origin: Vector3, velocity: Vector3) -> void:
	_launch(id, thrower, origin, velocity)
	if thrower != multiplayer.get_unique_id() and _seen(origin):
		AudioManager.play_at("juice_throw", origin, self, 0.0, 14.0)


@rpc("authority", "call_local", "reliable")
func _rpc_hit(id: int, victim: int) -> void:
	var lump: Dictionary = _lumps.get(id, {})
	var from: Vector3 = lump.get("vel", Vector3.FORWARD)
	_remove(id)
	stats["hits"] += 1
	if victim == multiplayer.get_unique_id():
		var now := Time.get_ticks_msec()
		if now - _my_screen_ms >= SCREEN_SECONDS * 1000.0:
			_my_screen_ms = now
			Juice.splat(COLOR)
		else:
			AudioManager.play("juice_splat", -6.0)
			Juice.shake(0.2)
		return
	var rat: Node3D = house.avatars.avatars.get(victim) if house and house.avatars else null
	if rat and is_instance_valid(rat):
		rat.take_cheese(from)
		if rat.visible:
			AudioManager.play_at("juice_splat", rat.global_position + Vector3(0, 1.4, 0), self, 0.0, 16.0)


# =======================================================================
# Flight
# =======================================================================

func _launch(id: int, thrower: int, origin: Vector3, velocity: Vector3) -> void:
	stats["thrown"] += 1
	var node := Node3D.new()
	add_child(node)
	node.global_position = origin
	DecorKit.merged(node, [
		[DecorKit.sphere(0.075, 8), DecorKit.xf(Vector3.ZERO)],
		[DecorKit.box(Vector3(0.12, 0.1, 0.1)), DecorKit.xf(Vector3(0.01, 0.01, 0), Vector3(0.4, 0.3, 0.2))],
	], DecorKit.plain(COLOR, 0.6), "Lump")
	_layer(node, origin)
	_lumps[id] = {"node": node, "pos": origin, "vel": velocity, "age": 0.0, "thrower": thrower}


func _physics_process(delta: float) -> void:
	for id in _lumps.keys():
		_fly(id, delta)


func _fly(id: int, delta: float) -> void:
	var lump: Dictionary = _lumps[id]
	lump["age"] += delta
	var from: Vector3 = lump["pos"]
	lump["vel"] += Vector3(0, -GRAVITY * delta, 0)
	var to: Vector3 = from + lump["vel"] * delta
	var hit := _wall_between(from, to)
	if not hit.is_empty():
		to = hit["position"]
	if house and multiplayer.is_server():
		var victim := _hit_player(from, to, int(lump["thrower"]))
		if victim != 0:
			GameManager.add_stat(int(lump["thrower"]), "splats_given")
			GameManager.add_stat(victim, "splats_taken")
			_rpc_hit.rpc(id, victim)
			return
	if not hit.is_empty():
		stats["walls"] += 1
		_splat_at(hit["position"], hit["normal"])
		if _seen(hit["position"]):
			AudioManager.play_at("juice_splat", hit["position"], self, -6.0, 14.0)
		_remove(id)
		return
	lump["pos"] = to
	var node: Node3D = lump["node"]
	node.global_position = to
	node.rotate_x(delta * 11.0)
	node.rotate_z(delta * 7.0)
	_layer(node, to)
	if lump["age"] > LIFETIME:
		_remove(id)


func _remove(id: int) -> void:
	if _lumps.has(id):
		_lumps[id]["node"].queue_free()
		_lumps.erase(id)


## Host: whose body the lump crosses on this step (0 = nobody).
func _hit_player(from: Vector3, to: Vector3, thrower: int) -> int:
	for peer_id in NetworkManager.players:
		if peer_id == thrower:
			continue
		var at := _player_position(peer_id)
		if at != Vector3.INF and segment_hits_body(from, to, at) \
				and _wall_between(from, at + Vector3(0, clampf(from.y - at.y, 0.3, BODY_HEIGHT), 0)).is_empty():
			return peer_id  # and not through a door they stand behind
	return 0


## Does the step from -> to come within a body standing at `feet`? (pure)
static func segment_hits_body(from: Vector3, to: Vector3, feet: Vector3) -> bool:
	var a := feet + Vector3(0, BODY_RADIUS, 0)
	var b := feet + Vector3(0, BODY_HEIGHT - BODY_RADIUS, 0)
	var closest := Geometry3D.get_closest_points_between_segments(from, to, a, b)
	return closest[0].distance_to(closest[1]) <= BODY_RADIUS


func _player_position(peer_id: int) -> Vector3:
	if peer_id == multiplayer.get_unique_id():
		return house.local_player.global_position if house and is_instance_valid(house.local_player) else Vector3.INF
	var rat: Node3D = house.avatars.avatars.get(peer_id) if house and house.avatars else null
	return rat.global_position if rat and is_instance_valid(rat) else Vector3.INF


func _players_rids() -> Array[RID]:
	var out: Array[RID] = []
	for body in get_tree().get_nodes_in_group("local_player"):
		out.append(body.get_rid())
	return out


# =======================================================================
# Splats on the walls
# =======================================================================

func _splat_at(pos: Vector3, normal: Vector3) -> void:
	var node := Node3D.new()
	add_child(node)
	var up := Vector3.UP if absf(normal.y) < 0.9 else Vector3.RIGHT
	node.global_transform = Transform3D(Basis.looking_at(-normal, up), pos + normal * 0.004)
	node.rotate_object_local(Vector3.FORWARD, randf() * TAU)
	var flat := Vector3(1, 1, 0.12)
	var parts := [[DecorKit.sphere(0.11, 10), DecorKit.xf(Vector3.ZERO, Vector3.ZERO, flat)]]
	for i in 6:
		var a := TAU * i / 6.0 + (i % 2) * 0.35
		parts.append([DecorKit.sphere(0.05 if i % 2 == 0 else 0.032, 8),
			DecorKit.xf(Vector3(cos(a), sin(a), 0) * (0.12 if i % 2 == 0 else 0.17), Vector3.ZERO, flat)])
	DecorKit.merged(node, parts, DecorKit.plain(COLOR, 0.6), "Splat")
	_layer(node, pos + normal * 0.1)
	var size := randf_range(0.8, 1.35)
	node.scale = Vector3.ONE * size * 0.3
	var tween := node.create_tween()
	tween.tween_property(node, "scale", Vector3.ONE * size, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_interval(SPLAT_SECONDS)
	tween.tween_property(node, "scale", Vector3.ONE * 0.01, 0.6)
	tween.tween_callback(node.queue_free)
	_splats.append(node)
	_splats = _splats.filter(func(s): return is_instance_valid(s) and not s.is_queued_for_deletion())
	while _splats.size() > MAX_SPLATS:
		_splats.pop_front().queue_free()


## Lit by (and drawn with) the zone it's in, like everything that moves.
func _layer(node: Node3D, pos: Vector3) -> void:
	if house == null:
		return
	var zone: int = house.zone_at(pos)
	house.assign_zone(node, maxi(zone, 0))
	node.visible = zone >= 0 and house.is_zone_visible(zone)


func _seen(pos: Vector3) -> bool:
	return house == null or house.is_zone_visible(maxi(house.zone_at(pos), 0))
