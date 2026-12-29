extends "res://scripts/minigame_base.gd"
## "Vérité ou arnaque" (Game_Q) — the owner picked the idea (2026-12-29); the
## two sides of the hall instead of a ballot are mine, so that pushing counts.
##
##   - In turn, a rat stands on the crate in the middle of the hall with an
##     absurd question everybody reads — and an order only they see: tell the
##     truth, or lie. They answer out loud (hall voice).
##   - The others walk to one side of the hall: VÉRITÉ (north) or ARNAQUE
##     (south). Where they stand at 0:00 is their answer; in the middle = none.
##     Pushing somebody over the line is fair game (not the speaker).
##   - The right side: RIGHT_POINTS each. The speaker: FOOLED_POINTS per rat on
##     the wrong side — who gets thrown on its back.
##   - Everyone speaks once (twice at 3).
##
## Host: positions as it knows them, like the chairs. The order never travels
## to anybody but the speaker before the verdict.

const QUESTION_SECONDS := 4.0
const VERDICT_SECONDS := 6.0
const REVEAL_AT := 1.5  # seconds into the verdict
const END_SECONDS := 4.0
const RIGHT_POINTS := 1
const FOOLED_POINTS := 1

const LINE := 1.9  # |z| of the line: beyond it, I've answered
const FAR := 9.8
const TRUE_SIDE := 1
const LIE_SIDE := -1
const CRATE_HEIGHT := 0.28

const QUESTIONS := [
	"Quelle est la chose la plus bête que tu aies achetée ?", "Quel est le pire cadeau que tu aies offert ?",
	"Qu'est-ce que tu fais quand personne ne te regarde ?", "Quelle est ta plus grosse honte à l'école ?",
	"Quel animal as-tu déjà essayé d'imiter en public ?", "Quel est ton pire souvenir de vacances ?",
	"Combien de temps peux-tu rester sans te laver ?", "Quelle est la chose la plus bizarre que tu aies mangée ?",
	"Quel mensonge as-tu raconté à tes parents ?", "Quelle est la dernière chose que tu as cassée sans le dire ?",
	"Avec quel objet as-tu déjà parlé ?", "Quel est ton talent complètement inutile ?",
	"Quelle chanson as-tu honte d'adorer ?", "Quel est le pire surnom qu'on t'ait donné ?",
	"Qu'est-ce que tu as déjà volé, même tout petit ?", "Où t'es-tu déjà endormi alors qu'il ne fallait pas ?",
	"Quel est ton pire accident de cuisine ?", "De quoi as-tu peur alors que c'est ridicule ?",
	"Quelle est la chose la plus vieille dans ton frigo ?", "Quel personnage célèbre as-tu déjà croisé ?",
	"Quel est le plus gros fou rire de ta vie ?", "Quelle bêtise as-tu faite en pleine nuit ?",
	"À qui as-tu envoyé un message par erreur, et lequel ?", "Quel métier voulais-tu faire à 6 ans ?",
	"Quel est le pire film que tu aies regardé jusqu'au bout ?", "Quelle excuse as-tu inventée pour ne pas venir ?",
	"Quel est ton pire souvenir chez le coiffeur ?", "Qu'as-tu déjà perdu de très important ?",
	"Quel aliment pourrais-tu manger tous les jours ?", "Quelle est la pire odeur que tu connaisses ?",
	"Quel est ton record, même nul ?", "Dans quelle tenue improbable es-tu déjà sorti ?",
	"Quel bruit fais-tu en dormant, d'après les autres ?", "Quelle est la dernière chose qui t'a fait pleurer ?",
	"Quel est ton rituel secret avant de dormir ?", "Quel objet ridicule gardes-tu précieusement ?",
	"Qu'est-ce que tu as déjà fait pour gagner un pari ?", "Quel est le pire endroit où tu as eu envie d'aller aux toilettes ?",
	"Quel est ton pire souvenir de sport ?", "Quelle rumeur as-tu déjà lancée ?",
	"À quel jeu es-tu le plus mauvais du monde ?", "Quel est ton plus grand exploit devant un écran ?",
	"Quelle est la pire coupe de cheveux que tu aies eue ?", "Quel animal t'a déjà attaqué ?",
	"Quelle est la phrase que tu répètes tout le temps ?", "Quel est ton pire repas de famille ?",
	"Qu'est-ce que tu as déjà cru pendant des années ?", "Quelle est la chose la plus chère que tu aies perdue ?",
	"Quel est ton pire souvenir de transport en commun ?", "Quel est le truc le plus illégal que tu aies fait à vélo ?",
	"Quel est ton pire déguisement ?", "Qu'est-ce que tu ne partageras jamais ?",
	"Quel est le plus long moment que tu aies passé enfermé quelque part ?", "Quelle question espérais-tu ne jamais entendre ?",
	"Quel est ton pire coup de soleil ?", "Quel cadeau as-tu déjà revendu ?",
	"Qu'as-tu déjà fait semblant d'aimer ?", "Quelle est la chose la plus gênante dans ton téléphone ?",
	"Combien de réveils te faut-il le matin ?", "Quelle est ta plus belle chute ?",
]
static var _asked: Array = []

# Host only
var _rng := RandomNumberGenerator.new()
var _phase := "question"
var _left := QUESTION_SECONDS
var _turn := 0
var _speakers: Array = []
var _question := 0
var _truth := true
var _sides: Dictionary = {}  # peer -> TRUE_SIDE / LIE_SIDE, at the verdict
var _knocked := false
var _totals: Dictionary = {}

# Presentation
var my_order := 0  # +1 the truth, -1 a lie, 0 not my turn
var question_label: Label
var order_label: Label
var _floors: Dictionary = {}  # side -> its own material
var _signs: Dictionary = {}
var _revealed_turn := -1
var _stood_turn := -1
var _last_tick := -1


func _ready() -> void:
	build_house(false)
	_build_sides()
	build_player()
	build_hud(UiStyle.GOLD)
	_build_card()
	RoundJuice.attach(self, {"reveal": func(): return state.get("phase") == "end", "best": 5, "my_points": my_final_points,
		"reason": func(): return "flair et mauvaise foi"})
	house.shove.filter = _srv_may_push
	if multiplayer.is_server():
		_rng.randomize()
		srv_begin()
		_speakers = draw_speakers(players, _rng)
		for peer_id in players:
			_totals[peer_id] = 0
		_srv_turn(0)
	else:
		ask_state()
	refresh()


# =======================================================================
# The rules — static and pure (party_rules_test.gd)
# =======================================================================

## Everyone once, twice at 3 or fewer; never twice in a row.
static func draw_speakers(peers: Array, rng: RandomNumberGenerator) -> Array:
	var bag := peers.duplicate()
	for i in range(bag.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var kept = bag[i]
		bag[i] = bag[j]
		bag[j] = kept
	return bag + bag if bag.size() <= 3 else bag


static func talk_seconds(n: int) -> float:
	return 24.0 if n <= 4 else (20.0 if n <= 6 else 16.0)


## Which answer somebody standing there gives: 0 = none.
static func side_of(at: Vector3) -> int:
	if at == Vector3.INF or House.zone_at(at) != House.HALL_ZONE or absf(at.z) < LINE:
		return 0
	return TRUE_SIDE if at.z < 0.0 else LIE_SIDE


## peer -> points of one turn.
static func score(speaker: int, truth: bool, sides: Dictionary) -> Dictionary:
	var right := TRUE_SIDE if truth else LIE_SIDE
	var out := {speaker: 0}
	for peer in sides:
		if peer == speaker:
			continue
		out[peer] = RIGHT_POINTS if sides[peer] == right else 0
		if sides[peer] == -right:
			out[speaker] += FOOLED_POINTS
	return out


# =======================================================================
# Host
# =======================================================================

func _srv_turn(turn: int) -> void:
	_turn = turn
	while _turn < _speakers.size() and not is_here(_speakers[_turn]):
		_turn += 1
	if _turn >= _speakers.size() or players.filter(is_here).size() < 2:
		_turn = mini(_turn, _speakers.size() - 1)
		_srv_phase("end", END_SECONDS)
		return
	_question = _draw_question()
	_truth = _rng.randf() < 0.5
	_sides = {}
	_knocked = false
	_srv_phase("question", QUESTION_SECONDS + (2.0 if _turn == 0 else 0.0))
	_send_order()


func _draw_question() -> int:
	if _asked.size() >= QUESTIONS.size():
		_asked.clear()
	var i := _rng.randi_range(0, QUESTIONS.size() - 1)
	while _asked.has(i):
		i = (i + 1) % QUESTIONS.size()
	_asked.append(i)
	return i


func _srv_phase(phase: String, seconds: float) -> void:
	_phase = phase
	_left = seconds
	broadcast()


func _process(delta: float) -> void:
	refresh()
	if not multiplayer.is_server() or finished:
		return
	_left -= delta
	match _phase:
		"question", "talk":
			if not is_here(_speakers[_turn]):
				_srv_turn(_turn + 1)
			elif _left <= 0.0:
				if _phase == "question":
					_srv_phase("talk", talk_seconds(players.size()))
				else:
					_srv_verdict()
		"verdict":
			if not _knocked and _left <= VERDICT_SECONDS - REVEAL_AT:
				_knocked = true
				for peer_id in _sides:
					if _sides[peer_id] == (LIE_SIDE if _truth else TRUE_SIDE) and is_here(peer_id):
						house.shove.srv_knock(peer_id, Vector3(_rng.randf_range(-0.4, 0.4), 0, signf(srv_position(peer_id).z)))
			if _left <= 0.0:
				_srv_turn(_turn + 1)
		"end":
			if _left <= 0.0:
				finish(_totals)


func _srv_verdict() -> void:
	var speaker: int = _speakers[_turn]
	for peer_id in players:
		if peer_id != speaker and is_here(peer_id):
			_sides[peer_id] = side_of(srv_position(peer_id))
	var gains := score(speaker, _truth, _sides)
	for peer_id in gains:
		_totals[peer_id] = int(_totals.get(peer_id, 0)) + gains[peer_id]
	if gains[speaker] > 0:
		GameManager.add_stat(speaker, "fooled", gains[speaker])
	_srv_phase("verdict", VERDICT_SECONDS)


func _srv_may_push(pusher: int, victim: int) -> bool:
	return _phase == "verdict" or (pusher != _speakers[_turn] and victim != _speakers[_turn])


func _send_order() -> void:
	var speaker: int = _speakers[_turn]
	if can_reach(speaker):
		_rpc_order.rpc_id(speaker, _turn, 1 if _truth else -1)


func _late_loader(peer_id: int) -> void:
	if (_phase == "question" or _phase == "talk") and peer_id == _speakers[_turn]:
		_send_order()


func _snapshot() -> Dictionary:
	var shown := _phase == "verdict" or _phase == "end"
	return {
		"phase": _phase,
		"left": maxf(_left, 0.0),
		"turn": _turn,
		"turns": _speakers.size(),
		"speaker": _speakers[_turn],
		"question": _question,
		"truth": (1 if _truth else -1) if shown else 0,
		"sides": _sides.duplicate() if shown else {},
		"totals": _totals.duplicate(),
		"points": _totals.duplicate() if _phase == "end" else {},
		"players": players.duplicate(),
		"names": names.duplicate(),
	}


# =======================================================================
# Every peer
# =======================================================================

@rpc("authority", "call_local", "reliable")
func _rpc_order(turn: int, order: int) -> void:
	my_order = order
	_stood_turn = turn
	refresh()


func am_speaker() -> bool:
	return state.get("speaker", 0) == me()


func _on_state(before: Dictionary) -> void:
	if before.is_empty():
		var i: int = state["players"].find(me())
		var n: int = state["players"].size()
		_player.global_position = Vector3(1.25, 0, 0).rotated(Vector3.UP, TAU * maxi(i, 0) / maxi(n, 1) + 0.6)
		_look_at(Vector3(0, 1.5, 0))
	var fresh: bool = before.get("turn") != state["turn"] or before.get("speaker") != state["speaker"]
	if fresh and state["phase"] != "end":
		if am_speaker():
			_player.global_position = Vector3(0, CRATE_HEIGHT + 0.02, 0)
			_player.velocity = Vector3.ZERO
			Juice.banner("À VOUS DE PARLER", UiStyle.GOLD, "Lisez votre ordre secret", 0.9)
		else:
			my_order = 0
			if before.get("speaker", 0) == me():  # off the crate
				_player.global_position = Vector3(1.2, 0, 0)
			AudioManager.play("juice_whoosh")
	if before.get("phase") != state["phase"]:
		match state["phase"]:
			"talk":
				AudioManager.play("ui_open")
			"verdict":
				AudioManager.play("juice_drumroll")


func _look_at(target: Vector3) -> void:
	var to: Vector3 = target - (_player.global_position + Vector3(0, 1.6, 0))
	_player.rotation = Vector3(0, atan2(-to.x, -to.z), 0)
	_player.get_node("Head").rotation.x = 0.0


## The crate, the two painted halves of the carpet and their signs.
func _build_sides() -> void:
	var crate := DecorProps.prop_node(self, "Crate", Vector3.ZERO)
	DecorKit.merged(crate, [[DecorKit.box(Vector3(0.9, CRATE_HEIGHT, 0.9)), DecorKit.xf(Vector3(0, CRATE_HEIGHT / 2.0, 0))]],
		DecorKit.plain(Color(0.36, 0.2, 0.1), 0.8), "Wood")
	DecorKit.merged(crate, [
		[DecorKit.box(Vector3(0.96, 0.05, 0.96)), DecorKit.xf(Vector3(0, CRATE_HEIGHT - 0.03, 0))],
		[DecorKit.box(Vector3(0.96, 0.05, 0.96)), DecorKit.xf(Vector3(0, 0.03, 0))],
	], DecorKit.plain(Color(0.22, 0.12, 0.07), 0.8), "Slats")
	DecorProps.prop_collision(crate, Vector3(0.9, CRATE_HEIGHT, 0.9), Vector3(0, CRATE_HEIGHT / 2.0, 0))
	house.assign_zone(crate, House.HALL_ZONE)
	for side in [TRUE_SIDE, LIE_SIDE]:
		var z := -1.0 if side == TRUE_SIDE else 1.0
		var color: Color = UiStyle.OK if side == TRUE_SIDE else UiStyle.ACCENT
		var root := DecorProps.prop_node(self, "Side%d" % side, Vector3.ZERO)
		_floors[side] = DecorProps._own_emissive(color, 0.16)
		_floors[side].albedo_color = color.darkened(0.55)
		DecorKit.merged(root, [[DecorKit.box(Vector3(3.2, 0.012, FAR - LINE)), DecorKit.xf(Vector3(0, 0.006, z * (FAR + LINE) / 2.0))]], _floors[side], "Floor")
		DecorKit.merged(root, [[DecorKit.box(Vector3(3.2, 0.016, 0.1)), DecorKit.xf(Vector3(0, 0.009, z * LINE))]], DecorKit.emissive(color, 2.2), "Line")
		var text := "VÉRITÉ" if side == TRUE_SIDE else "ARNAQUE"
		DecorKit.merged(root, [[DecorKit.box(Vector3(2.3, 0.62, 0.06)), DecorKit.xf(Vector3(0, 2.62, z * (LINE + 0.5)))]], DecorKit.plain(Color(0.05, 0.04, 0.05), 0.5), "Board")
		_signs[side] = []
		for facing in [1.0, -1.0]:
			var label := Label3D.new()
			label.text = text
			label.font = DecorKit.font("ui")
			label.font_size = 150
			label.pixel_size = 0.0036
			label.modulate = color
			label.outline_size = 0
			label.double_sided = false
			label.position = Vector3(0, 2.62, z * (LINE + 0.5) + facing * 0.036)
			label.rotation.y = 0.0 if facing > 0.0 else PI
			root.add_child(label)
			_signs[side].append(label)
		var paint := Label3D.new()  # on the carpet, read from the crate
		paint.text = text
		paint.font = DecorKit.font("ui")
		paint.font_size = 200
		paint.pixel_size = 0.0052
		paint.modulate = Color(0.04, 0.02, 0.03, 0.85)
		paint.outline_size = 0
		paint.position = Vector3(0, 0.02, z * (LINE + 1.4))
		paint.rotation = Vector3(-PI / 2.0, 0.0 if side == TRUE_SIDE else PI, 0)
		root.add_child(paint)
		house.assign_zone(root, House.HALL_ZONE)


## The question, on a card under the clock.
func _build_card() -> void:
	var card := PanelContainer.new()
	card.name = "Card"
	card.set_anchors_preset(Control.PRESET_CENTER_TOP)
	card.offset_top = 122
	card.grow_horizontal = Control.GROW_DIRECTION_BOTH
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_theme_stylebox_override("panel", UiStyle.panel_box(UiStyle.GOLD, Color(UiStyle.PANEL, 0.86), 16))
	hud.add_child(card)
	var box := VBoxContainer.new()
	card.add_child(box)
	question_label = UiStyle.hud_label(34)
	box.add_child(question_label)
	order_label = UiStyle.hud_label(46)
	box.add_child(order_label)


func side() -> int:
	return side_of(_player.global_position)


func refresh() -> void:
	if state.is_empty() or clock_label == null or question_label == null:
		return
	var phase: String = state["phase"]
	var left := live("left")
	var who := name_of(int(state["speaker"]))
	set_clock(left, phase == "talk" and left < 5.0)
	status_label.text = "Rat %d / %d : %s" % [int(state["turn"]) + 1, int(state["turns"]), who]
	corner_label.text = "Vous : %d pts" % int(state["totals"].get(me(), 0))
	house.shove.mine_allowed = not am_speaker()
	var card: Control = question_label.get_parent().get_parent()
	card.visible = phase == "question" or phase == "talk"
	question_label.text = QUESTIONS[int(state["question"])]
	order_label.visible = am_speaker()
	order_label.text = {1: "DITES LA VÉRITÉ", -1: "MENTEZ !"}.get(my_order, "")
	order_label.add_theme_color_override("font_color", UiStyle.OK if my_order > 0 else UiStyle.ACCENT)
	if phase == "talk" and left < 5.0 and ceili(left) != _last_tick:
		_last_tick = ceili(left)
		AudioManager.play("countdown_tick")
		Juice.beat()
	match phase:
		"question":
			say("" if am_speaker() else "%s VA RÉPONDRE" % who.to_upper(), "" if am_speaker() else "On lui a dit de mentir... ou pas")
		"talk":
			if am_speaker():
				say("RÉPONDEZ À VOIX HAUTE", "+%d par rat qui se trompe" % GameManager.shown(FOOLED_POINTS), UiStyle.GOLD)
			else:
				match side():
					TRUE_SIDE:
						say("VOUS LE CROYEZ", "Restez là jusqu'à 0:00... ou poussez", UiStyle.OK)
					LIE_SIDE:
						say("VOUS NE LE CROYEZ PAS", "Restez là jusqu'à 0:00... ou poussez", UiStyle.ACCENT)
					_:
						say("CHOISISSEZ UN CÔTÉ", "VÉRITÉ d'un côté du hall, ARNAQUE de l'autre")
		"verdict":
			_refresh_verdict()
		"end":
			say("FIN DES AVEUX", "Vous : +%d" % GameManager.shown(int(state["totals"].get(me(), 0))), UiStyle.GOLD)
	for s in _floors:
		var lit := 0.16
		if phase == "verdict" and float(state["left"]) - left >= REVEAL_AT:
			lit = 0.8 + 0.3 * sin(Time.get_ticks_msec() / 70.0) if s == int(state["truth"]) else 0.02
		elif phase == "talk" and side() == s:
			lit = 0.4
		_floors[s].emission_energy_multiplier = lit


func _refresh_verdict() -> void:
	if float(state["left"]) - live("left") < REVEAL_AT:
		say("ET C'ÉTAIT...")
		return
	var truth := int(state["truth"])
	var mine := int(state["sides"].get(me(), 0))
	var fooled: int = state["sides"].values().filter(func(s): return s == -truth).size()
	if _revealed_turn != int(state["turn"]):
		_revealed_turn = int(state["turn"])
		Juice.banner("LA VÉRITÉ !" if truth > 0 else "UNE ARNAQUE !", UiStyle.OK if truth > 0 else UiStyle.ACCENT,
			"%s a berné %d rat%s" % [name_of(int(state["speaker"])), fooled, "s" if fooled > 1 else ""], 1.6)
		Juice.shake(0.4)
		AudioManager.play("juice_cymbal")
		if (am_speaker() and fooled > 0) or mine == truth:
			AudioManager.play("juice_win")
			Juice.confetti(0.5 + 0.15 * (fooled if am_speaker() else 0))
		elif mine == -truth:
			AudioManager.play("juice_lose")
	if am_speaker():
		say("+%d" % GameManager.shown(fooled * FOOLED_POINTS) if fooled > 0 else "PERSONNE N'EST TOMBÉ DANS LE PANNEAU", "%d rat(s) berné(s)" % fooled if fooled > 0 else "", UiStyle.GOLD)
	elif mine == 0:
		say("PAS DE CÔTÉ, PAS DE POINT", "", UiStyle.TEXT_DIM)
	else:
		say("BIEN VU : +%d" % GameManager.shown(RIGHT_POINTS) if mine == truth else "BERNÉ !", "", UiStyle.OK if mine == truth else UiStyle.DANGER)


## perf_scenes.gd: a verdict with everybody on the wrong side.
func dev_play_show() -> void:
	_player.global_position = Vector3(0, 0, 8.5)
	_look_at(Vector3(0, 1.4, 0))
	for peer_id in players:
		_sides[peer_id] = LIE_SIDE
	_truth = true
	_srv_phase("verdict", VERDICT_SECONDS)
