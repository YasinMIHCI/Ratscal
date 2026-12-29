#!/bin/bash
# scripts/dev/test_roulette.sh
#
# Test du mini-jeu « La roulette russe » entre deux instances headless (hôte +
# client) sur ENet localhost — voir res://scripts/dev/roulette_test.gd : appel
# du salon coupé, voix du hall (tonalités mesurées sans appel), tir à blanc du
# client sur l'hôte (E sur son rat), l'hôte se tire dessus (R) et meurt (son
# rat tombe, il se réveille dans sa chambre, la voix du hall se coupe), appel
# vivant -> mort refusé, +5 au survivant, le téléphone remarche au salon. On
# se fie à la ligne ROULETTE_TEST_RESULT (segfault EOS possible à la fermeture).
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.." || exit 1

source scripts/dev/godot_bin.sh
if ! GODOT="$(resolve_godot)"; then
    echo "❌ Godot introuvable. Définis GODOT_BIN."
    exit 2
fi

LOG_DIR="$(mktemp -d "${TMPDIR:-/tmp}/roulette_test.XXXXXX")"
trap 'rm -rf "$LOG_DIR"' EXIT

run_role() {
    ( timeout 85 "$GODOT" --headless --path . res://scripts/dev/roulette_test.tscn -- --role="$1" \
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
    grep -E "^\[(roulette_test)" "$log" | sed 's/^/   /'
    if grep -qE "SCRIPT ERROR|Parse Error|Compile Error" "$log"; then
        echo "   ❌ erreurs de script :"
        grep -E "SCRIPT ERROR|Parse Error|Compile Error" -A2 "$log" | sed 's/^/      /'
        FAILED=1
    fi
    result="$(grep -E "^ROULETTE_TEST_RESULT:" "$log" | tail -1)"
    if [[ "$result" == *": OK "* ]]; then
        echo "   ✅ ${result#ROULETTE_TEST_RESULT: }"
    else
        echo "   ❌ ${result:-pas de ligne ROULETTE_TEST_RESULT (crash/timeout)}"
        [[ -z "$result" ]] && tail -15 "$log" | sed 's/^/      /'
        FAILED=1
    fi
done

exit $FAILED
