extends "res://scripts/minigame_base.gd"
## "Casse du fromage" (Game_O) — steal theirs, keep yours. The owner's idea
## and door rule (2026-12-29), the deliveries are mine:
##
##   - Everyone has START_CHEESES in their room, on the round table. After
##     READY_SECONDS every occupied room's door opens.
##   - E on a cheese in somebody else's room (or in the hall): I carry it, one
##     at a time. It's mine once I'm back in my own room: it goes on the table
##     by itself.
##   - At home, E on my door shuts it (house_doors.gd `closable`): nobody gets
##     in any more — but whoever is in can get out, and I have to open it to
##     go out myself.
##   - Staying shut in with three cheeses would be the safe choice, so there
##     is more outside: deliveries fall in the hall, and THE BIG ONE (GOLD
##     points) at half time.
##   - Pushed over (C): the thief drops what they carry.
##   - At 0:00 every cheese lying in a room is worth its points to whoever
##     lives there; what's still in somebody's hands counts for nobody.
##
## Host: _cheeses is the truth (who carries what, what lies where); the client
## only asks (_rpc_take). Positions are the players' own, as the host knows
## them, like the chairs and the bomb. Coming home is noticed by the host.

const READY_SECONDS := 3.0
const GAME_SECONDS := 100.0
const START_CHEESES := 3
const GOLD := 3
const TAKE_RANGE := 3.4  # the ray's 2.5 m, and what the network adds
const STEP_SECONDS := 0.42  # the count: one cheese for everybody
const COUNT_INTRO := 1.2
const VERDICT_SECONDS := 4.0

const TABLE_POSITION := Vector3(0, 0, -0.35)
const FIRST_DELIVERY := 9.0
const LAST_DELIVERY := 82.0
const FALL_FROM := 3.0
const CheeseIcon := preload("res://assets/icons/games/heist.png")
const PlayerBadge := preload("res://scripts/player_badge.gd")

# Host only
var _rng := RandomNumberGenerator.new()
var _phase := "ready"  # ready -> play -> count
var _left := READY_SECONDS
var _homes: Dictionary = {}  # peer -> room
var _cheeses: Array = []  # {"id", "value", "holder" (0 = lying), "pos", "room" (0 = hall)}
var _deliveries: Array = []  # [game second, value]
var _next_id := 1
var _points: Dictionary = {}
var _last := {"n": 0, "kind": "", "id": 0, "peer": 0, "room": 0}
var _last_pos: Dictionary = {}  # peer -> where they were last seen

# Presentation
var _nodes: Dictionary = {}  # id -> Node3D (its wedge, and its pick-up body)
var _shown_event := 0
var _streak := 0  # cheeses I brought home
var _count_panel: PanelContainer
var _count_rows: Dictionary = {}  # peer -> HBoxContainer
var _count_step := 0


func _ready() -> void:
	build_house(true)
	house.doors.closable = true
	build_player()
	for n in range(1, House.ROOM_COUNT + 1):
		var table: Node3D = DecorProps.cheese_table(house.room_nodes[n], TABLE_POSITION)
		house.assign_zone(table, n)
	build_hud(UiStyle.GOLD)
	RoundJuice.attach(self, {
		"seconds_left": func(): return live("left") if state.get("phase") == "play" else 99.0, "clock": clock_label,
		"reveal": count_over, "best": 6, "my_points": my_final_points, "reason": func(): return "fromages chez vous"})
	house.shove.shoved.connect(_on_shoved)

	if multiplayer.is_server():
		_rng.randomize()
		srv_begin()
		for peer_id in players:
			var room := int(NetworkManager.players[peer_id].get("room", 0))
			_homes[peer_id] = room
			for i in START_CHEESES:
				_add_cheese(1, room, slot_position(room, i))
		_deliveries = delivery_times(players.size())
		broadcast()
	else:
		ask_state()
	refresh()


# =======================================================================
# The rules — static and pure (party_rules_test.gd)
# =======================================================================

## [[second, value]...]: more players, more cheese; the big one at half time.
static func delivery_times(n: int) -> Array:
	var count := n + 2
	var out: Array = []
	for i in count:
		out.append([lerpf(FIRST_DELIVERY, LAST_DELIVERY, float(i) / (count - 1)), 1])
	out.append([GAME_SECONDS / 2.0, GOLD])
	out.sort_custom(func(a, b): return a[0] < b[0])
	return out


## "" = that player may take that cheese now.
static func take_refusal(cheeses: Array, id: int, peer: int, home: int, at: Vector3) -> String:
	var wanted: Dictionary = {}
	for c in cheeses:
		if c["id"] == id:
			wanted = c
		elif c["holder"] == peer:
			return "mains pleines"
	if wanted.is_empty() or wanted["holder"] != 0:
		return "plus la"
	if wanted["room"] == home:
		return "deja chez vous"
	var pos: Vector3 = wanted["pos"]
	if at == Vector3.INF or Vector2(pos.x - at.x, pos.z - at.z).length() > TAKE_RANGE:
		return "trop loin"
	return ""


## {peer: points}: what lies in each one's room.
static func count_points(cheeses: Array, homes: Dictionary) -> Dictionary:
	var out := {}
	for peer in homes:
		out[peer] = 0
		for c in cheeses:
			if c["holder"] == 0 and c["room"] == homes[peer]:
				out[peer] += int(c["value"])
	return out


## The i-th place of a room: the plate, then rings on the floor around.
static func slot_position(room: int, i: int) -> Vector3:
	var local := TABLE_POSITION
	if i < 4:
		local += Vector3(0.2, 0, 0).rotated(Vector3.UP, TAU * i / 4.0 + 0.5) + Vector3(0, 0.54, 0)
	elif i < 12:
		local += Vector3(0.74, 0, 0).rotated(Vector3.UP, TAU * (i - 4) / 8.0)
	else:
		local += Vector3(1.05, 0, 0).rotated(Vector3.UP, TAU * (i - 12) / 12.0 + 0.2)
	return House.room_transform(room) * local


static func free_slot(cheeses: Array, room: int) -> Vector3:
	for i in 40:
		var pos := slot_position(room, i)
		if not cheeses.any(func(c): return c["holder"] == 0 and pos.distance_to(c["pos"]) < 0.1):
			return pos
	return slot_position(room, 0)


static func count_seconds(most: int) -> float:
	return COUNT_INTRO + most * STEP_SECONDS + VERDICT_SECONDS


# =======================================================================
# Host
# =======================================================================

func _add_cheese(value: int, room: int, pos: Vector3) -> Dictionary:
	var cheese := {"id": _next_id, "value": value, "holder": 0, "pos": pos, "room": room}
	_next_id += 1
	_cheeses.append(cheese)
	return cheese


func _event(kind: String, id := 0, peer := 0, room := 0) -> void:
	_last = {"n": int(_last["n"]) + 1, "kind": kind, "id": id, "peer": peer, "room": room}
	broadcast()


func _process(delta: float) -> void:
	refresh()
	if not multiplayer.is_server() or finished:
		return
	_left -= delta
	match _phase:
		"ready":
			if _left <= 0.0 and house.is_furnished():
				_phase = "play"
				_left = GAME_SECONDS
				house.doors.srv_open(_homes.values())
				_event("open")
		"play":
			_srv_play()
			if _left <= 0.0:
				_srv_count()
		"count":
			if _left <= 0.0:
				finish(_points)


func _srv_play() -> void:
	while not _deliveries.is_empty() and GAME_SECONDS - _left >= _deliveries[0][0]:
		var value: int = _deliveries.pop_front()[1]
		var at := Vector3(_rng.randf_range(-1.2, 1.2), 0, _rng.randf_range(-8.5, 8.5)) if value == 1 else Vector3.ZERO
		_event("delivery", _add_cheese(value, House.HALL_ZONE, at)["id"])
	for c in _cheeses:
		var who: int = c["holder"]
		if who == 0:
			continue
		var at := srv_position(who) if is_here(who) else Vector3.INF
		if at == Vector3.INF:
			_drop(c, _last_pos.get(who, Vector3.ZERO))
			continue
		_last_pos[who] = at
		if House.zone_at(at) == _homes.get(who, -1):
			c["holder"] = 0
			c["room"] = _homes[who]
			c["pos"] = free_slot(_cheeses, _homes[who])
			GameManager.add_stat(who, "cheeses_stolen")
			_event("home", c["id"], who, c["room"])


## It falls where they stand.
func _drop(cheese: Dictionary, at: Vector3) -> void:
	var who: int = cheese["holder"]
	var pos := at + Vector3(_rng.randf_range(-0.3, 0.3), 0, _rng.randf_range(-0.3, 0.3))
	if House.zone_at(pos) != House.zone_at(at):
		pos = at
	pos.y = 0.0
	cheese["holder"] = 0
	cheese["pos"] = pos
	cheese["room"] = maxi(House.zone_at(pos), 0)
	_event("drop", cheese["id"], who, cheese["room"])


func _on_shoved(_pusher: int, victim: int) -> void:
	if not multiplayer.is_server() or _phase != "play":
		return
	for c in _cheeses:
		if c["holder"] == victim:
			_drop(c, srv_position(victim))
			return


@rpc("any_peer", "call_local", "reliable")
func _rpc_take(id: int) -> void:
	if multiplayer.is_server():
		srv_take(sender(), id)


func srv_take(who: int, id: int) -> String:
	var refusal := "pas maintenant"
	if _phase == "play" and _homes.has(who) and not house.shove.is_down(who):
		refusal = take_refusal(_cheeses, id, who, _homes[who], srv_position(who))
	if refusal != "":
		return refusal
	for c in _cheeses:
		if c["id"] == id:
			var from: int = c["room"]
			c["holder"] = who
			c["room"] = 0
			_event("take", id, who, from)
	return ""


func _srv_count() -> void:
	_phase = "count"
	house.doors.set_allowed(false)
	_points = count_points(_cheeses, _homes)
	var most := 0
	for peer_id in _homes:
		most = maxi(most, _cheeses.filter(func(c): return c["holder"] == 0 and c["room"] == _homes[peer_id]).size())
	_left = count_seconds(most)
	_event("count")


func _snapshot() -> Dictionary:
	return {
		"phase": _phase,
		"left": maxf(_left, 0.0),
		"elapsed": 0.0,
		"cheeses": _cheeses.duplicate(true),
		"homes": _homes.duplicate(),
		"names": names.duplicate(),
		"last": _last.duplicate(),
		"points": _points.duplicate(),
	}


# =======================================================================
# Every peer: the cheeses
# =======================================================================

func carried_by(peer_id: int) -> Dictionary:
	for c in state.get("cheeses", []):
		if c["holder"] == peer_id:
			return c
	return {}


func home() -> int:
	return int(state.get("homes", {}).get(me(), 0))


func lying_in(room: int) -> Array:
	return state["cheeses"].filter(func(c): return c["holder"] == 0 and c["room"] == room)


func _on_state(before: Dictionary) -> void:
	var known := {}
	for c in state["cheeses"]:
		known[c["id"]] = true
		if not _nodes.has(c["id"]):
			_nodes[c["id"]] = _build_cheese(c)
		var node: Node3D = _nodes[c["id"]]
		node.get_node("Pick").process_mode = Node.PROCESS_MODE_INHERIT
		node.get_node("Pick").collision_layer = _player.PICK_LAYER if c["holder"] == 0 else 0
		if c["holder"] == 0:
			node.global_position = c["pos"]
			node.scale = Vector3.ONE
			house.assign_zone(node, c["room"])
	for id in _nodes.keys():
		if not known.has(id):
			_nodes[id].queue_free()
			_nodes.erase(id)
	var last: Dictionary = state["last"]
	if int(last["n"]) != _shown_event:
		var fresh := not before.is_empty()  # not when I just loaded the scene
		_shown_event = int(last["n"])
		if fresh:
			_show_event(last)
	if state["phase"] == "count" and _count_panel == null:
		_build_count()


func _build_cheese(c: Dictionary) -> Node3D:
	var node: Node3D = DecorProps.cheese_wedge(self, c["pos"], int(c["value"]) > 1)
	node.rotation.y = float(int(c["id"]) * 137 % 360) * PI / 180.0
	var body := DecorProps.prop_collision(node, Vector3.ONE * 0.5, Vector3(0, 0.12, 0), "interactable_cheese")
	body.name = "Pick"
	body.set_meta("cheese", c["id"])
	body.collision_mask = 0
	return node


## The carried ones: in the rat's arms, or under my own camera.
func _follow_holders() -> void:
	for c in state["cheeses"]:
		var who: int = c["holder"]
		var node: Node3D = _nodes.get(c["id"])
		if node == null:
			continue
		if who == 0:
			node.visible = house.is_zone_visible(int(c["room"]))
			continue
		if who == me():
			var camera: Camera3D = _player.get_node("Head/Camera3D")
			node.visible = not house.is_third_person()
			node.global_transform = camera.global_transform * Transform3D(Basis(Vector3.UP, 0.7).scaled(Vector3.ONE * 0.8),
				Vector3(0.0, -0.42 + 0.012 * sin(Time.get_ticks_msec() / 130.0), -0.55))
			house.assign_zone(node, maxi(house.local_zone(), 0))
			continue
		var rat: Node3D = house.avatars.avatars.get(who)
		node.visible = rat != null and rat.visible
		if rat:
			node.global_transform = rat.global_transform * Transform3D(Basis(Vector3.UP, 0.4), Vector3(0, 1.0, -0.4))
			house.assign_zone(node, maxi(rat.zone, 0))


# =======================================================================
# Every peer: what just happened
# =======================================================================

## Do I see (so: hear) that place? Sound follows sight in the house.
func _seen(room: int) -> bool:
	return house.is_zone_visible(room)


func _show_event(last: Dictionary) -> void:
	var id := int(last["id"])
	var mine: bool = last["peer"] == me()
	var node: Node3D = _nodes.get(id)
	match last["kind"]:
		"open":
			Juice.banner("LES PORTES S'OUVRENT", UiStyle.GOLD, "[%s] sur la vôtre pour la refermer" % Controls.key_name("interact"), 1.3)
		"delivery":
			_show_delivery(node, id)
		"take":
			if node:
				node.visible = true
			if mine:
				AudioManager.play("juice_pop", 2.0)
				Juice.shake(0.12)
			elif _seen(int(last["room"])):
				AudioManager.play_at("juice_pop", node.global_position, self)
			if not mine and int(last["room"]) == home() and _seen(home()):
				Juice.flash(UiStyle.DANGER, 0.25, 0.4)
				Juice.toast("AU VOLEUR ! %s s'enfuit avec !" % name_of(int(last["peer"])), UiStyle.DANGER, 2.6, "juice_sting")
		"home":
			if mine:
				_streak += 1
				AudioManager.play("juice_chip", 2.0, 1.0 + 0.08 * _streak)
				Juice.banner("DANS LA POCHE !", UiStyle.GOLD, "%d fromage%s ramené%s" % [_streak, "s" if _streak > 1 else "", "s" if _streak > 1 else ""], 0.5, "juice_coin")
				Juice.shake(0.15)
			if node and _seen(int(last["room"])):
				Juice.punch_3d(node, 0.5, 0.4)
				var coins := DecorProps.coin_burst(node, Vector3(0, 0.1, 0), Vector3.UP, 40.0, Vector2(1.5, 2.6), 14, 0.9)
				coins.finished.connect(coins.queue_free)
				coins.restart()
		"drop":
			if mine:
				Juice.toast("Vous avez tout lâché !", UiStyle.DANGER, 2.0, "juice_lose")
			if node and _seen(int(last["room"])):
				AudioManager.play_at("juice_splat", node.global_position, self)
				_bounce(node, 1.1, 0.5)
		"count":
			AudioManager.play("juice_buzzer")


## It falls from the ceiling of the hall.
func _show_delivery(node: Node3D, id: int) -> void:
	var gold := false
	for c in state["cheeses"]:
		if c["id"] == id:
			gold = int(c["value"]) > 1
	if gold:
		Juice.banner("LE GROS FROMAGE !", UiStyle.GOLD, "+%d — au milieu du hall" % GameManager.shown(GOLD), 1.2, "juice_sting")
	else:
		Juice.toast("Livraison dans le hall !", UiStyle.GOLD, 2.2)
	if node and _seen(House.HALL_ZONE):
		AudioManager.play_at("goofy_whistle", node.global_position + Vector3(0, 1.5, 0), self)
		_bounce(node, FALL_FROM, 0.75)
		get_tree().create_timer(0.3).timeout.connect(_thud.bind(node.global_position))


func _thud(at: Vector3) -> void:
	AudioManager.play_at("goofy_thud", at, self)


func _bounce(node: Node3D, from: float, seconds: float) -> void:
	var y := node.global_position.y
	node.global_position.y = y + from
	var tween := node.create_tween()
	tween.tween_property(node, "global_position:y", y, seconds).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)


# =======================================================================
# Every peer: E, the HUD, the count
# =======================================================================

func get_interaction_prompt(target: Node) -> String:
	if not target.is_in_group("interactable_cheese") or state.get("phase") != "play":
		return ""
	var c := _cheese(int(target.get_meta("cheese")))
	if c.is_empty() or c["holder"] != 0 or c["room"] == home():
		return ""
	if not carried_by(me()).is_empty():
		return "Un seul fromage à la fois !"
	return "Appuyez sur E pour %s" % ("prendre LE GROS FROMAGE" if int(c["value"]) > 1 else ("voler ce fromage" if c["room"] != 0 else "prendre ce fromage"))


func _cheese(id: int) -> Dictionary:
	for c in state["cheeses"]:
		if c["id"] == id:
			return c
	return {}


func interact(target: Node) -> void:
	if target.is_in_group("interactable_cheese") and get_interaction_prompt(target).begins_with("Appuyez"):
		_rpc_take.rpc_id(1, int(target.get_meta("cheese")))


func count_over() -> bool:
	return state.get("phase") == "count" and live("left") < VERDICT_SECONDS


func my_final_points() -> Variant:
	return int(state["points"].get(me(), 0)) if count_over() else null


func refresh() -> void:
	if state.is_empty() or clock_label == null:
		return
	_follow_holders()
	var phase: String = state["phase"]
	var carried := carried_by(me())
	match phase:
		"ready":
			set_clock(GAME_SECONDS)
			status_label.text = "Les portes s'ouvrent dans %d..." % ceili(live("left"))
			corner_label.text = "Votre chambre : la %d" % home()
		"play":
			set_clock(live("left"), live("left") < 10.0)
			var inside: bool = house.local_zone() == home()
			corner_label.text = "Chambre %d : %s" % [home(), "%d fromage(s)" % lying_in(home()).size() if _seen(home()) else "? (allez voir)"]
			status_label.text = "Porte ouverte : ils entrent comme ils veulent" if inside and house.doors.is_room_open(home()) else (
				"Porte fermée : vous êtes tranquille... et pauvre" if inside else "Volez, puis rentrez chambre %d" % home())
		"count":
			set_clock(0.0)
			status_label.text = "On compte les fromages"
			corner_label.text = ""
			_refresh_count()
	if phase == "play" and not carried.is_empty():
		say("RAMENEZ-LE CHAMBRE %d !" % home(), "S'ils vous poussent, vous lâchez tout" , UiStyle.GOLD)
	else:
		say("")


## Everybody's cheeses, one more for each at every beat: those who have no
## more stop, the last one going wins.
func _build_count() -> void:
	_count_step = 0
	_count_panel = PanelContainer.new()
	_count_panel.name = "Count"
	_count_panel.set_anchors_preset(Control.PRESET_CENTER)
	_count_panel.offset_left = -120  # my "+3" is on the right
	_count_panel.offset_right = -120
	_count_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_count_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_count_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_count_panel.theme = UiStyle.theme()
	_count_panel.add_theme_stylebox_override("panel", UiStyle.panel_box(UiStyle.GOLD, Color(UiStyle.PANEL, 0.94), 22))
	_count_panel.custom_minimum_size.x = 860
	hud.add_child(_count_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	_count_panel.add_child(box)
	box.add_child(UiStyle.title("INVENTAIRE", UiStyle.GOLD, 38))
	var order: Array = state["homes"].keys()
	order.sort_custom(func(a, b): return state["homes"][a] < state["homes"][b])
	for peer_id in order:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		row.custom_minimum_size.y = 48
		row.add_child(PlayerBadge.make(peer_id, name_of(peer_id), 34))
		var label := UiStyle.body(name_of(peer_id), PlayerColors.of(peer_id).lightened(0.25), 28)
		label.autowrap_mode = TextServer.AUTOWRAP_OFF
		label.custom_minimum_size.x = 230
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		row.add_child(label)
		box.add_child(row)
		_count_rows[peer_id] = row
	Juice.pop_in(_count_panel)


func _refresh_count() -> void:
	if _count_panel == null:
		return
	var most := 0
	for peer_id in _count_rows:
		most = maxi(most, lying_in(int(state["homes"][peer_id])).size())
	var elapsed: float = float(state["left"]) - live("left") - COUNT_INTRO
	var step := clampi(int(floor(elapsed / STEP_SECONDS)) + 1, 0, most) if elapsed >= 0.0 else 0
	while _count_step < step:
		var i := _count_step
		_count_step += 1
		var still := 0
		for peer_id in _count_rows:
			var mine := lying_in(int(state["homes"][peer_id]))
			mine.sort_custom(func(a, b): return a["value"] < b["value"])  # the big one last
			if i >= mine.size():
				continue
			still += 1
			var icon := TextureRect.new()
			icon.texture = CheeseIcon
			icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			icon.custom_minimum_size = Vector2.ONE * (74 if int(mine[i]["value"]) > 1 else 44)
			_count_rows[peer_id].add_child(icon)
			Juice.punch.call_deferred(icon, 0.6)
			if i == mine.size() - 1:
				var total := UiStyle.body("= %d" % GameManager.shown(int(state["points"].get(peer_id, 0))), UiStyle.TEXT, 34)
				total.autowrap_mode = TextServer.AUTOWRAP_OFF
				_count_rows[peer_id].add_child(total)
		AudioManager.play("juice_chip", 0.0, pow(2.0, mini(i, 14) / 12.0))
		Juice.shake(0.03 + 0.02 * i)
		if _count_step == most:
			_crown(still)


## The richest rows, at the end of the count.
func _crown(_still: int) -> void:
	var best := 0
	for peer_id in state["points"]:
		best = maxi(best, int(state["points"][peer_id]))
	for peer_id in _count_rows:
		if best > 0 and int(state["points"].get(peer_id, 0)) == best:
			Juice.punch(_count_rows[peer_id], 0.12)
			_count_rows[peer_id].modulate = Color(1.35, 1.2, 0.7)
			if peer_id == me():
				Juice.confetti(1.0)


## perf_scenes.gd: every door open, everybody carrying a cheese in the hall.
func dev_play_show() -> void:
	house.doors.srv_open(_homes.values())
	_phase = "play"
	_left = 60.0
	for i in 6:
		_add_cheese(1, House.HALL_ZONE, Vector3((i % 3 - 1) * 1.1, 0, i * 1.4 - 4.0))
	for i in _cheeses.size():
		if i % 3 == 0 and i / 3 < players.size() and players[i / 3] != 1:
			_cheeses[i]["holder"] = players[i / 3]
	_player.global_position = Vector3(0, 0, 8.0)
	_player.rotation.y = 0.0
	_event("delivery", _add_cheese(GOLD, House.HALL_ZONE, Vector3.ZERO)["id"])
