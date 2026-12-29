extends MultiplayerPeerExtension
## Wraps the real MultiplayerPeer (EOS P2P in the game, ENet in the dev
## tests) and splits every packet too big for EOS into numbered pieces,
## put back together on the other side before SceneMultiplayer sees them.
##
## Why (found in the host's log of a real 4-player match, 2026-10-19):
## EOS P2P refuses any packet over 1170 bytes and GD-EOS does NOT split them:
## "Failed to send packet. Packet size exceeds limits." — the packet is just
## LOST, reliable or not. GameManager's state carries the match history, so
## after a few rounds its broadcast no longer fit: the clients stopped
## receiving the match state (stale scoreboards, and the final results only
## ever reached the host). Any mini-game state with enough players could hit
## the same wall. Fixed here, once, for every RPC.
##
## Wire format, first byte of every packet:
##   WHOLE  [0][payload]                                    -> as is
##   PIECE  [1][msg u32][index u16][count u16][part]         -> reassembled
## Pieces always go RELIABLE (all of them must arrive) on the packet's own
## channel; they're stored by index, so even an unordered transport puts
## them back right. Small packets (voice, poses) only pay one byte.
##
## Usage: multiplayer.multiplayer_peer = FragmentingPeer.new(eos_peer)
## (NetworkManager.use_peer() does it).

## Bytes per wire packet, header included: under EOS's 1170 with room for
## GD-EOS's own framing.
const MAX_WIRE := 1100
const WHOLE := 0
const PIECE := 1
const PIECE_HEADER := 9

var inner: MultiplayerPeer
## Counters (tests): messages split / reassembled, wire pieces sent.
var stats := {"split": 0, "joined": 0, "pieces": 0}

var _queue: Array = []  # [{data, peer, channel, mode}], ready for SceneMultiplayer
var _partial: Dictionary = {}  # Vector2i(peer, msg) -> {count, parts, received, channel, mode}
var _next_msg := 0
var _target := 0
var _mode := TRANSFER_MODE_RELIABLE
var _channel := 0


func _init(wrapped: MultiplayerPeer) -> void:
	inner = wrapped
	inner.peer_connected.connect(func(id: int): peer_connected.emit(id))
	inner.peer_disconnected.connect(_on_inner_peer_disconnected)


func _on_inner_peer_disconnected(id: int) -> void:
	for key in _partial.keys():
		if key.x == id:
			_partial.erase(key)
	peer_disconnected.emit(id)


# =======================================================================
# Sending
# =======================================================================

func _put_packet_script(buffer: PackedByteArray) -> Error:
	if buffer.size() + 1 <= MAX_WIRE:
		var out := PackedByteArray([WHOLE])
		out.append_array(buffer)
		return _send(out, _mode)
	var body := MAX_WIRE - PIECE_HEADER
	var count := ceili(buffer.size() / float(body))
	if count > 0xFFFF:
		return ERR_OUT_OF_MEMORY
	var msg := _next_msg
	_next_msg = (_next_msg + 1) & 0xFFFFFFFF
	for i in count:
		var piece := PackedByteArray()
		piece.resize(PIECE_HEADER)
		piece[0] = PIECE
		piece.encode_u32(1, msg)
		piece.encode_u16(5, i)
		piece.encode_u16(7, count)
		piece.append_array(buffer.slice(i * body, (i + 1) * body))
		var err := _send(piece, TRANSFER_MODE_RELIABLE)
		if err != OK:
			return err
		stats["pieces"] += 1
	stats["split"] += 1
	return OK


func _send(bytes: PackedByteArray, mode: TransferMode) -> Error:
	inner.transfer_mode = mode
	inner.transfer_channel = _channel
	inner.set_target_peer(_target)
	return inner.put_packet(bytes)


# =======================================================================
# Receiving
# =======================================================================

func _poll() -> void:
	inner.poll()
	while inner.get_available_packet_count() > 0:
		# peer / channel / mode describe the NEXT packet: read them first.
		var peer := inner.get_packet_peer()
		var channel := inner.get_packet_channel()
		var mode := inner.get_packet_mode()
		_receive(peer, channel, mode, inner.get_packet())


func _receive(peer: int, channel: int, mode: TransferMode, data: PackedByteArray) -> void:
	if data.is_empty():
		return
	if data[0] == WHOLE:
		_queue.append({"data": data.slice(1), "peer": peer, "channel": channel, "mode": mode})
		return
	if data[0] != PIECE or data.size() < PIECE_HEADER:
		return
	var msg := data.decode_u32(1)
	var index := data.decode_u16(5)
	var count := data.decode_u16(7)
	var key := Vector2i(peer, msg)
	if not _partial.has(key):
		var parts := []
		parts.resize(count)
		_partial[key] = {"count": count, "parts": parts, "received": 0, "channel": channel}
	var entry: Dictionary = _partial[key]
	if index >= entry["count"] or entry["parts"][index] != null:
		return
	entry["parts"][index] = data.slice(PIECE_HEADER)
	entry["received"] += 1
	if entry["received"] < entry["count"]:
		return
	var whole := PackedByteArray()
	for part in entry["parts"]:
		whole.append_array(part)
	_partial.erase(key)
	stats["joined"] += 1
	_queue.append({"data": whole, "peer": peer, "channel": entry["channel"], "mode": TRANSFER_MODE_RELIABLE})


func _get_available_packet_count() -> int:
	return _queue.size()


func _get_packet_script() -> PackedByteArray:
	return _queue.pop_front()["data"] if not _queue.is_empty() else PackedByteArray()


func _get_packet_peer() -> int:
	return _queue[0]["peer"] if not _queue.is_empty() else 0


func _get_packet_channel() -> int:
	return _queue[0]["channel"] if not _queue.is_empty() else 0


func _get_packet_mode() -> TransferMode:
	return _queue[0]["mode"] if not _queue.is_empty() else TRANSFER_MODE_RELIABLE


# =======================================================================
# Everything else: the wrapped peer's
# =======================================================================

func _get_max_packet_size() -> int:
	return (MAX_WIRE - PIECE_HEADER) * 0xFFFF


func _set_transfer_mode(mode: TransferMode) -> void:
	_mode = mode


func _get_transfer_mode() -> TransferMode:
	return _mode


func _set_transfer_channel(channel: int) -> void:
	_channel = channel


func _get_transfer_channel() -> int:
	return _channel


func _set_target_peer(peer: int) -> void:
	_target = peer


func _get_unique_id() -> int:
	return inner.get_unique_id()


func _is_server() -> bool:
	return inner.get_unique_id() == TARGET_PEER_SERVER


func _is_server_relay_supported() -> bool:
	return inner.is_server_relay_supported()


func _get_connection_status() -> ConnectionStatus:
	return inner.get_connection_status()


func _close() -> void:
	inner.close()
	_queue.clear()
	_partial.clear()


func _disconnect_peer(peer: int, force: bool) -> void:
	inner.disconnect_peer(peer, force)


func _set_refuse_new_connections(enable: bool) -> void:
	inner.refuse_new_connections = enable


func _is_refusing_new_connections() -> bool:
	return inner.refuse_new_connections
