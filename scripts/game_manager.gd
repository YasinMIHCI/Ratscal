extends Node
## GameManager
##
## Server-authoritative match loop controller: lobby readiness, game-pool
## selection, the 10-round loop, scores, and the LOBBY -> GAME_ROUND ->
## SCOREBOARD -> FINAL_RESULTS state machine. Same shape as CallManager:
## the SERVER (always peer 1 — the host, in this project's topology, see
## NetworkManager) owns the real state in `_state`; every peer keeps a
## mirrored read-only copy in `state`, refreshed by `_sync_state` broadcasts.
##
## This file has NO UI and doesn't touch the SceneTree's current scene
## except to call change_scene_to_file() into/out of a mini-game — see
## game_ui.gd for the CanvasLayer that reads `state`/signals below and
## draws the Lobby / Scoreboard / Final Results screens.
##
## ---------------------------------------------------------------------
## PLUGGING IN A REAL MINI-GAME LATER
## ---------------------------------------------------------------------
## A mini-game is any scene that, on ITS SERVER-SIDE instance only, ends by
## calling:
##
##     GameManager.finish_round({peer_id: points, ...})
##
## with one entry per player who should score this round (omitted players
## score 0). That's the entire contract — the mini-game doesn't need to
## know about rounds, scores-so-far, or how many peers are connected.
## MINIGAME_SCENES below maps each pool id to its .tscn path; add your
## real scene's path there once it exists and MINIGAME_PLACEHOLDER goes
## away on its own (nothing else references it by name).

signal state_changed
signal match_start_failed(reason: String)

const RoundEvents := preload("res://scripts/round_events.gd")
const MatchAwards := preload("res://scripts/match_awards.gd")

## TUTORIAL (2026-10-19, owner): before each round, when the host turned
## the option on in the lobby, TUTORIAL_SECONDS in room.tscn showing the next
## game's rules (MINIGAME_RULES), then GAME_ROUND. Added LAST: the other
## values keep their numbers.
## INTRO (2026-10-20, owner, docs/PROMPT_CINEMATIQUE.md): when the host's
## option is on, DÉMARRER first sends everyone to the intro cinematic
## (INTRO_SCENE, 30 s, local to each player, skippable); the first round
## starts once EVERY player has finished or skipped it (request_intro_done),
## when the last one who hadn't leaves, or after the safety limit
## (INTRO_SECONDS + INTRO_MARGIN_SECONDS). Appended after TUTORIAL, for the
## same reason.
enum MatchState { LOBBY, GAME_ROUND, SCOREBOARD, FINAL_RESULTS, TUTORIAL, INTRO }

## The default match length. The host picks one of ROUND_CHOICES in the
## lobby (2026-11-16): read total_rounds(), not this constant.
const TOTAL_ROUNDS := 10
const ROUND_CHOICES := [5, 10, 15]
const MIN_PLAYERS := 2
## 30 s to read (owner 2026-10-24: "plus de temps pour lire"); every player
## may vote PASSER, the round starts once TUTORIAL_SKIP_RATIO of them did.
const TUTORIAL_SECONDS := 30.0
const TUTORIAL_SKIP_RATIO := 0.8
const INTRO_SECONDS := 30.0
## The safety limit's margin over the cinematic: loading the scene, a slow PC.
const INTRO_MARGIN_SECONDS := 12.0
const INTRO_SCENE := "res://scenes/intro_cinematic.tscn"
## The scoreboard goes on by itself (2026-12-29: waiting for the host's click
## was dead time): everyone may say PRÊT, the next round starts as soon as all
## did, at the latest SCOREBOARD_SECONDS after it appeared. The host's button
## still skips it at once. Headless (the dev tests): no limit, unless a test
## sets scoreboard_auto_seconds.
const SCOREBOARD_SECONDS := 25.0
## The host's last choice for the tutorial option (user://settings.cfg).
const SETTINGS_PATH := "user://settings.cfg"

## Placeholder pool. Add a real id -> real .tscn path here when a mini-game
## exists; every id in here shows up as a toggle on the lobby screen.
const MINIGAME_SCENES := {
	"Game_A": "res://scenes/minigame_two_buttons.tscn",
	"Game_B": "res://scenes/minigame_slot_machine.tscn",
	"Game_C": "res://scenes/minigame_pair_impair.tscn",
	"Game_D": "res://scenes/minigame_radio.tscn",
	"Game_E": "res://scenes/minigame_roulette.tscn",
	"Game_F": "res://scenes/minigame_clown.tscn",
	"Game_G": "res://scenes/minigame_pair.tscn",
	"Game_H": "res://scenes/minigame_middle.tscn",
	"Game_I": "res://scenes/minigame_vote_good.tscn",
	"Game_J": "res://scenes/minigame_vote_bad.tscn",
	"Game_K": "res://scenes/minigame_bomb.tscn",
	"Game_L": "res://scenes/minigame_blackjack.tscn",
	"Game_M": "res://scenes/minigame_chairs.tscn",
	"Game_N": "res://scenes/minigame_imitator.tscn",
	"Game_O": "res://scenes/minigame_heist.tscn",
	"Game_P": "res://scenes/minigame_undercover.tscn",
	"Game_Q": "res://scenes/minigame_truth.tscn",
	"Game_R": "res://scenes/minigame_ghost_phone.tscn",
}
## Games that make no sense below this many players (2026-12-29): out of the
## bag while there are fewer (playable()), the lobby's tile says so.
const MINIGAME_MIN_PLAYERS := {"Game_O": 3, "Game_P": 4, "Game_Q": 3, "Game_R": 3}
## What the lobby / scoreboard print for each pool id (game_name()).
const MINIGAME_NAMES := {
	"Game_A": "Les deux boutons",
	"Game_B": "Machine à sous",
	"Game_C": "Pair ou impair",
	"Game_D": "La radio",
	"Game_E": "La roulette russe",
	"Game_F": "Le clown",
	"Game_G": "On fait la paire",
	"Game_H": "Le nombre du milieu",
	"Game_I": "Le vote bienveillant",
	"Game_J": "Le vote malveillant",
	"Game_K": "La patate chaude",
	"Game_L": "Le Black Jack du rat",
	"Game_M": "Les chaises musicales",
	"Game_N": "L'imitateur",
	"Game_O": "Casse du fromage",
	"Game_P": "Le mot de travers",
	"Game_Q": "Vérité ou arnaque",
	"Game_R": "Sonnerie fantôme",
}
## Pool id -> its pixel-art icon, 24x24, drawn at 3x with nearest filtering
## (lobby tiles, scoreboard). Made by scripts/dev/make_game_icons.py.
const MINIGAME_ICONS := {
	"Game_A": "res://assets/icons/games/two_buttons.png",
	"Game_B": "res://assets/icons/games/slot_machine.png",
	"Game_C": "res://assets/icons/games/pair_impair.png",
	"Game_D": "res://assets/icons/games/radio.png",
	"Game_E": "res://assets/icons/games/roulette.png",
	"Game_F": "res://assets/icons/games/clown.png",
	"Game_G": "res://assets/icons/games/pair.png",
	"Game_H": "res://assets/icons/games/middle.png",
	"Game_I": "res://assets/icons/games/vote_good.png",
	"Game_J": "res://assets/icons/games/vote_bad.png",
	"Game_K": "res://assets/icons/games/bomb.png",
	"Game_L": "res://assets/icons/games/blackjack.png",
	"Game_M": "res://assets/icons/games/chairs.png",
	"Game_N": "res://assets/icons/games/imitator.png",
	"Game_O": "res://assets/icons/games/heist.png",
	"Game_P": "res://assets/icons/games/undercover.png",
	"Game_Q": "res://assets/icons/games/truth.png",
	"Game_R": "res://assets/icons/games/ghost_phone.png",
}
## Pool id -> what scored in that mini-game, shown on the final recap
## (game_ui.gd, one page per round): "+5 a survécu".
const MINIGAME_REASONS := {
	"Game_A": "points des manches",
	"Game_B": "gains de la machine",
	"Game_C": "+2 pair / -2 impair",
	"Game_D": "+5 le plus juste",
	"Game_E": "+5 a survécu",
	"Game_F": "+5 a trouvé le clown",
	"Game_G": "+2 paire réciproque",
	"Game_H": "+3 le plus proche",
	"Game_I": "+2 le plus voté",
	"Game_J": "-2 le plus voté",
	"Game_K": "-3 explosé / +2 survécu",
	"Game_L": "+3 le plus proche de 21",
	"Game_M": "+1 par manche, +3 au dernier",
	"Game_N": "+3 la meilleure imitation",
	"Game_O": "+1 par fromage chez soi",
	"Game_P": "intrus démasqués ou intrus vivant",
	"Game_Q": "+1 par rat berné, +1 si juste",
	"Game_R": "+2 décroché / -2 explosé",
}
## Pool id -> how to play, shown during the TUTORIAL phase (one line each).
## Keep in sync with the games' constants when their rules change.
const MINIGAME_RULES := {
	"Game_A": [
		"5 manches de 30 s. Chaque manche, vous êtes en COUPLE avec un autre joueur (affiché sur la bulle).",
		"Bouton VERT = coopérer, bouton ROUGE = trahir ({interact} devant le bouton).",
		"Les deux coopèrent : +2 chacun. Un seul trahit : +4 pour lui, 0 pour l'autre. Les deux trahissent : 0.",
		"Pas de choix : 0 pour vous, +1 pour votre partenaire.",
		"Téléphonez à votre partenaire pour négocier... ou mentir.",
	],
	"Game_B": [
		"45 s. {interact} sur la machine : vous tirez le levier, autant de fois que vous voulez.",
		"Chaque tirage donne de -5 à +5.",
		"Seul votre DERNIER tirage compte. Ne jamais jouer = 0.",
	],
	"Game_C": [
		"Vous êtes enfermé dans votre chambre. {interact} sur VOTRE porte pour sortir (c'est définitif).",
		"À 0:00, on compte les portes ouvertes.",
		"Nombre PAIR : +2 pour ceux qui sont sortis. IMPAIR : -2 pour eux. Porte fermée : 0.",
		"Mettez-vous d'accord au téléphone... ou pas.",
	],
	"Game_D": [
		"Chacun reçoit une chambre SECRÈTE. Le téléphone devient anonyme, les voix sont déguisées.",
		"Appelez les chambres et devinez qui se cache derrière chacune.",
		"{interact} sur la radio : votre fiche de réponses, modifiable jusqu'à 0:00.",
		"Le plus de bonnes réponses : +5 (égalité : tous).",
	],
	"Game_E": [
		"Tout le monde dans le hall. Un revolver, 6 chambres, UNE balle.",
		"Le porteur tire sur lui-même ({shoot_self}) ou sur un rat (viser + {interact}). 10 s par tir.",
		"À blanc sur soi : il garde le pistolet. Sur un autre : le pistolet passe à celui-ci.",
		"Les morts retournent dans leur chambre et ne téléphonent qu'aux morts.",
		"Dernier survivant : +5.",
	],
	"Game_F": [
		"Tout le monde est déguisé en clown, tous pareils... sauf UN (3 détails différents).",
		"Le miroir derrière vous montre votre tenue : comparez-la au téléphone.",
		"{interact} sur la radio : désignez le clown différent (vous-même compris).",
		"Trouvé : +5.",
	],
	"Game_G": [
		"Enfermé dans votre chambre. {interact} sur la radio : choisissez UN autre joueur.",
		"Si vous vous êtes choisis l'un l'autre : +2 chacun. Sinon : 0.",
		"Mettez-vous d'accord au téléphone... ou promettez à plusieurs.",
	],
	"Game_H": [
		"Enfermé dans votre chambre. {interact} sur la radio : donnez un nombre entre -100 et 100.",
		"À 0:00, on calcule la MOYENNE de tous les nombres donnés.",
		"Le plus proche de la moyenne : +3 (égalité : tous).",
	],
	"Game_I": [
		"Tout le monde dans le hall. Visez un rat + {interact} pour voter pour lui.",
		"Les votes s'affichent sous les noms. Changeable jusqu'à 0:00, pas pour soi-même.",
		"Le plus voté : +2.",
	],
	"Game_J": [
		"Tout le monde dans le hall. Visez un rat + {interact} pour voter contre lui.",
		"Les votes s'affichent sous les noms. Changeable jusqu'à 0:00, pas pour soi-même.",
		"Le plus voté : -2.",
	],
	"Game_K": [
		"Chacun dans sa chambre, portes fermées. Dans ce jeu, E ouvre N'IMPORTE QUELLE porte.",
		"Un joueur a une bombe à mèche SECRÈTE (20 à 40 s). Approchez-vous d'un rat, visez-le + {interact} : elle est à lui.",
		"Pas de retour immédiat à celui qui vous l'a donnée (3 s).",
		"Elle explose dans vos mains : -3, vous êtes brûlé — et tous ceux à moins de 2,5 m aussi ! Plusieurs bombes (une de moins que de joueurs, 3 max).",
		"Jamais brûlé à la fin : +2.",
	],
	"Game_L": [
		"Enfermé dans votre chambre. {interact} sur la radio : votre main (2 cartes au départ).",
		"TIRER une carte ou RESTER. Plus de 21 : sauté (0). As = 1 ou 11, figures = 10.",
		"ÉCHANGER : proposez une de vos cartes à un joueur, il vous en donne une des siennes (ou refuse). Négociez au téléphone !",
		"2 min. Le plus proche de 21 sans dépasser : +3 (21 pile : +4). Égalité : tous.",
	],
	"Game_M": [
		"Tout le monde dans le hall, autour des chaises : une chaise de moins que de rats.",
		"Pendant la musique, MARCHEZ (immobile = éliminé). Une chaise pendant la musique = éliminé !",
		"Quand elle s'arrête : {interact} sur une chaise libre, vite !",
		"Le dernier debout est éliminé, une chaise s'en va, manche suivante.",
		"+1 par manche survécue, +3 au dernier rat en jeu.",
	],
	"Game_N": [
		"Tout le monde est sur la radio. Un bruit passe : à tour de rôle, REFAITES-LE AVEC LA BOUCHE.",
		"Seul celui qui passe a le micro ouvert, les autres sont coupés.",
		"Le juge (un autre à chaque manche) ne sait pas qui passe : il choisit le meilleur. +3 pour lui, +1 pour le juge.",
		"À 2 joueurs : l'autre doit deviner le bruit. Trouvé : +2 chacun.",
	],
	"Game_O": [
		"3 fromages dans chaque chambre, toutes les portes ouvertes. {interact} pour en voler UN, puis ramenez-le chez vous.",
		"Chez vous, {interact} sur votre porte la referme. De l'extérieur, vous seul pouvez la rouvrir.",
		"Des livraisons tombent dans le hall : premier arrivé, premier servi.",
		"{shove} pour pousser un voleur : il lâche tout.",
		"À 0:00 : +1 par fromage dans votre chambre.",
	],
	"Game_P": [
		"Tout le monde a le même mot, sauf l'INTRUS qui en a un proche... et ne le sait pas. MISTER WHITE n'a aucun mot.",
		"30 s par manche : comparez au téléphone sans dire votre mot, et votez ({interact} sur la radio) quand vous voulez.",
		"Le plus voté est éliminé (égalité : personne). Mister White éliminé peut encore gagner en tapant le bon mot.",
		"+1 par intrus démasqué, +1 s'ils le sont tous. Intrus ou Mister White vivant à la fin : +4.",
	],
	"Game_Q": [
		"À tour de rôle, un rat reçoit une question... et l'ordre secret de dire la vérité ou de mentir.",
		"Il répond à voix haute, dans le hall. Placez-vous côté VÉRITÉ ou côté ARNAQUE avant la fin.",
		"{shove} pour pousser quelqu'un du mauvais côté : tout est permis.",
		"Bon côté : +1. Le menteur (ou l'honnête) : +1 par rat berné.",
	],
	"Game_R": [
		"Panne de courant ! Un téléphone sonne dans une des chambres : trouvez-le À L'OREILLE.",
		"Le premier qui décroche ({interact}) : +2. {shove} pour pousser les autres.",
		"Un appel sur quatre est PIÉGÉ : -2, et ça fait très mal. De tout près, un appel piégé fait tic-tac...",
	],
}
## Pool id -> the goal in a few words, stamped when the round starts
## (round_juice.gd) and first on the tutorial screen.
const MINIGAME_GOALS := {
	"Game_A": "Coopérez... ou trahissez votre partenaire",
	"Game_B": "Seul le dernier tirage compte",
	"Game_C": "Sortez... si vous êtes un nombre pair",
	"Game_D": "Devinez qui se cache derrière chaque chambre",
	"Game_E": "Soyez le dernier rat debout",
	"Game_F": "Trouvez le clown différent",
	"Game_G": "Choisissez quelqu'un qui vous choisit",
	"Game_H": "Visez la moyenne de tout le monde",
	"Game_I": "Faites-vous élire : +2 au plus voté",
	"Game_J": "Faites voter contre un autre : -2",
	"Game_K": "Refilez la bombe avant qu'elle saute",
	"Game_L": "Approchez 21 sans dépasser",
	"Game_M": "Marchez, puis asseyez-vous dès le silence",
	"Game_N": "Refaites le bruit avec la bouche",
	"Game_O": "Volez leurs fromages, gardez les vôtres",
	"Game_P": "Trouvez l'intrus... c'est peut-être vous",
	"Game_Q": "Dit-il la vérité ?",
	"Game_R": "Décrochez le premier, à l'oreille",
}
const UNKNOWN_ICON := "res://assets/icons/games/unknown.png"
const LOBBY_SCENE := "res://scenes/room.tscn"

## Read this from UI code; never write it directly (see _state below).
var state := {
	"match_state": MatchState.LOBBY,
	"current_round": 0,          # 1..TOTAL_ROUNDS while GAME_ROUND/SCOREBOARD
	"selected_games": [],        # Array[String], host's chosen pool for this match
	"current_game_id": "",       # which pool id is active this round
	"scores": {},                # peer_id (int, as String key over RPC) -> cumulative int
	"last_round_scores": {},     # peer_id (String) -> points scored THIS round
	"history": [],               # [{"round", "game_id", "scores": {peer_id (String): points}}], one per round played
	"names": {},                 # peer_id (String) -> name, everyone who started the match (kept for leavers)
	"tutorial": true,            # host's option: TUTORIAL_SECONDS of rules before each round
	"tutorial_seconds_left": 0.0,  # during TUTORIAL, as of this broadcast (a duration, not a timestamp)
	"tutorial_skips": [],        # during TUTORIAL: peer ids who voted PASSER
	"intro": true,               # host's option: the intro cinematic when the match starts
	"intro_done": [],            # during INTRO: peer ids who finished or skipped it
	"intro_seconds_left": 0.0,   # during INTRO: until the safety limit, as of this broadcast
	"total_rounds": TOTAL_ROUNDS,  # host's option: one of ROUND_CHOICES
	"events": true,              # host's option: surprise events (round_events.gd), last round doubled
	"event": "",                 # this round's event ("" = none)
	"ready": [],                 # during SCOREBOARD: peer ids who said PRÊT
	"scoreboard_seconds_left": 0.0,  # during SCOREBOARD, as of this broadcast (0 = no limit)
	"awards": [],                # FINAL_RESULTS: match_awards.gd's [{"peer", "title", "text"}]
	"match_id": 0,               # drawn at each match start: its XP counts once (profile.gd)
	"looks": {},                 # peer_id (String) -> {"room", "hat"}: color and hat, kept for leavers
}

# ---------------------------------------------------------------------
# Server-side authoritative copy + round-selection bag. Never read these
# directly from UI code — always go through `state` above.
# ---------------------------------------------------------------------
var _state: Dictionary
var _round_bag: Array = []  # shuffled queue of game ids, refilled when empty
var _tutorial_left := 0.0
var _intro_left := 0.0
## Server: how long INTRO waits at most (the tests shorten it).
var intro_safety_seconds := INTRO_SECONDS + INTRO_MARGIN_SECONDS
var _state_received_ms := 0
## Server: peer id (String) -> the room each player of the match had, so a
## player who comes back (see RECONNECTION below) gets theirs again.
var _match_rooms: Dictionary = {}
## Server: peer id (String) -> {counter: n}, fed by the mini-games
## (add_stat()), read once at the end of the match (match_awards.gd).
var _stats: Dictionary = {}
var _last_event := ""
var _rng := RandomNumberGenerator.new()
var _scoreboard_left := 0.0
## Server: 0 = the scoreboard waits for the host (or everyone's PRÊT).
var scoreboard_auto_seconds := 0.0 if DisplayServer.get_name() == "headless" else SCOREBOARD_SECONDS


func _ready() -> void:
	_reset_state()
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	NetworkManager.player_registered.connect(_srv_on_player_registered)
	# Someone gone during the intro: maybe everyone left has finished it.
	NetworkManager.player_list_changed.connect(_srv_check_intro)


## Back to no session (NetworkManager.leave_session): a fresh lobby state.
func reset_session() -> void:
	_reset_state()
	_state_received_ms = Time.get_ticks_msec()
	state_changed.emit()


func _reset_state() -> void:
	_state = {
		"match_state": MatchState.LOBBY,
		"current_round": 0,
		"selected_games": _saved_games(),  # the host's last selection (all of them the first time)
		"current_game_id": "",
		"scores": {},
		"last_round_scores": {},
		"history": [],
		"names": {},
		"tutorial": _saved_tutorial_choice(),
		"tutorial_seconds_left": 0.0,
		"tutorial_skips": [],
		"intro": _saved_choice("intro"),
		"intro_done": [],
		"intro_seconds_left": 0.0,
		"total_rounds": _saved_rounds(),
		"events": _saved_choice("events"),
		"event": "",
		"ready": [],
		"scoreboard_seconds_left": 0.0,
		"awards": [],
		"match_id": 0,
		"looks": {},
	}
	_match_rooms = {}
	_stats = {}
	_last_event = ""
	_scoreboard_left = 0.0
	_round_bag = []
	_tutorial_left = 0.0
	_intro_left = 0.0
	state = _state.duplicate(true)


# =======================================================================
# Client-facing API — call these from UI code on ANY peer. They route to
# the server themselves; you don't need to check is_server() yourself.
# =======================================================================

func request_toggle_game(game_id: String) -> void:
	_rpc_toggle_game.rpc_id(1, game_id)


func request_start_match() -> void:
	_rpc_start_match.rpc_id(1)


## For the placeholder mini-game, and as the integration point real
## mini-games use — see the big comment at the top of this file. Safe to
## call from any peer; only has an effect on the server's own instance
## (the one whose multiplayer.is_server() is true), which is exactly the
## instance that should be deciding round results.
func finish_round(scores: Dictionary) -> void:
	if not multiplayer.is_server():
		return
	_srv_finish_round(scores)


func request_next_round() -> void:
	_rpc_next_round.rpc_id(1)


func request_return_to_lobby() -> void:
	_rpc_return_to_lobby.rpc_id(1)


## Host, in the lobby: the rules screen before each round on / off.
func request_set_tutorial(on: bool) -> void:
	_rpc_set_tutorial.rpc_id(1, on)


## Any player, during a tutorial: my vote to skip it.
func request_skip_tutorial() -> void:
	_rpc_skip_tutorial.rpc_id(1)


## How many PASSER votes skip the tutorial with `players` players.
static func tutorial_skips_needed(players: int) -> int:
	return maxi(ceili(players * TUTORIAL_SKIP_RATIO - 0.0001), 1)


## During TUTORIAL: [votes to skip, votes needed].
func tutorial_skip_progress() -> Array:
	var votes := 0
	for peer_id in state.get("tutorial_skips", []):
		if NetworkManager.players.has(int(peer_id)):
			votes += 1
	return [votes, tutorial_skips_needed(NetworkManager.players.size())]


## Host, in the lobby: the intro cinematic at the start of the match on / off.
func request_set_intro(on: bool) -> void:
	_rpc_set_intro.rpc_id(1, on)


## Host, in the lobby: surprise events (and the last round doubled) on / off.
func request_set_events(on: bool) -> void:
	_rpc_set_events.rpc_id(1, on)


## Any player, on the scoreboard: ready for the next round.
func request_set_ready() -> void:
	_rpc_ready.rpc_id(1)


## During SCOREBOARD: [players ready, players].
func ready_progress() -> Array:
	var n := 0
	for peer_id in state.get("ready", []):
		if NetworkManager.players.has(int(peer_id)):
			n += 1
	return [n, NetworkManager.players.size()]


## During SCOREBOARD: seconds before the next round starts by itself (-1 =
## it waits for the players).
func scoreboard_seconds_left() -> float:
	var left := float(state.get("scoreboard_seconds_left", 0.0))
	if left <= 0.0:
		return -1.0
	return maxf(left - (Time.get_ticks_msec() - _state_received_ms) / 1000.0, 0.0)


## Points as the scoreboard will count them: for every text of a mini-game
## that prints some (never for what goes to finish_round).
func shown(points: int) -> int:
	return points * round_multiplier()


## What this round's points are multiplied by (2 = "double").
func round_multiplier() -> int:
	return RoundEvents.multiplier(state.get("event", ""))


## Server only (a no-op elsewhere): counts something a player did, for the
## end-of-match titles (match_awards.gd's FROM_STATS lists the counters).
func add_stat(peer_id: int, counter: String, n: int = 1) -> void:
	if multiplayer.multiplayer_peer == null or not multiplayer.is_server():
		return
	if not [MatchState.GAME_ROUND, MatchState.SCOREBOARD, MatchState.TUTORIAL].has(_state["match_state"]):
		return
	var key := str(peer_id)
	if not _stats.has(key):
		_stats[key] = {}
	_stats[key][counter] = int(_stats[key].get(counter, 0)) + n


## A player's counter so far (server; tests).
func get_stat(peer_id: int, counter: String) -> int:
	return int(_stats.get(str(peer_id), {}).get(counter, 0))


## Host, in the lobby: how many rounds the match lasts (ROUND_CHOICES).
func request_set_rounds(rounds: int) -> void:
	_rpc_set_rounds.rpc_id(1, rounds)


## Rounds in this match (the host's choice, synced).
func total_rounds() -> int:
	return int(state.get("total_rounds", TOTAL_ROUNDS))


## Any player, from the intro cinematic: seen to the end, or skipped.
func request_intro_done() -> void:
	_rpc_intro_done.rpc_id(1)


## A client: the server sends its state again (entering room.tscn, in case a
## broadcast went missing).
func request_state() -> void:
	if multiplayer.multiplayer_peer != null and not multiplayer.is_server():
		_rpc_request_state.rpc_id(1)


## The rules of `game_id` (TUTORIAL screen).
func game_rules(game_id: String) -> Array:
	return MINIGAME_RULES.get(game_id, ["Pas de règles écrites pour ce jeu."]).map(
		func(line): return Controls.fill(line))


## Seconds left in the tutorial, counted down locally from the broadcast.
func tutorial_seconds_left() -> float:
	var since := (Time.get_ticks_msec() - _state_received_ms) / 1000.0
	return maxf(float(state.get("tutorial_seconds_left", 0.0)) - since, 0.0)


## During INTRO: seconds before the server starts the round anyway.
func intro_seconds_left() -> float:
	var since := (Time.get_ticks_msec() - _state_received_ms) / 1000.0
	return maxf(float(state.get("intro_seconds_left", 0.0)) - since, 0.0)


## During INTRO: [players who have finished the cinematic, players].
func intro_progress() -> Array:
	var done := 0
	for peer_id in state.get("intro_done", []):
		if NetworkManager.players.has(int(peer_id)):
			done += 1
	return [done, NetworkManager.players.size()]


# =======================================================================
# Server-side RPCs (any_peer -> server). Each validates, mutates _state,
# then broadcasts. call_local so the host's own UI updates identically to
# every client's, through the exact same _sync_state path.
# =======================================================================

@rpc("any_peer", "call_local", "reliable")
func _rpc_toggle_game(game_id: String) -> void:
	if not multiplayer.is_server():
		return
	if not _is_host(_sender_id()):
		return
	if _state["match_state"] != MatchState.LOBBY:
		return
	if not MINIGAME_SCENES.has(game_id):
		return
	var selected: Array = _state["selected_games"]
	if selected.has(game_id):
		if selected.size() <= 1:
			return  # keep at least one game selected
		selected.erase(game_id)
	else:
		selected.append(game_id)
	_save_value("selected_games", selected.duplicate())
	_save_value("known_games", MINIGAME_SCENES.keys())
	_broadcast_state()


@rpc("any_peer", "call_local", "reliable")
func _rpc_start_match() -> void:
	if not multiplayer.is_server():
		return
	var sender := _sender_id()
	if not _is_host(sender):
		return
	if _state["match_state"] != MatchState.LOBBY:
		return
	if NetworkManager.players.size() < MIN_PLAYERS:
		_notify_start_failed(sender, "Il faut au moins %d joueurs." % MIN_PLAYERS)
		return
	if _state["selected_games"].is_empty():
		_notify_start_failed(sender, "Choisissez au moins un mini-jeu.")
		return
	if not _state["selected_games"].any(func(id): return playable(id, NetworkManager.players.size())):
		_notify_start_failed(sender, "Pas assez de joueurs pour les mini-jeux choisis.")
		return

	_state["history"] = []
	_state["names"] = {}
	_state["looks"] = {}
	_state["match_id"] = randi_range(1, 0x7fffffff)
	_state["scores"] = {}
	_match_rooms = {}
	for peer_id in NetworkManager.players.keys():
		_state["scores"][str(peer_id)] = 0
		_state["names"][str(peer_id)] = str(NetworkManager.players[peer_id].get("name", "Joueur %d" % peer_id))
		_match_rooms[str(peer_id)] = int(NetworkManager.players[peer_id].get("room", 0))
		_state["looks"][str(peer_id)] = _look_of(peer_id)
	_state["current_round"] = 0
	_state["awards"] = []
	_state["event"] = ""
	_stats = {}
	_last_event = ""
	_round_bag = []
	if _state.get("intro", false):
		# Everyone watches the intro first, each on their own (see the
		# header); the round starts in _srv_check_intro() / _process().
		_state["match_state"] = MatchState.INTRO
		_state["intro_done"] = []
		_intro_left = intro_safety_seconds
		_broadcast_state()
		_change_scene_everyone.rpc(INTRO_SCENE)
		return
	_srv_advance_to_next_round()


@rpc("any_peer", "call_local", "reliable")
func _rpc_next_round() -> void:
	if not multiplayer.is_server():
		return
	if not _is_host(_sender_id()):
		return
	if _state["match_state"] != MatchState.SCOREBOARD:
		return
	_srv_advance_to_next_round()


@rpc("any_peer", "call_local", "reliable")
func _rpc_return_to_lobby() -> void:
	if not multiplayer.is_server():
		return
	if not _is_host(_sender_id()):
		return
	if _state["match_state"] != MatchState.FINAL_RESULTS:
		return
	_reset_state()
	_broadcast_state()
	_change_scene_everyone.rpc(LOBBY_SCENE)


@rpc("any_peer", "call_local", "reliable")
func _rpc_set_tutorial(on: bool) -> void:
	if not multiplayer.is_server() or not _is_host(_sender_id()):
		return
	if _state["match_state"] != MatchState.LOBBY:
		return
	_state["tutorial"] = on
	_save_tutorial_choice(on)
	_broadcast_state()


@rpc("any_peer", "call_local", "reliable")
func _rpc_set_intro(on: bool) -> void:
	if not multiplayer.is_server() or not _is_host(_sender_id()):
		return
	if _state["match_state"] != MatchState.LOBBY:
		return
	_state["intro"] = on
	_save_choice("intro", on)
	_broadcast_state()


@rpc("any_peer", "call_local", "reliable")
func _rpc_set_events(on: bool) -> void:
	if not multiplayer.is_server() or not _is_host(_sender_id()):
		return
	if _state["match_state"] != MatchState.LOBBY:
		return
	_state["events"] = on
	_save_choice("events", on)
	_broadcast_state()


@rpc("any_peer", "call_local", "reliable")
func _rpc_ready() -> void:
	if not multiplayer.is_server() or _state["match_state"] != MatchState.SCOREBOARD:
		return
	var sender := _sender_id()
	if not NetworkManager.players.has(sender) or _state["ready"].has(sender):
		return
	_state["ready"].append(sender)
	_broadcast_state()
	_srv_check_ready()


@rpc("any_peer", "call_local", "reliable")
func _rpc_set_rounds(rounds: int) -> void:
	if not multiplayer.is_server() or not _is_host(_sender_id()):
		return
	if _state["match_state"] != MatchState.LOBBY or not ROUND_CHOICES.has(rounds):
		return
	_state["total_rounds"] = rounds
	_save_value("rounds", rounds)
	_broadcast_state()


@rpc("any_peer", "call_local", "reliable")
func _rpc_intro_done() -> void:
	if not multiplayer.is_server() or _state["match_state"] != MatchState.INTRO:
		return
	var sender := _sender_id()
	if not NetworkManager.players.has(sender) or _state["intro_done"].has(sender):
		return
	_state["intro_done"].append(sender)
	_broadcast_state()
	_srv_check_intro()


@rpc("any_peer", "call_local", "reliable")
func _rpc_skip_tutorial() -> void:
	if not multiplayer.is_server() or _state["match_state"] != MatchState.TUTORIAL:
		return
	var sender := _sender_id()
	if not NetworkManager.players.has(sender) or _state["tutorial_skips"].has(sender):
		return
	_state["tutorial_skips"].append(sender)
	if not _srv_check_tutorial_skips():
		_broadcast_state()


## TUTORIAL: on to the round if enough of the players still here want to.
func _srv_check_tutorial_skips() -> bool:
	if multiplayer.multiplayer_peer == null or not multiplayer.is_server() or _state["match_state"] != MatchState.TUTORIAL:
		return false
	var votes := 0
	for peer_id in _state["tutorial_skips"]:
		if NetworkManager.players.has(peer_id):
			votes += 1
	if votes == 0 or votes < tutorial_skips_needed(NetworkManager.players.size()):
		return false
	_srv_begin_round()
	return true


@rpc("any_peer", "call_local", "reliable")
func _rpc_request_state() -> void:
	if not multiplayer.is_server():
		return
	var sender := _sender_id()
	if sender != 1:
		# A copy: on the host `state` IS `_state` (call_local), new durations
		# there without a new _state_received_ms would run its clocks ahead.
		var now := _state.duplicate()
		now["tutorial_seconds_left"] = maxf(_tutorial_left, 0.0)
		now["intro_seconds_left"] = maxf(_intro_left, 0.0)
		now["scoreboard_seconds_left"] = maxf(_scoreboard_left, 0.0)
		_sync_state.rpc_id(sender, now)


# =======================================================================
# Server-side logic
# =======================================================================

func _process(delta: float) -> void:
	if multiplayer.multiplayer_peer == null or not multiplayer.is_server():
		return
	match _state["match_state"]:
		MatchState.TUTORIAL:
			_tutorial_left -= delta
			if _tutorial_left <= 0.0:
				_srv_begin_round()
		MatchState.INTRO:
			_intro_left -= delta
			if _intro_left <= 0.0:
				print("[GameManager] cinematique : limite de securite atteinte (%d / %d ont fini)" % [
					_state["intro_done"].size(), NetworkManager.players.size()])
				_srv_end_intro()
		MatchState.SCOREBOARD:
			if _scoreboard_left > 0.0:
				_scoreboard_left -= delta
				if _scoreboard_left <= 0.0:
					_srv_advance_to_next_round()


## SCOREBOARD: on to the next round once every player still here is ready.
func _srv_check_ready() -> void:
	if multiplayer.multiplayer_peer == null or not multiplayer.is_server() or _state["match_state"] != MatchState.SCOREBOARD:
		return
	if _state["ready"].is_empty():
		return
	for peer_id in NetworkManager.players.keys():
		if not _state["ready"].has(peer_id):
			return
	_srv_advance_to_next_round()


## INTRO: the round starts once every player still here has finished.
func _srv_check_intro() -> void:
	if multiplayer.multiplayer_peer == null or not multiplayer.is_server() or _state["match_state"] != MatchState.INTRO:
		return
	for peer_id in NetworkManager.players.keys():
		if not _state["intro_done"].has(peer_id):
			return
	_srv_end_intro()


func _srv_end_intro() -> void:
	_intro_left = 0.0
	_srv_advance_to_next_round()
	if _state["match_state"] == MatchState.TUTORIAL:
		# The rules screen lives in room.tscn (game_ui.gd).
		_change_scene_everyone.rpc(LOBBY_SCENE)


func _srv_finish_round(round_scores: Dictionary) -> void:
	if _state["match_state"] != MatchState.GAME_ROUND:
		return
	var last: Dictionary = {}
	# The one place an event touches the score ("double").
	var factor := RoundEvents.multiplier(_state["event"])
	for peer_id in round_scores.keys():
		var key := str(peer_id)
		last[key] = int(round_scores[peer_id]) * factor
		_state["scores"][key] = int(_state["scores"].get(key, 0)) + last[key]
	_state["last_round_scores"] = last
	_state["history"].append({"round": _state["current_round"], "game_id": _state["current_game_id"],
		"event": _state["event"], "scores": last.duplicate()})
	_state["match_state"] = MatchState.SCOREBOARD
	_state["ready"] = []
	_scoreboard_left = scoreboard_auto_seconds
	_broadcast_state()
	# game_ui.gd's Scoreboard overlay only exists as a child of room.tscn
	# (see player_look.gd's _setup_game_ui()), so the Scoreboard/Final
	# Results phases need to actually be standing on that scene to show
	# at all — the mini-game scene doesn't carry any such overlay itself.
	_change_scene_everyone.rpc(LOBBY_SCENE)


func _srv_advance_to_next_round() -> void:
	_scoreboard_left = 0.0
	_state["ready"] = []
	if _state["current_round"] >= int(_state.get("total_rounds", TOTAL_ROUNDS)):
		_state["match_state"] = MatchState.FINAL_RESULTS
		_state["current_game_id"] = ""
		_state["event"] = ""
		_state["awards"] = MatchAwards.compute(_state["history"], _stats, _state["names"], _state["scores"])
		_broadcast_state()
		return

	_state["current_round"] += 1
	_state["current_game_id"] = _srv_draw_next_game()
	_state["event"] = _srv_draw_event()
	_state["last_round_scores"] = {}
	if _state.get("tutorial", false):
		# Everyone is in room.tscn (lobby / scoreboard): the rules there first.
		_state["match_state"] = MatchState.TUTORIAL
		_state["tutorial_skips"] = []
		_tutorial_left = TUTORIAL_SECONDS
		_broadcast_state()
		return
	_srv_begin_round()


func _srv_begin_round() -> void:
	_tutorial_left = 0.0
	_state["match_state"] = MatchState.GAME_ROUND
	_broadcast_state()

	var scene_path: String = MINIGAME_SCENES.get(_state["current_game_id"], LOBBY_SCENE)
	_change_scene_everyone.rpc(scene_path)


## Shuffle-bag draw: no repeat until every selected game has been played
## once, then reshuffle and continue — instead of naive random (which can
## repeat the same game back-to-back) or a fixed cycle (which is
## predictable). Handles a pool smaller than TOTAL_ROUNDS by design: it
## just reshuffles and loops.
func _srv_draw_next_game() -> String:
	var n := NetworkManager.players.size()
	for refill in 2:
		# From the end, the first one playable now; the others wait for more
		# players (somebody left, somebody may come back).
		for i in range(_round_bag.size() - 1, -1, -1):
			if playable(_round_bag[i], n):
				var game_id: String = _round_bag[i]
				_round_bag.remove_at(i)
				return game_id
		_round_bag = _state["selected_games"].filter(func(id): return playable(id, n))
		_round_bag.shuffle()
	# Players left and nothing of the selection works any more.
	var any: Array = MINIGAME_SCENES.keys().filter(func(id): return playable(id, n))
	return any[_rng.randi_range(0, any.size() - 1)]


## Does this mini-game work with `count` players?
static func playable(game_id: String, count: int) -> bool:
	return count >= int(MINIGAME_MIN_PLAYERS.get(game_id, 0)) or count < MIN_PLAYERS


## This round's surprise event ("" = none; round_events.gd has the rules).
func _srv_draw_event() -> String:
	if not _state.get("events", false):
		return ""
	var event := RoundEvents.draw(_state["current_game_id"], _state["current_round"],
		int(_state["total_rounds"]), _last_event, _rng)
	if event != "":
		_last_event = event
	return event


func _on_peer_disconnected(_id: int) -> void:
	if not multiplayer.is_server():
		return
	# Scores/roster just reflect NetworkManager.players as-is; nothing to
	# clean up here beyond letting the UI re-read the shrunk player list.
	# A match already in progress simply continues with who's left.
	_broadcast_state()
	_srv_check_ready.call_deferred()  # maybe everyone left is ready
	_srv_check_tutorial_skips.call_deferred()  # ... or has voted PASSER


func _broadcast_state() -> void:
	_state["tutorial_seconds_left"] = maxf(_tutorial_left, 0.0)
	_state["intro_seconds_left"] = maxf(_intro_left, 0.0)
	_state["scoreboard_seconds_left"] = maxf(_scoreboard_left, 0.0)
	_sync_state.rpc(_state)


@rpc("authority", "call_local", "reliable")
func _sync_state(new_state: Dictionary) -> void:
	state = new_state
	_state_received_ms = Time.get_ticks_msec()
	state_changed.emit()


## Through Transition (a short fade; at once headless): entering a
## mini-game, the black shows "TOUR n / N" and the game's name.
@rpc("authority", "call_local", "reliable")
func _change_scene_everyone(path: String) -> void:
	var title := ""
	var subtitle := ""
	var game_id: String = state.get("current_game_id", "")
	if game_id != "" and MINIGAME_SCENES.get(game_id, "") == path:
		title = game_name(game_id).to_upper()
		subtitle = "TOUR %d / %d" % [int(state.get("current_round", 0)), total_rounds()]
		if state.get("event", "") != "":
			subtitle += "  —  " + RoundEvents.title(state["event"])
	Transition.change_scene(path, title, subtitle)


# =======================================================================
# RECONNECTION (2026-11-16): a player whose game crashed (or who lost the
# connection) joins the same room again while the match goes on. They come
# back under a NEW peer id; the server recognises them by NAME among the
# match's players who are no longer connected, and moves their score, their
# history and their room to the new id. Someone unknown joining mid-match
# simply starts at 0. Either way they wait in room.tscn (game_ui.gd: "Partie
# en cours") until the next scene change brings everyone together: a
# mini-game already running doesn't take a newcomer (its player list was
# fixed when it started), so they score 0 for that round.
# The host leaving still ends the game for everyone (listen server).
# =======================================================================

## The peer id (in `names`: peer id (String) -> name) of a player called
## `player_name` who isn't in `connected` any more; -1 if none. Pure.
static func returning_peer(names: Dictionary, player_name: String, connected: Array, new_peer: int) -> int:
	for key in names:
		var old := int(key)
		if old != new_peer and not connected.has(old) and str(names[key]) == player_name:
			return old
	return -1


## Everything `st` (a match state) holds under `old_peer` moves to
## `new_peer`: score, last round, history, name, intro / tutorial votes.
static func migrate_peer(st: Dictionary, old_peer: int, new_peer: int) -> void:
	var a := str(old_peer)
	var b := str(new_peer)
	for field in ["scores", "last_round_scores", "names", "looks"]:
		var d: Dictionary = st.get(field, {})
		if d.has(a):
			d[b] = d[a]
			d.erase(a)
	for entry in st.get("history", []):
		var scores: Dictionary = entry.get("scores", {})
		if scores.has(a):
			scores[b] = scores[a]
			scores.erase(a)
	for field in ["intro_done", "tutorial_skips", "ready"]:
		var list: Array = st.get(field, [])
		var at := list.find(old_peer)
		if at != -1:
			list[at] = new_peer
	for award in st.get("awards", []):
		if int(award["peer"]) == old_peer:
			award["peer"] = new_peer


## Server: someone registered (NetworkManager, before it syncs its list).
func _srv_on_player_registered(peer_id: int, player_name: String, _room: int) -> void:
	if multiplayer.multiplayer_peer == null or not multiplayer.is_server():
		return
	if _state["match_state"] == MatchState.LOBBY:
		return
	var key := str(peer_id)
	var old := returning_peer(_state["names"], player_name, NetworkManager.players.keys(), peer_id)
	if old != -1:
		migrate_peer(_state, old, peer_id)
		if _stats.has(str(old)):
			_stats[key] = _stats[str(old)]
			_stats.erase(str(old))
		# Their room again, unless someone took it meanwhile.
		var room := int(_match_rooms.get(str(old), 0))
		_match_rooms.erase(str(old))
		var taken := false
		for other in NetworkManager.players:
			if other != peer_id and int(NetworkManager.players[other].get("room", -1)) == room:
				taken = true
		if room > 0 and not taken:
			NetworkManager.players[peer_id]["room"] = room
		print("[GameManager] %s revient dans la partie (%d -> %d, %d pts)" % [
			player_name, old, peer_id, int(_state["scores"].get(key, 0))])
	else:
		if not _state["scores"].has(key):
			_state["scores"][key] = 0
		_state["names"][key] = player_name
		print("[GameManager] %s rejoint la partie en cours (%d)" % [player_name, peer_id])
	_match_rooms[key] = int(NetworkManager.players[peer_id].get("room", 0))
	_state["looks"][key] = _look_of(peer_id)
	_broadcast_state()


## What a player looks like, for the screens that still show them once gone
## (player_colors.gd, player_badge.gd).
func _look_of(peer_id: int) -> Dictionary:
	var info: Dictionary = NetworkManager.players.get(peer_id, {})
	return {"room": int(info.get("room", 0)), "hat": str(info.get("hat", ""))}


func _notify_start_failed(peer_id: int, reason: String) -> void:
	if peer_id == multiplayer.get_unique_id():
		match_start_failed.emit(reason)
	else:
		_rpc_start_failed.rpc_id(peer_id, reason)


@rpc("authority", "reliable")
func _rpc_start_failed(reason: String) -> void:
	match_start_failed.emit(reason)


# =======================================================================
# Helpers
# =======================================================================

## The host's tutorial choice, kept between sessions. Headless runs (the dev
## tests) never read it: they start with the tutorial off, whatever the
## player chose on this PC.
func _saved_tutorial_choice() -> bool:
	return _saved_choice("tutorial")


func _save_tutorial_choice(on: bool) -> void:
	_save_choice("tutorial", on)


## A host option of [game] ("tutorial", "intro"): on by default, always off
## headless, like the tutorial.
func _saved_choice(key: String) -> bool:
	if DisplayServer.get_name() == "headless":
		return false
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return true
	return bool(cfg.get_value("game", key, true))


func _save_choice(key: String, on: bool) -> void:
	_save_value(key, on)


func _save_value(key: String, value: Variant) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)  # keep the other sections
	cfg.set_value("game", key, value)
	cfg.save(SETTINGS_PATH)


## The host's last selection of mini-games ([game] selected_games), cleaned:
## only ids of the pool, in the pool's order; all of them when none is saved
## (or headless).
func _saved_games() -> Array:
	var all: Array = MINIGAME_SCENES.keys()
	if DisplayServer.get_name() == "headless":
		return all
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return all
	if not cfg.has_section_key("game", "selected_games"):
		return all
	var saved: Variant = cfg.get_value("game", "selected_games")
	if not saved is Array:
		return all
	# A mini-game added since that selection was made starts IN: nobody took
	# it out (the known ones are saved with it).
	var known: Variant = cfg.get_value("game", "known_games", all.slice(0, 13))
	var kept: Array = []
	for game_id in all:
		if saved.has(game_id) or (known is Array and not known.has(game_id)):
			kept.append(game_id)
	return kept if not kept.is_empty() else all


## The host's last match length ([game] rounds), TOTAL_ROUNDS headless.
func _saved_rounds() -> int:
	if DisplayServer.get_name() == "headless":
		return TOTAL_ROUNDS
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return TOTAL_ROUNDS
	var rounds := int(cfg.get_value("game", "rounds", TOTAL_ROUNDS))
	return rounds if ROUND_CHOICES.has(rounds) else TOTAL_ROUNDS


## Host == server == peer 1 always, in this project's topology (see the
## NOTE on scripts/server.gd in network_manager.gd — there is no separate
## dedicated-server mode here).
func _is_host(peer_id: int) -> bool:
	return peer_id == 1


func _sender_id() -> int:
	var id := multiplayer.get_remote_sender_id()
	return id if id != 0 else 1


## The pool id's display name (the id itself if it has none).
func game_name(game_id: String) -> String:
	return MINIGAME_NAMES.get(game_id, game_id)


## The goal in a few words ("" for an unknown id).
func game_goal(game_id: String) -> String:
	return MINIGAME_GOALS.get(game_id, "")


## What scored in that mini-game (the recap's legend).
func game_reason(game_id: String) -> String:
	return MINIGAME_REASONS.get(game_id, "points")


## The pool id's icon ("?" when it has none yet).
func game_icon(game_id: String) -> Texture2D:
	return load(MINIGAME_ICONS.get(game_id, UNKNOWN_ICON))


## Cumulative-score leaderboard, host of the tie sorted first. Handy for
## both the Scoreboard and Final Results screens.
func get_rankings() -> Array:
	var rows: Array = []
	for key in state["scores"].keys():
		rows.append({"peer_id": int(key), "score": int(state["scores"][key])})
	rows.sort_custom(func(a, b): return a["score"] > b["score"])
	return rows
