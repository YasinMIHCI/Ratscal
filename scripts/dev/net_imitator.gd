extends "res://scripts/dev/net_test_base.gd"
## Dev-only (test_imitator.sh, host + 2 clients): "L'imitateur" over the
## network. For each performance, the ones listening hear ONE voice, under the
## id 0, and it's the performer's test tone (checked at the result, when the
## names come out); the judge never sees a name before. The judge picks the
## second candidate, somebody else's pick changes nothing, calls are refused.
## At the result every microphone is open, under the real ids.

const Imitator := preload("res://scripts/minigame_imitator.gd")
const TONES := {"Hote": 440.0, "Client": 660.0, "Client 2": 880.0}

var _scene: Node
var _sum := {"Hote": 0, "Client": 0, "Client 2": 0}
var _heard: Dictionary = {}  # turn -> Hz
var _last := ""
var _judged := 0
var _refused := ""


func _setup() -> void:
	port = 28932
	games = ["Game_N"]
	clients = 2


func _expected(_game_id: String) -> Dictionary:
	return _sum


func _play(scene: Node) -> void:
	_scene = scene
	CallManager.call_failed.connect(func(reason): _refused = reason)
	CallManager.request_call(others()[0])
	scene.state_changed.connect(_on_state)
	_on_state()
	await until(func(): return scene.state.get("phase") == Imitator.END, "la fin", 45.0)
	check(_refused.contains("radio"), "appel pas refuse ('%s')" % _refused)
	check(_judged == 1, "juge %d fois" % _judged)
	note("%d manches, une voix a la fois, juge aveugle" % scene.state["manche"])


func _on_state() -> void:
	var s: Dictionary = _scene.state
	if s.is_empty():
		return
	var key := "%s %d %d" % [s["phase"], s["manche"], s["turn"]]
	if key == _last:
		return
	if _last.begins_with(Imitator.PERFORM):
		_measure(int(_last.get_slice(" ", 2)))
	_last = key
	if is_host():
		_scene._left = {Imitator.PERFORM: 2.0, Imitator.JUDGE: 6.0, Imitator.RESULT: 1.5}.get(s["phase"], 0.7)
	match s["phase"]:
		Imitator.LISTEN:
			_heard = {}
			check(_noise_ok(s), "pas de bruit")
			if _scene.am_judge():
				_judged += 1
		Imitator.PERFORM:
			VoiceChannel.open_radio()  # counters back to 0
			check(VoiceChannel.is_on_air() == _scene.on_stage(), "micro ouvert hors de mon tour")
			if _scene.am_judge():
				check(s["order"].all(func(p): return p == 0), "le juge voit les noms : %s" % [s["order"]])
		Imitator.JUDGE:
			await wait(0.3)
			if _scene.am_judge():
				check(_scene.is_modal_open(), "pas de fiche pour le juge")
				await wait(0.4)
				_scene.pick(1)
			else:
				check(not _scene.is_modal_open(), "une fiche sans etre juge")
				_scene._rpc_pick.rpc_id(1, 0)  # not mine to say
		Imitator.RESULT:
			_check_result(s)


func _noise_ok(s: Dictionary) -> bool:
	return int(s["noise"]) >= 0 and int(s["noise"]) < Imitator.NOISES.size()


func _measure(turn: int) -> void:
	var peers: Dictionary = VoiceChannel.get_radio_stats()["peers"]
	if VoiceChannel.get_radio_stats()["tx"] > 0:
		check(peers.is_empty(), "je m'entends moi-meme")
		return
	check(peers.keys() == [0], "voix entendues : %s" % [peers.keys()])
	if peers.has(0):
		check(peers[0]["rx"] > 50, "%d paquets seulement" % peers[0]["rx"])
		_heard[turn] = peers[0]["tone_hz"]


func _check_result(s: Dictionary) -> void:
	for turn in _heard:
		var who: String = NetworkManager.players[int(s["order"][turn])]["name"]
		check(absf(_heard[turn] - TONES[who]) < TONES[who] * 0.04, "au tour de %s on entend %.0f Hz" % [who, _heard[turn]])
	check(int(s["picked"]) == 1 and s["best"] == s["order"][1], "choix %s / gagnant %s" % [s["picked"], s["best"]])
	_sum[NetworkManager.players[int(s["best"])]["name"]] += Imitator.WIN_POINTS
	_sum[NetworkManager.players[int(s["judge"])]["name"]] += Imitator.JUDGE_POINTS
	VoiceChannel.open_radio()
	await wait(1.1)
	if _last.begins_with(Imitator.RESULT):
		var ids: Array = VoiceChannel.get_radio_stats()["peers"].keys()
		ids.sort()
		var want := others()
		want.sort()
		check(ids == want, "micros ouverts a la fin : %s" % [ids])
