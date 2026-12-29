extends RefCounted
## Where everything goes in the room (6 x 5 m, centered on the origin,
## north = -z). Static functions only:
##     const DecorLayout := preload("res://scripts/decor/decor_layout.gd")
##
##   furnish_standard_room() — every scene with a player (room.tscn and the
##       mini-games): the phone corner plus furniture along the walls and in
##       the corners. Keeps FREE: the middle of the room (mini-game
##       interactables), the south wall between x = -1.2 and 1.2 (the Two
##       Buttons' rules sheet), the walk from spawn (0, 0, 1.6) to the phone
##       and to the door (east wall, z = 1).
##   furnish_lounge() — room.tscn only: sofa, coffee table, answering
##       machine, big portrait, along the south wall.
##
## Lights: the standard room has 6 (lamp spot (shadowed) + fill, TV, tube,
## door sconce, floor lamp), the lounge adds the table lamp; a mini-game may
## add 2 visible lights at most so no mesh gets more than 8 (CLAUDE.md §8 —
## the Two Buttons: picture light + a button's flash light while it flashes;
## the slot machine: its own glow, which its jackpot flashes animate).

const DecorKit := preload("res://scripts/decor/decor_kit.gd")
const DecorProps := preload("res://scripts/decor/decor_props.gd")
const DecorFurniture := preload("res://scripts/decor/decor_furniture.gd")
const B := DecorKit
const P := DecorProps
const F := DecorFurniture

const NORTH := -2.5
const SOUTH := 2.5
const EAST := 3.0
const WEST := -3.0


## Returns the room's door (room_door.gd); `room_number` > 0 puts the brass
## number on its hall side (the shared house, scripts/house/).
static func furnish_standard_room(parent: Node3D, room_number := 0) -> Node3D:
	var door := room_door(parent, room_number)
	for part in FURNITURE_PARTS:
		furnish_part(parent, part)
	return door


## The door on the east wall and the sign pinned on its leaf.
static func room_door(parent: Node3D, room_number := 0) -> Node3D:
	var door = P.door(parent, Vector3(EAST, 0, B.DOOR_CENTER_Z), -PI / 2.0, room_number)  # room_door.gd
	P.pinned_paper(door.hinge, Vector3(B.DOOR_SIZE.x / 2.0, 1.45, 0.02), Vector3(0, 0, 0.04), Vector2(0.32, 0.22),
		"PAS DE\nDÉMARCHAGE\nTÉLÉPHONIQUE !", 30, 51.0)
	return door


## Everything else, in slices of ~10 ms: the shared house builds the rooms
## nobody sees yet one slice per frame (house.gd).
const FURNITURE_PARTS := 4

static func furnish_part(parent: Node3D, part: int) -> void:
	match part:
		0: _phone_corner(parent)
		1: _west_side(parent)
		2: _east_side(parent)
		3: _ceiling(parent)


static func _west_side(parent: Node3D) -> void:
	# North-west corner: the bookshelf.
	F.bookshelf(parent, Vector3(-2.35, 0, NORTH + 0.17))

	# West wall: the scammer's desk under the cork board, its chair pulled
	# out, papers on the floor; the radiator and the stopped clock.
	F.writing_desk(parent, Vector3(WEST + 0.31, 0, -0.45), PI / 2.0)
	F.chair(parent, Vector3(-2.1, 0, -0.3), -PI / 2.0 + 0.35)
	F.corkboard(parent, Vector3(WEST + 0.005, 1.55, -0.45), PI / 2.0)
	P.fluorescent_tube(parent, Vector3(WEST + 0.01, 2.25, -0.45), PI / 2.0, 0.8)
	F.radiator(parent, Vector3(WEST + 0.03, 0, 0.85), PI / 2.0)
	F.wall_clock(parent, Vector3(WEST + 0.005, 2.0, 0.85), PI / 2.0)
	F.wall_outlet(parent, Vector3(WEST + 0.005, 0.3, 0.3), PI / 2.0)
	F.loose_paper(parent, Vector3(-2.0, 0.003, -0.95), Vector3(-PI / 2.0, 0.5, 0), Vector2(0.21, 0.29), 31.0)
	F.loose_paper(parent, Vector3(-1.8, 0.004, 0.15), Vector3(-PI / 2.0, -0.9, 0), Vector2(0.21, 0.29), 32.0,
		"Mme Ginette\n- petit-fils ?\n- 2000 F", 26)

	# South-west corner: archive boxes.
	F.cardboard_boxes(parent, Vector3(-2.62, 0, 2.15), PI / 2.0)


static func _east_side(parent: Node3D) -> void:
	# North-east: bin and dying plant next to the buffet, velvet armchair
	# and floor lamp in the corner, photos and calendar on the east wall.
	F.waste_bin(parent, Vector3(1.3, 0, -2.2))
	F.potted_plant(parent, Vector3(1.72, 0, -2.22))
	F.floor_lamp(parent, Vector3(2.72, 0, -2.22))
	F.armchair(parent, Vector3(2.35, 0, -1.35), -0.9)
	F.side_table(parent, Vector3(2.68, 0, -0.45))
	F.ashtray(parent, Vector3(2.62, 0.55, -0.5))
	F.mug(parent, Vector3(2.75, 0.55, -0.35))
	F.framed_photo(parent, Vector3(EAST - 0.005, 1.8, -1.95), -PI / 2.0, Vector2(0.26, 0.34), 41.0)
	F.framed_photo(parent, Vector3(EAST - 0.005, 1.6, -1.45), -PI / 2.0, Vector2(0.22, 0.28), 42.0)
	F.calendar(parent, Vector3(EAST - 0.005, 1.55, -0.45), -PI / 2.0)
	F.wall_outlet(parent, Vector3(EAST - 0.005, 0.3, -0.9), -PI / 2.0)

	# By the door: light switch, coat rack.
	F.light_switch(parent, Vector3(EAST - 0.005, 1.15, 0.33), -PI / 2.0)
	F.coat_rack(parent, Vector3(2.6, 0, 2.05))


static func _ceiling(parent: Node3D) -> void:
	# Ceiling: pipes, a lazy fan, smoke detector, cobwebs in three corners.
	var h := B.ROOM_SIZE.y
	F.ceiling_pipes(parent)
	F.ceiling_fan(parent, Vector3(0, h, 0.9))
	F.smoke_detector(parent, Vector3(1.4, h, 0.4))
	F.cobweb(parent, Vector3(WEST, h, NORTH), Vector2(1, 1), 0.8, 1.0)
	F.cobweb(parent, Vector3(EAST, h, SOUTH), Vector2(-1, -1), 0.7, 2.0)
	F.cobweb(parent, Vector3(WEST, h, SOUTH), Vector2(1, -1), 0.6, 3.0)


## Phone corner on the north wall (buffet, red phone under its lamp, CRT,
## handwritten note, poster) and the worn rug.
static func _phone_corner(parent: Node3D) -> void:
	var buffet_z := NORTH + P.BUFFET_DEPTH / 2.0 + 0.02
	P.buffet(parent, Vector3(0, 0, buffet_z))
	P.rotary_phone(parent, Vector3(0, P.BUFFET_HEIGHT, buffet_z + 0.04))
	P.hanging_lamp(parent, Vector3(0, B.ROOM_SIZE.y, buffet_z + 0.2), 0.75)
	P.crt_tv(parent, Vector3(0.64, P.BUFFET_HEIGHT, buffet_z + 0.02), -0.25)
	P.pinned_paper(parent, Vector3(-0.78, 1.46, NORTH + 0.01), Vector3(0, 0, 0.05), Vector2(0.46, 0.6),
		"1. ne donne jamais\n    ton code\n2. parle, mens, gagne\n3. t'as entendu ça ?..\n4. DÉCROCHE LE\n    (TÉLÉPHONE) !\n5. ne fais confiance\n    à pers",
		40, 2.0)
	P.lost_cat_poster(parent, Vector3(0.06, 1.66, NORTH + 0.01), Vector3(0, 0, -0.03))
	B.merged(parent, [[B.box(Vector3(2.4, 0.01, 1.6)), B.xf(Vector3(0, 0.005, -0.5))]],
		B.plain(Color(0.2, 0.06, 0.08), 1.0), "Rug")


## room.tscn only (the mini-games use the south wall and the middle).
static func furnish_lounge(parent: Node3D) -> void:
	F.sofa(parent, Vector3(-1.38, 0, SOUTH - 0.42), PI)
	F.coffee_table(parent, Vector3(-1.38, 0, 1.05))
	B.merged(parent, [[B.box(Vector3(2.2, 0.008, 1.4)), B.xf(Vector3(-1.38, 0.004, 1.2))]],
		B.plain(Color(0.08, 0.12, 0.13), 1.0), "LoungeRug")
	F.framed_photo(parent, Vector3(-1.38, 1.65, SOUTH - 0.005), PI, Vector2(0.75, 0.52), 5.0)
	F.side_table(parent, Vector3(0.15, 0, 2.25))
	F.answering_machine(parent, Vector3(0.1, 0.55, 2.18), PI + 0.3)
	F.table_lamp(parent, Vector3(0.22, 0.55, 2.36))
	F.wall_outlet(parent, Vector3(0.6, 0.3, SOUTH - 0.005), PI)
