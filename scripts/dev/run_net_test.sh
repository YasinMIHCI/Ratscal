#!/bin/bash
# scripts/dev/run_net_test.sh <scène de test> [nombre de clients]
#
# Lance un test à plusieurs instances headless (hôte + clients, ENet
# localhost) écrit avec net_test_base.gd, et lit leurs lignes
# NET_TEST_RESULT. Chaque test a son petit test_*.sh qui l'appelle.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.." || exit 1
source scripts/dev/godot_bin.sh
GODOT="$(resolve_godot)" || { echo "❌ Godot introuvable (GODOT_BIN)."; exit 2; }

TEST="$1"; CLIENTS="${2:-1}"
LOG_DIR="$(mktemp -d "${TMPDIR:-/tmp}/$TEST.XXXXXX")"
trap 'rm -rf "$LOG_DIR"' EXIT

ROLES=(host client); for ((i = 2; i <= CLIENTS; i++)); do ROLES+=("client$i"); done
TONES=(440 660 880 550 770)
PIDS=()
for i in "${!ROLES[@]}"; do
    r="${ROLES[$i]}"
    ( timeout 95 "$GODOT" --headless --path . "res://scripts/dev/$TEST.tscn" -- --role="$r" \
        --voice-test-tone="${TONES[$i]}" --voice-test-rate=48000 >"$LOG_DIR/$r.log" 2>&1; exit $? ) 2>/dev/null &
    PIDS+=($!)
    [[ $i == 0 ]] && sleep 1
done
# Une erreur de script bloquerait les autres jusqu'au délai : on s'arrête là.
while kill -0 "${PIDS[@]}" 2>/dev/null || jobs -r | grep -q .; do
    if grep -qE "SCRIPT ERROR|Parse Error|Compile Error" "$LOG_DIR"/*.log 2>/dev/null; then
        sleep 2
        for p in "${PIDS[@]}"; do pkill -P "$p" 2>/dev/null || kill "$p" 2>/dev/null; done
        break
    fi
    sleep 0.5
done
wait "${PIDS[@]}" 2>/dev/null

FAILED=0
for r in "${ROLES[@]}"; do
    log="$LOG_DIR/$r.log"
    echo "=== $r"
    if grep -qE "SCRIPT ERROR|Parse Error|Compile Error" "$log"; then
        echo "   ❌ erreurs de script :"
        grep -E "SCRIPT ERROR|Parse Error|Compile Error" -A3 "$log" | head -24 | sed 's/^/      /'
        FAILED=1
    fi
    result="$(grep -E "^NET_TEST_RESULT:" "$log" | tail -1)"
    if [[ "$result" == *": OK "* ]]; then
        echo "   ✅ ${result#NET_TEST_RESULT: }"
    else
        grep -E "^\[net_test" "$log" | sed 's/^/   /'
        echo "   ❌ ${result:-pas de résultat (plantage ou délai)}"
        FAILED=1
    fi
done
exit $FAILED
