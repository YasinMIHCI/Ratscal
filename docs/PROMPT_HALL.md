# Prompt — le hall, les 8 chambres et les avatars rats

> À coller dans une nouvelle conversation Claude Code ouverte sur
> `C:\Users\Public\Documents\scam-lines`.

---

Tu vas construire le **hall** de **Ratscal**, mon party game
Godot 4.6.2 (mini-jeux enchaînés, appels vocaux entre joueurs, 8 joueurs
max). C'est l'infrastructure du prochain mini-jeu : il se jouera à la fois
dans les chambres et dans le hall. **Tu ne fais pas ce mini-jeu-là.** Tu
fais le lieu, les portes et les avatars, réutilisables par n'importe quel
mini-jeu.

**Avant toute chose, lis `CLAUDE.md` en entier.** Il documente
l'architecture, l'autorité serveur, les conventions et les bugs déjà
corrigés à ne pas réintroduire, le kit de décor (§8) et les mini-jeux
existants (§4 « Les deux boutons », §4b « Machine à sous », les modèles à
suivre).

## Ce qui existe aujourd'hui

- Chaque joueur est seul dans **sa** chambre : `room.tscn` (lobby) et les
  mini-jeux construisent la même salle standard de 6 × 5 × 2,8 m
  (`DecorKit.build_room_shell` + `DecorLayout.furnish_standard_room`).
  Chaque client ne voit que sa propre copie. Il n'y a **aucun avatar
  synchronisé** : on ne se voit jamais.
- La chambre a déjà une **porte** sur le mur est (`x = +3`, centrée en
  `z = 1`, `DecorProps.door`), purement décorative. Le mur est est gardé
  libre exprès pour ce hall (voir `decor_layout.gd`).
- `NetworkManager.players[peer_id]["room"]` attribue déjà un numéro de
  chambre de 1 à 8 à chaque joueur (`MAX_PLAYERS := 8`).

## Ce que je veux

### Le hall et les 8 chambres

- **Une seule scène partagée** : le hall plus **8 chambres**, une par
  joueur (numéro de chambre = `players[id]["room"]`), physiquement
  collées au hall. Chaque chambre reste la chambre standard actuelle
  (mêmes meubles, même téléphone, même ambiance). Les 8 portes du hall
  sont les portes de ces chambres.
- **Taille du hall : 2 à 3 fois la surface d'une chambre** (30 m², donc
  60 à 90 m²). Ma proposition, à valider ou ajuster :
  - Un **long hall façon couloir d'hôtel miteux**, d'environ 20 × 4,5 m,
    plafond un peu plus haut que les chambres.
  - 4 chambres de chaque côté, portes face à face, numérotées de 1 à 8
    (plaque sur chaque porte).
  - Les chambres côté ouest gardent leur orientation. Celles côté est sont
    tournées de 180°, pour que la porte (mur est de la chambre) donne
    toujours sur le hall.
  - Une chambre fait 5 m le long du hall, donc 4 chambres font environ
    20 m.

  Propose une alternative si tu en vois une meilleure (par exemple un hall
  carré d'environ 10 × 10 m avec 2 chambres par côté), mais le hall doit
  garder de la place au milieu pour de futurs mini-jeux.
- **Même direction artistique** que le reste (§8 de `CLAUDE.md` et
  `docs/PROMPT_GRAPHISMES.md`) : lo-fi, sombre, usé, désaturé sauf
  l'accent rouge-rose. Pense moquette élimée à motifs, papier peint qui
  se décolle, appliques et néons fatigués, une plante morte, une
  fontaine à eau, un panneau « SORTIE » qui grésille, des numéros de porte
  en laiton. Tout est construit en code avec le kit de décor : nouveaux
  meubles dans `scripts/decor/`, primitives fusionnées avec `merged()`, et
  jamais de modification d'une primitive partagée. Textures CC0 via
  `DecorKit.textured()` ; demande-moi avant d'en télécharger de nouvelles.

### Les portes

- La porte de chambre devient une **vraie porte** : une ouverture dans le
  mur (aujourd'hui `build_room_shell` fait un mur plein), un battant qui
  pivote sur ses gonds avec une animation, et une collision qui suit.
- **Seulement pendant un mini-jeu qui l'autorise** (un drapeau ou une
  option que le mini-jeu active), le joueur peut ouvrir **la porte de sa
  chambre** avec E pour aller dans le hall. Sinon, E sur la porte indique
  qu'elle est fermée.
- **Une fois ouverte, la porte reste ouverte**, et **tous les joueurs**
  peuvent alors entrer dans cette chambre et en sortir.
- L'état des portes passe par le serveur, comme tout le reste : le client
  demande par RPC `any_peer` + `call_local`, le serveur valide et diffuse.
  Un joueur qui charge la scène après coup doit recevoir l'état courant
  (voir le `_rpc_request_state` de la machine à sous : une RPC envoyée à
  un nœud pas encore chargé est perdue).

### Les avatars : un gros rat debout

- Les joueurs **se voient** désormais : chaque joueur apparaît chez les
  autres sous la forme d'un **gros rat qui se tient debout sur ses deux
  pattes**. Le joueur local reste en vue à la première personne
  (`player_look.gd`, inchangé pour les déplacements et le téléphone) et
  ne voit pas son propre rat.
- **Skin : cherche un modèle 3D de rat avec une veste en jean et des
  lunettes de soleil**, si ça existe sous une licence compatible.
  - Où chercher : Poly Pizza, Quaternius, Kenney, Sketchfab (modèles
    téléchargeables CC0 ou CC-BY), OpenGameArt, itch.io (assets
    gratuits).
  - Idéalement : glTF ou GLB, low-poly (lisible dans notre style lo-fi,
    léger pour 8 joueurs en Compatibility), riggé, avec au moins des
    animations de repos et de marche.
  - Si ce rat exact n'existe pas, propose le plus proche. Par exemple un
    rat debout ou humanoïde, auquel on ajoute en code une veste en jean
    (matériau denim, ou recolorisation du vêtement existant) et des
    lunettes de soleil attachées à l'os de la tête (`BoneAttachment3D`).
    En dernier recours, un rat modélisé en code avec le kit de décor,
    animé par tweens.
  - **Montre-moi les candidats avant tout téléchargement** : lien, auteur,
    licence, nombre de polygones, rig et animations, et une capture. Rien
    qui soit extrait d'un jeu existant, et pas de licence « usage
    personnel » ou « non commercial » : je veux pouvoir sortir le jeu.
    Ajoute chaque asset à `CREDITS.md`, avec l'attribution exigée pour du
    CC-BY.
- **Synchronisation** :
  - Position, orientation (lacet du corps, tangage de la tête) et état
    d'animation (repos ou marche selon la vitesse), envoyés en RPC
    **non fiables** à environ 15–20 Hz, relayés par l'hôte comme la voix.
  - Les autres clients **interpolent** pour que le mouvement soit fluide.
  - Les positions sont cosmétiques : elles ne comptent pour aucun score.
    Chaque client peut donc faire autorité sur sa propre position, mais
    rien de ce qui touche au score ou aux portes ne doit en dépendre côté
    serveur sans validation.
  - Reste sous la limite de 1170 octets par paquet EOS.
- Chaque joueur **apparaît dans sa propre chambre**, au même point de
  départ qu'aujourd'hui.

## Questions à me poser avant de coder

1. **Plan et taille du hall** : couloir d'environ 20 × 4,5 m, hall carré,
   ou autre ? Plafond, éclairage général (néons, appliques) ?
2. **Portes** :
   - Seul le propriétaire peut-il ouvrir sa porte, de l'intérieur, ou
     peut-on aussi ouvrir celle d'un autre depuis le hall (frapper,
     forcer) ?
   - Une porte ouverte se referme-t-elle à la fin du mini-jeu ?
3. **Où vit la scène partagée** :
   - Le lobby (`room.tscn`) devient-il aussi la maison partagée, portes
     fermées ?
   - Ou seuls les mini-jeux qui l'autorisent utilisent-ils la maison ?
   - Comment je teste en vrai avant que le prochain mini-jeu existe ? Par
     exemple, `Game_C` (aujourd'hui le placeholder) devient un mode
     « hall libre » de démonstration, portes autorisées, qui se termine
     au bout de N secondes avec 0 point.
4. **Avatars** :
   - Nom du joueur au-dessus du rat ?
   - Les rats se bloquent-ils entre eux (collision) ou se traversent-ils ?
   - Pendant un appel, le rat tient-il le combiné à l'oreille pour les
     autres ?
5. **Téléphones** : un téléphone par chambre comme aujourd'hui. En faut-il
   un dans le hall ?

## Contraintes du projet (rappel de `CLAUDE.md`)

- **Autorité serveur** : l'hôte est le peer 1. Toute RPC `any_peer` qu'un
  peer peut s'appeler à lui-même est en `call_local`. L'état mirroir est
  diffusé par le serveur, jamais calculé localement.
- **Gameplay de base inchangé** : même contrôleur (`player_look.gd`,
  script attaché avant `add_child()`), même téléphone et mêmes appels
  dans chaque chambre. Le combiné en main reste visible pendant un appel.
  `game_ui.gd` reste lié au lobby. Toute nouvelle UI modale va dans
  `_is_ui_open()` avec `MOUSE_FILTER_STOP`.
- Un appel ne se termine que si un joueur raccroche : il doit survivre aux
  changements de scène et aux déplacements dans le hall.
- **Contrat des mini-jeux** inchangé :
  `GameManager.finish_round({peer_id: points})`, une seule fois, côté
  serveur. Le hall est un **socle réutilisable** (comme
  `furnish_standard_room`), par exemple une fonction
  `build_house(parent, options)` plus un script de portes, qu'un mini-jeu
  instancie.
- **Rendu Compatibility et performances**, le gros point de vigilance
  (8 chambres meublées plus un hall dans une seule scène) :
  - Une chambre a 6 lumières, et le maximum est de 8 lumières visibles
    par mesh.
  - Les lumières sans ombre **traversent les murs** : sans précaution,
    les lampes d'une chambre éclairent la chambre voisine et le hall.
  - Prévois une stratégie : couches de rendu et `light_cull_mask` par
    chambre, ou masquer les chambres qu'on ne peut pas voir (porte fermée
    et joueur ailleurs), ou autre. Explique-la-moi avant de coder.
  - Une seule lumière avec ombre par zone visible.
  - Le cache de meshes de `DecorKit` doit servir pour les 8 chambres.
  - Mesure avec `scripts/dev/perf_scenes.tscn` (ajoute la scène) :
    0 image au-delà de 100 ms après préchauffage, et un régime correct
    (note le nombre d'images par seconde). Le PC de test le plus lent est
    une Radeon intégrée.
- **Préchauffage** : chaque nouveau type de matériau, de shader ou de
  lumière, le modèle du rat, son skinning et ses animations ont une étape
  dans `scripts/shader_warmup.gd`.
- `res://.env` ne bouge pas, les autoloads non plus. `NetworkManager.SOCKET_ID`
  reste alphanumérique.

## Vérification

- `bash scripts/dev/check_project.sh` doit rester entièrement vert.
- `scripts/dev/interaction_test.gd` : la porte refuse de s'ouvrir quand
  le mini-jeu ne l'autorise pas. Elle s'ouvre avec E quand c'est
  autorisé. On traverse la porte et on revient (vraie physique, comme les
  tests existants). Une porte ouverte le reste.
- Un test **réseau à deux instances** (sur le modèle de
  `scripts/dev/call_test.gd`, ENet en localhost) :
  - chacun apparaît dans sa chambre ;
  - le client ouvre sa porte et l'hôte la voit ouverte ;
  - le rat du client bouge chez l'hôte (positions reçues et interpolées) ;
  - un appel en cours tient pendant tout ça.
- Le test d'appel existant (`test_call.sh`) doit toujours passer.
- `scripts/dev/screenshot_ui.gd` : ajoute des vues du hall (depuis une
  porte, d'un bout à l'autre), d'une porte ouverte vue des deux côtés, et
  d'un rat (de face, de profil, en marche). Regarde-les avant de me dire
  que c'est fini, et montre-les-moi.
- Mets `CLAUDE.md` à jour : nouvelle section sur le hall (plan, portes,
  flux RPC, avatars, budget lumières, stratégie de visibilité), mise à
  jour du §8 (kit de décor) et du §6 (ce qui est vérifié ou non).
