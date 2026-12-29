extends Node
## Standalone EOS sanity check. Open eos_diagnostic.tscn directly in the
## editor and press F6 ("Run Current Scene") to run ONLY this — it does not
## touch your project's main scene / Project Settings.
##
## Checks, in order: the GDExtension is loaded -> NetworkManager's own EOS
## init succeeded -> which .env values it actually picked up (masked) ->
## a real anonymous login against Epic's servers. Each step prints exactly
## what's wrong if something is. Safe to run as many times as you like.

func _ready() -> void:
	print("\n==================== EOS DIAGNOSTIC ====================")

	if not ClassDB.class_exists("EOSMultiplayerPeer"):
		print("FAIL - EOSMultiplayerPeer class not found.")
		print("  -> addons/gd-eos/ is missing, misplaced, or the editor hasn't")
		print("     been restarted since you added it. Expected the file")
		print("     res://addons/gd-eos/gd-eos.gdextension to exist.")
		print("====================================================\n")
		get_tree().quit(1)
		return
	print("OK   - GD-EOS GDExtension is loaded (EOSMultiplayerPeer found).")

	if not NetworkManager._eos_ready:
		print("FAIL - NetworkManager reported EOS init failed.")
		print("  -> Scroll up in this Output panel for the push_error() line")
		print("     from network_manager.gd's _init_eos() — it names the exact")
		print("     problem (usually: res://.env missing/misplaced, or a")
		print("     PRODUCT_ID / DEPLOYMENT_ID value that's empty).")
		print("====================================================\n")
		get_tree().quit(1)
		return
	print("OK   - EOS.initialize + EOSPlatform.platform_create succeeded.")
	print("       SDK version: ", EOS.get_eos_version())
	if NetworkManager.UNIQUE_CACHE_PER_PROCESS:
		print("       Local cache dir (unique per process): ", NetworkManager._cache_dir_used)
		print("       Run this scene from two SEPARATE running instances at the")
		print("       same time and compare this path + the product user id")
		print("       printed below — they must differ between the two.")

	print("\n-- .env values NetworkManager is actually using --")
	for key in ["PRODUCT_ID", "SANDBOX_ID", "DEPLOYMENT_ID", "CLIENT_ID", "CLIENT_SECRET", "ENCRYPTION_KEY"]:
		print("  %-14s %s" % [key, _mask(NetworkManager._cfg(key, ""))])

	print("\n-- attempting anonymous EOS login (talks to Epic's servers) --")
	var ok: bool = await NetworkManager.login_async()
	if ok:
		print("OK   - Logged in to EOS. Your credentials are valid — you're")
		print("       ready for a real two-instance host/join test.")
	else:
		print("FAIL - Login failed. Check the push_error()/EOS log lines just")
		print("       above for the Result code (InvalidCredentials, Invalid_")
		print("       Product, Invalid_Deployment, MissingPermissions, ...)")
		print("       and cross-check each .env value against your product's")
		print("       page on https://dev.epicgames.com/portal exactly.")

	print("====================================================\n")
	get_tree().quit(0 if ok else 1)


func _mask(val: String) -> String:
	if val.is_empty():
		return "(empty — not set)"
	if val.length() <= 8:
		return val.left(2) + "***"
	return "%s...%s (%d chars)" % [val.left(4), val.right(4), val.length()]
