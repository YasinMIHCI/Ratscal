extends RefCounted
## What makes points feel big (2026-12-29, owner: "les mêmes effets à mon
## cerveau que quand je jouais à Balatro"): they fall ONE BY ONE, each a note
## higher than the last, faster and faster; the number heats up, then catches
## fire; the multiplier slams; the total lands like a cannon.
##
## Presentation only. Nothing here adds, removes or multiplies a point: what
## is counted on screen is what GameManager.finish_round() was given, times
## the round's event (RoundEvents.multiplier).
##
## Shared by score_tally.gd (my result, over a mini-game), scoreboard_ui.gd
## and recap_ui.gd.

const UiStyle := preload("res://scripts/ui_style.gd")
const FLAMES := preload("res://assets/shaders/flames.gdshader")

## A major scale, in semitones: the notes the points climb.
const SCALE := [0, 2, 4, 5, 7, 9, 11]
const MAX_STEP := 15  # two octaves: higher is only shrill
## Points -> how hot the number is (0 = cream, 1 = white hot).
const HOT_AT := 8.0


## The pitch of the i-th point of a run (0 = the sound as recorded).
static func step_pitch(i: int) -> float:
	var k := clampi(i, 0, MAX_STEP)
	return pow(2.0, (SCALE[k % SCALE.size()] + 12 * (k / SCALE.size())) / 12.0)


## Seconds between two points of a run of `n`: slower at the start, and the
## whole run never longer than `budget`.
static func step_seconds(i: int, n: int, budget := 1.4) -> float:
	var wanted := 0.0
	for k in n:
		wanted += _raw_step(k)
	return _raw_step(i) * minf(1.0, budget / maxf(wanted, 0.001))


static func _raw_step(i: int) -> float:
	return maxf(0.2 * pow(0.87, i), 0.055)


static func heat(points: int) -> float:
	return clampf(points / HOT_AT, 0.0, 1.0)


static func heat_color(k: float) -> Color:
	var stops := [UiStyle.TEXT, UiStyle.GOLD, Color("ff9a3c"), Color("ff5a3a"), Color("ff3d8a")]
	var at := clampf(k, 0.0, 1.0) * (stops.size() - 1)
	var i := mini(floori(at), stops.size() - 2)
	return stops[i].lerp(stops[i + 1], at - i)


## The number itself: readable in front of its own fire.
static func number_color(k: float) -> Color:
	return UiStyle.GOLD.lerp(Color(1.0, 0.98, 0.9), clampf(k * 1.6, 0.0, 1.0))


## Fire behind `rect` (in its parent's coordinates); add it BEFORE the text.
static func flames(rect: Rect2, power := 0.0) -> ColorRect:
	var f := ColorRect.new()
	f.name = "Flames"
	var mat := ShaderMaterial.new()
	mat.shader = FLAMES
	mat.set_shader_parameter("power", power)
	mat.set_shader_parameter("seed", randf_range(0.0, 50.0))
	mat.set_shader_parameter("cells", Vector2(maxf(rect.size.x / 7.0, 8.0), maxf(rect.size.y / 7.0, 6.0)).floor())
	f.material = mat
	f.position = rect.position
	f.size = rect.size
	f.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return f


static func burn(f: ColorRect, power: float, seconds := 0.35) -> void:
	if f == null or not f.is_inside_tree():
		return
	var mat: ShaderMaterial = f.material
	f.create_tween().tween_method(func(v: float): mat.set_shader_parameter("power", v),
		float(mat.get_shader_parameter("power")), power, seconds).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


# =======================================================================
# True things worth shouting about, next to a player's gain on the
# scoreboard. Static and pure (score_fx_test.gd).
# =======================================================================

## Up to `most` lines for `peer`, best first. `history` = GameManager's (the
## last entry is the round being counted), `row` = its line of
## scoreboard_ui.gd's standings(), `rows` = all of them.
static func facts(history: Array, row: Dictionary, rows: Array, most := 2) -> Array:
	var out: Array = []
	if history.is_empty():
		return out
	var key := str(row["peer"])
	var gained := int(row["gained"])
	var gains: Array = history.map(func(entry): return int(entry["scores"].get(key, 0)))
	if rows.size() > 2 and int(row["old_place"]) == rows.size() and int(row["new_place"]) == 1:
		out.append("REMONTADA")
	if gained > 0 and gains.size() >= 4 and gains.slice(0, -1).all(func(g): return g <= 0):
		out.append("ENFIN !")
	var streak := streak_of(gains)
	if streak >= 3:
		out.append("SÉRIE DE %d" % streak)
	if gained > 0 and rows.size() > 1 and rows.all(func(r): return r == row or int(r["gained"]) < gained):
		out.append("MEILLEUR COUP")
	if gained > 0 and gains.size() >= 3 and gains.slice(0, -1).all(func(g): return g < gained) \
			and gains.slice(0, -1).any(func(g): return g > 0):
		out.append("RECORD PERSO")
	return out.slice(0, most)


## How many of the last rounds in a row brought points.
static func streak_of(gains: Array) -> int:
	var n := 0
	for i in range(gains.size() - 1, -1, -1):
		if int(gains[i]) <= 0:
			break
		n += 1
	return n
