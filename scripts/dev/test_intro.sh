#!/bin/bash
# scripts/dev/test_intro.sh
#
# Cinématique d'intro entre deux instances headless (ENet localhost) — voir
# res://scripts/dev/intro_net_test.gd : un appel (voix en tonalité de test)
# tient pendant tout le test ; 1) le client passe la cinématique, l'hôte la
# regarde jusqu'au bout : le premier tour attend la fin de l'hôte ; 2) limite
# de sécurité de 6 s : l'hôte passe, le client regarde, le tour démarre quand
# même et coupe la cinématique du client. On se fie à la ligne
# INTRO_NET_TEST_RESULT plutôt qu'au code de sortie (segfault EOS possible à
# la fermeture).
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.." || exit 1

source scripts/dev/godot_bin.sh
if ! GODOT="$(resolve_godot)"; then
    echo "❌ Godot introuvable. Définis GODOT_BIN."
    exit 2
fi

LOG_DIR="$(mktemp -d "${TMPDIR:-/tmp}/intro_test.XXXXXX")"
trap 'rm -rf "$LOG_DIR"' EXIT

run_role() {
    ( timeout 95 "$GODOT" --headless --path . res://scripts/dev/intro_net_test.tscn -- --role="$1" \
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
    grep -E "^\[(intro_net_test|Intro|GameManager)" "$log" | sed 's/^/   /'
    if grep -qE "SCRIPT ERROR|Parse Error|Compile Error" "$log"; then
        echo "   ❌ erreurs de script :"
        grep -E "SCRIPT ERROR|Parse Error|Compile Error" -A2 "$log" | head -12 | sed 's/^/      /'
        FAILED=1
    fi
    result="$(grep -E "^INTRO_NET_TEST_RESULT:" "$log" | tail -1)"
    if [[ "$result" == *": OK "* ]]; then
        echo "   ✅ ${result#INTRO_NET_TEST_RESULT: }"
    else
        echo "   ❌ ${result:-pas de ligne INTRO_NET_TEST_RESULT (crash/timeout)}"
        [[ -z "$result" ]] && tail -20 "$log" | sed 's/^/      /'
        FAILED=1
    fi
done

exit $FAILED
