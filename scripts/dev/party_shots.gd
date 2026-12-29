extends Node
## Dev-only: the screenshots of the mini-games of 2026-12-29, for
## screenshot_ui.gd (`-- --party=imitator`, one game per run so they can run
## side by side).

const House := preload("res://scripts/house/house.gd")
const Ghost := preload("res://scripts/minigame_ghost_phone.gd")

var ui: Node  # screenshot_ui.gd
var out_dir := ""


func run(which: String) -> void:
	NetworkManager.players = {
		1: {"name": "Moi", "room": 1}, 2: {"name": "Arnaqueur_42", "room": 2}, 3: {"name": "Mamie Ginette", "room": 3},
		4: {"name": "Jojo la Frite", "room": 4}, 5: {"name": "Dédé", "room": 5},
	}
	await call("_" + which)


func _open(path: String) -> Node:
	var scene: Node = load(path).instantiate()
	ui.add_child(scene)
	for i in 3:
		await get_tree().process_frame
	return scene


func _shot(shot_name: String, frames := 8) -> void:
	await ui._save(out_dir, shot_name, frames)


func _look(scene: Node, stand: Vector3, at: Vector3) -> void:
	await ui._house_view(scene.get_node("Player"), stand, at)


func _rat(scene: Node, peer_id: int, where: Vector3, yaw: float, speed := 0.0) -> void:
	await ui._hold_rat(scene.house.avatars.avatars[peer_id], where, yaw, 0.0, speed, 0.5)


func _imitator() -> void:
	var r1 := House.room_transform(1)
	var scene := await _open("res://scenes/minigame_imitator.tscn")
	await get_tree().create_timer(2.2).timeout  # after "C'EST PARTI !"
	scene._noises[0] = 8
	scene._judge = 4
	scene._order = [3, 1, 5, 2]
	await _look(scene, r1 * Vector3(0.2, 0, 1.4), r1 * Vector3(0, 1.4, -0.6))
	scene._srv_phase("perform")
	scene._left = 99.0
	for i in 40:
		VoiceChannel.radio_level = absf(sin(i * 0.4)) * 0.5
		await get_tree().process_frame
	await _shot("party_imitator_listen", 2)
	scene._turn = 1
	scene._srv_phase("perform")
	await get_tree().create_timer(0.35).timeout
	await _shot("party_imitator_me", 2)
	scene._judge = 1
	scene._order = [3, 5, 2, 4]
	scene._srv_phase("judge")
	await get_tree().create_timer(1.2).timeout
	await _shot("party_imitator_judge", 2)
	scene.srv_pick(1, 2)
	await get_tree().create_timer(0.7).timeout
	await _shot("party_imitator_result", 2)


func _heist() -> void:
	var scene := await _open("res://scenes/minigame_heist.tscn")
	scene._left = 0.0
	await get_tree().create_timer(2.6).timeout
	scene._deliveries = []
	scene._left = 61.0
	var r2 := House.room_transform(2)
	await _look(scene, r2 * Vector3(0.3, 0, 1.3), r2 * Vector3(0, 0.6, -0.35))
	await _shot("party_heist_table")
	await _rat(scene, 3, Vector3(-0.2, 0, 1.5), PI)
	scene._cheeses[3]["holder"] = 3
	scene._add_cheese(3, 0, Vector3(0.5, 0, 2.6))
	scene._add_cheese(1, 0, Vector3(-0.7, 0, 3.6))
	scene._event("take", 4, 3, 2)
	await _rat(scene, 3, Vector3(-0.2, 0, 1.5), PI)
	await _look(scene, Vector3(0.6, 0, 3.6), Vector3(0, 0.9, 1.5))
	await _rat(scene, 3, Vector3(-0.2, 0, 1.5), PI)
	await _shot("party_heist_hall", 2)
	scene._cheeses[4]["holder"] = 1
	scene._event("take", 5, 1, 2)
	await get_tree().create_timer(0.3).timeout
	await _shot("party_heist_carry", 2)
	for i in 4:
		scene._add_cheese(1, 3, scene.free_slot(scene._cheeses, 3))
	scene._cheeses[-6]["room"] = 3
	scene._cheeses[4]["holder"] = 0
	scene._srv_count()
	await get_tree().create_timer(2.2).timeout
	await _shot("party_heist_count", 2)
	await get_tree().create_timer(3.4).timeout
	await _shot("party_heist_total", 2)


func _undercover() -> void:
	var r1 := House.room_transform(1)
	var scene := await _open("res://scenes/minigame_undercover.tscn")
	var u: Script = scene.get_script()
	scene._roles = {1: u.CIVIL, 2: u.CIVIL, 3: u.INTRUDER, 4: u.WHITE, 5: u.CIVIL}
	scene._words = {u.CIVIL: "ascenseur", u.INTRUDER: "escalator", u.WHITE: ""}
	scene.broadcast()
	scene._send_private(1)
	await get_tree().create_timer(2.4).timeout
	await _look(scene, r1 * Vector3(0.2, 0, 1.4), r1 * Vector3(0, 1.4, -0.6))
	await _shot("party_undercover_word")
	scene._srv_talk()
	scene.srv_vote(2, 3)
	scene.srv_vote(5, 3)
	await get_tree().create_timer(1.6).timeout
	scene.interact(get_tree().get_first_node_in_group("interactable_radio"))
	await get_tree().create_timer(0.4).timeout
	await _shot("party_undercover_vote", 2)
	scene.srv_vote(4, 3)
	scene.srv_vote(3, 4)
	scene.vote(3)
	await get_tree().create_timer(3.0).timeout
	await _shot("party_undercover_verdict", 2)
	scene._verdict = {"peer": 1, "role": u.WHITE, "tally": {}}
	scene._in = [2, 4, 5]
	scene._srv_phase("guess", 12.0)
	await get_tree().create_timer(0.5).timeout
	scene._field.text = "ascenseur"
	await _shot("party_undercover_guess", 2)
	scene.close_sheets()
	scene._in = [1, 2, 4, 5]
	scene._srv_phase("guessed", 0.01)
	scene._manche = 9
	await get_tree().create_timer(1.6).timeout
	await _shot("party_undercover_end", 2)


func _truth() -> void:
	var scene := await _open("res://scenes/minigame_truth.tscn")
	scene._speakers = [2, 1]
	scene._srv_turn(0)
	scene._truth = false
	scene._question = 0
	await get_tree().create_timer(2.6).timeout
	scene._srv_phase("talk", 17.0)
	await _rat(scene, 2, Vector3(0, 0.28, 0), PI)
	await _rat(scene, 3, Vector3(-0.6, 0, -3.2), PI)
	await _rat(scene, 4, Vector3(0.7, 0, -4.2), PI)
	await _rat(scene, 5, Vector3(-0.8, 0, 2.6), 0.3)
	await _look(scene, Vector3(0.6, 0, 5.2), Vector3(0, 1.3, 0))
	await _shot("party_truth_talk", 2)
	scene._srv_verdict()
	await get_tree().create_timer(2.05).timeout
	await _shot("party_truth_verdict", 2)
	scene._srv_turn(1)
	scene._truth = false
	scene._send_order()
	await get_tree().create_timer(2.0).timeout
	scene._srv_phase("talk", 17.0)
	await get_tree().create_timer(0.3).timeout
	await _shot("party_truth_me", 2)


func _ghost_phone() -> void:
	var scene := await _open("res://scenes/minigame_ghost_phone.tscn")
	while not scene._opened:
		await get_tree().process_frame
	scene._traps = [false, true, true, false, false, false]
	scene._call = 1
	scene.srv_ring(3)
	await _rat(scene, 2, House.room_transform(3) * Vector3(0.1, 0, -1.2), 0.0)
	await _rat(scene, 3, Vector3(0.8, 0, House.doorway(3).z + 1.2), 0.8)
	await _rat(scene, 4, Vector3(-0.9, 0, 4.2), 0.2)
	await _look(scene, House.room_transform(3) * Vector3(0.9, 0, 0.9), Ghost.phone_position(3))
	await _shot("party_ghost_ring", 2)
	scene.srv_pick_up(2, 3)
	await get_tree().create_timer(Ghost.HELLO_SECONDS + 0.62).timeout
	await _shot("party_ghost_swell", 1)
	await _look(scene, Vector3(0.5, 0, House.doorway(3).z + 5.4), Vector3(0, 1.5, House.doorway(3).z))
	await _until_boom(scene)
	for at in [0.12, 0.5, 1.1, 2.2]:
		await _boom_at(scene, at)
		await _shot("party_ghost_boom_%d" % int(at * 100), 1)
	# Me now.
	scene._call = 2
	scene.srv_ring(6)
	await _look(scene, House.room_transform(6) * Vector3(0, 0, -1.1), Ghost.phone_position(6))
	scene.srv_pick_up(1, 6)
	await _until_boom(scene)
	for at in [0.35, 1.0, 2.4]:
		await _boom_at(scene, at)
		await _shot("party_ghost_me_%d" % int(at * 100), 1)


func _until_boom(scene: Node) -> void:
	while scene.state["phase"] != "boom":
		await get_tree().process_frame


func _boom_at(scene: Node, at: float) -> void:
	while scene.boom.running and scene.boom._t < at:
		await get_tree().process_frame
