# Audit d'équilibrage — résultats (2026-10-17)

Simulations : `scripts/dev/balance_sim.tscn` (headless, ~90 s, hors
check_project.sh) — réutilise les fonctions de score du serveur sans les
modifier. Résultats bruts : `user://balance_report.json`. Aucune règle n'a
été changée.

Tes choix : un peu de hasard ; supprimer les ±67 ; points bruts ; pas de
rattrapage.

## Faits du code
- 10 mini-jeux, 10 tours, sac de tirage : **chaque jeu est joué exactement
  une fois par partie** (seul l'ordre change).
- Pas d'avantage d'ordre de passage (score moyen identique par ordre
  d'arrivée).

## Points par joueur et par tour (4 joueurs, profils mélangés)
| Jeu | Moyenne | Écart-type | Min..max |
|---|---|---|---|
| Deux boutons | 12,6 | 8,9 | 0..36 |
| Machine à sous | 0 | **21,4** | -167..208 |
| Pair ou impair | 0 | 1,4 | -2..2 |
| La radio | 2,1 | 2,5 | 0..5 |
| Roulette russe | 1,3 | 2,2 | 0..5 |
| Le clown | 2,5 | 2,5 | 0..5 |
| On fait la paire | 1,1 | 1,0 | 0..2 |
| Nombre du milieu | 0,9 | 1,4 | 0..3 |
| Vote bienveillant | 0,8 | 1,0 | 0..2 |
| Vote malveillant | -0,8 | 1,0 | -2..0 |

## Problèmes, par gravité
1. **La machine à sous décide la partie** : 86 % de la variance du score
   final (4 et 8 joueurs) ; responsable de 46-71 % des renversements au
   dernier tour. Sans les ±67 : encore 58 %.
2. **Deux boutons : être AFK rapporte deux fois plus que coopérer**
   (un choix manquant = trahison) : AFK/toujours trahir 18 pts, toujours
   coopérer 9. Trahir domine. Et 0..36 points écrase les jeux à ±2..5.
3. **Nombre impair aux deux boutons** : 8,5 pts à 3 joueurs, 10,1 à 5 contre
   12,6 en pair (le banc coûte).
4. **À 2 joueurs plusieurs jeux sont automatiques** : la radio (+5 presque
   toujours), le nombre du milieu et les votes (égalité : les deux marquent).
5. **Roulette : tirer sur les autres domine** (2,35 pts contre ~0 en se
   visant soi-même).
6. **Vote bienveillant : ne pas voter vaut mieux que voter au hasard**
   (1,17 contre 0,74) ; malveillant : l'inverse (-1,2 contre -0,75). Une
   coalition qui vote groupé se protège / se sert.
7. **Pair ou impair** : espérance 0 quelle que soit la stratégie ; ±2, poids
   quasi nul (0-2 %).
8. Renversement par le dernier tour : 11-13 % aujourd'hui.

## Propositions simulées à l'époque (avant / après, part de variance n=4 / n=8)
| Variante | Machine | Deux boutons | Radio | Clown | Roulette | Renversement |
|---|---|---|---|---|---|---|
| Actuel | 86 / 87 % | 11 / 10 % | 1 % | 1 % | 0 % | 11-13 % |
| Sans ±67 (décidé) | 58 / 62 % | 32 / 29 % | 4 % | 4 % | 0 % | 12-13 % |
| A : sans ±67, table -5..+5 (écart 1,8), deux boutons ÷3 | 44 / 50 % | 4 / 8 % | 15 % | 14 % | 10 % | 16-18 % |
| **B : table -3..+3 (écart 1,2), deux boutons ÷3, AFK = 0 et partenaire +3** | **19 / 24 %** | **19 / 20 %** | 18 % | 17 % | 11 % | 16-18 % |

Proposition B (recommandée) — à appliquer seulement avec ton accord :
- `PRIZE_WEIGHTS` = {-3:20, -2:80, -1:200, 0:400, 1:200, 2:80, 3:20} ;
- deux boutons : +1/+1, +2/0, 0/0 (÷3) ;
- deux boutons : choix manquant = 0 pour l'absent, +3 (÷3 → +1) pour son
  partenaire.

## Questions tranchées le 2026-10-17 (voir plus bas)
1. Appliquer la proposition B (ou A) ?
2. 10 tours (= chaque jeu une fois) : on garde ?
3. Les jeux triviaux à 2 joueurs : un minimum de 3 joueurs pour eux ?
4. Pair ou impair et les votes pèsent peu : monter leurs points ?

## Décisions et version appliquée (2026-10-17)
- Machine à sous : de -5 à +5 (plus de ±67 ni ±10) :
  `PRIZE_WEIGHTS` = {-5:15, -3:60, -2:120, -1:180, 0:250, 1:180, 2:120,
  3:60, 5:15} (écart-type d'un tirage 1,8).
- Deux boutons : « pas autant » que ÷3 → ÷1,5 : +2/+2, +4/0, 0/0.
- Deux boutons : pas de choix = 0 pour l'absent, +1 pour son partenaire.

### Résultat simulé de la version appliquée (4 joueurs / 8 joueurs)
| Jeu | Part de variance du classement | Avant |
|---|---|---|
| Deux boutons | 37 % / 37 % | 11 % / 10 % |
| Machine à sous | 26 % / 31 % | 86 % / 87 % |
| La radio | 12 % / 8 % | 1 % |
| Le clown | 12 % / 12 % | 1 % |
| Roulette russe | 5 % / 3 % | 0 % |
| Les autres | 1-4 % chacun | ~0 % |

- Deux boutons : AFK 0 pt (avant 18), toujours coopérer 6, toujours trahir
  12, donnant-donnant 8,5. Trahir domine toujours (c'est le dilemme du
  prisonnier), mais ne rien faire ne paie plus.
- Machine : un joueur qui tire 15 fois a un écart-type de 7 points (avant
  ~30) ; ne jamais jouer reste possible (espérance 0).
- Renversement au dernier tour : 14 % (4 joueurs), 17 % (8 joueurs) ; les
  deux boutons et la machine en sont responsables pour moitié.
- Profils (4 joueurs) : compulsif 46 % de victoires, prudent 20 %, au
  hasard 22 %, AFK 0 %.

### Départ d'un joueur (après 5 tours sur 10)
Ses points restent ; il gagne encore 7 % des parties à 3 et 4 joueurs,
2 % à 8 (une part égale serait 33 / 25 / 12 %) : partir ne laisse pas un
score « gelé » gagnant, sauf avance énorme.

## Questions tranchées (2026-10-17, suite)
1. Les deux boutons à 37 % : on garde.
2. Le banc des deux boutons (nombre impair) : pas de compensation. Règle
   générale du propriétaire : un joueur qui ne joue pas reste à 0 point —
   on ne lui en enlève pas, on ne lui en donne pas (déjà le cas partout :
   banc 0, absent 0, machine jamais tirée 0, porte fermée 0).
3. Jeux automatiques à 2 joueurs : on les garde dans le tirage.
4. Pair ou impair et les votes : points inchangés.

## Les cinq jeux du 29 décembre 2026 (estimation)
Modèle simple (tous les joueurs de même force, 6 000 manches), à côté du barème réel :

| Jeu | 4 joueurs : moyenne / écart | 8 joueurs : moyenne / écart | Min..max |
|---|---|---|---|
| L'imitateur | 4,0 / 2,5 | 4,0 / 2,8 | 1..19 |
| Casse du fromage | 5,0 / 2,1 | 4,6 / 2,1 | 0..12 |
| Le mot de travers | 1,7 / 1,6 | 2,0 / 1,6 | 0..4 |
| Vérité ou arnaque | 2,7 / 1,2 | 6,3 / 1,9 | 0..13 |
| Sonnerie fantôme | 1,8 / 2,1 | 0,9 / 1,6 | -6..10 |

Leur écart est celui des autres jeux (la machine : environ 1,8 par tour ; les deux boutons
restent les plus lourds). Le décompte « à la Balatro » ne change aucun score : c'est
seulement la façon de montrer les points.

## Limites
- Les profils sont un modèle : la part sociale (qui on appelle, qui on
  croit) ne se simule pas ; elle est approchée par une « compétence
  sociale » (chance de deviner juste) et des coalitions.
