# Prompt — mini-jeu « Machine à sous » (gambling)

> À coller dans une nouvelle conversation Claude Code ouverte sur
> `C:\Users\Public\Documents\scam-lines`.

---

Tu vas créer le deuxième vrai mini-jeu de **Ratscal**, mon party game
Godot 4.6.2 (mini-jeux enchaînés, appels vocaux entre joueurs). Ce mini-jeu
est du **pur gambling** : une machine à sous au milieu de la salle, chaque
joueur tire autant de fois qu'il veut et gagne ou perd des points au hasard.

**Avant toute chose, lis `CLAUDE.md` en entier.** Il documente
l'architecture, les conventions, le kit de décor (§8) et plusieurs bugs déjà
corrigés qu'il ne faut pas réintroduire. Le mini-jeu « Les deux boutons »
(`scripts/minigame_two_buttons.gd`) est le modèle à suivre : même structure,
même intégration.

## Le jeu

- Une **machine à sous** au milieu de la salle (la salle standard du kit de
  décor, `DecorLayout.furnish_standard_room`, dont le centre est réservé
  aux mini-jeux). Le joueur s'en approche et appuie sur **E** (sur le
  levier ou sur la machine) pour lancer une partie.
- Il peut **jouer autant de fois qu'il le veut** pendant la durée du
  mini-jeu, une partie à la fois : pas de nouveau tirage tant que
  l'animation du précédent n'est pas finie.
- **L'écran de la machine** affiche le résultat, avec une animation de
  tirage : les autres lots défilent (à la manière de rouleaux qui
  ralentissent), puis la machine s'arrête sur le résultat.
- Le **résultat s'affiche ensuite en gros, en 3D, au-dessus de la machine**
  (texte qui surgit, rebondit, puis disparaît), en vert pour un gain, en
  rouge pour une perte, en neutre pour 0.
- **Animation spéciale pour le jackpot (+67) et pour le « dé-jackpot »
  (-67)**, plus spectaculaire : par exemple pour +67 lumières qui
  clignotent, pluie de pièces, texte « JACKPOT » ; pour -67 alarme rouge,
  étincelles, machine qui tremble, texte « DÉ-JACKPOT ». Propose-moi ta
  version.

## Les lots

| Lot | Rareté |
|---|---|
| -67 points | très rare |
| -10 points | rare |
| -5, -3, -2, -1, 0, +1, +2, +3, +5 points | communs |
| +10 points | rare |
| +67 points | très rare |

Proposition de pondération (sur 1000, symétrique donc espérance = 0), à me
faire valider ou ajuster avant de coder :

| Lot | Poids |
|---|---|
| -67 / +67 | 5 chacun (0,5 %) |
| -10 / +10 | 30 chacun (3 %) |
| -5, -3, -2, -1, +1, +2, +3, +5 | 103 chacun |
| 0 | 106 |

Garde la table des lots et leurs poids dans **une seule constante**
facile à modifier.

## Questions à me poser avant de coder

1. **Durée** du mini-jeu (proposition : 60 s, avec le bandeau chrono du
   HUD comme dans « Les deux boutons ») et durée d'un tirage (proposition :
   ~2,5 s d'animation + ~1,5 s d'affichage du résultat).
2. Jouer est-il **obligatoire** ? Avec une espérance à 0, un joueur prudent
   peut ne jamais tirer. Faut-il un coût par tirage, un minimum de tirages,
   ou c'est voulu que ce soit un choix ?
3. **Une machine par joueur ou une seule partagée ?** Aujourd'hui chaque
   joueur ne voit pas les autres dans la salle (pas d'avatars
   synchronisés), donc chacun peut avoir « sa » machine sans conflit.
   Est-ce que les autres joueurs doivent voir mes résultats (bulle des
   scores en direct, annonce à tout le monde d'un jackpot), ou est-ce que
   je découvre les scores des autres seulement au tableau des scores ?
4. **Sons** : aucun asset audio n'existe dans le projet. En veux-tu
   (cliquetis des rouleaux, sonnerie de jackpot, buzzer) ? Si oui, CC0
   uniquement (par exemple Kenney) : dis-moi lesquels et d'où avant de
   télécharger, et ajoute-les à `CREDITS.md`.

## Contraintes du projet (rappel de `CLAUDE.md`)

- **Autorité serveur** : le tirage aléatoire se fait **uniquement sur
  l'hôte** (peer 1). Le client demande un tirage par RPC
  `@rpc("any_peer", "call_local", "reliable")` (le `call_local` est
  obligatoire, sinon les tirages de l'hôte sont ignorés). Le serveur
  valide (partie en cours, pas de tirage déjà en cours pour ce joueur,
  anti-spam), tire, met à jour son total et renvoie le résultat. Le client
  ne fait que l'animation. Aucun calcul de score côté client.
- L'animation part du **résultat déjà connu** : le défilement se termine
  sur le lot que le serveur a tiré. Les points ne doivent pas apparaître
  dans la bulle des scores ni le HUD avant la fin de l'animation, pour ne
  pas gâcher la surprise.
- **Contrat de fin** : appeler `GameManager.finish_round({peer_id: points})`
  **une seule fois**, côté serveur, à la fin du chrono, avec le total de
  chaque joueur pour ce mini-jeu (un joueur qui n'a pas joué = 0). Un
  tirage en cours au moment de la fin est soit compté, soit refusé, mais
  de façon claire et cohérente.
- **Scores négatifs** : `GameManager` les accepte déjà (pas de plancher),
  mais l'affichage écrit le gain comme `(+%d)` dans
  `scripts/score_bubble.gd` et `scripts/game_ui.gd`, ce qui donnerait
  « (+-10) ». Corrige le formatage du signe.
- **Intégration** : remplace `Game_B` (aujourd'hui le placeholder) dans
  `GameManager.MINIGAME_SCENES` par la nouvelle scène, par exemple
  `scenes/minigame_slot_machine.tscn` + `scripts/minigame_slot_machine.gd`.
  Même schéma que « Les deux boutons » : un `Node3D` nu, tout construit en
  code dans `_ready()`.
- **Gameplay de base inchangé** : même salle, même joueur
  (`player_look.gd`, script attaché avant `add_child()`), même téléphone
  et mêmes appels pendant le mini-jeu, `show_match_overlay = false`. La
  machine passe par `interaction_handler` (`get_interaction_prompt()` /
  `interact()`). Son `StaticBody3D` porte un groupe dédié (par exemple
  `"interactable_slot_machine"`) et se trouve à portée
  (`interact_distance` 2,5 m) depuis un endroit accessible.
- **Graphismes** : même direction lo-fi que le reste (voir §8 de
  `CLAUDE.md` et `docs/PROMPT_GRAPHISMES.md`). Modélise la machine en code
  dans le kit de décor (`scripts/decor/`, primitives fusionnées avec
  `merged()`, ne jamais modifier une primitive partagée), avec un vrai
  écran (shader ou `Label3D`/`SubViewport`), un levier qui s'abaisse et des
  néons. Le texte en VT323 pour l'écran et le résultat 3D.
- **Lumières** : la salle standard en a déjà 6, et un mini-jeu ne peut en
  ajouter que **2 visibles** au maximum (limite de 8 par mesh en
  Compatibility). Les flashs de jackpot doivent passer par de l'émission,
  du glow, ou une lumière cachée qui n'est visible que pendant le flash
  (comme les boutons des deux boutons).
- **Renderer Compatibility et freezes** : chaque nouveau type de matériau,
  de shader, de particules (`CPUParticles3D` plutôt que GPU) ou de lumière
  doit avoir une étape dans `scripts/shader_warmup.gd`. Vérifie avec
  `scripts/dev/perf_scenes.tscn` (ajoute-y la nouvelle scène) : 0 image
  au-delà de 100 ms après le préchauffage.
- **HUD et UI** : bandeau chrono, score personnel et bulle des scores
  (`score_bubble.gd`) comme dans « Les deux boutons ». Tout texte 2D passe
  par `scripts/ui_style.gd`.

## Vérification

- `bash scripts/dev/check_project.sh` doit rester entièrement vert.
- Ajoute un cas dans `scripts/dev/interaction_test.gd` : viser la machine,
  E lance un tirage, un second E pendant l'animation est refusé, le
  serveur enregistre bien le résultat, le chrono se termine et
  `finish_round` est appelé une seule fois avec les bons totaux.
- Teste la **distribution des lots** : un test headless qui tire quelques
  dizaines de milliers de fois avec la fonction de tirage du serveur et
  vérifie que les fréquences collent aux poids (et que tous les lots
  existent).
- Le test d'appel (`test_call.sh`) passe aujourd'hui par « Les deux
  boutons ». Vérifie qu'il marche toujours, et qu'un appel tient pendant
  la machine à sous.
- Ajoute des vues dans `scripts/dev/screenshot_ui.gd` : la machine au
  repos, en plein tirage, un résultat affiché, le jackpot et le
  dé-jackpot. Regarde-les avant de me dire que c'est fini, et montre-les
  moi.
- Mets `CLAUDE.md` à jour : nouvelle section pour ce mini-jeu (règles,
  lots, pondération, flux RPC), et §6 (ce qui est vérifié ou non).
