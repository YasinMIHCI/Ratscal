# Prompt — la cinématique d'intro (30 s, passable)

> À coller dans une nouvelle conversation Claude Code ouverte sur
> `C:\Users\Public\Documents\scam-lines`.

---

Tu vas faire la **cinématique d'introduction** de **Ratscal**, mon party
game Godot 4.6.2 (mini-jeux enchaînés, appels vocaux entre joueurs, 8
joueurs max). Elle dure **30 secondes**, se joue **au début de chaque
partie** (quand l'hôte clique DÉMARRER, avant le premier jeu) et chaque
joueur peut la **passer**.

**Avant toute chose, lis `CLAUDE.md` en entier.** Il documente
l'architecture, l'autorité serveur (§5), les bugs déjà corrigés à ne pas
réintroduire, la boucle de match de GameManager (§3, dont l'état TUTORIAL,
le modèle à suivre ici), la maison et les rats (§4c), la machine à sous
(§4b), la radio et sa bulle (§4e), le kit de décor et les règles de rendu
(§8), le son (§9).

## L'histoire (ton : absurde et drôle)

Notre rat — **un rat générique**, le même pour tout le monde, sans nom —
joue au casino et **perd tout son argent**. Deux **rats bodybuilders**
(les videurs du casino) l'embarquent et le **jettent dans sa chambre**,
puis **ferment la porte**. Une fois la porte fermée, ils lui font
comprendre — **par la bulle de la radio** de la chambre — que pour
regagner sa liberté, il doit **gagner ce jeu mortel contre les autres
joueurs**.

C'est drôle avant d'être sombre : le rat est pathétique, les videurs sont
ridicules (ils posent, ils gonflent les muscles), mais le visuel reste
celui du jeu (lo-fi, sombre, lampe rouge-rose, grain, VT323).

## Découpage proposé (à ajuster si un plan rend mal)

Les temps sont indicatifs ; le total ne dépasse pas `INTRO_SECONDS` (30).

1. **0–2 s — carton d'ouverture.** Noir, texte VT323 qui clignote comme un
   néon : « Il était une fois un rat qui croyait en sa chance. » Pluie
   (`amb_rain`).
2. **2–10 s — le casino.** Une petite salle de casino (nouvelle, voir plus
   bas), néons roses. Plan large puis plan rapproché : le rat tire le levier
   de la machine « SCAM CASINO » (`DecorProps.slot_machine` +
   `slot_machine_view.gd`, qui a déjà le spectacle du « DÉ-JACKPOT -67 » :
   étincelles, alarme, écran « -67 // ERREUR » — il est inutilisé depuis
   l'audit d'équilibrage, c'est l'occasion). Un compteur à l'écran style
   HUD « SOLDE : 1 000 $ » qui fond à chaque tirage jusqu'à **0 $**. Gags :
   il tire de plus en plus vite, retourne ses poches, une dernière pièce
   roule par terre et tombe dans une grille d'égout.
3. **10–12 s — l'effondrement.** Gros plan : le rat à genoux / effondré
   (choisis le clip UAL qui convient, voir plus bas), la machine affiche
   « FAUCHÉ ». Petit jingle comique descendant.
4. **12–18 s — les videurs.** Deux rats bodybuilders entrent par les deux
   côtés, font une pose de culturiste chacun (petit flash, ralenti d'une
   demi-seconde), l'attrapent chacun par un bras et le soulèvent : ses
   pieds pédalent dans le vide. Ils l'emportent : coupe sur **le hall de la
   maison** (`decor_hall.gd`), ils marchent jusqu'à **sa** chambre.
5. **18–21 s — le lancer.** Ils le balancent dans la chambre (vol en arc,
   atterrissage à plat sur le tapis), puis la porte **se referme** en
   claquant (`room_door.gd` : il faut une fermeture purement visuelle,
   locale — en jeu les portes ne se referment jamais, ne touche pas à
   cette règle-là).
6. **21–29 s — la radio.** Dans la chambre, porte fermée : la radio
   (`DecorProps.radio`) s'allume (son cadran et sa toile brillent comme
   dans « La radio »), la **bulle** au-dessus (`score_bubble.gd` en texte
   libre) s'écrit ligne par ligne, façon machine à écrire, avec un
   grésillement. Le rat se redresse et la regarde. Texte proposé (tu peux
   le resserrer s'il ne tient pas) :
   - « ICI LES VIDEURS DU SCAM CASINO. »
   - « TU NOUS DOIS 1 000 000 DE FROMAGES. »
   - « TU VEUX TA LIBERTÉ ? GAGNE LE JEU. »
   - « LES AUTRES RATS AUSSI. UN SEUL SORTIRA. »
   - « BONNE CHANCE. (ON RIGOLE : Y'A PAS DE CHANCE.) »
7. **29–30 s — fin.** Le rat tourne la tête vers le téléphone rouge. Coupe
   au noir sur le titre du jeu.

Mise en scène : caméra de cinéma (coupes franches + travellings lents en
tweens), **bandes noires** haut et bas, le grain / vignette du jeu
(`DecorKit.add_screen_fx`). Aucun dialogue parlé : les seuls mots sont les
cartons, le compteur et la bulle de la radio.

## Les personnages

- **Notre rat** : le rat des avatars (`rat_avatar.gd` + `rat_outfit.gd` :
  veste en jean peinte, lunettes), **sans étiquette de nom**. Il penche
  la tête comme en jeu : le propriétaire l'aime comme ça (« on dirait qu'il
  est défoncé »), ne le « répare » pas.
- **Les deux videurs** : **le même modèle de rat, gonflé** — pas de
  téléchargement. Plus grands (~×1,3) et surtout plus larges : grossis les
  os du torse, des épaules, des bras et du cou (un `SkeletonModifier3D`
  comme `PoseTweaks` dans `rat_outfit.gd`, ou `set_bone_pose_scale`),
  **débardeur** peint sur le mesh comme la veste en jean (même principe de
  masque par poids de peau, `rat_denim.gdshader` en variante ou un nouveau
  shader), lunettes noires, éventuellement une chaîne dorée. Ils doivent
  se lire « videurs body-buildés » au premier coup d'œil, de loin.
- **Animations** : la bibliothèque Quaternius UAL est déjà retargetée
  (`assets/models/ual/`, voir §4c). **Liste ses clips** et choisis ce qui
  colle (marche lourde, pose, porter, chute, se relever...). La « Danse »
  du rat (`emote/N`) peut servir pour un gag. Pas de nouveau modèle ni de
  nouveau clip téléchargé sans me demander.

## Le décor du casino

Une **petite salle de casino construite en code** avec le kit de décor
(§8) : plusieurs machines « SCAM CASINO » (`DecorProps.slot_machine`), une
table de roulette ou de cartes (nouveau prop dans `decor_props.gd` /
`decor_furniture.gd`, primitives + matériaux du kit), moquette, néons
roses. Respecte le budget de lumières (Compatibility, une seule lumière
ombrée, 8 lumières max par mesh) : préfère l'émissif.

## Quand et comment elle se joue (réseau)

- **Option de l'hôte** dans la salle d'attente, à côté de celle du tuto :
  « Cinématique d'intro (30 s) », cochée par défaut, mémorisée comme
  `tutorial` (user://settings.cfg [game]), **désactivée en headless** pour
  ne pas ralentir les tests.
- Nouvel état `MatchState.INTRO`, **ajouté à la fin** de l'enum (les
  autres valeurs gardent leur numéro). DÉMARRER → si l'option est cochée :
  INTRO, tout le monde change de scène vers la cinématique ; sinon le
  comportement actuel.
- La cinématique est **locale** à chaque joueur (rien n'est synchronisé
  pendant qu'elle tourne, elle est déterministe). Quand elle se termine ou
  qu'il la passe, le client envoie « j'ai fini » au serveur (RPC
  `any_peer, call_local`, voir §5).
- **On attend tout le monde** : le serveur lance le premier tour
  (`_srv_advance_to_next_round`, donc le tuto s'il est activé) quand
  **tous** les joueurs de `NetworkManager.players` ont fini ou passé, ou
  au plus tard après une **limite de sécurité** (30 s + une marge pour le
  chargement), ou si quelqu'un quitte. Celui qui a passé voit « En attente
  des autres joueurs... (n / N) » par-dessus l'image figée.
- **Passer** : une nouvelle action `Controls` « Passer la cinématique »
  (Espace par défaut, rebindable dans l'onglet Commandes), **à maintenir
  ~1 s** (un anneau qui se remplit, « Maintenir ESPACE pour passer ») pour
  ne pas la passer par accident.
- Les appels en cours **tiennent** (règle de base : seul un joueur qui
  raccroche termine un appel) — la voix continue pendant la cinématique.
- Un client qui arrive en retard (charge la scène après les autres) la
  voit quand même, ou directement l'attente si la limite est dépassée.

## Son

Réutilise ce qui existe (`AudioManager.SOUNDS` : sons de la machine à
sous, le « DÉ-JACKPOT », portes, pas — plus graves pour les videurs —,
grésillement, jingles). Musique : celles du jeu, ou rien. Un son
manquant : synthétise-le dans `scripts/dev/audio/synth_sounds.py`, ou
**demande-moi avant de télécharger** quoi que ce soit (CC0 de préférence,
une ligne dans CREDITS.md).

## Vérifications attendues

- La scène tourne jusqu'au bout en temps accéléré (`Engine.time_scale`),
  émet sa fin **une seule fois** ; maintenir l'action la passe ; la
  relâcher avant 1 s ne la passe pas.
- **Test à deux instances** (ENet localhost via `NetworkManager.use_peer`,
  comme `test_leave.sh`) : les deux entrent dans INTRO ; le client passe,
  l'hôte non → le premier tour ne démarre qu'à la fin de l'hôte ; un appel
  en cours tient du début à la fin ; la limite de sécurité fonctionne. À
  ajouter à `check_project.sh`.
- `perf_scenes.tscn -- --warmup` : 0 image > 100 ms (nouveaux matériaux /
  shaders → une étape dans `shader_warmup.gd`, voir §8).
- Captures des moments clés dans `screenshot_ui.gd` (`--intro-only`) :
  casino, dé-jackpot, les videurs qui posent, le lancer, la bulle de la
  radio. **Regarde-les** avant de dire que c'est fini.
- Mets `CLAUDE.md` à jour (nouvelle section + état INTRO dans §3, ce qui
  est vérifié dans §6) et `CREDITS.md` si un fichier est ajouté.

## Si tu bloques

Pose-moi la question plutôt que de deviner : un plan qui rend mal, un clip
d'animation qui manque, un son introuvable, ou si 30 s ne suffisent pas
pour tout raconter (dis-moi quoi couper).
