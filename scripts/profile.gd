extends RefCounted
## What this player keeps from one evening to the next (2026-12-29): XP, a
## level, the hats it unlocks and the one they wear. Local
## (user://settings.cfg [profile]); only the chosen hat's id is sent, with the
## name (NetworkManager). Purely cosmetic: a level changes nothing in the
## games.
##
## XP comes at the end of a match (recap_ui.gd, once): xp_for_match(). Losing
## still pays: about 250 for a full 10-round match.

const SECTION := "profile"
## XP needed for level 1, 2, 3...
const LEVELS := [0, 200, 500, 900, 1400, 2000, 2700, 3500, 4400, 5400]
## [id, label, level that unlocks it]. Built in rat_outfit.gd (build_hat).
const HATS := [
	["", "Tête nue", 1],
	["casquette", "Casquette de livreur", 1],
	["melon", "Chapeau melon", 1],
	["fete", "Chapeau de fête", 2],
	["cowboy", "Chapeau de cow-boy", 3],
	["chef", "Toque de chef", 4],
	["cone", "Cône de chantier", 5],
	["fromage", "Part de fromage", 6],
	["telephone", "Téléphone rouge", 7],
	["haut_forme", "Haut-de-forme", 8],
	["aureole", "Auréole", 9],
	["couronne", "Couronne du casino", 10],
]

static var path := "user://settings.cfg"
## Headless (dev tests) nothing is saved, unless a test points `path` to its
## own file and sets this.
static var persistent := DisplayServer.get_name() != "headless"
static var _data := {}


static func _load() -> Dictionary:
	if not _data.is_empty():
		return _data
	_data = {"xp": 0, "hat": "", "matches": 0, "wins": 0, "last_match": 0}
	var cfg := ConfigFile.new()
	if persistent and cfg.load(path) == OK:
		for key in _data:
			_data[key] = cfg.get_value(SECTION, key, _data[key])
	_data["xp"] = maxi(int(_data["xp"]), 0)
	if not is_unlocked(str(_data["hat"])):
		_data["hat"] = ""
	return _data


## The next read comes from the file. (Not "reload": that name is the
## engine's own Script.reload(), which resets every static variable.)
static func read_again() -> void:
	_data = {}


static func _save() -> void:
	if not persistent:
		return
	var cfg := ConfigFile.new()
	cfg.load(path)  # keep the other sections
	for key in _data:
		cfg.set_value(SECTION, key, _data[key])
	cfg.save(path)


static func xp() -> int:
	return int(_load()["xp"])


static func matches() -> int:
	return int(_load()["matches"])


static func wins() -> int:
	return int(_load()["wins"])


static func hat() -> String:
	return str(_load()["hat"])


static func set_hat(id: String) -> void:
	if is_unlocked(id):
		_load()["hat"] = id
		_save()


## 1..LEVELS.size().
static func level_for(amount: int) -> int:
	var level := 1
	for i in LEVELS.size():
		if amount >= LEVELS[i]:
			level = i + 1
	return level


static func level() -> int:
	return level_for(xp())


## 0..1 toward the next level (1 at the last one).
static func progress(amount: int) -> float:
	var at := level_for(amount)
	if at >= LEVELS.size():
		return 1.0
	return float(amount - LEVELS[at - 1]) / float(LEVELS[at] - LEVELS[at - 1])


static func hat_row(id: String) -> Array:
	for row in HATS:
		if row[0] == id:
			return row
	return []


static func is_unlocked(id: String) -> bool:
	var row := hat_row(id)
	return not row.is_empty() and level_for(int(_load()["xp"])) >= int(row[2])


## A hat id fit to be shown for anyone ("" for something unknown).
static func clean_hat(id: String) -> String:
	return id if not hat_row(id).is_empty() else ""


## `rank` 1 = first.
static func xp_for_match(rounds: int, rank: int, players: int, points: int) -> int:
	if rounds <= 0:
		return 0
	return rounds * 15 + maxi(players - rank, 0) * 10 + (50 if rank == 1 and players > 1 else 0) + clampi(points, 0, 60) * 2


## Adds a match's XP. Returns {"gain", "from", "to", "level_from", "level_to",
## "unlocked": [hat rows]}.
## A match (`match_id`, GameManager's; 0 = not checked) only counts once:
## {} the second time — someone who leaves the results and joins again.
static func add_match(rounds: int, rank: int, players: int, points: int, match_id := 0) -> Dictionary:
	var data := _load()
	if rounds <= 0 or (match_id != 0 and int(data.get("last_match", 0)) == match_id):
		return {}
	data["last_match"] = match_id
	var from := int(data["xp"])
	var gain := xp_for_match(rounds, rank, players, points)
	data["xp"] = from + gain
	data["matches"] = int(data["matches"]) + 1
	if rank == 1 and players > 1:
		data["wins"] = int(data["wins"]) + 1
	_save()
	var a := level_for(from)
	var b := level_for(from + gain)
	return {"gain": gain, "from": from, "to": from + gain, "level_from": a, "level_to": b,
		"unlocked": HATS.filter(func(row): return row[2] > a and row[2] <= b)}
