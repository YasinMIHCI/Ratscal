extends Node
## The house's doors, server-authoritative (CLAUDE.md §5). Child of
## house.gd; each room_door.gd asks it what E does.
##
## Rules (owner, 2026-10-13): only while the mini-game allows it (`allowed`),
## a player opens THEIR OWN room's door with E (from inside: it's the only
## side they can be on while it's shut). Once open it stays open, and
## everyone may walk in and out. A new scene (the next mini-game) starts
## with every door shut.
##
## RPC flow:
##   client  E on its door -> _rpc_request_open(room)  (any_peer, call_local:
##           the host's own E takes the same path)
##   server  checks: doors allowed, the sender's room IS that room, the door
##           is shut -> marks it open -> _sync(open rooms, allowed) to
##           everyone (call_local: the host too)
##   every peer  opens the door from the broadcast (the leaf swings).
##
## "Casse du fromage" (`closable`, 2026-12-29, the owner's rule): at home, E on
## my open door shuts it again (_rpc_request_close) — from inside only, and not
## on somebody standing in the doorway. Then nobody gets in; whoever is inside
## can always get out.
##
## A peer that loads the scene after the host's first broadcast asks for
## the current state (_rpc_request_state), like the slot machine does: an
## RPC sent to a node that doesn't exist yet is dropped.

const RoomDoor := preload("res://scripts/house/room_door.gd")

signal doors_changed
## Server side: a request was refused (tests).
signal open_refused(sender: int, room: int, reason: String)

## Set by house.gd before add_child().
var house: Node3D
## "La patate chaude" (house.doors_any_room): E opens ANY shut door, not
## only your own (set on every peer by the scene, checked by the server).
var any_room := false
## At home, my door shuts again (set on every peer by the scene).
var closable := false
## Mirror of the server's state.
var allowed := false
var open_rooms: Array[int] = []

var _pending: Dictionary = {}  # room -> true: asked, waiting for the broadcast
var _synced_once := false  # the first state (joining) shows open doors already open


func _ready() -> void:
	if multiplayer.is_server():
		_broadcast()
	else:
		_rpc_request_state.rpc_id(1)


## Server only: these doors open, whoever asked (a scene's start).
func srv_open(rooms: Array) -> void:
	for room in rooms:
		if house.door_nodes.has(room) and not open_rooms.has(room):
			open_rooms.append(int(room))
	_broadcast()


## Server only: lets players open their doors (or not) from now on.
func set_allowed(on: bool) -> void:
	if not multiplayer.is_server():
		return
	allowed = on
	_broadcast()


func is_room_open(room: int) -> bool:
	return open_rooms.has(room)


## Is `door` opening heard here? Only where it can be seen: from the hall
## (or a room whose door is open, which sees the hall), or it's my own.
## From inside a shut room, the other doors are neither seen nor heard.
func is_audible(door: Node3D) -> bool:
	return house.local_zone() == door.room_number or house.is_zone_visible(house.HALL_ZONE)


# =======================================================================
# What E does (room_door.gd -> here)
# =======================================================================

func prompt_for(door: Node3D) -> String:
	if door.is_open():
		if closable and allowed and door.room_number == house.local_room() and house.local_zone() == door.room_number:
			return "Appuyez sur E pour fermer votre porte"
		return ""
	if _pending.has(door.room_number):
		return "Ouverture..."
	if not allowed:
		return "Porte fermée à clé"
	if door.room_number == house.local_room():
		return "Appuyez sur E pour ouvrir votre porte"
	if closable and house.local_zone() == door.room_number:
		return "Appuyez sur E pour vous enfuir"
	if any_room:
		return "Appuyez sur E pour ouvrir la chambre %d" % door.room_number
	return "Chambre %d — fermée" % door.room_number


func interact_with(door: Node3D) -> void:
	if _pending.has(door.room_number):
		return
	if door.is_open():
		if prompt_for(door) != "":
			_rpc_request_close.rpc_id(1, door.room_number)
		return
	if not allowed or (door.room_number != house.local_room() and not any_room
			and not (closable and house.local_zone() == door.room_number)):
		door.rattle()
		return
	_pending[door.room_number] = true
	_rpc_request_open.rpc_id(1, door.room_number)


# =======================================================================
# Server
# =======================================================================

@rpc("any_peer", "call_local", "reliable")
func _rpc_request_open(room: int) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender == 0:
		sender = 1
	var reason := _refusal(sender, room)
	if reason != "":
		open_refused.emit(sender, room, reason)
		_rpc_refused.rpc_id(sender, room)
		return
	open_rooms.append(room)
	_broadcast()


@rpc("any_peer", "call_local", "reliable")
func _rpc_request_close(room: int) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender == 0:
		sender = 1
	var reason := _close_refusal(sender, room)
	if reason != "":
		open_refused.emit(sender, room, reason)
		_rpc_refused.rpc_id(sender, room, reason)
		return
	open_rooms.erase(room)
	_broadcast()


const DOORWAY_CLEARANCE := 0.8  # nobody this close to the middle of a door that shuts

func _close_refusal(sender: int, room: int) -> String:
	if not closable or not allowed:
		return "portes non refermables"
	if not open_rooms.has(room):
		return "deja fermee"
	if int(NetworkManager.players.get(sender, {}).get("room", -1)) != room or house.peer_zone(sender) != room:
		return "pas chez lui"
	var doorway: Vector3 = house.doorway(room)
	for peer_id in NetworkManager.players:
		var at: Vector3 = house.shove.feet(peer_id)
		if at != Vector3.INF and Vector2(at.x - doorway.x, at.z - doorway.z).length() < DOORWAY_CLEARANCE:
			return "quelqu'un dans la porte"
	return ""


func _refusal(sender: int, room: int) -> String:
	if not allowed:
		return "portes non autorisees"
	if not NetworkManager.players.has(sender):
		return "joueur inconnu"
	if not any_room and int(NetworkManager.players[sender].get("room", -1)) != room \
			and not (closable and house.peer_zone(sender) == room):
		return "pas sa chambre"
	if not house.door_nodes.has(room):
		return "chambre inconnue"
	if open_rooms.has(room):
		return "deja ouverte"
	return ""


@rpc("any_peer", "call_local", "reliable")
func _rpc_request_state() -> void:
	if multiplayer.is_server():
		_sync.rpc_id(multiplayer.get_remote_sender_id(), open_rooms, allowed)


func _broadcast() -> void:
	_sync.rpc(open_rooms, allowed)


# =======================================================================
# Every peer
# =======================================================================

@rpc("authority", "call_local", "reliable")
func _sync(rooms: Array, is_allowed: bool) -> void:
	allowed = is_allowed
	var incoming := rooms.duplicate()  # call_local hands the host its own open_rooms
	var shut := false
	for r in open_rooms:
		shut = shut or not incoming.has(r)
	open_rooms.clear()
	for r in incoming:
		open_rooms.append(int(r))
		_pending.erase(int(r))
	for room in house.door_nodes:
		house.door_nodes[room].set_open(open_rooms.has(room), _synced_once)
	_synced_once = true
	if shut and is_inside_tree():  # what's behind it goes once the leaf is home
		get_tree().create_timer(RoomDoor.SLAM_SECONDS + 0.05).timeout.connect(_refresh_house)
	else:
		house.refresh_visibility(true)
	doors_changed.emit()


func _refresh_house() -> void:
	house.refresh_visibility(true)


@rpc("authority", "call_local", "reliable")
func _rpc_refused(room: int, reason := "") -> void:
	_pending.erase(room)
	if reason == "quelqu'un dans la porte":
		Juice.toast("Quelqu'un bloque la porte !", Color(1.0, 0.24, 0.38))
	if house.door_nodes.has(room):
		house.door_nodes[room].rattle()
