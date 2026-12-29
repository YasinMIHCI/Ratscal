# Prompt — grand audit d'équilibrage des mini-jeux

> À coller dans une nouvelle conversation Claude Code ouverte sur
> `C:\Users\Public\Documents\scam-lines`, **quand il y aura beaucoup de
> mini-jeux**. Brouillon commencé le 2026-10-13 (3 mini-jeux) : complète la
> section « Ce que je veux savoir en plus » avant de le lancer.

---

Tu vas faire **l'audit d'équilibrage** de **Ratscal**, mon party game
Godot (mini-jeux enchaînés, appels vocaux, 2 à 8 joueurs, 10 tours par
partie, score cumulé). **Ne modifie aucune règle ni aucune constante de jeu
pendant l'audit** : tu mesures, tu expliques, tu proposes, et je décide.

**Avant toute chose, lis `CLAUDE.md` en entier** : il décrit chaque
mini-jeu (§4, §4b, §4d et les suivants), la boucle de partie (§3 :
`TOTAL_ROUNDS`, sac de tirage, `finish_round`) et les conventions.

## 1. L'inventaire

Pour **chaque** mini-jeu de `GameManager.MINIGAME_SCENES`, lis son script
et relève, depuis le code (pas depuis la doc, qui peut avoir vieilli) :

- les constantes qui comptent : durée, nombre de manches, table des gains ;
- les points possibles : minimum, maximum, valeurs typiques ;
- la part de **hasard**, de **compétence** (viser, être rapide) et de
  **social** (négocier, trahir, bluffer au téléphone) ;
- ce que gagne un joueur **qui ne fait rien** (AFK), et ce que gagne un
  joueur seul contre tous ;
- comment le jeu dépend du **nombre de joueurs** (2, 3, 4, 8 ; nombre pair
  ou impair) ;
- les égalités, les points négatifs, les joueurs qui partent en cours de
  partie.

Fais-en un tableau comparatif, un mini-jeu par ligne.

## 2. Les simulations

Écris un harnais headless `scripts/dev/balance_sim.gd` (+ `.tscn`) qui
**réutilise les fonctions de score du serveur** (statiques et pures
autant que possible : `draw_prize()`, `compute_points()`,
`_resolve_pair()`… ; extrais-en d'autres si besoin, sans changer leur
comportement, et dis-le-moi) et simule des milliers de parties complètes
(10 tours, sac de tirage comme `_srv_draw_next_game`) pour 2 à 8 joueurs,
avec des **profils de joueurs** :

- aléatoire ; passif (ne fait rien) ; prudent ; joueur compulsif ;
- par mini-jeu, les stratégies évidentes (ex. Les deux boutons : toujours
  coopérer, toujours trahir, donnant-donnant ; machine à sous : ne jamais
  jouer, jouer sans arrêt ; Pair ou impair : ouvrir avec une probabilité p,
  coalitions qui se coordonnent par téléphone).

Mesure et donne-moi :

- par mini-jeu : moyenne, écart-type, min / max des points, espérance de
  chaque stratégie, la stratégie dominante s'il y en a une ;
- **le poids de chaque mini-jeu dans le classement final** : part de la
  variance du score final qu'il explique, corrélation entre le rang dans ce
  mini-jeu et le rang final ;
- la probabilité qu'un tour unique renverse la partie (le leader avant le
  dernier tour perd), et quel mini-jeu en est responsable ;
- l'avantage éventuel d'un ordre de passage, du nombre de joueurs, d'un
  nombre impair de joueurs (banc des deux boutons) ;
- l'effet d'un joueur qui quitte la partie.

Les tests doivent rester verts : ajoute le harnais à
`scripts/dev/check_project.sh` seulement s'il est rapide (< 20 s), sinon
documente comment le lancer.

## 3. Le rapport

Un rapport clair (document partagé ou page) avec :

1. le tableau de l'inventaire ;
2. les résultats des simulations, avec des graphiques simples
   (distribution des points par mini-jeu, poids dans le classement) ;
3. les problèmes trouvés, classés par gravité (ex. « un seul tirage peut
   valoir plus qu'une partie entière des deux boutons ») ;
4. des **propositions chiffrées**, chacune avec la simulation avant /
   après : changer des constantes, normaliser les points (chaque mini-jeu
   distribue à peu près le même total), passer à un barème par rang
   (1er = N points…), ajouter un rattrapage, changer `TOTAL_ROUNDS`… ;
5. les questions que je dois trancher.

## Questions à me poser avant de proposer des changements

1. **Hasard ou maîtrise** : quelle part de hasard je veux dans une partie ?
2. **Les ±67 de la machine à sous** : un coup de théâtre voulu (le mème
   « 67 »), ou trop fort ?
3. **Points bruts ou classement** : chaque mini-jeu donne-t-il ses points
   bruts, ou des points selon le rang (façon Mario Party) ?
4. **Rattrapage** : faut-il aider les derniers (bonus, tours finaux qui
   valent double…) ?
5. **Durée d'une partie** : 10 tours, c'est bien ?

## Ce que je sais déjà (2026-10-13, à revérifier dans le code)

- **Les deux boutons** (Game_A) : 6 manches de 15 s ; +3/+3 si les deux
  coopèrent, +6/0 en cas de trahison réussie, 0/0 si les deux trahissent ;
  un choix manquant compte comme une trahison ; un joueur sur le banc à
  chaque manche si le nombre est impair. De 0 à 36 points par partie.
- **Machine à sous** (Game_B) : 45 s, un tirage environ toutes les 3 s
  (jusqu'à environ 15), table symétrique d'espérance 0. Écart-type d'un
  tirage ≈ 7,7 points (± 67 à 0,5 % chacun), donc environ 30 points pour
  15 tirages : de loin le mini-jeu le plus variable, et jouer est
  facultatif.
- **Pair ou impair** (Game_C) : une manche de 60 s ; nombre pair de
  portes ouvertes = +2 pour ceux qui ont ouvert, impair = -2, porte fermée
  = 0. Très faible poids face aux deux autres.
- Pas de plancher : les scores peuvent être négatifs.

## Ce que je veux savoir en plus

- (à compléter par moi avant de lancer l'audit)
