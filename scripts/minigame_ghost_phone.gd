extends "res://scripts/minigame_base.gd"
## "Sonnerie fantôme" (Game_R) — the owner picked the idea (2026-12-29) and
## asked for the explosion to be "ENORME et goofy" (goofy_boom.gd).
##
##   - Power cut: everybody in the hall with a torch, every door open. A phone
##     rings in one of the 8 rooms, heard from where it is (the one exception
##     to "sound follows sight": finding it by ear IS the game).
##   - The first to pick it up (E): ANSWER_POINTS. E on another phone: nothing.
##   - TRAP_ODDS of the calls are trapped: BOOM_POINTS and a trip down the hall,
##     whoever stands around falls too. From very close, a trap ticks.
##   - Nobody answers within RING_SECONDS: the next one.
##
## Host: the room must travel (that's where the bell is), the trap doesn't:
## the host sends the ticks one by one to whoever stands close enough.

const EventFx := preload("res://scripts/event_fx.gd")
const GoofyBoom := preload("res://scripts/goofy_boom.gd")
const Roulette := preload("res://scripts/minigame_roulette.gd")

const CALLS := 6
const READY_SECONDS := 6.0
const SILENCE := [1.6, 3.6]
const RING_SECONDS := 22.0
const HELLO_SECONDS := 0.9  # "Allô ?" — the same whatever it is
const SWELL_SECONDS := 0.9  # the trapped phone blows up like a balloon
const BOOM_SECONDS := 5.6
const GOOD_SECONDS := 3.0
const MISSED_SECONDS := 2.6
const END_SECONDS := 3.5

const ANSWER_POINTS := 2
const BOOM_POINTS := -2
const TRAP_ODDS := 0.25
const MAX_TRAPS := 2

const PHONE_LOCAL := Vector3(0, 0.95, -2.2)  # in its room
const REACH := 3.4  # the player's own 2.5 m + the network's delay
const TICK_RANGE := 1.8
const TICK_EVERY := 0.42
const BLAST_HALL := 3.2  # everybody in that room falls, and this close to its doorway

const FLIGHT_SECONDS := 1.35
const DOWN_SECONDS := 3.3
const SOOT_SECONDS := 9.0

const LINES := [
	"« Allô ? C'est ta grand-mère. Rends-moi mon dentier. »",
	"« Bonjour, ici votre assurance fantôme. Vous êtes déjà mort ? »",
	"« J'appelle au sujet de votre garantie... d'outre-tombe. »",
	"« Vous avez gagné un cercueil deux places ! »",
	"« Ouuuuh... pardon, j'ai fait un faux numéro. »",
	"« C'est moi. Le bruit dans le mur. On peut parler ? »",
	"« Votre colis hanté est arrivé au point relais. »",
	"« Service client de l'au-delà, votre attente est éternelle. »",
	"« Raccroche. Je suis en train de te regarder. Joli chapeau. »",
	"« Ici le plombier. Je suis tombé dans le tuyau en 1987. »",
]

# Host only
var _rng := RandomNumberGenerator.new()
var _phase := "ready"
var _left := READY_SECONDS
var _call := 0
var _traps: Array = []
var _room := 0
var _last_room := 0
var _who := 0
var _line := 0
var _wrecked: Array = []
var _opened := false
var _tick_in := 0.0
var _totals: Dictionary = {}

# Presentation
var bell: AudioStreamPlayer3D
var boom: Node3D
var ticks := 0  # heard so far (tests)
var _fx: Node
var _phones: Dictionary = {}  # room -> {"prop", "visual", "scale"}
var _base_exposure := -1.0
var _bright := 0.0
var _ticked_ms := -100000
var _said_no_ms := -100000
var _balloon := 0


func _ready() -> void:
	build_house(false)
	build_player()
	_player.global_transform = Roulette.ring_transform(_ring_place(), maxi(NetworkManager.players.size(), 1))
	build_hud(UiStyle.TEAL)
	_build_blackout()
	bell = AudioStreamPlayer3D.new()
	bell.name = "Bell"
	add_child(bell)
	AudioManager.configure(bell, "ghost_ring")
	bell.unit_size = 3.2
	bell.max_distance = 60.0
	boom = GoofyBoom.new()
	boom.assign = house.assign_zone
	add_child(boom)
	RoundJuice.attach(self, {"reveal": func(): return state.get("phase") == "end", "best": 6, "my_points": my_final_points,
		"reason": func(): return "au bout du fil"})
	AudioManager.set_music_context("")
	if multiplayer.is_server():
		_rng.randomize()
		CallManager.end_all_calls("Plus de courant, plus de ligne")
		CallManager.call_filter = func(_from, _to): return "Plus de courant"
		srv_begin()
		_traps = draw_traps(CALLS, _rng)
		for peer_id in players:
			_totals[peer_id] = 0
		broadcast()
	else:
		ask_state()
	refresh()


func _exit_tree() -> void:
	if multiplayer.is_server():
		CallManager.call_filter = Callable()


func _ring_place() -> int:
	var ids: Array = NetworkManager.players.keys()
	ids.sort()
	return maxi(ids.find(me()), 0)


# =======================================================================
# The rules — static and pure (party_rules_test.gd)
# =======================================================================

## Which calls are trapped: one in four, never the first, at least one and at
## most MAX_TRAPS.
static func draw_traps(calls: int, rng: RandomNumberGenerator) -> Array:
	var out: Array = []
	for i in calls:
		out.append(i > 0 and out.count(true) < MAX_TRAPS and rng.randf() < TRAP_ODDS)
	if not out.has(true) and calls > 1:
		out[rng.randi_range(1, calls - 1)] = true
	return out


## The next room: not the last one, not a wrecked one, and nobody in it if
## there's a choice.
static func draw_room(last: int, wrecked: Array, occupied: Array, rng: RandomNumberGenerator) -> int:
	var left: Array = range(1, House.ROOM_COUNT + 1).filter(func(n): return n != last and not wrecked.has(n))
	var empty: Array = left.filter(func(n): return not occupied.has(n))
	var from: Array = empty if not empty.is_empty() else left
	return from[rng.randi_range(0, from.size() - 1)]


## "" = they picked up the right phone.
static func pick_refusal(phase: String, ringing: int, room: int, distance: float, down: bool) -> String:
	if phase != "ring":
		return "rien ne sonne"
	if down:
		return "a terre"
	if room != ringing:
		return "mauvais telephone"
	if distance > REACH:
		return "trop loin"
	return ""


static func phone_position(room: int) -> Vector3:
	return House.room_transform(room) * PHONE_LOCAL


## Does the blast in `room` throw somebody standing there on their back?
static func in_blast(room: int, at: Vector3) -> bool:
	if at == Vector3.INF:
		return false
	var doorway := House.doorway(room)
	return House.zone_at(at) == room or (House.zone_at(at) == House.HALL_ZONE and Vector2(at.x - doorway.x, at.z - doorway.z).length() < BLAST_HALL)


# =======================================================================
# Host
# =======================================================================

func _srv_phase(phase: String, seconds: float) -> void:
	_phase = phase
	_left = seconds
	broadcast()


func _process(delta: float) -> void:
	refresh()
	_animate(delta)
	if not multiplayer.is_server() or finished:
		return
	_left -= delta
	if not _opened and house.is_furnished():
		_opened = true
		house.doors.srv_open(range(1, House.ROOM_COUNT + 1))
	match _phase:
		"ready":
			if _left <= 0.0 and _opened:
				_srv_phase("silence", _rng.randf_range(SILENCE[0], SILENCE[1]))
		"silence":
			if _left <= 0.0:
				srv_ring()
		"ring":
			_srv_tick(delta)
			if _left <= 0.0:
				_srv_phase("missed", MISSED_SECONDS)
		"hello":
			if _left <= 0.0:
				if _traps[_call]:
					_srv_phase("swell", SWELL_SECONDS)
				else:
					_srv_score(ANSWER_POINTS, "ghost_calls")
					_line = _rng.randi_range(0, LINES.size() - 1)
					_srv_phase("good", GOOD_SECONDS)
		"swell":
			if _left <= 0.0:
				_srv_boom()
		"good", "boom", "missed":
			if _left <= 0.0:
				_call += 1
				if _call >= CALLS:
					_call = CALLS - 1
					_srv_phase("end", END_SECONDS)
				else:
					_srv_phase("silence", _rng.randf_range(SILENCE[0], SILENCE[1]))
		"end":
			if _left <= 0.0:
				finish(_totals)


func srv_ring(room := 0) -> void:
	var occupied: Array = players.map(func(p): return House.zone_at(srv_position(p)) if is_here(p) and srv_position(p) != Vector3.INF else 0)
	_room = room if room != 0 else draw_room(_last_room, _wrecked, occupied, _rng)
	_last_room = _room
	_who = 0
	_tick_in = 0.0
	_srv_phase("ring", RING_SECONDS)


func _srv_score(points: int, stat: String) -> void:
	if _totals.has(_who):
		_totals[_who] += points
		GameManager.add_stat(_who, stat)


func _srv_tick(delta: float) -> void:
	_tick_in -= delta
	if not _traps[_call] or _tick_in > 0.0:
		return
	_tick_in = TICK_EVERY
	for peer_id in players:
		if can_reach(peer_id) and is_here(peer_id) and srv_position(peer_id) != Vector3.INF:
			var to := srv_position(peer_id) + Vector3(0, 0.95, 0) - phone_position(_room)
			if to.length() < TICK_RANGE:
				_rpc_tick.rpc_id(peer_id)


func _srv_boom() -> void:
	_srv_score(BOOM_POINTS, "blown_up")
	_wrecked.append(_room)
	_srv_phase("boom", BOOM_SECONDS)  # marks the victim down, everywhere
	for peer_id in players:
		if peer_id != _who and is_here(peer_id) and in_blast(_room, srv_position(peer_id)):
			var away := srv_position(peer_id) - (House.doorway(_room) if House.zone_at(srv_position(peer_id)) == House.HALL_ZONE else phone_position(_room))
			away.y = 0.0
			house.shove.srv_knock(peer_id, (away.normalized() if away.length() > 0.05 else Vector3.RIGHT) * 1.15)


@rpc("any_peer", "call_local", "reliable")
func _rpc_pick_up(room: int) -> void:
	if multiplayer.is_server():
		srv_pick_up(sender(), room)


func srv_pick_up(who: int, room: int) -> String:
	var at := srv_position(who)
	var distance := at.distance_to(phone_position(_room) - Vector3(0, 0.95, 0)) if at != Vector3.INF and _room != 0 else INF
	var refusal := pick_refusal(_phase, _room, room, distance, house.shove.is_down(who))
	if refusal == "" and not players.has(who):
		refusal = "spectateur"
	if refusal != "":
		return refusal
	_who = who
	_srv_phase("hello", HELLO_SECONDS)
	return ""


func _snapshot() -> Dictionary:
	var told := ["swell", "boom", "good", "missed"].has(_phase)
	return {
		"phase": _phase,
		"left": maxf(_left, 0.0),
		"call": _call + 1,
		"calls": CALLS,
		"room": 0 if _phase == "ready" or _phase == "silence" or _phase == "end" else _room,
		"who": _who if _phase != "ring" else 0,
		"trap": told and _traps[_call],
		"line": _line,
		"wrecked": _wrecked.duplicate(),
		"totals": _totals.duplicate(),
		"points": _totals.duplicate() if _phase == "end" else {},
		"players": players.duplicate(),
		"names": names.duplicate(),
	}


# =======================================================================
# Every peer
# =======================================================================

## "A power cut" is one of the surprise events (event_fx.gd): the same dark,
## the same torch.
func _build_blackout() -> void:
	_fx = EventFx.new()
	_fx.name = "Blackout"
	_fx.player = _player
	_fx.event = "blackout"
	_player.add_child(_fx)


func phone(room: int) -> Dictionary:
	if not _phones.has(room):
		house._furnish_now(room)
		for body in get_tree().get_nodes_in_group("interactable_phone"):
			if House.zone_at(body.global_position) == room:
				var prop: Node3D = body.get_parent()
				_phones[room] = {"prop": prop, "visual": prop.get_node("Visual"), "scale": prop.get_node("Visual").scale}
	return _phones.get(room, {})


## player_look.gd: the phones are mine here.
func phone_prompt(target: Node) -> String:
	if state.get("wrecked", []).has(House.zone_at(target.global_position)):
		return ""
	return "Appuyez sur E pour décrocher" if state.get("phase") == "ring" else ""


func phone_picked(target: Node) -> void:
	var room := House.zone_at(target.global_position)
	if state.get("phase") != "ring":
		return
	if room != int(state["room"]):
		if Time.get_ticks_msec() - _said_no_ms > 900:
			_said_no_ms = Time.get_ticks_msec()
			AudioManager.play("phone_busy", 0.0, 1.2)
		return
	AudioManager.play("phone_pickup")
	_rpc_pick_up.rpc_id(1, room)


@rpc("authority", "call_local", "unreliable")
func _rpc_tick() -> void:
	ticks += 1
	_ticked_ms = Time.get_ticks_msec()
	AudioManager.play("bomb_tick", -3.0, 1.15)


func _on_state(before: Dictionary) -> void:
	var phase: String = state["phase"]
	if before.is_empty():
		for room in state["wrecked"]:
			_wreck(room, false)
	if before.get("phase") == phase and before.get("call") == state["call"]:
		return
	var room := int(state["room"])
	var who := int(state["who"])
	match phase:
		"ring":
			var p := phone(room)
			bell.global_position = p["prop"].global_position if not p.is_empty() else phone_position(room)
			bell.play()
		"hello":
			bell.stop()
			if who != me():
				_sound("phone_pickup", phone_position(room))
			else:
				Juice.shake(0.2)
		"swell":
			_sound("goofy_whistle", phone_position(room), 3.0, 0.7)
		"boom":
			if not before.is_empty():
				_boom(room, who)
		"good":
			Juice.banner("DÉCROCHÉ !", UiStyle.GOLD if who == me() else UiStyle.TEXT, "%s : %+d" % [name_of(who), GameManager.shown(ANSWER_POINTS)], 1.3)
			if who == me():
				AudioManager.play("juice_win")
				Juice.confetti(0.9)
		"missed":
			bell.stop()
			AudioManager.play("juice_lose", -6.0)
		"silence":
			bell.stop()
		"end":
			bell.stop()


func _sound(id: String, at: Vector3, db := 0.0, pitch := 1.0) -> void:
	var player := AudioManager.play_at(id, at, self, db, 40.0)
	if player:
		player.pitch_scale *= pitch


# ----------------------------------------------------------- the explosion

func _boom(room: int, who: int) -> void:
	var from := phone_position(room)
	var doorway := House.doorway(room) + Vector3(0, 1.0, 0)
	var middle := Vector3(0, 1.0, doorway.z)
	boom.fire([from, doorway, middle], room * 7 + int(state["call"]))
	_wreck(room, true)
	house.shove.mark_down(who, DOWN_SECONDS)
	var mine := who == me()
	var far := _player.global_position.distance_to(middle)
	var near := 1.0 - clampf((far - 2.0) / 14.0, 0.0, 1.0)
	_bright = 1.0 if VideoSettings.settings["flashes"] else 0.45
	Juice.flash(Color(1.0, 0.97, 0.88), 0.95 if mine else 0.45 + 0.4 * near, 0.55)
	Juice.shake(1.0 if mine else 0.55 + 0.45 * near)
	AudioManager.play("ghost_boom", 0.0 if mine else -8.0 * (1.0 - near))
	Juice.banner("KABOOOOOM !", UiStyle.DANGER, "%s : %+d" % [name_of(who), GameManager.shown(BOOM_POINTS)], 2.2, "")
	# Aftershocks, a bell in the ears, then the pieces.
	for i in 3:
		_later(0.35 + 0.3 * i, func(): Juice.shake((0.55 - 0.12 * i) * (0.5 + 0.5 * near)))
	_later(1.7, func(): AudioManager.play("ghost_bell", 0.0 if mine else -9.0))
	for i in 4:
		_later(0.9 + 0.33 * i, func(): _sound(["goofy_squeak", "goofy_boing", "phone_hangup", "goofy_boing"][i], middle, -4.0, 1.2 - 0.1 * i))
	_fly(who, room, middle)
	_flap(room)


## Out through the door and down the hall, head over heels, on every screen
## (each peer moves its own player, like a push).
func _fly(who: int, room: int, middle: Vector3) -> void:
	var out := signf(-middle.z) if absf(middle.z) > 0.5 else 1.0
	var dir := Vector3(0, 0, out)
	if who == me():
		var start := _player.global_position
		var doorway := House.doorway(room)
		var inside := doorway + (doorway - Vector3(0, 0, doorway.z)).normalized() * 0.7
		var path := Curve3D.new()
		path.add_point(start)
		path.add_point(Vector3(inside.x, 0.05, inside.z))
		path.add_point(Vector3(doorway.x * 0.55, 0.15, doorway.z + out * 0.15), Vector3(signf(doorway.x) * 0.5, 0, 0), Vector3(-signf(doorway.x) * 0.5, 0.2, out * 0.4))
		path.add_point(Vector3(0, 0.75, doorway.z + out * 3.6), Vector3(0, 0, -out * 1.2), Vector3(0, 0, out * 1.2))
		path.add_point(Vector3(0.2, 0.02, doorway.z + out * 7.4), Vector3(0, 0.7, -out * 0.9))
		house.stop_emote()
		_player.launch(path, FLIGHT_SECONDS, DOWN_SECONDS)
		_player.rotation = Vector3(0, 0.0 if out > 0.0 else PI, 0)  # I land facing the cloud
		_player.get_node("Head").rotation.x = 0.0
		house.fall_over(dir, FLIGHT_SECONDS, DOWN_SECONDS, 4.25)
		house.self_rat.set_sooty(SOOT_SECONDS)
		Juice.splat(Color(0.05, 0.045, 0.05), 1.3)
		AudioManager.play("goofy_whistle", 2.0)
		_later(FLIGHT_SECONDS, func():
			Juice.shake(0.7)
			AudioManager.play("goofy_thud")
			AudioManager.play("goofy_birds"))
	else:
		var rat: Node3D = house.avatars.avatars.get(who)
		if rat == null:
			return
		rat.tumble(dir, FLIGHT_SECONDS, DOWN_SECONDS, 4.25)
		rat.set_sooty(SOOT_SECONDS)
		var whistle := AudioManager.play_at("goofy_whistle", rat.global_position, rat, 2.0, 30.0)
		if whistle:
			whistle.position = Vector3(0, 1, 0)
		_later(FLIGHT_SECONDS, func():
			if is_instance_valid(rat):
				_sound("goofy_thud", rat.global_position)
				_sound("goofy_birds", rat.global_position))


## Its door flaps like a saloon's.
func _flap(room: int) -> void:
	var hinge: Node3D = house.door_nodes[room].hinge
	var open: float = house.door_nodes[room].OPEN_ANGLE
	var tween := create_tween()
	for i in 7:
		tween.tween_property(hinge, "rotation:y", open + (0.55 if i % 2 else -0.45) * (1.0 - i / 7.0), 0.13 + 0.02 * i).set_trans(Tween.TRANS_SINE)
	tween.tween_property(hinge, "rotation:y", open, 0.2)


## What's left of the phone: a burnt lump, its spring out, and a black ring.
func _wreck(room: int, animate: bool) -> void:
	var p := phone(room)
	if p.is_empty() or p.has("wreck"):
		return
	var visual: Node3D = p["visual"]
	var coal := DecorKit.plain(Color(0.03, 0.028, 0.028), 1.0)
	for mi: MeshInstance3D in visual.find_children("*", "MeshInstance3D", true, false):
		for s in mi.mesh.get_surface_count():
			mi.set_surface_override_material(s, coal)
	visual.scale = p["scale"] * Vector3(1.2, 0.55, 1.2)
	visual.rotation = Vector3(0.1, 0.5, 0.12)
	var wreck := Node3D.new()
	p["prop"].add_child(wreck)
	p["wreck"] = wreck
	var coils: Array = []
	for k in 7:
		coils.append([DecorKit.torus(0.035, 0.05, 14, 6), DecorKit.xf(Vector3(0, 0.1 + k * 0.035, 0), Vector3(0.18, 0, 0.05 * k))])
	var spring := DecorKit.merged(wreck, coils, DecorKit.plain(Color(0.75, 0.74, 0.72), 0.25, 0.9), "Spring")
	DecorKit.merged(wreck, [[DecorKit.cylinder(0.55, 0.55, 0.006, 24), DecorKit.xf(Vector3(0, 0.004, 0), Vector3.ZERO, Vector3(1.0, 1.0, 0.45))]], coal, "Scorch")
	house.assign_zone(p["prop"], room)
	if animate:
		var tween := spring.create_tween().set_loops(5)
		tween.tween_property(spring, "rotation:z", 0.5, 0.18).set_trans(Tween.TRANS_SINE)
		tween.tween_property(spring, "rotation:z", -0.5, 0.18).set_trans(Tween.TRANS_SINE)


func _later(seconds: float, what: Callable) -> void:
	var tween := create_tween()
	tween.tween_interval(seconds)
	tween.tween_callback(what)


# ------------------------------------------------------------- every frame

func _animate(delta: float) -> void:
	# The flash lights the whole house for an instant.
	if _fx._env != null:
		if _base_exposure < 0.0:
			_base_exposure = _fx._env.tonemap_exposure
		_bright = move_toward(_bright, 0.0, delta / 3.4)
		_fx._env.tonemap_exposure = _base_exposure * (1.0 + 3.0 * _bright * _bright)
	if state.is_empty():
		return
	var room := int(state["room"])
	var phase: String = state["phase"]
	# Behind a wall, a bell loses its treble.
	if bell.playing:
		var zone: int = house.local_zone()
		bell.attenuation_filter_cutoff_hz = 20500.0 if zone == room else (4200.0 if zone == House.HALL_ZONE else 1500.0)
	if room == 0 or not ["ring", "hello", "swell"].has(phase):
		if _balloon != 0 and phase != "boom" and not state["wrecked"].has(_balloon):
			phone(_balloon)["visual"].scale = phone(_balloon)["scale"]
			phone(_balloon)["visual"].rotation = Vector3.ZERO
			_balloon = 0
		return
	var p := phone(room)
	if p.is_empty() or p.has("wreck"):
		return
	_balloon = room
	var visual: Node3D = p["visual"]
	var t := Time.get_ticks_msec() / 1000.0
	match phase:
		"ring":
			var on := 1.0 if fmod(t, 1.2) < 0.85 else 0.15
			visual.rotation = Vector3(0, 0.09 * sin(t * 47.0) * on, 0.11 * sin(t * 61.0) * on)
			visual.scale = p["scale"]
		"hello":
			visual.rotation = Vector3.ZERO
			visual.scale = p["scale"] * (1.0 + 0.04 * sin(t * 30.0))
		"swell":
			var u := clampf(since_state() / SWELL_SECONDS, 0.0, 1.0)
			visual.scale = p["scale"] * (1.0 + 2.4 * u * u + 0.16 * sin(t * 45.0) * u)
			visual.rotation = Vector3(0.2 * sin(t * 38.0) * u, 0, 0.25 * sin(t * 51.0) * u)


func refresh() -> void:
	if state.is_empty() or clock_label == null:
		return
	var phase: String = state["phase"]
	var who := int(state["who"])
	var name := "VOUS" if who == me() else name_of(who).to_upper()
	set_clock(live("left") if phase == "ring" else 0.0, phase == "ring" and live("left") < 6.0)
	clock_label.visible = phase == "ring"
	status_label.text = "Appel %d / %d" % [int(state["call"]), int(state["calls"])]
	corner_label.text = _scores()
	hint_label.text = ""
	match phase:
		"ready":
			say("PANNE DE COURANT", "Un téléphone va sonner quelque part. À l'oreille !")
		"silence":
			say("CHUT...", "Écoutez")
		"ring":
			say("ÇA SONNE !", "Trouvez-le et décrochez le premier", UiStyle.GOLD)
			if Time.get_ticks_msec() - _ticked_ms < 900:
				hint_label.text = "tic... tac... tic... tac..."
				hint_label.add_theme_color_override("font_color", UiStyle.DANGER)
			elif AudioManager.settings["sfx"] * AudioManager.settings["master"] < 0.12:
				hint_label.text = "Vos bruitages sont presque coupés : montez-les dans les options [%s]" % Controls.key_name("options")
				hint_label.add_theme_color_override("font_color", UiStyle.DANGER)
		"hello":
			say("« ALLÔ ?... »", "" if who == me() else "%s a décroché" % name_of(who), UiStyle.GOLD if who == me() else UiStyle.TEXT)
		"swell":
			say("OH OH...", "Courez !" if who != me() else "C'est pour vous", UiStyle.DANGER)
		"good":
			say(LINES[int(state["line"])], "", UiStyle.TEXT)
		"boom":
			if who == me():
				say("C'ÉTAIT UN PIÈGE" if live("left") < 3.4 else "", "Vous fumez un peu" if live("left") < 3.4 else "", UiStyle.DANGER)
			else:
				say("%s A DÉCROCHÉ LE MAUVAIS" % name if live("left") < 3.6 else "", "", UiStyle.DANGER)
		"missed":
			say("PERSONNE N'A RÉPONDU", "C'était un piège. Bien joué." if state["trap"] else "Quelqu'un attendait, pourtant...", UiStyle.TEXT_DIM)
		"end":
			say("LE COURANT EST REVENU", "Vous : %+d" % GameManager.shown(int(state["totals"].get(me(), 0))), UiStyle.GOLD)


func _scores() -> String:
	var order: Array = state["totals"].keys()
	order.sort_custom(func(a, b): return state["totals"][a] > state["totals"][b] or (state["totals"][a] == state["totals"][b] and a < b))
	var lines: Array = []
	for peer_id in order:
		lines.append("%s%s  %+d" % ["> " if peer_id == me() else "", name_of(peer_id), GameManager.shown(int(state["totals"][peer_id]))])
	return "\n".join(lines)


## perf_scenes.gd: the explosion next to me, everybody around.
func dev_play_show() -> void:
	_player.global_position = Vector3(0, 0, House.doorway(3).z + 5.0)
	_player.rotation.y = 0.0
	_room = 3
	_who = players.back() if players.size() > 1 else 1
	_traps[_call] = true
	house.doors.srv_open(range(1, House.ROOM_COUNT + 1))
	_opened = true
	_srv_boom()
