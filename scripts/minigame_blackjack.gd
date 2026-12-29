extends Node3D
## "Le Black Jack du rat" (Game_L, owner's idea 2026-10-20) — closest to 21
## without going over. Details (mine, to review):
##
##   - Everyone stays shut in their own room (the house, doors locked), the
##     radio in the middle: E opens your hand (modal sheet).
##   - Two cards each to start, from one shared deck (52 cards, 4 of each
##     rank, a fresh deck if it runs out). Ace = 1 or 11 (the best),
##     2..10 their value, Valet / Dame / Roi = 10.
##   - TIRER: one more card. Over 21 = "sauté" (busted): out, 0. RESTER:
##     your hand is locked. Busted / standing are public; the cards aren't.
##   - ÉCHANGER (the phone is the game): pick one of your cards and a player
##     still playing; they see that card and give one of theirs in return —
##     or refuse. Neither knows the other's hand otherwise: negotiate, lie.
##     An offer lasts OFFER_SECONDS; one pending offer per player. A swap
##     that takes a hand over 21 busts it.
##   - GAME_SECONDS (2:00), or earlier when nobody is still playing. Then
##     every hand is shown one by one; the best total <= 21 wins POINTS (3),
##     +BLACKJACK_BONUS (1) for exactly 21; ties: all of them; nobody under
##     22: nobody.
##
## Server authority (CLAUDE.md §5): the deck and the hands are server-only;
## each client gets ITS OWN hand and offers (_rpc_private). Actions are
## any_peer + call_local RPCs, validated by the static, pure rules (tested
## offline: blackjack_rules_test.gd). At the end: phase "reveal" FIRST,
## the hands and points broadcast once, reveal_seconds() later
## GameManager.finish_round() ONCE.

signal state_changed
## Emitted once, right before the one GameManager.finish_round() call (tests).
signal round_finished(totals: Dictionary)
## My hand / offers as the server sent them (tests).
signal private_changed

const GAME_SECONDS := 120.0
const FINAL_COUNTDOWN := 10
const POINTS := 3
const BLACKJACK_BONUS := 1
const OFFER_SECONDS := 20.0
const REVEAL_INTRO_SECONDS := 1.5
const REVEAL_STEP_SECONDS := 1.0  # per hand
const VERDICT_SECONDS := 5.0

const PHASE_PLAY := "play"
const PHASE_REVEAL := "reveal"
const PLAYING := "play"
const STOOD := "stand"
const BUST := "bust"

const RANK_NAMES := ["", "As", "2", "3", "4", "5", "6", "7", "8", "9", "10", "Valet", "Dame", "Roi"]

const RADIO_POSITION := Vector3(0, 0, -0.55)
const BUBBLE_POSITION := Vector3(0, 1.9, -0.6)
const BUBBLE_WIDTH_M := 2.3

const DecorKit := preload("res://scripts/decor/decor_kit.gd")
const DecorProps := preload("res://scripts/decor/decor_props.gd")
const UiStyle := preload("res://scripts/ui_style.gd")
const RoundJuice := preload("res://scripts/round_juice.gd")
const House := preload("res://scripts/house/house.gd")

const SOUNDS := {
	"tick": preload("res://assets/sounds/tick_004.ogg"),
	"lock": preload("res://assets/sounds/metalLatch.ogg"),
	"step": preload("res://assets/sounds/metalClick.ogg"),
	"win": preload("res://assets/sounds/threeTone2.ogg"),
	"lose": preload("res://assets/sounds/bong_001.ogg"),
	"bust": preload("res://assets/sounds/zapThreeToneDown.ogg"),
}

## Read-only server-synced mirror. No card before the reveal.
var state := {
	"phase": PHASE_PLAY,
	"seconds_left": GAME_SECONDS,
	"players": [],
	"names": {},
	"status": {},  # peer -> PLAYING / STOOD / BUST
	"counts": {},  # peer -> how many cards
	"reveal_elapsed": 0.0,
	"hands": {},  # from the reveal on: peer -> [ranks]
	"points": {},
}
## Mine (from _rpc_private).
var my_hand: Array = []
var offer_in: Dictionary = {}  # {"from", "card"}: someone offers me this card
var offer_out: Dictionary = {}  # {"to", "index"}: my offer waiting

var house: Node3D
var bubble: Node3D

# Server only.
var _rng := RandomNumberGenerator.new()
var _g: Dictionary = {}
var _time_left := GAME_SECONDS
var _reveal_elapsed := 0.0
var _phase := PHASE_PLAY
var _points: Dictionary = {}
var _finished := false

# Presentation.
var _player: CharacterBody3D
var _clock_label: Label
var _status_label: Label
var _hand_label: Label
var _hint_label: Label
var _reveal_label: Label
var _reveal_sub_label: Label
var _sheet_modal: Control
var _sheet_box: VBoxContainer
var _selected_card := -1
var _audio: Array[AudioStreamPlayer] = []
var _state_received_ms := 0
var _last_beep := -1
var _shown_steps := -1
var _verdict_shown := false
var _bubble_key := ""
var _sheet_key := ""


func _ready() -> void:
	house = House.new()  # script set before add_child (CLAUDE.md §5)
	house.name = "House"
	house.doors_allowed = false
	add_child(house)
	DecorKit.add_environment(self)
	DecorKit.add_screen_fx(self)
	_build_player()
	house.place_player(_player)
	_build_my_room()
	_build_hud()
	_build_sheet()
	RoundJuice.attach(self, {"time_up": "LES JEUX SONT FAITS !", "seconds_left": live_seconds_left, "clock": _clock_label,
		"reveal": is_revealing, "best": POINTS + BLACKJACK_BONUS,
		"my_points": func(): return int(state["points"].get(multiplayer.get_unique_id(), 0)) if verdict_reached() else null,
		"reason": func(): return "%d%s" % [hand_total(my_hand), " — sauté" if hand_total(my_hand) > 21 else (" — BLACK JACK !" if hand_total(my_hand) == 21 else "")]})

	_state_received_ms = Time.get_ticks_msec()
	if multiplayer.is_server():
		_rng.randomize()
		_g = new_game(NetworkManager.players.keys(), NetworkManager.players, _rng)
		_broadcast_state()
		for peer_id in _g["players"]:
			_send_private(peer_id)
	else:
		_rpc_request_state.rpc_id(1)
	_refresh()


func _process(delta: float) -> void:
	_refresh()
	if not multiplayer.is_server() or _finished:
		return
	if _phase == PHASE_PLAY:
		_time_left -= delta
		var expired := expire_offers(_g, delta)
		if expired["changed"]:
			_g = expired["game"]
			for peer_id in expired["touched"]:
				_send_private(peer_id)
		if _time_left <= 0.0 or nobody_playing(_g):
			_srv_reveal()
	else:
		_reveal_elapsed += delta
		if _reveal_elapsed >= reveal_seconds(_g["players"].size()):
			_srv_finish()


# =======================================================================
# The rules — static and pure (tested offline: blackjack_rules_test.gd)
# =======================================================================

## A rank (1 = As .. 13 = Roi) as a card name.
static func card_name(rank: int) -> String:
	return RANK_NAMES[rank] if rank >= 1 and rank <= 13 else "?"


## The best total of a hand: aces count 11 while that stays <= 21.
static func hand_total(hand: Array) -> int:
	var total := 0
	var aces := 0
	for rank in hand:
		total += mini(int(rank), 10) if int(rank) != 1 else 1
		aces += 1 if int(rank) == 1 else 0
	while aces > 0 and total + 10 <= 21:
		total += 10
		aces -= 1
	return total


## 52 cards (4 of each rank), shuffled.
static func new_deck(rng: RandomNumberGenerator) -> Array:
	var deck: Array = []
	for rank in range(1, 14):
		for i in 4:
			deck.append(rank)
	for i in range(deck.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = deck[i]
		deck[i] = deck[j]
		deck[j] = tmp
	return deck


## A fresh game: a deck, two cards each (sorted players), everyone playing.
static func new_game(peers: Array, info: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var players := peers.duplicate()
	players.sort()
	var g := {"deck": new_deck(rng), "players": players, "names": {}, "hands": {}, "status": {}, "offers": {}}
	for peer_id in players:
		g["names"][peer_id] = str(info.get(peer_id, {}).get("name", "Joueur %d" % peer_id))
		g["hands"][peer_id] = []
		g["status"][peer_id] = PLAYING
	for deal_round in 2:
		for peer_id in players:
			g = _draw_to(g, peer_id, rng)
	return g


static func _draw_to(g: Dictionary, peer_id: int, rng: RandomNumberGenerator) -> Dictionary:
	var n := g.duplicate(true)
	if n["deck"].is_empty():
		n["deck"] = new_deck(rng)
	n["hands"][peer_id].append(n["deck"].pop_back())
	return n


## One more card for `peer_id` (if playing); over 21: busted.
static func hit(g: Dictionary, peer_id: int, rng: RandomNumberGenerator) -> Dictionary:
	if g["status"].get(peer_id, "") != PLAYING:
		return g.duplicate(true)
	var n := _draw_to(g, peer_id, rng)
	if hand_total(n["hands"][peer_id]) > 21:
		n["status"][peer_id] = BUST
		n = _drop_offers_of(n, peer_id)
	return n


## `peer_id` keeps their hand (if playing).
static func stand(g: Dictionary, peer_id: int) -> Dictionary:
	var n := g.duplicate(true)
	if n["status"].get(peer_id, "") == PLAYING:
		n["status"][peer_id] = STOOD
		n = _drop_offers_of(n, peer_id)
	return n


## Why `from` can't offer their card `index` to `to` ("" = they can).
static func offer_refusal(g: Dictionary, from: int, to: int, index: int) -> String:
	if g["status"].get(from, "") != PLAYING:
		return "vous ne jouez plus"
	if from == to or g["status"].get(to, "") != PLAYING:
		return "ce joueur ne joue plus"
	if index < 0 or index >= g["hands"][from].size():
		return "carte invalide"
	if _offer_of(g, from) != -1 or g["offers"].has(from) or g["offers"].has(to) or _offer_of(g, to) != -1:
		return "un echange est deja en cours"
	return ""


## The player `from` has offered to (-1: none).
static func _offer_of(g: Dictionary, from: int) -> int:
	for to in g["offers"]:
		if int(g["offers"][to]["from"]) == from:
			return int(to)
	return -1


## `from` offers their card `index` to `to` (check offer_refusal() first).
static func offer(g: Dictionary, from: int, to: int, index: int) -> Dictionary:
	var n := g.duplicate(true)
	n["offers"][to] = {"from": from, "index": index, "left": OFFER_SECONDS}
	return n


## `to` answers the offer made to them: accept with their card `index`
## (the two cards are swapped; a hand over 21 is busted), or refuse
## (`accept` false). No offer / a bad index: unchanged.
static func answer(g: Dictionary, to: int, accept: bool, index: int) -> Dictionary:
	var n := g.duplicate(true)
	if not n["offers"].has(to):
		return n
	var o: Dictionary = n["offers"][to]
	n["offers"].erase(to)
	if not accept:
		return n
	var from := int(o["from"])
	if n["status"].get(from, "") != PLAYING or n["status"].get(to, "") != PLAYING:
		return n
	if index < 0 or index >= n["hands"][to].size() or int(o["index"]) >= n["hands"][from].size():
		return n
	var mine: int = n["hands"][to][index]
	n["hands"][to][index] = n["hands"][from][int(o["index"])]
	n["hands"][from][int(o["index"])] = mine
	for peer_id in [from, to]:
		if hand_total(n["hands"][peer_id]) > 21:
			n["status"][peer_id] = BUST
	return n


## `from` takes their offer back.
static func cancel_offer(g: Dictionary, from: int) -> Dictionary:
	var n := g.duplicate(true)
	var to := _offer_of(n, from)
	if to != -1:
		n["offers"].erase(to)
	return n


static func _drop_offers_of(g: Dictionary, peer_id: int) -> Dictionary:
	var n := g.duplicate(true)
	n["offers"].erase(peer_id)
	var to := _offer_of(n, peer_id)
	if to != -1:
		n["offers"].erase(to)
	return n


## Offers age by `delta`; returns {"game", "changed", "touched": peers to tell}.
static func expire_offers(g: Dictionary, delta: float) -> Dictionary:
	if g["offers"].is_empty():
		return {"game": g, "changed": false, "touched": []}
	var n := g.duplicate(true)
	var touched: Array = []
	for to in n["offers"].keys():
		n["offers"][to]["left"] = float(n["offers"][to]["left"]) - delta
		if n["offers"][to]["left"] <= 0.0:
			touched.append_array([int(to), int(n["offers"][to]["from"])])
			n["offers"].erase(to)
	return {"game": n, "changed": not touched.is_empty(), "touched": touched}


static func nobody_playing(g: Dictionary) -> bool:
	for peer_id in g["players"]:
		if g["status"][peer_id] == PLAYING:
			return false
	return true


## The players with the best total <= 21 (several on a tie), sorted.
static func winners(hands: Dictionary) -> Array:
	var best := -1
	for peer_id in hands:
		var t := hand_total(hands[peer_id])
		if t <= 21:
			best = maxi(best, t)
	var out: Array = []
	if best < 0:
		return out
	for peer_id in hands:
		if hand_total(hands[peer_id]) == best:
			out.append(peer_id)
	out.sort()
	return out


## peer -> points for every peer of `players`: POINTS to the winners
## (+BLACKJACK_BONUS at exactly 21), 0 to everyone else.
static func compute_points(hands: Dictionary, players: Array) -> Dictionary:
	var points := {}
	for peer_id in players:
		points[peer_id] = 0
	for peer_id in winners(hands):
		points[peer_id] = POINTS + (BLACKJACK_BONUS if hand_total(hands[peer_id]) == 21 else 0)
	return points


static func reveal_seconds(players: int) -> float:
	return REVEAL_INTRO_SECONDS + players * REVEAL_STEP_SECONDS + VERDICT_SECONDS


# =======================================================================
# Server
# =======================================================================

func _sender() -> int:
	var sender := multiplayer.get_remote_sender_id()
	return sender if sender != 0 else 1


func _playing_now() -> bool:
	return _phase == PHASE_PLAY and not _finished and not _g.is_empty()


@rpc("any_peer", "call_local", "reliable")
func _rpc_hit() -> void:
	if not multiplayer.is_server() or not _playing_now():
		return
	var sender := _sender()
	var before: Dictionary = _g["offers"].duplicate(true)
	_g = hit(_g, sender, _rng)
	_after_change(sender, before)


@rpc("any_peer", "call_local", "reliable")
func _rpc_stand() -> void:
	if not multiplayer.is_server() or not _playing_now():
		return
	var sender := _sender()
	var before: Dictionary = _g["offers"].duplicate(true)
	_g = stand(_g, sender)
	_after_change(sender, before)


@rpc("any_peer", "call_local", "reliable")
func _rpc_offer(to: int, index: int) -> void:
	if not multiplayer.is_server() or not _playing_now():
		return
	var sender := _sender()
	if offer_refusal(_g, sender, to, index) == "":
		_g = offer(_g, sender, to, index)
		_send_private(to)
	_send_private(sender)


@rpc("any_peer", "call_local", "reliable")
func _rpc_answer(accept: bool, index: int) -> void:
	if not multiplayer.is_server() or not _playing_now():
		return
	var sender := _sender()
	var o: Dictionary = _g["offers"].get(sender, {})
	_g = answer(_g, sender, accept, index)
	_broadcast_state()
	_send_private(sender)
	if not o.is_empty():
		_send_private(int(o["from"]))
		var from := int(o["from"])
		if from == 1 or multiplayer.get_peers().has(from):
			_rpc_swap_result.rpc_id(from, accept)


@rpc("any_peer", "call_local", "reliable")
func _rpc_cancel() -> void:
	if not multiplayer.is_server() or not _playing_now():
		return
	var sender := _sender()
	var to := _offer_of(_g, sender)
	_g = cancel_offer(_g, sender)
	_send_private(sender)
	if to != -1:
		_send_private(to)


## After a hit / stand: everyone's statuses; me; whoever lost an offer.
func _after_change(sender: int, offers_before: Dictionary) -> void:
	_broadcast_state()
	_send_private(sender)
	for to in offers_before:
		if not _g["offers"].has(to):
			_send_private(int(to))
			_send_private(int(offers_before[to]["from"]))


func _send_private(peer_id: int) -> void:
	if _g.is_empty() or not (peer_id == 1 or multiplayer.get_peers().has(peer_id)):
		return
	var incoming := {}
	if _g["offers"].has(peer_id):
		var o: Dictionary = _g["offers"][peer_id]
		incoming = {"from": int(o["from"]), "card": int(_g["hands"][int(o["from"])][int(o["index"])])}
	var outgoing := {}
	var to := _offer_of(_g, peer_id)
	if to != -1:
		outgoing = {"to": to, "index": int(_g["offers"][to]["index"])}
	_rpc_private.rpc_id(peer_id, _g["hands"].get(peer_id, []).duplicate(), incoming, outgoing)


func _srv_reveal() -> void:
	_time_left = 0.0
	_phase = PHASE_REVEAL  # FIRST: anything arriving from now on is refused
	_reveal_elapsed = 0.0
	_g["offers"] = {}
	_points = compute_points(_g["hands"], _g["players"])
	_broadcast_state()


func _srv_finish() -> void:
	_finished = true
	var totals := _points.duplicate()
	for peer_id in NetworkManager.players.keys():
		if not totals.has(peer_id):
			totals[peer_id] = 0
	round_finished.emit(totals)
	GameManager.finish_round(totals)


func _state_snapshot() -> Dictionary:
	var revealed := _phase == PHASE_REVEAL
	var counts := {}
	for peer_id in _g.get("players", []):
		counts[peer_id] = _g["hands"][peer_id].size()
	return {
		"phase": _phase,
		"seconds_left": maxf(_time_left, 0.0),
		"players": _g.get("players", []).duplicate(),
		"names": _g.get("names", {}).duplicate(),
		"status": _g.get("status", {}).duplicate(),
		"counts": counts,
		"reveal_elapsed": _reveal_elapsed,
		"hands": _g["hands"].duplicate(true) if revealed else {},
		"points": _points.duplicate() if revealed else {},
	}


func _broadcast_state() -> void:
	_sync_state.rpc(_state_snapshot())


@rpc("any_peer", "call_local", "reliable")
func _rpc_request_state() -> void:
	if not multiplayer.is_server():
		return
	var sender := _sender()
	_sync_state.rpc_id(sender, _state_snapshot())
	_send_private(sender)


# =======================================================================
# Every peer
# =======================================================================

@rpc("authority", "call_local", "reliable")
func _sync_state(new_state: Dictionary) -> void:
	var was_reveal: bool = state["phase"] == PHASE_REVEAL
	var was_bust: bool = state["status"].get(multiplayer.get_unique_id(), "") == BUST
	state = new_state.duplicate(true)  # call_local: the host's own snapshot
	_state_received_ms = Time.get_ticks_msec()
	if is_revealing() and not was_reveal:
		_play("lock")
		close_sheet()
	if my_status() == BUST and not was_bust:
		_play("bust")
	state_changed.emit()
	_redraw_sheet()
	_refresh()


@rpc("authority", "call_local", "reliable")
func _rpc_private(hand: Array, incoming: Dictionary, outgoing: Dictionary) -> void:
	var grew := hand.size() > my_hand.size() and not my_hand.is_empty()
	var new_offer := not incoming.is_empty() and offer_in.is_empty()
	my_hand = hand.duplicate()
	offer_in = incoming.duplicate()
	offer_out = outgoing.duplicate()
	if _selected_card >= my_hand.size():
		_selected_card = -1
	if grew:
		AudioManager.play("slot_token")
	if new_offer:
		AudioManager.play("wheel_open")
	private_changed.emit()
	_redraw_sheet()
	_refresh()


@rpc("authority", "call_local", "reliable")
func _rpc_swap_result(accepted: bool) -> void:
	AudioManager.play("wheel_pick" if accepted else "ui_error")


func my_status() -> String:
	return str(state["status"].get(multiplayer.get_unique_id(), ""))


func live_seconds_left() -> float:
	return maxf(float(state["seconds_left"]) - _since_state(), 0.0)


func live_reveal_elapsed() -> float:
	return float(state["reveal_elapsed"]) + _since_state()


func _since_state() -> float:
	return (Time.get_ticks_msec() - _state_received_ms) / 1000.0 * Engine.time_scale


func is_revealing() -> bool:
	return state["phase"] == PHASE_REVEAL


func can_act() -> bool:
	return not is_revealing() and live_seconds_left() > 0.0 and my_status() == PLAYING


func request_hit() -> void:
	if can_act():
		_rpc_hit.rpc_id(1)


func request_stand() -> void:
	if can_act():
		_rpc_stand.rpc_id(1)


func request_offer(to: int, index: int) -> void:
	if can_act():
		_rpc_offer.rpc_id(1, to, index)


func request_answer(accept: bool, index: int) -> void:
	if not is_revealing():
		_rpc_answer.rpc_id(1, accept, index)


func request_cancel() -> void:
	_rpc_cancel.rpc_id(1)


func shown_steps() -> int:
	var t := live_reveal_elapsed() - REVEAL_INTRO_SECONDS
	if t < 0.0:
		return 0
	return mini(floori(t / REVEAL_STEP_SECONDS) + 1, state["players"].size())


func verdict_reached() -> bool:
	return live_reveal_elapsed() >= REVEAL_INTRO_SECONDS + state["players"].size() * REVEAL_STEP_SECONDS


static func hand_text(hand: Array) -> String:
	return ", ".join(hand.map(func(r): return card_name(int(r))))


# =======================================================================
# Scene construction
# =======================================================================

func _build_player() -> void:
	_player = CharacterBody3D.new()
	_player.name = "Player"
	# Script, properties and children BEFORE add_child() (CLAUDE.md §5).
	_player.set_script(load("res://scripts/player_look.gd"))
	_player.interaction_handler = self  # the radio (+ its sheet)
	_player.show_match_overlay = false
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


func _build_my_room() -> void:
	var n: int = house.local_room()
	var room: Node3D = house.room_nodes[n]
	var radio: Dictionary = DecorProps.radio(room, RADIO_POSITION, 0.0, "interactable_radio")
	house.assign_zone(radio["prop"], n)
	radio["grille"].emission_energy_multiplier = 0.25
	bubble = Node3D.new()
	bubble.name = "BlackjackBubble"
	bubble.set_script(load("res://scripts/score_bubble.gd"))
	bubble.width_m = BUBBLE_WIDTH_M
	bubble.position = BUBBLE_POSITION
	room.add_child(bubble)
	house.assign_zone(bubble, n)


func _build_hud() -> void:
	var hud := CanvasLayer.new()
	add_child(hud)
	var band := PanelContainer.new()
	band.set_anchors_preset(Control.PRESET_CENTER_TOP)
	band.offset_top = 12
	band.grow_horizontal = Control.GROW_DIRECTION_BOTH
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	band.add_theme_stylebox_override("panel", UiStyle.band_box(UiStyle.OK))
	hud.add_child(band)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", -8)
	band.add_child(box)
	_clock_label = UiStyle.hud_label(60)
	box.add_child(_clock_label)
	_status_label = UiStyle.hud_label(26, UiStyle.TEXT_DIM)
	box.add_child(_status_label)

	_hand_label = UiStyle.hud_label(28, UiStyle.GOLD)
	_hand_label.position = Vector2(20, 14)
	_hand_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	hud.add_child(_hand_label)

	_hint_label = UiStyle.hud_label(26, UiStyle.TEXT_DIM)
	_hint_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_hint_label.offset_top = -130
	_hint_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	hud.add_child(_hint_label)

	var reveal_box := VBoxContainer.new()
	reveal_box.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	reveal_box.offset_top = -190
	reveal_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	reveal_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	reveal_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(reveal_box)
	_reveal_label = UiStyle.hud_label(50)
	reveal_box.add_child(_reveal_label)
	_reveal_sub_label = UiStyle.hud_label(28)
	reveal_box.add_child(_reveal_sub_label)

	for i in 3:
		var p := AudioStreamPlayer.new()
		p.bus = "Sfx"
		add_child(p)
		_audio.append(p)


func _play(sound: String) -> void:
	for p in _audio:
		if not p.playing:
			p.stream = SOUNDS[sound]
			p.play()
			return


# =======================================================================
# The hand sheet (modal: player_look.gd asks is_modal_open())
# =======================================================================

func _build_sheet() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 6
	add_child(layer)
	_sheet_modal = CenterContainer.new()
	_sheet_modal.set_anchors_preset(Control.PRESET_FULL_RECT)
	_sheet_modal.theme = UiStyle.theme()
	_sheet_modal.mouse_filter = Control.MOUSE_FILTER_STOP  # modal (CLAUDE.md §5)
	_sheet_modal.visible = false
	layer.add_child(_sheet_modal)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiStyle.panel_box(UiStyle.OK, Color(UiStyle.PANEL, 0.97), 26))
	panel.custom_minimum_size = Vector2(640, 0)
	_sheet_modal.add_child(panel)
	_sheet_box = VBoxContainer.new()
	_sheet_box.add_theme_constant_override("separation", 10)
	panel.add_child(_sheet_box)


func _button(text: String, color: Color, action: Callable, width := 190.0, disabled := false) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(width, 42)
	b.focus_mode = Control.FOCUS_NONE
	b.disabled = disabled
	UiStyle.style_button(b, color)
	b.pressed.connect(action)
	return b


## Rebuilt when what it shows changes (hand, offers, statuses, selection).
func _redraw_sheet() -> void:
	if _sheet_box == null:
		return
	var key := "%s|%s|%s|%s|%d|%s" % [my_hand, offer_in, offer_out, state["status"], _selected_card, can_act()]
	if key == _sheet_key:
		return
	_sheet_key = key
	for c in _sheet_box.get_children():
		c.queue_free()
	var me := multiplayer.get_unique_id()
	_sheet_box.add_child(UiStyle.title("VOTRE MAIN", UiStyle.OK, 40))
	var total := hand_total(my_hand)
	var status := my_status()
	var line := "%s  —  total %d" % [hand_text(my_hand), total]
	if status == BUST:
		line += "  — SAUTÉ !"
	elif status == STOOD:
		line += "  — vous restez"
	var hand_label := UiStyle.body(line, UiStyle.DANGER if status == BUST else UiStyle.TEXT, 32)
	hand_label.name = "HandLine"
	_sheet_box.add_child(hand_label)

	if not offer_in.is_empty():
		_sheet_box.add_child(HSeparator.new())
		_sheet_box.add_child(UiStyle.body("%s vous propose son %s. Donnez-lui une de vos cartes :" % [
			_name_of(int(offer_in["from"])), card_name(int(offer_in["card"]))], UiStyle.GOLD, 26))
		var give := HFlowContainer.new()
		give.alignment = FlowContainer.ALIGNMENT_CENTER
		give.add_theme_constant_override("h_separation", 8)
		for i in my_hand.size():
			var b := _button("Donner %s" % card_name(int(my_hand[i])), UiStyle.OK, func(): request_answer(true, i), 150)
			b.name = "Give%d" % i
			give.add_child(b)
		_sheet_box.add_child(give)
		var refuse := _button("REFUSER", UiStyle.DANGER, func(): request_answer(false, -1))
		refuse.name = "Refuse"
		_sheet_box.add_child(refuse)

	_sheet_box.add_child(HSeparator.new())
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
	var hit_b := _button("TIRER une carte", UiStyle.OK, request_hit, 220, not can_act())
	hit_b.name = "Hit"
	row.add_child(hit_b)
	var stand_b := _button("RESTER", UiStyle.GOLD, request_stand, 220, not can_act())
	stand_b.name = "Stand"
	row.add_child(stand_b)
	_sheet_box.add_child(row)

	_sheet_box.add_child(HSeparator.new())
	if not offer_out.is_empty():
		_sheet_box.add_child(UiStyle.body("Échange proposé à %s (votre %s)... en attente" % [
			_name_of(int(offer_out["to"])), card_name(int(my_hand[int(offer_out["index"])])) if int(offer_out["index"]) < my_hand.size() else "?"], UiStyle.TEXT_DIM, 24))
		_sheet_box.add_child(_button("ANNULER L'ÉCHANGE", UiStyle.ACCENT, request_cancel, 260))
	elif can_act():
		_sheet_box.add_child(UiStyle.body("ÉCHANGER : choisissez une de vos cartes, puis un joueur (négociez au téléphone)", UiStyle.TEXT_DIM, 24))
		var cards := HFlowContainer.new()
		cards.alignment = FlowContainer.ALIGNMENT_CENTER
		cards.add_theme_constant_override("h_separation", 8)
		for i in my_hand.size():
			var b := _button(("> " if i == _selected_card else "") + card_name(int(my_hand[i])), UiStyle.GOLD if i == _selected_card else UiStyle.TEXT_DIM,
				func(): _select_card(i), 110)
			b.name = "Card%d" % i
			cards.add_child(b)
		_sheet_box.add_child(cards)
		var who := HFlowContainer.new()
		who.alignment = FlowContainer.ALIGNMENT_CENTER
		who.add_theme_constant_override("h_separation", 8)
		for peer_id in state["players"]:
			if peer_id == me or state["status"].get(peer_id, "") != PLAYING:
				continue
			var b := _button("à %s" % _name_of(peer_id), UiStyle.TEAL, func(): request_offer(peer_id, _selected_card), 170, _selected_card == -1)
			b.name = "OfferTo%d" % peer_id
			who.add_child(b)
		_sheet_box.add_child(who)
	_sheet_box.add_child(_button("FERMER [Échap]", UiStyle.ACCENT, close_sheet))


func _select_card(i: int) -> void:
	_selected_card = i
	_redraw_sheet()


func is_modal_open() -> bool:
	return _sheet_modal != null and _sheet_modal.visible


func open_sheet() -> void:
	if is_revealing():
		return
	if not _sheet_modal.visible:
		AudioManager.play("ui_open")
	_sheet_modal.visible = true
	Juice.open_window(_sheet_modal)
	_redraw_sheet()


func close_sheet() -> void:
	if _sheet_modal == null or not _sheet_modal.visible:
		return
	AudioManager.play("ui_close")
	_sheet_modal.visible = false


func _input(event: InputEvent) -> void:
	if is_modal_open() and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		close_sheet()
		get_viewport().set_input_as_handled()


func get_interaction_prompt(target: Node) -> String:
	if not target.is_in_group("interactable_radio"):
		return ""
	if is_revealing() or live_seconds_left() <= 0.0:
		return "Mains verrouillées"
	return "Appuyez sur E pour voir votre main"


func interact(target: Node) -> void:
	if target.is_in_group("interactable_radio"):
		open_sheet()


# =======================================================================
# Every frame: HUD, bubble, sounds
# =======================================================================

func _refresh() -> void:
	if _clock_label == null:
		return
	var left := live_seconds_left()
	var shown := ceili(left)
	_clock_label.text = "%d:%02d" % [shown / 60, shown % 60]
	var in_final := not is_revealing() and shown <= FINAL_COUNTDOWN and left > 0.0
	_clock_label.add_theme_color_override("font_color", UiStyle.DANGER if in_final or is_revealing() else UiStyle.TEXT)
	if in_final and shown != _last_beep:
		_last_beep = shown
		_play("tick")
	var status := my_status()
	_hand_label.text = "Votre main : %s (%d)%s" % [hand_text(my_hand), hand_total(my_hand),
		" — SAUTÉ" if status == BUST else (" — vous restez" if status == STOOD else "")]
	if is_revealing():
		_status_label.text = "Mains verrouillées — qui est le plus proche de 21 ?"
		_hint_label.text = ""
		_refresh_reveal()
		return
	_status_label.text = "Le Black Jack du rat — le plus proche de 21 sans dépasser"
	if not offer_in.is_empty():
		_hint_label.text = "%s vous propose un échange — %s sur la radio" % [_name_of(int(offer_in["from"])), Controls.key_name("interact")]
		_hint_label.add_theme_color_override("font_color", UiStyle.GOLD)
	else:
		_hint_label.text = Controls.fill("{interact} sur la radio : votre main (tirer, rester, échanger)")
		_hint_label.add_theme_color_override("font_color", UiStyle.TEXT_DIM)
	_reveal_label.text = ""
	_reveal_sub_label.text = ""
	var lines: Array = ["LE BLACK JACK DU RAT", "", "Votre main :", hand_text(my_hand), "Total : %d" % hand_total(my_hand), ""]
	for peer_id in state["players"]:
		var st: String = state["status"].get(peer_id, "")
		lines.append("%s : %d cartes%s" % [_name_of(peer_id).left(14), int(state["counts"].get(peer_id, 0)),
			" (reste)" if st == STOOD else (" (sauté)" if st == BUST else "")])
	_set_bubble_lines(lines)


func _refresh_reveal() -> void:
	var order: Array = state["players"]
	var hands: Dictionary = state["hands"]
	var steps := shown_steps()
	if steps != _shown_steps:
		if steps > _shown_steps and steps > 0:
			_play("step")
			Juice.punch(_reveal_label, 0.25)
		_shown_steps = steps
	var verdict := verdict_reached()
	var me := multiplayer.get_unique_id()
	var mine := int(state["points"].get(me, 0))
	if verdict and not _verdict_shown:
		_verdict_shown = true
		_play("win" if mine > 0 else "lose")
	var lines: Array = ["LES MAINS"]
	for i in steps:
		var peer_id: int = order[i]
		var hand: Array = hands.get(peer_id, [])
		var t := hand_total(hand)
		var line := "%s : %d%s" % [_name_of(peer_id).left(14), t, " SAUTÉ" if t > 21 else ""]
		if verdict and int(state["points"].get(peer_id, 0)) > 0:
			line += "  +%d" % GameManager.shown(int(state["points"][peer_id]))
		lines.append(line)
	_set_bubble_lines(lines)
	if not verdict:
		_reveal_label.text = "Mains verrouillées" if steps == 0 else "%d / %d mains" % [steps, order.size()]
		_reveal_label.add_theme_color_override("font_color", UiStyle.TEXT)
		_reveal_sub_label.text = ""
		return
	var names: Array = winners(hands).map(func(p): return _name_of(int(p)))
	_reveal_label.text = "PERSONNE SOUS 21" if names.is_empty() else "GAGNANT : %s" % ", ".join(names).to_upper()
	_reveal_label.add_theme_color_override("font_color", UiStyle.GOLD)
	_reveal_sub_label.text = "Vous : +%d" % GameManager.shown(mine) if mine > 0 else "Vous : 0"
	_reveal_sub_label.add_theme_color_override("font_color", UiStyle.OK if mine > 0 else UiStyle.TEXT)


func _set_bubble_lines(lines: Array) -> void:
	var key := "\n".join(lines)
	if key == _bubble_key or bubble == null:
		return
	_bubble_key = key
	bubble.set_lines(lines)


func _name_of(peer_id: int) -> String:
	var names: Dictionary = state.get("names", {})
	if names.has(peer_id):
		return str(names[peer_id])
	var info: Dictionary = NetworkManager.players.get(peer_id, {})
	return str(info.get("name", "Joueur %d" % peer_id))


## perf_scenes.gd: nothing heavier than the room itself.
func dev_play_show() -> void:
	var t := House.room_transform(house.local_room())
	_player.global_position = t * Vector3(0.2, 0, 1.4)
