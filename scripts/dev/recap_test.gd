extends Node
## Dev-only: the end-of-match recap (recap_ui.gd + GameManager's
## "history"), offline:
##
##     godot --headless --path . res://scripts/dev/recap_test.tscn
##
## GameManager records one history entry per finished round (round, game,
## scores) and every starting player's name; build_pages() gives the
## running totals; the recap shows one page per round (the game's name,
## what scored, a row per player with its total and its blocks — capped,
## "+67" beyond, red for a loss), pages advance by themselves and with the
## arrows, the last page is the ranking with the host's button. Prints
## RESULT_MARKER, then quits.

const RESULT_MARKER := "RECAP_TEST_RESULT"
const Recap := preload("res://scripts/recap_ui.gd")

var _problems: Array[String] = []


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	get_tree().current_scene = null  # GameManager changes scenes beside this node

	# 1. The pure pages.
	var history := [
		{"round": 1, "game_id": "Game_E", "scores": {"1": 5, "2": 0, "3": 0}},
		{"round": 2, "game_id": "Game_B", "scores": {"1": -67, "2": 3}},
		{"round": 3, "game_id": "Game_G", "scores": {"2": 2, "3": 2}},
	]
	var pages := Recap.build_pages(history, ["1", "2", "3"])
	_check(pages.size() == 3, "%d pages" % pages.size())
	if pages.size() == 3:
		var r: Array = pages[1]["rows"]
		_check(r[0] == {"peer": "1", "before": 5, "gained": -67, "after": -62}, "page 2, joueur 1 : %s" % r[0])
		_check(r[2] == {"peer": "3", "before": 0, "gained": 0, "after": 0}, "page 2, joueur absent des scores : %s" % r[2])
		_check(pages[2]["rows"][1]["after"] == 5, "total cumule du joueur 2 : %s" % pages[2]["rows"][1])

	# 2. GameManager records the history.
	NetworkManager.players = {1: {"name": "Moi", "room": 1}, 2: {"name": "Autre", "room": 2}, 3: {"name": "Tiers", "room": 3}}
	GameManager._reset_state()
	GameManager._state["scores"] = {"1": 0, "2": 0, "3": 0}
	GameManager._state["names"] = {"1": "Moi", "2": "Autre", "3": "Tiers"}
	for entry in history:
		GameManager._state["match_state"] = GameManager.MatchState.GAME_ROUND
		GameManager._state["current_round"] = entry["round"]
		GameManager._state["current_game_id"] = entry["game_id"]
		var scores := {}
		for key in entry["scores"]:
			scores[int(key)] = entry["scores"][key]
		GameManager.finish_round(scores)
		await get_tree().process_frame
	var h: Array = GameManager.state["history"]
	_check(h.size() == 3 and h[1]["game_id"] == "Game_B" and h[1]["round"] == 2 and h[1]["scores"]["1"] == -67,
		"historique %s" % [h])
	_check(GameManager.state["scores"] == {"1": -62, "2": 5, "3": 2}, "scores finaux %s" % [GameManager.state["scores"]])
	# The room scenes GameManager switched to (its own overlay would take
	# the arrow keys): out.
	await get_tree().process_frame
	if get_tree().current_scene:
		get_tree().current_scene.queue_free()
		get_tree().current_scene = null
	await get_tree().process_frame
	GameManager._state["match_state"] = GameManager.MatchState.FINAL_RESULTS
	GameManager._broadcast_state()
	await get_tree().process_frame

	# 3. The recap, in game_ui.gd.
	var ui := CanvasLayer.new()
	ui.set_script(load("res://scripts/game_ui.gd"))
	add_child(ui)
	await get_tree().process_frame
	var recap: Control = ui.recap
	_check(recap != null and ui.is_blocking(), "pas de recap a la fin du match")
	if recap == null:
		_finish()
		return
	_check(recap.page_count() == 4 and recap.page == 0, "%d pages, page %d" % [recap.page_count(), recap.page])
	_check(_text(recap, "GameTitle") == "LA ROULETTE RUSSE" and _text(recap, "Reason").contains("SURVÉCU"),
		"page 1 : '%s' / '%s'" % [_text(recap, "GameTitle"), _text(recap, "Reason")])
	# Page 1 played out: 5 blocks for "Moi", total 5.
	await get_tree().create_timer(Recap.PAGE_INTRO_SECONDS + 5 * Recap.BLOCK_SECONDS + 0.3).timeout
	var row1: Node = recap.find_child("Row_1", true, false)
	_check(row1 != null and row1.get_node("Blocks").get_child_count() == 5 and row1.get_node("Total").text == "5",
		"page 1, Moi : %d blocs, total '%s'" % [row1.get_node("Blocks").get_child_count() if row1 else -1, row1.get_node("Total").text if row1 else "?"])
	# Arrow right: the slot machine, a -67 (12 red blocks + "-67").
	var right := InputEventKey.new()
	right.keycode = KEY_RIGHT
	right.pressed = true
	Input.parse_input_event(right)
	await get_tree().process_frame
	_check(recap.page == 1, "fleche droite : page %d" % recap.page)
	await get_tree().create_timer(Recap.PAGE_INTRO_SECONDS + Recap.MAX_BLOCKS * Recap.BLOCK_SECONDS + 0.3).timeout
	row1 = recap.find_child("Row_1", true, false)
	var blocks: Node = row1.get_node("Blocks") if row1 else null
	_check(blocks and blocks.get_child_count() == Recap.MAX_BLOCKS + 1 and blocks.get_node("More").text == "-67"
		and blocks.get_child(0).get_node("Block").color == UiStyle.DANGER and row1.get_node("Total").text == "-62",
		"page 2, Moi : perte mal affichee")
	# By itself to the ranking.
	Engine.time_scale = 10.0
	var deadline := Time.get_ticks_msec() + 5000
	while not recap.is_ranking_page() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	Engine.time_scale = 1.0
	_check(recap.is_ranking_page(), "les pages n'avancent pas seules (page %d)" % recap.page)
	var first: Node = recap.find_child("Rank_1", true, false)
	_check(first != null and _labels(first).contains("Autre") and _labels(first).contains("5 pts"), "1er : %s" % (_labels(first) if first else "?"))
	_check(recap.find_child("BackButton", true, false) != null, "pas de RETOUR AU LOBBY pour l'hote")
	_finish()


const UiStyle := preload("res://scripts/ui_style.gd")


func _text(root: Node, node_name: String) -> String:
	var n: Node = root.find_child(node_name, true, false)
	return n.text if n else ""


func _labels(root: Node) -> String:
	var out: Array[String] = []
	for l in root.find_children("*", "Label", true, false):
		out.append(l.text)
	return " | ".join(out)


func _finish() -> void:
	if _problems.is_empty():
		print("%s: OK pages + totaux cumules, historique de GameManager (3 tours), recap en fin de match, blocs (5, -67 = 12 rouges + '-67'), fleches, avance seule, classement + bouton de l'hote" % RESULT_MARKER)
	else:
		print("%s: FAIL %s" % [RESULT_MARKER, "; ".join(_problems)])
	get_tree().quit(0 if _problems.is_empty() else 1)


func _check(ok: bool, problem: String) -> void:
	if not ok:
		_problems.append(problem)
