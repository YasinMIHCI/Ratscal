extends RefCounted
## Surprise events (2026-12-29): now and then a round comes with a twist —
## helium voices, a power cut, giant heads, double points... The point is that
## the same mini-game doesn't play the same way twice in an evening (the first
## complaint players make about this kind of game is repetition,
## docs/AUDIT_2026-12.md).
##
## The SERVER draws it with the round (GameManager._srv_draw_event: host's
## option "events", CHANCE per round, never in the first round, never the same
## twice in a row; the LAST round is always "double") and syncs it in
## state["event"]. Each peer then applies its own part: event_fx.gd, added by
## the player controller in every mini-game. Only "double" touches the score,
## in one place, on the server (GameManager._srv_finish_round).
##
## Everything here is static and pure.

const CHANCE := 0.4

## House games where everyone meets in the hall / walks around.
const HALL := ["Game_E", "Game_I", "Game_J", "Game_K", "Game_M", "Game_O", "Game_Q", "Game_R"]
## Games played on the phone from one's room.
const PHONE := ["Game_A", "Game_C", "Game_F", "Game_G", "Game_H", "Game_L", "Game_O", "Game_P"]

## id -> {title, text, games (where it makes sense; [] = everywhere), not}.
const EVENTS := {
	"double": {"title": "POINTS DOUBLÉS", "text": "Tout compte deux fois : les gains... et les pertes.", "games": [], "not": []},
	"helium": {"title": "FUITE D'HÉLIUM", "text": "Toutes les voix montent dans les aigus.",
		"games": ["Game_A", "Game_C", "Game_E", "Game_F", "Game_G", "Game_H", "Game_I", "Game_J", "Game_K", "Game_L", "Game_M", "Game_O", "Game_P", "Game_Q", "Game_R"], "not": []},
	"monster": {"title": "VOIX DE PARRAIN", "text": "Toutes les voix descendent à la cave.",
		"games": ["Game_A", "Game_C", "Game_E", "Game_F", "Game_G", "Game_H", "Game_I", "Game_J", "Game_K", "Game_L", "Game_M", "Game_O", "Game_P", "Game_Q", "Game_R"], "not": []},
	"big_heads": {"title": "GROSSES TÊTES", "text": "Ils ont pris le melon. Tous.", "games": HALL, "not": []},
	"mini_rats": {"title": "RATS DE POCHE", "text": "Les autres ont rétréci au lavage.", "games": ["Game_E", "Game_I", "Game_J", "Game_K", "Game_O", "Game_Q", "Game_R"], "not": []},
	"blackout": {"title": "PANNE DE COURANT", "text": "Quelqu'un n'a pas payé la facture. Lampe torche obligatoire.",
		"games": [], "not": ["Game_F", "Game_B", "Game_Q", "Game_R"]},
	"noir": {"title": "FILM NOIR", "text": "Le motel passe en noir et blanc.", "games": [], "not": ["Game_F", "Game_Q", "Game_R"]},
	"moon": {"title": "GRAVITÉ LUNAIRE", "text": "Sautez : vous verrez bien quand vous redescendrez.", "games": HALL, "not": []},
	"coffee": {"title": "CAFÉ SERRÉ", "text": "Tout le monde court une fois et demie plus vite.", "games": ["Game_K", "Game_M", "Game_O", "Game_R"], "not": []},
	"free_calls": {"title": "FORFAIT ILLIMITÉ", "text": "Les appels ne sont plus coupés au bout de 15 s.", "games": PHONE, "not": []},
}

const COFFEE_SPEED := 1.5
const MOON_GRAVITY := 0.22
const HELIUM_PITCH := 1.5
const MONSTER_PITCH := 0.68


static func title(id: String) -> String:
	return EVENTS[id]["title"] if EVENTS.has(id) else ""


static func text(id: String) -> String:
	return EVENTS[id]["text"] if EVENTS.has(id) else ""


## The events that make sense in `game_id`, without the last one played.
static func possible(game_id: String, last: String) -> Array:
	var out: Array = []
	for id in EVENTS:
		var e: Dictionary = EVENTS[id]
		if id != last and not e["not"].has(game_id) and (e["games"].is_empty() or e["games"].has(game_id)):
			out.append(id)
	return out


## The event of round `round_number` ("" = none): see the header.
static func draw(game_id: String, round_number: int, total_rounds: int, last: String, rng: RandomNumberGenerator) -> String:
	if round_number >= total_rounds:
		return "double"
	if round_number <= 1 or rng.randf() >= CHANCE:
		return ""
	var choices := possible(game_id, last)
	return choices[rng.randi_range(0, choices.size() - 1)] if not choices.is_empty() else ""


static func multiplier(id: String) -> int:
	return 2 if id == "double" else 1
