extends "res://scripts/dev/net_test_base.gd"
## Dev-only (--role=host|client, test_shove.sh): pushing over the network, in
## "Le vote bienveillant" (everyone in the hall). The client stands before the
## host's rat and presses C: the host's player slides away and can't act, its
## rat does the flip on the client's screen; a second push at once is refused
## (rest), then the host, back on its feet, pushes the client over too. A push
## from the other end of the hall changes nothing.

const Shove := preload("res://scripts/shove.gd")


func _setup() -> void:
	port = 28931
	games = ["Game_I"]


func _expected(_game_id: String) -> Dictionary:
	return {"Hote": 0, "Client": 0}


func _play(scene: Node) -> void:
	var player: Node = scene.get_node("Player")
	var shove: Node = scene.house.shove
	var other: int = others()[0]
	await wait(0.8)
	var rat: Node3D = scene.house.avatars.avatars[other]
	if is_host():
		await stand(player, Vector3(0, 0, 2.0), Vector3(0, 1.2, 0))
		var from: Vector3 = player.global_position
		await until(func(): return player.is_down(), "l'hote tombe", 12.0)
		check(scene.house.is_third_person() or scene.house.self_rat.is_down(), "je ne me vois pas tomber")
		check(not player.jump() and not player.shove(), "je peux agir par terre")
		await wait(Shove.DOWN_SECONDS + 0.2)
		var slid: float = player.global_position.distance_to(from)
		check(slid > 1.2 and slid < 4.0, "glisse de %.2f m" % slid)
		check(player.global_position.z > from.z + 1.0, "parti du mauvais cote")
		check(not player.is_down() and player.falls == 1, "%d chutes" % player.falls)
		check(shove.stats["refused"] >= 1, "la 2e poussee n'est pas refusee")
		note("hote au sol, glisse de %.1f m" % slid)
		# My turn: right behind the client's rat.
		await stand(player, rat.global_position + Vector3(0, 0, 1.4), rat.global_position + Vector3(0, 1.2, 0))
		await wait(0.3)
		check(shove.target() == other, "le rat du client n'est pas visable")
		await press(KEY_C)
		await until(func(): return rat.is_down(), "le rat du client tombe")
		await wait(Shove.DOWN_SECONDS + 1.0)
		check(GameManager._stats["1"].get("shoves_given", 0) == 1 and GameManager._stats["1"].get("shoves_taken", 0) == 1, "statistiques")
		await wait(0.6)
		Engine.time_scale = 30.0
	else:
		await stand(player, Vector3(0, 0, -8.0), Vector3(0, 1.2, 2.0))
		await wait(0.4)
		shove._rpc_push_up.rpc_id(1, other)  # 10 m away
		await wait(1.0)
		check(not rat.is_down() and rat.tumbles == 0, "pousse a 10 m")
		await stand(player, Vector3(0, 0, 0.5), Vector3(0, 1.2, 2.0))
		await wait(0.5)
		check(shove.target() == other, "le rat de l'hote n'est pas visable")
		await press(KEY_C)
		await until(func(): return rat.is_down(), "le rat de l'hote tombe")
		shove._rpc_push_up.rpc_id(1, other)  # at once: resting
		await wait(Shove.DOWN_SECONDS + 0.3)
		check(rat.tumbles == 1 and not rat.is_down(), "%d chutes du rat" % rat.tumbles)
		check(rat._pivot.transform.is_equal_approx(Transform3D.IDENTITY), "rat encore de travers")
		note("le rat de l'hote a fait son salto")
		await until(func(): return player.is_down(), "le client tombe a son tour", 12.0)
