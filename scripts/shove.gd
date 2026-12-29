extends Node3D
## Pushing the others over (2026-12-29, owner: "je veux qu'on puisse aussi
## pousser les autres avec une animation bien goofy, on est alors à terre un
## court instant"). C fires a boxing glove on a spring (spring_glove.gd): the
## rat in front does a backflip, lies on its back with its legs running in
## the air and stars around its head, then hops back on its feet. The victim
## watches itself fly (third person, house.gd).
##
## In the shared house (house.gd adds one, name "Shove"), networked:
##   pusher -> _rpc_push_up(victim or 0) (reliable, call_local)
##   host    decides, from the positions it knows (why_not()) ->
##           _rpc_push_down(pusher, victim or 0, direction) to all
##   the victim's own game moves its player (player_look.knock_down()): each
##   peer stays the authority on its own position, as everywhere.
##
## Never points by itself. What keeps it fair:
##   - nobody is pushed twice in a row: SAFE_SECONDS on one's feet first;
##   - a pusher waits COOLDOWN after a hit (WHIFF_COOLDOWN after a miss);
##   - `filter` (host): each mini-game says who may push whom — the seated
##     ("Les chaises musicales"), the gun's holder ("La roulette russe") and
##     those already out are left alone.

const DecorKit := preload("res://scripts/decor/decor_kit.gd")
const SpringGlove := preload("res://scripts/house/spring_glove.gd")

const REACH := 2.0  # m between the two rats
const LAG_MARGIN := 1.0  # what the host lets pass on top (poses are ~0.15 s old)
const HALF_ANGLE := 0.85  # rad: how far from straight ahead
const COOLDOWN := 3.5
const WHIFF_COOLDOWN := 0.9
const FLIGHT_SECONDS := 0.55
const DOWN_SECONDS := 1.7  # flight + on the ground + getting up
const SAFE_SECONDS := 3.0
const KNOCK_SPEED := 4.6  # m/s during the flight (~2.5 m)
const WORDS := ["BOING !", "PAF !", "BONK !", "HOP LÀ !", "POUSSE-TOI !", "DÉGAGE !"]

signal shoved(pusher: int, victim: int)  # on every peer

## Set by house.gd before add_child().
var house: Node3D
## Host: (pusher, victim) -> bool, set by the mini-game; none = everybody.
var filter: Callable
## False = no pushing at all in this mini-game.
var allowed := true
## Me only, on my side (somebody on the crate in "Vérité ou arnaque").
var mine_allowed := true
var stats := {"pushes": 0, "whiffs": 0, "refused": 0}

var _ready_at_ms: Dictionary = {}  # peer -> ms: may push again (host)
var _down_at_ms: Dictionary = {}  # peer -> ms of the last fall (every peer)
var _my_ready_ms := 0
var _my_glove: Node3D


func _ready() -> void:
	name = "Shove"


## My key: whoever stands in front of me, or thin air. False = still resting.
func push() -> bool:
	var player: Node3D = house.local_player
	var now := Time.get_ticks_msec()
	if not allowed or not mine_allowed or player == null or now < _my_ready_ms or is_down(multiplayer.get_unique_id()):
		return false
	_my_ready_ms = now + int(WHIFF_COOLDOWN * 1000.0)
	_rpc_push_up.rpc_id(1, target())
	return true


## The rat I'd push now (0 = nobody in front of me).
func target() -> int:
	var player: Node3D = house.local_player
	if player == null or not allowed or house.avatars == null:
		return 0
	var best := 0
	var best_score := INF
	for peer_id in house.avatars.avatars:
		var rat: Node3D = house.avatars.avatars[peer_id]
		if not rat.visible or rat.dead or is_down(peer_id):
			continue
		var to := rat.global_position - player.global_position
		to.y = 0.0
		var angle := (-player.global_transform.basis.z).angle_to(to) if to.length() > 0.05 else 0.0
		if to.length() > REACH or angle > HALF_ANGLE:
			continue
		if to.length() + angle < best_score:
			best_score = to.length() + angle
			best = peer_id
	return best


## Can I push now (the prompt on screen)?
func can_push() -> bool:
	return allowed and mine_allowed and Time.get_ticks_msec() >= _my_ready_ms and not is_down(multiplayer.get_unique_id())


func is_down(peer_id: int) -> bool:
	return Time.get_ticks_msec() - int(_down_at_ms.get(peer_id, -100000)) < DOWN_SECONDS * 1000.0


# =======================================================================
# Host
# =======================================================================

## "" = the push lands. `gap` = m between them, `fall_ago` = seconds since the
## victim's last fall began (pure, shove_test.gd).
static func why_not(gap: float, wall: bool, rested: bool, pusher_down: bool, fall_ago: float, wanted: bool) -> String:
	if not wanted:
		return "interdit"
	if not rested:
		return "repos"
	if pusher_down:
		return "a terre"
	if gap > REACH + LAG_MARGIN:
		return "trop loin"
	if wall:
		return "mur"
	if fall_ago < DOWN_SECONDS + SAFE_SECONDS:
		return "protege"
	return ""


@rpc("any_peer", "call_local", "reliable")
func _rpc_push_up(victim: int) -> void:
	if not multiplayer.is_server():
		return
	var pusher := multiplayer.get_remote_sender_id()
	if pusher == 0:
		pusher = 1
	srv_push(pusher, victim)


func srv_push(pusher: int, victim: int) -> void:
	var now := Time.get_ticks_msec()
	var from := feet(pusher)
	var rested := now >= int(_ready_at_ms.get(pusher, 0))
	if not NetworkManager.players.has(pusher) or from == Vector3.INF or not rested or is_down(pusher) or not allowed:
		stats["refused"] += 1
		return
	var to := feet(victim) if victim != pusher and NetworkManager.players.has(victim) else Vector3.INF
	var why := "personne"
	if to != Vector3.INF:
		var gap := Vector2(to.x - from.x, to.z - from.z).length()
		why = why_not(gap, _wall_between(from, to), rested, false,
			(now - int(_down_at_ms.get(victim, -100000))) / 1000.0,
			not filter.is_valid() or bool(filter.call(pusher, victim)))
	if why != "":
		_ready_at_ms[pusher] = now + int(WHIFF_COOLDOWN * 700.0)
		_rpc_push_down.rpc(pusher, 0, Vector3.ZERO)
		return
	_ready_at_ms[pusher] = now + int(COOLDOWN * 900.0)
	var dir := Vector3(to.x - from.x, 0, to.z - from.z)
	dir = dir.normalized() if dir.length() > 0.05 else _facing(pusher)
	GameManager.add_stat(pusher, "shoves_given")
	GameManager.add_stat(victim, "shoves_taken")
	_rpc_push_down.rpc(pusher, victim, dir)


## Host: a mini-game throws somebody over itself (no glove, nobody's push).
## `dir`'s length: how hard (1 = a push).
func srv_knock(victim: int, dir: Vector3) -> void:
	if NetworkManager.players.has(victim) and not is_down(victim):
		_rpc_push_down.rpc(0, victim, dir)


## Down for that long, whatever put it there: nobody pushes it meanwhile
## (every peer, the host's word).
func mark_down(peer_id: int, seconds: float) -> void:
	_down_at_ms[peer_id] = Time.get_ticks_msec() + int((seconds - DOWN_SECONDS) * 1000.0)


func feet(peer_id: int) -> Vector3:
	if peer_id == multiplayer.get_unique_id():
		return house.local_player.global_position if is_instance_valid(house.local_player) else Vector3.INF
	var rat: Node3D = house.avatars.avatars.get(peer_id) if house.avatars else null
	return rat.global_position if rat and is_instance_valid(rat) else Vector3.INF


func _facing(peer_id: int) -> Vector3:
	var body: Node3D = house.local_player if peer_id == multiplayer.get_unique_id() else house.avatars.avatars.get(peer_id)
	return -body.global_transform.basis.z if body else Vector3.FORWARD


func _wall_between(from: Vector3, to: Vector3) -> bool:
	var query := PhysicsRayQueryParameters3D.create(from + Vector3(0, 1.1, 0), to + Vector3(0, 1.1, 0), 1)
	var bodies: Array[RID] = []
	for body in get_tree().get_nodes_in_group("local_player"):
		bodies.append(body.get_rid())
	query.exclude = bodies
	return not get_world_3d().direct_space_state.intersect_ray(query).is_empty()


# =======================================================================
# Everyone
# =======================================================================

@rpc("authority", "call_local", "reliable")
func _rpc_push_down(pusher: int, victim: int, dir: Vector3) -> void:
	var me := multiplayer.get_unique_id()
	stats["pushes" if victim != 0 else "whiffs"] += 1
	_show_glove(pusher, victim != 0)
	if victim == 0:
		return
	_down_at_ms[victim] = Time.get_ticks_msec()
	if pusher == me:
		_my_ready_ms = Time.get_ticks_msec() + int(COOLDOWN * 1000.0)
		Juice.shake(0.3)
	if victim == me:
		house.stop_emote()
		if house.local_player.has_method("knock_down"):
			house.local_player.knock_down(dir * KNOCK_SPEED, FLIGHT_SECONDS, DOWN_SECONDS)
		house.fall_over(dir)
		Juice.flash(Color(1, 1, 1), 0.3, 0.18)
		Juice.shake(0.7)
		_play("goofy_boing", Vector3.INF)
		_play("goofy_whistle", Vector3.INF)
		_later(FLIGHT_SECONDS, func():
			Juice.shake(0.55)
			_play("goofy_thud", Vector3.INF)
			_play("goofy_birds", Vector3.INF))
	else:
		var rat: Node3D = house.avatars.avatars.get(victim)
		if rat:
			rat.tumble(dir, FLIGHT_SECONDS, DOWN_SECONDS)
			if rat.visible:
				_play("goofy_boing", rat.global_position)
				_play("goofy_whistle", rat.global_position)
				_later(FLIGHT_SECONDS, func():
					if is_instance_valid(rat) and rat.visible:
						_play("goofy_thud", rat.global_position)
						_play("goofy_squeak", rat.global_position)
						_play("goofy_birds", rat.global_position))
				_word(rat.global_position + Vector3(0, 1.9, 0))
	shoved.emit(pusher, victim)


## The boxing glove, out of my own fists or out of that rat's chest.
func _show_glove(pusher: int, hit: bool) -> void:
	if pusher == multiplayer.get_unique_id():
		if _my_glove == null:
			_my_glove = SpringGlove.new()
			_my_glove.position = Vector3(0.2, -0.3, -0.25)
			house.local_player.get_node("Head/Camera3D").add_child(_my_glove)
		house.assign_zone(_my_glove, maxi(house.local_zone(), 0))
		_my_glove.punch(1.35)
		AudioManager.play("goofy_boing" if hit else "goofy_squeak", 0.0 if hit else -4.0)
		return
	var rat: Node3D = house.avatars.avatars.get(pusher) if house.avatars else null
	if rat:
		rat.play_push()
		if rat.visible and not hit:
			_play("goofy_squeak", rat.global_position)


## A comic word where it hits.
func _word(at: Vector3) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var label := Label3D.new()
	label.text = WORDS[randi() % WORDS.size()]
	label.font = DecorKit.font("ui")
	label.font_size = 110
	label.pixel_size = 0.0034
	label.outline_size = 22
	label.outline_modulate = Color(0.1, 0.02, 0.05, 0.95)
	label.modulate = Color(1.0, 0.85, 0.25)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	add_child(label)
	label.global_position = at
	house.assign_zone(label, maxi(house.zone_at(at), 0))
	label.scale = Vector3.ONE * 0.2
	var tween := label.create_tween()
	tween.tween_property(label, "scale", Vector3.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(label, "position:y", label.position.y + 0.45, 0.9)
	tween.tween_property(label, "scale", Vector3.ONE * 0.05, 0.18)
	tween.tween_callback(label.queue_free)


func _play(id: String, at: Vector3) -> void:
	if at == Vector3.INF:
		AudioManager.play(id)
	else:
		AudioManager.play_at(id, at + Vector3(0, 0.8, 0), self, 0.0, 16.0)


## Through a tween of this node: nothing fires once the scene is gone.
func _later(seconds: float, what: Callable) -> void:
	var tween := create_tween()
	tween.tween_interval(seconds)
	tween.tween_callback(what)
