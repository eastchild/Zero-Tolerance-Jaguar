# Rendu 2D par calques — plan (option 2)

> État au 13/10 : étapes 0 à 4 faites (voir AVANCEMENT.md). Les étapes 1 et 2 ont été
> regroupées : une copie par ligne sert tous les modes de défilement. Le programme 2D a été
> découpé en blocs chargés à la demande (overlays) pour tenir en RAM locale. Reste : mesures sur
> console, vitesse des sprites.

But : rendre l'écran titre (et les autres écrans 2D) nettement plus rapide en ne redessinant plus
les plans à chaque image. Aujourd'hui le GPU redessine chaque case de chaque ligne, à chaque image.
L'écran titre coûte ainsi ~3,1 M ticks GPU par image, soit 7 VBlanks (~8 images/s sur console).

## 1. Constat (mesures du 13/10)

### Ce que les écrans demandent au VDP

Échantillon toutes les 100 images, de l'image 1000 à 4300 : copyright, Technopop, titre, menus,
écrans suivants.

| Écrans | Plans (cases) | Défilement H | Défil. V | Fenêtre | Cases haute priorité | Sprites |
|---|---|---|---|---|---|---|
| Copyright | 64×32 | plein écran | plein | non | plan A entier (276) | 0 |
| Technopop | 64×64 | plein écran | plein | non | 2 à 42 cases du plan A (sur 1 280) | 0 |
| Titre | 128×32 | **par ligne** (~100 valeurs par image) | plein | non | aucune | 16-21, tous hauts |
| Menus / écrans suivants | 64×32, 64×64 | plein écran | plein | non | plan B entier, ou mélange (A : 58 hautes sur 938) | 0-11 |

À retenir :

- **La fenêtre et le défilement vertical par colonne ne servent jamais** dans ces écrans.
- **Le défilement par ligne ne sert qu'à l'écran titre**, pour le sol en perspective.
- Dans un plan, la priorité est presque toujours **uniforme**, avec au plus quelques dizaines de
  cases minoritaires.
- D'une image à l'autre, le contenu des plans change peu : quelques cases, ou les tuiles de
  l'animation Technopop. Le défilement, lui, change à chaque image.

### Où part le temps (écran titre)

~10 000 rangées de cases non vides par image, à ~220 ticks chacune, plus ~0,7 VBlank de
sprites. Le travail est refait à chaque image alors que le contenu des plans est presque
identique : seul le décalage change.

## 2. Choix : calques en cache + composition par le blitter

L'option 2 telle qu'annoncée faisait afficher les plans par l'Object Processor. Je propose
une variante qui garde son principe (ne dessiner que ce qui change, faire défiler sans
redessiner) mais compose l'image avec le **blitter** plutôt que par l'OP.

| | OP (objets par ligne) | Blitter (composition dans la trame) |
|---|---|---|
| Défilement par ligne (titre) | 1 objet par ligne et par plan : ~450 objets, plus le recouvrement à 1024 px | 1 copie de 320 px par ligne et par plan |
| Coût par ligne | dans le temps d'une ligne vidéo (63,5 µs), avec CLUT 8 bpp et transparence : marge inconnue | hors temps vidéo, en parallèle du GPU |
| Priorités MD (B bas < A bas < sprites bas < B haut < A haut < sprites hauts) | jusqu'à 6 calques par ligne | étapes dans l'ordre, sur la même trame |
| Vérification | MAME ne modélise pas le temps de l'OP : risque de défauts seulement sur console | même trame 8 bpp qu'aujourd'hui, comparable octet par octet au rendu actuel |
| Affichage, CLUT, HUD | à refaire | inchangés |

Le risque OP est réel : si la liste dépasse le temps d'une ligne sur console, l'image se
déchire. On ne le verrait qu'avec les testeurs. Le blitter, lui, peut au pire être lent :
l'image reste juste.

## 3. Principe

### Calques

Un calque par plan (A, B) : un bitmap 8 bpp de la taille du plan, contenant les cases de la
priorité **majoritaire** du plan. Les autres cases y sont transparentes (pixel 0).

| Taille de plan | Taille du calque |
|---|---|
| 64×32 cases | 512×256 = 128 Ko |
| 64×64 ou 128×32 cases | 256 Ko |

Pixel = ligne de palette × 16 + couleur, et 0 où le pixel MD est transparent : même codage que
la trame actuelle.

### Mise à jour des calques, en début d'image (GPU)

- `g2_check` produit déjà, à partir des marques `vram_dirty`, la liste des tuiles modifiées
  depuis l'image précédente. Les blocs de 32 octets des tables de noms y sont aussi marqués.
- Une case est redessinée dans son calque quand :
  - son entrée a changé (copie des entrées en cache, comparée aux blocs marqués), ou
  - sa tuile a été modifiée (parcours des entrées, seulement s'il y a des tuiles modifiées),
  - ou elle change de groupe de priorité.
- Une case redessinée = 8 rangées écrites sans lecture préalable : le calque est à nous, le
  transparent est écrit tel quel. On réutilise le cœur de conversion actuel de `draw_tile`.
- Changement de registres de plan (adresse, taille) ou retour de la 3D : calques reconstruits
  entièrement, en quelques images, au moment d'un changement d'écran.

### Composition, par étapes dans l'ordre MD

Chaque étape traite toutes les lignes de l'image, ce qui évite d'alterner blitter et GPU
à chaque ligne.

1. Fond : remplissage par le blitter (couleur du registre 7).
2. Calque B s'il est « bas ».
3. Calque A s'il est « bas » : copie avec transparence (`DCOMPEN`, le pixel 0 n'est pas écrit).
4. Cases minoritaires basses : par le GPU, avec le `draw_tile` actuel.
5. Sprites bas : `draw_sprites` actuel.
6. Calque B « haut ».
7. Calque A « haut ».
8. Cases minoritaires hautes.
9. Sprites hauts.

Les étapes vides sont sautées. Pour l'écran titre, il reste : fond, calque B, calque A,
sprites hauts.

### Copies par le blitter

- Une copie par ligne et par calque.
  - Source : rangée `(y + défilement V) mod hauteur`, colonne `(-défilement H) mod largeur`.
  - Destination : la ligne de la trame.
  - Mode phrase 8 bpp, réalignement automatique (`SRCENX`) pour une source non alignée.
- Recouvrement horizontal : deux copies quand les 320 pixels passent le bord droit du calque.
- Défilement plein écran (`hsm 0`) : un seul rectangle de 224 lignes, coupé au plus en 4 au
  recouvrement.
- Défilement par bande de 8 lignes (`hsm 2`) : 28 rectangles.
- Le GPU programme la copie suivante pendant la précédente.

### Ce qui reste au rendu actuel

Fenêtre active, défilement vertical par colonne (`vsm 1`), ou trop de cases minoritaires
(seuil à régler, ~200) : l'image est dessinée par le rendu actuel. Il est conservé tel quel et
sert aussi de référence pour les tests.

## 4. Mémoire (mode 2D)

| Zone | Usage actuel | En 2D avec calques |
|---|---|---|
| `$140000-$17FFFF` | trames 3D (inutilisées en 2D) | calque A (≤ 256 Ko) |
| `$180000-$1BFFFF` | trames 3D, sauvegarde du test 3D | calque B (≤ 256 Ko) |
| `$1C0000-$1EFFFF` | libre | zone du test 2D (déplacée de `FB3D_2`) |

- En 3D, les calques sont écrasés par les trames et reconstruits au retour en 2D.
- Textures et ciel (`$07FC00-$0DFFFF`) ne sont pas touchés : la carte en cours de partie (2D)
  ne les détruit pas.
- RAM locale du GPU : le programme 2D fait 2 792 octets. La gestion des calques en ajoute
  ~800, ce qui reste sous les 4 064 octets.
  - La version de test ajoute ~500 octets. Si ça ne tient plus, la mise à jour des calques
    deviendra un second programme GPU 2D.

## 5. Vérification

La version de test fait déjà attendre le 68000 pendant le rendu 2D. Chaque image y sera
dessinée deux fois :
- par les calques ;
- par le rendu actuel, dans la zone de test.

Les deux images sont comparées octet par octet sur toute l'image. `fbcmp.py --2d` exigera
0 écart, comme aujourd'hui. Les cas de repli seront comptés à part.

## 6. Étapes

| # | Étape | Vérification |
|---|---|---|
| 0 | **Essai du blitter** : copie 8 bpp avec transparence (`DCOMPEN`) et source non alignée, en mode phrase. Contrôle de l'octet écrit sous MAME, et mesure de la durée sur console dans la ROM de diagnostic (nouvelle ligne de mesure). | sous MAME : octets exacts |
| 1 | Calques : allocation, reconstruction complète, mise à jour par cases modifiées. Composition avec le défilement plein écran, sans priorités mélangées. | `fbcmp --2d` : copyright, Technopop sans cases hautes |
| 2 | Défilement par ligne et par bande (écran titre). | `fbcmp --2d` : titre ; mesure gpuprof |
| 3 | Priorités : calques hauts/bas, cases minoritaires par `draw_tile`, ordre des étapes. | `fbcmp --2d` : tous les écrans 1000-4300 |
| 4 | Repli automatique et compteurs, retour de la 3D (carte en partie), ROM de diagnostic. | `fbcmp --2d`, parties avec carte, `hwcheck` |
| 5 | Mesures, AVANCEMENT, fiche de test (temps de composition affiché par la ROM de diagnostic). | — |

## 7. Gain attendu (estimations, à confirmer)

| Écran | Aujourd'hui | Avec calques |
|---|---|---|
| Titre | 7,0 VBlanks | ~1,2 (copies ~0,3, sprites ~0,7, mise à jour ~0,2) |
| Copyright (fixe) | 2,5 | < 0,5 |
| Technopop (tuiles animées) | 2,1 | ~1 (les cases des tuiles changées sont redessinées) |

## 8. Risques

- **Vitesse réelle du blitter.** Copies DRAM vers DRAM en 8 bpp avec transparence : MAME ne
  la mesure pas. L'étape 0 ajoute une mesure à la ROM de diagnostic. Si elle est mauvaise,
  la mise à jour des calques reste utile : on composerait alors avec le GPU, en recopiant les
  longs des calques, ce qui est moins rapide mais toujours bien moins cher que redessiner
  les cases.
- **Accès mémoire.** Le blitter prend le bus pendant ses copies et le 68000 (le jeu) attend
  davantage. Mesure du temps du 68000 dans la ROM de diagnostic.
- **Changements d'écran.** La reconstruction complète d'un calque (jusqu'à 4 096 cases)
  prend quelques images. Elle peut se faire pendant le fondu au noir, ou s'étaler.
