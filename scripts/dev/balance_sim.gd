extends Node
## Dev-only: the balance audit's simulations (docs/PROMPT_AUDIT_EQUILIBRAGE.md),
## headless, ~1-2 min — NOT in check_project.sh (too slow):
##
##     godot --headless --path . res://scripts/dev/balance_sim.tscn
##
## Reuses the SERVER's own scoring code, unchanged:
##   Game_A  minigame_two_buttons.gd _draw_pairs() + _resolve_pair() (instance
##           methods with no state: called on a script instance never added
##           to the tree)
##   Game_B  minigame_slot_machine.gd draw_prize() (variants: the same
##           algorithm on another weight table, checked identical on the
##           real table)
##   Game_C  minigame_pair_impair.gd compute_points()
##   Game_D  minigame_radio.gd draw_rooms() + compute_points()
##   Game_E  minigame_roulette.gd new_game() / shoot() / compute_points()
##   Game_F  minigame_clown.gd draw_looks() + compute_points()
##   Game_G  minigame_pair.gd compute_points()
##   Game_H  minigame_middle.gd compute_points()
##   Game_I/J minigame_vote.gd compute_points()
## What players DO is modelled (profiles below): the social part — who you
## call, who you believe — can't be simulated, only approximated by a
## "social skill" (the chance to get a guess right) and by coalitions.
## Every assumption is in PROFILES / the per-game behaviour functions.
##
## Writes user://balance_report.json (read by the report) and prints the
## main tables.

const TwoButtons := preload("res://scripts/minigame_two_buttons.gd")
const Slot := preload("res://scripts/minigame_slot_machine.gd")
const PairImpair := preload("res://scripts/minigame_pair_impair.gd")
const Radio := preload("res://scripts/minigame_radio.gd")
const Roulette := preload("res://scripts/minigame_roulette.gd")
const Clown := preload("res://scripts/minigame_clown.gd")
const PairGame := preload("res://scripts/minigame_pair.gd")
const Middle := preload("res://scripts/minigame_middle.gd")
const Vote := preload("res://scripts/minigame_vote.gd")

const GAMES := ["Game_A", "Game_B", "Game_C", "Game_D", "Game_E", "Game_F", "Game_G", "Game_H", "Game_I", "Game_J"]
const TOTAL_ROUNDS := 10  # GameManager.TOTAL_ROUNDS
const PLAYER_COUNTS := [2, 3, 4, 5, 6, 8]
const ROUNDS_PER_GAME := 4000  # per player count, per game
const MATCHES := 2500  # full matches per player count, per variant
const STRATEGY_ROUNDS := 4000
## Slot machine: one draw = SPIN 2 s + RESULT 1 s (or 2.5 s on ±67); 45 s,
## a draw started before 0:00 counts -> draws at 0, 3, ..., 42 s.
const SLOT_MAX_DRAWS := 15

## Profiles (the prompt's): what a player does in each game.
##   random      : no plan, no skill (guesses, coin flips)
##   passive     : AFK, does nothing (no answer, no vote, no draw)
##   prudent     : avoids risk, average social skill
##   compulsive  : takes every risk, average social skill
const PROFILES := ["random", "passive", "prudent", "compulsive"]
const SKILL := {"random": 0.2, "passive": 0.0, "prudent": 0.5, "compulsive": 0.5}
## Full matches: who plays (passive = 10 %).
const MATCH_MIX := ["random", "random", "random", "prudent", "prudent", "prudent", "compulsive", "compulsive", "compulsive", "passive"]

## Variants simulated for the proposals (the code is NOT changed).
##   slot_weights : the machine's table; two_buttons_div: payoffs divided;
##   slot_draws_max: fewer seconds; tb_absent_fix: an absent player gets 0
##   and their partner +3 (instead of "absent = betray").
## Since the audit's decisions (2026-10-17) the code itself is the retained
## version: "retenu" = the game as it is. The numbers of the earlier
## versions are in docs/AUDIT_EQUILIBRAGE.md.
var VARIANTS := {
	"retenu": {},
}

var rng := RandomNumberGenerator.new()
var _tb: Node  # a minigame_two_buttons.gd instance (never in the tree)
var report := {}


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var t0 := Time.get_ticks_msec()
	rng.seed = 2026
	seed(2026)  # _draw_pairs uses Array.shuffle / randi (the global RNG)
	_tb = TwoButtons.new()
	_check_slot_draw()

	report["meta"] = {"rounds_per_game": ROUNDS_PER_GAME, "matches": MATCHES, "player_counts": PLAYER_COUNTS,
		"profiles": PROFILES, "skill": SKILL, "match_mix": MATCH_MIX, "slot_max_draws": SLOT_MAX_DRAWS}
	report["per_game"] = _per_game_stats()
	report["strategies"] = _strategy_tables()
	report["matches"] = {}
	for variant in VARIANTS:
		report["matches"][variant] = _match_stats(VARIANTS[variant])
	report["leaver"] = _leaver_stats()
	report["slot_tables"] = {}
	for variant in VARIANTS:
		var w: Dictionary = VARIANTS[variant].get("slot_weights", Slot.PRIZE_WEIGHTS)
		report["slot_tables"][variant] = {"weights": w, "draw_sd": _table_sd(w)}
	report["elapsed_s"] = (Time.get_ticks_msec() - t0) / 1000.0

	var f := FileAccess.open("user://balance_report.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(report, "\t"))
	f.close()
	_print_summary()
	print("BALANCE_SIM_RESULT: OK %.0f s -> %s" % [report["elapsed_s"], ProjectSettings.globalize_path("user://balance_report.json")])
	_tb.free()
	get_tree().quit()


# =======================================================================
# One round of each game: players [ids], profiles {id: profile},
# variant {} -> {id: points}
# =======================================================================

func play_round(game: String, ids: Array, prof: Dictionary, variant: Dictionary) -> Dictionary:
	match game:
		"Game_A": return _two_buttons(ids, prof, variant)
		"Game_B": return _slot(ids, prof, variant)
		"Game_C": return _pair_impair(ids, prof)
		"Game_D": return _radio(ids, prof)
		"Game_E": return _roulette(ids, prof)
		"Game_F": return _clown(ids, prof)
		"Game_G": return _pair(ids, prof)
		"Game_H": return _middle(ids, prof)
		"Game_I": return _vote(ids, prof, false)
		"Game_J": return _vote(ids, prof, true)
	return {}


## Two buttons: 6 manches, the server's pairing and payoff. Choices:
## random 50/50; passive = no choice = betray; prudent = cooperate;
## compulsive = betray; "tit_for_tat" = cooperate first, then copy what the
## last partner did to me; "always_coop" / "always_betray".
func _two_buttons(ids: Array, prof: Dictionary, variant: Dictionary) -> Dictionary:
	var acc := {}
	var last_seen := {}  # id -> what my last partner played
	for id in ids:
		acc[id] = 0.0
	var prev_pairs: Array = []
	var prev_bench := -1
	for manche in TwoButtons.TURN_COUNT:
		var d: Dictionary = _tb._draw_pairs(ids, prev_pairs, prev_bench)
		prev_pairs = d["pairs"]
		prev_bench = d["benched"]
		for pair in d["pairs"]:
			var a: int = pair[0]
			var b: int = pair[1]
			var ca := _tb_choice(prof[a], last_seen.get(a, ""))
			var cb := _tb_choice(prof[b], last_seen.get(b, ""))
			var r: Array = _tb._resolve_pair(ca, cb)
			if variant.get("tb_absent_fix", false) and (prof[a] == "passive" or prof[b] == "passive"):
				r = [0 if prof[a] == "passive" else 3, 0 if prof[b] == "passive" else 3]
			acc[a] += r[0]
			acc[b] += r[1]
			last_seen[a] = cb
			last_seen[b] = ca
	var div: float = variant.get("two_buttons_div", 1.0)
	for id in acc:
		acc[id] = roundi(acc[id] / div)
	return acc


func _tb_choice(profile: String, partner_last: String) -> String:
	match profile:
		"random": return TwoButtons.CHOICE_COOPERATE if rng.randf() < 0.5 else TwoButtons.CHOICE_BETRAY
		"passive": return TwoButtons.CHOICE_ABSENT
		"compulsive", "always_betray": return TwoButtons.CHOICE_BETRAY
		"prudent", "always_coop": return TwoButtons.CHOICE_COOPERATE
		"tit_for_tat": return TwoButtons.CHOICE_COOPERATE if partner_last != TwoButtons.CHOICE_BETRAY else TwoButtons.CHOICE_BETRAY
	return TwoButtons.CHOICE_BETRAY


## Slot machine: number of draws per profile (random: 0..15, passive 0,
## prudent 3, compulsive 15; "draws_N" for the strategy table).
func _slot(ids: Array, prof: Dictionary, variant: Dictionary) -> Dictionary:
	var weights: Dictionary = variant.get("slot_weights", Slot.PRIZE_WEIGHTS)
	var max_draws: int = variant.get("slot_draws_max", SLOT_MAX_DRAWS)
	var out := {}
	for id in ids:
		var n := 0
		match prof[id]:
			"random": n = rng.randi_range(0, max_draws)
			"prudent": n = 3
			"compulsive": n = max_draws
			_:
				if str(prof[id]).begins_with("draws_"):
					n = mini(int(str(prof[id]).get_slice("_", 1)), max_draws)
		var total := 0
		for k in n:
			total = _draw(weights)  # only the last draw counts
		out[id] = total
	return out


## The server's draw_prize() algorithm, on any table (identical on the
## real one: _check_slot_draw()).
func _draw(weights: Dictionary) -> int:
	if weights == Slot.PRIZE_WEIGHTS:
		return Slot.draw_prize(rng)
	var total := 0
	for w in weights.values():
		total += w
	var roll := rng.randi_range(0, total - 1)
	for prize in weights:
		roll -= weights[prize]
		if roll < 0:
			return prize
	return 0


## Pair ou impair: open with a probability per profile (random 0.5,
## passive / prudent 0, compulsive 1; "open_P"); "coalition" players
## coordinate by phone: they open together only if they're an even number.
func _pair_impair(ids: Array, prof: Dictionary) -> Dictionary:
	var rooms := {}
	var open: Array = []
	var coalition: Array = ids.filter(func(id): return prof[id] == "coalition")
	for id in ids:
		rooms[id] = id + 1
		var p := 0.0
		match prof[id]:
			"random": p = 0.5
			"compulsive": p = 1.0
			"coalition": p = 1.0 if coalition.size() % 2 == 0 else 0.0
			_:
				if str(prof[id]).begins_with("open_"):
					p = float(str(prof[id]).get_slice("_", 1))
		if rng.randf() < p:
			open.append(id + 1)
	return PairImpair.compute_points(open, rooms)


## La radio: everyone guesses who is behind every other room; with the
## profile's skill the guess is right, else a random other player.
func _radio(ids: Array, prof: Dictionary) -> Dictionary:
	var lobby := {}
	for id in ids:
		lobby[id] = id + 1
	var secret := Radio.draw_rooms(lobby, rng)
	var owner := {}
	for id in secret:
		owner[secret[id]] = id
	var answers := {}
	for id in ids:
		var skill := _skill(prof[id])
		if prof[id] == "passive":
			continue
		var mine := {}
		for room in owner:
			if room == secret[id]:
				continue
			var others: Array = ids.filter(func(o): return o != id)
			mine[room] = owner[room] if rng.randf() < skill else others[rng.randi_range(0, others.size() - 1)]
		answers[id] = mine
	return Radio.compute_points(secret, answers)


## La roulette russe: the holder's choice per profile: passive = the 10 s
## run out (on themselves); random = 50/50 themselves / someone at random;
## prudent = always someone else; compulsive = always themselves.
func _roulette(ids: Array, prof: Dictionary) -> Dictionary:
	var g := Roulette.new_game(ids, rng)
	var guard := 0
	while g["alive"].size() > 1 and guard < 500:
		guard += 1
		var holder: int = g["holder"]
		var others: Array = g["alive"].filter(func(o): return o != holder)
		var target := holder
		match prof[holder]:
			"random": target = holder if rng.randf() < 0.5 else others[rng.randi_range(0, others.size() - 1)]
			"prudent", "shoot_others": target = others[rng.randi_range(0, others.size() - 1)]
		g = Roulette.shoot(g, holder, target, rng)["game"]
	return Roulette.compute_points(g, ids)


## Le clown: with the profile's skill you name the odd one, else a random
## player (yourself included); passive: no answer.
func _clown(ids: Array, prof: Dictionary) -> Dictionary:
	var d := Clown.draw_looks(ids, rng)
	var answers := {}
	for id in ids:
		if prof[id] == "passive":
			continue
		answers[id] = d["odd"] if rng.randf() < _skill(prof[id]) else ids[rng.randi_range(0, ids.size() - 1)]
	return Clown.compute_points(answers, d["odd"], ids)


## On fait la paire: prudent / compulsive / "coordinate" players agree by
## phone in pairs (mutual choices); random: someone at random; passive:
## nobody; "traitor": promised, then picks someone else at random.
func _pair(ids: Array, prof: Dictionary) -> Dictionary:
	var choices := {}
	var coord: Array = ids.filter(func(id): return prof[id] in ["prudent", "compulsive", "coordinate", "traitor"])
	coord.shuffle()
	var i := 0
	while i + 1 < coord.size():
		choices[coord[i]] = coord[i + 1]
		choices[coord[i + 1]] = coord[i]
		i += 2
	for id in ids:
		var others: Array = ids.filter(func(o): return o != id)
		if prof[id] == "random" or (not choices.has(id) and prof[id] != "passive"):
			choices[id] = others[rng.randi_range(0, others.size() - 1)]
		elif prof[id] == "traitor" and others.size() > 1:
			var partner: int = choices[id]
			var rest: Array = others.filter(func(o): return o != partner)
			choices[id] = rest[rng.randi_range(0, rest.size() - 1)]
		elif prof[id] == "passive":
			choices.erase(id)
	return PairGame.compute_points(choices, ids)


## Le nombre du milieu: random 0..100; prudent 50 ± 10 (the expected
## average); compulsive 0 or 1000; passive: nothing; "number_X": X;
## "coalition": all the coalition gives the same number (50).
func _middle(ids: Array, prof: Dictionary) -> Dictionary:
	var numbers := {}
	for id in ids:
		match prof[id]:
			"random": numbers[id] = float(rng.randi_range(0, 100))
			"prudent": numbers[id] = roundf(50.0 + rng.randfn(0.0, 10.0))
			"compulsive": numbers[id] = 0.0 if rng.randf() < 0.5 else 1000.0
			"coalition": numbers[id] = 50.0
			"passive": pass
			_:
				if str(prof[id]).begins_with("number_"):
					numbers[id] = float(str(prof[id]).get_slice("_", 1))
	return Middle.compute_points(numbers, ids)


## Le vote: everyone votes for someone at random (no information), passive
## doesn't vote; "coalition" players all vote for the same target (the
## first non-coalition player; benevolent: one of their own).
func _vote(ids: Array, prof: Dictionary, malicious: bool) -> Dictionary:
	var votes := {}
	var coalition: Array = ids.filter(func(id): return prof[id] == "coalition")
	var outsiders: Array = ids.filter(func(id): return prof[id] != "coalition")
	for id in ids:
		var others: Array = ids.filter(func(o): return o != id)
		match prof[id]:
			"passive": pass
			"coalition":
				if malicious and not outsiders.is_empty():
					votes[id] = outsiders[0]
				elif not malicious:
					var mates: Array = coalition.filter(func(o): return o != id)
					votes[id] = mates[0] if not mates.is_empty() else others[0]
			_: votes[id] = others[rng.randi_range(0, others.size() - 1)]
	return Vote.compute_points(votes, ids, malicious)


func _skill(profile: String) -> float:
	if profile.begins_with("skill_"):
		return float(profile.get_slice("_", 1))
	return SKILL.get(profile, 0.2)


# =======================================================================
# 1. Per game: distribution of the points per player and round
# =======================================================================

func _per_game_stats() -> Dictionary:
	var out := {}
	for game in GAMES:
		out[game] = {}
		for n in PLAYER_COUNTS:
			var vals := PackedFloat32Array()
			var winners_pts := PackedFloat32Array()
			var ids: Array = range(n)
			for k in ROUNDS_PER_GAME:
				var prof := {}
				for id in ids:
					prof[id] = MATCH_MIX[rng.randi_range(0, MATCH_MIX.size() - 1)]
				var pts := play_round(game, ids, prof, {})
				var best := -INF
				for id in ids:
					vals.append(float(pts.get(id, 0)))
					best = maxf(best, float(pts.get(id, 0)))
				winners_pts.append(best)
			out[game][str(n)] = _describe(vals)
			out[game][str(n)]["round_best_mean"] = _mean(winners_pts)
			out[game][str(n)]["histogram"] = _histogram(vals)
	return out


# =======================================================================
# 2. Strategies: one player with strategy S against a field of "random"
#    players (and a field of the match mix), n = 4 and 8.
# =======================================================================

const STRATEGIES := {
	"Game_A": ["always_coop", "always_betray", "tit_for_tat", "random", "passive"],
	"Game_B": ["draws_0", "draws_3", "draws_8", "draws_15"],
	"Game_C": ["open_0", "open_0.25", "open_0.5", "open_0.75", "open_1"],
	"Game_D": ["passive", "skill_0", "skill_0.5", "skill_1"],
	"Game_E": ["passive", "random", "shoot_others", "compulsive"],
	"Game_F": ["passive", "skill_0", "skill_0.5", "skill_1"],
	"Game_G": ["passive", "random", "coordinate", "traitor"],
	"Game_H": ["passive", "number_50", "number_0", "number_1000", "random"],
	"Game_I": ["passive", "random"],
	"Game_J": ["passive", "random"],
}


func _strategy_tables() -> Dictionary:
	var out := {}
	for game in STRATEGIES:
		out[game] = {}
		for field in ["random", "mix"]:
			for n in [4, 8]:
				var key := "%s_%d" % [field, n]
				out[game][key] = {}
				for strat in STRATEGIES[game]:
					var vals := PackedFloat32Array()
					var ids: Array = range(n)
					for k in STRATEGY_ROUNDS:
						var prof := {}
						for id in ids:
							prof[id] = "random" if field == "random" else MATCH_MIX[rng.randi_range(0, MATCH_MIX.size() - 1)]
						prof[0] = strat
						# "coordinate" / "traitor" need a partner who coordinates.
						if strat in ["coordinate", "traitor"]:
							prof[1] = "coordinate"
						vals.append(float(play_round(game, ids, prof, {}).get(0, 0)))
					out[game][key][strat] = {"mean": _mean(vals), "sd": _sd(vals)}
		# Coalitions (Pair ou impair, Le nombre du milieu, votes): half of 8.
		if game in ["Game_C", "Game_H", "Game_I", "Game_J"]:
			var vals_in := PackedFloat32Array()
			var vals_out := PackedFloat32Array()
			var ids8: Array = range(8)
			for k in STRATEGY_ROUNDS:
				var prof := {}
				for id in ids8:
					prof[id] = "coalition" if id < 4 else "random"
				var pts := play_round(game, ids8, prof, {})
				for id in ids8:
					(vals_in if id < 4 else vals_out).append(float(pts.get(id, 0)))
			out[game]["coalition_4_of_8"] = {"members": _mean(vals_in), "others": _mean(vals_out)}
	return out


# =======================================================================
# 3. Full matches: 10 rounds, the shuffle bag, the match mix of profiles.
# =======================================================================

func _match_stats(variant: Dictionary) -> Dictionary:
	var out := {}
	for n in PLAYER_COUNTS:
		var ids: Array = range(n)
		var finals: Array = []  # per match: {id: final}
		var contrib: Array = []  # per match: {game: {id: pts}}
		var round_ranks: Array = []  # [game, {id: rank in that round}, {id: final rank}]
		var overturn := {}  # game of the last round -> [overturned, counted]
		var by_index := {}
		var by_profile := {}
		var game_round_pts := {}
		for game in GAMES:
			overturn[game] = [0, 0]
		for m in MATCHES:
			var prof := {}
			for id in ids:
				prof[id] = MATCH_MIX[rng.randi_range(0, MATCH_MIX.size() - 1)]
			var bag: Array = []
			var total := {}
			var per_game := {}
			var rounds: Array = []
			for id in ids:
				total[id] = 0
			var leader_before_last := -1
			for r in TOTAL_ROUNDS:
				if bag.is_empty():
					bag = GAMES.duplicate()
					bag.shuffle()
				var game: String = bag.pop_back()
				if r == TOTAL_ROUNDS - 1:
					leader_before_last = _unique_leader(total)
				var pts := play_round(game, ids, prof, variant)
				rounds.append([game, pts])
				if not per_game.has(game):
					per_game[game] = {}
				for id in ids:
					var p := int(pts.get(id, 0))
					total[id] += p
					per_game[game][id] = int(per_game[game].get(id, 0)) + p
				if r == TOTAL_ROUNDS - 1 and leader_before_last != -1:
					overturn[game][1] += 1
					if not _unique_leader(total) == leader_before_last:
						overturn[game][0] += 1
			finals.append(total)
			contrib.append(per_game)
			var final_rank := _ranks(total)
			for rd in rounds:
				round_ranks.append([rd[0], _ranks(rd[1]), final_rank])
			for id in ids:
				by_index[id] = by_index.get(id, 0.0) + total[id]
				var pr: String = prof[id]
				if not by_profile.has(pr):
					by_profile[pr] = [0.0, 0, 0]
				by_profile[pr][0] += total[id]
				by_profile[pr][1] += 1
				if final_rank[id] == 1:
					by_profile[pr][2] += 1
		out[str(n)] = {
			"variance_share": _variance_share(ids, finals, contrib),
			"rank_correlation": _rank_correlation(round_ranks),
			"overturn": _overturn_table(overturn),
			"final": _describe(_flatten(finals, ids)),
			"mean_by_join_order": _per_index(by_index, MATCHES),
			"by_profile": _by_profile(by_profile),
		}
	return out


## A player (index 0) leaves after LEAVE_AFTER rounds: their points stay
## (GameManager keeps the score of someone who left), the others play on
## with one player fewer. How often does the leaver still win, and where do
## they end up?
const LEAVE_AFTER := 5


func _leaver_stats() -> Dictionary:
	var out := {}
	for n in [3, 4, 8]:
		var wins := 0
		var rank_sum := 0.0
		var stay_wins := 0
		for m in MATCHES:
			var ids: Array = range(n)
			var prof := {}
			for id in ids:
				prof[id] = MATCH_MIX[rng.randi_range(0, MATCH_MIX.size() - 1)]
			var bag: Array = []
			var total := {}
			for id in ids:
				total[id] = 0
			for r in TOTAL_ROUNDS:
				if bag.is_empty():
					bag = GAMES.duplicate()
					bag.shuffle()
				var game: String = bag.pop_back()
				var playing: Array = ids if r < LEAVE_AFTER else ids.filter(func(i): return i != 0)
				var pts := play_round(game, playing, prof, {})
				for id in playing:
					total[id] += int(pts.get(id, 0))
			var ranks := _ranks(total)
			if ranks[0] == 1:
				wins += 1
			if ranks[1] == 1:
				stay_wins += 1
			rank_sum += ranks[0]
		out[str(n)] = {"leaver_win_rate": float(wins) / MATCHES, "stayer_win_rate": float(stay_wins) / MATCHES,
			"leaver_mean_rank": rank_sum / MATCHES, "fair_win_rate": 1.0 / n}
	return out


## Within each match (the ranking is relative): the share of the final
## score's variance each game explains, cov(game, final) / var(final).
func _variance_share(ids: Array, finals: Array, contrib: Array) -> Dictionary:
	var cov := {}
	var var_f := 0.0
	for g in GAMES:
		cov[g] = 0.0
	for m in finals.size():
		var mean_f := 0.0
		for id in ids:
			mean_f += finals[m][id]
		mean_f /= ids.size()
		var game_means := {}
		for g in GAMES:
			var s := 0.0
			for id in ids:
				s += contrib[m].get(g, {}).get(id, 0)
			game_means[g] = s / ids.size()
		for id in ids:
			var df: float = finals[m][id] - mean_f
			var_f += df * df
			for g in GAMES:
				cov[g] += (float(contrib[m].get(g, {}).get(id, 0)) - game_means[g]) * df
	var out := {}
	for g in GAMES:
		out[g] = cov[g] / var_f if var_f > 0.0 else 0.0
	return out


## Spearman-like: mean correlation between a round's ranks and the final
## ranks, per game.
func _rank_correlation(round_ranks: Array) -> Dictionary:
	var sums := {}
	var counts := {}
	for rr in round_ranks:
		var g: String = rr[0]
		var a: Dictionary = rr[1]
		var b: Dictionary = rr[2]
		var c := _corr(a, b)
		if is_nan(c):
			continue
		sums[g] = sums.get(g, 0.0) + c
		counts[g] = counts.get(g, 0) + 1
	var out := {}
	for g in sums:
		out[g] = sums[g] / counts[g]
	return out


func _overturn_table(overturn: Dictionary) -> Dictionary:
	var out := {}
	var total := [0, 0]
	for g in overturn:
		out[g] = float(overturn[g][0]) / overturn[g][1] if overturn[g][1] > 0 else 0.0
		total[0] += overturn[g][0]
		total[1] += overturn[g][1]
	out["toutes"] = float(total[0]) / total[1] if total[1] > 0 else 0.0
	return out


# =======================================================================
# Helpers
# =======================================================================

func _check_slot_draw() -> void:
	# Our _draw() on another table = draw_prize()'s algorithm: same results
	# on the real table from the same seed.
	var a := RandomNumberGenerator.new()
	var b := RandomNumberGenerator.new()
	a.seed = 7
	b.seed = 7
	var copy: Dictionary = Slot.PRIZE_WEIGHTS.duplicate()
	for i in 2000:
		var real := Slot.draw_prize(a)
		var total := 0
		for w in copy.values():
			total += w
		var roll := b.randi_range(0, total - 1)
		var ours := 0
		for prize in copy:
			roll -= copy[prize]
			if roll < 0:
				ours = prize
				break
		assert(real == ours)
	report["slot_draw_check"] = "identique a draw_prize() sur 2000 tirages"


func _no67(w: Dictionary) -> Dictionary:
	var out := w.duplicate()
	out[0] = int(out.get(0, 0)) + int(out.get(67, 0)) + int(out.get(-67, 0))
	out.erase(67)
	out.erase(-67)
	return out


## The proposal: symmetric, expected 0, sd per draw ~1.3, no ±67.
func _small_table() -> Dictionary:
	return {-5: 15, -3: 60, -2: 120, -1: 180, 0: 250, 1: 180, 2: 120, 3: 60, 5: 15}


## Proposition B: sd per draw ~1.2, from -3 to +3.
func _fine_table() -> Dictionary:
	return {-3: 20, -2: 80, -1: 200, 0: 400, 1: 200, 2: 80, 3: 20}


func _table_sd(w: Dictionary) -> float:
	var total := 0.0
	var m2 := 0.0
	for p in w:
		total += w[p]
		m2 += w[p] * p * p
	return sqrt(m2 / total)


func _unique_leader(total: Dictionary) -> int:
	var best := -INF
	var who := -1
	var tie := false
	for id in total:
		if total[id] > best:
			best = total[id]
			who = id
			tie = false
		elif total[id] == best:
			tie = true
	return -1 if tie else who


## 1 = best; ties share the better rank.
func _ranks(pts: Dictionary) -> Dictionary:
	var out := {}
	for id in pts:
		var better := 0
		for o in pts:
			if pts[o] > pts[id]:
				better += 1
		out[id] = better + 1
	return out


func _corr(a: Dictionary, b: Dictionary) -> float:
	var keys: Array = a.keys()
	var n := keys.size()
	if n < 2:
		return NAN
	var ma := 0.0
	var mb := 0.0
	for k in keys:
		ma += a[k]
		mb += b.get(k, 0)
	ma /= n
	mb /= n
	var sab := 0.0
	var saa := 0.0
	var sbb := 0.0
	for k in keys:
		sab += (a[k] - ma) * (b.get(k, 0) - mb)
		saa += (a[k] - ma) * (a[k] - ma)
		sbb += (b.get(k, 0) - mb) * (b.get(k, 0) - mb)
	if saa == 0.0 or sbb == 0.0:
		return NAN
	return sab / sqrt(saa * sbb)


func _flatten(finals: Array, ids: Array) -> PackedFloat32Array:
	var v := PackedFloat32Array()
	for f in finals:
		for id in ids:
			v.append(float(f[id]))
	return v


func _per_index(by_index: Dictionary, matches: int) -> Dictionary:
	var out := {}
	for id in by_index:
		out[str(id)] = by_index[id] / matches
	return out


func _by_profile(by_profile: Dictionary) -> Dictionary:
	var out := {}
	for p in by_profile:
		out[p] = {"mean_final": by_profile[p][0] / by_profile[p][1], "win_rate": float(by_profile[p][2]) / by_profile[p][1]}
	return out


func _describe(vals: PackedFloat32Array) -> Dictionary:
	var lo := INF
	var hi := -INF
	for v in vals:
		lo = minf(lo, v)
		hi = maxf(hi, v)
	return {"mean": _mean(vals), "sd": _sd(vals), "min": lo, "max": hi}


func _histogram(vals: PackedFloat32Array) -> Dictionary:
	var h := {}
	for v in vals:
		var b := clampi(int(v), -40, 40)
		h[str(b)] = int(h.get(str(b), 0)) + 1
	return h


func _mean(vals: PackedFloat32Array) -> float:
	if vals.is_empty():
		return 0.0
	var s := 0.0
	for v in vals:
		s += v
	return s / vals.size()


func _sd(vals: PackedFloat32Array) -> float:
	if vals.size() < 2:
		return 0.0
	var m := _mean(vals)
	var s := 0.0
	for v in vals:
		s += (v - m) * (v - m)
	return sqrt(s / (vals.size() - 1))


func _print_summary() -> void:
	print("--- points par joueur et par tour (melange de profils) ---")
	for game in GAMES:
		var line := "%s" % game
		for n in [2, 4, 8]:
			var d: Dictionary = report["per_game"][game][str(n)]
			line += "  n=%d: moy %.2f et %.2f [%d..%d]" % [n, d["mean"], d["sd"], d["min"], d["max"]]
		print(line)
	for variant in report["matches"]:
		print("--- variante %s : part de variance du score final (n=4 / n=8) ---" % variant)
		for game in GAMES:
			print("  %s  %.0f %%  /  %.0f %%" % [game, 100.0 * report["matches"][variant]["4"]["variance_share"][game],
				100.0 * report["matches"][variant]["8"]["variance_share"][game]])
		print("  renversement au dernier tour : n=4 %.0f %%, n=8 %.0f %%" % [100.0 * report["matches"][variant]["4"]["overturn"]["toutes"],
			100.0 * report["matches"][variant]["8"]["overturn"]["toutes"]])
