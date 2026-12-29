extends "res://scripts/dev/net_test_base.gd"
## Dev-only (test_heist.sh, host + 2 clients): "Casse du fromage" over the
## network. The client shuts its door (the host sees it shut and can't open
## it), opens it, steals a cheese in the host's room and carries it out: on
## the host it's in the client's rat's arms. Client 2 waits in the hall and
## pushes it over: the cheese falls, Client 2 picks it up and takes it home.
## 3 -> host 2, client 3, client 2 4.

const Heist := preload("res://scripts/minigame_heist.gd")
const House := preload("res://scripts/house/house.gd")
const MEET := Vector3(0, 0, 2.0)

var _scene: Node


func _setup() -> void:
	port = 28933
	games = ["Game_O"]
	clients = 2


func _expected(_game_id: String) -> Dictionary:
	return {"Hote": 2, "Client": 3, "Client 2": 4}


func _play(scene: Node) -> void:
	_scene = scene
	var player: Node = scene.get_node("Player")
	var house: Node3D = scene.house
	if is_host():
		scene._deliveries = []
	await until(func(): return scene.state.get("phase") == "play", "les portes s'ouvrent", 15.0)
	await wait(0.4)
	var client := peer("Client")
	var second := peer("Client 2")
	match role:
		"host":
			player.global_position = Vector3(0, 0, -9.0)
			await until(func(): return not house.doors.is_room_open(2), "la porte du client se ferme", 10.0)
			house.doors._rpc_request_open(2)
			check(not house.doors.is_room_open(2), "j'ouvre chez le client")
			await until(func(): return house.doors.is_room_open(2), "il la rouvre", 10.0)
			await until(func(): return not scene.carried_by(client).is_empty(), "le client vole", 10.0)
			await until(func(): return house.peer_zone(client) == House.HALL_ZONE, "il sort dans le hall", 10.0)
			await wait(0.3)
			var held: Node3D = scene._nodes[scene.carried_by(client)["id"]]
			check(held.global_position.distance_to(house.avatars.avatars[client].global_position + Vector3(0, 1, 0)) < 0.7, "fromage loin de ses bras")
			await until(func(): return not scene.carried_by(second).is_empty(), "le 2e client le ramasse", 12.0)
			await until(func(): return scene.lying_in(3).size() == 4, "il le rapporte", 12.0)
			note("vole, lache, ramasse, rapporte")
			scene._left = 0.1
		"client":
			var r := House.room_transform(2)
			var leaf: Node3D = house.door_nodes[2].leaf_body.get_child(0)
			await wait(0.6)
			await stand(player, r * Vector3(1.4, 0, 0.6), leaf.global_position)
			await press(KEY_E)
			await until(func(): return not house.doors.is_room_open(2), "ma porte se ferme")
			await wait(1.2)
			await stand(player, r * Vector3(2.0, 0, 1.0), leaf.global_position)
			await press(KEY_E)
			await until(func(): return house.doors.is_room_open(2), "ma porte s'ouvre")
			var cheese: Node3D = scene._nodes[scene.lying_in(1)[0]["id"]]
			await stand(player, House.room_transform(1) * Vector3(0.2, 0, 1.0), cheese.global_position + Vector3(0, 0.08, 0))
			await wait(0.4)  # the host sees me there
			await press(KEY_E)
			await until(func(): return not scene.carried_by(me()).is_empty(), "je l'ai dans les mains")
			await stand(player, MEET, MEET + Vector3(0, 1.2, -3))
			await until(func(): return player.is_down(), "on me pousse", 12.0)
			await until(func(): return scene.carried_by(me()).is_empty(), "j'ai tout lache")
		"client2":
			await until(func(): return not scene.carried_by(client).is_empty() and house.peer_zone(client) == House.HALL_ZONE, "le voleur arrive", 15.0)
			await stand(player, MEET + Vector3(0, 0, 1.4), MEET + Vector3(0, 1.2, 0))
			await wait(0.4)
			check(house.shove.target() == client, "le voleur n'est pas visable")
			await press(KEY_C)
			await until(func(): return scene.lying_in(0).size() == 1, "le fromage tombe")
			var pos: Vector3 = scene.lying_in(0)[0]["pos"] if scene.lying_in(0).size() == 1 else Vector3.ZERO
			await stand(player, pos + Vector3(0, 0, 1.2), pos + Vector3(0, 0.08, 0))
			await wait(0.5)
			await press(KEY_E)
			await until(func(): return not scene.carried_by(me()).is_empty(), "je le ramasse")
			player.global_position = House.room_transform(3) * Vector3(0.8, 0, 1.0)
			await until(func(): return scene.lying_in(3).size() == 4, "il est chez moi")
	await until(func(): return scene.count_over(), "le decompte", 20.0)
	check(int(scene.my_final_points()) == _expected("")[NetworkManager.players[me()]["name"]], "points affiches %s" % [scene.my_final_points()])


func me() -> int:
	return multiplayer.get_unique_id()
