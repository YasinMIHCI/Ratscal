extends Node3D
## "Les chaises musicales" (Game_M, owner's idea 2026-10-20) — in the
## house's hall. Details (mine, to review):
##
##   - Everyone in the hall (doors locked), in a ring around a row of chairs
##     back to back: one chair fewer than the players still in.
##   - The music plays for a SECRET time (MUSIC_MIN..MUSIC_MAX s, server
##     only): walk around. The track: one of the owner's emote musics
##     (AudioManager.EMOTE_MUSIC_DIR) drawn by the server, the saloon tune
##     while that folder is empty — the same for everyone.
##   - It stops: E on a free chair to sit (the server checks the chair is
##     free and that YOUR RAT is next to it — the players' positions, as
##     the house's poses report them). Seated = frozen on it until the
##     round's end.
##   - During the music (owner 2026-10-24): E on a chair = ELIMINATED at
##     once ("trop tôt"), and you MUST walk: standing still (< MOVE_SPEED)
##     for STILL_LIMIT seconds = eliminated ("immobile"). The server watches
##     every rat's position (after MOVE_GRACE at the music's start).
##   - When every chair is taken (or STOP_SECONDS later) whoever is still
##     standing is out ("ÉLIMINÉ", a spectator who still walks and talks);
##     a chair goes, the next round starts. The last one in wins.
##   - Points: ROUND_POINTS (+1) per round survived, +WIN_BONUS (3) to the
##     winner. Calls hold, the hall voice works.
##
## Server authority (CLAUDE.md §5): static, pure rules (chairs_rules_test.gd)
## — new_game, sit_refusal, sit, round_over, end_round, compute_points —
## the music's length never synced; clients ask _rpc_sit(chair) (any_peer
## + call_local) and draw the broadcast.

signal state_changed
## Emitted once, right before the one GameManager.finish_round() call (tests).
signal round_finished(totals: Dictionary)
## This client: the server refused my seat (tests).
signal sit_refused(reason: String)

const MUSIC_MIN := 7.0
const MUSIC_MAX := 16.0
const READY_SECONDS := 3.0
const STOP_SECONDS := 8.0
const RESULT_SECONDS := 3.5
const END_SECONDS := 5.0
const ROUND_POINTS := 1
const WIN_BONUS := 3
const MAX_SIT_DISTANCE := 2.4  # from the rat to the chair, server side
const ROW_SPACING := 0.95
const BACK_OFFSET := 0.32
const RING := Vector2(1.6, 3.9)
const SIT_CLIP := "emote/4"  # "La chaise invisible": the rat's sitting clip
const MOVE_SPEED := 0.6  # m/s: below this during the music, you're "still"
const STILL_LIMIT := 2.5
const MOVE_GRACE := 1.5  # the music's first seconds: time to start walking

const PHASE_READY := "ready"
const PHASE_MUSIC := "music"
const PHASE_STOP := "stop"
const PHASE_RESULT := "result"
const PHASE_END := "end"

const DecorKit := preload("res://scripts/decor/decor_kit.gd")
const DecorFurniture := preload("res://scripts/decor/decor_furniture.gd")
const UiStyle := preload("res://scripts/ui_style.gd")
const RoundJuice := preload("res://scripts/round_juice.gd")
const House := preload("res://scripts/house/house.gd")
const RatAvatar := preload("res://scripts/house/rat_avatar.gd")

## Read-only server-synced mirror. NOT the music's length.
var state := {
	"phase": PHASE_READY,
	"round": 1,
	"in": [],
	"out": [],  # in the order they were eliminated
	"chairs": 0,
	"seats": {},  # chair index -> peer
	"survived": {},  # peer -> rounds survived
	"track": "",
	"track_from": 0.0,
	"phase_left": READY_SECONDS,  # ready / stop / result / end (not the music)
	"eliminated": [],  # the last round's
	"winner": -1,
}

var house: Node3D

# Server only.
var _rng := RandomNumberGenerator.new()
var _g: Dictionary = {}
var _phase := PHASE_READY
var _phase_left := READY_SECONDS
var _music_left := 0.0
var _track := ""
var _track_from := 0.0
var _finished := false
## Server: during the music, peer -> seconds standing still / last position.
var _still: Dictionary = {}
var _last_pos: Dictionary = {}
var _music_elapsed := 0.0
## Server: seconds still before elimination (tests make it huge).
var still_limit := STILL_LIMIT

# Every peer.
var _player: CharacterBody3D
var _chairs_root: Node3D
var _chair_count := -1
var _music: AudioStreamPlayer
var _hud_title: Label
var _hud_status: Label
var _players_label: Label
var _big_label: Label
var _big_tween: Tween
var _hint_label: Label
var _state_received_ms := 0
var _seated_chair := -1
var _seen_out := 0
var _last_phase := ""


func _ready() -> void:
	house = House.new()  # script set before add_child (CLAUDE.md §5)
	house.name = "House"
	house.doors_allowed = false
	add_child(house)
	house.shove.filter = func(pusher, victim):  # those still in, never off a chair
		return _g["in"].has(pusher) and _g["in"].has(victim) \
			and not _g["seats"].values().has(pusher) and not _g["seats"].values().has(victim)
	DecorKit.add_environment(self)
	DecorKit.add_screen_fx(self)
	_build_player()
	house.place_player(_player)
	_player.global_transform = ring_transform(_ring_index(multiplayer.get_unique_id()), NetworkManager.players.size())
	_player.velocity = Vector3.ZERO
	_chairs_root = Node3D.new()
	_chairs_root.name = "Chairs"
	add_child(_chairs_root)
	_music = AudioStreamPlayer.new()
	_music.name = "ChairsMusic"
	_music.bus = "Music"
	add_child(_music)
	AudioManager.set_music_context("")  # our own music, nothing under it
	_build_hud()
	RoundJuice.attach(self, {"skip_zero": true, "goal": false,  # "MANCHE 1" says it
		"my_points": func(): return int(compute_my_points()) if state["phase"] == PHASE_END else null,
		"reason": func(): return "dernier assis !" if int(state["winner"]) == multiplayer.get_unique_id() else "%d manche(s) passée(s)" % int(state["survived"].get(multiplayer.get_unique_id(), 0))})
	NetworkManager.player_list_changed.connect(_on_players_changed)

	_state_received_ms = Time.get_ticks_msec()
	if multiplayer.is_server():
		_rng.randomize()
		_g = new_game(NetworkManager.players.keys())
		_srv_ready()
	else:
		_rpc_request_state.rpc_id(1)
	_refresh()


func _process(delta: float) -> void:
	_refresh()
	if not multiplayer.is_server() or _finished:
		return
	match _phase:
		PHASE_READY:
			_phase_left -= delta
			if _phase_left <= 0.0:
				_srv_music()
		PHASE_MUSIC:
			_music_left -= delta
			_srv_watch_moving(delta)
			if _phase != PHASE_MUSIC:
				return
			if _music_left <= 0.0:
				_srv_stop()
		PHASE_STOP:
			_phase_left -= delta
			if _phase_left <= 0.0 or round_over(_g):
				_srv_result()
		PHASE_RESULT:
			_phase_left -= delta
			if _phase_left <= 0.0:
				if game_over(_g):
					_srv_end()
				else:
					_g = next_round(_g)
					_srv_ready()
		PHASE_END:
			_phase_left -= delta
			if _phase_left <= 0.0:
				_srv_finish()


# =======================================================================
# The rules — static and pure (tested offline: chairs_rules_test.gd)
# =======================================================================

static func chairs_for(players_in: int) -> int:
	return maxi(players_in - 1, 0)


static func music_seconds(rng: RandomNumberGenerator) -> float:
	return rng.randf_range(MUSIC_MIN, MUSIC_MAX)


static func new_game(players: Array) -> Dictionary:
	var ins := players.duplicate()
	ins.sort()
	var survived := {}
	for peer_id in ins:
		survived[peer_id] = 0
	return {"round": 1, "in": ins, "out": [], "chairs": chairs_for(ins.size()), "seats": {}, "survived": survived, "eliminated": []}


## `peer_id` is out right now (sat during the music, stood still): `reason`.
static func eliminate(g: Dictionary, peer_id: int) -> Dictionary:
	var n := g.duplicate(true)
	if not n["in"].has(peer_id):
		return n
	n["in"].erase(peer_id)
	n["out"].append(peer_id)
	n["eliminated"].append(peer_id)
	for chair in n["seats"].keys():
		if int(n["seats"][chair]) == peer_id:
			n["seats"].erase(chair)
	return n


## Why `peer_id` can't sit on `chair` now ("" = they can), their rat being
## `distance` m from it. `music_on`: the music still plays.
static func sit_refusal(g: Dictionary, peer_id: int, chair: int, distance: float, music_on: bool) -> String:
	if music_on:
		return "la musique joue"
	if not g["in"].has(peer_id):
		return "elimine"
	if g["seats"].values().has(peer_id):
		return "deja assis"
	if chair < 0 or chair >= int(g["chairs"]):
		return "chaise inconnue"
	if g["seats"].has(chair):
		return "chaise prise"
	if distance > MAX_SIT_DISTANCE:
		return "trop loin"
	return ""


static func sit(g: Dictionary, peer_id: int, chair: int) -> Dictionary:
	var n := g.duplicate(true)
	n["seats"][chair] = peer_id
	return n


## Every chair taken, or everyone still in seated.
static func round_over(g: Dictionary) -> bool:
	return g["seats"].size() >= int(g["chairs"]) or g["seats"].size() >= g["in"].size()


## The round's end: whoever is still standing is out; the seated survive it.
static func end_round(g: Dictionary) -> Dictionary:
	var n := g.duplicate(true)
	var seated: Array = n["seats"].values()
	var eliminated: Array = []
	for peer_id in n["in"]:
		if not seated.has(peer_id):
			eliminated.append(peer_id)
	for peer_id in eliminated:
		n["in"].erase(peer_id)
		n["out"].append(peer_id)
	for peer_id in seated:
		n["survived"][peer_id] = int(n["survived"].get(peer_id, 0)) + 1
	n["eliminated"] = eliminated
	return n


static func game_over(g: Dictionary) -> bool:
	return g["in"].size() <= 1


static func next_round(g: Dictionary) -> Dictionary:
	var n := g.duplicate(true)
	n["round"] = int(n["round"]) + 1
	n["chairs"] = chairs_for(n["in"].size())
	n["seats"] = {}
	n["eliminated"] = []
	return n


## A player left: out (not counted as eliminated), their seat freed.
static func remove_player(g: Dictionary, peer_id: int) -> Dictionary:
	var n := g.duplicate(true)
	n["in"].erase(peer_id)
	for chair in n["seats"].keys():
		if int(n["seats"][chair]) == peer_id:
			n["seats"].erase(chair)
	return n


## peer -> points for every peer of `players` (+ the game's): ROUND_POINTS
## per round survived, +WIN_BONUS to the last one in.
static func compute_points(g: Dictionary, players: Array) -> Dictionary:
	var points := {}
	for peer_id in players:
		points[peer_id] = 0
	for peer_id in g["survived"]:
		points[peer_id] = int(g["survived"][peer_id]) * ROUND_POINTS
	if g["in"].size() == 1:
		var w: int = g["in"][0]
		points[w] = int(points.get(w, 0)) + WIN_BONUS
	return points


## Chair `i` of `count` in the hall's middle: rows back to back along z,
## each facing out (+x / -x). Transform of the chair (its front = +z local).
static func chair_transform(i: int, count: int) -> Transform3D:
	var rows := ceili(count / 2.0)
	var row := i / 2
	var side := 1.0 if i % 2 == 0 else -1.0
	var z := (row - (rows - 1) / 2.0) * ROW_SPACING
	return Transform3D(Basis(Vector3.UP, side * PI / 2.0), Vector3(side * BACK_OFFSET, 0, z))


## Where a seated player stands (on the chair, facing out).
static func seat_transform(i: int, count: int) -> Transform3D:
	var t := chair_transform(i, count)
	return Transform3D(t.basis, t.origin + t.basis * Vector3(0, 0, 0.05))


static func ring_transform(index: int, count: int) -> Transform3D:
	var a := TAU * index / maxf(count, 1.0)
	var pos := Vector3(RING.x * sin(a), 0.0, RING.y * cos(a))
	var yaw := atan2(pos.x, pos.z) + PI / 2.0  # walking around, the chairs on the right... or left
	return Transform3D(Basis(Vector3.UP, yaw), pos)


func _ring_index(peer_id: int) -> int:
	var ids: Array = NetworkManager.players.keys()
	ids.sort()
	return maxi(ids.find(peer_id), 0)


# =======================================================================
# Server
# =======================================================================

## The tracks: the owner's emote musics that exist, else the saloon.
func _srv_tracks() -> Array:
	var tracks: Array = []
	for e in RatAvatar.EMOTES:
		if AudioManager.emote_music_path(e[0]) != "":
			tracks.append(e[0])
	return tracks if not tracks.is_empty() else ["saloon"]


func _srv_ready() -> void:
	_phase = PHASE_READY
	_phase_left = READY_SECONDS
	var tracks := _srv_tracks()
	_track = tracks[_rng.randi_range(0, tracks.size() - 1)]
	var stream := track_stream(_track)
	_track_from = _rng.randf_range(0.0, maxf(stream.get_length() - MUSIC_MAX - 1.0, 0.0)) if stream else 0.0
	_broadcast_state()


func _srv_music() -> void:
	_phase = PHASE_MUSIC
	_music_left = music_seconds(_rng)
	_music_elapsed = 0.0
	_still = {}
	_last_pos = {}
	_broadcast_state()


## During the music: everyone still in must keep walking.
func _srv_watch_moving(delta: float) -> void:
	_music_elapsed += delta
	for peer_id in _g["in"].duplicate():
		var at := _srv_position(peer_id)
		if at == Vector3.INF:
			continue
		var before: Vector3 = _last_pos.get(peer_id, at)
		_last_pos[peer_id] = at
		var speed := Vector2(at.x - before.x, at.z - before.z).length() / maxf(delta, 0.0001)
		if _music_elapsed < MOVE_GRACE or speed >= MOVE_SPEED or house.shove.is_down(peer_id):
			_still[peer_id] = 0.0
			continue
		_still[peer_id] = float(_still.get(peer_id, 0.0)) + delta
		if _still[peer_id] >= still_limit:
			_srv_eliminate(peer_id, "immobile")
			if _phase != PHASE_MUSIC:
				return


## Out at once (during the music): the others see why; the last one in wins.
func _srv_eliminate(peer_id: int, why: String) -> void:
	_g = eliminate(_g, peer_id)
	_event_counter += 1
	_last_out = {"id": _event_counter, "peer": peer_id, "why": why}
	if game_over(_g):
		_srv_end()
	else:
		_broadcast_state()


var _event_counter := 0
var _last_out := {"id": 0}


func _srv_stop() -> void:
	_phase = PHASE_STOP
	_phase_left = STOP_SECONDS
	_broadcast_state()


func _srv_result() -> void:
	_g = end_round(_g)
	_phase = PHASE_RESULT
	_phase_left = RESULT_SECONDS
	_broadcast_state()


func _srv_end() -> void:
	_phase = PHASE_END
	_phase_left = END_SECONDS
	_broadcast_state()


func _srv_finish() -> void:
	_finished = true
	var totals := compute_points(_g, NetworkManager.players.keys())
	round_finished.emit(totals)
	GameManager.finish_round(totals)


## Where a player is, server side: mine from my player, the others' from
## their rat (their own poses, CLAUDE.md §4c).
func _srv_position(peer_id: int) -> Vector3:
	if peer_id == multiplayer.get_unique_id():
		return _player.global_position
	var rat: Node3D = house.avatars.avatars.get(peer_id) if house.avatars else null
	return rat.global_position if rat else Vector3.INF


func _srv_sit(peer_id: int, chair: int) -> String:
	var reason := ""
	if _finished or _phase == PHASE_READY or _phase == PHASE_RESULT or _phase == PHASE_END:
		reason = "pas maintenant"
	elif _phase == PHASE_MUSIC and _g["in"].has(peer_id):
		# Too early: out (owner's rule).
		if peer_id == 1 or multiplayer.get_peers().has(peer_id):
			_rpc_refused.rpc_id(peer_id, "trop tot")
		_srv_eliminate(peer_id, "trop tot")
		return "trop tot"
	else:
		var at := _srv_position(peer_id)
		var c := chair_transform(chair, int(_g["chairs"])).origin
		var distance := Vector2(at.x - c.x, at.z - c.z).length() if at != Vector3.INF else INF
		reason = sit_refusal(_g, peer_id, chair, distance, _phase == PHASE_MUSIC)
	if reason != "":
		if peer_id == 1 or multiplayer.get_peers().has(peer_id):
			_rpc_refused.rpc_id(peer_id, reason)
		return reason
	_g = sit(_g, peer_id, chair)
	_broadcast_state()
	return ""


@rpc("any_peer", "call_local", "reliable")
func _rpc_sit(chair: int) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	_srv_sit(sender if sender != 0 else 1, chair)


func _on_players_changed() -> void:
	if not multiplayer.is_server() or _finished or _g.is_empty():
		return
	var changed := false
	for peer_id in _g["in"].duplicate():
		if not NetworkManager.players.has(peer_id):
			_g = remove_player(_g, peer_id)
			changed = true
	if changed:
		if game_over(_g) and _phase != PHASE_END:
			_srv_end()
		else:
			_broadcast_state()


func _state_snapshot() -> Dictionary:
	return {
		"phase": _phase,
		"round": int(_g.get("round", 1)),
		"in": _g.get("in", []).duplicate(),
		"out": _g.get("out", []).duplicate(),
		"chairs": int(_g.get("chairs", 0)),
		"seats": _g.get("seats", {}).duplicate(),
		"survived": _g.get("survived", {}).duplicate(),
		"track": _track,
		"track_from": _track_from,
		"phase_left": maxf(_phase_left, 0.0),
		"eliminated": _g.get("eliminated", []).duplicate(),
		"winner": int(_g["in"][0]) if _phase == PHASE_END and _g["in"].size() == 1 else -1,
		"last_out": _last_out.duplicate(),
	}


func _broadcast_state() -> void:
	_sync_state.rpc(_state_snapshot())


@rpc("any_peer", "call_local", "reliable")
func _rpc_request_state() -> void:
	if multiplayer.is_server():
		var sender := multiplayer.get_remote_sender_id()
		_sync_state.rpc_id(sender if sender != 0 else 1, _state_snapshot())


# =======================================================================
# Every peer
# =======================================================================

## The stream of track `id`: an emote music, or the saloon tune.
static func track_stream(id: String) -> AudioStream:
	if id == "saloon":
		var s: AudioStream = load(AudioManager.MUSIC["saloon"])
		return s
	return AudioManager.emote_music(id)


@rpc("authority", "call_local", "reliable")
func _sync_state(new_state: Dictionary) -> void:
	state = new_state.duplicate(true)  # call_local: the host's own snapshot
	_state_received_ms = Time.get_ticks_msec()
	_rebuild_chairs()
	var phase: String = state["phase"]
	var me := multiplayer.get_unique_id()
	var out_id := int(state.get("last_out", {}).get("id", 0))
	if out_id > _seen_out:
		_seen_out = out_id
		var who := int(state["last_out"]["peer"])
		var early: bool = state["last_out"]["why"] == "trop tot"
		var why := "s'est assis trop tôt" if early else "s'est arrêté de marcher"
		var mine := ("Vous vous êtes assis trop tôt !" if early else "Vous vous êtes arrêté de marcher !")
		_show_big("ÉLIMINÉ", mine if who == me else "%s %s" % [_name_of(who), why], UiStyle.DANGER, 2.0)
		AudioManager.play("result_both_betray" if who == me else "ui_error")
	if phase != _last_phase:
		_last_phase = phase
		match phase:
			PHASE_READY:
				_show_big("MANCHE %d" % int(state["round"]), "%d chaises pour %d rats" % [int(state["chairs"]), state["in"].size()], UiStyle.TEXT)
			PHASE_MUSIC:
				var stream := track_stream(str(state["track"]))
				if stream:
					_music.stream = stream
					_music.play(float(state["track_from"]))
			PHASE_STOP:
				_music.stop()
				AudioManager.play("manche_bell")
				AudioManager.play("juice_slam")
				Juice.flash(UiStyle.DANGER, 0.3, 0.4)
				Juice.shake(0.4)
				if state["in"].has(me):
					Juice.set_tension(0.9)
				_show_big("STOP !", Controls.fill("Asseyez-vous ! ({interact} sur une chaise)") if state["in"].has(me) else "", UiStyle.DANGER, 1.4)
			PHASE_RESULT:
				_music.stop()
				Juice.set_tension(0.0)
				if state["eliminated"].has(me):
					Juice.flash(UiStyle.DANGER, 0.4, 0.6)
					Juice.shake(0.5)
				elif state["in"].has(me):
					AudioManager.play("juice_win", -8.0)
				var gone: Array = state["eliminated"]
				var names: Array = gone.map(func(p): return "VOUS" if p == me else _name_of(int(p)))
				_show_big("ÉLIMINÉ" + ("S" if gone.size() > 1 else "") if not gone.is_empty() else "PERSONNE", ", ".join(names), UiStyle.DANGER, RESULT_SECONDS - 0.5)
				AudioManager.play("result_both_betray" if gone.has(me) else "ui_confirm")
			PHASE_END:
				_music.stop()
				var winner := int(state["winner"])
				if winner == me:
					_show_big("VOUS GAGNEZ !", "%+d points" % GameManager.shown(int(state["survived"].get(me, 0)) * ROUND_POINTS + WIN_BONUS), UiStyle.GOLD, END_SECONDS)
					AudioManager.play("jingle_round", -6.0)
				elif winner != -1:
					_show_big("%s GAGNE !" % _name_of(winner).to_upper(), "", UiStyle.GOLD, END_SECONDS)
				else:
					_show_big("FIN", "", UiStyle.TEXT, END_SECONDS)
	_apply_seats()
	state_changed.emit()
	_refresh()


## What this game gives me (the server's compute_points(), from the synced
## state).
func compute_my_points() -> int:
	var me := multiplayer.get_unique_id()
	return int(state["survived"].get(me, 0)) * ROUND_POINTS + (WIN_BONUS if int(state["winner"]) == me else 0)


## Me seated or not; everyone's rat sitting or not.
func _apply_seats() -> void:
	var me := multiplayer.get_unique_id()
	var seats: Dictionary = state["seats"]
	var mine := -1
	for chair in seats:
		if int(seats[chair]) == me:
			mine = int(chair)
	if mine != _seated_chair:
		_seated_chair = mine
		if mine != -1:
			_player.global_transform = seat_transform(mine, int(state["chairs"]))
			_player.velocity = Vector3.ZERO
			_player.set_physics_process(false)
			AudioManager.play("button_press")
			AudioManager.play("juice_pop")
			Juice.set_tension(0.0)
			Juice.shake(0.2)
		else:
			_player.set_physics_process(true)
	if house.avatars:
		var seated: Array = seats.values()
		for peer_id in house.avatars.avatars:
			var rat: Node3D = house.avatars.avatars[peer_id]
			rat.set_pose_override(SIT_CLIP if seated.has(peer_id) else "")
			if state["out"].has(peer_id) and rat.tag_text() == "":
				rat.set_tag("ÉLIMINÉ", Color(0.6, 0.6, 0.6))


@rpc("authority", "call_local", "reliable")
func _rpc_refused(reason: String) -> void:
	sit_refused.emit(reason)
	_show_hint_feedback({"la musique joue": "Pas tant que la musique joue !", "chaise prise": "Trop tard, elle est prise !",
		"trop loin": "Trop loin de cette chaise", "trop tot": "Éliminé : trop tôt !", "elimine": "Vous êtes éliminé", "deja assis": "Vous êtes déjà assis"}.get(reason, reason))


func _rebuild_chairs() -> void:
	var count := int(state["chairs"])
	if count == _chair_count:
		return
	_chair_count = count
	for c in _chairs_root.get_children():
		c.queue_free()
	for i in count:
		var holder := Node3D.new()
		holder.transform = chair_transform(i, count)
		_chairs_root.add_child(holder)
		var chair := DecorFurniture.chair(holder, Vector3.ZERO)
		for body in chair.find_children("*", "StaticBody3D", true, false):
			body.add_to_group("interactable_chair")
			body.set_meta("chair", i)
	house.assign_zone(_chairs_root, House.HALL_ZONE)


func i_am_in() -> bool:
	return state["in"].has(multiplayer.get_unique_id())


func request_sit(chair: int) -> void:
	_rpc_sit.rpc_id(1, chair)


# =======================================================================
# Interaction (player_look.gd asks the handler)
# =======================================================================

func get_interaction_prompt(target: Node) -> String:
	if not target.is_in_group("interactable_chair") or not i_am_in() or _seated_chair != -1:
		return ""
	if state["phase"] == PHASE_MUSIC:
		return "Pas pendant la musique : vous seriez éliminé !"
	if state["phase"] != PHASE_STOP:
		return ""
	return "Appuyez sur E pour vous asseoir" if not state["seats"].has(int(target.get_meta("chair"))) else "Chaise prise"


func interact(target: Node) -> void:
	if target.is_in_group("interactable_chair") and _seated_chair == -1:
		request_sit(int(target.get_meta("chair")))


# =======================================================================
# Scene construction
# =======================================================================

func _build_player() -> void:
	_player = CharacterBody3D.new()
	_player.name = "Player"
	# Script, properties and children BEFORE add_child() (CLAUDE.md §5).
	_player.set_script(load("res://scripts/player_look.gd"))
	_player.interaction_handler = self  # the chairs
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


func _build_hud() -> void:
	var hud := CanvasLayer.new()
	add_child(hud)
	var band := PanelContainer.new()
	band.set_anchors_preset(Control.PRESET_CENTER_TOP)
	band.offset_top = 12
	band.grow_horizontal = Control.GROW_DIRECTION_BOTH
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	band.add_theme_stylebox_override("panel", UiStyle.band_box(UiStyle.GOLD))
	hud.add_child(band)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", -4)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	band.add_child(box)
	_hud_title = UiStyle.hud_label(44, UiStyle.GOLD)
	box.add_child(_hud_title)
	_hud_status = UiStyle.hud_label(28, UiStyle.TEXT)
	box.add_child(_hud_status)

	_players_label = UiStyle.hud_label(24, UiStyle.TEXT)
	_players_label.position = Vector2(20, 14)
	_players_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	hud.add_child(_players_label)

	var big := VBoxContainer.new()
	big.set_anchors_preset(Control.PRESET_CENTER)
	big.grow_horizontal = Control.GROW_DIRECTION_BOTH
	big.grow_vertical = Control.GROW_DIRECTION_BOTH
	big.offset_top = -40
	big.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(big)
	_big_label = UiStyle.hud_label(72)
	big.add_child(_big_label)
	var sub := UiStyle.hud_label(32)
	sub.name = "Sub"
	big.add_child(sub)
	big.modulate.a = 0.0
	_big_label.set_meta("box", big)
	_big_label.set_meta("sub", sub)

	_hint_label = UiStyle.hud_label(28, UiStyle.GOLD)
	_hint_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_hint_label.offset_top = -190
	_hint_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hint_label.modulate.a = 0.0
	hud.add_child(_hint_label)


func _show_big(title: String, sub: String, color: Color, hold := 1.8) -> void:
	var box: Control = _big_label.get_meta("box")
	_big_label.text = title
	_big_label.add_theme_color_override("font_color", color)
	(_big_label.get_meta("sub") as Label).text = sub
	if _big_tween:
		_big_tween.kill()
	box.modulate.a = 1.0
	Juice.pop_in(box, 0.0, 1.5)
	_big_tween = create_tween()
	_big_tween.tween_interval(hold)
	_big_tween.tween_property(box, "modulate:a", 0.0, 0.4)


func _show_hint_feedback(text: String) -> void:
	_hint_label.text = text
	_hint_label.modulate.a = 1.0
	var t := create_tween()
	t.tween_interval(1.2)
	t.tween_property(_hint_label, "modulate:a", 0.0, 0.4)


func _refresh() -> void:
	if _hud_title == null:
		return
	var me := multiplayer.get_unique_id()
	_hud_title.text = "LES CHAISES MUSICALES — manche %d" % int(state["round"])
	var phase: String = state["phase"]
	match phase:
		PHASE_READY:
			_hud_status.text = "Prêts ? %d chaises pour %d rats" % [int(state["chairs"]), state["in"].size()]
		PHASE_MUSIC:
			_hud_status.text = "♪ Marchez ! (immobile = éliminé) ♪" if i_am_in() else "Vous regardez (éliminé)"
		PHASE_STOP:
			_hud_status.text = "STOP ! Une chaise, vite !" if i_am_in() and _seated_chair == -1 else ("Assis !" if _seated_chair != -1 else "STOP !")
		PHASE_RESULT:
			_hud_status.text = "Fin de la manche"
		PHASE_END:
			_hud_status.text = "Fin du jeu"
	_hud_status.add_theme_color_override("font_color", UiStyle.DANGER if phase == PHASE_STOP else UiStyle.TEXT)
	var lines: Array[String] = ["EN JEU"]
	var seated: Array = state["seats"].values()
	for peer_id in state["in"]:
		lines.append(("[A] " if seated.has(peer_id) else "    ") + _name_of(peer_id) + (" (vous)" if peer_id == me else ""))
	if not state["out"].is_empty():
		lines.append("ÉLIMINÉS")
		for peer_id in state["out"]:
			lines.append("  x " + _name_of(peer_id) + (" (vous)" if peer_id == me else ""))
	_players_label.text = "\n".join(lines)


func _name_of(peer_id: int) -> String:
	var info: Dictionary = NetworkManager.players.get(peer_id, {})
	return str(info.get("name", "Joueur %d" % peer_id))


## perf_scenes.gd: the music, 7 rats walking around the chairs.
func dev_play_show() -> void:
	var ids: Array = house.avatars.avatars.keys()
	_sync_state({"phase": PHASE_MUSIC, "round": 1, "in": [multiplayer.get_unique_id()] + ids, "out": [], "chairs": ids.size(),
		"seats": {}, "survived": {}, "track": "saloon", "track_from": 0.0, "phase_left": 0.0, "eliminated": [], "winner": -1})
	_dev_ids = ids
	_dev_t0 = Time.get_ticks_msec()


var _dev_ids: Array = []
var _dev_t0 := 0
var _dev_seq := 1000


func _physics_process(_delta: float) -> void:
	if _dev_ids.is_empty():
		return
	_dev_seq += 1
	var t := (Time.get_ticks_msec() - _dev_t0) / 1000.0
	for i in _dev_ids.size():
		var a := t * 0.35 + TAU * (i + 1) / (_dev_ids.size() + 1.0)
		var pos := Vector3(RING.x * sin(a), 0, RING.y * cos(a))
		house.avatars.avatars[_dev_ids[i]].push_snapshot({"seq": _dev_seq, "time": Time.get_ticks_msec(),
			"pos": pos, "yaw": a + PI / 2.0, "pitch": 0.0, "speed": 1.3})
