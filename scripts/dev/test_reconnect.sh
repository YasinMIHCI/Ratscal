#!/bin/bash
# scripts/dev/test_reconnect.sh
#
# Reconnexion en cours de match entre deux instances headless (ENet
# localhost) — voir res://scripts/dev/reconnect_test.gd : le client perd la
# connexion en plein mini-jeu, revient sous un nouvel id, retrouve ses points
# et sa chambre, attend dans le salon (« partie en cours ») puis entre dans le
# tour suivant avec l'hôte.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.." || exit 1

source scripts/dev/godot_bin.sh
if ! GODOT="$(resolve_godot)"; then
    echo "❌ Godot introuvable. Définis GODOT_BIN."
    exit 2
fi

LOG_DIR="$(mktemp -d "${TMPDIR:-/tmp}/reconnect_test.XXXXXX")"
trap 'rm -rf "$LOG_DIR"' EXIT

run_role() {
    ( timeout 130 "$GODOT" --headless --path . res://scripts/dev/reconnect_test.tscn -- --role="$1" \
        >"$LOG_DIR/$1.log" 2>&1; exit $? ) 2>/dev/null
}

run_role host &
HOST_PID=$!
sleep 1
run_role client &
CLIENT_PID=$!
wait $HOST_PID $CLIENT_PID

FAILED=0
for role in host client; do
    log="$LOG_DIR/$role.log"
    echo "=== $role"
    grep -E "^\[reconnect_test" "$log" | sed 's/^/   /'
    if grep -qE "SCRIPT ERROR|Parse Error|Compile Error" "$log"; then
        echo "   ❌ erreurs de script :"
        grep -E "SCRIPT ERROR|Parse Error|Compile Error" -A2 "$log" | head -12 | sed 's/^/      /'
        FAILED=1
    fi
    result="$(grep -E "^RECONNECT_TEST_RESULT:" "$log" | tail -1)"
    if [[ "$result" == *": OK "* ]]; then
        echo "   ✅ ${result#RECONNECT_TEST_RESULT: }"
    else
        echo "   ❌ ${result:-pas de ligne RECONNECT_TEST_RESULT (crash/timeout)}"
        [[ -z "$result" ]] && tail -20 "$log" | sed 's/^/      /'
        FAILED=1
    fi
done

exit $FAILED
