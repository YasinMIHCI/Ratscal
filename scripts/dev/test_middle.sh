#!/bin/bash
# scripts/dev/test_middle.sh
#
# Test du mini-jeu « Le nombre du milieu » entre deux instances headless (hôte
# + client) sur ENet localhost — voir res://scripts/dev/middle_test.gd : deux
# manches, deux nombres (+3 / +3, le décimal du client arrive exact) puis un
# nombre tardif refusé (3 / 0), aucun nombre synchronisé avant 0:00, l'appel
# tient. On se fie à la ligne MIDDLE_TEST_RESULT.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.." || exit 1

source scripts/dev/godot_bin.sh
if ! GODOT="$(resolve_godot)"; then
    echo "❌ Godot introuvable. Définis GODOT_BIN."
    exit 2
fi

LOG_DIR="$(mktemp -d "${TMPDIR:-/tmp}/middle_test.XXXXXX")"
trap 'rm -rf "$LOG_DIR"' EXIT

run_role() {
    ( timeout 95 "$GODOT" --headless --path . res://scripts/dev/middle_test.tscn -- --role="$1" \
        --voice-test-tone="$2" --voice-test-rate="$3" >"$LOG_DIR/$1.log" 2>&1; exit $? ) 2>/dev/null
}

run_role host 440 44100 &
HOST_PID=$!
sleep 1
run_role client 660 48000 &
CLIENT_PID=$!
wait $HOST_PID $CLIENT_PID

FAILED=0
for role in host client; do
    log="$LOG_DIR/$role.log"
    echo "=== $role"
    grep -E "^\[(middle_test)" "$log" | sed 's/^/   /'
    if grep -qE "SCRIPT ERROR|Parse Error|Compile Error" "$log"; then
        echo "   ❌ erreurs de script :"
        grep -E "SCRIPT ERROR|Parse Error|Compile Error" -A2 "$log" | sed 's/^/      /'
        FAILED=1
    fi
    result="$(grep -E "^MIDDLE_TEST_RESULT:" "$log" | tail -1)"
    if [[ "$result" == *": OK "* ]]; then
        echo "   ✅ ${result#MIDDLE_TEST_RESULT: }"
    else
        echo "   ❌ ${result:-pas de ligne MIDDLE_TEST_RESULT (crash/timeout)}"
        [[ -z "$result" ]] && tail -15 "$log" | sed 's/^/      /'
        FAILED=1
    fi
done

exit $FAILED
