extends RefCounted
## The owner's easter egg (2026-10-19): a player named "skydream" (or any
## variant: SkyDream, sky_dream, Skydreamer, 5kydr34m, skyyydream...),
## "joss" or "josselain" plays with the screen upside down
## (flip_screen.gd, added by player_look.gd). Local only: it's YOUR name
## that flips YOUR screen; nothing is networked.

## Names reduced by normalize() (letters only, no doubled letters).
const CONTAINS := ["skydream", "skidream", "skydrem", "skidrem", "skydrm"]
const EXACT := ["jos", "joselain", "joselin", "joslain", "joselyn"]
const LEET := {"0": "o", "1": "i", "3": "e", "4": "a", "5": "s", "7": "t", "8": "b", "@": "a", "$": "s", "!": "i"}
const ACCENTS := {"à": "a", "â": "a", "ä": "a", "é": "e", "è": "e", "ê": "e", "ë": "e", "î": "i", "ï": "i",
	"ô": "o", "ö": "o", "ù": "u", "û": "u", "ü": "u", "ÿ": "y", "ç": "c"}


static func is_flipped(player_name: String) -> bool:
	var n := normalize(player_name)
	if n.is_empty():
		return false
	for key in CONTAINS:
		if n.contains(key):
			return true
	return n in EXACT


## Lowercase, leetspeak and accents read as letters, everything else
## dropped, runs of the same letter collapsed: "Jo$$_ElAiN" -> "joselain".
static func normalize(player_name: String) -> String:
	var out := ""
	for ch in player_name.to_lower():
		ch = LEET.get(ch, ACCENTS.get(ch, ch))
		if ch < "a" or ch > "z":
			continue
		if out.right(1) == ch:
			continue
		out += ch
	return out
