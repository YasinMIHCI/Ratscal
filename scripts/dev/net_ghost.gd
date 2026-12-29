extends "res://scripts/dev/net_test_base.gd"
## Dev-only (test_ghost.sh, host + 2 clients): "Sonnerie fantôme" over the
## network. The call in progress is cut. Phone 5 rings for everybody, the
## client picks it up: +2. Phone 2 is trapped: only Client 2, close to it,
## hears it tick; it picks it up: it flies down the hall on every screen, the
## host next to it falls, -2.

const Ghost := preload("res://scripts/minigame_ghost_phone.gd")
const House := preload("res://scripts/house/house.gd")


func _setup() -> void:
	port = 28936
	games = ["Game_R"]
	clients = 2


func _expected(_game_id: String) -> Dictionary:
	return {"Hote": 0, "Client": 2, "Client 2": -2}


func _play(scene: Node) -> void:
	var client := peer("Client")
	var second := peer("Client 2")
	var player: Node = scene.get_node("Player")
	if is_host():
		await until(func(): return scene._opened, "portes ouvertes", 15.0)
		scene._traps = [false, true, false, false, false, false]
		await wait(1.0)
		scene.srv_ring(5)
	await until(func(): return scene.state.get("phase") == "ring" and scene.state["room"] == 5, "ca sonne", 20.0)
	check(scene.bell.playing and scene.house.doors.open_rooms.size() == 8, "la sonnerie")
	if role == "client":
		await stand(player, House.room_transform(5) * Vector3(0, 0, -1.1), scene.phone(5)["prop"].global_position + Vector3(0, 0.12, 0))
		await wait(0.4)
		await press(KEY_E)
	await until(func(): return scene.state["phase"] == "good", "le client a decroche", 10.0)
	check(scene.state["who"] == client and scene.state["totals"].get(client) == 2, "+2 %s" % [scene.state["totals"]])
	if is_host():
		await wait(0.5)
		scene._call = 1
		scene.srv_ring(2)
	await until(func(): return scene.state["phase"] == "ring" and scene.state["room"] == 2, "le deuxieme appel", 10.0)
	check(not scene.state["trap"], "le piege voyage")
	var room := House.room_transform(2)
	if role == "client2":
		await stand(player, room * Vector3(0, 0, -1.1), scene.phone(2)["prop"].global_position + Vector3(0, 0.12, 0))
		await until(func(): return scene.ticks > 1, "tic-tac")
		await wait(0.8)
		await press(KEY_E)
	elif is_host():
		await stand(player, room * Vector3(1.4, 0, 0.6), room * Vector3(0, 1.0, -2.0))
	await until(func(): return scene.state["phase"] == "boom", "kaboom", 14.0)
	check(role == "client2" or scene.ticks == 0, "tic-tac entendu de loin")
	check(scene.boom.running and scene.boom.fired == 1 and scene.house.shove.is_down(second), "l'explosion")
	if role == "client2":
		check(player.is_flying() and scene.house.self_rat.outfit._sooty, "je vole")
		await wait(1.9)
		check(House.zone_at(player.global_position) == House.HALL_ZONE, "atterri en %s" % player.global_position)
	else:
		var rat: Node3D = scene.house.avatars.avatars[second]
		check(rat.is_down() and rat.outfit._sooty, "son rat")
		if is_host():
			await until(func(): return player.is_down(), "le souffle", 2.0)
		await wait(1.7)
		check(House.zone_at(rat.global_position) == House.HALL_ZONE and absf(rat.global_position.z - House.doorway(2).z) > 5.0, "son rat atterri en %s" % rat.global_position)
	if is_host():
		scene._call = 5
	note("sonnerie, +2, tic-tac de pres seulement, vol plane sur tous les ecrans")
