# Zero Tolerance Jaguar : fiche de test sur console

Merci de tester ! Deux ROM sont fournies, toutes deux de 4 Mo :

| Fichier | Rôle |
|---------|------|
| `Zero Tolerance (Jaguar) <date>.j64` | Le jeu. |
| `Zero Tolerance (Jaguar) DIAG <date>.j64` | Le même jeu, avec des indicateurs de diagnostic (voir plus bas). |

`<date>` est la date et l'heure de fabrication (par exemple `2026-12-28 15h30`) : elle identifie la version.

## Installation

- **SkunkBoard** : `jcp "Zero Tolerance (Jaguar) DIAG <date>.j64"`. Éteignez la console avant de brancher
  l'alimentation de la carte.
- **Cartouche flash** (GameDrive, etc.) : copier le `.j64` et le lancer comme une ROM normale.
- Testez d'abord la ROM **DIAG**, puis la ROM normale.

## Commandes

| Jaguar | Jeu |
|--------|-----|
| Croix directionnelle | Avancer, reculer, tourner |
| B | Tirer |
| A, C | Actions A et C de la Mega Drive |
| Pause ou Option | Start (carte, passer les écrans) |

## Ce que nous voulons savoir

1. **Le jeu démarre-t-il ?** Logos, titre, introduction, choix du commando, briefing.
2. **La vue 3D** : s'affiche-t-elle en plein écran ? Les murs portent-ils bien les textures
   « DOCKBRIDGE ROOM 2 » et les portes ? Le ciel montre-t-il les étoiles et la planète orange ?
   Les textures sont lissées (diagonales adoucies) : y a-t-il des murs aux mauvaises
   textures, surtout en arrivant dans un nouveau niveau ?
3. **L'arme et le HUD** : l'arme au centre-bas, l'inventaire en haut, les compteurs en bas,
   la photo du commando au-dessus du compteur de gauche.
4. **La fluidité** (ROM DIAG, voir ci-dessous) : relevez la ligne de mesure :
   - sur l'**écran titre** (le grand « ZERO TOLERANCE » qui défile, avec le personnage) ;
   - en jeu, en avançant et en tournant.
5. **La sauvegarde** : après avoir terminé un niveau, éteignez puis rallumez la console : le
   mot de passe doit apparaître dans les options (Password) et une nouvelle partie doit repartir
   de ce niveau. * + # + Option sur le titre efface la sauvegarde.
6. **Le son** : la musique de l'introduction et des niveaux, les bruitages et les voix
   (échantillons). Le timbre est volontairement plus simple que sur Mega Drive (des sons purs,
   pas la synthèse FM) : ce qui compte, c'est que la mélodie soit juste et complète. Notez les
   notes fausses ou manquantes, les craquements, les coupures, et si la musique, les bruitages
   ou les voix sont trop forts ou trop faibles les uns par rapport aux autres.
7. **Tout défaut** : écran noir, image figée, bandes, scintillement, couleurs fausses, plantage.
   Notez à quel moment il se produit. Indiquez si la console est PAL ou NTSC.

## La ROM DIAG

### Couleur de la bordure

La couleur du fond, visible dans les bordures de l'image, indique l'étape atteinte :

| Couleur | Étape atteinte |
|---------|----------------|
| rouge | le programme tourne, la vidéo est active |
| jaune | le jeu tourne |
| vert | une image du jeu (écrans 2D) a été affichée |
| cyan | le jeu est entré dans la vue 3D |
| blanc | une image 3D a été affichée (tout fonctionne) |
| **violet** | le jeu a **planté** (voir ci-dessous) |

- Si la couleur **clignote** (noire un court instant toutes les demi-secondes), le programme est
  vivant.
- Si elle est **fixe** (et pas violette), il est bloqué.
- **En cas d'écran noir**, notez la couleur et si elle clignote : cela nous dit où il s'arrête.

### Si le jeu plante

La bordure devient violette, la dernière image reste affichée et la ligne du haut est remplacée par
un code comme `E04 001000 000000`. **Prenez l'écran en photo, ou recopiez toute la ligne** (chiffres et
lettres de A à F), et dites ce que vous faisiez : niveau, action en cours. C'est ce qui nous permet
de trouver la cause.

Avec la ROM normale, un plantage donne seulement un écran rouge fixe : refaites alors la même chose
avec la ROM DIAG.

### Ligne de mesure

En haut à gauche de l'image s'affiche une ligne comme `F29 G12 C47 P99 A218`, mise à jour chaque
seconde :

| Code | Signification |
|------|---------------|
| F | images affichées par seconde (vue 3D, et aussi écrans 2D : titre, menus) |
| G | itérations du jeu par seconde en 3D (le jeu d'origine en fait ~11) |
| C | % du temps où le 68000 attend (donc libre) |
| P | % du temps où le GPU dessine la 3D (peut dépasser légèrement 100 : arrondi) |
| A | son : échantillons produits par seconde, en centaines (attendu : environ 218) |

Notez :
- **F sur l'écran titre** (sous émulateur : environ `F30`) ;
- les valeurs **dans un couloir en avançant** et **en tournant** (selon l'émulateur : de `F14 G10 C0`,
  le plus proche de la console, à `F47 G12 C54`) ;
- la valeur **A**, sur le titre et en jeu : si elle s'éloigne de 218, le son sera trop grave et
  ralenti (en dessous) ou trop aigu et accéléré (au-dessus).

Si possible, prenez une photo. La console devrait être plus lente que l'émulateur : c'est
justement ce que nous voulons mesurer.

## Retour

Indiquez :
- la console (PAL ou NTSC) et la cartouche ou carte utilisée ;
- le nom complet du fichier testé, date comprise ;
- ce que vous avez vu (photos ou vidéo bienvenues) et les valeurs de la ligne de mesure.
