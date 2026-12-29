#!/bin/bash
# scripts/dev/test_pair_impair.sh
#
# Test du mini-jeu « Pair ou impair » (deux manches dans la maison : les deux
# sortent = pair, un seul sort = impair, requête tardive refusée) entre deux
# instances headless (hôte + client) sur ENet localhost — voir
# res://scripts/dev/pair_impair_test.gd. Un appel (voix en tonalité de test)
# est en cours pendant les deux manches. On se fie à la ligne
# PAIR_IMPAIR_TEST_RESULT plutôt qu'au code de sortie (segfault EOS possible à la
# fermeture), comme test_call.sh.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.." || exit 1

source scripts/dev/godot_bin.sh
if ! GODOT="$(resolve_godot)"; then
    echo "❌ Godot introuvable. Définis GODOT_BIN."
    exit 2
fi

LOG_DIR="$(mktemp -d "${TMPDIR:-/tmp}/pair_impair_test.XXXXXX")"
trap 'rm -rf "$LOG_DIR"' EXIT

run_role() {
    ( timeout 70 "$GODOT" --headless --path . res://scripts/dev/pair_impair_test.tscn -- --role="$1" \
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
    grep -E "^\[(pair_impair_test|House)" "$log" | sed 's/^/   /'
    if grep -qE "SCRIPT ERROR|Parse Error|Compile Error" "$log"; then
        echo "   ❌ erreurs de script :"
        grep -E "SCRIPT ERROR|Parse Error|Compile Error" -A2 "$log" | sed 's/^/      /'
        FAILED=1
    fi
    result="$(grep -E "^PAIR_IMPAIR_TEST_RESULT:" "$log" | tail -1)"
    if [[ "$result" == *": OK "* ]]; then
        echo "   ✅ ${result#PAIR_IMPAIR_TEST_RESULT: }"
    else
        echo "   ❌ ${result:-pas de ligne PAIR_IMPAIR_TEST_RESULT (crash/timeout)}"
        [[ -z "$result" ]] && tail -15 "$log" | sed 's/^/      /'
        FAILED=1
    fi
done

exit $FAILED
