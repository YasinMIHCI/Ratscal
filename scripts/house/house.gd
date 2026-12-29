extends Node3D
## The shared house: one hall (DecorHall) with the 8 players' rooms around
## it, each the standard room (DecorLayout.furnish_standard_room), its door
## opening onto the hall. A reusable base for mini-games, like the standard
## room is: the mini-game builds it, then adds its own things.
##
##     var house := House.new()          # const House := preload("res://scripts/house/house.gd")
##     house.doors_allowed = true        # E opens your own door (server-checked)
##     add_child(house)                  # builds everything, doors + avatars sync
##     house.place_player(player)        # in its own room, at the usual spawn
##
## Plan (house frame = the hall's floor center, -z = "north"): the hall is
## HALL_SIZE, a motel corridor along z. Four rooms on each side, ROOM_PITCH
## apart: west side unrotated (their east-wall door faces the hall), east
## side turned 180°. Room numbers (NetworkManager.players[id]["room"]): odd
## on the west, even on the east, 1-2 at the north end.
##
## Visibility and light layers (the Compatibility renderer budget, CLAUDE.md
## §8 / "Le hall"): every zone (the hall = 0, room n = n) has its own render
## layer, and its lights only light that layer (light_cull_mask), so a
## room's unshadowed lamps never shine through a wall into the hall or the
## next room. The doors (always visible, they belong to both sides) are on
## the hall's AND their room's layer. Moving things (avatars, the local
## player's handset) take the layer of the zone they're in (assign_zone()).
## A room is only drawn when it can be seen: the local player is inside, or
## its door is open (and the player isn't shut in another room); the hall
## when the player is in it or their room's door is open. Only the lamp of
## the room the player is in casts shadows.
##
## Light count: the Compatibility renderer draws at most 32 lights at once
## (rendering/limits/opengl/max_renderable_lights; raising it costs a
## first-frame hitch on every scene). A room seen only through its doorway
## (the player isn't inside) keeps its lamp + pink fill and turns its other
## lights off (TV, tube, floor lamp, door sconce, a mini-game's own): worst
## case 8 rooms x 2 + the hall's 6 = 22, or 26 from inside a room whose door
## is open. A mini-game light that must stay on from outside: keep_light().
##
## Hall voice (VoiceChannel, every mini-game in the house): while the local
## player stands in the hall they talk live with everyone else in the hall
## (positional, from the rats); in a room they hear none of it. The host
## asks peer_zone() who is where.
##
## Spectator view (2026-11-16, "La roulette russe": the dead waited in their
## shut room with only the HUD): when a mini-game sets spectator_allowed, the
## "spectate" key (V) cycles my room -> a camera at one end of the hall ->
## the other end -> my room. View only: the player stays (frozen) in their
## room, so its zone, the hall voice (none: the dead don't hear the living,
## owner's rule) and the phone are unchanged; the hall is drawn, and what is
## heard "where it's seen" (sees_hall()) is heard again.

signal local_zone_changed(zone: int)

const DecorKit := preload("res://scripts/decor/decor_kit.gd")
const DecorLayout := preload("res://scripts/decor/decor_layout.gd")
const DecorProps := preload("res://scripts/decor/decor_props.gd")
const DecorHall := preload("res://scripts/decor/decor_hall.gd")
const HouseDoors := preload("res://scripts/house/house_doors.gd")
const AvatarSync := preload("res://scripts/house/avatar_sync.gd")
const RatAvatar := preload("res://scripts/house/rat_avatar.gd")
const EmoteWheel := preload("res://scripts/house/emote_wheel.gd")
const EmoteGrid := preload("res://scripts/house/emote_grid.gd")
const Cheese := preload("res://scripts/cheese.gd")
const Shove := preload("res://scripts/shove.gd")

const ROOM_COUNT := 8
const HALL_SIZE := Vector3(4.5, 3.2, 20.8)
const ROOM_PITCH := 5.2  # room depth + its two walls
const HALL_ZONE := 0
## Spawn in a room's own frame: the same spot and facing as room.tscn.
const ROOM_SPAWN := Vector3(0, 0, 1.6)

## Set before add_child(): E opens your own room's door. The server can
## change it later with house_doors.set_allowed().
var doors_allowed := false
## Set before add_child(): E opens ANY room's door, not just your own
## ("La patate chaude", house_doors.gd any_room).
var doors_any_room := false
## Set by place_player(): drives visibility, layers and the avatar sync.
var local_player: Node3D

var doors: Node  # house_doors.gd
var avatars: Node  # avatar_sync.gd
var cheese: Node3D  # cheese.gd
var shove: Node3D  # shove.gd: pushing the others over
var room_nodes: Dictionary = {}  # room number -> Node3D (its content, hidden when unseen)
var door_nodes: Dictionary = {}  # room number -> room_door.gd

var _room_lamps: Dictionary = {}  # room number -> its shadowed SpotLight3D
var _kept_lights: Array = []
var _local_zone := -1
var _visible_key := ""
var _handset: Node3D
## My emote (rat_avatar.gd's flags): 1..EMOTE_COUNT while dancing, 0 otherwise.
var local_emote := 0
var emote_wheel: CanvasLayer  # emote_wheel.gd (Ctrl), on the local player
var emote_grid: CanvasLayer  # emote_grid.gd (H), on the local player
var _emote_seq := 0
## My own emote's music (I don't see my rat: non-positional), bus Music.
var local_emote_music: AudioStreamPlayer


func _ready() -> void:
	add_to_group("house")  # AudioManager finds my room's phone through it
	VoiceChannel.keep_mic_open(true)  # the hall voice: opened now, not on the first step into the hall
	var t0 := Time.get_ticks_msec()
	var doors_root := Node3D.new()
	doors_root.name = "Doors"
	add_child(doors_root)

	for n in range(1, ROOM_COUNT + 1):
		_build_room(n, doors_root)

	var hall := Node3D.new()
	hall.name = "Hall"
	add_child(hall)
	var west: Array = []
	var east: Array = []
	for n in range(1, ROOM_COUNT + 1):
		(west if n % 2 == 1 else east).append(door_world_z(n))
	DecorHall.hall_shell(hall, HALL_SIZE, west, east)
	DecorHall.furnish_hall(hall, HALL_SIZE, west, east)
	assign_zone(hall, HALL_ZONE)
	for n in door_nodes:
		_set_layers(door_nodes[n], zone_bit(HALL_ZONE) | zone_bit(n), false)

	doors = Node.new()
	doors.name = "HouseDoors"
	doors.set_script(HouseDoors)
	doors.house = self
	doors.allowed = doors_allowed
	doors.any_room = doors_any_room
	add_child(doors)
	for n in door_nodes:
		door_nodes[n].controller = doors

	avatars = Node.new()
	avatars.name = "Avatars"
	avatars.set_script(AvatarSync)
	avatars.house = self
	add_child(avatars)
	cheese = Node3D.new()
	cheese.name = "Cheese"  # the same path on every peer: it has RPCs
	cheese.set_script(Cheese)
	cheese.house = self
	add_child(cheese)
	shove = Node3D.new()
	shove.name = "Shove"
	shove.set_script(Shove)
	shove.house = self
	add_child(shove)
	CallManager.roster_status_changed.connect(_on_roster_status)
	for peer_id in CallManager.roster_states:
		_on_roster_status(peer_id, CallManager.roster_states[peer_id])
	print("[House] construite en %d ms" % (Time.get_ticks_msec() - t0))


func _exit_tree() -> void:
	VoiceChannel.set_hall_active(false)
	VoiceChannel.keep_mic_open(false)


# =======================================================================
# Spectator view (see the header)
# =======================================================================

## Camera positions (house frame) for views 1..n; all look at the hall's middle.
const SPECTATOR_VIEWS := [Vector3(0.0, 2.85, 6.6), Vector3(0.0, 2.85, -6.6)]
const SPECTATOR_LOOK_AT := Vector3(0.0, 1.0, 0.0)

## Set by the mini-game (for the local player): the "spectate" key works.
var spectator_allowed := false:
	set(on):
		spectator_allowed = on
		if not on:
			set_spectator_view(0)
## 0 = my own eyes, 1..SPECTATOR_VIEWS.size() = a hall camera.
var spectator_view := 0
var spectator_camera: Camera3D


func is_spectating() -> bool:
	return spectator_view > 0


## I see the hall: standing in it, or watching it (the spectator view).
func sees_hall() -> bool:
	return _local_zone == HALL_ZONE or is_spectating()


func set_spectator_view(view: int) -> void:
	view = clampi(view, 0, SPECTATOR_VIEWS.size())
	if view == spectator_view or local_player == null or not is_instance_valid(local_player):
		return
	spectator_view = view
	if "frozen" in local_player:
		local_player.frozen = view > 0
	var first: Camera3D = local_player.get_node_or_null("Head/Camera3D")
	if view == 0:
		if spectator_camera:
			spectator_camera.current = false
		if first:
			first.current = true
	else:
		stop_emote()
		if spectator_camera == null:
			spectator_camera = Camera3D.new()
			spectator_camera.name = "SpectatorCamera"
			add_child(spectator_camera)
		spectator_camera.fov = VideoSettings.fov()
		spectator_camera.position = SPECTATOR_VIEWS[view - 1]
		spectator_camera.look_at(to_global(SPECTATOR_LOOK_AT), Vector3.UP)
		spectator_camera.current = true
	refresh_visibility(true)


func _unhandled_input(event: InputEvent) -> void:
	if not spectator_allowed or not event.is_action_pressed("spectate") or event.is_echo():
		return
	set_spectator_view((spectator_view + 1) % (SPECTATOR_VIEWS.size() + 1))
	get_viewport().set_input_as_handled()


## Which zone a player is in: mine from my player, the others' from their
## rat (the poses they send). -1 when unknown.
func peer_zone(peer_id: int) -> int:
	if peer_id == multiplayer.get_unique_id():
		return _local_zone
	var rat: Node3D = avatars.avatars.get(peer_id) if avatars else null
	return rat.zone if rat else -1


func _build_room(n: int, doors_root: Node3D) -> void:
	var room := Node3D.new()
	room.name = "Room%d" % n
	room.transform = room_transform(n)
	add_child(room)
	DecorKit.build_room_shell(room)
	var door: Node3D = DecorLayout.room_door(room, n)
	# The door must stay visible from the hall when the room isn't drawn:
	# it moves out of the room's subtree (its lamp stays in the room).
	door.get_node("SconceLight").reparent(room)
	door.reparent(doors_root)
	door.room_number = n
	door_nodes[n] = door
	room_nodes[n] = room
	assign_zone(room, n)
	for part in DecorLayout.FURNITURE_PARTS:
		_to_furnish.append([n, part])
	if n == local_room():
		_furnish_now(n)


## The rooms' furniture still to build, [room, part]. Building 8 rooms at once
## froze the game for 0.4 s at every house mini-game (and the voice with it):
## only MY room is furnished at once, the others one part per frame, behind
## the black screen (Transition) — or right away if somebody looks inside.
var _to_furnish: Array = []


func _furnish(n: int, part: int) -> void:
	var room: Node3D = room_nodes[n]
	var before := room.get_child_count()
	DecorLayout.furnish_part(room, part)
	for i in range(before, room.get_child_count()):
		assign_zone(room.get_child(i), n)
	for spot in room.find_children("LampSpot", "SpotLight3D", true, false):
		_room_lamps[n] = spot  # the hanging lamp: the one light that may cast shadows
	if n != _local_zone and not room.visible:
		_set_zone_audible(room, false)


func _furnish_now(n: int) -> void:
	var rest := _to_furnish.filter(func(job): return job[0] == n)
	_to_furnish = _to_furnish.filter(func(job): return job[0] != n)
	for job in rest:
		_furnish(n, job[1])


func is_furnished() -> bool:
	return _to_furnish.is_empty()


## A light in a room that stays on when the room is seen from outside
## (see "Light count" above).
func keep_light(light: Light3D) -> void:
	_kept_lights.append(light)


## The room's lights that go off when it's only seen from outside: all but
## the hanging lamp's spot and fill, and the kept ones. Looked up when
## needed, so a mini-game's lights added later are counted too.
func _secondary_lights(n: int) -> Array:
	var lights := []
	for light in room_nodes[n].find_children("*", "Light3D", true, false):
		if light.name != "LampSpot" and light.name != "LampFill" and not _kept_lights.has(light):
			lights.append(light)
	return lights


# =======================================================================
# Plan
# =======================================================================

## The room's transform in the house frame.
static func room_transform(n: int) -> Transform3D:
	var west := n % 2 == 1
	var row := (n - 1) / 2  # 0 = north end
	var z := (row - 1.5) * ROOM_PITCH
	var x := HALL_SIZE.x / 2.0 + DecorProps.HALL_SKIN + DecorKit.WALL_THICKNESS + DecorKit.ROOM_SIZE.x / 2.0
	if west:
		return Transform3D(Basis.IDENTITY, Vector3(-x, 0, z))
	return Transform3D(Basis(Vector3.UP, PI), Vector3(x, 0, z))


## Where room n's doorway is along the hall.
## The middle of room n's doorway, on the floor.
static func doorway(n: int) -> Vector3:
	return room_transform(n) * Vector3(DecorKit.ROOM_SIZE.x / 2.0, 0, DecorKit.DOOR_CENTER_Z)


static func door_world_z(n: int) -> float:
	return (room_transform(n) * Vector3(0, 0, DecorKit.DOOR_CENTER_Z)).z


## Player spawn in room n: position + yaw (facing the phone, as in room.tscn).
static func spawn_transform(n: int) -> Transform3D:
	var t := room_transform(n)
	return Transform3D(t.basis, t * ROOM_SPAWN)


## 0 = the hall, n = room n, -1 = outside (shouldn't happen).
static func zone_at(pos: Vector3) -> int:
	var hw := HALL_SIZE.x / 2.0 + DecorProps.HALL_SKIN + DecorKit.WALL_THICKNESS / 2.0
	var hl := HALL_SIZE.z / 2.0
	if absf(pos.z) > hl + 0.2:
		return -1
	if absf(pos.x) <= hw:
		return HALL_ZONE
	var row := clampi(int(floor((pos.z + hl) / ROOM_PITCH)), 0, 3)
	return row * 2 + (1 if pos.x < 0.0 else 2)


static func zone_bit(zone: int) -> int:
	return 1 << zone


## The local player in their own room (NetworkManager.players), facing the
## phone. Call after add_child(house); the player can be in the tree or not.
func place_player(player: Node3D) -> void:
	local_player = player
	var t := spawn_transform(local_room())
	if player.is_inside_tree():
		player.global_transform = t
	else:
		player.transform = t  # the house sits at the scene origin
	_update_zone(true)
	_add_emote_wheel(player)
	if "footstep_surface" in player:
		player.footstep_surface = surface_at


## The emotes (RatAvatar.EMOTES): HOLD Ctrl = the wheel (emote_wheel.gd),
## H = the grid (emote_grid.gd). Same list, same effect.
func _add_emote_wheel(player: Node3D) -> void:
	if emote_wheel:
		return
	emote_wheel = EmoteWheel.new()  # script set before add_child (CLAUDE.md §5)
	emote_wheel.name = "EmoteWheel"
	emote_wheel.labels = RatAvatar.EMOTE_LABELS
	emote_wheel.player = player
	emote_wheel.chosen.connect(func(i): start_emote(i + 1))
	player.add_child(emote_wheel)
	emote_grid = EmoteGrid.new()
	emote_grid.name = "EmoteGrid"
	emote_grid.labels = RatAvatar.EMOTE_LABELS
	emote_grid.ids = []
	for e in RatAvatar.EMOTES:
		emote_grid.ids.append(e[0])
	emote_grid.player = player
	emote_grid.chosen.connect(func(i):
		start_emote(i + 1)
		emote_wheel.show_status("%s — bougez pour arrêter" % RatAvatar.EMOTE_LABELS[i]))
	player.add_child(emote_grid)
	if "emote_wheel" in player:
		player.emote_wheel = emote_wheel
	if "emote_grid" in player:
		player.emote_grid = emote_grid


## Emote `index` (1..EMOTE_COUNT) — the others see it on my rat (and hear
## its music); it lasts until I move.
func start_emote(index: int) -> void:
	local_emote = index
	_emote_seq = (_emote_seq + 1) & 0x0F
	var stream := AudioManager.emote_music(RatAvatar.emote_id(index))
	if local_emote_music == null:
		local_emote_music = AudioStreamPlayer.new()
		local_emote_music.name = "MyEmoteMusic"
		local_emote_music.bus = "Music"
		add_child(local_emote_music)
	local_emote_music.stop()
	local_emote_music.stream = stream
	if stream:
		local_emote_music.play()


## For my pose packet: the emote byte; moving stops it.
func emote_flags(speed: float) -> int:
	if local_emote > 0 and speed > RatAvatar.WALK_SPEED:
		stop_emote()
	return (_emote_seq << 4) | local_emote if local_emote > 0 else 0


func stop_emote() -> void:
	local_emote = 0
	if local_emote_music:
		local_emote_music.stop()


## What feet hear at `pos`: the hall's carpet, the rooms' wooden floor.
static func surface_at(pos: Vector3) -> String:
	return "carpet" if zone_at(pos) == HALL_ZONE else "wood"


## My room number (1 when offline / unknown).
func local_room() -> int:
	var info: Dictionary = NetworkManager.players.get(multiplayer.get_unique_id(), {})
	return int(info.get("room", 1))


# =======================================================================
# Layers + visibility
# =======================================================================

## Puts every visual under `node` on `zone`'s render layer and makes its
## lights light only that layer. For a mini-game's own props too: anything
## left on the default layer is lit by the hall's lights only.
func assign_zone(node: Node, zone: int) -> void:
	_set_layers(node, zone_bit(zone), true)


func _set_layers(node: Node, mask: int, lights_too: bool) -> void:
	if node is VisualInstance3D:
		node.layers = mask
	if lights_too and node is Light3D:
		node.light_cull_mask = mask
	for child in node.get_children():
		_set_layers(child, mask, lights_too)


func is_zone_visible(zone: int) -> bool:
	if zone == HALL_ZONE:
		return $Hall.visible
	return room_nodes.has(zone) and room_nodes[zone].visible


func local_zone() -> int:
	return _local_zone


func _process(delta: float) -> void:
	if not _to_furnish.is_empty():
		var job: Array = _to_furnish.pop_front()
		_furnish(job[0], job[1])
		if _to_furnish.is_empty():
			refresh_visibility(true)  # their lights and lamps, now that they exist
	_update_zone(false)
	_update_third_person(delta)


# =======================================================================
# Third person while I do an emote (owner 2026-10-24): my own rat, a
# camera behind it (the mouse still turns me: it orbits), back to first
# person as soon as the emote stops (moving).
# =======================================================================

const TP_DISTANCE := 2.6
const TP_HEIGHT := 1.45
var self_rat: Node3D  # rat_avatar.gd, me (hidden while first person)
var tp_camera: Camera3D
var _tp_last_pos := Vector3.INF


func is_third_person() -> bool:
	return tp_camera != null and tp_camera.current


func _update_third_person(delta: float) -> void:
	if local_player == null or not is_instance_valid(local_player):
		return
	# Offline (no pose packets: avatar_sync doesn't call emote_flags) moving
	# must stop the emote too.
	var pos := local_player.global_position
	var speed := 0.0
	if _tp_last_pos != Vector3.INF and delta > 0.0:
		speed = Vector2(pos.x - _tp_last_pos.x, pos.z - _tp_last_pos.z).length() / delta
	_tp_last_pos = pos
	if local_emote > 0 and speed > RatAvatar.WALK_SPEED and speed < 12.0:
		stop_emote()
	var falling: bool = self_rat != null and self_rat.is_down()
	var on: bool = (local_emote > 0 or falling) and not is_spectating()
	if not on:
		if is_third_person():
			tp_camera.current = false
			var first: Camera3D = local_player.get_node_or_null("Head/Camera3D")
			if first:
				first.current = true
			self_rat.visible = false
			self_rat.set_process(false)
		return
	_build_self_rat()
	self_rat.set_process(true)
	var head: Node3D = local_player.get_node_or_null("Head")
	self_rat.show_local(pos, local_player.rotation.y, 0.0, 0.0, (_emote_seq << 4) | local_emote if local_emote > 0 else 0)
	self_rat.refresh_zone(true)
	self_rat.visible = true
	# Behind me, pulled in front of a wall if one is in the way.
	var pivot := pos + Vector3(0, TP_HEIGHT, 0)
	var back := local_player.global_transform.basis.z.normalized()
	var pitch: float = head.rotation.x if head else 0.0
	var want := pivot + back * TP_DISTANCE * cos(pitch) + Vector3(0, -sin(pitch) * TP_DISTANCE + 0.35, 0)
	var query := PhysicsRayQueryParameters3D.create(pivot, want)
	query.exclude = [local_player.get_rid()]
	query.collision_mask = 1
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	var at: Vector3 = want if hit.is_empty() else pivot.lerp(hit["position"], 0.85)
	tp_camera.global_position = at
	if not at.is_equal_approx(pivot):
		tp_camera.look_at(pivot, Vector3.UP)
	if not tp_camera.current:
		tp_camera.current = true


func _build_self_rat() -> void:
	if self_rat != null:
		return
	self_rat = RatAvatar.new()  # properties before add_child (CLAUDE.md §5)
	self_rat.name = "MyRat"
	self_rat.house = self
	self_rat.peer_id = multiplayer.get_unique_id()
	self_rat.is_self = true
	self_rat.dress_as(self_rat.peer_id)
	add_child(self_rat)
	self_rat.visible = false
	tp_camera = Camera3D.new()
	tp_camera.name = "ThirdPersonCamera"
	tp_camera.fov = 70.0
	add_child(tp_camera)


## I've been pushed over (shove.gd): I watch my own rat fly.
func fall_over(dir: Vector3, flight := Shove.FLIGHT_SECONDS, down := Shove.DOWN_SECONDS, turns := RatAvatar.FLIP_TURNS) -> void:
	_build_self_rat()
	if local_player and is_instance_valid(local_player):
		self_rat.position = local_player.global_position
		self_rat.rotation.y = local_player.rotation.y
	self_rat.set_process(true)
	self_rat.tumble(dir, flight, down, turns)


func _update_zone(force: bool) -> void:
	if local_player == null or not is_instance_valid(local_player):
		return
	var zone := zone_at(local_player.global_position)
	if zone == -1:
		zone = _local_zone if _local_zone != -1 else local_room()
	var zone_changed := zone != _local_zone
	_local_zone = zone
	if zone_changed:
		_set_handset_layer()
		VoiceChannel.set_hall_active(zone == HALL_ZONE)
		local_zone_changed.emit(zone)
	refresh_visibility(force or zone_changed)


## Recomputes what's drawn. Called every frame (cheap: only applies on
## change) and by house_doors.gd when a door opens.
func refresh_visibility(force := false) -> void:
	var me := _local_zone
	var my_room_open: bool = me != HALL_ZONE and door_nodes.has(me) and door_nodes[me].is_open()
	var in_hall_view: bool = me == HALL_ZONE or my_room_open or is_spectating()
	var key := ""
	var shown := {}
	for n in room_nodes:
		var seen: bool = n == me or (door_nodes[n].is_open() and in_hall_view)
		shown[n] = seen
		key += "1" if seen else "0"
	key += "1" if in_hall_view else "0"
	key += str(me)
	if key == _visible_key and not force:
		return
	_visible_key = key
	$Hall.visible = in_hall_view
	for n in room_nodes:
		if shown[n]:
			_furnish_now(n)
		room_nodes[n].visible = shown[n]
		if _room_lamps.has(n):
			_room_lamps[n].shadow_enabled = n == me and VideoSettings.shadows()
		for light in _secondary_lights(n):
			light.visible = n == me
		_set_zone_audible(room_nodes[n], shown[n])
		if _remote_bells.has(n):
			_set_bell_audible(_remote_bells[n], shown[n])
	_set_zone_audible($Hall, in_hall_view)
	if avatars:
		avatars.refresh_visibility()


## Sound follows sight: a zone that isn't drawn isn't heard (its tubes,
## TV, fan, clock... ambient_player.gd).
func _set_zone_audible(root: Node, on: bool) -> void:
	for p in root.find_children("Ambient_*", "AudioStreamPlayer3D", true, false):
		p.set_audible(on)


# =======================================================================
# Other players' phones: ringing in their room (heard when it's drawn)
# =======================================================================

var _remote_bells: Dictionary = {}  # room number -> AudioStreamPlayer3D


func _on_roster_status(peer_id: int, state: int) -> void:
	if peer_id == multiplayer.get_unique_id() or not NetworkManager.players.has(peer_id):
		return
	var room := int(NetworkManager.players[peer_id].get("room", -1))
	if not room_nodes.has(room):
		return
	if state == CallManager.State.RINGING:
		if _remote_bells.has(room):
			return
		_furnish_now(room)  # it rings from the phone itself
		var phone: Node3D = null
		for node in room_nodes[room].find_children("*", "StaticBody3D", true, false):
			if node.is_in_group("interactable_phone"):
				phone = node
		var bell := AudioStreamPlayer3D.new()
		bell.name = "RemoteBell"
		AudioManager.configure(bell, "phone_bell")
		bell.unit_size = 2.5
		bell.max_distance = 22.0
		(phone if phone else room_nodes[room]).add_child(bell)
		_set_bell_audible(bell, room_nodes[room].visible)
		_remote_bells[room] = bell
	elif _remote_bells.has(room):
		_remote_bells[room].queue_free()
		_remote_bells.erase(room)


## Rings while its room is drawn; restarts at the top of a ring when seen.
func _set_bell_audible(bell: AudioStreamPlayer3D, on: bool) -> void:
	if on and not bell.playing:
		bell.play()
	elif not on and bell.playing:
		bell.stop()


func remote_bell_rooms() -> Array:
	return _remote_bells.keys()


## The handset in the local player's hand (handset_view.gd, under the
## camera) is lit by the zone the player stands in.
func _set_handset_layer() -> void:
	if _handset == null or not is_instance_valid(_handset):
		_handset = local_player.find_child("HandsetView", true, false) as Node3D
	if _handset:
		_set_layers(_handset, zone_bit(_local_zone), false)
