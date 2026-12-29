# Crédits — Ratscal

Tous les assets tiers sont publiables librement. Les meubles et objets 3D
(buffet, téléphone, télé, porte, boutons, lampes, machine à sous, hall…) sont modélisés en code par
le projet (`scripts/decor/`), sans modèle externe. Les seuls modèles 3D externes sont ceux des
avatars (section « Modèles 3D » plus bas). Les shaders
(`assets/shaders/`) sont écrits pour le projet.

## Textures — ambientCG (CC0 1.0, domaine public)

Source : https://ambientcg.com — licence : https://docs.ambientcg.com/license/
Seules les maps Color, NormalGL et Roughness (1K-JPG) sont gardées.

| Dossier | Asset | Page | Utilisation |
|---|---|---|---|
| `assets/textures/Wallpaper001C/` | Wallpaper 001 C | https://ambientcg.com/view?id=Wallpaper001C | murs |
| `assets/textures/WoodFloor064/` | Wood Floor 064 | https://ambientcg.com/view?id=WoodFloor064 | sol |
| `assets/textures/Plaster007/` | Plaster 007 | https://ambientcg.com/view?id=Plaster007 | plafond |
| `assets/textures/PaintedWood008C/` | Painted Wood 008 C | https://ambientcg.com/view?id=PaintedWood008C | buffet, porte, socles |
| `assets/textures/PaintedWood005/` | Painted Wood 005 | https://ambientcg.com/view?id=PaintedWood005 | plinthes, télé, encadrement |
| `assets/textures/Carpet008/` | Carpet 008 | https://ambientcg.com/view?id=Carpet008 | moquette du hall |
| `assets/textures/Wallpaper002C/` | Wallpaper 002 C | https://ambientcg.com/view?id=Wallpaper002C | papier peint taché du hall |

## Sons — Kenney (CC0 1.0, domaine public)

Source : https://kenney.nl — licence : `assets/sounds/Kenney-License.txt`
(Creative Commons Zero). Seuls les fichiers utilisés sont gardés, sous leur
nom d'origine, dans `assets/sounds/`. Ils servent à la machine à sous
(`scripts/slot_machine_view.gd`) ; « Pair ou impair »
(`scripts/minigame_pair_impair.gd`) en réutilise certains, sans nouveau fichier.

| Fichier | Pack | Page | Utilisation |
|---|---|---|---|
| `metalLatch.ogg` | RPG Audio | https://kenney.nl/assets/rpg-audio | levier ; Pair ou impair : portes verrouillées à 0:00 |
| `metalClick.ogg` | RPG Audio | https://kenney.nl/assets/rpg-audio | arrêt du rouleau ; Pair ou impair : chaque porte comptée ; roulette russe : tir à blanc (`gun_click`) |
| `handleCoins.ogg`, `handleCoins2.ogg` | RPG Audio | https://kenney.nl/assets/rpg-audio | pièces (jackpot, +10) |
| `tick_004.ogg` | Interface Sounds | https://kenney.nl/assets/interface-sounds | tic du rouleau ; Pair ou impair : bip des 10 dernières secondes |
| `confirmation_004.ogg` | Interface Sounds | https://kenney.nl/assets/interface-sounds | petit gain |
| `bong_001.ogg` | Interface Sounds | https://kenney.nl/assets/interface-sounds | 0 point ; Pair ou impair : aucune porte ouverte |
| `error_003.ogg` | Interface Sounds | https://kenney.nl/assets/interface-sounds | petite perte |
| `threeTone2.ogg` | Digital Audio | https://kenney.nl/assets/digital-audio | +10 ; Pair ou impair : PAIR |
| `zapThreeToneDown.ogg` | Digital Audio | https://kenney.nl/assets/digital-audio | -10 ; Pair ou impair : IMPAIR |
| `jingles_NES12.ogg` | Music Jingles | https://kenney.nl/assets/music-jingles | jackpot |
| `jingles_NES11.ogg` | Music Jingles | https://kenney.nl/assets/music-jingles | dé-jackpot |
| `lowFrequency_explosion_001.ogg` | Sci-fi Sounds | https://kenney.nl/assets/sci-fi-sounds | dé-jackpot (boum) |
| `forceField_000.ogg` | Sci-fi Sounds | https://kenney.nl/assets/sci-fi-sounds | dé-jackpot (alarme) |

Ajoutés avec l'habillage sonore (2026-10-13), joués par `autoloads/audio_manager.gd`
(table `SOUNDS`) :

| Fichier | Pack | Page | Utilisation |
|---|---|---|---|
| `click_002.ogg`, `back_002.ogg`, `open_001.ogg`, `close_001.ogg`, `error_004.ogg`, `confirmation_001.ogg`, `confirmation_002.ogg`, `maximize_003.ogg`, `minimize_003.ogg`, `tick_001.ogg`, `tick_002.ogg` | Interface Sounds | https://kenney.nl/assets/interface-sounds | interface : clic, retour, ouverture / fermeture de panneau, erreur, confirmation, roue des danses, curseurs, frappe au clavier |
| `rollover2.ogg`, `switch7.ogg` | UI Audio | https://kenney.nl/assets/ui-audio | survol d'un bouton, case à cocher |
| `footstep_wood_000..004.ogg`, `footstep_carpet_000..004.ogg` | Impact Sounds | https://kenney.nl/assets/impact-sounds | pas : parquet des chambres, moquette du hall |
| `impactWood_light_000..002.ogg` | Impact Sounds | https://kenney.nl/assets/impact-sounds | porte fermée à clé (le battant cogne) |
| `impactGeneric_light_001.ogg`, `impactPlate_heavy_000.ogg` | Impact Sounds | https://kenney.nl/assets/impact-sounds | combiné décroché / raccroché |
| `impactPunch_medium_000.ogg`, `impactBell_heavy_000.ogg` | Impact Sounds | https://kenney.nl/assets/impact-sounds | Les deux boutons : appui, cloche de nouvelle manche |
| `impactMetal_light_000..002.ogg` | Impact Sounds | https://kenney.nl/assets/impact-sounds | ambiance : le radiateur cogne ; roulette russe : barillet rechargé (`gun_spin`) |
| `doorOpen_1.ogg`, `doorOpen_2.ogg`, `creak1..3.ogg` | RPG Audio | https://kenney.nl/assets/rpg-audio | porte qui s'ouvre, grincements (portes, plafond du hall) |
| `chip-lay-1.ogg`, `chips-stack-1.ogg` | Casino Audio | https://kenney.nl/assets/casino-audio | machine à sous : jeton, jetons sur un gain |
| `jingles_SAX01.ogg`, `jingles_SAX03.ogg`, `jingles_SAX07.ogg`, `jingles_SAX10.ogg`, `jingles_SAX14.ogg`, `jingles_PIZZI07.ogg` | Music Jingles | https://kenney.nl/assets/music-jingles | début de manche, scores, résultats finaux ; Les deux boutons : coopération, trahison réussie / subie |

Musiques des emotes : le dossier `assets/music/emotes/` (voir son `LISEZ-MOI.txt`) est à
remplir par le propriétaire, une musique par emote — ajoutez ici une ligne par fichier
(auteur, licence, page).

La cinématique d'intro (2026-10-20, `scripts/intro/intro_cinematic.gd`) n'ajoute aucun
fichier : elle rejoue ceux des tableaux ci-dessus et les sons synthétisés (ids `intro_*`
d'AudioManager : pas lourds = parquet plus grave, pièce = `impactMetal_light`, flash =
`switch7`, prise / porte qui claque = `impactPunch_medium` / `impactWood_light` /
`impactPlate_heavy`, tristesse = `jingles_PIZZI07`, titre = `jingles_SAX10`, grésillement
de la radio = `synth/tv_static`, sonnerie = `synth/phone_bell`), plus ceux de la machine à
sous (dé-jackpot).

## Sons — OpenGameArt (CC0 1.0, domaine public)

| Fichier | Original | Auteur / page | Utilisation |
|---|---|---|---|
| `assets/sounds/gunshot_22_magnum.ogg` | `22 Magnum.wav` (pack « gunshots ») | kurt — https://opengameart.org/content/gunshots | roulette russe : la vraie balle (`gun_bang`). Converti (mono 48 kHz, silence de tête coupé, normalisé -14 LUFS, Vorbis q5), téléchargé avec l'accord du propriétaire le 2026-10-17 |

## Icônes des mini-jeux — faites par le projet

`assets/icons/games/*.png` (pixel art 24×24 : les deux boutons, la machine à sous, la
porte entrouverte, le « ? » par défaut), dessinées en code par
`scripts/dev/make_game_icons.py`, sans source extérieure.

`assets/icons/app/rat_icon.png` / `.ico` (icône du jeu : tête de rat à lunettes, col en jean, 32×32 agrandi) :
dessinée en code par `scripts/dev/make_app_icon.py`, sans source extérieure.

## Sons synthétisés par le projet

`assets/sounds/synth/*.ogg`, générés par `scripts/dev/audio/synth_sounds.py` (Python +
ffmpeg, aucune source extérieure) : sonnerie du téléphone à cloches, tonalité de retour
d'appel et tonalité occupé (norme française, 440 Hz), cadran rotatif « 6-7 », souffle de
ligne, bourdonnement des tubes fluorescents et des néons, ventilateur, neige de la télé,
pluie de nuit, tic-tac de l'horloge.

`assets/sounds/synth/juice_*.ogg`, générés par `scripts/dev/audio/synth_juice.py` (même
principe, 2026-12-29, aucune source extérieure) :

| Fichier | Utilisation |
|---|---|
| `juice_win`, `juice_bigwin`, `juice_lose`, `juice_coin` | points gagnés, gros gain, points perdus, pièces du tableau des scores |
| `juice_pop`, `juice_tick`, `juice_whoosh`, `juice_slam` | fenêtres et messages, compteurs, lignes qui glissent, grands titres |
| `juice_drumroll`, `juice_cymbal`, `juice_applause` | roulement avant un résultat, sa cymbale, le podium |
| `juice_heartbeat`, `juice_buzzer`, `juice_sting` | dix dernières secondes, temps écoulé, événement surprise |
| `juice_levelup` | niveau gagné, prise de la tête |
| `juice_throw`, `juice_splat`, `juice_jump` | fromage lancé, fromage reçu, saut |
| `juice_linebeep` | trois dernières secondes d'un appel |

`assets/sounds/synth/*.ogg`, générés par `scripts/dev/audio/synth_goofy.py` (même principe,
2026-12-29, aucune source extérieure) :

| Fichier | Utilisation |
|---|---|
| `juice_chip`, `juice_mult`, `juice_fire`, `juice_total` | décompte des points : jetons, multiplicateur, flammes, total |
| `goofy_boing`, `goofy_whistle`, `goofy_thud`, `goofy_squeak`, `goofy_birds` | pousser un rat : le gant, le vol, la chute, les petits oiseaux |
| `phone_ghost`, `boom_kaboom`, `boom_bell` | « Sonnerie fantôme » : la sonnerie, l'explosion, les oreilles qui sifflent |
| `noise_siren`, `noise_mosquito`, `noise_moped`, `noise_modem`, `noise_cuckoo`, `noise_whoopee`, `noise_cow`, `noise_laser` | « L'imitateur » : les bruits à refaire (les autres viennent du jeu) |

## Chapeaux et podium — faits par le projet

Les 11 chapeaux (`scripts/house/rat_outfit.gd`, `build_hat`), le podium et les fromages sont
modelés en code avec des formes simples, sans source extérieure.

## Musique — OpenGameArt (CC0 1.0, domaine public)

Découpées, normalisées à -20 LUFS et bouclées en fondu enchaîné de 3 s (ffmpeg) dans
`assets/music/`.

| Fichier | Morceau | Auteur | Page | Utilisation |
|---|---|---|---|---|
| `moil_loop.ogg` | « Moil » | Ruskerdax | https://opengameart.org/content/moil | menu, mini-jeux |
| `drunken_saloon_loop.ogg` | « Drunken Saloon » | iamoneabe | https://opengameart.org/node/139016 | salon (attente, scores) |

## Modèles 3D

### Le rat — « Rat Dancing » par Darkamemaster (CC-BY 4.0)

This work is based on "Rat Dancing"
(https://sketchfab.com/3d-models/rat-dancing-fad3e5dbe6694521934ab5a4e1ef840d) by
Darkamemaster (https://sketchfab.com/rodrigoulisesvelizsorto) licensed under CC-BY-4.0
(http://creativecommons.org/licenses/by/4.0/).

Fichiers : `assets/models/rat/` (`rat.gltf` = le `scene.gltf` d'origine renommé,
`scene.bin`, `textures/`, licence d'origine dans `License.txt`). Modifications faites
par le projet : retargeting humanoïde à l'import, veste en jean peinte sur le maillage
(`assets/shaders/rat_denim.gdshader`), lunettes de soleil et combiné ajoutés en code,
animations de marche / repos remplacées par celles de Quaternius (ci-dessous). Sa danse
(animation Mixamo fournie avec le modèle) est découpée en 4 emotes.

### Animations — Quaternius, Universal Animation Library (CC0 1.0, domaine public)

Source : https://quaternius.com/packs/universalanimationlibrary.html (version
Standard, gratuite) — licence : `assets/models/ual/License.txt`. Fichier gardé :
`assets/models/ual/AnimationLibrary_Godot_Standard.glb` (rig humanoïde + mannequin).
Les avatars rats du hall (`scripts/house/rat_avatar.gd`) jouent ses clips `Idle`,
`Walk` et `Jog_Fwd`, retargetés à l'import (`ual_bone_map.tres`). Son mannequin ne sert
que si le modèle du rat manque.

### Téléphone rouge, combiné, abat-jour — modélisés pour le projet (2026-11-23)

Modélisés dans Blender 5.2 pour Ratscal (aucune ressource tierce) :
`assets/models/props/rotary_phone.glb`, `handset.glb`, `lamp_shade.glb` ; la source est
`assets/models/props_src/props_source.blend` (scène « Ratscal_props », ignorée par Godot).
Les matériaux sont ceux du kit de décor (`DecorProps.model()`), pas ceux du glTF.

## Polices — Google Fonts (SIL Open Font License 1.1)

Le texte de la licence est à côté de chaque police (`*-OFL.txt`).

| Fichier | Police | Auteurs | Source |
|---|---|---|---|
| `assets/fonts/VT323-Regular.ttf` | VT323 | The VT323 Project Authors (Peter Hull) | https://github.com/google/fonts/tree/main/ofl/vt323 |
| `assets/fonts/Caveat-Variable.ttf` | Caveat | The Caveat Project Authors (Impallari Type) | https://github.com/google/fonts/tree/main/ofl/caveat |

## Moteur et plugins

- Godot Engine — MIT — https://godotengine.org/license
- GD-EOS — MIT — https://github.com/Daylily-Zeleen/GD-EOS
- Epic Online Services SDK — licence EOS d'Epic Games
