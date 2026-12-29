#!/bin/bash
# scripts/dev/godot_bin.sh — à sourcer : définit resolve_godot().
# Ordre : $GODOT_BIN, puis godot/godot4/Godot dans le PATH, puis les chemins
# d'installation habituels.

resolve_godot() {
    if [[ -n "${GODOT_BIN:-}" ]]; then
        echo "$GODOT_BIN"; return 0
    fi
    local candidate
    for candidate in godot godot4 Godot; do
        if command -v "$candidate" >/dev/null 2>&1; then
            command -v "$candidate"; return 0
        fi
    done
    for candidate in \
        "/c/Program Files/Godot/Godot.exe" \
        "C:/Program Files/Godot/Godot.exe" \
        "/Applications/Godot.app/Contents/MacOS/Godot" \
        "/usr/local/bin/godot" "/usr/bin/godot"; do
        if [[ -x "$candidate" ]]; then
            echo "$candidate"; return 0
        fi
    done
    return 1
}
