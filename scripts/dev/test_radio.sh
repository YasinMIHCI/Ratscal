#!/bin/bash
# scripts/dev/test_radio.sh
#
# Test du mini-jeu « La radio » entre deux instances headless (hôte + client)
# sur ENet localhost — voir res://scripts/dev/radio_test.gd : l'appel du salon
# coupé à l'entrée, chambres secrètes, téléphone anonyme (aucun peer id reçu,
# pas de table secrète avant 0:00), appel par chambre avec la voix déguisée
# (tonalité de test mesurée), réponse juste = +5, l'appel du jeu tient jusqu'au
# salon. On se fie à la ligne RADIO_TEST_RESULT plutôt qu'au code de sortie
# (segfault EOS possible à la fermeture), comme test_call.sh.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.." || exit 1

source scripts/dev/godot_bin.sh
if ! GODOT="$(resolve_godot)"; then
    echo "❌ Godot introuvable. Définis GODOT_BIN."
    exit 2
fi

LOG_DIR="$(mktemp -d "${TMPDIR:-/tmp}/radio_test.XXXXXX")"
trap 'rm -rf "$LOG_DIR"' EXIT

run_role() {
    ( timeout 85 "$GODOT" --headless --path . res://scripts/dev/radio_test.tscn -- --role="$1" \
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
    grep -E "^\[(radio_test)" "$log" | sed 's/^/   /'
    if grep -qE "SCRIPT ERROR|Parse Error|Compile Error" "$log"; then
        echo "   ❌ erreurs de script :"
        grep -E "SCRIPT ERROR|Parse Error|Compile Error" -A2 "$log" | sed 's/^/      /'
        FAILED=1
    fi
    result="$(grep -E "^RADIO_TEST_RESULT:" "$log" | tail -1)"
    if [[ "$result" == *": OK "* ]]; then
        echo "   ✅ ${result#RADIO_TEST_RESULT: }"
    else
        echo "   ❌ ${result:-pas de ligne RADIO_TEST_RESULT (crash/timeout)}"
        [[ -z "$result" ]] && tail -15 "$log" | sed 's/^/      /'
        FAILED=1
    fi
done

exit $FAILED
