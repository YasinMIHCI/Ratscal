#!/bin/bash
# scripts/dev/test_three.sh
#
# Trois instances headless (hôte + deux clients) sur ENet localhost, à
# travers le FragmentingPeer du jeu — voir res://scripts/dev/three_test.gd :
#   - appel CLIENT <-> CLIENT (Alice appelle Bob, Bob décroche avec F), voix
#     relayée par l'hôte, tonalité de chacun mesurée chez l'autre ;
#   - état de fin de match > 1170 octets (limite d'un paquet EOS) diffusé
#     par l'hôte : les deux clients doivent le recevoir en entier.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.." || exit 1

source scripts/dev/godot_bin.sh
if ! GODOT="$(resolve_godot)"; then
    echo "❌ Godot introuvable. Définis GODOT_BIN."
    exit 2
fi

LOG_DIR="$(mktemp -d "${TMPDIR:-/tmp}/three_test.XXXXXX")"
trap 'rm -rf "$LOG_DIR"' EXIT

# run_role <role> <tonalité envoyée> <mix rate simulé> <tonalité attendue>
run_role() {
    ( timeout 50 "$GODOT" --headless --path . res://scripts/dev/three_test.tscn -- --role="$1" \
        --voice-test-tone="$2" --voice-test-rate="$3" --expect-tone="$4" \
        >"$LOG_DIR/$1.log" 2>&1; exit $? ) 2>/dev/null
}

run_role host 550 44100 0 &
HOST_PID=$!
sleep 1
run_role a 440 44100 660 &
A_PID=$!
sleep 0.5
run_role b 660 48000 440 &
B_PID=$!
wait $HOST_PID $A_PID $B_PID

FAILED=0
for role in host a b; do
    log="$LOG_DIR/$role.log"
    echo "=== $role"
    grep -E "^\[three_test" "$log" | sed 's/^/   /'
    if grep -qE "SCRIPT ERROR|Parse Error|Compile Error|Packet size exceeds" "$log"; then
        echo "   ❌ erreurs :"
        grep -E "SCRIPT ERROR|Parse Error|Compile Error|Packet size exceeds" -A2 "$log" | head -12 | sed 's/^/      /'
        FAILED=1
    fi
    result="$(grep -E "^THREE_TEST_RESULT:" "$log" | tail -1)"
    if [[ "$result" == *": OK "* ]]; then
        echo "   ✅ ${result#THREE_TEST_RESULT: }"
    else
        echo "   ❌ ${result:-pas de ligne THREE_TEST_RESULT (crash/timeout)}"
        [[ -z "$result" ]] && tail -15 "$log" | sed 's/^/      /'
        FAILED=1
    fi
done

exit $FAILED
