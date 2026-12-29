#!/bin/bash
# scripts/dev/check_parallel.sh [--jobs N] [--offline|--net] [motif...]
#
# Les mêmes vérifications que check_project.sh, mais lancées en parallèle :
# import puis compilation seuls (les autres en dépendent), ensuite tous les
# tests, chacun dans ses propres processus. C'est sûr : chaque test réseau a
# son port (const PORT de *_test.gd), et en headless rien n'écrit
# user://settings.cfg.
#
#   --jobs N   processus Godot en même temps (défaut 8 ; un test à deux
#              instances en compte 2, test_three.sh 3). ~150-300 Mo chacun.
#   --offline  seulement les tests à une instance ; --net : les autres.
#   motif      seulement les tests dont le nom contient un des motifs.
#
# Un test qui échoue est relancé SEUL une fois : s'il passe alors, il est
# marqué ⚠️ (sensible à la charge, pas une régression) — jamais caché.
# Les logs restent dans $OUT (affiché) jusqu'au prochain lancement.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.." || exit 1
source scripts/dev/godot_bin.sh
GODOT="$(resolve_godot)" || { echo "❌ Godot introuvable (GODOT_BIN)."; exit 2; }
export GODOT GODOT_BIN="$GODOT"

MAX=8; KIND=all; FILTERS=()
while [[ $# -gt 0 ]]; do
    case "$1" in
        --jobs) MAX="$2"; shift ;;
        --offline) KIND=offline ;;
        --net) KIND=net ;;
        *) FILTERS+=("$1") ;;
    esac
    shift
done

OUT="${TMPDIR:-/tmp}/ratscal_check_$$"; mkdir -p "$OUT"
ERR='SCRIPT ERROR|Parse Error|Compile Error|Failed to load script'
T0=$SECONDS

# --- Import + compilation (tout le reste en dépend) -------------------------
( timeout 300 "$GODOT" --headless --path . --import --quit >"$OUT/import.log" 2>&1; exit $? ) 2>/dev/null
if grep -qE "Error loading extension|Can't open dynamic library" "$OUT/import.log"; then
    echo "❌ Une GDExtension n'a pas pu être chargée (voir $OUT/import.log)"; exit 1
fi
( timeout 300 "$GODOT" --headless --path . res://scripts/dev/compile_check.tscn >"$OUT/compile.log" 2>&1; exit $? ) 2>/dev/null
line="$(grep -E '^COMPILE_CHECK_RESULT:' "$OUT/compile.log" | tail -1)"
if [[ "$line" != *": OK "* ]]; then
    echo "❌ Compilation : ${line:-pas de résultat}"; grep -E "$ERR" -A2 "$OUT/compile.log" | head -40; exit 1
fi
echo "✅ Compilation : ${line#COMPILE_CHECK_RESULT: } ($((SECONDS - T0)) s)"

# --- La liste : nom, poids (processus), délai max ---------------------------
OFFLINE=""
for f in scripts/dev/*_test.gd; do
    n="$(basename "$f" .gd)"
    # Le plus long, en quatre morceaux côte à côte.
    if [[ "$n" == interaction_test ]]; then
        for k in 1 2 3 4; do OFFLINE+="$n@${k}of4:1:240 "; done
        continue
    fi
    if [[ "$n" == party_test ]]; then  # une étape longue par jeu
        for k in 1 2 3; do OFFLINE+="$n@${k}of3:1:240 "; done
        continue
    fi
    # À une instance = sans rôle hôte / client.
    grep -q -- '--role' "$f" || OFFLINE+="$n:1:240 "
done
NET=""
for f in scripts/dev/test_*.sh; do
    n="$(basename "$f" .sh)"
    [[ "$n" == test_two_peers ]] && continue
    w=2; [[ "$n" =~ ^test_(three|imitator|heist|truth|ghost)$ ]] && w=3
    [[ "$n" == test_undercover ]] && w=4
    NET+="$n:$w:240 "
done
JOBS="boot:1:120 "
[[ $KIND != net ]] && JOBS+="$OFFLINE"
[[ $KIND != offline ]] && JOBS+="$NET"

run_one() {  # nom délai -> 0/1, log $OUT/<nom>.log, durée $OUT/<nom>.time
    local n="$1" secs="$2" log="$OUT/$1.log" t=$SECONDS ok=1
    case "$n" in
        boot)
            ( timeout "$secs" "$GODOT" --headless --path . --quit-after 30 >"$log" 2>&1; exit $? ) 2>/dev/null
            grep -qE "$ERR" "$log" || ok=0 ;;
        test_*)
            timeout "$secs" bash "scripts/dev/$n.sh" >"$log" 2>&1 && ok=0 ;;
        *)
            local shard=(); [[ "$n" == *@* ]] && shard=(-- "--shard=${n#*@}")
            ( timeout "$secs" "$GODOT" --headless --path . "res://scripts/dev/${n%@*}.tscn" "${shard[@]}" >"$log" 2>&1; exit $? ) 2>/dev/null
            grep -qE '^[A-Z_]+_RESULT: OK' "$log" && ! grep -qE "$ERR" "$log" && ok=0 ;;
    esac
    echo $((SECONDS - t)) >"$OUT/$n.time"
    return $ok
}

report() {  # nom préfixe
    local n="$1"
    local r; r="$(grep -hE '_RESULT: ' "$OUT/$n.log" | tail -1 | sed -E 's/^[^:]*: //' | cut -c1-110)"
    echo "$2 $n ($(cat "$OUT/$n.time") s) $r"
}

declare -A PID_NAME PID_W
load=0; FAILED=()
reap() {
    local p
    wait -n "${!PID_NAME[@]}" 2>/dev/null
    for p in "${!PID_NAME[@]}"; do
        if ! kill -0 "$p" 2>/dev/null; then
            if wait "$p"; then report "${PID_NAME[$p]}" "✅"; else report "${PID_NAME[$p]}" "✗ "; FAILED+=("${PID_NAME[$p]}"); fi
            load=$((load - PID_W[$p])); unset "PID_NAME[$p]" "PID_W[$p]"
        fi
    done
}
for j in $JOBS; do
    IFS=: read -r n w secs <<<"$j"
    if [[ ${#FILTERS[@]} -gt 0 ]]; then
        hit=0; for f in "${FILTERS[@]}"; do [[ "$n" == *"$f"* ]] && hit=1; done
        [[ $hit -eq 0 ]] && continue
    fi
    while (( load > 0 && load + w > MAX )); do reap; done
    run_one "$n" "$secs" &
    PID_NAME[$!]="$n"; PID_W[$!]=$w; load=$((load + w))
done
while (( load > 0 )); do reap; done

# --- Les échecs, relancés seuls ---------------------------------------------
BAD=0
for n in "${FAILED[@]:-}"; do
    [[ -z "$n" ]] && continue
    cp "$OUT/$n.log" "$OUT/$n.parallel.log"
    if run_one "$n" 240; then
        report "$n" "⚠️  passe seul, a échoué sous charge :"
    else
        report "$n" "❌"; BAD=1
        grep -E "$ERR|❌|FAIL|ECHEC" -A2 "$OUT/$n.log" | head -25 | sed 's/^/     /'
    fi
done
echo "--- $((SECONDS - T0)) s, logs : $OUT"
exit $BAD
