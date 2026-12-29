extends Node
## Headless dedicated server entry point.
##
## Run with, e.g.:
##   godot4 --headless --path . scenes/server.tscn -- --port=8910
##
## This does NOT register the server itself as a player (unlike a
## quick local host from main.gd) - a dedicated server should not
## occupy one of the 4-8 player slots. For real internet play, run
## this on a small VPS with a public IP and the chosen UDP port open
## in its firewall / cloud security group, then have every client's
## "IP serveur" field point at that address.

func _ready() -> void:
	var port := NetworkManager.DEFAULT_PORT
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--port="):
			port = int(arg.split("=")[1])

	NetworkManager.local_player_name = "SERVER"
	var err := NetworkManager.host_game(port, false)
	if err == OK:
		print("Serveur dedie en ecoute sur le port %d" % port)
	else:
		print("Echec du demarrage du serveur : %s" % err)
