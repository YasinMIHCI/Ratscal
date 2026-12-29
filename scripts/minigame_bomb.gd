extends Node3D
## "La patate chaude" (Game_K, owner's idea 2026-10-20) — in the shared
## house. A bomb goes from rat to rat; its fuse is secret; whoever holds it
## when it goes off is burnt.
##
##   - Everyone starts in their own room, every door shut. In THIS game E
##     opens ANY shut door (house.doors_any_room): go into the others' rooms
##     to hand them the bomb. Doors stay open once opened (base rule).
##   - A random player has the bomb, the fuse drawn by the server between
##     FUSE_MIN and FUSE_MAX seconds — never synced, nobody knows. The holder
##     gives it to a rat within reach (aim + E / click, PASS_RANGE m: hand
##     to hand, through no wall), never straight back to the one who just
##     gave it (NO_RETURN_SECONDS).
##   - It explodes: the holder is burnt (BOOM_POINTS) and out of the game —
##     and so is everyone still in within BLAST_RADIUS of them, in the same
##     room / the hall (owner 2026-10-24: the server takes the positions
##     from the rats, like the chairs);
##     (can't receive any more; still walks and phones). After BOOM_SECONDS
##     a new bomb (a new fuse) goes to a random player still in. The game
##     plays bombs_for(players) bombs (players - 1, at most MAX_BOMBS); then
##     everyone who was never burnt gets SURVIVE_POINTS.
##   - Calls hold (base rule): agree, lure, lie. The hall voice too.
##
## Server authority (CLAUDE.md §5): new_game / refusal / pass_bomb /
## explode / remove_player / compute_points are static and pure (tested
## offline: bomb_rules_test.gd); the server ticks the fuse; clients only
## ask (_rpc_pass, any_peer + call_local) and draw the broadcast (durations,
## a late loader asks _rpc_request_state).

signal state_changed
## Emitted once, right before the one GameManager.finish_round() call (tests).
signal round_finished(totals: Dictionary)
## Server: the bomb went off (tests): {"burnt", "holder_after", ...}.
signal exploded(event: Dictionary)
## This client: the server refused my pass (tests).
signal pass_refused(reason: String)

const FUSE_MIN := 20.0
const FUSE_MAX := 40.0
const MAX_BOMBS := 3
const PASS_RANGE := 2.2
const NO_RETURN_SECONDS := 3.0
const BOOM_SECONDS := 3.0  # after an explosion, before the next bomb
const END_SECONDS := 5.0
const BOOM_POINTS := -3
const BLAST_RADIUS := 2.5
const SURVIVE_POINTS := 2
const TICK_SECONDS := 0.5  # the holder hears it tick (always the same pace: no clue)

const PHASE_PLAY := "play"
const PHASE_END := "end"

const DecorKit := preload("res://scripts/decor/decor_kit.gd")
const DecorProps := preload("res://scripts/decor/decor_props.gd")
const UiStyle := preload("res://scripts/ui_style.gd")
const RoundJuice := preload("res://scripts/round_juice.gd")
const House := preload("res://scripts/house/house.gd")
const PlayerAim := preload("res://scripts/house/player_aim.gd")

## Read-only server-synced mirror. Durations, not timestamps. NOT the fuse.
var state := {
	"phase": PHASE_PLAY,
	"holder": -1,
	"from": -1,  # who gave it last (no straight return)
	"no_return_left": 0.0,
	"in": [],  # still in the game (never burnt)
	"burnt": [],  # in the order they blew up
	"bombs": 0,  # explosions so far
	"total": 1,  # explosions in this game
	"show_left": 0.0,
	"last": {"id": 0},  # the last event: {"id", "kind": "pass" / "boom", "from", "to" / "burnt", "holder_after"}
	"end_left": 0.0,
}

var house: Node3D

# Server only.
var _rng := RandomNumberGenerator.new()
var _g: Dictionary = {}
var _phase := PHASE_PLAY
var _show_left := 0.0
var _end_left := 0.0
var _last := {"id": 0}
var _event_counter := 0
var _finished := false

# Every peer.
var _player: CharacterBody3D
var _fp_bomb: Node3D
var _fp_spark: Node3D
var _aim: Node
var _crosshair: Label
var _hud: CanvasLayer
var _title_label: Label
var _status_label: Label
var _players_label: Label
var _event_label: Label
var _event_sub_label: Label
var _event_tween: Tween
var _hint_label: Label
var _feedback_label: Label
var _feedback_tween: Tween
var _flash: ColorRect
var _state_received_ms := 0
var _seen_event := -1  # -1: no state yet (a late loader doesn't replay the last event)
var _awaiting := false
var _tick_clock := 0.0
var _end_shown := false


func _ready() -> void:
	house = House.new()  # script set before add_child (CLAUDE.md §5)
	house.name = "House"
	house.doors_allowed = true
	house.doors_any_room = true
	add_child(house)
	house.shove.filter = func(pusher, victim): return _g["in"].has(pusher) and _g["in"].has(victim)
	DecorKit.add_environment(self)
	DecorKit.add_screen_fx(self)
	_build_player()
	house.place_player(_player)
	_build_fp_bomb()
	_build_hud()
	RoundJuice.attach(self, {"skip_zero": true,
		"my_points": func(): return (BOOM_POINTS if state["burnt"].has(multiplayer.get_unique_id()) else (SURVIVE_POINTS if state["in"].has(multiplayer.get_unique_id()) else 0)) if state["phase"] == PHASE_END else null,
		"reason": func(): return "vous avez explosé" if state["burnt"].has(multiplayer.get_unique_id()) else "vous avez survécu"})
	NetworkManager.player_list_changed.connect(_on_players_changed)

	_state_received_ms = Time.get_ticks_msec()
	if multiplayer.is_server():
		_rng.randomize()
		_g = new_game(NetworkManager.players.keys(), _rng)
		_broadcast_state()
	else:
		_rpc_request_state.rpc_id(1)
	_refresh(0.0)


func _process(delta: float) -> void:
	_refresh(delta)
	if not multiplayer.is_server() or _finished:
		return
	if _phase == PHASE_PLAY:
		if _show_left > 0.0:
			_show_left -= delta
			if _show_left <= 0.0:
				_show_left = 0.0
				if game_over(_g):
					_srv_end()
				else:
					_g = next_bomb(_g, _rng)
					_broadcast_state()
		else:
			_g["no_return_left"] = maxf(float(_g["no_return_left"]) - delta, 0.0)
			_g["fuse"] = float(_g["fuse"]) - delta
			if _g["fuse"] <= 0.0:
				_srv_explode()
	else:
		_end_left -= delta
		if _end_left <= 0.0:
			_srv_finish()


# =======================================================================
# The rules — static and pure (tested offline: bomb_rules_test.gd)
# =======================================================================

## How many bombs go off in a game of `players`: everyone but one, at most
## MAX_BOMBS (at least 1).
static func bombs_for(players: int) -> int:
	return clampi(players - 1, 1, MAX_BOMBS)


static func fuse_seconds(rng: RandomNumberGenerator) -> float:
	return rng.randf_range(FUSE_MIN, FUSE_MAX)


## A fresh game: everyone in (sorted), a random holder, a secret fuse.
static func new_game(players: Array, rng: RandomNumberGenerator) -> Dictionary:
	var ins := players.duplicate()
	ins.sort()
	return {
		"holder": ins[rng.randi_range(0, ins.size() - 1)] if not ins.is_empty() else -1,
		"from": -1,
		"no_return_left": 0.0,
		"fuse": fuse_seconds(rng),
		"in": ins,
		"burnt": [],
		"bombs": 0,
		"total": bombs_for(ins.size()),
	}


## Why `giver` can't give the bomb to `target` now ("" = they can).
static func refusal(g: Dictionary, giver: int, target: int) -> String:
	if int(g["holder"]) == -1:
		return "pas de bombe"
	if int(g["holder"]) != giver:
		return "pas votre bombe"
	if target == giver or not g["in"].has(target):
		return "cible invalide"
	if target == int(g["from"]) and float(g["no_return_left"]) > 0.0:
		return "pas de retour"
	return ""


## The bomb goes to `target` (check refusal() first). The fuse goes on.
static func pass_bomb(g: Dictionary, giver: int, target: int) -> Dictionary:
	var n := g.duplicate(true)
	n["holder"] = target
	n["from"] = giver
	n["no_return_left"] = NO_RETURN_SECONDS
	return n


## The fuse is out: the holder is burnt, and the players of `nearby` (in
## the blast) still in; no bomb until next_bomb().
static func explode(g: Dictionary, nearby: Array = []) -> Dictionary:
	var n := g.duplicate(true)
	var burnt := int(n["holder"])
	var victims: Array = [burnt] if burnt != -1 else []
	for peer_id in nearby:
		if not victims.has(peer_id):
			victims.append(peer_id)
	for peer_id in victims:
		if n["in"].has(peer_id):
			n["in"].erase(peer_id)
			n["burnt"].append(peer_id)
	n["bombs"] = int(n["bombs"]) + 1
	n["holder"] = -1
	n["from"] = -1
	n["no_return_left"] = 0.0
	return n


static func game_over(g: Dictionary) -> bool:
	return int(g["bombs"]) >= int(g["total"]) or g["in"].size() <= 1


## A new bomb, a new secret fuse, to a random player still in.
static func next_bomb(g: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var n := g.duplicate(true)
	var ins: Array = n["in"]
	n["holder"] = ins[rng.randi_range(0, ins.size() - 1)] if not ins.is_empty() else -1
	n["from"] = -1
	n["no_return_left"] = 0.0
	n["fuse"] = fuse_seconds(rng)
	return n


## A player left mid-game: out (neither burnt nor surviving); if they held
## the bomb it goes to a random player still in, the fuse as it was. Fewer
## players: fewer bombs (never below those already gone off).
static func remove_player(g: Dictionary, peer_id: int, rng: RandomNumberGenerator) -> Dictionary:
	var n := g.duplicate(true)
	if not n["in"].has(peer_id):
		return n
	n["in"].erase(peer_id)
	n["total"] = maxi(mini(int(n["total"]), int(n["bombs"]) + maxi(n["in"].size() - 1, 0)), int(n["bombs"]))
	var ins: Array = n["in"]
	if int(n["holder"]) == peer_id:
		n["holder"] = ins[rng.randi_range(0, ins.size() - 1)] if ins.size() > 1 else -1
		n["from"] = -1
		n["no_return_left"] = 0.0
	return n


## peer_id -> points for every peer of `players` (+ the game's): each burnt
## player BOOM_POINTS, everyone still in at the end SURVIVE_POINTS, others 0.
static func compute_points(g: Dictionary, players: Array) -> Dictionary:
	var points := {}
	for peer_id in players:
		points[peer_id] = 0
	for peer_id in g["in"]:
		points[peer_id] = SURVIVE_POINTS
	for peer_id in g["burnt"]:
		points[peer_id] = BOOM_POINTS
	return points


# =======================================================================
# Server
# =======================================================================

func _srv_pass(giver: int, target: int) -> String:
	var reason := ""
	if _finished or _phase != PHASE_PLAY:
		reason = "manche terminee"
	elif _show_left > 0.0:
		reason = "explosion en cours"
	else:
		reason = refusal(_g, giver, target)
	if reason != "":
		if giver == 1 or multiplayer.get_peers().has(giver):
			_rpc_refused.rpc_id(giver, reason)
		return reason
	_g = pass_bomb(_g, giver, target)
	GameManager.add_stat(giver, "bomb_passes")
	_event_counter += 1
	_last = {"id": _event_counter, "kind": "pass", "from": giver, "to": target, "holder_after": target}
	_broadcast_state()
	return ""


@rpc("any_peer", "call_local", "reliable")
func _rpc_pass(target: int) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender == 0:
		sender = 1
	_srv_pass(sender, target)


## Who stands in the blast around `center` (same zone, BLAST_RADIUS): from
## my own player and the other players' rats.
static func in_blast(center: Vector3, positions: Dictionary) -> Array:
	var out: Array = []
	var zone := House.zone_at(center)
	for peer_id in positions:
		var at: Vector3 = positions[peer_id]
		if at.distance_to(center) <= BLAST_RADIUS and House.zone_at(at) == zone:
			out.append(peer_id)
	out.sort()
	return out


func _srv_position(peer_id: int) -> Vector3:
	if peer_id == multiplayer.get_unique_id():
		return _player.global_position
	var rat: Node3D = house.avatars.avatars.get(peer_id) if house.avatars else null
	return rat.global_position if rat else Vector3.INF


func _srv_explode() -> void:
	var burnt := int(_g["holder"])
	var positions := {}
	for peer_id in _g["in"]:
		var at := _srv_position(peer_id)
		if at != Vector3.INF:
			positions[peer_id] = at
	var nearby: Array = in_blast(positions[burnt], positions) if positions.has(burnt) else []
	nearby.erase(burnt)
	_g = explode(_g, nearby)
	_event_counter += 1
	_last = {"id": _event_counter, "kind": "boom", "burnt": burnt, "nearby": nearby, "holder_after": -1}
	_show_left = BOOM_SECONDS
	for peer_id in [burnt] + nearby:
		GameManager.add_stat(int(peer_id), "burnt")
	exploded.emit(_last.duplicate())
	_broadcast_state()


func _on_players_changed() -> void:
	if not multiplayer.is_server() or _finished or _g.is_empty():
		return
	var changed := false
	for peer_id in _g["in"].duplicate():
		if not NetworkManager.players.has(peer_id):
			_g = remove_player(_g, peer_id, _rng)
			changed = true
	if not changed:
		return
	if _phase == PHASE_PLAY and _show_left <= 0.0 and game_over(_g):
		_srv_end()
	else:
		_broadcast_state()


func _srv_end() -> void:
	_phase = PHASE_END
	_end_left = END_SECONDS
	_g["holder"] = -1
	_broadcast_state()


func _srv_finish() -> void:
	_finished = true
	var totals := compute_points(_g, NetworkManager.players.keys())
	round_finished.emit(totals)
	GameManager.finish_round(totals)


func _state_snapshot() -> Dictionary:
	return {
		"phase": _phase,
		"holder": int(_g.get("holder", -1)),
		"from": int(_g.get("from", -1)),
		"no_return_left": float(_g.get("no_return_left", 0.0)),
		"in": _g.get("in", []).duplicate(),
		"burnt": _g.get("burnt", []).duplicate(),
		"bombs": int(_g.get("bombs", 0)),
		"total": int(_g.get("total", 1)),
		"show_left": maxf(_show_left, 0.0),
		"last": _last.duplicate(),
		"end_left": maxf(_end_left, 0.0),
	}


func _broadcast_state() -> void:
	_sync_state.rpc(_state_snapshot())


@rpc("any_peer", "call_local", "reliable")
func _rpc_request_state() -> void:
	if multiplayer.is_server():
		var sender := multiplayer.get_remote_sender_id()
		_sync_state.rpc_id(sender if sender != 0 else 1, _state_snapshot())


# =======================================================================
# Every peer: the broadcast
# =======================================================================

@rpc("authority", "call_local", "reliable")
func _sync_state(new_state: Dictionary) -> void:
	state = new_state.duplicate(true)  # call_local: the host's own snapshot
	_state_received_ms = Time.get_ticks_msec()
	_awaiting = false
	var event_id := int(state["last"].get("id", 0))
	var fresh := _seen_event >= 0 and event_id > _seen_event
	_seen_event = event_id
	if fresh:
		_play_event(state["last"])
	if state["phase"] == PHASE_END and not _end_shown:
		_end_shown = true
		_show_end()
	state_changed.emit()
	_refresh(0.0)


@rpc("authority", "call_local", "reliable")
func _rpc_refused(reason: String) -> void:
	_awaiting = false
	pass_refused.emit(reason)
	_show_feedback({"pas votre bombe": "Vous n'avez pas la bombe",
		"pas de retour": "Pas de retour à l'envoyeur tout de suite !",
		"explosion en cours": "Attendez...", "cible invalide": "Ce rat ne peut pas la prendre",
		"manche terminee": "La manche est terminée"}.get(reason, reason))


func _play_event(ev: Dictionary) -> void:
	var me := multiplayer.get_unique_id()
	var rats: Dictionary = house.avatars.avatars if house.avatars else {}
	if ev["kind"] == "pass":
		var to := int(ev["to"])
		var from := int(ev["from"])
		if to == me:
			_show_event("LA BOMBE !", "%s vous l'a donnée" % _name_of(from), UiStyle.DANGER, 1.4)
			AudioManager.play("bomb_pass")
			Juice.flash(UiStyle.DANGER, 0.3, 0.4)
			Juice.shake(0.35)
		elif from == me:
			_show_feedback("Bombe donnée à %s !" % _name_of(to))
			AudioManager.play("bomb_pass", -4.0)
		elif rats.has(to) and rats[to].visible:
			AudioManager.play_at("bomb_pass", rats[to].global_position + Vector3(0, 1.2, 0), null, -2.0, 16.0)
		return
	# The explosion: heard where it's seen (sound follows sight, §4c) — and
	# by the one it burnt.
	var burnt := int(ev["burnt"])
	var at := _player.global_position + Vector3(0, 1.2, 0)
	var seen := burnt == me
	if burnt != me and rats.has(burnt):
		at = rats[burnt].global_position + Vector3(0, 1.2, 0)
		seen = rats[burnt].visible
		rats[burnt].set_tag("BRÛLÉ", Color(0.6, 0.6, 0.6))
	var nearby: Array = ev.get("nearby", [])
	for peer_id in nearby:
		if rats.has(peer_id):
			rats[peer_id].set_tag("BRÛLÉ", Color(0.6, 0.6, 0.6))
	var blasted := nearby.has(me)
	if seen or blasted:
		_explosion_fx(at, burnt == me or blasted)
	var who := "VOUS" if burnt == me else _name_of(burnt)
	var sub := "%s %s (%+d)" % [who, "avez explosé" if burnt == me else "a explosé", GameManager.shown(BOOM_POINTS)]
	if not nearby.is_empty():
		var names: Array = nearby.map(func(p): return "vous" if p == me else _name_of(int(p)))
		sub += " — et %s, trop près !" % ", ".join(names)
	_show_event("BOUM !", sub, UiStyle.DANGER, 2.4)


## A fireball (glow, growing then gone), sparks, the boom; mine: the screen
## flashes orange.
func _explosion_fx(at: Vector3, mine: bool) -> void:
	AudioManager.play_at("bomb_boom", at, null, 0.0, 30.0)
	Juice.shake(1.0 if mine else 0.65)
	var ball := DecorKit.merged(self, [[DecorKit.sphere(0.5, 16), DecorKit.xf(Vector3.ZERO)]],
		DecorKit.emissive(Color(1.0, 0.55, 0.15), 4.0), "Fireball")
	ball.position = at
	ball.scale = Vector3.ONE * 0.1
	house.assign_zone(ball, House.zone_at(at) if House.zone_at(at) != -1 else 0)
	var t := ball.create_tween()
	t.tween_property(ball, "scale", Vector3.ONE * 1.4, 0.18).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	t.tween_property(ball, "scale", Vector3.ONE * 0.01, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	t.tween_callback(ball.queue_free)
	var sparks := DecorProps.spark_burst(self, at)
	house.assign_zone(sparks, House.zone_at(at) if House.zone_at(at) != -1 else 0)
	sparks.restart()
	var bye := sparks.create_tween()  # dies with the sparks if the scene goes first
	bye.tween_interval(1.5)
	bye.tween_callback(sparks.queue_free)
	if mine:
		_flash.color = Color(1.0, 0.5, 0.1, 0.85)
		var f := create_tween()
		f.tween_property(_flash, "color:a", 0.0, 1.6)


# =======================================================================
# Every peer: what time it is, what I can do
# =======================================================================

func _since_state() -> float:
	return (Time.get_ticks_msec() - _state_received_ms) / 1000.0 * Engine.time_scale


func live_show_left() -> float:
	return maxf(float(state["show_left"]) - _since_state(), 0.0)


func live_no_return_left() -> float:
	return maxf(float(state["no_return_left"]) - _since_state(), 0.0)


func is_holder() -> bool:
	return int(state["holder"]) == multiplayer.get_unique_id()


func can_pass() -> bool:
	return state["phase"] == PHASE_PLAY and is_holder() and live_show_left() <= 0.0 and not _awaiting


func request_pass(target: int) -> void:
	if not can_pass():
		return
	_awaiting = true
	_rpc_pass.rpc_id(1, target)


## The player in reach my aim is on (-1: none). Burnt players can't take it.
func aim_target() -> int:
	return _aim.target() if _aim else -1


func _unhandled_input(event: InputEvent) -> void:
	if not can_pass() or _player._is_ui_open() or event.is_echo():
		return
	if event.is_action_pressed("interact") or (event is InputEventMouseButton and event.pressed
			and event.button_index == MOUSE_BUTTON_LEFT and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED):
		var target := aim_target()
		if target != -1:
			request_pass(target)
			get_viewport().set_input_as_handled()


# =======================================================================
# Scene construction
# =======================================================================

func _build_player() -> void:
	_player = CharacterBody3D.new()
	_player.name = "Player"
	# Script, properties and children BEFORE add_child() (CLAUDE.md §5).
	_player.set_script(load("res://scripts/player_look.gd"))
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


## The bomb in my hand when I hold it (first person, under the camera), and
## the short aiming ray (hand to hand).
func _build_fp_bomb() -> void:
	var holder := Node3D.new()
	holder.name = "FpBomb"
	holder.position = Vector3(0.24, -0.34, -0.5)
	_player.get_node("Head/Camera3D").add_child(holder)
	var parts: Dictionary = DecorProps.bomb(holder)
	_fp_spark = parts["spark"]
	_fp_bomb = holder
	_fp_bomb.visible = false
	_aim = PlayerAim.new()  # script set before add_child (CLAUDE.md §5)
	_aim.name = "Aim"
	_aim.house = house
	_aim.camera = _player.get_node("Head/Camera3D")
	_aim.reach = PASS_RANGE
	_aim.targetable = func(peer_id): return state["in"].has(peer_id)
	add_child(_aim)


func _build_hud() -> void:
	_hud = CanvasLayer.new()
	add_child(_hud)
	_flash = ColorRect.new()
	_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash.color = Color(1, 0.5, 0.1, 0.0)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(_flash)

	var band := PanelContainer.new()
	band.set_anchors_preset(Control.PRESET_CENTER_TOP)
	band.offset_top = 12
	band.grow_horizontal = Control.GROW_DIRECTION_BOTH
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	band.add_theme_stylebox_override("panel", UiStyle.band_box(UiStyle.DANGER))
	_hud.add_child(band)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", -4)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	band.add_child(box)
	_title_label = UiStyle.hud_label(46, UiStyle.DANGER)
	box.add_child(_title_label)
	_status_label = UiStyle.hud_label(28, UiStyle.TEXT)
	box.add_child(_status_label)

	_players_label = UiStyle.hud_label(24, UiStyle.TEXT)
	_players_label.position = Vector2(20, 14)
	_players_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_hud.add_child(_players_label)

	var event_box := VBoxContainer.new()
	event_box.set_anchors_preset(Control.PRESET_CENTER)
	event_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	event_box.grow_vertical = Control.GROW_DIRECTION_BOTH
	event_box.offset_top = -40
	event_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(event_box)
	_event_label = UiStyle.hud_label(72)
	event_box.add_child(_event_label)
	_event_sub_label = UiStyle.hud_label(34)
	event_box.add_child(_event_sub_label)
	event_box.modulate.a = 0.0
	_event_label.set_meta("box", event_box)

	_hint_label = UiStyle.hud_label(26, UiStyle.GOLD)
	_hint_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_hint_label.offset_top = -150
	_hint_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hud.add_child(_hint_label)

	_feedback_label = UiStyle.hud_label(32)
	_feedback_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_feedback_label.offset_top = -200
	_feedback_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_feedback_label.modulate.a = 0.0
	_hud.add_child(_feedback_label)

	_crosshair = UiStyle.hud_label(36, UiStyle.GOLD)
	_crosshair.text = "+"
	_crosshair.set_anchors_preset(Control.PRESET_CENTER)
	_crosshair.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_crosshair.grow_vertical = Control.GROW_DIRECTION_BOTH
	_crosshair.visible = false
	_hud.add_child(_crosshair)


func _show_event(title: String, sub: String, color: Color, hold := 1.8) -> void:
	var event_box: Control = _event_label.get_meta("box")
	_event_label.text = title
	_event_label.add_theme_color_override("font_color", color)
	_event_sub_label.text = sub
	if _event_tween:
		_event_tween.kill()
	event_box.modulate.a = 1.0
	Juice.pop_in(event_box, 0.0, 1.5)
	_event_tween = create_tween()
	_event_tween.tween_interval(hold)
	_event_tween.tween_property(event_box, "modulate:a", 0.0, 0.5)


func _show_feedback(text: String) -> void:
	_feedback_label.text = text
	if _feedback_tween:
		_feedback_tween.kill()
	_feedback_label.modulate.a = 1.0
	_feedback_tween = create_tween()
	_feedback_tween.tween_interval(1.2)
	_feedback_tween.tween_property(_feedback_label, "modulate:a", 0.0, 0.4)


func _show_end() -> void:
	var me := multiplayer.get_unique_id()
	if state["burnt"].has(me):
		_show_event("FIN", "Vous avez explosé : %+d" % GameManager.shown(BOOM_POINTS), UiStyle.DANGER, END_SECONDS)
	elif state["in"].has(me):
		_show_event("VOUS AVEZ SURVÉCU !", "%+d points" % GameManager.shown(SURVIVE_POINTS), UiStyle.GOLD, END_SECONDS)
		AudioManager.play("jingle_round", -6.0)
	else:
		_show_event("FIN", "", UiStyle.TEXT, END_SECONDS)


# =======================================================================
# Every frame: HUD, the bomb in hand, the tick
# =======================================================================

func _refresh(delta: float) -> void:
	if _title_label == null:
		return
	var me := multiplayer.get_unique_id()
	var holder := int(state["holder"])
	var playing: bool = state["phase"] == PHASE_PLAY
	var bomb_n := mini(int(state["bombs"]) + 1, int(state["total"]))
	_title_label.text = "LA PATATE CHAUDE — bombe %d / %d" % [bomb_n, int(state["total"])]
	if not playing:
		_status_label.text = "Fin de la manche"
	elif live_show_left() > 0.0 or holder == -1:
		_status_label.text = "Une nouvelle bombe arrive..."
	elif holder == me:
		_status_label.text = "VOUS AVEZ LA BOMBE ! Donnez-la vite"
	else:
		_status_label.text = "%s a la bombe" % _name_of(holder)
	_status_label.add_theme_color_override("font_color", UiStyle.DANGER if holder == me else UiStyle.TEXT)

	var lines: Array[String] = ["EN JEU"]
	for peer_id in state["in"]:
		lines.append(("* " if peer_id == holder else "  ") + _name_of(peer_id) + (" (vous)" if peer_id == me else ""))
	if not state["burnt"].is_empty():
		lines.append("BRÛLÉS")
		for peer_id in state["burnt"]:
			lines.append("  x " + _name_of(peer_id) + (" (vous)" if peer_id == me else ""))
	_players_label.text = "\n".join(lines)

	var holding := playing and holder == me and live_show_left() <= 0.0
	_fp_bomb.visible = holding
	if holding != (Juice.tension() > 0.0):
		Juice.set_tension(0.7 if holding else 0.0)
	if holding:
		_fp_spark.visible = fmod(Time.get_ticks_msec() / 90.0, 2.0) < 1.4
		_fp_bomb.position = Vector3(0.24, -0.34, -0.5) + Vector3(randf_range(-1, 1), randf_range(-1, 1), 0) * 0.004
		_tick_clock += delta
		if _tick_clock >= TICK_SECONDS:
			_tick_clock = 0.0
			AudioManager.play("bomb_tick")
			Juice.beat()  # same pace all along: no clue about the fuse
	var aimed := aim_target() if holding else -1
	if not holding:
		_hint_label.text = ""
	elif aimed != -1:
		if aimed == int(state["from"]) and live_no_return_left() > 0.0:
			_hint_label.text = "Pas de retour à %s tout de suite (%d s)" % [_name_of(aimed), ceili(live_no_return_left())]
		else:
			_hint_label.text = Controls.fill("{interact} / clic : donner la bombe à ") + _name_of(aimed)
	else:
		_hint_label.text = Controls.fill("Approchez-vous d'un rat et visez-le ({interact} / clic) — {interact} sur une porte : l'ouvrir")
	_crosshair.visible = holding
	_crosshair.add_theme_color_override("font_color", UiStyle.DANGER if aimed != -1 else UiStyle.GOLD)
	if house.avatars:
		for peer_id in house.avatars.avatars:
			var rat: Node3D = house.avatars.avatars[peer_id]
			rat.set_holding_bomb(playing and peer_id == holder and live_show_left() <= 0.0)
			if state["burnt"].has(peer_id) and rat.tag_text() == "":
				rat.set_tag("BRÛLÉ", Color(0.6, 0.6, 0.6))  # burnt before I loaded


func _name_of(peer_id: int) -> String:
	var info: Dictionary = NetworkManager.players.get(peer_id, {})
	return str(info.get("name", "Joueur %d" % peer_id))


# =======================================================================
# Dev tools
# =======================================================================

## perf_scenes.gd / screenshots: every door open, me in the hall, the rats
## around, one holding the bomb, then it goes off.
func dev_play_show() -> void:
	for n in house.door_nodes:
		house.door_nodes[n].set_open(true, false)
	house.refresh_visibility(true)
	_player.global_position = Vector3(0, 0, 0)
	var ids: Array = house.avatars.avatars.keys()
	ids.sort()
	_dev_spots = {}
	for i in ids.size():
		_dev_spots[ids[i]] = Vector3(-1.2 + (i % 2) * 2.4, 0, -6.0 + i * 1.8)
	var ins: Array = [multiplayer.get_unique_id()] + ids
	_sync_state({"phase": PHASE_PLAY, "holder": ids[0] if not ids.is_empty() else -1, "from": -1, "no_return_left": 0.0,
		"in": ins, "burnt": [], "bombs": 0, "total": 3, "show_left": 0.0, "last": {"id": 0}, "end_left": 0.0})
	if not ids.is_empty():
		get_tree().create_timer(0.7).timeout.connect(func():
			ins.erase(ids[0])
			_sync_state({"phase": PHASE_PLAY, "holder": -1, "from": -1, "no_return_left": 0.0, "in": ins,
				"burnt": [ids[0]], "bombs": 1, "total": 3, "show_left": BOOM_SECONDS, "end_left": 0.0,
				"last": {"id": 1, "kind": "boom", "burnt": ids[0], "holder_after": -1}}))


var _dev_spots: Dictionary = {}
var _dev_seq := 1000


func _physics_process(_delta: float) -> void:
	if _dev_spots.is_empty():
		return
	_dev_seq += 1
	for peer_id in _dev_spots:
		house.avatars.avatars[peer_id].push_snapshot({"seq": _dev_seq, "time": Time.get_ticks_msec(),
			"pos": _dev_spots[peer_id], "yaw": PI, "pitch": 0.0, "speed": 0.0})
