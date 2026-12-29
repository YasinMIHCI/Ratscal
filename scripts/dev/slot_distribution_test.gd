extends Node
## Dev-only: the slot machine's lot distribution, with the SERVER's own draw
## function (minigame_slot_machine.gd draw_prize()):
##
##     godot --headless --path . res://scripts/dev/slot_distribution_test.tscn
##
## DRAWS draws (fixed seed: reproducible); checks every lot comes out, each
## frequency is within 5 standard deviations of its weight, the weights add
## up to 1000 and are symmetric (expected value exactly 0), and the measured
## mean is close to 0. Prints RESULT_MARKER with the table, then quits.

const RESULT_MARKER := "SLOT_DISTRIBUTION_RESULT"
const DRAWS := 100000
const SEED := 6767
const Slots := preload("res://scripts/minigame_slot_machine.gd")


func _ready() -> void:
	var problems: Array[String] = []
	var weights: Dictionary = Slots.PRIZE_WEIGHTS
	var total: int = Slots.total_weight()
	if total != 1000:
		problems.append("somme des poids %d au lieu de 1000" % total)
	var expected_value := 0
	for prize in weights:
		expected_value += prize * weights[prize]
		if weights.get(-prize, -1) != weights[prize]:
			problems.append("poids non symetriques pour %+d" % prize)
	if expected_value != 0:
		problems.append("esperance %d/1000 au lieu de 0" % expected_value)

	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var counts := {}
	var sum := 0
	for i in DRAWS:
		var prize: int = Slots.draw_prize(rng)
		counts[prize] = int(counts.get(prize, 0)) + 1
		sum += prize

	var table: Array[String] = []
	for prize in weights:
		var p := float(weights[prize]) / total
		var expected := DRAWS * p
		var sigma := sqrt(DRAWS * p * (1.0 - p))
		var got := int(counts.get(prize, 0))
		table.append("%+d:%d/%d" % [prize, got, roundi(expected)])
		if got == 0:
			problems.append("lot %+d jamais tire" % prize)
		elif absf(got - expected) > 5.0 * sigma:
			problems.append("lot %+d tire %d fois, attendu %.0f +- %.0f" % [prize, got, expected, 5.0 * sigma])
	for prize in counts:
		if not weights.has(prize):
			problems.append("lot inconnu %d" % prize)
	var mean := float(sum) / DRAWS
	if absf(mean) > 0.15:
		problems.append("moyenne %.3f, attendu ~0" % mean)

	var summary := "%d tirages, moyenne %+.3f, %s" % [DRAWS, mean, " ".join(table)]
	if problems.is_empty():
		print("%s: OK %s" % [RESULT_MARKER, summary])
	else:
		print("%s: FAIL %s ; %s" % [RESULT_MARKER, "; ".join(problems), summary])
	get_tree().quit(0 if problems.is_empty() else 1)
