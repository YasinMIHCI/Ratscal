extends Node
func _ready() -> void:
	_run.call_deferred()
func _run() -> void:
	NetworkManager.players = {1: {"name": "Moi", "room": 1}, 2: {"name": "Autre", "room": 2}}
	var s: Node = load("res://scenes/minigame_slot_machine.tscn").instantiate()
	add_child(s)
	for i in 5:
		await get_tree().process_frame
	for pull in 3:
		s.on_machine_interacted()
		var t0 := Time.get_ticks_msec()
		var shown := false
		while Time.get_ticks_msec() - t0 < 4000:
			await get_tree().process_frame
			var pop: Label3D = s._view._m["pop"]
			if pop.visible and not shown:
				shown = true
				print("PROBE pull %d: pop '%s' a %d ms, busy=%s, score label '%s'" % [pull, pop.text, Time.get_ticks_msec() - t0, s._view.is_busy(), s._score_label.text])
		if not shown:
			print("PROBE pull %d: aucun resultat affiche, history=%s spinning=%s decel=%s" % [pull, s._spin_history, s._view._spinning, s._view._decelerating])
	get_tree().quit()
