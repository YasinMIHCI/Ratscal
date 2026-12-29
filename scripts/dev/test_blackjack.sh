#!/bin/bash
# scripts/dev/test_blackjack.sh
#
# « Le Black Jack du rat » entre deux instances headless (ENet localhost) —
# voir res://scripts/dev/blackjack_test.gd : un appel tient tout le jeu ; le
# client propose son 8 à l'hôte, l'hôte donne son 10 depuis sa fiche, tire
# (19), les deux restent : égalité 19-19, +3 chacun. Les mains ne passent
# jamais dans l'état synchronisé avant la fin.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.." || exit 1

source scripts/dev/godot_bin.sh
if ! GODOT="$(resolve_godot)"; then
    echo "❌ Godot introuvable. Définis GODOT_BIN."
    exit 2
fi

LOG_DIR="$(mktemp -d "${TMPDIR:-/tmp}/blackjack_test.XXXXXX")"
trap 'rm -rf "$LOG_DIR"' EXIT

run_role() {
    ( timeout 70 "$GODOT" --headless --path . res://scripts/dev/blackjack_test.tscn -- --role="$1" \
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
    grep -E "^\[(blackjack_test)" "$log" | sed 's/^/   /'
    if grep -qE "SCRIPT ERROR|Parse Error|Compile Error" "$log"; then
        echo "   ❌ erreurs de script :"
        grep -E "SCRIPT ERROR|Parse Error|Compile Error" -A2 "$log" | head -12 | sed 's/^/      /'
        FAILED=1
    fi
    result="$(grep -E "^BLACKJACK_TEST_RESULT:" "$log" | tail -1)"
    if [[ "$result" == *": OK "* ]]; then
        echo "   ✅ ${result#BLACKJACK_TEST_RESULT: }"
    else
        echo "   ❌ ${result:-pas de ligne BLACKJACK_TEST_RESULT (crash/timeout)}"
        [[ -z "$result" ]] && tail -20 "$log" | sed 's/^/      /'
        FAILED=1
    fi
done

exit $FAILED
