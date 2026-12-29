# Ratscal

Un party game de rats arnaqueurs, au téléphone. 2 à 8 joueurs (meilleur à 4 et plus), chacun
enfermé dans sa chambre de motel avec un téléphone rouge. On s'appelle, on se met
d'accord, on ment. 18 mini-jeux, un classement, un podium.

Fait avec Godot 4.6 (moteur Compatibility), en ligne par Epic Online Services (P2P, aucun
serveur à louer, aucun compte à créer).

## Télécharger (Windows)

**[Ratscal_Windows.zip](https://github.com/YasinMIHCI/Ratscal/raw/main/release/Ratscal_Windows.zip)** (70 Mo).
Décompressez-le en entier avant de lancer le jeu. Tout le monde doit avoir la même version.

## Jouer

1. Lancez `Ratscal.exe` (les DLL à côté doivent rester avec lui).
2. Choisissez un nom et un chapeau.
3. Un joueur clique **HÉBERGER UNE LIGNE** et envoie le code du salon aux autres, qui
   cliquent **REJOINDRE UNE LIGNE**.
4. Mettez un casque : sans casque, les autres s'entendent en écho.

Windows peut afficher « Windows a protégé votre ordinateur » au premier lancement : le jeu
n'est pas signé (un certificat coûte cher). *Informations complémentaires* puis *Exécuter
quand même* si vous faites confiance à la personne qui vous l'a envoyé.

### Commandes (toutes modifiables dans Options > Commandes)

| Touche | Action |
|---|---|
| ZQSD / WASD, souris | bouger, regarder |
| E | téléphone, porte, bouton, machine, chaise... |
| Espace | sauter |
| C | pousser le rat devant soi (il tombe) |
| Clic droit / T | lancer un fromage (sur un autre rat, de préférence) |
| F / G | décrocher / raccrocher |
| M | couper / rouvrir son micro |
| Tab (maintenu) | scores, règles du jeu en cours, volume de chaque joueur |
| Ctrl (maintenu) / H | roue / grille des emotes |
| Échap | menu, options, quitter |
| F11 | plein écran / fenêtre |

## Les mini-jeux

Les deux boutons · Machine à sous · Pair ou impair · La radio · La roulette russe · Le
clown · On fait la paire · Le nombre du milieu · Le vote bienveillant · Le vote
malveillant · La patate chaude · Le Black Jack du rat · Les chaises musicales ·
L'imitateur · Casse du fromage (3+) · Le mot de travers (4+) · Vérité ou arnaque (3+) ·
Sonnerie fantôme (3+).

L'hôte choisit lesquels jouer, le nombre de tours (5, 10 ou 15), la cinématique d'intro, le
tuto avant chaque jeu et les événements surprise.

## Développer

- `CLAUDE.md` : l'architecture, les règles du projet, les bugs déjà corrigés. À lire
  avant de toucher au code.
- `docs/AUDIT_2026-12.md` : l'audit de décembre 2026 (ce qui n'allait pas, les avis de
  joueurs de jeux du même genre, ce qui a été ajouté).
- `docs/IDEES_MINIJEUX.md` : des idées de mini-jeux (celles déjà codées sont marquées).
- `CREDITS.md` : l'origine et la licence de chaque élément (sons, textures, modèles).
- `.env` (jamais publié) : les identifiants Epic. Sans lui, pas de partie en ligne. Après
  un clone, copiez `.env.example` en `.env` et remplissez-le, puis ouvrez le projet une
  fois dans Godot 4.6 pour qu'il importe les fichiers.

Vérifier le projet (Git Bash) :

```
bash scripts/dev/check_parallel.sh            # tout, en parallèle (~2 à 5 min)
bash scripts/dev/check_parallel.sh juice_test # un seul test
```

Exporter : Projet > Exporter > Windows Desktop, vers `Build_Windows/Ratscal.exe`.
