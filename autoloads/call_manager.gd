extends Node
## CallManager
##
## The single most important system in the game: it enforces the
## "one line, one call" rule. Authoritative server control.
##
## SERVER-SIDE ROSTER (_server_state) can no longer silently end up empty.
## Registration is deliberately redundant:
##   1. multiplayer.peer_connected / peer_disconnected keep it live.
##   2. start_session() re-reads multiplayer.get_peers(). It runs after
##      hosting (main.gd), automatically on a client once it connects, and
##      whenever a new scene is added under the root (e.g. main -> room).
##   3. Every roster / call request reconciles against get_peers() FIRST, so
##      a missed signal heals itself the moment anyone opens the phone.
## Opening the phone (call_ui.open() -> request_roster()) makes the server
## broadcast the fresh roster to EVERY connected peer, not only the asker.
##
## CLIENT SIDE keeps a mirror (roster_states) of every status the server has
## announced, so a UI that is created late (call_ui is built when room.tscn
## loads) can read what it missed instead of waiting for the next event.
##
## ANONYMOUS MODE ("La radio", CLAUDE.md §4e): set_anonymous({peer: room})
## on the server. From then on, every id the server sends to a client about
## a call or a line (roster, incoming call, "calling X", "connected with X",
## VoiceChannel's packets) is an ANONYMOUS id, anon_id(room) (negative,
## never a peer id), and every id a client sends (request_call) is read as
## one. The table never leaves the server: a client only learns its own
## anonymous id (anon_self_id). set_anonymous({}) ends it and relabels the
## calls still going on with real peer ids (call_relabeled).
##
## CALL LENGTH (owner 2026-10-24: "un appel ne dure que 15 s"): the server
## ends every call MAX_CALL_SECONDS after it connected ("Temps écoulé"),
## like a hang-up. Headless runs (the dev tests) have no limit unless a test
## sets max_call_seconds: their calls hold through whole matches.

signal local_state_changed(state: State, other_peer_id: int)
signal incoming_call(from_peer_id: int)
signal call_connected(other_id: int, call_id: int)
signal call_failed(reason: String)
signal call_ended_local(reason: String)
signal roster_status_changed(peer_id: int, state: int)
## Client: the anonymous mode was switched on / off (roster_states cleared).
signal anonymous_changed(active: bool)
## Client: someone rang and I didn't pick up (id as call_ui.gd shows it).
signal call_missed(from_id: int)
## Client: the current call's other end got a new id (the anonymous mode
## started or ended mid-call): local_with changed, the state didn't.
signal call_relabeled(other_id: int)

enum State { IDLE, CALLING, RINGING, IN_CALL }

const SERVER_ID := 1
const REFUSED := "Refusé par le destinataire"
## Anonymous ids: ANON_ID_BASE - room (room 3 -> -1003). Negative, so they
## can never be mistaken for a peer id (nor for the -1 "nobody").
const ANON_ID_BASE := -1000
const DEBUG := true  # prints one line per roster event; set false when it works
const MAX_CALL_SECONDS := 15.0

# --- Server-side state ------------------------------------------------
var _server_state: Dictionary = {}  # peer_id -> { "state": State, "with": int }
## Anonymous mode, server only: peer_id -> room and room -> peer_id. Empty =
## off. Peers who leave stay in it (their id must keep translating).
var _anon_rooms: Dictionary = {}
var _anon_peers: Dictionary = {}
## Server only, set by a mini-game: (caller_peer, target_peer) -> "" to
## allow the call, or the reason shown to the caller. Invalid = everything
## allowed. ("La roulette russe": only the dead may phone each other.)
var call_filter: Callable
## Seconds a call lasts at most (0 = no limit). Server-enforced; clients
## only show the countdown with it.
var max_call_seconds := default_call_seconds()
## Server: the lower peer id of each call in progress -> seconds since it
## connected.
var _call_elapsed: Dictionary = {}
## Server: the same key -> when the call connected (ms), for the titles.
var _call_started_ms: Dictionary = {}
## Client: when MY call connected (ms), for the countdown.
var _local_call_ms := 0

# --- Local (client) mirror ---------------------------------------------
var local_state: State = State.IDLE
var local_with: int = -1
## Client side: true when THIS player ended the current/last call (G,
## RACCROCHER, REFUSER) — AudioManager plays the busy tone only when the
## other side ended it.
var ended_by_me := false
## peer_id -> State (int) for every player the server has told us about.
## Never contains the -1 "removed" sentinel; removed peers are erased.
var roster_states: Dictionary = {}
## Client mirror of the anonymous mode: roster_states, local_with and every
## call signal then carry anonymous ids; anon_self_id is mine (-1 = none).
var anonymous := false
var anon_self_id := -1


func _ready() -> void:
	# Hook UNCONDITIONALLY. Handlers below check multiplayer.is_server() at
	# event time, when the answer is actually meaningful.
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	# A new scene (main.tscn -> room.tscn) or autoload entering the root:
	# re-sync so nothing announced during the transition stays missing.
	get_tree().root.child_entered_tree.connect(_on_root_child_entered)
	start_session()


## Idempotent. Server: register every connected peer and broadcast.
## Client: ask the server for the current roster.
func start_session() -> void:
	if not _has_session():
		return
	if multiplayer.is_server():
		_reconcile_peers()
		_broadcast_roster()
	else:
		request_roster()


static func default_call_seconds() -> float:
	return 0.0 if DisplayServer.get_name() == "headless" else MAX_CALL_SECONDS


## The surprise event "free_calls" (event_fx.gd, on every peer): no limit for
## a round. The calls going on start counting again from now.
func set_call_limit(seconds: float) -> void:
	max_call_seconds = seconds
	for low in _call_elapsed:
		_call_elapsed[low] = 0.0
	_local_call_ms = Time.get_ticks_msec()


func _on_root_child_entered(_node: Node) -> void:
	start_session.call_deferred()


func _on_connected_to_server() -> void:
	_log("connected to server as %d" % multiplayer.get_unique_id())
	start_session()


## Back to no session at all (NetworkManager.leave_session): forget the
## server roster, the anonymous mode, the filter; hang up locally.
func reset_session() -> void:
	_server_state.clear()
	_call_started_ms.clear()
	_call_elapsed.clear()
	_anon_rooms = {}
	_anon_peers = {}
	call_filter = Callable()
	_on_server_disconnected()


func _on_server_disconnected() -> void:
	roster_states.clear()
	if anonymous:
		anonymous = false
		anon_self_id = -1
		anonymous_changed.emit(false)
	if local_state != State.IDLE:
		_set_local(State.IDLE, -1)


func _on_peer_connected(peer_id: int) -> void:
	if not multiplayer.is_server():
		return
	_register(peer_id)
	_reconcile_peers()
	if is_anonymous_active():
		# A newcomer has no line during an anonymous game, but must not see
		# real ids either.
		_notify_anonymous.rpc_id(peer_id, true, -1)
	_broadcast_roster()


func _on_peer_disconnected(peer_id: int) -> void:
	if not multiplayer.is_server():
		return
	handle_peer_disconnected(peer_id)


# -----------------------------------------------------------------------
# Client-facing API
# -----------------------------------------------------------------------

func request_call(target_peer_id: int) -> void:
	ended_by_me = false
	_rpc_request_call.rpc_id(1, target_peer_id)


func accept_call() -> void:
	ended_by_me = false
	_rpc_accept_call.rpc_id(1)


func decline_call() -> void:
	ended_by_me = true
	_rpc_decline_call.rpc_id(1)


func hang_up() -> void:
	ended_by_me = true
	_rpc_hang_up.rpc_id(1)


func request_roster() -> void:
	if _has_session():
		_rpc_request_roster.rpc_id(SERVER_ID)


# -----------------------------------------------------------------------
# Anonymous mode
# -----------------------------------------------------------------------

static func anon_id(room: int) -> int:
	return ANON_ID_BASE - room


static func is_anon_id(id: int) -> bool:
	return id < ANON_ID_BASE


## The room behind an anonymous id (-1 for anything else).
static func anon_room(id: int) -> int:
	return ANON_ID_BASE - id if is_anon_id(id) else -1


## Server only. `rooms`: peer_id -> room for this game ({} = back to
## normal). Tells every client the mode (and ITS OWN anonymous id only),
## relabels the calls in progress, rebroadcasts the roster in the new ids.
## Calls in progress keep going: a mini-game that must not carry a known
## call into its anonymous phase ends them first (end_all_calls()).
func set_anonymous(rooms: Dictionary) -> void:
	if not multiplayer.is_server():
		return
	_anon_rooms = {}
	_anon_peers = {}
	for peer_id in rooms:
		_anon_rooms[int(peer_id)] = int(rooms[peer_id])
		_anon_peers[int(rooms[peer_id])] = int(peer_id)
	_log("lignes anonymes %s" % ("activees" if is_anonymous_active() else "coupees"))
	# Relabel first, then the mode (the client redraws on it), then the
	# roster: reliable RPCs to one peer arrive in that order.
	for peer_id in _server_state.keys():
		var entry: Dictionary = _server_state[peer_id]
		if entry["state"] != State.IDLE and _is_reachable(peer_id):
			_notify_relabel.rpc_id(peer_id, wire_id(entry["with"]))
	for peer_id in _server_state.keys():
		if _is_reachable(peer_id):
			_notify_anonymous.rpc_id(peer_id, is_anonymous_active(), wire_id(peer_id) if is_anonymous_active() else -1)
	_broadcast_roster()


func is_anonymous_active() -> bool:
	return not _anon_rooms.is_empty()


## Server only: hangs up every call, ringing or connected (`reason` is
## shown to both ends). Used before a mini-game's anonymous phase.
func end_all_calls(reason: String) -> void:
	if not multiplayer.is_server():
		return
	for peer_id in _server_state.keys():
		if _server_state.has(peer_id) and _server_state[peer_id]["state"] != State.IDLE:
			_end_call(peer_id, reason)


## Server only: hangs up that player's call, if any.
func end_call_of(peer_id: int, reason: String) -> void:
	if multiplayer.is_server() and _server_state.has(peer_id) and _server_state[peer_id]["state"] != State.IDLE:
		_end_call(peer_id, reason)


## Server only: the id a client sees for `peer_id` (itself in normal mode,
## its anonymous id in anonymous mode, -1 if it has no line then).
func wire_id(peer_id: int) -> int:
	if peer_id == -1 or not is_anonymous_active():
		return peer_id
	return anon_id(_anon_rooms[peer_id]) if _anon_rooms.has(peer_id) else -1


## Server only: the peer behind an id a client sent (-1 if none).
func peer_of(id: int) -> int:
	if not is_anonymous_active():
		return id
	return int(_anon_peers.get(anon_room(id), -1)) if is_anon_id(id) else -1


## Server-side only (empty roster elsewhere -> false). True when a and b are
## currently IN_CALL with each other; VoiceChannel's host relay uses this to
## drop audio between players who aren't actually connected.
func is_in_call_with(a: int, b: int) -> bool:
	if not _server_state.has(a) or not _server_state.has(b):
		return false
	var entry_a: Dictionary = _server_state[a]
	var entry_b: Dictionary = _server_state[b]
	return entry_a["state"] == State.IN_CALL and entry_a["with"] == b \
		and entry_b["state"] == State.IN_CALL and entry_b["with"] == a


# -----------------------------------------------------------------------
# Server-side registration
# -----------------------------------------------------------------------

## Makes _server_state match reality: everyone in multiplayer.get_peers()
## (which never includes ourselves), plus the host when the host is a
## player (listen-server). A dedicated server is NOT registered, so it can't
## show up as a callable "Player 1" in the phone list.
func _reconcile_peers() -> void:
	if not _is_server_active():
		return
	var live: Array[int] = []
	for id in multiplayer.get_peers():
		live.append(id)
	if NetworkManager.players.has(SERVER_ID):
		live.append(SERVER_ID)

	for id in live:
		_register(id)
	for id in _server_state.keys():
		if not live.has(id):
			handle_peer_disconnected(id)


func _register(peer_id: int) -> void:
	if _server_state.has(peer_id):
		return
	_server_state[peer_id] = {"state": State.IDLE, "with": -1}
	_log("registered peer %d" % peer_id)


# -----------------------------------------------------------------------
# Server-side RPCs
# -----------------------------------------------------------------------

@rpc("any_peer", "call_local", "reliable")
func _rpc_request_roster() -> void:
	if not multiplayer.is_server():
		return
	_reconcile_peers()
	_log("roster requested by %d -> broadcasting %s" % [_sender_id(), _server_state.keys()])
	_broadcast_roster()  # everyone gets the fresh roster, not just the asker


@rpc("any_peer", "call_local", "reliable")
func _rpc_request_call(target_peer_id: int) -> void:
	if not multiplayer.is_server():
		return
	var caller_id := _sender_id()
	_reconcile_peers()
	if is_anonymous_active() and wire_id(caller_id) == -1:
		_notify_call_failed.rpc_id(caller_id, "Pas de ligne pour vous pendant ce jeu.")
		return
	target_peer_id = peer_of(target_peer_id)  # an anonymous id in anonymous mode
	if caller_id == target_peer_id:
		return
	if not _server_state.has(target_peer_id):
		_notify_call_failed.rpc_id(caller_id, "Chambre introuvable." if is_anonymous_active() else "Joueur introuvable.")
		return
	if call_filter.is_valid():
		var refusal: String = call_filter.call(caller_id, target_peer_id)
		if refusal != "":
			_notify_call_failed.rpc_id(caller_id, refusal)
			return
	if not _is_idle(caller_id) or not _is_idle(target_peer_id):
		_notify_call_failed.rpc_id(caller_id, "Ligne occupée.")
		return

	_set_state(caller_id, State.CALLING, target_peer_id)
	_set_state(target_peer_id, State.RINGING, caller_id)

	_notify_state.rpc_id(caller_id, State.CALLING, wire_id(target_peer_id))
	_notify_incoming_call.rpc_id(target_peer_id, wire_id(caller_id))


@rpc("any_peer", "call_local", "reliable")
func _rpc_accept_call() -> void:
	if not multiplayer.is_server():
		return
	var callee_id := _sender_id()
	if not _server_state.has(callee_id):
		return
	var entry: Dictionary = _server_state[callee_id]
	if entry["state"] != State.RINGING:
		return
	var caller_id: int = entry["with"]
	if not _server_state.has(caller_id) or _server_state[caller_id]["state"] != State.CALLING:
		return

	_set_state(caller_id, State.IN_CALL, callee_id)
	_set_state(callee_id, State.IN_CALL, caller_id)
	_call_elapsed[mini(caller_id, callee_id)] = 0.0
	_call_started_ms[mini(caller_id, callee_id)] = Time.get_ticks_msec()
	GameManager.add_stat(caller_id, "calls")

	_log("call connected %d <-> %d" % [caller_id, callee_id])
	# VoiceChannel starts streaming on its own when these flip each side's
	# local_state to IN_CALL — no separate voice-negotiation step anymore.
	_notify_call_connected.rpc_id(caller_id, wire_id(callee_id), 0)
	_notify_call_connected.rpc_id(callee_id, wire_id(caller_id), 0)
	# (The old server-side `call_connected.emit(caller_id, callee_id)` is gone:
	# on a listen-server it fired a second, bogus call_connected on the host
	# with the wrong arguments. The _notify_call_connected RPCs above already
	# deliver the signal to both players, host included.)


@rpc("any_peer", "call_local", "reliable")
func _rpc_decline_call() -> void:
	if not multiplayer.is_server():
		return
	_end_call(_sender_id(), REFUSED)


@rpc("any_peer", "call_local", "reliable")
func _rpc_hang_up() -> void:
	if not multiplayer.is_server():
		return
	_end_call(_sender_id(), "Raccroché")


## Safe to call twice (NetworkManager AND our own peer_disconnected hook both
## call it).
func handle_peer_disconnected(peer_id: int) -> void:
	if not multiplayer.is_server():
		return
	if not _server_state.has(peer_id):
		return
	_end_call(peer_id, "Joueur déconnecté")
	_server_state.erase(peer_id)
	_notify_peer_removed(peer_id)
	_log("removed peer %d" % peer_id)


func _end_call(peer_id: int, reason: String = "Appel terminé") -> void:
	if not _server_state.has(peer_id):
		return
	var entry: Dictionary = _server_state[peer_id]
	var other_id: int = entry["with"]
	var low := mini(peer_id, other_id) if other_id != -1 else peer_id
	_call_elapsed.erase(low)
	if _call_started_ms.has(low):
		var seconds := int((Time.get_ticks_msec() - _call_started_ms[low]) / 1000.0)
		_call_started_ms.erase(low)
		GameManager.add_stat(peer_id, "call_seconds", seconds)
		GameManager.add_stat(other_id, "call_seconds", seconds)
	elif reason != REFUSED:
		for id in [peer_id, other_id]:
			if _server_state.has(id) and _server_state[id]["state"] == State.RINGING:
				GameManager.add_stat(id, "missed")

	_set_state(peer_id, State.IDLE, -1)
	if _is_reachable(peer_id):
		_notify_call_ended.rpc_id(peer_id, reason)

	if other_id != -1 and _server_state.has(other_id):
		_set_state(other_id, State.IDLE, -1)
		if _is_reachable(other_id):
			_notify_call_ended.rpc_id(other_id, reason)


func _is_idle(peer_id: int) -> bool:
	return _server_state.has(peer_id) and _server_state[peer_id]["state"] == State.IDLE


func _set_state(peer_id: int, state: State, with_id: int) -> void:
	_server_state[peer_id] = {"state": state, "with": with_id}
	_broadcast_roster()


func _broadcast_roster() -> void:
	for target_id in _server_state.keys():
		if not _is_reachable(target_id):
			continue
		for p_id in _server_state.keys():
			var wire := wire_id(p_id)
			if wire == -1:
				continue  # no line during an anonymous game
			var st: int = _server_state[p_id]["state"]
			_notify_roster_status.rpc_id(target_id, wire, st)


## Tells every currently-connected peer that peer_id is gone, so roster UI
## can remove it instead of showing a stale "Idle" entry forever. Uses
## state = -1 as a "removed" sentinel — call_ui.gd checks for exactly this.
func _notify_peer_removed(peer_id: int) -> void:
	var wire := wire_id(peer_id)
	if wire == -1:
		return
	for target_id in _server_state.keys():
		if _is_reachable(target_id):
			_notify_roster_status.rpc_id(target_id, wire, -1)


func _sender_id() -> int:
	var id := multiplayer.get_remote_sender_id()
	return id if id != 0 else 1


## Sending an RPC to a peer that already left is an engine error, so every
## server->client send above is guarded with this.
func _is_reachable(peer_id: int) -> bool:
	return peer_id == multiplayer.get_unique_id() or multiplayer.get_peers().has(peer_id)


func _has_session() -> bool:
	var peer := multiplayer.multiplayer_peer
	if peer == null or peer is OfflineMultiplayerPeer:
		return false
	return peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED


func _is_server_active() -> bool:
	return _has_session() and multiplayer.is_server()


## Server: calls past max_call_seconds are ended.
func _process(delta: float) -> void:
	if _call_elapsed.is_empty() or not multiplayer.is_server():
		return
	for low in _call_elapsed.keys():
		_call_elapsed[low] = float(_call_elapsed[low]) + delta
		if max_call_seconds > 0.0 and _call_elapsed[low] >= max_call_seconds:
			_call_elapsed.erase(low)
			if _server_state.has(low) and _server_state[low]["state"] == State.IN_CALL:
				_log("appel %d termine : %.0f s ecoulees" % [low, max_call_seconds])
				_end_call(low, "Temps écoulé (%d s)" % int(max_call_seconds))


## Client: seconds left in my call (-1 = no limit / not in a call).
func call_seconds_left() -> float:
	if local_state != State.IN_CALL or max_call_seconds <= 0.0:
		return -1.0
	# Someone who came back mid-round isn't in the mini-game's scene, where
	# event_fx.gd lifts the limit.
	if GameManager.state.get("event", "") == "free_calls" and GameManager.state["match_state"] == GameManager.MatchState.GAME_ROUND:
		return -1.0
	return maxf(max_call_seconds - (Time.get_ticks_msec() - _local_call_ms) / 1000.0 * Engine.time_scale, 0.0)


func _log(msg: String) -> void:
	if DEBUG:
		print("[CallManager %d] %s" % [multiplayer.get_unique_id(), msg])


# -----------------------------------------------------------------------
# Client-side RPCs (server -> client)
# -----------------------------------------------------------------------

func _set_local(state: State, with_id: int) -> void:
	if state == State.IN_CALL and local_state != State.IN_CALL:
		_local_call_ms = Time.get_ticks_msec()
	local_state = state
	local_with = with_id
	local_state_changed.emit(state, with_id)


@rpc("authority", "call_local", "reliable")
func _notify_state(state: State, with_id: int) -> void:
	_set_local(state, with_id)


@rpc("authority", "call_local", "reliable")
func _notify_incoming_call(from_peer_id: int) -> void:
	ended_by_me = false
	_set_local(State.RINGING, from_peer_id)
	incoming_call.emit(from_peer_id)


@rpc("authority", "call_local", "reliable")
func _notify_call_connected(other_id: int, call_id: int) -> void:
	_set_local(State.IN_CALL, other_id)
	call_connected.emit(other_id, call_id)


## A refused call doesn't change OUR state (the server didn't either), so we
## leave local_state alone; resetting it here could desync us from the server
## if we were already in a call when we tried to place another one.
@rpc("authority", "call_local", "reliable")
func _notify_call_failed(reason: String) -> void:
	call_failed.emit(reason)


@rpc("authority", "call_local", "reliable")
func _notify_call_ended(reason: String) -> void:
	var missed := local_with if local_state == State.RINGING and not ended_by_me else -1
	_set_local(State.IDLE, -1)
	call_ended_local.emit(reason)
	if missed != -1:
		call_missed.emit(missed)


@rpc("authority", "call_local", "reliable")
func _notify_anonymous(active: bool, self_id: int) -> void:
	anonymous = active
	anon_self_id = self_id
	roster_states.clear()  # the old ids mean nothing in the new mode
	anonymous_changed.emit(active)


@rpc("authority", "call_local", "reliable")
func _notify_relabel(other_id: int) -> void:
	if local_state == State.IDLE:
		return
	local_with = other_id
	call_relabeled.emit(other_id)


@rpc("authority", "call_local", "reliable")
func _notify_roster_status(peer_id: int, state: int) -> void:
	if state == -1:
		roster_states.erase(peer_id)
	else:
		roster_states[peer_id] = state
	roster_status_changed.emit(peer_id, state)
