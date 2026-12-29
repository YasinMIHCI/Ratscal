extends "res://scripts/minigame_base.gd"
## "Le mot de travers" (Game_P) — an Undercover on the phone, with Mister
## White. The owner's rules (2026-12-29):
##
##   - Everyone gets the same word, except the intruder(s), who get a close
##     one and don't know they're the odd ones out. From 4 players on, one
##     more has no word at all: Mister White, who knows it and must find out.
##   - A manche: TALK_SECONDS on the phone; the vote (E on the radio) is open
##     all along and can be changed. It's counted when the time is up or when
##     everybody has voted. The most voted is out, their role is shown; a tie:
##     nobody.
##   - Mister White, voted out, may still type the word (GUESS_SECONDS): right
##     = he wins and it's over. Still in at the end: he wins too.
##   - It ends when every odd one is out, when only one ordinary rat is left,
##     or after manches_for(n) manches.
##
## Mine: the points (compute_points()), those who are out learn everything and
## phone only each other.
##
## Secrets: `state` says who is in, who has voted, the roles of those who are
## out; my word, my role if I'm Mister White, my vote come in _rpc_private().
## The words are in the state only at the end.

const DEAL_SECONDS := 5.0
const TALK_SECONDS := 30.0
const VERDICT_SECONDS := 6.0
const GUESS_SECONDS := 15.0
const GUESSED_SECONDS := 4.5
const END_SECONDS := 8.0
const ROLE_AT := 2.4  # seconds into the verdict: the name, then who they were

const FOUND_POINTS := 1
const ALL_FOUND_POINTS := 1
const INTRUDER_POINTS := 4

const CIVIL := "civil"
const INTRUDER := "intrus"
const WHITE := "white"
const ROLE_NAMES := {CIVIL: "un rat ordinaire", INTRUDER: "L'INTRUS", WHITE: "MISTER WHITE"}

const PAIRS := [
	["ascenseur", "escalator"], ["pizza", "quiche"], ["chat", "tigre"], ["guitare", "violon"], ["plage", "piscine"],
	["café", "thé"], ["avion", "hélicoptère"], ["vampire", "zombie"], ["neige", "grêle"], ["moustache", "barbe"],
	["train", "métro"], ["fromage", "beurre"], ["médecin", "vétérinaire"], ["château", "manoir"], ["lunettes", "jumelles"],
	["sorcière", "fée"], ["pirate", "viking"], ["chocolat", "caramel"], ["parapluie", "parasol"], ["poule", "canard"],
	["cinéma", "théâtre"], ["valise", "sac à dos"], ["clown", "magicien"], ["croissant", "brioche"], ["requin", "dauphin"],
	["bougie", "lampe"], ["trottinette", "vélo"], ["facteur", "livreur"], ["douche", "baignoire"], ["fantôme", "momie"],
	["casino", "loterie"], ["police", "gendarmerie"], ["frites", "chips"], ["oreiller", "coussin"], ["volcan", "geyser"],
	["mariage", "anniversaire"], ["ketchup", "mayonnaise"], ["camping", "hôtel"], ["perroquet", "pigeon"], ["fusée", "satellite"],
	["dentiste", "coiffeur"], ["raclette", "fondue"], ["ninja", "samouraï"], ["musée", "bibliothèque"], ["prison", "école"],
	["pantoufles", "chaussettes"], ["aspirateur", "balai"], ["karaoké", "concert"], ["cauchemar", "rêve"], ["tatouage", "maquillage"],
	["glace", "sorbet"], ["ours", "panda"], ["bowling", "pétanque"], ["patron", "professeur"], ["miroir", "fenêtre"],
	["rat", "hamster"], ["télécommande", "manette"], ["banque", "coffre-fort"], ["tunnel", "grotte"], ["trésor", "héritage"],
]
## Pairs already played since the game was launched (host).
static var _played: Array = []

# Host only
var _rng := RandomNumberGenerator.new()
var _phase := "deal"
var _left := DEAL_SECONDS
var _manche := 0
var _manches := 0
var _words := {}  # role -> word
var _roles: Dictionary = {}  # peer -> role
var _in: Array = []  # still playing
var _out: Array = []  # [{"peer", "role", "found"}] in order; found: voted out
var _votes: Dictionary = {}
var _verdict: Dictionary = {}  # {"peer" (0 = nobody), "role", "tally"}
var _guess := ""
var _white_won := false
var _points: Dictionary = {}

# Presentation
var private := {"word": "", "white": false, "vote": 0, "roles": {}}
var sheet: Dictionary
var guess_sheet: Dictionary
var _field: LineEdit
var _shown: Dictionary = {}  # "manche phase" -> true: what has been announced
var _last_tick := -1


func _ready() -> void:
	build_house(false)
	build_player()
	build_radio(2.3)
	build_hud(UiStyle.TEAL)
	sheet = make_sheet("QUI EST DE TRAVERS ?", UiStyle.ACCENT)
	_build_guess_sheet()
	RoundJuice.attach(self, {"reveal": func(): return state.get("phase") == "end", "best": INTRUDER_POINTS, "my_points": my_final_points,
		"reason": _reason})
	AnswerReminder.attach(self, func(): return live("left") if state.get("phase") == "talk" else 999.0,
		func(): return state.get("phase") == "talk" and am_in() and int(private["vote"]) == 0,
		func(): return "VOTEZ : %s sur la radio" % Controls.key_name("interact"), 12.0)
	if multiplayer.is_server():
		_rng.randomize()
		srv_begin()
		_in = players.duplicate()
		_manches = manches_for(players.size())
		_roles = deal(players, _rng)
		var pair := _draw_pair()
		_words = {CIVIL: pair[0], INTRUDER: pair[1], WHITE: ""}
		CallManager.call_filter = _srv_call_filter
		broadcast()
		for peer_id in players:
			_send_private(peer_id)
	else:
		ask_state()
	refresh()


func _exit_tree() -> void:
	if multiplayer.is_server():
		CallManager.call_filter = Callable()


# =======================================================================
# The rules — static and pure (party_rules_test.gd)
# =======================================================================

static func manches_for(n: int) -> int:
	return 3 if n < 6 else (4 if n < 8 else 5)


static func intruders_for(n: int) -> int:
	return 1 if n < 7 else 2


## peer -> role: Mister White from 4 players on.
static func deal(peers: Array, rng: RandomNumberGenerator) -> Dictionary:
	var bag := peers.duplicate()
	for i in range(bag.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var kept = bag[i]
		bag[i] = bag[j]
		bag[j] = kept
	var out := {}
	for i in bag.size():
		var role := CIVIL
		if i < intruders_for(bag.size()):
			role = INTRUDER
		elif i == intruders_for(bag.size()) and bag.size() >= 4:
			role = WHITE
		out[bag[i]] = role
	return out


## Who goes out: the most voted, 0 when nobody voted or on a tie.
static func voted_out(votes: Dictionary) -> int:
	var tally := {}
	for voter in votes:
		tally[votes[voter]] = int(tally.get(votes[voter], 0)) + 1
	var best := 0
	var who := 0
	for peer in tally:
		if tally[peer] > best:
			best = tally[peer]
			who = peer
		elif tally[peer] == best:
			who = 0
	return who


static func is_over(roles: Dictionary, still_in: Array, manche: int, manches: int) -> bool:
	var civils := still_in.filter(func(p): return roles.get(p) == CIVIL).size()
	return civils <= 1 or civils == still_in.size() or manche >= manches


## Ordinary rats, in or out: FOUND_POINTS per odd one voted out, one more if
## none is left. The odd ones: INTRUDER_POINTS if still in at the end (Mister
## White also when he found the word). `out`: [{"peer", "role", "found"}].
static func compute_points(roles: Dictionary, still_in: Array, out: Array, white_won: bool) -> Dictionary:
	var found := out.filter(func(o): return o["found"] and o["role"] != CIVIL).size()
	var odd_left := still_in.filter(func(p): return roles.get(p) != CIVIL).size()
	var team := found * FOUND_POINTS + (ALL_FOUND_POINTS if odd_left == 0 and found > 0 and not white_won else 0)
	var points := {}
	for peer in roles:
		if roles[peer] == CIVIL:
			points[peer] = team
		else:
			points[peer] = INTRUDER_POINTS if still_in.has(peer) or (white_won and roles[peer] == WHITE) else 0
	return points


const ACCENTS := {"à": "a", "â": "a", "ä": "a", "é": "e", "è": "e", "ê": "e", "ë": "e", "î": "i", "ï": "i", "ô": "o", "ö": "o",
	"ù": "u", "û": "u", "ü": "u", "ç": "c", "œ": "oe", "æ": "ae"}

## "L'Ascenseurs " -> "ascenseur": what a typed word is compared by.
static func normalize(word: String) -> String:
	var w := word.strip_edges().to_lower().replace("’", "'")
	for article in ["l'", "le ", "la ", "les ", "un ", "une ", "des ", "du ", "d'"]:
		if w.begins_with(article) and w.length() > article.length() + 1:
			w = w.substr(article.length())
			break
	var out := ""
	for c in w:
		var plain: String = ACCENTS.get(c, c)
		for d in plain:
			if (d >= "a" and d <= "z") or (d >= "0" and d <= "9"):
				out += d
	if out.length() > 3 and (out.ends_with("s") or out.ends_with("x")):
		out = out.left(-1)
	return out


## Right, give or take one typing mistake in a word of 5 letters or more.
static func same_word(typed: String, word: String) -> bool:
	var a := normalize(typed)
	var b := normalize(word)
	if a.is_empty():
		return false
	return a == b or (b.length() >= 5 and _distance(a, b) <= 1)


static func _distance(a: String, b: String) -> int:
	var row: Array = range(b.length() + 1)
	for i in range(1, a.length() + 1):
		var diagonal: int = row[0]
		row[0] = i
		for j in range(1, b.length() + 1):
			var above: int = row[j]
			row[j] = mini(mini(above + 1, int(row[j - 1]) + 1), diagonal + (0 if a[i - 1] == b[j - 1] else 1))
			diagonal = above
	return row[b.length()]


# =======================================================================
# Host
# =======================================================================

## A pair not played yet, either way round.
func _draw_pair() -> Array:
	if _played.size() >= PAIRS.size():
		_played.clear()
	var i := _rng.randi_range(0, PAIRS.size() - 1)
	while _played.has(i):
		i = (i + 1) % PAIRS.size()
	_played.append(i)
	var pair: Array = PAIRS[i].duplicate()
	if _rng.randf() < 0.5:
		pair.reverse()
	return pair


func _srv_call_filter(caller: int, target: int) -> String:
	if _phase == "end" or _in.has(caller) == _in.has(target):
		return ""
	return "Les éliminés ne téléphonent qu'entre eux" if _in.has(caller) else "Vous êtes éliminé : appelez un autre éliminé"


func _process(delta: float) -> void:
	refresh()
	if not multiplayer.is_server() or finished:
		return
	_left -= delta
	_srv_leavers()
	match _phase:
		"deal":
			if _left <= 0.0:
				_srv_talk()
		"talk":
			if _left <= 0.0 or (not _in.is_empty() and _in.all(func(p): return _votes.has(p))):
				_srv_verdict()
		"verdict":
			if _left <= 0.0:
				if int(_verdict["peer"]) != 0 and _verdict["role"] == WHITE and is_here(_verdict["peer"]):
					_srv_phase("guess", GUESS_SECONDS)
				else:
					_srv_next()
		"guess":
			if _left <= 0.0:
				srv_guess(_verdict["peer"], "")
		"guessed":
			if _left <= 0.0:
				_srv_next()
		"end":
			if _left <= 0.0:
				finish(_points)


func _srv_phase(phase: String, seconds: float) -> void:
	_phase = phase
	_left = seconds
	broadcast()


func _srv_talk() -> void:
	_manche += 1
	_votes.clear()
	_verdict = {}
	_srv_phase("talk", TALK_SECONDS)
	for peer_id in players:
		_send_private(peer_id)


func _srv_leavers() -> void:
	for peer_id in _in.duplicate():
		if not is_here(peer_id):
			_in.erase(peer_id)
			_out.append({"peer": peer_id, "role": _roles[peer_id], "found": false})
			_votes.erase(peer_id)
			for voter in _votes.keys():
				if _votes[voter] == peer_id:
					_votes.erase(voter)
					_send_private(voter)
			broadcast()


func _srv_verdict() -> void:
	var who := voted_out(_votes)
	var tally := {}
	for voter in _votes:
		tally[_votes[voter]] = int(tally.get(_votes[voter], 0)) + 1
	_verdict = {"peer": who, "role": _roles.get(who, ""), "tally": tally}
	if who != 0:
		_in.erase(who)
		_out.append({"peer": who, "role": _roles[who], "found": true})
		CallManager.end_call_of(who, "Éliminé : la ligne est coupée")
	_srv_phase("verdict", VERDICT_SECONDS if who != 0 else VERDICT_SECONDS * 0.6)
	if who != 0 and _roles[who] != WHITE:  # Mister White has a word to find first
		_send_private(who)


## Mister White's last word ("" = too late).
func srv_guess(who: int, word: String) -> void:
	if _phase != "guess" or who != int(_verdict["peer"]):
		return
	_guess = word.strip_edges().left(24)
	_white_won = same_word(_guess, _words[CIVIL])
	_srv_phase("guessed", GUESSED_SECONDS)
	_send_private(who)


func _srv_next() -> void:
	if _white_won or is_over(_roles, _in, _manche, _manches):
		_points = compute_points(_roles, _in, _out, _white_won)
		for peer_id in _in:
			if _roles[peer_id] == INTRUDER:
				GameManager.add_stat(peer_id, "undercover")
		_srv_phase("end", END_SECONDS)
	else:
		_srv_talk()


func srv_vote(who: int, target: int) -> void:
	if _phase == "talk" and _in.has(who) and _in.has(target) and who != target:
		_votes[who] = target
		_send_private(who)
		broadcast()


@rpc("any_peer", "call_local", "reliable")
func _rpc_vote(target: int) -> void:
	if multiplayer.is_server():
		srv_vote(sender(), target)


@rpc("any_peer", "call_local", "reliable")
func _rpc_guess(word: String) -> void:
	if multiplayer.is_server():
		srv_guess(sender(), word)


func _snapshot() -> Dictionary:
	var over := _phase == "end"
	return {
		"phase": _phase,
		"left": maxf(_left, 0.0),
		"manche": _manche,
		"manches": _manches,
		"players": players.duplicate(),
		"names": names.duplicate(),
		"in": _in.duplicate(),
		"out": _out.duplicate(true),
		"voted": _votes.keys(),
		"verdict": _verdict.duplicate(true),
		"odd_left": _in.filter(func(p): return _roles[p] == INTRUDER).size(),
		"white_left": _in.any(func(p): return _roles[p] == WHITE),
		"guess": _guess if _phase == "guessed" or over else "",
		"white_won": _white_won,
		"words": _words.duplicate() if over else {},
		"roles": _roles.duplicate() if over else {},
		"points": _points.duplicate(),
	}


func _late_loader(peer_id: int) -> void:
	_send_private(peer_id)


func _send_private(peer_id: int) -> void:
	if not _roles.has(peer_id) or not is_here(peer_id) or not can_reach(peer_id):
		return
	var out: bool = not _in.has(peer_id) and not (_phase == "verdict" and _roles[peer_id] == WHITE) and _phase != "guess"
	_rpc_private.rpc_id(peer_id, {
		"word": _words[_roles[peer_id]],
		"white": _roles[peer_id] == WHITE,
		"vote": int(_votes.get(peer_id, 0)),
		"roles": _roles.duplicate() if out else {},  # nothing left to hide from them
	})


@rpc("authority", "call_local", "reliable")
func _rpc_private(mine: Dictionary) -> void:
	private = mine.duplicate(true)
	refresh()


# =======================================================================
# Every peer
# =======================================================================

func am_in() -> bool:
	return state.get("in", []).has(me())


func vote(target: int) -> void:
	_rpc_vote.rpc_id(1, target)
	AudioManager.play("juice_pop")
	close_sheets()


func _reason() -> String:
	var role: String = state["roles"].get(me(), CIVIL)
	if role == WHITE:
		return "Mister White"
	return "intrus jamais démasqué" if role == INTRUDER else "intrus démasqués"


func _build_guess_sheet() -> void:
	guess_sheet = make_sheet("QUEL ÉTAIT LE MOT ?", UiStyle.GOLD)
	var box: VBoxContainer = guess_sheet["box"]
	box.add_child(UiStyle.body("Démasqué ! Mais si vous trouvez le mot des autres, vous gagnez.", UiStyle.TEXT_DIM))
	_field = LineEdit.new()
	_field.max_length = 24
	_field.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_field.add_theme_font_size_override("font_size", 38)
	_field.placeholder_text = "le mot"
	_field.text_submitted.connect(func(text): _submit(text))
	box.add_child(_field)
	box.add_child(make_button("C'EST MON DERNIER MOT", UiStyle.GOLD, func(): _submit(_field.text), Vector2(420, 50)))


func _submit(text: String) -> void:
	if text.strip_edges().is_empty():
		AudioManager.play("ui_error")
		return
	_rpc_guess.rpc_id(1, text)
	close_sheets()


func _refresh_vote_sheet() -> void:
	var box: VBoxContainer = sheet["box"]
	for child in box.get_children().slice(1):
		child.queue_free()
	box.add_child(UiStyle.body("Modifiable tant que tout le monde n'a pas voté", UiStyle.TEXT_DIM))
	for peer_id in state["in"]:
		if peer_id != me():
			var chosen: bool = int(private["vote"]) == peer_id
			var b := make_button(("> %s <" if chosen else "%s") % name_of(peer_id), UiStyle.ACCENT if chosen else PlayerColors.of(peer_id), vote.bind(peer_id), Vector2(480, 48))
			b.name = "Vote%d" % peer_id
			box.add_child(b)


func get_interaction_prompt(target: Node) -> String:
	if not target.is_in_group("interactable_radio") or not am_in():
		return ""
	if state["phase"] == "guess":
		return ""
	return "Appuyez sur E pour voter" if state["phase"] == "talk" else ""


func interact(target: Node) -> void:
	if target.is_in_group("interactable_radio"):
		if state.get("phase") == "talk" and am_in():
			_refresh_vote_sheet()
			open_sheet(sheet["root"])
		elif state.get("phase") == "guess" and int(state["verdict"]["peer"]) == me():
			open_sheet(guess_sheet["root"])


## Once per manche and phase.
func _once(key: String) -> bool:
	var full := "%s %d" % [key, int(state["manche"])]
	if _shown.has(full):
		return false
	_shown[full] = true
	return true


func _on_state(before: Dictionary) -> void:
	if before.get("phase") == state["phase"]:
		if state["voted"].size() > before.get("voted", []).size():
			AudioManager.play("juice_tick", 3.0)
		return
	if state["phase"] != "talk" or before.is_empty():
		close_sheets()
	match state["phase"]:
		"talk":
			if _once("talk"):
				Juice.banner("MANCHE %d" % int(state["manche"]), UiStyle.TEAL, "30 s : téléphonez, votez", 0.9)
		"verdict":
			AudioManager.play("juice_drumroll", -2.0)
		"guess":
			if int(state["verdict"]["peer"]) == me():
				_field.text = ""
				open_sheet(guess_sheet["root"])
				_field.grab_focus.call_deferred()
		"guessed":
			if state["white_won"]:
				Juice.banner("MISTER WHITE A TROUVÉ !", UiStyle.GOLD, "« %s »" % state["guess"], 1.6, "juice_bigwin")
				Juice.shake(0.5)
			else:
				Juice.banner("RATÉ !", UiStyle.DANGER, "« %s »" % state["guess"] if state["guess"] != "" else "Pas de réponse", 1.2, "juice_buzzer")
		"end":
			if state["points"].get(me(), 0) > 0:
				Juice.confetti(1.0)


func refresh() -> void:
	if state.is_empty() or clock_label == null:
		return
	var phase: String = state["phase"]
	var left := live("left")
	set_clock(left, phase == "talk" and left < 8.0)
	if phase == "talk" and left < 5.0 and ceili(left) != _last_tick:
		_last_tick = ceili(left)
		AudioManager.play("countdown_tick")
		Juice.beat()
	var odd := int(state["odd_left"])
	status_label.text = "Manche %d / %d — à trouver : %d intrus%s" % [maxi(int(state["manche"]), 1), int(state["manches"]), odd,
		" et Mister White" if state["white_left"] else ""]
	if private["white"]:
		corner_label.text = "MISTER WHITE : vous n'avez aucun mot"
	else:
		corner_label.text = "Votre mot : %s" % str(private["word"]).to_upper()
	if phase == "talk":
		corner_label.text += "\n%d / %d ont voté%s" % [state["voted"].size(), state["in"].size(),
			" — %s sur la radio" % Controls.key_name("interact") if am_in() else "\nÉliminé : vous savez tout"]
	match phase:
		"deal":
			if private["white"]:
				say("VOUS ÊTES MISTER WHITE", "Aucun mot. Faites semblant... et trouvez le leur.", UiStyle.TEXT)
			elif private["word"] != "":
				say("VOTRE MOT : %s" % str(private["word"]).to_upper(), "Il y a un intrus. C'est peut-être vous.", UiStyle.GOLD)
		"talk":
			say("")
		"verdict":
			_say_verdict()
		"guess":
			if int(state["verdict"]["peer"]) == me():
				say("")
			else:
				say("MISTER WHITE CHERCHE LE MOT...", "S'il le trouve, il gagne", UiStyle.GOLD)
		"guessed":
			say("")
		"end":
			var w: Dictionary = state["words"]
			say("LE MOT : %s" % str(w[CIVIL]).to_upper(), "L'intrus avait : %s" % w[INTRUDER], UiStyle.GOLD)
	_refresh_bubble()


func _say_verdict() -> void:
	var v: Dictionary = state["verdict"]
	var elapsed: float = float(state["left"]) - live("left")
	if elapsed < 1.1:
		say("LE VERDICT...")
		return
	var who := int(v["peer"])
	if who == 0:
		say("PERSONNE NE SORT", "Égalité, ou pas assez de votes", UiStyle.TEXT_DIM)
		return
	if _once("name"):
		AudioManager.play("juice_slam")
		Juice.shake(0.35)
		if who == me():
			Juice.flash(UiStyle.DANGER, 0.45, 0.6)
	if elapsed < ROLE_AT:
		say("%s EST ÉLIMINÉ" % name_of(who).to_upper(), "%d vote(s)" % int(v["tally"].get(who, 0)), UiStyle.DANGER)
		return
	var good: bool = v["role"] != CIVIL
	if _once("role"):
		if good:
			Juice.banner("DÉMASQUÉ !", UiStyle.OK, "%s était %s" % [name_of(who), ROLE_NAMES[v["role"]]], 1.5, "juice_win")
			Juice.confetti(0.6)
		else:
			Juice.banner("INNOCENT !", UiStyle.DANGER, "%s était %s..." % [name_of(who), ROLE_NAMES[v["role"]]], 1.5, "juice_lose")
	say("%s ÉTAIT %s" % [name_of(who).to_upper(), ROLE_NAMES[v["role"]].to_upper()], "", UiStyle.OK if good else UiStyle.DANGER)


func _refresh_bubble() -> void:
	var over: bool = state["phase"] == "end"
	var lines: Array = ["LE MOT DE TRAVERS", ""]
	var tag := {}
	for o in state["out"]:
		tag[o["peer"]] = "x %s — " + ROLE_NAMES[o["role"]].to_lower()
	if state["phase"] == "verdict" and float(state["left"]) - live("left") < ROLE_AT and int(state["verdict"]["peer"]) != 0:
		tag[int(state["verdict"]["peer"])] = "x %s — ..."
	var known: Dictionary = state["roles"] if over else private["roles"]
	for peer_id in state["players"]:
		var who := "Vous" if peer_id == me() else name_of(peer_id)
		var line: String = tag.get(peer_id, "%s")
		if not tag.has(peer_id) and known.has(peer_id):
			line = "%s — " + ROLE_NAMES[known[peer_id]].to_lower()
		elif not tag.has(peer_id) and state["voted"].has(peer_id) and state["phase"] == "talk":
			line = "%s (a voté)"
		lines.append((line % who) + (" +%d" % GameManager.shown(int(state["points"].get(peer_id, 0))) if over else ""))
	set_bubble(lines)


## perf_scenes.gd: a verdict.
func dev_play_show() -> void:
	_player.global_position = House.room_transform(house.local_room()) * Vector3(0.2, 0, 1.4)
	_srv_talk()
	for peer_id in players:
		_votes[peer_id] = players[-1] if peer_id != players[-1] else players[0]
	_srv_verdict()
