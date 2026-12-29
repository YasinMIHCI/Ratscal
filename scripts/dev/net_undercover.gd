extends "res://scripts/dev/net_test_base.gd"
## Dev-only (test_undercover.sh, host + 3 clients): "Le mot de travers" over
## the network. Client is the intruder, Client 2 Mister White. Each one gets
## its own word only, no role travels before its time; a call goes through;
## manche 1: everyone votes for Client 2 -> out at once, he types the word on
## his own screen, right -> it's over: he +4, the intruder still in +4, the
## two others +1.

const Undercover := preload("res://scripts/minigame_undercover.gd")


func _setup() -> void:
	port = 28934
	games = ["Game_P"]
	clients = 3


func _expected(_game_id: String) -> Dictionary:
	return {"Hote": 1, "Client": 4, "Client 2": 4, "Client 3": 1}


func _play(scene: Node) -> void:
	var white := peer("Client 2")
	if is_host():
		scene._roles = {1: Undercover.CIVIL, peer("Client"): Undercover.INTRUDER, white: Undercover.WHITE, peer("Client 3"): Undercover.CIVIL}
		scene._words = {Undercover.CIVIL: "hélicoptère", Undercover.INTRUDER: "avion", Undercover.WHITE: ""}
		scene.broadcast()
		for id in scene.players:
			scene._send_private(id)
		scene._left = 1.5
	var mine: String = {"host": "hélicoptère", "client": "avion", "client2": "", "client3": "hélicoptère"}[role]
	await until(func(): return scene.private["word"] == mine and scene.private["white"] == (role == "client2"), "mon mot")
	await until(func(): return scene.state.get("phase") == "talk", "la manche 1")
	check(scene.state["roles"].is_empty() and scene.state["words"].is_empty() and scene.private["roles"].is_empty(), "un secret voyage")
	if role == "client":
		CallManager.request_call(1)
	elif is_host():
		await until(func(): return CallManager.local_state == CallManager.State.RINGING, "le client m'appelle")
		await press(KEY_F)
	if role == "client" or is_host():
		await until(func(): return CallManager.local_state == CallManager.State.IN_CALL, "en ligne")
	await wait(0.6)
	scene.vote(white if role != "client2" else 1)
	await until(func(): return scene.state["phase"] == "verdict", "tous ont vote", 6.0)
	check(int(scene.state["verdict"]["peer"]) == white and scene.state["verdict"]["role"] == Undercover.WHITE, "verdict %s" % [scene.state["verdict"]])
	await until(func(): return scene.state["phase"] == "guess", "le dernier mot", 10.0)
	check(scene.is_modal_open() == (role == "client2"), "fiche du mot : %s" % scene.is_modal_open())
	check(scene.private["roles"].is_empty(), "il apprend tout avant d'avoir repondu")
	if role == "client2":
		await wait(0.4)
		scene._submit("L'helicoptere")
	await until(func(): return scene.state["phase"] == "guessed", "sa reponse")
	check(scene.state["white_won"], "bon mot refuse : '%s'" % scene.state["guess"])
	if is_host():
		Engine.time_scale = 4.0
	await until(func(): return scene.state["phase"] == "end", "la fin", 10.0)
	check(scene.state["words"][Undercover.INTRUDER] == "avion" and scene.state["roles"].size() == 4, "tout n'est pas revele")
	note("un mot chacun, appel, vote, le bon mot tape sans accent")
