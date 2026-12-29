extends Node3D
## "La roulette russe" (Game_E) — in the shared house's hall. Owner's rules
## and choices (2026-10-17):
##
##   - Everyone starts in the hall (a ring in its middle, facing each other);
##     the doors stay locked ("Porte fermée à clé"): nobody goes home.
##   - One player, drawn at random, has the revolver: 6 chambers, ONE real
##     bullet. They shoot themselves or someone else (aim at a rat + E or
##     click, up to PlayerAim.RANGE: the ring is wider than the usual reach;
##     R = themselves). The chance that this shot is the real one is shown
##     to everyone, top of the screen: 17 %, 20 %, 25 %, 33 %, 50 %, 100 %
##     (1 / remaining chambers).
##       - Blank on themselves: they keep the gun and shoot again.
##       - Blank on someone else: the gun goes to that player.
##       - The real one: that player dies. The revolver is reloaded (1
##         bullet, 6 chambers: 17 % again) and goes to a survivor drawn at
##         random.
##   - TURN_SECONDS (10 s) to decide, else the shot goes off on the holder.
##   - The dead are sent to their own room (shut: they don't see the hall
##     any more) and may phone each other — the only calls allowed during
##     this game (CallManager.call_filter); a call in progress on entry is
##     cut (no private line between the living).
##   - The round ends when one player is left alive: WIN_POINTS (5) to them,
##     0 to everyone else.
##   - Talking: the hall voice (VoiceChannel, every house game): the living
##     in the hall hear each other live, from their rats.
##
## Server authority (CLAUDE.md §5):
##   server  _ready(): new_game() (static, pure: random holder, the bullet's
##           chamber drawn uniformly — the ONLY secret, never synced),
##           end_all_calls(), call_filter. Every shot goes through
##           _srv_shoot(): refusal() then shoot() (static, pure), broadcast
##           with the outcome; the show (BLANK_SECONDS / DEATH_SECONDS)
##           pauses the turn timer; at 0 the holder's own shot fires.
##   client  aim at a rat + E / R -> _rpc_shoot(target) (any_peer,
##           call_local); everything shown comes from the broadcast
##           (durations, a late loader asks _rpc_request_state).
##   end     one left alive: phase "end", END_SECONDS later
##           GameManager.finish_round() ONCE with every player.

signal state_changed
## Emitted once, right before the one GameManager.finish_round() call (tests).
signal round_finished(totals: Dictionary)
## Server: a shot was fired (tests): {"shooter", "target", "real", ...}.
signal shot_resolved(event: Dictionary)
## This client: the server refused my shot (tests).
signal shot_refused(reason: String)

const CHAMBERS := 6
const TURN_SECONDS := 10.0
const BLANK_SECONDS := 1.6  # after a blank, before the next turn
const DEATH_SECONDS := 3.2  # after a death (the fall, the reload)
const END_SECONDS := 5.0
const WIN_POINTS := 5
const TELEPORT_DELAY := 2.4  # my rat falls, then I wake up in my room
const FINAL_BEEPS := 3  # beeps over the turn's last seconds
## The players' ring in the hall's middle (half-axes x, z).
const RING := Vector2(1.15, 2.7)

const PHASE_PLAY := "play"
const PHASE_END := "end"

const DecorKit := preload("res://scripts/decor/decor_kit.gd")
const DecorProps := preload("res://scripts/decor/decor_props.gd")
const UiStyle := preload("res://scripts/ui_style.gd")
const RoundJuice := preload("res://scripts/round_juice.gd")
const House := preload("res://scripts/house/house.gd")
const PlayerAim := preload("res://scripts/house/player_aim.gd")

## Read-only server-synced mirror. Durations, not timestamps. NOT the
## bullet's chamber.
var state := {
	"phase": PHASE_PLAY,
	"holder": -1,
	"shots": 0,  # blanks fired since the last (re)load
	"alive": [],
	"dead": [],  # in the order they died
	"turn_left": TURN_SECONDS,
	"show_left": 0.0,
	"last": {"id": 0},  # the last shot: {"id", "shooter", "target", "real", "holder_after", "reloaded"}
	"winner": -1,
	"end_left": 0.0,
}

var house: Node3D

# ---------------------------------------------------------------------
# Server-only authoritative data.
# ---------------------------------------------------------------------
var _rng := RandomNumberGenerator.new()
var _g: Dictionary = {}  # new_game(): {"holder", "shots", "bullet", "alive", "dead"}
var _phase := PHASE_PLAY
var _turn_left := TURN_SECONDS
var _show_left := 0.0
var _end_left := 0.0
var _last := {"id": 0}
var _finished := false

# ---------------------------------------------------------------------
# Presentation (every peer)
# ---------------------------------------------------------------------
var _player: CharacterBody3D
var _fp_gun: Node3D  # the revolver in my hand (first person)
var _fp_flash: Node3D
var _fp_rest := Vector3(0.2, -0.2, -0.42)
var _aim: Node  # player_aim.gd: the gun's long ray, the rats' bodies
var _crosshair: Label
var _hud: CanvasLayer
var _prob_label: Label
var _status_label: Label
var _pips: Array[ColorRect] = []
var _players_label: Label
var _event_label: Label
var _event_sub_label: Label
var _event_tween: Tween
var _hint_label: Label
var _feedback_label: Label
var _feedback_tween: Tween
var _red_flash: ColorRect
var _dead_label: Label
var _state_received_ms := 0
var _seen_shot_id := -1  # -1: no state yet (a late loader doesn't replay the last shot)
var _awaiting := false
var _i_am_dead := false
var _teleported := false
var _last_beep := -1
var _end_shown := false


func _ready() -> void:
	house = House.new()  # script set before add_child (CLAUDE.md §5)
	house.name = "House"
	house.doors_allowed = false
	add_child(house)
	# Nobody pushes the one with the gun: their 10 seconds are theirs.
	house.shove.filter = func(pusher, victim):
		return _g["alive"].has(pusher) and _g["alive"].has(victim) and int(_g["holder"]) != victim
	DecorKit.add_environment(self)
	DecorKit.add_screen_fx(self)
	_build_player()
	house.place_player(_player)
	var ring := ring_transform(_ring_index(multiplayer.get_unique_id()), NetworkManager.players.size())
	_player.global_transform = ring
	_player.velocity = Vector3.ZERO
	_build_fp_gun()
	_build_hud()
	RoundJuice.attach(self, {"best": WIN_POINTS, "skip_zero": true,
		"my_points": func(): return (WIN_POINTS if int(state["winner"]) == multiplayer.get_unique_id() else 0) if state["phase"] == PHASE_END else null,
		"reason": func(): return "dernier survivant"})
	NetworkManager.player_list_changed.connect(_on_players_changed)

	_state_received_ms = Time.get_ticks_msec()
	if multiplayer.is_server():
		_rng.randomize()
		_g = new_game(NetworkManager.players.keys(), _rng)
		# The living talk in the hall, out loud: no private line between
		# them; the dead get the phone (only among themselves).
		CallManager.end_all_calls("Ligne coupée : la roulette commence")
		CallManager.call_filter = _call_filter
		_broadcast_state()
	else:
		_rpc_request_state.rpc_id(1)
	_refresh()


func _exit_tree() -> void:
	if multiplayer.is_server():
		CallManager.call_filter = Callable()


func _process(delta: float) -> void:
	_refresh()
	if not multiplayer.is_server() or _finished:
		return
	if _phase == PHASE_PLAY:
		if _show_left > 0.0:
			_show_left -= delta
			if _show_left <= 0.0:
				_show_left = 0.0
				if _g["alive"].size() <= 1:
					_srv_end()
				else:
					_turn_left = TURN_SECONDS
					_broadcast_state()
		else:
			_turn_left -= delta
			if _turn_left <= 0.0:
				_turn_left = 0.0
				_srv_shoot(int(_g["holder"]), int(_g["holder"]))  # too slow: on themselves
	else:
		_end_left -= delta
		if _end_left <= 0.0:
			_srv_finish()


# =======================================================================
# The rules — static and pure (tested offline: roulette_rules_test.gd)
# =======================================================================

## A fresh game: everyone alive (sorted), a random holder, the bullet in a
## random chamber (0 = the next shot ... CHAMBERS - 1).
static func new_game(players: Array, rng: RandomNumberGenerator) -> Dictionary:
	var alive := players.duplicate()
	alive.sort()
	return {
		"holder": alive[rng.randi_range(0, alive.size() - 1)] if not alive.is_empty() else -1,
		"shots": 0,
		"bullet": rng.randi_range(0, CHAMBERS - 1),
		"alive": alive,
		"dead": [],
	}


## The chance that the NEXT shot is the real one, after `shots` blanks:
## 1/6, 1/5, 1/4, 1/3, 1/2, 1.
static func probability(shots: int) -> float:
	return 1.0 / maxi(CHAMBERS - shots, 1)


static func percent_text(shots: int) -> String:
	return "%d %%" % roundi(100.0 * probability(shots))


## Why `shooter` can't shoot `target` now ("" = they can).
static func refusal(g: Dictionary, shooter: int, target: int) -> String:
	if g["alive"].size() <= 1:
		return "manche terminee"
	if int(g["holder"]) != shooter:
		return "pas votre pistolet"
	if not g["alive"].has(target):
		return "cible invalide"
	return ""


## The shot (check refusal() first). Returns {"game": the new game, "event":
## {"shooter", "target", "real", "holder_after", "reloaded"}}. Doesn't touch
## `g`; `rng` only draws after a death (new bullet, new holder).
static func shoot(g: Dictionary, shooter: int, target: int, rng: RandomNumberGenerator) -> Dictionary:
	var n := g.duplicate(true)
	var real: bool = int(n["shots"]) == int(n["bullet"])
	var reloaded := false
	if not real:
		n["shots"] = int(n["shots"]) + 1
		n["holder"] = target  # themselves: they keep it; someone else: it's theirs
	else:
		n["alive"].erase(target)
		n["dead"].append(target)
		n["shots"] = 0
		n["bullet"] = rng.randi_range(0, CHAMBERS - 1)
		reloaded = true
		var alive: Array = n["alive"]
		n["holder"] = alive[rng.randi_range(0, alive.size() - 1)] if alive.size() > 1 else -1
	return {"game": n, "event": {"shooter": shooter, "target": target, "real": real,
		"holder_after": n["holder"], "reloaded": reloaded}}


## A player left mid-game: out of the alive (not counted as dead); if they
## had the gun it goes to a survivor at random, the cylinder as it was.
static func remove_player(g: Dictionary, peer_id: int, rng: RandomNumberGenerator) -> Dictionary:
	var n := g.duplicate(true)
	if not n["alive"].has(peer_id):
		return n
	n["alive"].erase(peer_id)
	var alive: Array = n["alive"]
	if alive.size() <= 1:
		n["holder"] = -1
	elif int(n["holder"]) == peer_id:
		n["holder"] = alive[rng.randi_range(0, alive.size() - 1)]
	return n


## peer_id -> points for every peer of `players` (+ the game's dead): the
## last one alive WIN_POINTS, everyone else 0 (nobody alive: nobody).
static func compute_points(g: Dictionary, players: Array) -> Dictionary:
	var points := {}
	for peer_id in players + g["dead"] + g["alive"]:
		points[peer_id] = 0
	if g["alive"].size() == 1:
		points[g["alive"][0]] = WIN_POINTS
	return points


## The ring spot for player `index` of `count`, facing its middle.
static func ring_transform(index: int, count: int) -> Transform3D:
	var a := TAU * index / maxf(count, 1.0)
	var pos := Vector3(RING.x * sin(a), 0.0, RING.y * cos(a))
	var to := -pos
	var yaw := atan2(-to.x, -to.z) if to.length() > 0.01 else 0.0
	return Transform3D(Basis(Vector3.UP, yaw), pos)


## My place in the ring: the same on every peer (sorted peer ids).
func _ring_index(peer_id: int) -> int:
	var ids: Array = NetworkManager.players.keys()
	ids.sort()
	return maxi(ids.find(peer_id), 0)


# =======================================================================
# Server
# =======================================================================

## The only calls allowed: between two dead players.
func _call_filter(caller: int, target: int) -> String:
	if _g.is_empty():
		return ""
	if _g["dead"].has(caller) and _g["dead"].has(target):
		return ""
	return "Seuls les morts peuvent téléphoner (entre eux)."


func _srv_shoot(shooter: int, target: int) -> String:
	var reason := ""
	if _finished or _phase != PHASE_PLAY:
		reason = "manche terminee"
	elif _show_left > 0.0:
		reason = "coup en cours"
	else:
		reason = refusal(_g, shooter, target)
	if reason != "":
		if shooter == 1 or multiplayer.get_peers().has(shooter):
			_rpc_refused.rpc_id(shooter, reason)
		return reason
	var result := shoot(_g, shooter, target, _rng)
	_g = result["game"]
	_last_id_counter += 1
	_last = result["event"].duplicate()
	_last["id"] = _last_id_counter
	_show_left = DEATH_SECONDS if _last["real"] else BLANK_SECONDS
	if target == shooter:
		GameManager.add_stat(shooter, "self_shots")
	elif _last["real"]:
		GameManager.add_stat(shooter, "kills")
	shot_resolved.emit(_last.duplicate())
	_broadcast_state()
	return ""


var _last_id_counter := 0


@rpc("any_peer", "call_local", "reliable")
func _rpc_shoot(target: int) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender == 0:
		sender = 1
	_srv_shoot(sender, target)


func _on_players_changed() -> void:
	if not multiplayer.is_server() or _finished or _g.is_empty():
		return
	var changed := false
	for peer_id in _g["alive"].duplicate():
		if not NetworkManager.players.has(peer_id):
			var holder_before: int = _g["holder"]
			_g = remove_player(_g, peer_id, _rng)
			if int(_g["holder"]) != holder_before:
				_turn_left = TURN_SECONDS
			changed = true
	if not changed:
		return
	if _phase == PHASE_PLAY and _show_left <= 0.0 and _g["alive"].size() <= 1:
		_srv_end()
	else:
		_broadcast_state()


func _srv_end() -> void:
	_phase = PHASE_END
	_end_left = END_SECONDS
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
		"shots": int(_g.get("shots", 0)),
		"alive": _g.get("alive", []).duplicate(),
		"dead": _g.get("dead", []).duplicate(),
		"turn_left": maxf(_turn_left, 0.0),
		"show_left": maxf(_show_left, 0.0),
		"last": _last.duplicate(),
		"winner": int(_g["alive"][0]) if _phase == PHASE_END and _g["alive"].size() == 1 else -1,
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
	var shot_id := int(state["last"].get("id", 0))
	var fresh := _seen_shot_id >= 0 and shot_id > _seen_shot_id
	_seen_shot_id = shot_id
	if fresh:
		_play_shot(state["last"])
	var me := multiplayer.get_unique_id()
	if state["dead"].has(me) and not _i_am_dead:
		_i_am_dead = true
		if fresh and int(state["last"].get("target", -1)) == me:
			get_tree().create_timer(TELEPORT_DELAY).timeout.connect(_teleport_home)
		else:
			_teleport_home()
	for peer_id in state["dead"]:
		var rat: Node3D = house.avatars.avatars.get(peer_id) if house.avatars else null
		if rat and not rat.dead and not (fresh and int(state["last"].get("target", -1)) == peer_id):
			rat.play_death()  # died before I loaded
	if state["phase"] == PHASE_END and not _end_shown:
		_end_shown = true
		_show_end()
	state_changed.emit()
	_refresh()


@rpc("authority", "call_local", "reliable")
func _rpc_refused(reason: String) -> void:
	_awaiting = false
	shot_refused.emit(reason)
	_show_feedback({"pas votre pistolet": "Ce n'est pas vous qui avez le pistolet",
		"coup en cours": "Attendez...", "cible invalide": "Cible invalide",
		"manche terminee": "La manche est terminée"}.get(reason, reason))


## A shot happened: the shooter's recoil, the click or the bang, the fall.
func _play_shot(ev: Dictionary) -> void:
	var me := multiplayer.get_unique_id()
	var shooter := int(ev["shooter"])
	var target := int(ev["target"])
	var real: bool = ev["real"]
	var rats: Dictionary = house.avatars.avatars if house.avatars else {}
	var at: Vector3 = _player.global_position + Vector3(0, 1.3, 0)
	if shooter == me:
		_fp_recoil(real)
	elif rats.has(shooter):
		rats[shooter].play_shot(real)
		at = rats[shooter].global_position + Vector3(0, 1.3, 0)
	# Heard where it's seen: the hall (sound follows sight, CLAUDE.md §4c).
	if house.sees_hall():
		AudioManager.play_at("gun_bang" if real else "gun_click", at, null, 0.0, 30.0)
	var who := _name_of(target) if target != me else "VOUS"
	Juice.set_tension(0.0)
	if real and (house.sees_hall() or target == me):
		Juice.shake(0.95 if target == me else 0.5)
		Juice.flash(UiStyle.DANGER if target == me else Color.WHITE, 0.0 if target == me else 0.3, 0.25)
	elif not real and (shooter == me or target == me):
		Juice.shake(0.2)
	if real:
		if target != me and rats.has(target):
			rats[target].play_death()
		if target == me:
			_show_dead_flash()
		_show_event("BANG !", "%s %s" % [who, "êtes mort" if target == me else "est mort"], UiStyle.DANGER)
		if house.sees_hall():
			get_tree().create_timer(1.4).timeout.connect(func(): AudioManager.play("gun_spin"))
	else:
		var sub := ""
		if target == shooter:
			sub = "%s %s" % [_name_of(shooter) if shooter != me else "Vous", "garde le pistolet" if shooter != me else "gardez le pistolet"]
		else:
			sub = "Le pistolet passe à %s" % (_name_of(target) if target != me else "VOUS")
		_show_event("CLIC... à blanc", sub, UiStyle.OK)


func _teleport_home() -> void:
	if _teleported or not is_instance_valid(_player):
		return
	_teleported = true
	_player.global_transform = House.spawn_transform(house.local_room())
	_player.velocity = Vector3.ZERO
	_fp_gun.visible = false
	house.spectator_allowed = true  # the dead may watch the hall (the spectate key)


# =======================================================================
# Every peer: what time it is
# =======================================================================

func _since_state() -> float:
	return (Time.get_ticks_msec() - _state_received_ms) / 1000.0 * Engine.time_scale


## The turn's countdown (frozen during a shot's show: the server sends a
## fresh one when the next turn starts).
func live_turn_left() -> float:
	if float(state["show_left"]) > 0.0:
		return float(state["turn_left"])
	return maxf(float(state["turn_left"]) - _since_state(), 0.0)


func live_show_left() -> float:
	return maxf(float(state["show_left"]) - _since_state(), 0.0)


func is_holder() -> bool:
	return int(state["holder"]) == multiplayer.get_unique_id()


func can_shoot() -> bool:
	return state["phase"] == PHASE_PLAY and is_holder() and live_show_left() <= 0.0 and not _awaiting \
		and state["alive"].has(multiplayer.get_unique_id())


func request_shoot(target: int) -> void:
	if not can_shoot():
		return
	_awaiting = true
	_rpc_shoot.rpc_id(1, target)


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


## The revolver in my hand when I hold it (first person, under the camera).
func _build_fp_gun() -> void:
	var holder := Node3D.new()
	holder.name = "FpGun"
	holder.position = _fp_rest
	holder.rotation = Vector3(0.05, 0.12, 0.0)
	_player.get_node("Head/Camera3D").add_child(holder)
	var parts: Dictionary = DecorProps.revolver(holder)
	parts["prop"].scale = Vector3.ONE * 0.9
	_fp_flash = parts["flash"]
	_fp_gun = holder
	_fp_gun.visible = false
	_aim = PlayerAim.new()  # script set before add_child (CLAUDE.md §5)
	_aim.name = "Aim"
	_aim.house = house
	_aim.camera = _player.get_node("Head/Camera3D")
	_aim.targetable = func(peer_id): return state["alive"].has(peer_id)
	add_child(_aim)


func _fp_recoil(real: bool) -> void:
	var t := create_tween()
	t.tween_property(_fp_gun, "rotation:x", 0.05 + (0.45 if real else 0.12), 0.05)
	t.tween_property(_fp_gun, "rotation:x", 0.05, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if real:
		_fp_flash.visible = true
		get_tree().create_timer(0.08).timeout.connect(func(): if is_instance_valid(_fp_flash): _fp_flash.visible = false)


func _build_hud() -> void:
	_hud = CanvasLayer.new()
	add_child(_hud)

	# The red flash when I'm shot, under everything else.
	_red_flash = ColorRect.new()
	_red_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_red_flash.color = Color(0.7, 0.0, 0.05, 0.0)
	_red_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(_red_flash)

	# Top: the chance of the next shot, big, for everyone.
	var band := PanelContainer.new()
	band.set_anchors_preset(Control.PRESET_CENTER_TOP)
	band.offset_top = 12
	band.grow_horizontal = Control.GROW_DIRECTION_BOTH
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	band.add_theme_stylebox_override("panel", UiStyle.band_box(UiStyle.DANGER))
	_hud.add_child(band)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", -6)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	band.add_child(box)
	_prob_label = UiStyle.hud_label(64, UiStyle.DANGER)
	box.add_child(_prob_label)
	var pips := HBoxContainer.new()
	pips.alignment = BoxContainer.ALIGNMENT_CENTER
	pips.add_theme_constant_override("separation", 8)
	pips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(pips)
	for i in CHAMBERS:
		var pip := ColorRect.new()
		pip.custom_minimum_size = Vector2(16, 16)
		pip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pips.add_child(pip)
		_pips.append(pip)
	_status_label = UiStyle.hud_label(28, UiStyle.TEXT)
	box.add_child(_status_label)

	# The players, top-left: alive, then the dead.
	_players_label = UiStyle.hud_label(24, UiStyle.TEXT)
	_players_label.position = Vector2(20, 14)
	_players_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_hud.add_child(_players_label)

	# The last shot, middle of the screen (fades).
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

	# What I can do (the holder), above the interaction prompt.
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

	_dead_label = UiStyle.hud_label(28, UiStyle.DANGER)
	_dead_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_dead_label.offset_top = -150
	_dead_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hud.add_child(_dead_label)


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


var _next_heart_ms := 0


func _show_dead_flash() -> void:
	_red_flash.color.a = 0.75
	var t := create_tween()
	t.tween_property(_red_flash, "color:a", 0.25, TELEPORT_DELAY)
	t.tween_property(_red_flash, "color:a", 0.0, 0.6)


func _show_end() -> void:
	var winner := int(state["winner"])
	if winner == -1:
		_show_event("PERSONNE NE SURVIT", "", UiStyle.TEXT, END_SECONDS)
	elif winner == multiplayer.get_unique_id():
		_show_event("VOUS SURVIVEZ !", "+%d points" % GameManager.shown(WIN_POINTS), UiStyle.GOLD, END_SECONDS)
		AudioManager.play("jingle_round", -6.0)
	else:
		_show_event("%s SURVIT !" % _name_of(winner).to_upper(), "+%d points" % GameManager.shown(WIN_POINTS), UiStyle.GOLD, END_SECONDS)


# =======================================================================
# Aiming and shooting (my own ray: farther than the usual interaction)
# =======================================================================

## The living player my gun points at (-1: none).
func aim_target() -> int:
	return _aim.target() if _aim else -1


func _unhandled_input(event: InputEvent) -> void:
	if not can_shoot() or _player._is_ui_open():
		return
	if event.is_echo():
		return
	if event.is_action_pressed("shoot_self"):
		request_shoot(multiplayer.get_unique_id())
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("interact") or (event is InputEventMouseButton and event.pressed
			and event.button_index == MOUSE_BUTTON_LEFT and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED):
		var target := aim_target()
		if target != -1:
			request_shoot(target)
			get_viewport().set_input_as_handled()


# =======================================================================
# Every frame: HUD, the guns
# =======================================================================

func _refresh() -> void:
	if _prob_label == null:
		return
	var me := multiplayer.get_unique_id()
	var shots := int(state["shots"])
	var holder := int(state["holder"])
	var playing: bool = state["phase"] == PHASE_PLAY
	_prob_label.text = percent_text(shots) if playing and holder != -1 else "—"
	for i in CHAMBERS:
		_pips[i].color = UiStyle.TEXT_DIM.darkened(0.5) if i < shots else UiStyle.TEXT
	var left := live_turn_left()
	var secs := ceili(left)
	if not playing:
		_status_label.text = "Fin de la manche"
	elif live_show_left() > 0.0:
		_status_label.text = "..."
	elif holder == me:
		_status_label.text = "VOUS avez le pistolet — %d s" % secs
	else:
		_status_label.text = "%s a le pistolet — %d s" % [_name_of(holder), secs]
	_status_label.add_theme_color_override("font_color", UiStyle.GOLD if holder == me else UiStyle.TEXT)

	# The turn's last seconds: a beep each (in the hall, or the holder).
	if playing and live_show_left() <= 0.0 and secs <= FINAL_BEEPS and left > 0.0 and secs != _last_beep \
			and (holder == me or house.sees_hall()):
		_last_beep = secs
		AudioManager.play("countdown_tick")
	elif secs > FINAL_BEEPS:
		_last_beep = -1

	# A heart beats for whoever holds the gun, harder as the bullet nears.
	if playing and holder == me and live_show_left() <= 0.0:
		var chance := 1.0 / maxf(CHAMBERS - shots, 1.0)
		var now := Time.get_ticks_msec()
		Juice.set_tension(0.25 + 0.75 * chance)
		if now >= _next_heart_ms:
			_next_heart_ms = now + int(lerpf(1000.0, 480.0, chance))
			Juice.beat()
			AudioManager.play("juice_heartbeat", lerpf(-8.0, 0.0, chance))
	elif Juice.tension() > 0.0:
		Juice.set_tension(0.0)

	var lines: Array[String] = ["EN VIE"]
	for peer_id in state["alive"]:
		lines.append(("> " if peer_id == holder else "  ") + _name_of(peer_id) + (" (vous)" if peer_id == me else ""))
	if not state["dead"].is_empty():
		lines.append("MORTS")
		for peer_id in state["dead"]:
			lines.append("  x " + _name_of(peer_id) + (" (vous)" if peer_id == me else ""))
	_players_label.text = "\n".join(lines)

	var holding := playing and holder == me and not _i_am_dead
	_fp_gun.visible = holding
	var ready := holding and live_show_left() <= 0.0
	var aimed := aim_target() if ready else -1
	if not ready:
		_hint_label.text = ""
	elif aimed != -1:
		_hint_label.text = Controls.fill("{interact} / clic : tirer sur %s (%s)      {shoot_self} : sur vous") % [_name_of(aimed), percent_text(shots)]
	else:
		_hint_label.text = Controls.fill("Visez un joueur ({interact} / clic)      {shoot_self} : sur vous")
	_crosshair.visible = ready
	_crosshair.add_theme_color_override("font_color", UiStyle.DANGER if aimed != -1 else UiStyle.GOLD)
	# The dead may watch the hall (house.gd's spectator view).
	if not _teleported:
		_dead_label.text = ""
	elif house.is_spectating():
		_dead_label.text = "Vue du hall — %s : autre vue / revenir dans votre chambre" % Controls.key_name("spectate")
	else:
		_dead_label.text = "Vous êtes mort — téléphonez aux autres morts · %s : regarder le hall" % Controls.key_name("spectate")
	if house.avatars:
		for peer_id in house.avatars.avatars:
			house.avatars.avatars[peer_id].set_holding_gun(playing and peer_id == holder and state["alive"].has(peer_id))


func _name_of(peer_id: int) -> String:
	var info: Dictionary = NetworkManager.players.get(peer_id, {})
	return str(info.get("name", "Joueur %d" % peer_id))


# =======================================================================
# Dev tools
# =======================================================================

## perf_scenes.gd / screenshots: 7 rats in the ring, one aiming, a bang and
## a fall, me in the hall.
func dev_play_show() -> void:
	var ids: Array = house.avatars.avatars.keys()
	ids.sort()
	var alive: Array = [multiplayer.get_unique_id()] + ids
	_dev_ring = {}
	for i in ids.size():
		_dev_ring[ids[i]] = ring_transform(i + 1, ids.size() + 1)
	_sync_state({"phase": PHASE_PLAY, "holder": ids[0] if not ids.is_empty() else -1, "shots": 3, "alive": alive,
		"dead": [], "turn_left": 6.0, "show_left": 0.0, "last": {"id": 0}, "winner": -1, "end_left": 0.0})
	if ids.size() >= 2:
		get_tree().create_timer(0.6).timeout.connect(func():
			alive.erase(ids[1])
			_sync_state({"phase": PHASE_PLAY, "holder": ids[0], "shots": 0, "alive": alive, "dead": [ids[1]],
				"turn_left": TURN_SECONDS, "show_left": DEATH_SECONDS, "winner": -1, "end_left": 0.0,
				"last": {"id": 1, "shooter": ids[0], "target": ids[1], "real": true, "holder_after": ids[0], "reloaded": true}}))
	_dev_t0 = Time.get_ticks_msec()


var _dev_ring: Dictionary = {}
var _dev_t0 := 0
var _dev_seq := 1000


func _physics_process(_delta: float) -> void:
	if _dev_ring.is_empty():
		return
	_dev_seq += 1
	for peer_id in _dev_ring:
		var t: Transform3D = _dev_ring[peer_id]
		house.avatars.avatars[peer_id].push_snapshot({"seq": _dev_seq, "time": Time.get_ticks_msec(),
			"pos": t.origin, "yaw": t.basis.get_euler().y, "pitch": 0.0, "speed": 0.0})
