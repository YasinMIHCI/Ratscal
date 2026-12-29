extends Node
## The rhythm every mini-game shares (2026-12-29): a start, a last stretch, an
## end and MY result — so each one opens, tightens and pays off the same way.
## A mini-game adds one after its HUD:
##
##     RoundJuice.attach(self, {
##         "seconds_left": live_seconds_left,          # () -> float
##         "clock": _clock_label,                       # jumps on each last second
##         "my_points": func(): return state["points"].get(me, 0) if verdict_reached() else null,
##         "reason": func(): return "le plus proche",   # under the "+3" (optional)
##     })
##
##   - start: once the black has gone, "C'EST PARTI !" and the game's goal in
##     one line (GameManager.MINIGAME_GOALS) — or the round's event
##     (round_events.gd), which is the news then;
##   - the last FINAL_SECONDS: the clock jumps, the edges of the screen beat
##     red (Juice.beat) with a heartbeat, faster and louder at the end;
##   - 0:00: "TEMPS ÉCOULÉ !" and the buzzer (`time_up`: "" = not in this game);
##   - `my_points` stops being null: Juice.points(), once, multiplied like the
##     server multiplies it (GameManager.round_multiplier()).
##
## Local, cosmetic; nothing networked, nothing decided here.

const UiStyle := preload("res://scripts/ui_style.gd")
const RoundEvents := preload("res://scripts/round_events.gd")
const FINAL_SECONDS := 10
const START_DELAY := 0.25

var seconds_left: Callable
var clock: Control
var my_points: Callable  # () -> int, or null while not known
var reason: Callable
var best := 0  # this many points or more: the big fanfare (0 = never)
## () -> bool: the answers are being revealed (a drum roll, until my result).
var reveal: Callable
var skip_zero := false  # a 0 isn't worth a big "0" here (the game says it)
var time_up := "TEMPS ÉCOULÉ !"
var goal := true

## What happened (tests).
var started := false
var ended := false
var result: Variant = null

var _rolled := false
var _wait := START_DELAY
var _last_second := -1


static func attach(game: Node, options: Dictionary) -> Node:
	var node := Node.new()
	node.name = "RoundJuice"
	node.set_script(load("res://scripts/round_juice.gd"))  # before add_child (CLAUDE.md §5)
	for key in options:
		node.set(key, options[key])
	game.add_child(node)
	return node


func _exit_tree() -> void:
	Juice.set_tension(0.0)


func _process(delta: float) -> void:
	if not started:
		if Transition.is_busy():
			return
		_wait -= delta
		if _wait <= 0.0:
			_start()
	if seconds_left.is_valid() and not ended:
		_update_clock(seconds_left.call())
	# With a reveal: not before it (some games' verdict_reached() only looks at
	# the time since the last state: a "0" popped 4 s after the START and the
	# real "+3" never came, found on screenshots 2026-12-29).
	if result == null and my_points.is_valid() and (not reveal.is_valid() or reveal.call()):
		var got: Variant = my_points.call()
		if got != null:
			result = int(got) * GameManager.round_multiplier()
			Juice.set_tension(0.0)
			if _rolled:
				AudioManager.play("juice_cymbal", -4.0)
			if int(got) != 0 or not skip_zero:
				show_points(int(got), reason.call() if reason.is_valid() else "", best > 0 and int(got) >= best)
		elif not _rolled and reveal.is_valid():
			_rolled = true
			AudioManager.play("juice_drumroll", -4.0)


## What I just scored, as the scoreboard will count it (the "double" event).
static func show_points(n: int, text := "", big := false) -> void:
	var factor: int = GameManager.round_multiplier()
	if factor > 1 and n != 0:
		text = (text + " — " if text != "" else "") + "POINTS DOUBLÉS"
	Juice.points(n * factor, text, big, factor)


func _start() -> void:
	started = true
	var event: String = GameManager.state.get("event", "")
	if event != "":
		Juice.banner(RoundEvents.title(event), UiStyle.TEAL, RoundEvents.text(event), 2.2, "juice_sting")
	elif goal:
		Juice.banner("C'EST PARTI !", UiStyle.GOLD, GameManager.game_goal(GameManager.state.get("current_game_id", "")), 1.5)


func _update_clock(left: float) -> void:
	var shown := ceili(left)
	if left <= 0.0:
		if _last_second > 0:
			ended = true
			Juice.set_tension(0.0)
			if time_up != "":
				Juice.banner(time_up, UiStyle.DANGER, "", 0.8, "juice_buzzer")
				Juice.shake(0.35)
		return
	if shown == _last_second:
		return
	_last_second = shown
	if shown > FINAL_SECONDS:
		Juice.set_tension(0.0)
		return
	var k := 1.0 - (shown - 1) / float(FINAL_SECONDS)
	Juice.set_tension(0.35 + 0.65 * k)
	Juice.beat()
	Juice.punch(clock, 0.12 + 0.25 * k)
	AudioManager.play("juice_heartbeat", lerpf(-10.0, 0.0, k), 1.0 + 0.12 * k)
