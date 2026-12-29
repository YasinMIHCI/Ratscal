extends RefCounted
## One color per player, the same everywhere (2026-12-29: in the hall every
## rat looked the same): the jacket, the name above the head, the scoreboard,
## the recap, the podium. It comes from the player's room number, which the
## server already gives out uniquely (1..8): nothing more to sync, and never
## two players with the same one.
##
## No leak: "La radio" hides who is behind a SECRET room (it isn't the lobby
## room this uses, and there are no rats there), "Le clown" replaces the whole
## outfit.

## [name, color on the UI (bright), color of the jacket (cloth)], room 1..8.
const COLORS := [
	["rouge", Color("ff5468"), Color("8f1626")],
	["bleu", Color("5aa9ff"), Color("1d4a94")],
	["vert", Color("63d97b"), Color("1f6e36")],
	["jaune", Color("ffd24a"), Color("a87a0c")],
	["violet", Color("bd8aff"), Color("55278f")],
	["orange", Color("ff9850"), Color("a8480c")],
	["turquoise", Color("4fe0d2"), Color("0f7471")],
	["blanc", Color("f3ead9"), Color("a39c8d")],
]


static func _index(peer_id: int) -> int:
	var room := int(NetworkManager.players.get(peer_id, {}).get("room", 0))
	if room < 1:
		# Someone who left: the room they had.
		room = int(GameManager.state.get("looks", {}).get(str(peer_id), {}).get("room", 0))
	return posmod(room - 1, COLORS.size())


## For text and UI.
static func of(peer_id: int) -> Color:
	return COLORS[_index(peer_id)][1]


## For cloth.
static func jacket(peer_id: int) -> Color:
	return COLORS[_index(peer_id)][2]


static func of_room(room: int) -> Color:
	return COLORS[posmod(room - 1, COLORS.size())][1]


static func jacket_of_room(room: int) -> Color:
	return COLORS[posmod(room - 1, COLORS.size())][2]
