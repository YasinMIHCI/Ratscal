#!/bin/bash
# scripts/dev/check_project.sh
#
# 1. Réimporte les ressources.
# 2. Compile TOUS les .gd (scripts/, autoloads/, scripts_extra/) avec les
#    autoloads actifs, via res://scripts/dev/compile_check.tscn.
# 3. Démarre la scène principale brièvement (erreurs runtime de _ready()).
# 3b. Téléphone (+ boutons, machine à sous) joués au clavier dans chaque scène
#     (interaction_test).
# 3c. Distribution des lots de la machine à sous (slot_distribution_test).
# 3d. Règle de « Pair ou impair » hors réseau (pair_impair_score_test).
# 3e. Son : bus, sons, musiques, réglages, téléphone, ambiances, pas, portes
#     (audio_test).
# 3f. Règles de « La radio » hors réseau : tirage sans point fixe, points
#     (radio_score_test).
# 3g. Règles de « La roulette russe » hors réseau : chances 17..100 %, tirs,
#     morts, recharge, survivant (roulette_rules_test).
# 3h. Règles du « Clown » hors réseau : tenues, intrus, points
#     (clown_rules_test).
# 3i. Règle de « On fait la paire » hors réseau (pair_rules_test).
# 3j. Règles du « Nombre du milieu » hors réseau (middle_rules_test).
# 3k. Règles des « Votes » hors réseau (vote_rules_test).
# 3l. Récap de fin de match : historique, pages, blocs, classement
#     (recap_test).
# 3m. Cinématique d'intro hors réseau : plans, texte de la radio, jouée
#     jusqu'au bout (fin émise une fois), maintenir pour passer, attente des
#     autres, départ d'un joueur, limite de sécurité (intro_test).
# 3n. Règles de « La patate chaude » hors réseau (bomb_rules_test).
# 3o. Règles du « Black Jack du rat » hors réseau (blackjack_rules_test).
# 3p. Règles des « Chaises musicales » hors réseau (chairs_rules_test).
# 3q. Confort de jeu (2026-11-16) : reconnexion, tours réglables, qui parle,
#     rappel « pas répondu », options d'affichage, règles dans Tab, vue
#     spectateur, fondu (qol_test).
# 4. Test d'appel + voix à deux instances, via la vraie interface du téléphone.
# 5. Maison partagée à deux instances (portes, rats, appel en cours) :
#    test_house.sh.
# 6. « Pair ou impair » à deux instances (pair, impair, requête tardive
#    refusée, appel en cours) : test_pair_impair.sh.
# 7. « La radio » à deux instances (appel coupé, téléphone anonyme, voix
#    déguisée mesurée, +5, appel tenu jusqu'au salon) : test_radio.sh.
# 8. « La roulette russe » à deux instances (voix du hall, tirs, mort, appels
#    entre morts seulement) : test_roulette.sh.
# 9. « Le clown » à deux instances (appel qui tient, tenue privée, réponses,
#    refus après 0:00) : test_clown.sh.
# 10. « On fait la paire » à deux instances (paire, choix tardif refusé,
#    appel qui tient) : test_pair.sh.
# 11. « Le nombre du milieu » à deux instances : test_middle.sh.
# 12. « Le vote » bienveillant + malveillant à deux instances : test_vote.sh.
# 13. Trois instances : appel client <-> client relayé par l'hôte, état de
#    fin de match > 1170 octets (limite EOS) reçu en entier : test_three.sh.
# 14. Menu Échap « Quitter la partie » à deux instances (le client part et
#    revient, l'hôte part et renvoie le client au menu) : test_leave.sh.
# 15. Cinématique d'intro à deux instances (le client passe, le tour attend
#    l'hôte ; limite de sécurité ; appel tenu) : test_intro.sh.
# 16. « La patate chaude » à deux instances (portes des autres, bombe
#    donnée de près, explosion, appel tenu) : test_bomb.sh.
# 17. « Le Black Jack du rat » à deux instances (échange de cartes entre
#    les fiches, tirer, rester, égalité, appel tenu) : test_blackjack.sh.
# 18. « Les chaises musicales » à deux instances (musique, s'asseoir près de
#    la chaise vérifié côté serveur, élimination, appel tenu) : test_chairs.sh.
# 19. Reconnexion en cours de match à deux instances (le client perd la
#    connexion, revient sous un nouvel id avec ses points et sa chambre,
#    attend la fin du tour, entre dans le suivant) : test_reconnect.sh.
#    --quick saute les étapes 4 à 19 (~400 s de plus sinon).
#
# Un segfault à la fermeture (EOS coupé pendant le login async lancé par
# NetworkManager._ready(), à cause du --quit précoce) est ignoré avec un
# avertissement. Tout autre code de sortie non nul fait échouer le script.
set -uo pipefail

# Toujours depuis la racine du projet (le hook PostToolUse peut l'appeler
# depuis n'importe quel répertoire).
cd "$(dirname "${BASH_SOURCE[0]}")/../.." || exit 1

# --- Binaire Godot ----------------------------------------------------------
source scripts/dev/godot_bin.sh
if ! GODOT="$(resolve_godot)"; then
    echo "❌ Godot introuvable. Définis GODOT_BIN (ex: export GODOT_BIN=\"/c/Program Files/Godot/Godot.exe\")."
    exit 2
fi

LOG_DIR="$(mktemp -d "${TMPDIR:-/tmp}/godot_check.XXXXXX")"
trap 'rm -rf "$LOG_DIR"' EXIT

# Lignes considérées comme des vraies erreurs de script.
ERROR_PATTERN='SCRIPT ERROR|Parse Error|Compile Error|Failed to load script'

# run_godot <nom> <timeout_s> <args...> — écrit le log dans $LOG_DIR/<nom>.log,
# renvoie le code de sortie de Godot (124 = timeout).
run_godot() {
    local name="$1" secs="$2"; shift 2
    # Sous-shell avec stderr coupé : masque le message "Segmentation fault"
    # que bash afficherait lui-même (le crash reste visible dans le log).
    # Le "exit $?" empêche bash de faire un exec direct du sous-shell, sinon
    # c'est le shell parent qui afficherait le message.
    ( timeout "$secs" "$GODOT" --headless --path . "$@" >"$LOG_DIR/$name.log" 2>&1; exit $? ) 2>/dev/null
}

is_crash() {
    grep -q "Program crashed with signal" "$1"
}

print_errors() {
    grep -E "$ERROR_PATTERN" -A2 "$1" | head -40
}

FAILED=0

# --- 1. Import --------------------------------------------------------------
# Les erreurs de script affichées ici sont ignorées : l'import parse TOUS les
# .gd, y compris ceux parkés (scripts/server.gd). C'est l'étape 2 qui juge
# les scripts, avec sa liste KNOWN_BROKEN explicite.
run_godot import 120 --import --quit
code=$?
if [[ $code -ne 0 ]] && ! is_crash "$LOG_DIR/import.log"; then
    echo "❌ L'import a échoué (code $code) :"
    tail -20 "$LOG_DIR/import.log"
    FAILED=1
fi

# Une GDExtension qui ne charge pas (GD-EOS) fait échouer TOUS les scripts qui
# utilisent ses types : on s'arrête ici avec la vraie cause plutôt que des
# centaines d'erreurs de parse en cascade.
if grep -qE "Error loading extension|Can't open dynamic library" "$LOG_DIR/import.log"; then
    echo "❌ Une GDExtension n'a pas pu être chargée :"
    grep -E "Can't open dynamic library|Error loading extension" "$LOG_DIR/import.log" | sed 's/^/   /'
    if grep -q "Error 4551" "$LOG_DIR/import.log"; then
        echo "   → Erreur 4551 : Windows (Smart App Control / contrôle d'application) bloque cette DLL non signée."
        echo "     Ce n'est pas un problème de code ; voir Sécurité Windows > Contrôle des applications et du navigateur."
    fi
    exit 1
fi

# --- 2. Compilation de tous les scripts, autoloads actifs -------------------
run_godot compile 60 res://scripts/dev/compile_check.tscn
code=$?
result_line="$(grep -E "^COMPILE_CHECK_RESULT:" "$LOG_DIR/compile.log" | tail -1)"
grep -E "^\[compile_check\] SKIP" "$LOG_DIR/compile.log" | sed 's/^/   ⏭  /'
if [[ -z "$result_line" ]]; then
    # Pas de ligne de résultat : Godot est mort (ou a timeout) AVANT la fin.
    echo "❌ Le compile-check n'est pas allé au bout (code $code) :"
    print_errors "$LOG_DIR/compile.log"
    tail -20 "$LOG_DIR/compile.log"
    FAILED=1
elif [[ "$result_line" == *": OK "* ]]; then
    echo "✅ Compilation : ${result_line#COMPILE_CHECK_RESULT: } scripts"
    if is_crash "$LOG_DIR/compile.log"; then
        echo "   ⚠️  segfault à la fermeture ignoré (shutdown EOS, check déjà terminé)"
    fi
else
    echo "❌ Compilation : ${result_line#COMPILE_CHECK_RESULT: }"
    print_errors "$LOG_DIR/compile.log"
    FAILED=1
fi

# --- 3. Boot de la scène principale -----------------------------------------
run_godot boot 30 --quit-after 30
code=$?
if grep -qE "$ERROR_PATTERN" "$LOG_DIR/boot.log"; then
    echo "❌ Erreurs au boot :"
    print_errors "$LOG_DIR/boot.log"
    FAILED=1
elif [[ $code -eq 124 ]]; then
    echo "❌ Le boot a dépassé le timeout (30s)."
    FAILED=1
elif [[ $code -ne 0 ]]; then
    if is_crash "$LOG_DIR/boot.log" && grep -q "\[NetworkManager\] EOS initialise" "$LOG_DIR/boot.log"; then
        echo "✅ Boot propre"
        echo "   ⚠️  segfault à la fermeture ignoré (shutdown EOS pendant le login async)"
    else
        echo "❌ Le boot a échoué (code $code) :"
        tail -20 "$LOG_DIR/boot.log"
        FAILED=1
    fi
else
    echo "✅ Boot propre"
fi

# --- 3b. Gameplay de base : téléphone (+ boutons) dans chaque scène -------
run_godot interaction 240 res://scripts/dev/interaction_test.tscn
result_line="$(grep -E "^INTERACTION_TEST_RESULT:" "$LOG_DIR/interaction.log" | tail -1)"
if [[ "$result_line" == *": OK "* ]]; then
    echo "✅ Interactions : ${result_line#INTERACTION_TEST_RESULT: OK }"
else
    echo "❌ Interactions : ${result_line:-pas de résultat (crash/timeout)}"
    print_errors "$LOG_DIR/interaction.log"
    FAILED=1
fi

# --- 3c. Machine à sous : distribution des lots -----------------------------
run_godot distribution 60 res://scripts/dev/slot_distribution_test.tscn
result_line="$(grep -E "^SLOT_DISTRIBUTION_RESULT:" "$LOG_DIR/distribution.log" | tail -1)"
if [[ "$result_line" == *": OK "* ]]; then
    echo "✅ Lots de la machine à sous : ${result_line#SLOT_DISTRIBUTION_RESULT: OK }" | cut -c1-140
else
    echo "❌ Lots de la machine à sous : ${result_line:-pas de résultat (crash/timeout)}"
    print_errors "$LOG_DIR/distribution.log"
    FAILED=1
fi

# --- 3d. Pair ou impair : la règle (fonction pure du serveur) ---------------
run_godot pair_score 60 res://scripts/dev/pair_impair_score_test.tscn
result_line="$(grep -E "^PAIR_IMPAIR_SCORE_RESULT:" "$LOG_DIR/pair_score.log" | tail -1)"
if [[ "$result_line" == *": OK "* ]]; then
    echo "✅ Règle de Pair ou impair : ${result_line#PAIR_IMPAIR_SCORE_RESULT: OK }"
else
    echo "❌ Règle de Pair ou impair : ${result_line:-pas de résultat (crash/timeout)}"
    print_errors "$LOG_DIR/pair_score.log"
    FAILED=1
fi

# --- 3e. Son (AudioManager, ambiances, téléphone, pas, portes) -------------
run_godot audio 90 res://scripts/dev/audio_test.tscn
result_line="$(grep -E "^AUDIO_TEST_RESULT:" "$LOG_DIR/audio.log" | tail -1)"
if [[ "$result_line" == *": OK "* ]]; then
    echo "✅ Son : ${result_line#AUDIO_TEST_RESULT: OK }" | cut -c1-200
else
    echo "❌ Son : ${result_line:-pas de résultat (crash/timeout)}"
    print_errors "$LOG_DIR/audio.log"
    FAILED=1
fi

# --- 3f. La radio : tirage + points (fonctions pures du serveur) -----------
run_godot radio_score 60 res://scripts/dev/radio_score_test.tscn
result_line="$(grep -E "^RADIO_SCORE_RESULT:" "$LOG_DIR/radio_score.log" | tail -1)"
if [[ "$result_line" == *": OK "* ]]; then
    echo "✅ Règles de La radio : ${result_line#RADIO_SCORE_RESULT: OK }"
else
    echo "❌ Règles de La radio : ${result_line:-pas de résultat (crash/timeout)}"
    print_errors "$LOG_DIR/radio_score.log"
    FAILED=1
fi

# --- 3g. La roulette russe : règles (fonctions pures du serveur) -----------
run_godot roulette_rules 120 res://scripts/dev/roulette_rules_test.tscn
result_line="$(grep -E "^ROULETTE_RULES_RESULT:" "$LOG_DIR/roulette_rules.log" | tail -1)"
if [[ "$result_line" == *": OK "* ]]; then
    echo "✅ Règles de la roulette russe : ${result_line#ROULETTE_RULES_RESULT: OK }" | cut -c1-220
else
    echo "❌ Règles de la roulette russe : ${result_line:-pas de résultat (crash/timeout)}"
    print_errors "$LOG_DIR/roulette_rules.log"
    FAILED=1
fi

# --- 3h. Le clown : règles (fonctions pures du serveur) --------------------
run_godot clown_rules 120 res://scripts/dev/clown_rules_test.tscn
result_line="$(grep -E "^CLOWN_RULES_RESULT:" "$LOG_DIR/clown_rules.log" | tail -1)"
if [[ "$result_line" == *": OK "* ]]; then
    echo "✅ Règles du clown : ${result_line#CLOWN_RULES_RESULT: OK }" | cut -c1-220
else
    echo "❌ Règles du clown : ${result_line:-pas de résultat (crash/timeout)}"
    print_errors "$LOG_DIR/clown_rules.log"
    FAILED=1
fi

# --- 3i. On fait la paire : règle (fonction pure du serveur) ---------------
run_godot pair_rules 120 res://scripts/dev/pair_rules_test.tscn
result_line="$(grep -E "^PAIR_RULES_RESULT:" "$LOG_DIR/pair_rules.log" | tail -1)"
if [[ "$result_line" == *": OK "* ]]; then
    echo "✅ Règle de On fait la paire : ${result_line#PAIR_RULES_RESULT: OK }" | cut -c1-220
else
    echo "❌ Règle de On fait la paire : ${result_line:-pas de résultat (crash/timeout)}"
    print_errors "$LOG_DIR/pair_rules.log"
    FAILED=1
fi

# --- 3j. Le nombre du milieu : règles (fonctions pures du serveur) ---------
run_godot middle_rules 120 res://scripts/dev/middle_rules_test.tscn
result_line="$(grep -E "^MIDDLE_RULES_RESULT:" "$LOG_DIR/middle_rules.log" | tail -1)"
if [[ "$result_line" == *": OK "* ]]; then
    echo "✅ Règles du nombre du milieu : ${result_line#MIDDLE_RULES_RESULT: OK }" | cut -c1-220
else
    echo "❌ Règles du nombre du milieu : ${result_line:-pas de résultat (crash/timeout)}"
    print_errors "$LOG_DIR/middle_rules.log"
    FAILED=1
fi

# --- 3k. Les votes : règles (fonctions pures du serveur) -------------------
run_godot vote_rules 120 res://scripts/dev/vote_rules_test.tscn
result_line="$(grep -E "^VOTE_RULES_RESULT:" "$LOG_DIR/vote_rules.log" | tail -1)"
if [[ "$result_line" == *": OK "* ]]; then
    echo "✅ Règles des votes : ${result_line#VOTE_RULES_RESULT: OK }" | cut -c1-220
else
    echo "❌ Règles des votes : ${result_line:-pas de résultat (crash/timeout)}"
    print_errors "$LOG_DIR/vote_rules.log"
    FAILED=1
fi

# --- 3l. Récap de fin de match ---------------------------------------------
run_godot recap 120 res://scripts/dev/recap_test.tscn
result_line="$(grep -E "^RECAP_TEST_RESULT:" "$LOG_DIR/recap.log" | tail -1)"
if [[ "$result_line" == *": OK "* ]]; then
    echo "✅ Récap de fin de match : ${result_line#RECAP_TEST_RESULT: OK }" | cut -c1-220
else
    echo "❌ Récap de fin de match : ${result_line:-pas de résultat (crash/timeout)}"
    print_errors "$LOG_DIR/recap.log"
    FAILED=1
fi

# --- 3r. Refonte « juice » (hors réseau) ------------------------------------
run_godot juice 120 res://scripts/dev/juice_test.tscn

result_line="$(grep -E "^JUICE_TEST_RESULT:" "$LOG_DIR/juice.log" | tail -1)"
if [[ "$result_line" == *": OK "* ]]; then
    echo "✅ Effets, événements, profil : ${result_line#JUICE_TEST_RESULT: OK }" | cut -c1-260
else
    echo "❌ Effets, événements, profil : ${result_line:-pas de résultat (crash/timeout)}"
    print_errors "$LOG_DIR/juice.log"
    FAILED=1
fi

# --- 3t. Décompte des points (hors réseau) ---
run_godot score_fx 120 res://scripts/dev/score_fx_test.tscn

result_line="$(grep -E "_RESULT:" "$LOG_DIR/score_fx.log" | tail -1)"
if [[ "$result_line" == *": OK"* ]]; then
    echo "✅ Décompte des points : ${result_line#*: OK }" | cut -c1-260
else
    echo "❌ Décompte des points : ${result_line:-pas de résultat (crash/timeout)}"
    print_errors "$LOG_DIR/score_fx.log"
    FAILED=1
fi

# --- 3u. Pousser les autres (hors réseau) ---
run_godot shove 120 res://scripts/dev/shove_test.tscn

result_line="$(grep -E "_RESULT:" "$LOG_DIR/shove.log" | tail -1)"
if [[ "$result_line" == *": OK"* ]]; then
    echo "✅ Pousser les autres : ${result_line#*: OK }" | cut -c1-260
else
    echo "❌ Pousser les autres : ${result_line:-pas de résultat (crash/timeout)}"
    print_errors "$LOG_DIR/shove.log"
    FAILED=1
fi

# --- 3v. Règles des cinq jeux du 2026-12-29 (hors réseau) ---
run_godot party_rules 120 res://scripts/dev/party_rules_test.tscn

result_line="$(grep -E "_RESULT:" "$LOG_DIR/party_rules.log" | tail -1)"
if [[ "$result_line" == *": OK"* ]]; then
    echo "✅ Règles des cinq jeux du 2026-12-29 : ${result_line#*: OK }" | cut -c1-260
else
    echo "❌ Règles des cinq jeux du 2026-12-29 : ${result_line:-pas de résultat (crash/timeout)}"
    print_errors "$LOG_DIR/party_rules.log"
    FAILED=1
fi

# --- 3w. Les cinq jeux du 2026-12-29, joués (hors réseau) ---
run_godot party 240 res://scripts/dev/party_test.tscn

result_line="$(grep -E "_RESULT:" "$LOG_DIR/party.log" | tail -1)"
if [[ "$result_line" == *": OK"* ]]; then
    echo "✅ Les cinq jeux du 2026-12-29, joués : ${result_line#*: OK }" | cut -c1-260
else
    echo "❌ Les cinq jeux du 2026-12-29, joués : ${result_line:-pas de résultat (crash/timeout)}"
    print_errors "$LOG_DIR/party.log"
    FAILED=1
fi

# --- 3s. Défauts trouvés par la relecture du 2026-12-29 (hors réseau) ------
run_godot review 120 res://scripts/dev/review_test.tscn

result_line="$(grep -E "^REVIEW_TEST_RESULT:" "$LOG_DIR/review.log" | tail -1)"
if [[ "$result_line" == *": OK "* ]]; then
    echo "✅ Défauts de la relecture : ${result_line#REVIEW_TEST_RESULT: OK }" | cut -c1-260
else
    echo "❌ Défauts de la relecture : ${result_line:-pas de résultat (crash/timeout)}"
    print_errors "$LOG_DIR/review.log"
    FAILED=1
fi

# --- 3q. Confort de jeu (hors réseau) ---------------------------------------
run_godot qol 120 res://scripts/dev/qol_test.tscn
result_line="$(grep -E "^QOL_TEST_RESULT:" "$LOG_DIR/qol.log" | tail -1)"
if [[ "$result_line" == *": OK "* ]]; then
    echo "✅ Confort de jeu : ${result_line#QOL_TEST_RESULT: OK }" | cut -c1-260
else
    echo "❌ Confort de jeu : ${result_line:-pas de résultat (crash/timeout)}"
    print_errors "$LOG_DIR/qol.log"
    FAILED=1
fi

# --- 3m. Cinématique d'intro (hors réseau) ---------------------------------
run_godot intro 150 res://scripts/dev/intro_test.tscn
result_line="$(grep -E "^INTRO_TEST_RESULT:" "$LOG_DIR/intro.log" | tail -1)"
if [[ "$result_line" == *": OK "* ]]; then
    echo "✅ Cinématique d'intro : ${result_line#INTRO_TEST_RESULT: OK }" | cut -c1-240
else
    echo "❌ Cinématique d'intro : ${result_line:-pas de résultat (crash/timeout)}"
    print_errors "$LOG_DIR/intro.log"
    FAILED=1
fi

# --- 3n. La patate chaude : règles (fonctions pures du serveur) -----------
run_godot bomb_rules 120 res://scripts/dev/bomb_rules_test.tscn
result_line="$(grep -E "^BOMB_RULES_RESULT:" "$LOG_DIR/bomb_rules.log" | tail -1)"
if [[ "$result_line" == *": OK "* ]]; then
    echo "✅ Règles de la patate chaude : ${result_line#BOMB_RULES_RESULT: OK }" | cut -c1-220
else
    echo "❌ Règles de la patate chaude : ${result_line:-pas de résultat (crash/timeout)}"
    print_errors "$LOG_DIR/bomb_rules.log"
    FAILED=1
fi

# --- 3o. Le Black Jack du rat : règles (fonctions pures du serveur) -------
run_godot blackjack_rules 120 res://scripts/dev/blackjack_rules_test.tscn
result_line="$(grep -E "^BLACKJACK_RULES_RESULT:" "$LOG_DIR/blackjack_rules.log" | tail -1)"
if [[ "$result_line" == *": OK "* ]]; then
    echo "✅ Règles du Black Jack du rat : ${result_line#BLACKJACK_RULES_RESULT: OK }" | cut -c1-220
else
    echo "❌ Règles du Black Jack du rat : ${result_line:-pas de résultat (crash/timeout)}"
    print_errors "$LOG_DIR/blackjack_rules.log"
    FAILED=1
fi

# --- 3p. Les chaises musicales : règles (fonctions pures du serveur) ------
run_godot chairs_rules 120 res://scripts/dev/chairs_rules_test.tscn
result_line="$(grep -E "^CHAIRS_RULES_RESULT:" "$LOG_DIR/chairs_rules.log" | tail -1)"
if [[ "$result_line" == *": OK "* ]]; then
    echo "✅ Règles des chaises musicales : ${result_line#CHAIRS_RULES_RESULT: OK }" | cut -c1-220
else
    echo "❌ Règles des chaises musicales : ${result_line:-pas de résultat (crash/timeout)}"
    print_errors "$LOG_DIR/chairs_rules.log"
    FAILED=1
fi

# --- 4. Appel + voix entre deux instances -----------------------------------
if [[ "${1:-}" == "--quick" ]]; then
    echo "⏭  Test d'appel ignoré (--quick)"
elif GODOT_BIN="$GODOT" bash scripts/dev/test_call.sh >"$LOG_DIR/call.txt" 2>&1; then
    echo "✅ Appel + voix :"
    grep -E "✅" "$LOG_DIR/call.txt" | sed 's/^ *✅ /   /'
else
    echo "❌ Test d'appel + voix échoué :"
    sed 's/^/   /' "$LOG_DIR/call.txt"
    FAILED=1
fi

# --- 5. Maison partagée (hall, portes, rats) entre deux instances ----------
if [[ "${1:-}" == "--quick" ]]; then
    echo "⏭  Test de la maison ignoré (--quick)"
elif GODOT_BIN="$GODOT" bash scripts/dev/test_house.sh >"$LOG_DIR/house.txt" 2>&1; then
    echo "✅ Maison (portes + rats + appel) :"
    grep -E "✅" "$LOG_DIR/house.txt" | sed 's/^ *✅ /   /' | cut -c1-220
else
    echo "❌ Test de la maison échoué :"
    sed 's/^/   /' "$LOG_DIR/house.txt"
    FAILED=1
fi

# --- 6. Pair ou impair entre deux instances --------------------------------
if [[ "${1:-}" == "--quick" ]]; then
    echo "⏭  Test de Pair ou impair ignoré (--quick)"
elif GODOT_BIN="$GODOT" bash scripts/dev/test_pair_impair.sh >"$LOG_DIR/pair.txt" 2>&1; then
    echo "✅ Pair ou impair (2 manches + appel) :"
    grep -E "✅" "$LOG_DIR/pair.txt" | sed 's/^ *✅ /   /' | cut -c1-220
else
    echo "❌ Test de Pair ou impair échoué :"
    sed 's/^/   /' "$LOG_DIR/pair.txt"
    FAILED=1
fi

# --- 7. La radio entre deux instances -------------------------------------
if [[ "${1:-}" == "--quick" ]]; then
    echo "⏭  Test de La radio ignoré (--quick)"
elif GODOT_BIN="$GODOT" bash scripts/dev/test_radio.sh >"$LOG_DIR/radio.txt" 2>&1; then
    echo "✅ La radio (anonymat + voix déguisée + appel) :"
    grep -E "✅" "$LOG_DIR/radio.txt" | sed 's/^ *✅ /   /' | cut -c1-240
else
    echo "❌ Test de La radio échoué :"
    sed 's/^/   /' "$LOG_DIR/radio.txt"
    FAILED=1
fi

# --- 8. La roulette russe entre deux instances ----------------------------
if [[ "${1:-}" == "--quick" ]]; then
    echo "⏭  Test de la roulette russe ignoré (--quick)"
elif GODOT_BIN="$GODOT" bash scripts/dev/test_roulette.sh >"$LOG_DIR/roulette.txt" 2>&1; then
    echo "✅ La roulette russe (voix du hall + tirs + mort + appels) :"
    grep -E "✅" "$LOG_DIR/roulette.txt" | sed 's/^ *✅ /   /' | cut -c1-240
else
    echo "❌ Test de la roulette russe échoué :"
    sed 's/^/   /' "$LOG_DIR/roulette.txt"
    FAILED=1
fi

# --- 9. Le clown entre deux instances --------------------------------------
if [[ "${1:-}" == "--quick" ]]; then
    echo "⏭  Test du clown ignoré (--quick)"
elif GODOT_BIN="$GODOT" bash scripts/dev/test_clown.sh >"$LOG_DIR/clown.txt" 2>&1; then
    echo "✅ Le clown (appel + tenue privée + réponses) :"
    grep -E "✅" "$LOG_DIR/clown.txt" | sed 's/^ *✅ /   /' | cut -c1-240
else
    echo "❌ Test du clown échoué :"
    sed 's/^/   /' "$LOG_DIR/clown.txt"
    FAILED=1
fi

# --- 10. On fait la paire entre deux instances -----------------------------
if [[ "${1:-}" == "--quick" ]]; then
    echo "⏭  Test de On fait la paire ignoré (--quick)"
elif GODOT_BIN="$GODOT" bash scripts/dev/test_pair.sh >"$LOG_DIR/pair_game.txt" 2>&1; then
    echo "✅ On fait la paire (2 manches + appel) :"
    grep -E "✅" "$LOG_DIR/pair_game.txt" | sed 's/^ *✅ /   /' | cut -c1-240
else
    echo "❌ Test de On fait la paire échoué :"
    sed 's/^/   /' "$LOG_DIR/pair_game.txt"
    FAILED=1
fi

# --- 11. Le nombre du milieu entre deux instances -------------------------
if [[ "${1:-}" == "--quick" ]]; then
    echo "⏭  Test du nombre du milieu ignoré (--quick)"
elif GODOT_BIN="$GODOT" bash scripts/dev/test_middle.sh >"$LOG_DIR/middle.txt" 2>&1; then
    echo "✅ Le nombre du milieu (2 manches + appel) :"
    grep -E "✅" "$LOG_DIR/middle.txt" | sed 's/^ *✅ /   /' | cut -c1-240
else
    echo "❌ Test du nombre du milieu échoué :"
    sed 's/^/   /' "$LOG_DIR/middle.txt"
    FAILED=1
fi

# --- 12. Les votes entre deux instances -----------------------------------
if [[ "${1:-}" == "--quick" ]]; then
    echo "⏭  Test des votes ignoré (--quick)"
elif GODOT_BIN="$GODOT" bash scripts/dev/test_vote.sh >"$LOG_DIR/vote.txt" 2>&1; then
    echo "✅ Les votes (bienveillant + malveillant + appel) :"
    grep -E "✅" "$LOG_DIR/vote.txt" | sed 's/^ *✅ /   /' | cut -c1-240
else
    echo "❌ Test des votes échoué :"
    sed 's/^/   /' "$LOG_DIR/vote.txt"
    FAILED=1
fi

# --- 13. Trois instances (client <-> client, gros paquets) ----------------
if [[ "${1:-}" == "--quick" ]]; then
    echo "⏭  Test à trois instances ignoré (--quick)"
elif GODOT_BIN="$GODOT" bash scripts/dev/test_three.sh >"$LOG_DIR/three.txt" 2>&1; then
    echo "✅ Trois joueurs (appel client <-> client + état découpé) :"
    grep -E "✅" "$LOG_DIR/three.txt" | sed 's/^ *✅ /   /' | cut -c1-240
else
    echo "❌ Test à trois instances échoué :"
    sed 's/^/   /' "$LOG_DIR/three.txt"
    FAILED=1
fi

# --- 14. Menu Échap : quitter la partie ------------------------------------
if [[ "${1:-}" == "--quick" ]]; then
    echo "⏭  Test « quitter la partie » ignoré (--quick)"
elif GODOT_BIN="$GODOT" bash scripts/dev/test_leave.sh >"$LOG_DIR/leave.txt" 2>&1; then
    echo "✅ Menu Échap, quitter la partie (client puis hôte) :"
    grep -E "✅" "$LOG_DIR/leave.txt" | sed 's/^ *✅ /   /' | cut -c1-240
else
    echo "❌ Test « quitter la partie » échoué :"
    sed 's/^/   /' "$LOG_DIR/leave.txt"
    FAILED=1
fi

# --- 15. Cinématique d'intro à deux instances -----------------------------
if [[ "${1:-}" == "--quick" ]]; then
    echo "⏭  Test de la cinématique à deux ignoré (--quick)"
elif GODOT_BIN="$GODOT" bash scripts/dev/test_intro.sh >"$LOG_DIR/intro_net.txt" 2>&1; then
    echo "✅ Cinématique d'intro à deux (passer, attendre l'hôte, limite, appel) :"
    grep -E "✅" "$LOG_DIR/intro_net.txt" | sed 's/^ *✅ /   /' | cut -c1-240
else
    echo "❌ Test de la cinématique à deux échoué :"
    sed 's/^/   /' "$LOG_DIR/intro_net.txt"
    FAILED=1
fi

# --- 16. La patate chaude à deux instances --------------------------------
if [[ "${1:-}" == "--quick" ]]; then
    echo "⏭  Test de la patate chaude ignoré (--quick)"
elif GODOT_BIN="$GODOT" bash scripts/dev/test_bomb.sh >"$LOG_DIR/bomb.txt" 2>&1; then
    echo "✅ La patate chaude (portes des autres + bombe donnée + explosion + appel) :"
    grep -E "✅" "$LOG_DIR/bomb.txt" | sed 's/^ *✅ /   /' | cut -c1-240
else
    echo "❌ Test de la patate chaude échoué :"
    sed 's/^/   /' "$LOG_DIR/bomb.txt"
    FAILED=1
fi

# --- 17. Le Black Jack du rat à deux instances ----------------------------
if [[ "${1:-}" == "--quick" ]]; then
    echo "⏭  Test du Black Jack ignoré (--quick)"
elif GODOT_BIN="$GODOT" bash scripts/dev/test_blackjack.sh >"$LOG_DIR/blackjack.txt" 2>&1; then
    echo "✅ Le Black Jack du rat (échange de cartes + tirer + rester + appel) :"
    grep -E "✅" "$LOG_DIR/blackjack.txt" | sed 's/^ *✅ /   /' | cut -c1-240
else
    echo "❌ Test du Black Jack échoué :"
    sed 's/^/   /' "$LOG_DIR/blackjack.txt"
    FAILED=1
fi

# --- 18. Les chaises musicales à deux instances ---------------------------
if [[ "${1:-}" == "--quick" ]]; then
    echo "⏭  Test des chaises musicales ignoré (--quick)"
elif GODOT_BIN="$GODOT" bash scripts/dev/test_chairs.sh >"$LOG_DIR/chairs.txt" 2>&1; then
    echo "✅ Les chaises musicales (musique + chaise près du rat + élimination + appel) :"
    grep -E "✅" "$LOG_DIR/chairs.txt" | sed 's/^ *✅ /   /' | cut -c1-240
else
    echo "❌ Test des chaises musicales échoué :"
    sed 's/^/   /' "$LOG_DIR/chairs.txt"
    FAILED=1
fi

# --- 19. Reconnexion en cours de match -------------------------------------
if [[ "${1:-}" == "--quick" ]]; then
    echo "⏭  Test de reconnexion ignoré (--quick)"
elif GODOT_BIN="$GODOT" bash scripts/dev/test_reconnect.sh >"$LOG_DIR/reconnect.txt" 2>&1; then
    echo "✅ Reconnexion en cours de match (points, chambre, attente, tour suivant) :"
    grep -E "✅" "$LOG_DIR/reconnect.txt" | sed 's/^ *✅ /   /' | cut -c1-240
else
    echo "❌ Test de reconnexion échoué :"
    sed 's/^/   /' "$LOG_DIR/reconnect.txt"
    FAILED=1
fi

# --- 20. Pousser + les cinq jeux du 2026-12-29, à 2, 3 ou 4 instances --------
for name in shove imitator heist undercover truth ghost; do
    if [[ "${1:-}" == "--quick" ]]; then
        echo "⏭  test_$name ignoré (--quick)"
    elif GODOT_BIN="$GODOT" bash "scripts/dev/test_$name.sh" >"$LOG_DIR/net_$name.txt" 2>&1; then
        echo "✅ test_$name :"
        grep -E "✅" "$LOG_DIR/net_$name.txt" | sed 's/^ *✅ /   /' | cut -c1-240
    else
        echo "❌ test_$name échoué :"
        sed 's/^/   /' "$LOG_DIR/net_$name.txt"
        FAILED=1
    fi
done

if [[ $FAILED -ne 0 ]]; then
    exit 1
fi
echo "✅ Projet OK."
