# Prompt — mini-jeu « Pair ou impair » (ouvrir sa porte ou pas)

> À coller dans une nouvelle conversation Claude Code ouverte sur
> `C:\Users\Public\Documents\scam-lines`.

---

Tu vas créer le prochain mini-jeu de **Ratscal**, mon party game
Godot 4.6.2 (mini-jeux enchaînés, appels vocaux entre joueurs, 8 joueurs
max). C'est le premier vrai mini-jeu qui se joue dans **la maison
partagée** : les 8 chambres et le hall.

**Avant toute chose, lis `CLAUDE.md` en entier.** Il documente
l'architecture, l'autorité serveur, les conventions et les bugs déjà
corrigés à ne pas réintroduire. Lis surtout :
- §4c, la maison : `house.gd`, portes, avatars rats, emotes, couches de
  lumière, visibilité ;
- §4 et §4b, « Les deux boutons » et la « Machine à sous », les modèles à
  suivre pour les RPC, le chrono et la fin de manche ;
- §8, le kit de décor.

## Ce qui existe aujourd'hui

- `scripts/house/house.gd` construit le hall et les 8 chambres. Chaque
  joueur apparaît dans **sa** chambre, porte fermée (`house.place_player()`).
- Les portes (`scripts/house/house_doors.gd`) : quand le mini-jeu
  l'autorise (`house.doors_allowed`, ou `house.doors.set_allowed()` côté
  serveur), un joueur ouvre **sa** porte avec E.
  - Le serveur valide la demande : portes autorisées, c'est bien la chambre
    du demandeur, la porte est fermée.
  - Il tient la liste des portes ouvertes (`open_rooms`) et la diffuse à
    tous (signal `doors_changed`).
  - Une porte ouverte le reste jusqu'à la fin de la scène, et tout le monde
    peut alors entrer et sortir.
- Les joueurs se voient en rats (positions cosmétiques, jamais utilisées
  pour un score : ça ne change pas ici).
- `Game_C` est aujourd'hui la démo « Hall libre » (90 s, 0 point).
- La bulle des scores (`scripts/score_bubble.gd`) : une bulle de BD en 3D
  qui flotte dans la pièce. Elle est utilisée par les deux boutons et la
  machine à sous.

## Les règles (les miennes)

- **« Sortir », c'est ouvrir sa porte.** Une fois sa porte ouverte, un
  joueur est compté comme sorti, quoi qu'il fasse ensuite : rester sur le
  seuil, aller dans le hall, rentrer, visiter une autre chambre. On ne
  regarde pas les positions.
- Au lancement du jeu, **la bulle affiche la règle** :
  - si un **nombre pair** de joueurs ont ouvert leur porte, **tous ceux qui
    l'ont ouverte gagnent 2 points** ;
  - si c'est un **nombre impair**, **tous ceux qui l'ont ouverte perdent
    2 points** ;
  - **ceux qui n'ont pas ouvert** ne gagnent et ne perdent rien.
- Les portes sont autorisées pendant ce mini-jeu, et une porte ouverte ne
  se referme pas : ouvrir est définitif.
- Tout le reste du gameplay de base reste : téléphone dans chaque chambre,
  appels, rats, roue des danses. C'est tout l'intérêt : on s'appelle pour
  se mettre d'accord… ou pour se trahir.

## Questions à me poser avant de coder

1. **Durée et déroulé** : une seule manche (par exemple 60 s) ? Un compte à
   rebours final visible et sonore ?
2. **Ce que les joueurs savent pendant la manche** :
   - Voit-on en direct combien de portes sont ouvertes (un compteur dans le
     HUD ou sur la bulle) ?
   - Ou seulement ce qu'on voit soi-même : les rats dans le hall, les portes
     ouvertes depuis sa propre porte ?
   - Sait-on **qui** a ouvert ?
3. **La fin** :
   - La parité est-elle annoncée avec un moment de suspense (portes
     comptées une par une, par exemple) ?
   - La bulle affiche-t-elle ensuite le résultat : qui a ouvert, pair ou
     impair, les ±2 ?
4. **La bulle** : une dans chaque chambre (chacun voit la sienne), une dans
   le hall, ou les deux ?
5. **Cas particuliers** :
   - Personne n'ouvre : 0 est pair, mais personne n'est concerné, donc
     personne ne marque.
   - Un joueur qui se déconnecte après avoir ouvert sa porte : compté dans
     la parité, et ses points sont gardés ?
   - Une porte ouverte dans la dernière demi-seconde (requête partie avant
     0:00, arrivée au serveur après) : je propose que **le serveur tranche
     à l'heure d'arrivée**, et qu'après 0:00 il refuse toute ouverture.
6. **Nom et place dans la liste des mini-jeux** : `Game_D` à côté de
   « Hall libre », ou à la place de `Game_C` ? Quel nom affiché ?

## Contraintes du projet (rappel de `CLAUDE.md`)

- **Autorité serveur** : l'hôte est le peer 1. Toute RPC `any_peer` qu'un
  peer peut s'appeler à lui-même est en `call_local`.
- **Le score vient de l'état serveur des portes** (`house_doors.gd`,
  `open_rooms` et le joueur de chaque chambre dans `NetworkManager.players`),
  jamais d'un « j'ai ouvert » envoyé par un client.
- À 0:00, le mini-jeu coupe l'autorisation côté serveur
  (`house.doors.set_allowed(false)`) **avant** de compter, pour qu'aucune
  porte ne s'ouvre après le décompte.
- **Copie les tableaux et dictionnaires reçus en `call_local`** avant de
  modifier la variable qu'ils pourraient désigner (bug déjà rencontré dans
  `house_doors.gd`, §4c).
- **Contrat** : `GameManager.finish_round({peer_id: points})` est appelé
  **une seule fois**, côté serveur, avec **tous** les joueurs de
  `NetworkManager.players` (0 pour ceux qui n'ont pas ouvert). Les points
  négatifs sont permis (pas de plancher).
- **Construction** : le mini-jeu bâtit la maison (`House.new()`,
  `doors_allowed = true`, `place_player()`, script attaché avant
  `add_child()`).
  - Tout ce qu'il ajoute dans une zone passe par `house.assign_zone()`.
  - Une lumière ajoutée dans une chambre passe par `house.keep_light()` si
    elle doit rester allumée vue de l'extérieur.
  - Garde le milieu du hall libre pour ses propres éléments.
- **Chrono** : il est synchronisé en durées, jamais en horodatages. Un
  client qui charge la scène en retard demande l'état
  (`_rpc_request_state`).
- **Rendu Compatibility** : respecte le budget de lumières (§4c / §8) et
  ajoute une étape de préchauffage pour tout nouveau type de matériau ou de
  shader. Mesure avec `perf_scenes.tscn -- --warmup` : 0 image au-delà de
  100 ms, et donne le nombre d'images par seconde dans le pire cas.
- **Le rat reste penché**, c'est voulu : ne corrige jamais sa pose.
- Ne touche ni à `res://.env` ni aux autoloads. `NetworkManager.SOCKET_ID`
  reste alphanumérique.

## Vérification

- `bash scripts/dev/check_project.sh` doit rester entièrement vert.
- Le calcul du score dans une fonction **statique et pure** (chambres
  ouvertes + joueurs → points), testée hors réseau : 0, 1, 2, 3 et 8 portes
  ouvertes, avec des joueurs qui n'ont pas ouvert.
- `scripts/dev/interaction_test.gd` :
  - la bulle affiche la règle au lancement ;
  - E ouvre ma porte ;
  - rentrer dans ma chambre ensuite ne change rien (je reste compté
    sorti) ;
  - après 0:00, E ne peut plus ouvrir ;
  - `finish_round` est appelé une seule fois avec les bons points.
- Un test **réseau à deux instances** (sur le modèle de `house_test.gd`,
  ENet en localhost, un appel en cours pendant toute la manche) :
  - une partie où les deux ouvrent (pair : +2 chacun) ;
  - une partie où un seul ouvre (impair : -2 pour lui, 0 pour l'autre) ;
  - une RPC d'ouverture envoyée directement après 0:00 est refusée et ne
    change pas le score ;
  - l'appel tient pendant tout ça.
- `test_call.sh` et `test_house.sh` passent toujours.
- `scripts/dev/screenshot_ui.gd` : la bulle avec la règle (dans la chambre),
  le hall pendant la manche, et l'annonce du résultat. Regarde les captures
  avant de me dire que c'est fini, et montre-les-moi.
- Mets `CLAUDE.md` à jour : nouvelle section pour ce mini-jeu (règles, flux
  RPC, décompte des portes côté serveur), et les §3, §6 et §7.
