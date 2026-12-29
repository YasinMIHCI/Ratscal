extends Node3D
## "The Two Buttons" — Prisoner's Dilemma mini-game, 3D spatial version.
##
## Everything from "Server-side turn logic" down to request_choice() /
## _rpc_submit_choice() is IDENTICAL to the 2D version — pairing, scoring,
## accumulation and the whole RPC contract with GameManager were already
## tested thoroughly (2-player and 3-player, hand-verified payoff math).
## Only the presentation and interaction layer changed: a 2D Control panel
## became a 3D room with a wall sign, two physical pedestals, and a desk
## phone, all driven by player movement + the raycast/"press E" convention.
##
## The player, movement and the PHONE are the shared base gameplay from
## player_look.gd (same as every scene: E on the phone opens the roster,
## anyone can call anyone, F/G answer). This scene only adds what's
## specific to it: the pairing, the wall sign, and the two pedestals —
## handled through get_interaction_prompt()/interact() below.
##
## One "tour" (this whole mini-game) = TURN_COUNT "manches" (turns) of
## TURN_SECONDS each — 5 x 30 s = 2:30 (owner, 2026-10-19: "au moins 30 s
## par manche", 5 manches) — advancing automatically. After the last manche,
## calls GameManager.finish_round() once with the totals.
##
## The couples of the manche are on the floating bubble in FRONT of the
## player (and their own partner on the HUD), not on the rules sheet behind
## them (owner, 2026-10-19: "chiant de devoir se retourner").

signal state_changed

const TURN_SECONDS := 30.0
const TURN_COUNT := 5
const TOTAL_SECONDS := TURN_SECONDS * TURN_COUNT  # 2:30
const REVEAL_SECONDS := 5.0  # how long the previous manche's result stays on the bubble into the new one
const BUBBLE_WIDTH_M := 2.5  # two scores per line

const CHOICE_COOPERATE := "cooperate"
const CHOICE_BETRAY := "betray"
## No button pressed this manche (AFK): 0 for them, POINTS_ABSENT_PARTNER
## for their partner, whatever the partner chose (balance audit 2026-10-17:
## counting it as a betrayal made being AFK worth twice cooperating).
const CHOICE_ABSENT := "absent"
## Payoffs (balance audit 2026-10-17, owner: "pas autant" than ÷3 -> ÷1.5).
const POINTS_COOPERATE := 2  # both cooperate: each
const POINTS_BETRAY := 4  # a betrayal against a cooperator (the cooperator: 0)
const POINTS_ABSENT_PARTNER := 1  # the partner of an absent player

const DecorKit := preload("res://scripts/decor/decor_kit.gd")
const DecorProps := preload("res://scripts/decor/decor_props.gd")
const DecorLayout := preload("res://scripts/decor/decor_layout.gd")
const UiStyle := preload("res://scripts/ui_style.gd")
const RoundJuice := preload("res://scripts/round_juice.gd")

const COL_GREEN_BTN  := Color(0.15, 0.85, 0.35)
const COL_RED_BTN    := Color(0.9, 0.15, 0.15)

## Read-only from presentation code — the server-synced mirror every peer
## (host included) actually draws from. Never written to directly;
## _sync_state replaces it wholesale, same pattern as GameManager.state.
const AnswerReminder := preload("res://scripts/answer_reminder.gd")
var reminder: CanvasLayer  # answer_reminder.gd
var state := {
	"turn_number": 0,
	"pairs": [],              # Array[Array[int,int]] of peer ids, this turn
	"benched": -1,            # peer id sitting out this turn, or -1
	# Time left as of this broadcast, in seconds. Durations, not timestamps:
	# Time.get_ticks_msec() is per-process (time since that PC launched the
	# game), so the host's timestamps meant nothing on a client's clock.
	# Clients count down from when they received it (_state_received_ms).
	"turn_seconds_left": TURN_SECONDS,
	"match_seconds_left": TOTAL_SECONDS,
	"resolved_turn": 0,       # the last turn whose result is in last_results
	"last_results": {},       # peer_id(int) -> {"partner_id":int,"partner_name":String,"my_choice":String,"partner_choice":String,"points":int}
	"accumulated": {},        # peer_id(int) -> int
}

# ---------------------------------------------------------------------
# Server-only authoritative data. Never read from presentation code.
# ---------------------------------------------------------------------
var _accumulated: Dictionary = {}   # peer_id(int) -> int
var _choices: Dictionary = {}       # peer_id(int) -> CHOICE_* string, this turn only
var _previous_pairs: Array = []
var _previous_benched: int = -1
var _turn_time_left := TURN_SECONDS
var _turn_number := 0
var _finished := false
## After the last manche: its result stays this long before the scoreboard
## (it used to be cut: nobody saw how the last manche ended).
const LAST_REVEAL_SECONDS := 3.5
var _end_left := -1.0

# ---------------------------------------------------------------------
# 3D scene + minimal HUD
# ---------------------------------------------------------------------
var _player: CharacterBody3D
var _wall_sign: Label3D
var _score_bubble: Node3D
## choice -> {"mesh", "material", "color", "rest_y", "light"}: the pedestal
## caps, for the local press effect (see _play_press_effect()).
var _buttons: Dictionary = {}
var _feedback_label: Label
var _feedback_tween: Tween
var _hud: CanvasLayer
var _timer_label: Label  # "Manche n / 5 — s" (scripts/dev/interaction_test.gd reads it)
var _partner_label: Label  # "Votre partenaire : Bob" / "Sur le banc"
var _clock_label: Label  # whole mini-game's time left, big
var _score_label: Label
var _has_chosen_this_turn := false
var _last_tick_second := -1  # last-seconds beeps of a manche
var _last_seen_turn_number := -1  # see _redraw() for why this isn't just comparing state["turn_number"]
var _state_received_ms := 0  # local clock when `state` last arrived — see "turn_seconds_left"
var _reveal_shown := false  # whether the wall sign currently shows last manche's result


func _ready() -> void:
	_build_room()
	_build_buttons()
	_build_wall_sign()
	_build_score_bubble()
	_build_player()
	_build_hud()
	RoundJuice.attach(self, {})  # the start; each manche pays off in _show_result()
	reminder = AnswerReminder.attach(self,
		func(): return maxf(float(state["turn_seconds_left"]) - _seconds_since_state(), 0.0),
		func(): return not _has_chosen_this_turn and _my_pair_partner() != -1 and int(state["turn_number"]) >= 1,
		func(): return "Pas encore de choix cette manche — bouton VERT ou ROUGE",
		10.0)

	state_changed.connect(_redraw)

	if multiplayer.is_server():
		for peer_id in NetworkManager.players.keys():
			_accumulated[peer_id] = 0
		_srv_start_turn()
	else:
		# The first manche left the host while this scene was still loading
		# here (an RPC to a node that doesn't exist yet is dropped): ask.
		_rpc_request_state.rpc_id(1)

	_redraw()


func _process(delta: float) -> void:
	_refresh_live_hud()
	if not multiplayer.is_server() or _finished:
		return
	if _end_left >= 0.0:
		_end_left -= delta
		if _end_left < 0.0:
			_srv_finish_match()
		return
	_turn_time_left -= delta
	if _turn_time_left <= 0.0:
		_srv_resolve_turn()
		if _turn_number >= TURN_COUNT:
			_end_left = LAST_REVEAL_SECONDS
		else:
			_srv_start_turn()


# =======================================================================
# Server-side turn logic — UNCHANGED from the 2D version.
# =======================================================================

func _srv_start_turn() -> void:
	_turn_number += 1
	_turn_time_left = TURN_SECONDS
	_choices.clear()

	var draw := _draw_pairs(NetworkManager.players.keys(), _previous_pairs, _previous_benched)
	var pairs: Array = draw["pairs"]
	var benched: int = draw["benched"]
	_previous_pairs = pairs
	_previous_benched = benched

	state = {
		"turn_number": _turn_number,
		"pairs": pairs,
		"benched": benched,
		"turn_seconds_left": TURN_SECONDS,
		"match_seconds_left": 0.0,  # filled in by _broadcast_state()
		"last_results": state.get("last_results", {}),  # carried over for the reveal overlay
		"accumulated": _accumulated.duplicate(),
	}
	_broadcast_state()


func _srv_resolve_turn() -> void:
	var results := {}
	for pair in state["pairs"]:
		var a: int = pair[0]
		var b: int = pair[1]
		var choice_a: String = _choices.get(a, CHOICE_ABSENT)
		var choice_b: String = _choices.get(b, CHOICE_ABSENT)
		var payoff := _resolve_pair(choice_a, choice_b)

		_accumulated[a] = int(_accumulated.get(a, 0)) + payoff[0]
		_accumulated[b] = int(_accumulated.get(b, 0)) + payoff[1]

		results[a] = {"partner_id": b, "partner_name": _name_of(b), "my_choice": choice_a, "partner_choice": choice_b, "points": payoff[0]}
		results[b] = {"partner_id": a, "partner_name": _name_of(a), "my_choice": choice_b, "partner_choice": choice_a, "points": payoff[1]}
		for row in [[a, choice_a], [b, choice_b]]:
			if row[1] != CHOICE_ABSENT:
				GameManager.add_stat(row[0], "betray" if row[1] == CHOICE_BETRAY else "coop")

	if state["benched"] != -1:
		var benched_id: int = state["benched"]
		results[benched_id] = {"partner_id": -1, "partner_name": "", "my_choice": "", "partner_choice": "", "points": 0}

	state["last_results"] = results
	state["resolved_turn"] = _turn_number
	state["accumulated"] = _accumulated.duplicate()
	_broadcast_state()


## (+2,+2) both cooperate · (+4,0)/(0,+4) one betrays, one cooperates ·
## (0,0) both betray · an absent player (no button: CHOICE_ABSENT) gets 0
## and their partner +1, whatever they chose (both absent: 0 / 0).
func _resolve_pair(choice_a: String, choice_b: String) -> Array:
	var absent_a := choice_a == CHOICE_ABSENT
	var absent_b := choice_b == CHOICE_ABSENT
	if absent_a or absent_b:
		return [0 if absent_a else POINTS_ABSENT_PARTNER, 0 if absent_b else POINTS_ABSENT_PARTNER]
	if choice_a == CHOICE_COOPERATE and choice_b == CHOICE_COOPERATE:
		return [POINTS_COOPERATE, POINTS_COOPERATE]
	if choice_a == CHOICE_BETRAY and choice_b == CHOICE_COOPERATE:
		return [POINTS_BETRAY, 0]
	if choice_a == CHOICE_COOPERATE and choice_b == CHOICE_BETRAY:
		return [0, POINTS_BETRAY]
	return [0, 0]


func _srv_finish_match() -> void:
	_finished = true
	GameManager.finish_round(_accumulated)


## Shuffles connected players into pairs, benching one on an odd count,
## and retries a bounded number of times to avoid exactly repeating last
## turn's pairs. With exactly 2 players a repeat is mathematically the
## only option (there's only one possible pair) — this returns it rather
## than looping forever, matching the spec's "avoid... when possible".
## Also avoids benching the same player twice in a row when there's more
## than one person to choose from, so sitting out rotates fairly.
func _draw_pairs(peer_ids: Array, previous_pairs: Array, previous_benched: int) -> Dictionary:
	var ids: Array = peer_ids.duplicate()
	ids.shuffle()

	var benched := -1
	if ids.size() % 2 == 1:
		var candidates: Array = ids.duplicate()
		if previous_benched != -1 and candidates.size() > 1 and candidates.has(previous_benched):
			candidates.erase(previous_benched)
		benched = candidates[randi() % candidates.size()]
		ids.erase(benched)

	var fallback: Array = []
	for _attempt in range(8):
		var shuffled: Array = ids.duplicate()
		shuffled.shuffle()
		var pairs: Array = []
		var i := 0
		while i < shuffled.size():
			pairs.append([shuffled[i], shuffled[i + 1]])
			i += 2
		fallback = pairs
		if not _pairs_overlap(pairs, previous_pairs):
			return {"pairs": pairs, "benched": benched}
	return {"pairs": fallback, "benched": benched}


func _pairs_overlap(pairs: Array, previous_pairs: Array) -> bool:
	for p in pairs:
		for prev in previous_pairs:
			if (p[0] == prev[0] and p[1] == prev[1]) or (p[0] == prev[1] and p[1] == prev[0]):
				return true
	return false


func _name_of(peer_id: int) -> String:
	var info: Dictionary = NetworkManager.players.get(peer_id, {})
	return info.get("name", "Joueur %d" % peer_id)


func _broadcast_state() -> void:
	state["turn_seconds_left"] = maxf(_turn_time_left, 0.0)
	state["match_seconds_left"] = maxf(_turn_time_left, 0.0) + (TURN_COUNT - _turn_number) * TURN_SECONDS
	_sync_state.rpc(state)


## A client whose scene has just loaded.
@rpc("any_peer", "call_local", "reliable")
func _rpc_request_state() -> void:
	if not multiplayer.is_server() or _turn_number == 0:
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender <= 1:
		return
	var now := state.duplicate()  # not `state` itself: the host's clock reads it
	now["turn_seconds_left"] = maxf(_turn_time_left, 0.0)
	now["match_seconds_left"] = maxf(_turn_time_left, 0.0) + (TURN_COUNT - _turn_number) * TURN_SECONDS
	_sync_state.rpc_id(sender, now)


@rpc("authority", "call_local", "reliable")
func _sync_state(new_state: Dictionary) -> void:
	state = new_state
	_state_received_ms = Time.get_ticks_msec()
	state_changed.emit()


# =======================================================================
# Client-facing API
# =======================================================================

# =======================================================================
# Client-facing API — UNCHANGED from the 2D version.
# =======================================================================

func request_choice(choice: String) -> void:
	_rpc_submit_choice.rpc_id(1, choice)


@rpc("any_peer", "call_local", "reliable")
func _rpc_submit_choice(choice: String) -> void:
	if not multiplayer.is_server():
		return
	if choice != CHOICE_COOPERATE and choice != CHOICE_BETRAY:
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender == 0:
		sender = 1
	if sender == state["benched"]:
		return
	var in_a_pair := false
	for pair in state["pairs"]:
		if pair.has(sender):
			in_a_pair = true
			break
	if not in_a_pair or _choices.has(sender):
		return
	_choices[sender] = choice


func _my_id() -> int:
	return multiplayer.get_unique_id()


func _my_pair_partner() -> int:
	for pair in state["pairs"]:
		if pair[0] == _my_id():
			return pair[1]
		if pair[1] == _my_id():
			return pair[0]
	return -1


# =======================================================================
# 3D room construction
# =======================================================================

## The same room as room.tscn (shared decor kit, scripts/decor/): shell,
## phone corner on the north wall with the "interactable_phone" phone, door,
## lights, environment, screen grain. This mini-game only adds the two
## arcade buttons and the rules sheet on the south wall.
func _build_room() -> void:
	DecorKit.build_room_shell(self)
	DecorLayout.furnish_standard_room(self)
	DecorKit.add_environment(self)
	DecorKit.add_screen_fx(self)


## The two choice buttons, side by side in the middle of the room.
func _build_buttons() -> void:
	_build_one_button(Vector3(-0.9, 0, 0.3), COL_GREEN_BTN, "interactable_button_cooperate", "COOPÉRER", CHOICE_COOPERATE)
	_build_one_button(Vector3(0.9, 0, 0.3), COL_RED_BTN, "interactable_button_betray", "TRAHIR", CHOICE_BETRAY)


func _build_one_button(base_position: Vector3, color: Color, group: String, label_text: String, choice: String) -> void:
	_buttons[choice] = DecorProps.arcade_button(self, base_position, color, group, label_text)


## Rules + this client's own current partner assignment, updated every
## _redraw() — each client sets its OWN local text on its OWN local copy
## of this node, so the SAME shared 3D object correctly shows different,
## personal information to each player without any extra networking: the
## node is replicated by the scene itself (everyone loads the same
## scene), only the .text each client assigns to it differs.
## Handwritten on a big sheet pinned to the south wall, facing the buttons.
func _build_wall_sign() -> void:
	var south := DecorKit.ROOM_SIZE.z / 2.0
	_wall_sign = DecorProps.pinned_paper(self, Vector3(0, 1.36, south - 0.01), Vector3(0, PI, 0.01),
		Vector2(2.3, 1.76), " ", 130, 11.0)
	_wall_sign.line_spacing = -20
	DecorProps.picture_light(self, Vector3(0, 2.38, south), PI, 1.0)


## Everyone's scores, floating in the middle of the room above the
## pedestals (shared component, see score_bubble.gd).
func _build_score_bubble() -> void:
	_score_bubble = Node3D.new()
	_score_bubble.set_script(load("res://scripts/score_bubble.gd"))
	_score_bubble.width_m = BUBBLE_WIDTH_M
	_score_bubble.position = Vector3(0, 2.0, -0.3)
	add_child(_score_bubble)


func _build_player() -> void:
	_player = CharacterBody3D.new()
	_player.name = "Player"
	# Script attached BEFORE add_child(), and all children built before that
	# too: a node's _ready() fires once, the moment it enters the tree, so
	# setting the script or adding @onready-dependent children any later
	# means _ready() never runs with them in place — the controller's own
	# _ready() (which creates the interaction raycast, captures the mouse,
	# everything) would silently never fire at all.
	_player.set_script(load("res://scripts/player_look.gd"))
	_player.interaction_handler = self  # pedestals; the phone is handled by the controller itself
	_player.show_match_overlay = false
	_player.position = Vector3(0, 0, 1.6)

	var collision := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.3
	capsule.height = 1.8
	collision.shape = capsule
	collision.position = Vector3(0, 0.9, 0)
	_player.add_child(collision)

	var head := Node3D.new()
	head.name = "Head"
	head.position = Vector3(0, 1.6, 0)
	_player.add_child(head)

	var camera := Camera3D.new()
	camera.name = "Camera3D"
	camera.current = true
	camera.fov = 75.0
	head.add_child(camera)

	add_child(_player)


func _build_hud() -> void:
	_hud = CanvasLayer.new()
	add_child(_hud)

	# Black TV-show band at the top: big clock, manche counter under it.
	var band := PanelContainer.new()
	band.set_anchors_preset(Control.PRESET_CENTER_TOP)
	band.offset_top = 12
	band.grow_horizontal = Control.GROW_DIRECTION_BOTH  # stay centered as the text width changes
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	band.add_theme_stylebox_override("panel", UiStyle.band_box())
	_hud.add_child(band)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", -8)
	band.add_child(box)

	_clock_label = UiStyle.hud_label(60)
	box.add_child(_clock_label)
	_timer_label = UiStyle.hud_label(26, UiStyle.TEXT_DIM)
	box.add_child(_timer_label)
	_partner_label = UiStyle.hud_label(32, UiStyle.GOLD)
	box.add_child(_partner_label)

	# Own score, top-left corner.
	_score_label = UiStyle.hud_label(28)
	_score_label.position = Vector2(20, 14)
	_score_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_hud.add_child(_score_label)

	# Press confirmation, lower middle of the screen; faded in/out by
	# _show_feedback().
	_feedback_label = UiStyle.hud_label(44)
	_feedback_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_feedback_label.offset_top = -170
	_feedback_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_feedback_label.modulate.a = 0.0
	_hud.add_child(_feedback_label)


# =======================================================================
# Scene-specific interactables, called by the shared player controller
# (player_look.gd). The phone isn't here: it's base gameplay, handled by
# the controller and call_ui.gd the same way in every scene.
# =======================================================================

func get_interaction_prompt(target: Node) -> String:
	if target.is_in_group("interactable_button_cooperate"):
		return "Appuyez sur E pour COOPÉRER"
	if target.is_in_group("interactable_button_betray"):
		return "Appuyez sur E pour TRAHIR"
	return ""


func interact(target: Node) -> void:
	if target.is_in_group("interactable_button_cooperate"):
		on_choice_button_interacted(CHOICE_COOPERATE)
	elif target.is_in_group("interactable_button_betray"):
		on_choice_button_interacted(CHOICE_BETRAY)


func on_choice_button_interacted(choice: String) -> void:
	if _my_pair_partner() == -1:
		_show_feedback("Vous êtes sur le banc cette manche", Color("8b87a3"))
		AudioManager.play("ui_back")
		return
	if _has_chosen_this_turn:
		_show_feedback("Choix déjà verrouillé pour cette manche", Color("8b87a3"))
		AudioManager.play("ui_back")
		return
	_has_chosen_this_turn = true
	request_choice(choice)
	_play_press_effect(choice)
	_redraw()  # wall sign: "Choix verrouille"


## LOCAL only — never sent over the network, so the other players can't
## tell what you picked (the whole point of the dilemma). The cap sinks and
## springs back, glows, throws a burst of its color on the room, and the
## HUD confirms the choice.
func _play_press_effect(choice: String) -> void:
	var b: Dictionary = _buttons[choice]
	var mesh: MeshInstance3D = b["mesh"]
	var material: StandardMaterial3D = b["material"]
	var color: Color = b["color"]
	var light: OmniLight3D = b["light"]
	AudioManager.play_at("button_press", mesh.global_position, self)

	var tween := create_tween().set_parallel()
	tween.tween_property(mesh, "position:y", b["rest_y"] - 0.06, 0.07)
	tween.chain().tween_property(mesh, "position:y", b["rest_y"], 0.3) \
		.set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	material.albedo_color = color.lightened(0.6)
	tween.tween_property(material, "albedo_color", color, 0.6)
	light.visible = true
	light.light_energy = 3.0
	Juice.shake(0.28)
	Juice.flash(color, 0.18, 0.35)
	Juice.punch(_feedback_label, 0.3)
	tween.tween_property(light, "light_energy", 0.0, 0.7)
	tween.chain().tween_callback(func(): light.visible = false)

	var text := "Vous avez choisi : COOPÉRER" if choice == CHOICE_COOPERATE else "Vous avez choisi : TRAHIR"
	_show_feedback(text, color)


func _show_feedback(text: String, color: Color) -> void:
	_feedback_label.text = text
	_feedback_label.add_theme_color_override("font_color", color)
	if _feedback_tween:
		_feedback_tween.kill()
	_feedback_label.modulate.a = 1.0
	_feedback_tween = create_tween()
	_feedback_tween.tween_interval(1.2)
	_feedback_tween.tween_property(_feedback_label, "modulate:a", 0.0, 0.5)


# =======================================================================
# Redraw: wall sign + minimal HUD
# =======================================================================

func _redraw() -> void:
	# Same genuinely-new-turn detection as the 2D version: _srv_start_turn()
	# and _srv_resolve_turn() both broadcast under the SAME turn_number (the
	# second is that turn's resolution), so comparing against the last
	# turn_number actually seen is what resets the choice lock only once
	# per turn rather than on the resolution broadcast too.
	if state["turn_number"] != _last_seen_turn_number:
		_last_seen_turn_number = state["turn_number"]
		_has_chosen_this_turn = false
		_play_turn_sounds()
	_show_result()

	var benched: int = state["benched"]
	var my_id := _my_id()

	var lines: Array[String] = []
	lines.append("LES DEUX BOUTONS")
	lines.append("Vert = Coopérer · Rouge = Trahir")
	lines.append("Les deux coopèrent : +%d / +%d" % [POINTS_COOPERATE, POINTS_COOPERATE])
	lines.append("Trahison réussie : +%d / 0" % POINTS_BETRAY)
	lines.append("Les deux trahissent : 0 / 0")
	lines.append("Pas de choix : 0 (partenaire +%d)" % POINTS_ABSENT_PARTNER)
	lines.append("")
	lines.append("Les couples : sur la bulle, au milieu")
	lines.append("%d manches de %d s" % [TURN_COUNT, int(TURN_SECONDS)])
	_wall_sign.text = "\n".join(lines)

	_reveal_shown = _time_since_turn_start() < REVEAL_SECONDS
	if my_id == benched:
		_partner_label.text = "Sur le banc cette manche"
	elif _my_pair_partner() != -1:
		_partner_label.text = "Votre partenaire : %s%s" % [_name_of(_my_pair_partner()), "  (choix verrouillé)" if _has_chosen_this_turn else ""]
	else:
		_partner_label.text = ""

	_refresh_live_hud()
	_score_bubble.set_lines(bubble_lines())
	_score_label.text = "%d pts (ce mini-jeu)" % int(state["accumulated"].get(my_id, 0))


## The bubble in front of the player: the manche's couples (mine first,
## "VOUS"), who's on the bench, my last result for REVEAL_SECONDS, then
## everyone's match total with the last manche's gain, two per line.
func bubble_lines() -> Array:
	var my_id := _my_id()
	var lines: Array = ["MANCHE %d / %d — LES COUPLES" % [state["turn_number"], TURN_COUNT]]
	var pairs: Array = state["pairs"].duplicate()
	pairs.sort_custom(func(p, _q): return p.has(my_id))
	for pair in pairs:
		var a: int = pair[0]
		var b: int = pair[1]
		if b == my_id:
			var swap := a
			a = b
			b = swap
		lines.append("%s%s + %s" % ["> " if a == my_id else "", _bubble_name(a), _bubble_name(b)])
	if int(state["benched"]) != -1:
		lines.append("Banc : %s" % _bubble_name(state["benched"]))

	var r: Dictionary = state["last_results"].get(my_id, {})
	if _reveal_shown and not r.is_empty() and int(state["turn_number"]) > 1:
		lines.append(" ")  # an empty line would collapse
		if r["partner_id"] == -1:
			lines.append("Manche d'avant : banc (0)")
		else:
			var words := {CHOICE_COOPERATE: "coopéré", CHOICE_BETRAY: "trahi"}
			lines.append("Manche d'avant : vous %s, %s %s : %+d" % [
				words.get(r["my_choice"], "rien"), r["partner_name"], words.get(r["partner_choice"], "rien"), GameManager.shown(r["points"])])

	lines.append(" ")  # an empty line would collapse
	lines.append("SCORES (+ dernière manche)")
	var rows: Array = []
	for peer_id in NetworkManager.players.keys():
		var before := int(GameManager.state["scores"].get(str(peer_id), 0))
		var gained := int(state["last_results"].get(peer_id, {}).get("points", 0))
		rows.append({"peer_id": peer_id, "total": before + GameManager.shown(int(state["accumulated"].get(peer_id, 0))), "gained": GameManager.shown(gained)})
	rows.sort_custom(func(x, y): return x["total"] > y["total"])
	var i := 0
	while i < rows.size():
		var cells: Array[String] = []
		for row in rows.slice(i, i + 2):
			cells.append("%s %d (%+d)" % [_bubble_name(row["peer_id"]), row["total"], row["gained"]])
		lines.append("   ".join(cells))
		i += 2
	return lines


func _bubble_name(peer_id: int) -> String:
	return "VOUS" if peer_id == _my_id() else _name_of(peer_id)


## A new manche: the desk bell, and how MY last manche went (the reveal).
func _play_turn_sounds() -> void:
	if state["turn_number"] <= 0:
		return
	AudioManager.play("manche_bell")


var _shown_resolved := 0


## A manche just ended: what happened to ME, in big — the betrayal most of
## all.
func _show_result() -> void:
	var resolved := int(state.get("resolved_turn", 0))
	if resolved <= _shown_resolved:
		return
	_shown_resolved = resolved
	Juice.set_tension(0.0)
	var r: Dictionary = state["last_results"].get(_my_id(), {})
	if r.is_empty() or r["partner_id"] == -1:
		return
	AudioManager.play(result_sound(r["my_choice"], r["partner_choice"]))
	var who: String = r["partner_name"]
	var points := int(r["points"])
	if r["my_choice"] == CHOICE_ABSENT:
		Juice.banner("AUCUN CHOIX", UiStyle.DANGER, "0 point — %s : +%d" % [who, GameManager.shown(POINTS_ABSENT_PARTNER)], 1.6, "")
	elif points == 0 and r["partner_choice"] == CHOICE_BETRAY:
		if r["my_choice"] == CHOICE_COOPERATE:
			Juice.banner("TRAHI !", UiStyle.DANGER, "%s a appuyé sur le rouge (+%d), et vous 0" % [who, GameManager.shown(POINTS_BETRAY)], 1.8)
			Juice.flash(UiStyle.DANGER, 0.45, 0.6)
			Juice.shake(0.6)
		else:
			Juice.banner("DOUBLE TRAHISON", UiStyle.TEXT_DIM, "vous et %s : 0 / 0" % who, 1.6)
			Juice.shake(0.25)
	elif r["partner_choice"] == CHOICE_ABSENT:
		RoundJuice.show_points(points, "%s n'a rien choisi" % who)
	elif r["my_choice"] == CHOICE_BETRAY:
		RoundJuice.show_points(points, "trahison réussie : %s vous faisait confiance" % who, true)
	else:
		RoundJuice.show_points(points, "vous et %s avez coopéré" % who)


static func result_sound(mine: String, theirs: String) -> String:
	if mine == CHOICE_ABSENT:
		return "result_both_betray"
	if theirs == CHOICE_ABSENT:
		return "result_coop"
	if mine == CHOICE_COOPERATE:
		return "result_coop" if theirs == CHOICE_COOPERATE else "result_betrayed"
	return "result_betrayer" if theirs == CHOICE_COOPERATE else "result_both_betray"


## Every frame, on every peer: the countdowns, from the durations in the
## last broadcast minus the local time since it arrived. Also redraws the
## wall sign the moment the previous manche's result should disappear.
func _refresh_live_hud() -> void:
	var since := _seconds_since_state()
	var turn_left := maxf(float(state["turn_seconds_left"]) - since, 0.0)
	var match_left := maxf(float(state["match_seconds_left"]) - since, 0.0)
	_timer_label.text = "Manche %d / %d  —  %d s" % [state["turn_number"], TURN_COUNT, ceili(turn_left)]
	# The last 3 seconds of a manche tick.
	var second := ceili(turn_left)
	if second >= 1 and second <= 5 and second != _last_tick_second:
		if second <= 3:
			AudioManager.play("countdown_tick")
		Juice.set_tension(0.3 + 0.12 * (5 - second))
		Juice.beat()
		Juice.punch(_timer_label, 0.15)
	_last_tick_second = second
	_clock_label.text = _format_time(match_left)
	if _reveal_shown and _time_since_turn_start() >= REVEAL_SECONDS:
		_redraw()


func _seconds_since_state() -> float:
	return (Time.get_ticks_msec() - _state_received_ms) / 1000.0


func _time_since_turn_start() -> float:
	return TURN_SECONDS - (float(state["turn_seconds_left"]) - _seconds_since_state())


func _format_time(seconds: float) -> String:
	var whole := ceili(seconds)
	return "%d:%02d" % [whole / 60, whole % 60]
