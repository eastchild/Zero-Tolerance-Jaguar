# Zero Tolerance Jaguar: console test sheet

**English** · [Français](#français)

Thank you for testing! There are two ROMs, both 4 MB:

| File | Purpose |
|------|---------|
| `Zero Tolerance (Jaguar).j64` | The game. |
| `Zero Tolerance (Jaguar) DIAG.j64` | The same game with diagnostic indicators (see below). |

The names stay the same from one version to the next: note the date you received the files.

## Installation

- **SkunkBoard**: `jcp "Zero Tolerance (Jaguar) DIAG.j64"`. Turn the console off before plugging in
  the board's power supply.
- **Flash cartridge** (GameDrive, etc.): copy the `.j64` file and run it like any other ROM.
- Test the **DIAG** ROM first, then the normal one.

## Controls

| Jaguar | Game |
|--------|------|
| D-pad | Move forward and back, turn |
| B | Fire |
| A, C | The Mega Drive's A and C actions |
| Pause or Option | Start (map, skip screens) |
| 1 | Show or hide the small map during play |

## What we want to know

1. **Does the game start?** Logos, title, introduction, commando selection, briefing.
2. **The 3D view**: does it fill the screen? Do the walls show the "DOCKBRIDGE ROOM 2" textures and the
   doors? Do the doors slide smoothly, without a jump or a double picture? Do enemies appear from far
   enough away, without popping up suddenly? Does the sky show the stars and the orange planet? The
   textures are smoothed (softened diagonals): do any walls have the wrong texture, especially when you
   arrive in a new level?
3. **The weapon and the HUD**: the weapon at the bottom centre, the inventory at the top, the counters at
   the bottom, the commando's portrait above the left counter. Key **1**: does the small map appear on
   the right, follow you, and disappear when you press again?
4. **Changing level**: take a lift and a staircase. Does the cabin stay still, closed, with no sky or floor
   showing around it? If you look back, does the floor move away, then the new one arrive? At the end of a
   zone, after the death of a commando and when you open the map, is the black screen short (about one second at most)
   and without wrong colours?
5. **Speed** (DIAG ROM, see below): write down the measurement line:
   - on the **title screen** (the large scrolling "ZERO TOLERANCE", with the character);
   - in the game, while moving forward and while turning.
6. **The save**: after completing a level, turn the console off and on again: the password must appear in
   the options (Password), and a new game must start from that level. \* + # + Option on the title screen
   erases the save.
7. **Sound**: the music of the introduction and the levels, the sound effects and the voices (samples).
   The instruments should sound like the Mega Drive's, slightly softer. Note any instrument that sounds
   harsh or metallic, any wrong or missing notes, crackling or dropouts, and
   whether the music, the effects or the voices are too loud or too quiet compared with each other.
8. **Any defect**: black screen, frozen picture, stripes, flicker, wrong colours, crash. Note when it
   happens, and say whether the console is PAL or NTSC.

## The DIAG ROM

### Border colour

The background colour, visible in the borders of the picture, shows the stage reached:

| Colour | Stage reached |
|--------|---------------|
| red | the program is running, video is on |
| yellow | the game is running |
| green | a game picture (2D screens) has been displayed |
| cyan | the game has entered the 3D view |
| white | a 3D picture has been displayed (everything works) |
| **purple** | the game has **crashed** (see below) |

- If the colour **blinks** (black for a moment every half second), the program is alive.
- If it is **steady** (and not purple), the program is stuck.
- On the **scrolling title** the border is black and does not blink: this is normal.
- **If the screen is black**, note the colour and whether it blinks: that tells us where it stops.

### If the game crashes

The border turns purple, the last picture stays on screen, and the top line is replaced by a code such as
`E04 001000 000000`. **Take a photo of the screen, or copy the whole line** (digits and letters A to F), and
tell us what you were doing: the level and the action in progress. This is what lets us find the cause.

With the normal ROM, a crash only gives a steady red screen: in that case, do the same thing again with the
DIAG ROM.

### Measurement line

A line such as `F29 G12 C47 P99 A218` appears at the top left of the picture and is updated every second:

| Code | Meaning |
|------|---------|
| F | pictures displayed per second (3D view, and also the 2D screens: title, menus) |
| G | game steps per second in 3D (the original game does about 11) |
| C | % of the time the 68000 is waiting (so free) |
| P | % of the time the GPU is drawing the 3D view (may go slightly over 100 because of rounding) |
| A | sound: samples produced per second, in hundreds (expected: about 218) |

Write down:
- **F on the title screen** (in an emulator: about `F30`);
- the values **in a corridor, moving forward** and **while turning** (depending on the emulator: from
  `F14 G10 C0`, the closest to the console, to `F47 G12 C54`);
- the value of **A**, on the title screen and in the game: if it is far from 218, the sound will be too low
  and slowed down (below), or too high and sped up (above).

Take a photo if you can. The console should be slower than the emulator: that is exactly what we want to
measure.

## Feedback

Please tell us:
- the console (PAL or NTSC) and the cartridge or board used;
- which ROM you tested (normal or DIAG) and the date you received it;
- what you saw (photos or video welcome) and the values of the measurement line.

---

## Français

**[English](#zero-tolerance-jaguar-console-test-sheet)** · Français

Merci de tester ! Deux ROM sont fournies, toutes deux de 4 Mo :

| Fichier | Rôle |
|---------|------|
| `Zero Tolerance (Jaguar).j64` | Le jeu. |
| `Zero Tolerance (Jaguar) DIAG.j64` | Le même jeu, avec des indicateurs de diagnostic (voir plus bas). |

Les noms ne changent pas d'une version à l'autre : notez la date à laquelle vous avez reçu les fichiers.

### Installation

- **SkunkBoard** : `jcp "Zero Tolerance (Jaguar) DIAG.j64"`. Éteignez la console avant de brancher
  l'alimentation de la carte.
- **Cartouche flash** (GameDrive, etc.) : copier le `.j64` et le lancer comme une ROM normale.
- Testez d'abord la ROM **DIAG**, puis la ROM normale.

### Commandes

| Jaguar | Jeu |
|--------|-----|
| Croix directionnelle | Avancer, reculer, tourner |
| B | Tirer |
| A, C | Actions A et C de la Mega Drive |
| Pause ou Option | Start (carte, passer les écrans) |
| 1 | Afficher ou masquer la petite carte pendant le jeu |

### Ce que nous voulons savoir

1. **Le jeu démarre-t-il ?** Logos, titre, introduction, choix du commando, briefing.
2. **La vue 3D** : s'affiche-t-elle en plein écran ? Les murs portent-ils bien les textures «
   DOCKBRIDGE ROOM 2 » et les portes ? Les portes coulissent-elles sans à-coup ni image double ? Les
   ennemis se voient-ils d'assez loin, sans apparaître d'un coup ? Le ciel montre-t-il les étoiles et
   la planète orange ? Les textures sont lissées (diagonales adoucies) : y a-t-il des murs aux
   mauvaises textures, surtout en arrivant dans un nouveau niveau ?
3. **L'arme et le HUD** : l'arme au centre-bas, l'inventaire en haut, les compteurs en bas,
   la photo du commando au-dessus du compteur de gauche. Touche **1** : la petite carte
   apparaît-elle à droite, vous suit-elle, et disparaît-elle au second appui ?
4. **Le changement de niveau** : prenez un ascenseur et un escalier. La cabine reste-t-elle immobile et
   fermée, sans ciel ni sol visible autour ? En regardant derrière vous, l'étage s'éloigne-t-il, puis le
   nouveau arrive-t-il ? À la fin d'une zone, à la mort d'un commando et à l'ouverture de la carte, l'écran noir
   est-il court (environ une seconde au plus) et sans fausses couleurs ?
5. **La fluidité** (ROM DIAG, voir ci-dessous) : relevez la ligne de mesure :
   - sur l'**écran titre** (le grand « ZERO TOLERANCE » qui défile, avec le personnage) ;
   - en jeu, en avançant et en tournant.
6. **La sauvegarde** : après avoir terminé un niveau, éteignez puis rallumez la console : le
   mot de passe doit apparaître dans les options (Password) et une nouvelle partie doit repartir
   de ce niveau. * + # + Option sur le titre efface la sauvegarde.
7. **Le son** : la musique de l'introduction et des niveaux, les bruitages et les voix
   (échantillons). Les instruments doivent ressembler à ceux de la Mega Drive, en un peu plus
   doux. Notez les instruments agressifs ou métalliques, les notes fausses ou manquantes, les craquements, les coupures, et si la musique, les bruitages
   ou les voix sont trop forts ou trop faibles les uns par rapport aux autres.
8. **Tout défaut** : écran noir, image figée, bandes, scintillement, couleurs fausses, plantage.
   Notez à quel moment il se produit. Indiquez si la console est PAL ou NTSC.

### La ROM DIAG

#### Couleur de la bordure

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
- Sur le **titre qui défile**, la bordure est noire et ne clignote pas : c'est normal.
- **En cas d'écran noir**, notez la couleur et si elle clignote : cela nous dit où il s'arrête.

#### Si le jeu plante

La bordure devient violette, la dernière image reste affichée et la ligne du haut est remplacée par
un code comme `E04 001000 000000`. **Prenez l'écran en photo, ou recopiez toute la ligne** (chiffres et
lettres de A à F), et dites ce que vous faisiez : niveau, action en cours. C'est ce qui nous permet
de trouver la cause.

Avec la ROM normale, un plantage donne seulement un écran rouge fixe : refaites alors la même chose
avec la ROM DIAG.

#### Ligne de mesure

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

### Retour

Indiquez :
- la console (PAL ou NTSC) et la cartouche ou carte utilisée ;
- la ROM testée (normale ou DIAG) et la date à laquelle vous l'avez reçue ;
- ce que vous avez vu (photos ou vidéo bienvenues) et les valeurs de la ligne de mesure.
