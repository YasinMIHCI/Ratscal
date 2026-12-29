extends RefCounted
## The titles given at the end of a match (2026-12-29): everyone leaves with
## one, even the last — "LA BALANCE a trahi 4 fois", "STANDARDISTE 6 min au
## téléphone". Computed ONCE by the server (GameManager, entering
## FINAL_RESULTS) from the match's history and the small counters the
## mini-games feed (GameManager.add_stat()), synced in state["awards"], shown
## on the podium page (recap_ui.gd). Static and pure: match_awards_test.gd.

## [stat, minimum, title, text (%d = the value)], best stories first. The
## player with the highest value gets it.
const FROM_STATS := [
	["betray", 2, "LA BALANCE", "a trahi %d fois"],
	["kills", 1, "GÂCHETTE FACILE", "%d rat(s) sur la conscience"],
	["burnt", 1, "TÊTE BRÛLÉE", "a explosé %d fois"],
	["self_shots", 2, "NERFS D'ACIER", "s'est visé %d fois"],
	["splats_given", 3, "SNIPER AU ROQUEFORT", "%d fromages en pleine tête"],
	["splats_taken", 3, "FONDUE HUMAINE", "a pris %d fromages dans la figure"],
	["shoves_given", 3, "LE VIDEUR", "a mis %d rats par terre"],
	["shoves_taken", 3, "CULBUTO", "envoyé par terre %d fois, toujours debout"],
	["votes_bad", 2, "LE RAT À ABATTRE", "%d votes contre lui"],
	["votes_good", 2, "LE CHOUCHOU", "%d votes pour lui"],
	["call_seconds", 30, "STANDARDISTE", "%d secondes au téléphone"],
	["missed", 2, "ABONNÉ ABSENT", "%d appels manqués"],
	["bomb_passes", 2, "LE FACTEUR", "a livré %d bombes"],
	["spins", 6, "LE FLAMBEUR", "%d tirages à la machine"],
	["cheeses_stolen", 3, "CAMBRIOLEUR EN CHEF", "%d fromages ramenés chez soi"],
	["blown_up", 1, "LONGUE DISTANCE", "a décroché %d appel(s) piégé(s)"],
	["ghost_calls", 2, "OREILLE ABSOLUE", "a trouvé %d téléphones dans le noir"],
	["fooled", 2, "MENTEUR PROFESSIONNEL", "a berné %d rats"],
	["undercover", 1, "LA TAUPE", "%d mot(s) de travers, jamais démasquée"],
	["imitations", 1, "VOIX EN OR", "%d imitation(s) primée(s)"],
	["coop", 2, "LE CŒUR SUR LA PATTE", "a coopéré %d fois"],
	["calls", 3, "DÉMARCHEUR DE L'ANNÉE", "a passé %d appels"],
]
## For whoever is left, in order of ranking.
const LEFTOVERS := [
	["RAT DISCRET", "personne n'a rien vu"],
	["AGENT DORMANT", "se réveillera au prochain match"],
	["TÉMOIN PROTÉGÉ", "nie avoir participé"],
	["RAT DES CHAMPS", "est venu pour l'ambiance"],
	["STAGIAIRE", "a surtout fait le café"],
	["INTÉRIMAIRE", "fin de mission ce soir"],
	["ERREUR DE CASTING", "devait jouer une souris"],
	["FIGURANT", "très bon au fond du couloir"],
]


## [{"peer": String, "title", "text"}], one per player of `names`, the order
## of the ranking. `stats`: {peer (String): {stat: int}}.
static func compute(history: Array, stats: Dictionary, names: Dictionary, scores: Dictionary) -> Array:
	var peers: Array = names.keys()
	peers.sort_custom(func(a, b): return [-int(scores.get(a, 0)), int(a)] < [-int(scores.get(b, 0)), int(b)])
	var given := {}  # peer -> {"title", "text"}
	for story in _from_history(history, peers) + _from_stats(stats, peers):
		if given.size() >= peers.size():
			break
		if not given.has(story["peer"]):
			given[story["peer"]] = story
	var out: Array = []
	var spare := 0
	for peer in peers:
		if not given.has(peer):
			var row: Array = LEFTOVERS[spare % LEFTOVERS.size()]
			spare += 1
			given[peer] = {"peer": peer, "title": row[0], "text": row[1]}
		out.append(given[peer])
	return out


static func _from_stats(stats: Dictionary, peers: Array) -> Array:
	var out: Array = []
	for row in FROM_STATS:
		var best := ""
		var value := int(row[1]) - 1
		for peer in peers:
			var v := int(stats.get(peer, {}).get(row[0], 0))
			if v > value:
				value = v
				best = peer
		if best != "":
			out.append({"peer": best, "title": row[2], "text": row[3] % value})
	return out


## The comeback, the best and the worst single round.
static func _from_history(history: Array, peers: Array) -> Array:
	var out: Array = []
	if history.size() < 3 or peers.size() < 2:
		return out
	# Rank at half time -> final rank.
	var half := history.size() / 2
	var at_half := {}
	var at_end := {}
	for peer in peers:
		at_half[peer] = 0
		at_end[peer] = 0
	for i in history.size():
		for peer in peers:
			var got := int(history[i]["scores"].get(peer, 0))
			at_end[peer] += got
			if i < half:
				at_half[peer] += got
	var climber := ""
	var climb := 1  # at least two places
	var rounds_best := ["", 4]  # a round worth talking about: 5 or more
	var rounds_worst := ["", -2]
	for peer in peers:
		var up := _rank(at_half, peer) - _rank(at_end, peer)
		if up > climb:
			climb = up
			climber = peer
		for entry in history:
			var got := int(entry["scores"].get(peer, 0))
			if got > rounds_best[1]:
				rounds_best = [peer, got]
			if got < rounds_worst[1]:
				rounds_worst = [peer, got]
	if climber != "":
		out.append({"peer": climber, "title": "LA REMONTADA", "text": "a remonté %d places" % climb})
	if rounds_best[0] != "":
		out.append({"peer": rounds_best[0], "title": "LE CASSE DU SIÈCLE", "text": "+%d en un seul tour" % rounds_best[1]})
	if rounds_worst[0] != "":
		out.append({"peer": rounds_worst[0], "title": "LE GOUFFRE", "text": "%d en un seul tour" % rounds_worst[1]})
	return out


## 1 = first (ties share the better place).
static func _rank(totals: Dictionary, peer: String) -> int:
	var rank := 1
	for other in totals:
		if int(totals[other]) > int(totals[peer]):
			rank += 1
	return rank
