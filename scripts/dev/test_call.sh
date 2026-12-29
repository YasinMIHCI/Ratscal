#!/bin/bash
# scripts/dev/test_call.sh
#
# Test d'appel entre deux instances headless (hôte + client) sur ENet
# localhost — voir res://scripts/dev/call_test.gd pour le pourquoi (EOS ne
# peut pas connecter deux instances sur un même profil Windows).
#
# Vérifie : CALLING/RINGING -> IN_CALL -> IDLE des deux côtés, et le flux
# voix complet : chaque côté envoie une tonalité différente (440 / 660 Hz)
# depuis un mix rate simulé différent (44,1 / 48 kHz) et doit recevoir celle
# de l'autre, à la bonne fréquence. Comme pour check_project.sh, on se fie à
# la ligne CALL_TEST_RESULT plutôt qu'au code de sortie (segfault EOS
# possible à la fermeture).
#
# Options :
#   --exe CHEMIN   lance un jeu EXPORTÉ (ex: Build_Windows/Ratscal.exe) au
#                  lieu de l'éditeur Godot sur le projet.
#   --real-audio   vrai pilote audio (WASAPI) et VRAI micro au lieu de la
#                  tonalité de test : vérifie la capture micro réelle et le
#                  flux de paquets (pas de contrôle de fréquence possible).
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.." || exit 1

EXE=""
REAL_AUDIO=0
while [[ $# -gt 0 ]]; do
    case "$1" in
        --exe) EXE="$2"; shift 2 ;;
        --real-audio) REAL_AUDIO=1; shift ;;
        *) echo "Option inconnue : $1"; exit 2 ;;
    esac
done

if [[ -n "$EXE" ]]; then
    [[ -x "$EXE" ]] || { echo "❌ Exécutable introuvable : $EXE"; exit 2; }
    LAUNCH=("$EXE")
else
    source scripts/dev/godot_bin.sh
    if ! GODOT="$(resolve_godot)"; then
        echo "❌ Godot introuvable. Définis GODOT_BIN."
        exit 2
    fi
    LAUNCH=("$GODOT" --path .)
fi

LOG_DIR="$(mktemp -d "${TMPDIR:-/tmp}/call_test.XXXXXX")"
trap 'rm -rf "$LOG_DIR"' EXIT

# run_role <role> <tonalité envoyée> <mix rate simulé> <tonalité attendue>
run_role() {
    local engine_args=(--headless) voice_args=(--voice-test-tone="$2" --voice-test-rate="$3")
    if [[ $REAL_AUDIO -eq 1 ]]; then
        # --headless force le pilote audio Dummy ; on le remplace par le vrai.
        engine_args+=(--audio-driver WASAPI)
        voice_args=()
    fi
    # Un export release refuse un chemin de scène en argument : il passe par
    # --dev-scene (géré par main.gd) ; l'éditeur prend la scène directement.
    local scene_args=(res://scripts/dev/call_test.tscn --)
    [[ -n "$EXE" ]] && scene_args=(-- --dev-scene=res://scripts/dev/call_test.tscn)
    ( timeout 40 "${LAUNCH[@]}" "${engine_args[@]}" "${scene_args[@]}" --role="$1" \
        "${voice_args[@]}" --expect-tone="$4" \
        >"$LOG_DIR/$1.log" 2>&1; exit $? ) 2>/dev/null
}

if [[ $REAL_AUDIO -eq 1 ]]; then
    run_role host 0 0 0 &
else
    run_role host 440 44100 660 &
fi
HOST_PID=$!
sleep 1
if [[ $REAL_AUDIO -eq 1 ]]; then
    run_role client 0 0 0 &
else
    run_role client 660 48000 440 &
fi
CLIENT_PID=$!
wait $HOST_PID $CLIENT_PID

FAILED=0
for role in host client; do
    log="$LOG_DIR/$role.log"
    echo "=== $role"
    grep -E "^\[(call_test|CallManager|VoiceChannel)" "$log" | grep -v "registered peer" | sed 's/^/   /'
    if grep -qE "SCRIPT ERROR|Parse Error|Compile Error" "$log"; then
        echo "   ❌ erreurs de script :"
        grep -E "SCRIPT ERROR|Parse Error|Compile Error" -A2 "$log" | sed 's/^/      /'
        FAILED=1
    fi
    result="$(grep -E "^CALL_TEST_RESULT:" "$log" | tail -1)"
    if [[ "$result" == *": OK "* ]]; then
        echo "   ✅ ${result#CALL_TEST_RESULT: }"
    else
        echo "   ❌ ${result:-pas de ligne CALL_TEST_RESULT (crash/timeout)}"
        [[ -z "$result" ]] && tail -15 "$log" | sed 's/^/      /'
        FAILED=1
    fi
done

exit $FAILED
