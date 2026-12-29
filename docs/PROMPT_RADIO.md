# Prompt — mini-jeu « La radio » (qui se cache derrière quelle chambre ?)

> À coller dans une nouvelle conversation Claude Code ouverte sur
> `C:\Users\Public\Documents\scam-lines`.
> Révisé le 2026-10-16 avec mes réponses aux premières questions.
> **Réalisé le 2026-10-16** (Game_D, voir `CLAUDE.md` §4e). Réponses
> données ensuite : une seule manche de 1:30 à 2:00 (1:30 jusqu'à 4
> joueurs, 2:00 au-delà) ; égalité = tous les ex aequo ont 5 points ;
> personne n'a de bonne réponse = personne ne marque.

---

Tu vas créer le prochain mini-jeu de **Ratscal**, mon party game
Godot 4.6.2 (mini-jeux enchaînés, appels vocaux entre joueurs, 8 joueurs
max).

**Avant toute chose, lis `CLAUDE.md` en entier.** Il documente
l'architecture, l'autorité serveur, les conventions et les bugs déjà
corrigés à ne pas réintroduire. Lis surtout :
- §2 et §6 : le système d'appel (`CallManager`) et la voix
  (`VoiceChannel` : PCM 16 kHz mono, relayé par l'hôte) ;
- §9 : le son (`AudioManager`, le bus `Voice` et son filtre « ligne
  téléphonique », les bus, les réglages) ;
- §4, §4b, §4d : les modèles à suivre pour les RPC, le chrono, la bulle
  (`score_bubble.gd`, mode texte libre `set_lines()`) et la fin de manche ;
- §8 : le kit de décor, et comment ajouter un objet.

## L'idée et mes choix (déjà tranchés)

- **On joue au téléphone, comme d'habitude.** La radio ne fait **aucun
  son** : c'est un objet de décor qui justifie la bulle (« la bulle sort de
  la radio »). Tous les échanges passent par le téléphone habituel.
- **Chaque joueur reçoit une chambre secrète**, tirée au hasard par l'hôte
  pour ce jeu seulement (ce n'est PAS `NetworkManager.players[id]["room"]`,
  qui est public et connu depuis le salon). **Personne ne retombe sur sa
  chambre du salon** (tirage sans point fixe, « dérangement ») : sinon le
  téléphone normal, qui affiche « Chambre N — Nom », l'aurait déjà
  dévoilé. Petit effet de bord à accepter : on sait que la chambre secrète
  de Bob n'est pas sa chambre du salon. La bulle au-dessus de la radio
  affiche la liste des chambres en jeu (« Chambre 1 … Chambre N »).
- **Le téléphone, dans ce jeu, liste les chambres secrètes sans aucun
  nom** : on appelle « Chambre 4 », on reçoit un appel de « Chambre 2 ».
- **Toutes les voix au téléphone sont modifiées**, pour qu'on ne reconnaisse
  personne au timbre : il faut reconnaître les **tics de langage**, les
  expressions, la façon de parler.
- **Le but : retrouver quel joueur est dans quelle chambre.**
- **Un appel en cours à l'entrée du jeu est coupé**, pour ce jeu
  exclusivement (sinon je sais que je parle à Bob et je l'entends parler
  sous un numéro). Partout ailleurs, la règle « seul un joueur qui raccroche
  termine l'appel » reste.
- **Le jeu reste jouable dès 2 joueurs** (`MIN_PLAYERS` inchangé), même si à
  2 la réponse est évidente.
- **Les points : un seul vainqueur**, celui dont les réponses s'approchent
  le plus de la vraie répartition (le plus de chambres bien attribuées),
  gagne **5 points**. Tous les autres : 0.
- **Lieu : la pièce standard** (comme les deux boutons et la machine à
  sous), pas la maison partagée : dans la maison, les rats, leurs noms,
  leurs chambres et les paquets de position trahissent tout.

## Changement pour TOUS les jeux : l'affichage du téléphone

`call_ui.gd` affiche aujourd'hui « Nom — état ». Il doit afficher la
**chambre ET le nom** : « Chambre 3 — Ginette — Libre », et dans le
bandeau « Appel vers Chambre 3 — Ginette » / « En ligne avec … ».
Dans « La radio », on y met la chambre secrète et **on cache le nom**.
Prévois ça proprement (un mode « anonyme » du téléphone que le mini-jeu
active, et qui se désactive tout seul à la sortie de la scène), pas un
`if` sur l'id du jeu dans `call_ui.gd`.

## Questions qu'il reste à me poser avant de coder

1. **Le déroulé** : combien de temps pour la phase d'appels ? Puis une
   phase de réponses (un écran où j'attribue un nom à chaque chambre) :
   combien de temps, et peut-on répondre pendant la phase d'appels ?
   Des sujets imposés pour faire parler les gens ?
2. **L'égalité** : si deux joueurs ont le même nombre de bonnes réponses,
   qui gagne les 5 points (tous les ex aequo ? personne ? départage par
   l'heure de réponse ?) Et si personne n'a aucune bonne réponse ?
3. **Ma propre chambre** : est-ce qu'on la compte comme une réponse (elle
   est toujours juste), ou seulement les N-1 autres ?
4. **La voix modifiée** : quel effet (plus aigu, plus grave, robot) ? La
   même pour tout le monde, ou une par chambre ? Est-ce que j'entends ma
   propre voix modifiée (au casque) pour savoir ce que les autres entendent ?
5. **Les appels passés pendant le jeu** : on les coupe à la fin du jeu
   aussi, ou ils continuent dans le salon (le secret est révélé de toute
   façon) ?
6. **La révélation à la fin** : les chambres révélées une par une, avec du
   suspense comme dans Pair ou impair, puis le vainqueur ?
7. **Nom et place** : `Game_D` ? Quel nom affiché ?

## Ce qui pourrait trahir l'anonymat (à verrouiller pendant ce jeu)

Tout ce qui relie une chambre secrète à un nom ou à un `peer_id` doit être
caché, **sinon le jeu ne marche pas**. Le `peer_id` suffit : 
`NetworkManager.players` (peer → nom) est synchronisé chez tout le monde,
donc un client qui reçoit un `peer_id` retrouve le nom. Fais-en la liste
complète dans le code et montre-la-moi. Déjà repérés :

- `call_ui.gd` : la liste des joueurs (noms), le bandeau d'appel ;
- `CallManager` : `_notify_incoming_call(from_peer_id)`,
  `_notify_state(state, with_id)`, `_notify_call_connected(other_id, …)` et
  `local_with` transportent des `peer_id` ;
- `CallManager.roster_states` / `_broadcast_roster()` : l'état de chaque
  peer (CALLING, IN_CALL…) est envoyé à tous. Si « Chambre 3 m'appelle »
  pile quand le peer 5 passe en CALLING, chambre 3 = peer 5. Pendant ce jeu,
  ce qui est diffusé doit être indexé par chambre secrète, pas par peer ;
- `VoiceChannel._rpc_voice_down(from_peer_id, …)` : le peer de celui qui
  parle arrive chez celui qui écoute ;
- les logs côté client : `"voix demarree avec %d"`, `"premier paquet audio
  recu de %d"` (VoiceChannel), les lignes `[CallManager]` — ils finissent
  dans `user://logs/godot.log` ;
- le tirage : les chambres secrètes doivent être mélangées au hasard (pas
  l'ordre des peers, ni celui des chambres du salon) ;
- un joueur qui part en cours de jeu (« Bob est parti » + « la chambre 4 ne
  répond plus ») : propose-moi quoi faire ;
- la bulle des scores habituelle (noms et totaux) : ici, texte libre
  uniquement.

**Limite à me rappeler** : l'hôte est un joueur (peer 1) et tient la table
secrète en mémoire ; on ne peut pas l'empêcher de tricher. Le secret est
garanti vis-à-vis des clients, pas de l'hôte.

## La voix modifiée (technique)

Trois possibilités, **à me présenter avec leurs avantages et leurs
inconvénients**, et une recommandation :
- **Chez celui qui écoute** : un effet sur le bus `Voice`. Simple, mais un
  client bidouillé peut l'enlever, et le réglage « Voix filtrées » agit sur
  ce bus.
- **Chez l'hôte, dans le relais** : impossible à contourner par celui qui
  écoute, mais en GDScript ça coûte cher (jusqu'à 7 flux × 16 000
  échantillons/s).
- **Chez celui qui parle** : un `AudioEffectPitchShift` (natif) sur le bus
  `VoiceCapture`, AVANT l'`AudioEffectCapture`. Rien à payer pour l'hôte, et
  celui qui parle n'a aucun intérêt à l'enlever (il pourrait aussi bien dire
  son nom). Point à vérifier : la tonalité de test de `VoiceChannel` est
  générée en GDScript et ne passe pas par ce bus — il faudra la jouer sur
  `VoiceCapture` pour la mesurer, et vérifier que le driver Dummy (headless)
  mixe bien ce bus.

Dans tous les cas :
- le réglage « Voix filtrées » ne doit **pas** permettre d'enlever l'effet
  pendant ce jeu ;
- l'effet doit rester **intelligible** : on doit comprendre les mots ;
- un pitch shift se défait en partie (un client modifié peut appliquer
  l'inverse) : pour une soirée entre amis c'est acceptable, ne me le vends
  pas comme incontournable.

## Contraintes du projet (rappel de `CLAUDE.md`)

- **Autoloads** : ne change ni leur liste ni leurs chemins dans Project
  Settings. Tu PEUX modifier le code de `call_manager.gd` et
  `voice_channel.gd` pour le mode anonyme (c'est indispensable), sans
  casser leur comportement normal.
- **Autorité serveur** : l'hôte est le peer 1.
  - C'est lui qui tire les chambres secrètes et qui tient la table
    chambre → joueur. Chaque client reçoit **seulement sa propre chambre**
    (`rpc_id`).
  - Un client ne reçoit **jamais** la table avant la révélation, même pas
    dans un état synchronisé qu'il pourrait lire en mémoire.
  - Les réponses passent par une RPC `any_peer` en `call_local`, validée
    par le serveur.
- **Contrat** : `GameManager.finish_round({peer_id: points})` est appelé
  **une seule fois**, côté serveur, avec **tous** les joueurs de
  `NetworkManager.players`.
- **Chrono** : synchronisé en durées, jamais en horodatages. Un client qui
  charge la scène en retard demande l'état (`_rpc_request_state`).
- **Le gameplay de base reste** : `player_look.gd`, le téléphone, les
  options (O), `_is_ui_open()` pour toute nouvelle fenêtre modale (l'écran
  de réponse en est une).
- **Décor** : la radio est un nouvel objet du kit (`decor_props.gd`), une
  vieille radio sous la bulle. Pas de son. Une petite émission lumineuse est
  bienvenue (pas de nouvelle lumière : budget §8). Ajoute une étape de
  préchauffage des shaders si tu utilises un nouveau type de matériau, et
  mesure avec `perf_scenes.tscn -- --warmup`.
- **Son** : tout nouveau son passe par `AudioManager.SOUNDS` et va dans
  `CREDITS.md`. Demande-moi avant de télécharger quoi que ce soit (CC0 de
  préférence).
- Une **icône pixel-art** dans `scripts/dev/make_game_icons.py` (une radio)
  et l'entrée dans `GameManager.MINIGAME_ICONS` / `MINIGAME_NAMES`.
- Ne touche pas à `res://.env`.

## Vérification

- `bash scripts/dev/check_project.sh` doit rester entièrement vert.
- Le calcul des points dans une fonction **statique et pure** (table
  secrète + réponses → points), testée hors réseau : toutes bonnes, toutes
  fausses, réponses en double, égalité, joueur parti, 2 joueurs et 8
  joueurs ; un seul vainqueur à 5 points (selon la règle d'égalité choisie).
  Le tirage aussi, en fonction pure testée : des milliers de tirages de 2 à
  8 joueurs, jamais un joueur dans sa chambre du salon, chaque chambre une
  seule fois.
- `scripts/dev/interaction_test.gd` :
  - la radio et la bulle des chambres sont là ;
  - un appel en cours à l'entrée est coupé ;
  - aucun nom ni `peer_id` n'apparaît dans le téléphone ou le bandeau
    d'appel pendant le jeu ; hors du jeu, le téléphone affiche
    « Chambre N — Nom » ;
  - donner une réponse fonctionne ;
  - `finish_round` est appelé une seule fois avec les bons points.
- Un test **réseau à deux instances** (sur le modèle de
  `pair_impair_test.gd`) :
  - la table secrète et les `peer_id` n'arrivent jamais chez le client
    avant la révélation (ni dans les RPC d'appel, ni dans la voix, ni dans
    `roster_states`) ;
  - un appel par chambre fonctionne de bout en bout ;
  - la voix reçue est bien modifiée : vérifie avec la tonalité de test,
    dont la fréquence mesurée doit changer, ou par une autre mesure que tu
    proposeras ;
  - l'appel passé pendant le jeu tient jusqu'à la fin.
- `test_call.sh` vérifie qu'un appel tient pendant tout un match : il ne
  doit pas tirer ce jeu (qui coupe l'appel), ou le test doit en tenir
  compte. `test_house.sh`, `test_pair_impair.sh` et `audio_test` passent
  toujours.
- `scripts/dev/screenshot_ui.gd` : la radio avec la bulle des chambres, le
  téléphone anonyme, le téléphone normal (« Chambre N — Nom »), l'écran de
  réponse, la révélation. Regarde les captures avant de me dire que c'est
  fini, et montre-les-moi.
- Mets `CLAUDE.md` à jour : une nouvelle section pour ce mini-jeu (règles,
  flux RPC, ce qui est masqué pour l'anonymat, la voix modifiée, la coupure
  de l'appel), le nouvel affichage du téléphone, et les §3, §6 et §7.
