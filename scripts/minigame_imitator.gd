extends "res://scripts/minigame_base.gd"
## "L'imitateur" (Game_N) — redo that noise with your mouth. The owner's
## rules (2026-12-29):
##
##   - Everyone is on the radio: one line everybody hears, only the one whose
##     turn it is has their microphone open (VoiceChannel's radio line). No
##     phone meanwhile (it would tell the judge who is who).
##   - 3 players and more: a noise is played, everyone imitates THE SAME one,
##     each in turn, in a random order; the judge — somebody else each manche
##     — listens to all of them without knowing who is on ("Candidat 2") and
##     picks the best: WIN_POINTS to them, JUDGE_POINTS to the judge for
##     having chosen (no choice: nothing for anybody).
##   - 2 players: one hears the noise and imitates it, the other one picks it
##     among CHOICES: right = DUO_POINTS each. They swap each manche.
##
## Host -> state: a different one per player (_snapshot_for()): the judge gets
## the candidates' numbers, not their names, and in a duo not the noise.
## The client's only message: _rpc_pick(index), from the judge.
##
## Phases: listen -> (ready -> perform) per candidate -> judge -> result
## (every microphone open: laugh) -> next manche... -> end.

const WIN_POINTS := 3
const JUDGE_POINTS := 1
const DUO_POINTS := 2
const CHOICES := 4

const LISTEN := "listen"
const READY := "ready"
const PERFORM := "perform"
const JUDGE := "judge"
const RESULT := "result"
const END := "end"
const SECONDS := {LISTEN: 4.0, READY: 3.0, PERFORM: 4.5, JUDGE: 14.0, RESULT: 5.5, END: 4.5}
const DUO_SECONDS := {PERFORM: 8.0, JUDGE: 10.0}
const NOISE_SECONDS := 2.7  # longer noises are cut

## [AudioManager.SOUNDS id, what it is]
const NOISES := [
	["noise_siren", "une sirène de pompiers"], ["noise_mosquito", "un moustique"], ["noise_moped", "une mobylette"],
	["noise_modem", "un vieux modem"], ["noise_cuckoo", "un coucou suisse"], ["noise_whoopee", "un coussin péteur"],
	["noise_cow", "une vache"], ["noise_laser", "un pistolet laser"], ["phone_bell", "un téléphone qui sonne"],
	["phone_dial", "un vieux cadran de téléphone"], ["goofy_whistle", "une chute de dessin animé"], ["goofy_boing", "un ressort"],
	["juice_drumroll", "un roulement de tambour"], ["door_creak", "une porte qui grince"], ["juice_applause", "une foule en délire"],
	["phone_busy", "une ligne occupée"], ["gun_bang", "un coup de feu"], ["juice_splat", "un fromage qui s'écrase"],
	["goofy_birds", "des oiseaux qui tournent autour de la tête"], ["juice_heartbeat", "un cœur qui bat"],
]

const LevelMeter := preload("res://scripts/level_meter.gd")

# Host only
var _rng := RandomNumberGenerator.new()
var _phase := LISTEN
var _left := 0.0
var _manche := 0
var _manches := 0
var _duo := false
var _judges: Array = []
var _noises: Array = []  # one per manche
var _judge := 0
var _order: Array = []
var _turn := 0
var _choices: Array = []  # duo: noise indexes
var _picked := -1
var _best := 0  # the winner of this manche (0 = nobody)
var _totals: Dictionary = {}

# Presentation
var meter: Control
var sheet: Dictionary
var _sheet_key := ""
var _noise_player: AudioStreamPlayer
var _noise_stop_ms := 0


func _ready() -> void:
	build_house(false)
	build_player()
	build_radio()
	build_hud(UiStyle.ACCENT)
	meter = LevelMeter.new()
	meter.name = "Meter"
	meter.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	meter.offset_left = -340
	meter.offset_right = 340
	meter.offset_top = -430
	meter.offset_bottom = -310
	meter.source = func(): return VoiceChannel.mic_level if VoiceChannel.is_on_air() else VoiceChannel.radio_level * 1.6
	hud.add_child(meter)
	sheet = make_sheet("", UiStyle.GOLD, 620.0)
	_noise_player = AudioStreamPlayer.new()
	add_child(_noise_player)
	RoundJuice.attach(self, {"reveal": func(): return state.get("phase") == END, "best": WIN_POINTS,
		"my_points": my_final_points, "reason": func(): return "concours d'imitation"})

	AudioManager.set_music_context("")  # silence: listen
	VoiceChannel.open_radio()
	if multiplayer.is_server():
		_rng.randomize()
		srv_begin()
		CallManager.end_all_calls("Ligne coupée : tout le monde est sur la radio")
		CallManager.call_filter = func(_caller, _target): return "Tout le monde est sur la radio"
		VoiceChannel.radio_gate = _srv_gate
		_duo = players.size() < 3
		_manches = manches_for(players.size())
		_judges = draw_judges(players, _manches, _rng)
		_noises = draw_noises(_manches, _rng)
		for peer_id in players:
			_totals[peer_id] = 0
		_srv_manche()
	else:
		ask_state()
	refresh()


func _exit_tree() -> void:
	VoiceChannel.close_radio()
	if multiplayer.is_server():
		CallManager.call_filter = Callable()


# =======================================================================
# The rules — static and pure (imitator_rules_test.gd)
# =======================================================================

## About two or three minutes whatever the number of players.
static func manches_for(n: int) -> int:
	return 4 if n < 3 else (3 if n < 6 else 2)


## The judge of each manche: everybody once before anybody twice.
static func draw_judges(peers: Array, manches: int, rng: RandomNumberGenerator) -> Array:
	var bag := shuffled(peers, rng)
	var out: Array = []
	for i in manches:
		out.append(bag[i % bag.size()])
	return out


static func draw_noises(manches: int, rng: RandomNumberGenerator) -> Array:
	return shuffled(range(NOISES.size()), rng).slice(0, manches)


## The noise and CHOICES - 1 others, in any order.
static func draw_choices(noise: int, rng: RandomNumberGenerator) -> Array:
	var others := shuffled(range(NOISES.size()).filter(func(i): return i != noise), rng).slice(0, CHOICES - 1)
	return shuffled(others + [noise], rng)


static func shuffled(list: Array, rng: RandomNumberGenerator) -> Array:
	var out := list.duplicate()
	for i in range(out.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var kept = out[i]
		out[i] = out[j]
		out[j] = kept
	return out


## What a manche gives: peer -> points. `best`: the winner (0 = nobody was
## chosen); in a duo, the imitator when the other one found the noise.
static func award(duo: bool, judge: int, best: int) -> Dictionary:
	if best == 0:
		return {}
	return {best: DUO_POINTS, judge: DUO_POINTS} if duo else {best: WIN_POINTS, judge: JUDGE_POINTS}


# =======================================================================
# Host
# =======================================================================

func _srv_manche() -> void:
	_manche += 1
	_judge = _judges[_manche - 1]
	_order = shuffled(players.filter(func(p): return p != _judge and is_here(p)), _rng)
	_turn = 0
	_picked = -1
	_best = 0
	_choices = draw_choices(_noises[_manche - 1], _rng) if _duo else []
	_srv_phase(LISTEN)


func _srv_phase(phase: String) -> void:
	_phase = phase
	_left = float(DUO_SECONDS.get(phase, SECONDS[phase]) if _duo else SECONDS[phase])
	broadcast()


func _process(delta: float) -> void:
	refresh()
	if not multiplayer.is_server() or finished:
		return
	_left -= delta
	_srv_leavers()
	if _left > 0.0:
		return
	match _phase:
		LISTEN:
			_srv_phase(PERFORM if _duo else READY)
		READY:
			_srv_phase(PERFORM)
		PERFORM:
			_turn += 1
			while _turn < _order.size() and not is_here(_order[_turn]):
				_turn += 1
			_srv_phase(JUDGE if _duo or _turn >= _order.size() else READY)
		JUDGE:
			_srv_result()
		RESULT:
			if _manche < _manches and players.filter(is_here).size() >= 2:
				_srv_manche()
			else:
				_srv_phase(END)
		END:
			finish(_totals)


## The one on the air or the judge left: don't wait for them.
func _srv_leavers() -> void:
	if (_phase == READY or _phase == PERFORM) and _turn < _order.size() and not is_here(_order[_turn]):
		_phase = PERFORM
		_left = 0.0
	elif [READY, PERFORM, JUDGE].has(_phase) and not is_here(_judge):
		_srv_result()


func _srv_result() -> void:
	var gains := award(_duo, _judge, _best)
	for peer_id in gains:
		_totals[peer_id] = int(_totals.get(peer_id, 0)) + gains[peer_id]
	if _best != 0:
		GameManager.add_stat(_best, "imitations")
	_srv_phase(RESULT)


@rpc("any_peer", "call_local", "reliable")
func _rpc_pick(index: int) -> void:
	if not multiplayer.is_server():
		return
	srv_pick(sender(), index)


func srv_pick(who: int, index: int) -> void:
	if who != _judge or _picked != -1:
		return
	if _duo:
		if not [PERFORM, JUDGE].has(_phase) or index < 0 or index >= _choices.size():
			return
		_picked = index
		_best = _order[0] if _choices[index] == _noises[_manche - 1] else 0
	else:
		if _phase != JUDGE or index < 0 or index >= _order.size():
			return
		_picked = index
		_best = _order[index]
	_srv_result()


## Who may be heard now, and under which id (VoiceChannel.radio_gate).
func _srv_gate(peer_id: int) -> int:
	if _phase == PERFORM and _turn < _order.size() and _order[_turn] == peer_id:
		return 0
	if _phase == RESULT and players.has(peer_id):
		return peer_id
	return -1


func _snapshot_for(peer_id: int) -> Dictionary:
	var over := _phase == RESULT or _phase == END
	var blind: bool = peer_id == _judge and not over
	return {
		"phase": _phase,
		"left": maxf(_left, 0.0),
		"manche": _manche,
		"manches": _manches,
		"duo": _duo,
		"judge": _judge,
		"order": _order.map(func(_p): return 0) if blind and not _duo else _order.duplicate(),
		"turn": _turn,
		"noise": -1 if blind and _duo else _noises[_manche - 1],
		"choices": _choices.duplicate() if peer_id == _judge or over else [],
		"picked": _picked,
		"best": _best,
		"totals": _totals.duplicate(),
		"points": _totals.duplicate() if _phase == END else {},
		"players": players.duplicate(),
		"names": names.duplicate(),
	}


# =======================================================================
# Every peer
# =======================================================================

func am_judge() -> bool:
	return state.get("judge", 0) == me()


## Is it my turn at the microphone?
func on_stage() -> bool:
	return state.get("phase") == PERFORM and int(state["turn"]) < state["order"].size() and state["order"][int(state["turn"])] == me()


func noise_name() -> String:
	var i := int(state.get("noise", -1))
	return NOISES[i][1] if i >= 0 else "?"


func _on_state(before: Dictionary) -> void:
	var phase: String = state["phase"]
	var is_new: bool = before.get("phase") != phase or before.get("turn") != state["turn"] or before.get("manche") != state["manche"]
	VoiceChannel.set_radio_on_air(on_stage() or phase == RESULT, phase == RESULT)
	if not is_new:
		return
	meter.clear()
	VoiceChannel.radio_level = 0.0
	match phase:
		LISTEN:
			_play_noise()
			if am_judge():
				Juice.banner("VOUS ÊTES LE JUGE", UiStyle.GOLD, "Écoutez les candidats, choisissez le meilleur" if not state["duo"] else "Devinez ce que l'autre imite", 1.4)
		READY:
			_play_noise()
		PERFORM:
			_stop_noise()
			if on_stage():
				Juice.banner("À VOUS !", UiStyle.ACCENT, "Votre micro est ouvert", 0.6)
		RESULT:
			var best := int(state["best"])
			if best == me() or (best != 0 and am_judge() and state["duo"]):
				Juice.confetti(0.8)
				AudioManager.play("juice_applause")
			else:
				AudioManager.play("juice_applause" if best != 0 else "juice_lose", -4.0)
	_refresh_sheet()


func _play_noise() -> void:
	var i := int(state["noise"])
	if i < 0:
		return
	AudioManager.configure(_noise_player, NOISES[i][0])
	_noise_player.play()
	_noise_stop_ms = Time.get_ticks_msec() + int(NOISE_SECONDS * 1000.0)


func _stop_noise() -> void:
	_noise_player.stop()
	_noise_stop_ms = 0


func pick(index: int) -> void:
	_rpc_pick.rpc_id(1, index)
	close_sheets()


## The judge's sheet: the candidates (or the noises), and the original again.
func _refresh_sheet() -> void:
	var phase: String = state["phase"]
	var open: bool = am_judge() and int(state["picked"]) == -1 and (phase == JUDGE or (state["duo"] and phase == PERFORM))
	if not open:
		if is_modal_open():
			close_sheets()
		_sheet_key = ""
		return
	var key := "%d" % int(state["manche"])
	if key == _sheet_key:
		return
	_sheet_key = key
	var box: VBoxContainer = sheet["box"]
	for child in box.get_children().slice(1):
		child.queue_free()
	sheet["title"].text = "QU'EST-CE QUE C'EST ?" if state["duo"] else "QUI A FAIT LE MEILLEUR ?"
	if not state["duo"]:
		box.add_child(UiStyle.body("Le bruit : %s" % noise_name(), UiStyle.TEXT_DIM))
	var grid := GridContainer.new()
	grid.columns = 1 if state["duo"] else 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 10)
	grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	box.add_child(grid)
	var count: int = state["choices"].size() if state["duo"] else state["order"].size()
	for i in count:
		var text: String = NOISES[int(state["choices"][i])][1] if state["duo"] else "Candidat %d" % (i + 1)
		var b := make_button(text.left(1).to_upper() + text.substr(1), UiStyle.TEAL, pick.bind(i), Vector2(560 if state["duo"] else 270, 52))
		b.name = "Pick%d" % i
		grid.add_child(b)
	if not state["duo"]:
		box.add_child(make_button("RÉÉCOUTER L'ORIGINAL", UiStyle.GOLD, _play_noise, Vector2(560, 44)))
	open_sheet(sheet["root"])


func get_interaction_prompt(target: Node) -> String:
	if target.is_in_group("interactable_radio") and _sheet_key != "":
		return "Appuyez sur E pour choisir"
	return ""


func interact(target: Node) -> void:
	if target.is_in_group("interactable_radio") and _sheet_key != "":
		open_sheet(sheet["root"])


func refresh() -> void:
	if state.is_empty() or clock_label == null:
		return
	if _noise_stop_ms > 0 and Time.get_ticks_msec() > _noise_stop_ms:
		_stop_noise()
	if not VoiceChannel.is_speaking(0):
		VoiceChannel.radio_level *= 0.9
	var phase: String = state["phase"]
	var duo: bool = state["duo"]
	var order: Array = state["order"]
	var turn := int(state["turn"])
	set_clock(live("left"), phase == PERFORM or (phase == JUDGE and live("left") < 5.0))
	corner_label.text = "Vous : %d pts" % int(state["totals"].get(me(), 0))
	if AudioManager.settings.get("sfx", 1.0) < 0.08 or AudioManager.settings.get("master", 1.0) < 0.05:
		corner_label.text += "\nVos bruitages sont presque coupés :\nmontez-les dans les options [%s]" % Controls.key_name("options")
	meter.visible = phase == PERFORM or phase == RESULT
	meter.color = UiStyle.ACCENT if on_stage() else UiStyle.TEAL
	radio["grille"].emission_energy_multiplier = 0.25 + 2.2 * clampf(VoiceChannel.radio_level * 3.0, 0.0, 1.0)
	status_label.text = "Manche %d / %d — juge : %s" % [int(state["manche"]), int(state["manches"]), name_of(int(state["judge"]))]
	var who := "Candidat %d" % (turn + 1)
	if turn < order.size() and int(order[turn]) != 0:
		who = name_of(int(order[turn]))
	match phase:
		LISTEN:
			if int(state["noise"]) < 0:
				say("%s ÉCOUTE UN BRUIT..." % name_of(int(order[0])).to_upper(), "Vous allez devoir le reconnaître")
			else:
				say("ÉCOUTEZ BIEN", noise_name(), UiStyle.TEAL)
		READY:
			if turn < order.size() and order[turn] == me():
				say("PRÉPAREZ-VOUS...", "Dans %d s, c'est à vous : %s" % [ceili(live("left")), noise_name()], UiStyle.GOLD)
			else:
				say("%s SE PRÉPARE" % who.to_upper(), noise_name())
		PERFORM:
			if on_stage():
				say("FAITES : %s !" % noise_name().to_upper(), "Votre micro est COUPÉ — touche %s" % Controls.key_name("mute_mic") if VoiceChannel.muted else "Micro ouvert, tout le monde vous écoute", UiStyle.ACCENT)
			else:
				say("%s EST À L'ANTENNE" % who.to_upper(), "Vous êtes coupé, riez tranquille" if not duo else "Qu'est-ce que c'est ?")
		JUDGE:
			say("CHOISISSEZ" if am_judge() else "%s RÉFLÉCHIT..." % name_of(int(state["judge"])).to_upper(), "", UiStyle.GOLD)
		RESULT:
			_say_result()
		END:
			say("FIN DU CONCOURS", "Vous : +%d" % GameManager.shown(int(state["totals"].get(me(), 0))), UiStyle.GOLD)
	_refresh_bubble()


func _say_result() -> void:
	var best := int(state["best"])
	if state["duo"]:
		if best != 0:
			say("TROUVÉ : %s" % noise_name().to_upper(), "+%d chacun" % GameManager.shown(DUO_POINTS), UiStyle.OK)
		elif int(state["picked"]) == -1:
			say("TROP TARD", "C'était %s" % noise_name(), UiStyle.DANGER)
		else:
			say("RATÉ !", "C'était %s, pas %s" % [noise_name(), NOISES[int(state["choices"][int(state["picked"])])][1]], UiStyle.DANGER)
	elif best == 0:
		say("LE JUGE N'A PAS CHOISI", "Personne ne marque", UiStyle.DANGER)
	else:
		say("%s GAGNE !" % name_of(best).to_upper(), "+%d — micros ouverts : applaudissez" % GameManager.shown(WIN_POINTS), UiStyle.GOLD)


func _refresh_bubble() -> void:
	var phase: String = state["phase"]
	var order: Array = state["order"]
	var lines: Array = ["L'IMITATEUR", noise_name() if int(state["noise"]) >= 0 else "???", ""]
	if on_stage():
		lines = ["", noise_name(), ""]  # the banner's place, and nothing else to read
	elif state["duo"]:
		lines.append("Devinez !" if am_judge() else "Faites-lui deviner")
	else:
		var turn := int(state["turn"])
		for i in order.size():
			var who := "Candidat %d" % (i + 1) if int(order[i]) == 0 else name_of(int(order[i]))
			var mark := "> " if i == turn and (phase == READY or phase == PERFORM) else ""
			if phase == RESULT and int(order[i]) == int(state["best"]):
				mark = "+%d " % GameManager.shown(WIN_POINTS)
			lines.append(mark + who)
	set_bubble(lines)


## perf_scenes.gd / screenshots: somebody on the air.
func dev_play_show() -> void:
	_player.global_position = House.room_transform(house.local_room()) * Vector3(0.2, 0, 1.4)
	_judge = players[-1]
	_order = players.filter(func(p): return p != _judge)
	_srv_phase(PERFORM)
	VoiceChannel.radio_level = 0.4
