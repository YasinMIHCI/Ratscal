extends Node
## Dev-only: compiles every .gd file under SCAN_DIRS with the project's
## autoloads active (unlike `godot --check-only -s`, which doesn't register
## autoloads and so reports false "Identifier not found: NetworkManager"
## errors everywhere). Run by scripts/dev/check_project.sh as:
##
##     godot --headless --path . res://scripts/dev/compile_check.tscn
##
## Prints one RESULT_MARKER line before quitting. check_project.sh trusts
## that line over the process exit code, because the EOS GDExtension can
## segfault during engine shutdown after the check has already finished.

const SCAN_DIRS := ["res://scripts", "res://autoloads", "res://scripts_extra"]

## Parked scripts that are known not to compile against the current API.
## Reported as skipped, never silently ignored. See CLAUDE.md §2/§6.
const KNOWN_BROKEN := {
	"res://scripts/server.gd": "dedicated-server launcher, not updated for EOS",
}

const RESULT_MARKER := "COMPILE_CHECK_RESULT"


func _ready() -> void:
	var paths: Array[String] = []
	for dir in SCAN_DIRS:
		_collect_scripts(dir, paths)
	paths.sort()

	var failed: Array[String] = []
	var checked := 0
	for path in paths:
		if KNOWN_BROKEN.has(path):
			print("[compile_check] SKIP %s (%s)" % [path, KNOWN_BROKEN[path]])
			continue
		checked += 1
		# Plain cached load on purpose: this is a fresh process, so the cache
		# only holds scripts that already compiled to get here (autoloads,
		# this file). CACHE_MODE_IGNORE would hot-reload those live scripts
		# mid-run, cancelling NetworkManager.login_async() and breaking state.
		var script := load(path) as Script
		if script == null or not script.can_instantiate():
			failed.append(path)
			print("[compile_check] FAIL %s" % path)

	if failed.is_empty():
		print("%s: OK %d/%d" % [RESULT_MARKER, checked, checked])
	else:
		print("%s: FAIL %d/%d %s" % [RESULT_MARKER, failed.size(), checked, ", ".join(failed)])
	get_tree().quit(0 if failed.is_empty() else 1)


func _collect_scripts(dir: String, out: Array[String]) -> void:
	if not DirAccess.dir_exists_absolute(dir):
		return
	for file in DirAccess.get_files_at(dir):
		if file.get_extension() == "gd":
			out.append(dir.path_join(file))
	for sub in DirAccess.get_directories_at(dir):
		_collect_scripts(dir.path_join(sub), out)
