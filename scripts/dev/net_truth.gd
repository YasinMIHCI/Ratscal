extends "res://scripts/dev/net_test_base.gd"
## Dev-only (test_truth.sh, host + 2 clients): "Vérité ou arnaque" over the
## network. The client speaks (it lies): it alone gets the order, on the
## crate, and the two others hear its test tone. The host stands on the right
## side; Client 2 too, until the host pushes it over the line... at the last
## moment: it lands in the middle, where nobody has an answer. Host +1, 0, 0.

const Truth := preload("res://scripts/minigame_truth.gd")


func _setup() -> void:
	port = 28935
	games = ["Game_Q"]
	clients = 2


func _expected(_game_id: String) -> Dictionary:
	return {"Hote": 1, "Client": 0, "Client 2": 0}


func _play(scene: Node) -> void:
	var client := peer("Client")
	var second := peer("Client 2")
	var player: Node = scene.get_node("Player")
	if is_host():
		await wait(0.5)
		scene._speakers = [client]
		scene._srv_turn(0)
		scene._truth = false
		scene._send_order()
		scene.broadcast()
		scene._left = 1.5
	await until(func(): return scene.state.get("speaker") == client and scene.state.get("phase") == "talk", "le client parle", 12.0)
	if is_host():
		scene._left = 6.0
	check(scene.state["truth"] == 0, "le secret voyage")
	if role == "client":
		await until(func(): return scene.my_order == -1, "mon ordre")
		check(player.global_position.y > 0.2 and Vector2(player.global_position.x, player.global_position.z).length() < 0.5, "pas sur la caisse")
	else:
		check(scene.my_order == 0, "j'ai l'ordre d'un autre")
		await stand(player, Vector3(0, 0, 5.4 if is_host() else 4.2), Vector3(0, 1.2, 0))
		if is_host():
			await until(func(): return scene.side_of(scene.srv_position(second)) == Truth.LIE_SIDE, "il est du bon cote")
			await until(func(): return scene._left < 1.2, "la fin approche")
			check(scene.house.shove.target() == second, "pas visable")
			await press(KEY_C)
		else:
			await until(func(): return player.is_down(), "on me pousse", 8.0)
	await until(func(): return scene.state["phase"] == "verdict", "le verdict", 10.0)
	check(scene.state["sides"].get(1) == Truth.LIE_SIDE and scene.state["sides"].get(second) != Truth.LIE_SIDE, "cotes %s" % [scene.state["sides"]])
	if role != "client":
		var heard: Dictionary = VoiceChannel.get_hall_stats()["peers"].get(client, {})
		check(heard.get("rx", 0) > 30 and absf(heard.get("tone_hz", 0.0) - 660.0) < 30.0, "voix de l'orateur : %s" % [heard])
	note("ordre au seul orateur, sa voix, pousse hors du bon cote")
