#!/bin/bash
# scripts/dev/test_bomb.sh
#
# « La patate chaude » entre deux instances headless (ENet localhost) — voir
# res://scripts/dev/bomb_test.gd : un appel (voix en tonalité de test) tient
# tout le jeu ; le client a la bombe, ouvre sa porte puis celle de l'hôte
# (permis dans ce jeu seulement), entre et la lui donne de près ; elle
# explose chez l'hôte, le client à côté brûle aussi (souffle) : {hôte -3, client -3}. On se fie à la ligne
# BOMB_TEST_RESULT plutôt qu'au code de sortie (segfault EOS possible).
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.." || exit 1

source scripts/dev/godot_bin.sh
if ! GODOT="$(resolve_godot)"; then
    echo "❌ Godot introuvable. Définis GODOT_BIN."
    exit 2
fi

LOG_DIR="$(mktemp -d "${TMPDIR:-/tmp}/bomb_test.XXXXXX")"
trap 'rm -rf "$LOG_DIR"' EXIT

run_role() {
    ( timeout 80 "$GODOT" --headless --path . res://scripts/dev/bomb_test.tscn -- --role="$1" \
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
    grep -E "^\[(bomb_test)" "$log" | sed 's/^/   /'
    if grep -qE "SCRIPT ERROR|Parse Error|Compile Error" "$log"; then
        echo "   ❌ erreurs de script :"
        grep -E "SCRIPT ERROR|Parse Error|Compile Error" -A2 "$log" | head -12 | sed 's/^/      /'
        FAILED=1
    fi
    result="$(grep -E "^BOMB_TEST_RESULT:" "$log" | tail -1)"
    if [[ "$result" == *": OK "* ]]; then
        echo "   ✅ ${result#BOMB_TEST_RESULT: }"
    else
        echo "   ❌ ${result:-pas de ligne BOMB_TEST_RESULT (crash/timeout)}"
        [[ -z "$result" ]] && tail -20 "$log" | sed 's/^/      /'
        FAILED=1
    fi
done

exit $FAILED
