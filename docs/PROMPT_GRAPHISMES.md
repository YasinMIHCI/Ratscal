# Prompt — refonte graphique de Ratscal

> À coller dans une nouvelle conversation Claude Code ouverte sur
> `C:\Users\Public\Documents\scam-lines`, avec l'image de référence jointe.

---

Tu vas faire la refonte graphique de **Ratscal**, mon jeu Godot 4.6.2
(party game multijoueur sur la tromperie au téléphone : des mini-jeux
enchaînés, des appels vocaux entre joueurs). Aujourd'hui, tout le décor est
de la géométrie procédurale grise (boîtes et plans) construite par script.
Je veux un rendu qui ressemble à un **vrai jeu que je peux sortir** :
textures, meubles, éclairage, ambiance.

**Avant toute chose, lis `CLAUDE.md` en entier.** Il documente
l'architecture, les conventions et plusieurs bugs déjà corrigés qu'il ne
faut pas réintroduire.

## Direction artistique (image jointe)

Inspire-toi de l'esthétique de l'image jointe — l'ambiance, pas les
éléments exacts ni les assets d'un jeu existant :

- Une pièce sombre et usée, presque dans le noir, murs défraîchis (papier
  peint ou plâtre abîmé, bois patiné), coins dans l'ombre.
- **Une seule source de lumière forte, chaude, rouge-rose**, posée sur
  l'élément central : un **téléphone à cadran rouge** sur un buffet bas en
  bois usé (portes à boutons ronds). Halo et bloom rose autour.
- Détails narratifs au mur : une **feuille de papier déchirée punaisée**
  avec une liste manuscrite numérotée (dans l'image : conseils du genre
  « préviens tes amis si tu as besoin d'aide », « 4. DÉCROCHE LE
  (TÉLÉPHONE) ! »), un poster délavé (un chat dans l'image).
- Une **vieille télé cathodique** qui affiche une mire de couleurs (barres
  SMPTE).
- Ton général : lo-fi, inquiétant mais un peu cosy, désaturé sauf l'accent
  rouge ; contraste fort ; un léger grain et un vignettage conviendraient.
  Ça colle au thème du jeu : le téléphone est au cœur de tout.

## Périmètre

1. **Le salon** (`scenes/room.tscn`, construit par
   `scripts/room_visuals_setup.gd`) : la pièce d'attente entre les
   mini-jeux. Mobilier, textures, éclairage, le téléphone comme pièce
   maîtresse.
2. **Le mini-jeu « Les deux boutons »**
   (`scripts/minigame_two_buttons.gd`, scène construite dans `_ready()`) :
   même univers. Les deux piédestaux (vert = coopérer, rouge = trahir)
   peuvent devenir de gros boutons type arcade ou interrupteurs d'époque.
   Le panneau de règles (un `Label3D` au mur) pourrait devenir une vraie
   feuille punaisée, dans l'esprit de l'image — tant que ça reste lisible
   et que le texte personnalisé (partenaire de la manche, résultat de la
   manche précédente) continue de s'afficher.
3. **Harmoniser** le menu principal (`scripts/main.gd`, shader de
   scanlines), l'interface du téléphone (`scripts/call_ui.gd`), l'écran de
   partie (`scripts/game_ui.gd`), le HUD et la bulle des scores
   (`scripts/score_bubble.gd`) avec cette direction.

Propose d'abord un plan (ambiance, liste des assets, choix techniques) et
pose-moi tes questions avant les grosses décisions. Avance ensuite par
étapes, en me montrant le résultat à chaque étape.

## Ce qui ne doit PAS casser (gameplay)

- Le contrôleur joueur unique `scripts/player_look.gd` (déplacement,
  visée, interaction « E ») et ses enfants `Head` → `Camera3D`.
- Les **groupes** qui rendent les objets interactifs : `interactable_phone`
  (le téléphone, dans chaque scène), `interactable_button_cooperate` et
  `interactable_button_betray`. Chacun doit garder un `StaticBody3D` avec
  sa collision, atteignable à moins de `interact_distance` (2,5 m).
- Les collisions des murs, du sol et des meubles : le joueur doit pouvoir
  marcher jusqu'au téléphone et aux boutons.
- L'effet local d'appui sur les boutons (`_play_press_effect`), la bulle
  des scores, le chrono, l'interface du téléphone.
- Si tu déplaces le téléphone ou les boutons, mets à jour les positions
  visées dans `scripts/dev/interaction_test.gd`.

## Contraintes techniques

- **Renderer « Compatibility » (OpenGL 3.3)**, à garder : les PC de test
  ont des GPU intégrés modestes (AMD Radeon intégré, et un second PC plus
  lent). Vérifie dans la doc de Godot 4.6 ce que ce renderer supporte
  vraiment (glow, brouillard, lightmaps…) avant de t'appuyer dessus ;
  préfère l'éclairage précalculé et des shaders simples aux effets lourds
  en temps réel. Vise 60 images/s sur ces machines.
- **Freezes au premier affichage** : ce renderer compile les shaders la
  première fois qu'il dessine quelque chose de nouveau, ce qui figeait le
  jeu sur le PC lent. `scripts/shader_warmup.gd` précompile tous les types
  de matériaux et de lumières pendant le menu : **ajoute-y chaque nouveau
  type** (textures, normal maps, transparence, émission, ombres, shaders
  custom, post-traitement…). `scripts/dev/perf_scenes.tscn` (en fenêtré,
  option `-- --warmup`) mesure les temps de premier chargement ; le jeu
  logue aussi toute image bloquée plus de 0,5 s (`[Perf]` dans
  `user://logs/godot.log`).
- **Assets** : uniquement des assets que je peux publier librement — CC0
  de préférence (Poly Haven, ambientCG, Kenney, Quaternius…) ou créés par
  toi. Rien d'extrait d'un jeu existant. Tiens un fichier `CREDITS.md`
  (source + licence de chaque asset). Si un téléchargement est nécessaire,
  dis-moi lequel et d'où avant de le faire.
- **Poids** : le `.exe` exporté fait ~100 Mo ; garde les textures
  raisonnables (1K, 2K au maximum pour les pièces maîtresses) et
  compressées.

## Vérification à chaque étape

- `bash scripts/dev/check_project.sh` doit rester entièrement vert :
  compilation, démarrage, interactions jouées au clavier dans chaque scène,
  appel et voix à deux instances pendant une vraie partie.
- Captures d'écran sans jouer : `scripts/dev/screenshot_ui.tscn` (en
  fenêtré) écrit des PNG dans `user://screenshots/` — étends-le pour
  capturer les nouvelles vues et regarde-les avant de me dire que c'est
  fini.
- Mets `CLAUDE.md` à jour avec les nouvelles conventions (où sont les
  assets, comment ajouter un meuble interactif, ce qu'il faut ajouter au
  préchauffage des shaders).
