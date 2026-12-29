extends Node
## Players see each other in the house: every OTHER player is a standing
## rat (rat_avatar.gd); the local player stays first-person and has none.
## Child of house.gd.
##
## Positions are cosmetic (they never count for a score or a door), so each
## peer is the authority on its OWN pose; the host only relays, like the
## voice (VoiceChannel):
##   every peer  SEND_HZ times a second (and only while it moves, plus a
##               keep-alive): _rpc_pose_up(packet) to the host (unreliable;
##               call_local: the host's own pose takes the same path)
##   host        checks the packet (known player, right size, finite, inside
##               the house) -> _rpc_pose_down(sender, packet) to every other
##               peer (unreliable), and shows it itself
##   receivers   the sender's rat buffers the snapshots and interpolates
##               ~INTERP_DELAY behind (rat_avatar.gd).
##
## Packet (PACKET_SIZE = 33 bytes, far under EOS P2P's 1170): u32 seq,
## u32 sender time (ms), 3 x f32 position, f32 body yaw, f32 head pitch,
## f32 horizontal speed (walk / idle animation), u8 flags (the emote:
## low 4 bits = dance 1..4, high 4 bits = a counter, see rat_avatar.gd).

signal pose_received(peer_id: int)

const RatAvatar := preload("res://scripts/house/rat_avatar.gd")

const SEND_HZ := 20.0
const KEEPALIVE_SECONDS := 0.5  # resend an unchanged pose this often
const PACKET_SIZE := 33
const BOUNDS := Vector3(12.0, 5.0, 12.0)  # |x|, |y|, |z| a pose may have

## Set by house.gd before add_child().
var house: Node3D
var avatars: Dictionary = {}  # peer_id -> rat_avatar.gd
## Counters (tests): tx = packets sent, rx = poses applied here, relayed /
## rejected = host side.
var stats := {"tx": 0, "rx": 0, "relayed": 0, "rejected": 0}

var _seq := 0
var _send_timer := 0.0
var _since_sent := 0.0
var _last_sent := PackedByteArray()
var _last_pos := Vector3.INF
var _last_pos_ms := 0


func _ready() -> void:
	NetworkManager.player_list_changed.connect(_sync_roster)
	multiplayer.peer_disconnected.connect(func(_id): _sync_roster.call_deferred())
	_sync_roster()


## One rat per other player in NetworkManager.players.
func _sync_roster() -> void:
	var me := multiplayer.get_unique_id()
	for peer_id in NetworkManager.players:
		if peer_id == me or avatars.has(peer_id):
			continue
		var rat: Node3D = RatAvatar.new()  # script set before add_child (CLAUDE.md §5)
		rat.name = "Rat%d" % peer_id
		rat.peer_id = peer_id
		rat.house = house
		rat.dress_as(peer_id)
		rat.display_name = str(NetworkManager.players[peer_id].get("name", "Joueur %d" % peer_id))
		rat.transform = house.spawn_transform(int(NetworkManager.players[peer_id].get("room", 1)))
		add_child(rat)
		avatars[peer_id] = rat
	for peer_id in avatars.keys():
		if not NetworkManager.players.has(peer_id) or peer_id == me:
			avatars[peer_id].queue_free()
			avatars.erase(peer_id)


func refresh_visibility() -> void:
	for rat in avatars.values():
		rat.refresh_zone(true)


# =======================================================================
# Sending my pose
# =======================================================================

func _physics_process(delta: float) -> void:
	var player: Node3D = house.local_player
	if player == null or not _has_session():
		return
	_send_timer -= delta
	_since_sent += delta
	if _send_timer > 0.0:
		return
	_send_timer += 1.0 / SEND_HZ
	if _send_timer < 0.0:
		_send_timer = 0.0
	# Speed from the actual displacement (whatever moved the player), for
	# the walk / idle animation; a teleport (spawn) isn't a sprint.
	var pos: Vector3 = player.global_position
	var now := Time.get_ticks_msec()
	var speed := 0.0
	if _last_pos != Vector3.INF and now > _last_pos_ms:
		speed = Vector2(pos.x - _last_pos.x, pos.z - _last_pos.z).length() / ((now - _last_pos_ms) / 1000.0)
		if speed > 12.0:
			speed = 0.0
	_last_pos = pos
	_last_pos_ms = now
	var head: Node3D = player.get_node_or_null("Head")
	var packet := encode_pose(_seq, now, pos, player.rotation.y,
		head.rotation.x if head else 0.0, speed, house.emote_flags(speed))
	# Unchanged pose (standing still): only a keep-alive now and then.
	if packet.slice(8) == _last_sent.slice(8) and _since_sent < KEEPALIVE_SECONDS:
		return
	_last_sent = packet
	_since_sent = 0.0
	_seq += 1
	stats["tx"] += 1
	_rpc_pose_up.rpc_id(1, packet)


static func encode_pose(seq: int, time_ms: int, pos: Vector3, yaw: float, pitch: float, speed: float, flags := 0) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(PACKET_SIZE)
	b.encode_u32(0, seq & 0xFFFFFFFF)
	b.encode_u32(4, time_ms & 0xFFFFFFFF)
	b.encode_float(8, pos.x)
	b.encode_float(12, pos.y)
	b.encode_float(16, pos.z)
	b.encode_float(20, wrapf(yaw, -PI, PI))
	b.encode_float(24, pitch)
	b.encode_float(28, speed)
	b.encode_u8(32, flags & 0xFF)
	return b


## {} when the packet is malformed.
static func decode_pose(b: PackedByteArray) -> Dictionary:
	if b.size() != PACKET_SIZE:
		return {}
	var pose := {
		"seq": b.decode_u32(0),
		"time": b.decode_u32(4),
		"pos": Vector3(b.decode_float(8), b.decode_float(12), b.decode_float(16)),
		"yaw": b.decode_float(20),
		"pitch": b.decode_float(24),
		"speed": b.decode_float(28),
		"flags": b.decode_u8(32),
	}
	var p: Vector3 = pose["pos"]
	for v in [p.x, p.y, p.z, pose["yaw"], pose["pitch"], pose["speed"]]:
		if is_nan(v) or is_inf(v):
			return {}
	if absf(p.x) > BOUNDS.x or absf(p.y) > BOUNDS.y or absf(p.z) > BOUNDS.z:
		return {}
	return pose


# =======================================================================
# Host relay, receiving
# =======================================================================

@rpc("any_peer", "call_local", "unreliable")
func _rpc_pose_up(packet: PackedByteArray) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender == 0:
		sender = 1
	if not NetworkManager.players.has(sender) or decode_pose(packet).is_empty():
		stats["rejected"] += 1
		return
	for peer_id in multiplayer.get_peers():
		if peer_id != sender:
			_rpc_pose_down.rpc_id(peer_id, sender, packet)
			stats["relayed"] += 1
	if sender != 1:
		_apply(sender, packet)


@rpc("authority", "call_remote", "unreliable")
func _rpc_pose_down(peer_id: int, packet: PackedByteArray) -> void:
	_apply(peer_id, packet)


func _apply(peer_id: int, packet: PackedByteArray) -> void:
	var rat: Node3D = avatars.get(peer_id)
	var pose := decode_pose(packet)
	if rat == null or pose.is_empty():
		return
	rat.push_snapshot(pose)
	stats["rx"] += 1
	pose_received.emit(peer_id)


func _has_session() -> bool:
	var peer := multiplayer.multiplayer_peer
	return peer != null and not (peer is OfflineMultiplayerPeer) \
		and peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED
