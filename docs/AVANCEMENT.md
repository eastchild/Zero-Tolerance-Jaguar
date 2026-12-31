# Avancement

## 2026-10-11

### Fait
- **Rétro-ingénierie** : désassembleur 68000 (`analysis/m68k.py`, validé contre capstone sur
  toute la ROM), désassemblage récursif guidé par traces MAME (`analysis/zdis.py`), profil
  (`analysis/profile.py`), carte RAM (`docs/RAM_MAP.md`). Le moteur 3D d'origine prend 83 % du
  temps CPU Mega Drive ; la logique ~17 % → la logique d'origine est gardée (décision 1).
- **Recompilateur** (`tools/recomp/`) : code MD → source rmac relocalisée ; RAM à $1F0000,
  ROM $000400-$01FFFF à l'identique en DRAM, reste de la ROM lu dans la cartouche à $A00000 ;
  accès matériels → HAL (analyse de flot des registres d'adresse, ports VDP connus à la
  compilation → entrées rapides) ; sauts indirects → répartiteur ; masques d'interruption traduits.
- **Pointeurs dans les données** : sonde MAME des lectures ROM par instruction
  (`tools/mame/ptrtap.lua`) + classement (`tools/recomp/relocscan.py`) → relocalisations et
  points d'entrée des tables de sauts.
- **HAL Jaguar** (`src/`) : démarrage conforme au skill (OLP par le GPU, stop object avant toute
  copie), VBlank qui enchaîne sur celui du jeu, VDP émulé (registres, VRAM/CRAM/VSRAM, DMA,
  statut), manette (A/B/C, Pause et Option = Start), Z80 simulé.
- **GPU** (`src/gpu.s`) : rendu de l'image VDP en 8 bpp (plans A/B, défilements, fenêtre,
  sprites, priorités) affiché par l'OP avec la CRAM en CLUT.

### Résultat
Sous MAME (Jaguar) : logos, titre animé, intro, sélection du commando, **jeu jouable** avec le
rendu d'origine (déplacements, tir, carte).

### Limites connues
- Rendu VDP par le GPU ~11 images/s (à optimiser) ; vue 3D encore celle de la Mega Drive.
- Pas de son (GEMS à réimplémenter sur le DSP). (Fait le 14/10 : pilote Z80 traduit, synthèse
  DSP.)
- Relocalisations établies sur 2 parties de référence ; les autres zones restent à couvrir.

### Suite (état au 11/10)
1. Rendu 3D façon Wolfenstein : capture des faces émises par le moteur d'origine ($CA48),
   rendu GPU 16 bpp plein écran, textures 64×64 converties et lissées, sprites, HUD minimal.
2. Couverture des 3 zones (relocalisations), test de synchronisation MD ↔ Jaguar.
3. Son, sauvegarde EEPROM, PAL, validation console.

## 2026-10-12

### Fait
- **Vue 3D GPU** (`src/r3d.s`, `src/gpu3d.s`) : le moteur d'origine sélectionne toujours les
  faces ; elles sont enregistrées (coins monde, texture, ombrage) puis projetées et rendues par le
  GPU en 320×200 16 bpp, caméra interpolée entre deux vues, ciel étoilé, sprites.
- **Format des textures corrigé** (vérifié sur `$CCB6` et `$EDA0`) : une bande ROM = 16 colonnes
  de 32 octets, **un octet par ligne, deux pixels côte à côte** (quartet fort = gauche). Une texture
  de mur (descripteur = 4 **paires** de bandes) fait 128×64 : la paire p couvre les colonnes
  32p..32p+31, sa 1re bande la moitié haute, sa 2e la moitié basse. Sprites : 32×32 pixels, même
  codage. `tools/assets/textures.py` et le GPU suivaient un format faux (8 bandes, quartets par
  ligne) → murs brouillés ou noirs.
- Texel 0 d'un mur plein = transparent comme sur Mega Drive → on voit le ciel (bords du pont).
- `tools/cmp3d.py` / `tools/jagrun.py --map` : comparaison avec le build de référence
  (`ZT_ORIG3D=1`, rastériseur d'origine actif) en lisant ses propres symboles.

### Limites connues
- Le build de référence est plus lent : les deux parties divergent avec le même script, la
  comparaison image par image n'est valable qu'en début de partie.
- `docs/RENDER.md` cité dans `r3d.s` reste à écrire.

### Fait (suite) : arme et HUD
- **Arme et HUD** (`src/hud.s`) : le tableau de bord d'origine disparaît ; des éléments qu'il
  affiche sont repris tels que le jeu les dessine (VRAM émulée) dans de petits bitmaps 8 bpp
  affichés par l'OP par-dessus la vue (CLUT = CRAM, la vue 16 bpp ne s'en sert pas) :
  arme (sprites du bas de la vue d'origine, x2,5 autour de son bas-centre), inventaire (armes,
  munitions, gilet) en haut, compteurs « 60 » / « 99 » x2 dans les coins bas.
- Un panneau n'est reconstruit que si une signature de ce qu'il montre (entrées de sprites sans
  le lien, cases du plan B, données des tuiles) a changé, dans son tampon non affiché, publié au
  VBlank suivant. Mesure (même script, 6 200 images) : 430 vues produites par le jeu, comme sans
  HUD ; 69 reconstructions de panneaux. (Une reconstruction à chaque itération coûtait 22 %.)
- En mode 3D, le DMA de l'ancienne vue vers la VRAM ($0020-$281F, 10 Ko par vue) n'est plus copié.
- `op_refresh` s'appuie sur `op_bmp` (bitmap normal ou agrandi).
- rmac évalue les expressions de gauche à droite sans priorité : toujours parenthéser.

### Contrôle par rapport au skill mis à jour (commit « update after testing games on real hardware »)
- `tools/hwcheck.py` (règle 9) : désassemblage capstone du 68000 hors images GPU, aucun accès
  non `.l`, `clr` ou `-(an)` vers $F02000-$F07FFF / $F1A000-$F1FFFF ; GPU : pas de
  `loadb/loadw/storeb/storew` en RAM locale, pas de `movei`/`move pc`/saut dans un délai.
  À relancer après chaque modification.
- Conformes : OLP écrit par le GPU, stop object posé avant toute copie, VDE = $FFFF, branches en
  tête de liste, bitmap à LIST+16 (exemple Workshop d'Atari), objets agrandis alignés sur
  32 octets, HEIGHT - 1 et REMAINDER = VSCALE, YPOS pair, écriture des objets mot fort d'abord,
  GPU arrêté par lui-même (commande 9), bit 8 audio sur chaque écriture JOYSTICK, aucune écriture
  en cartouche (sonde MAME sur 6 200 images).
- Corrigé : l'attente de `r3d_pace` n'est plus une boucle de lecture en RAM mais un `stop #$2000`
  (moins de contention) ; emplacements de vues portés à 5 (le GPU, plus lent sur console qu'en
  MAME, pouvait lire un emplacement en cours de réécriture si une image GPU couvrait 2 vues).
- RELEASE laissé à 0 sur les objets 8 bpp : la CLUT est réécrite à chaque VBlank en 3D (le skill :
  écritures CLUT peu fiables avec RELEASE).
- **Reste à faire** : boucles chaudes du GPU (murs, fond, sprites, rendu 2D) écrites sans
  ordonnancement du pipeline (le skill : ~2x plus lentes sur console) ; mesure de la cadence sur
  console (HUD de mesure), ROM de diagnostic et fiche de test (décision 3). Mesure MAME : 19
  images 3D/s, le jeu à 12 Hz.

### Fait (suite) : ciel d'origine
- Le ciel n'est plus généré : `sky_start` / `sky_col` (`src/r3d.s`) reconstruisent le panorama du
  jeu (carte 128 x 16 cellules pointée par `-$58E2`, 1 024 x 128 px = un tour, tuiles en VRAM,
  ligne de palette 2) en RAM, une colonne de cellules à la fois dans le temps libre de
  `r3d_pace` (au moins une par itération), en commençant face au joueur. Le GPU l'échantillonne
  comme le plan A d'origine : colonne = 2 x angle (interpolé) + 16, ligne = 40 + défilement
  vertical (VSRAM, balancement de la marche) + 0,4 x y ; indice 0 = couleur de fond VDP.
- Résultat : planète et étoiles de la baie d'amarrage ; 430 vues sur le script de référence (pas
  de ralentissement ; une construction d'un bloc prenait 0,5 à 0,8 s et figeait le jeu).
- Les textures seules restent dans la cartouche (TEX_SIZE 256 Ko).

### Fait (suite) : pipeline GPU des murs
- `tools/gpuprof.py` : estimateur hors ligne du skill. Il rejoue une trace MAME du GPU
  (`jag.lua` : `gputrace=`, `--debug`) avec les attentes de la console : résultat de
  l'instruction précédente, drapeaux, port d'écriture, deux écritures simultanées, store indexé,
  saut pris, division, chargement externe. Les chargements externes sont repérés par la sonde
  `gpuext=on` ; la sonde ne couvre que $000000-$0EFFFF, sinon MAME plante dans l'OP.
  Bilan par label et, avec `--frame r3d_frame`, par image.
- Avant : 95 % du temps GPU dans la boucle de pixels des murs, 2,4 ticks/instruction,
  ~34 ticks/pixel.
- `fastcol` (`src/gpu3d.s`) : boucle à 2 lignes par itération, ordonnancée selon le skill
  (opérandes lus 2 instructions après écriture, lecteurs de 2 registres placés après un
  chargement, un store ou une instruction à 1 registre, texels de la paire suivante chargés une
  demi-itération à l'avance, drapeaux posés 3 instructions avant le saut, délai utilisé) :
  1,22 tick/instruction, ~14 ticks/pixel. Elle sert aux colonnes de texture sans texel 0
  (87 %) ; une table de bits par bande (`textures.py zero_flags`, à TEXF_BASE = $07FC00) le dit
  à `wallsetup` ; les autres colonnes gardent la boucle qui montre le ciel.
- Estimation par image, mêmes vues : 2,27 M ticks avant, 1,09 M après (2,1x) ; sur console
  environ 2,5 VBlanks de GPU par image au lieu de 5,1 (≈ 20 images/s au lieu de ≈ 10, une image
  ne démarrant qu'au VBlank). MAME ne modélise pas ces attentes : il reste à 20 images/s.
- **Vérification au bit près** (`tools/fbcmp.py`, build de test `ZT_TEST=1`) : chaque vue est
  dessinée deux fois à partir du même bloc de paramètres, avec les boucles de référence dans
  FB3D_2 puis avec les optimisées, et le 68000 compare les deux images (`tst_compare`).
  Sur le script de référence : 118 vues identiques, 0 différente (12 écartées pendant la
  construction du ciel). En cas d'écart, la première paire est gardée et rendue en PNG.
- Corrigé au passage : chaque face emporte une copie des 8 bandes de son descripteur, prise à
  la vue. Le jeu anime certains descripteurs (lampes clignotantes) et le GPU les lisait en
  direct pendant qu'ils changeaient. Enregistrement de face : 32 octets.

### Fait (suite) : triple tampon, ROM de diagnostic
- **Triple tampon en 3D** (FB3D_0/1/2). En fin d'image, le GPU publie son framebuffer
  (`G_DONE`) et enchaîne aussitôt l'image mise en file par le 68000 (`G_QARG`, `g3_fend`).
  À chaque VBlank, le 68000 affiche la dernière image finie, puis lance une image si le GPU est
  libre, ou en met une en file sinon (`r3d_frame3d`). Le framebuffer choisi n'est ni affiché
  ni en cours de dessin.
- Deux images peuvent être en vol : deux blocs de paramètres alternés (`r3d_post`), et les
  emplacements de vues de l'image en file sont protégés eux aussi (6 emplacements ; une vue est
  abandonnée plutôt que de bloquer si aucun n'est libre). Une file que le GPU aurait manquée
  est relancée, ou jetée en quittant la 3D.
- MAME : 455 images pour 1 000 VBlanks au lieu de 332, soit **27 images/s au lieu de 20** ;
  jeu toujours à 12 Hz ; passages 3D → carte → 3D corrects ; `fbcmp` : 120 vues identiques.
- **ROM de diagnostic** (`ZT_DIAG=1`, `src/diag.s`) →
  `output/Zero Tolerance (Jaguar) DIAG.j64` :
  - couleur de bordure par étape (rouge, jaune, vert, cyan, blanc), clignotante tant que les
    interruptions tournent ;
  - ligne de mesure en 3D (F images/s, G itérations/s, C % d'attente du 68000, P % de dessin
    du GPU), en demi-lignes ; le GPU horodate lui-même ses images (`g3_ts`).
  - Sous MAME : `F29 G12 C47 P99`.
- Fiche de test pour les testeurs : `docs/FICHE_TEST.md`.

### Fait (suite) : licence Sega, autres boucles GPU
- Écran de copyright : la ligne « Licensed by Sega Enterprises, Ltd. » est retirée.
  L'image (`$116DBE`, chargée par `$01CDEE` → `$1F72`) a son en-tête (tuiles, décalage,
  40 x 28) et sa table de cases ; les rangées 22-24 passent à la tuile 0 dans la copie de la ROM
  de la cartouche (`build.py ROM_PATCHES`).
- **Fond et ciel (3D)**. `bgrows` aiguille vers deux boucles ordonnancées :
  - `skyrun` : ciel, texel de la ligne suivante chargé une itération à l'avance ;
  - `colrun` : couleurs, 2 lignes par tour.

  Le nombre de lignes de ciel en tête est calculé une fois par image (`g3_skyn`) ;
  l'ancienne boucle reste en secours (`bgslow`) si ciel et couleurs sont mêlés.
- **Colonnes avec texel 0** (garde-fou du pont) : `wtrans` dessine le ciel dessous (`skyrun`),
  puis les texels par-dessus (`tcol`, ordonnancée). `tcol` remplace aussi les boucles des faces
  transparentes. L'ancien `wsky` ne reste qu'en référence de test (et calcule désormais la
  ligne de ciel exactement : 26214 et non 26215).
- Vue de la baie (ciel, garde-fou), estimation console par image : **5,9 → 3,4 VBlanks**.
- **Rendu 2D** (`gpu.s`) :
  - voie rapide de `draw_tile` : rangée alignée sur 4 pixels et non découpée, 2 tables en RAM
    locale (octet → 2 pixels + masque d'opacité), 2 longs écrits (lecture-modification-écriture
    seulement si nécessaire) ;
  - un seul passage sur les plans par ligne : les cases de haute priorité sont listées
    (`hl_tile`, `P_HLIST`) puis rejouées (`draw_hlist`) ;
  - le mode de défilement vertical n'est plus relu à chaque case.

  À contenu égal (écran de copyright) : 17 700 → 12 900 ticks par ligne (×1,37).
- **Vérifications** :
  - `fbcmp.py` (3D, référence = anciennes boucles) : 115-124 vues identiques ;
  - `fbcmp.py --2d` : chaque ligne 2D est dessinée deux fois et comparée par le GPU, avec une
    contre-épreuve (la référence contre elle-même, `ZT_REFREF`) pour mesurer les écarts dus au
    jeu, qui modifie la VRAM pendant le dessin : 0,535 % contre 0,548 % → OK.
  - Un défaut a été trouvé ainsi : `tcol` rendait v avec 2 lignes d'avance (moitié basse décalée).
- RAM locale GPU : 3D 3 904 octets (diag 4 024 / 4 064), 2D 3 560.

## 2026-10-13 — retours : plantage au tir, rapport d'aspect, écran Technopop

- **Plantage au tir** : `hal_dispatch` recevait $0187C8 (réaction d'un ennemi touché), code
  jamais traduit car jamais exécuté dans les traces MD. Deux causes, deux corrections :
  - les fiches de types d'objets ($AB0C-$AD8C : routines d'état, de touche, de mort, de son)
    et la table d'états $168DA contiennent des pointeurs de code : 258 entrées ajoutées dans
    `tools/recomp/entries_manual.txt` (tables de pointeurs trouvées par analyse, revues une à
    une ; `tools/recomp/siblings.py` liste les voisins d'un pointeur manquant) ;
  - le jeu range aussi des adresses de routines dans les objets (`move.l #$158CC,$12(a0)`) :
    le recompilateur suit désormais ces immédiats (`object_handlers`, registres a0-a5).
  Le code traduit passe de 24 715 à 32 779 instructions ; des `bsr`/`bcc` ne portaient plus
  (±32 Ko) : au-delà de $4000 octets MD ils deviennent `jsr`/`jmp`.
  Vérifié : 4 parties de 14 000 images en tirant sans arrêt (dont 2 aléatoires), aucun arrêt.
- **Rapport d'aspect 3D** : une colonne d'origine fait 2 pixels de large ; la vue était
  agrandie ×2,5 dans les deux sens, donc étirée ×2 en hauteur. Hauteur maintenant ×1,25 :
  murs 2 fois moins hauts, sprites `y0 = 50 + y × 1,25`, `h × 1,25`, fond (sol) sur les
  lignes 50-149 prolongé au-dessus et au-dessous, ciel à 0,8 ligne par ligne de vue. La
  planète est ronde ; elle reste calée en haut de la vue comme sur Mega Drive (la carte du ciel
  la coupe à cet endroit). Vitesse inchangée (430 vues sur le script de référence).
- **Écran Technopop** : la première image lit sa carte de cases en $1FCBE (40×32 mots,
  jusqu'à $206BE). En DRAM, seule la ROM $400-$1FFFF est recopiée ; le programme suit en
  $20000, d'où des cases folles dès la ligne 10. Les données à partir de $1C000
  (`IDENT_DATA`) sont maintenant lues dans la cartouche (code et pointeurs des données).
- Vérifications : `hwcheck` 0 ; `fbcmp` 3D 121 vues identiques ; `fbcmp --2d` 0,573 %
  (contre-épreuve 0,593 %) ; outils : `jag.lua cputrace=` (trace 68000, histogramme par
  symbole).

- Note : l'écran Technopop arrive vers l'image 1500 sur Jaguar contre 760 sur Mega Drive
  parce que les ~500 premières images sont le logo de démarrage du BIOS Jaguar.

## 2026-10-13 (suite) — rendu 2D

Mesures (`gpuprof.py`, ticks GPU estimés par image, 1 VBlank NTSC ≈ 443 000) :

| Écran | Avant | Après |
|-------|-------|-------|
| Copyright (fixe) | ≈ 2,89 M (6,5 VBlanks) | 1,09 M (2,5) |
| Technopop (animé) | 2,37 M (5,4) | 0,93 M (2,1) |
| Titre (défilement, sprites) | ≈ 4,4 M (estimé) | 3,11 M (7,0) |

- **Tuiles vides** : environ 90 % des cases des écrans d'intro sont des tuiles sans pixel.
  - Le 68000 marque chaque tuile écrite dans `vram_dirty` (1 octet par tuile : port de
    données, DMA, remplissage, copie ; `vdp.s`).
  - En début d'image, le GPU recalcule les bits « vide » des seules tuiles marquées
    (`g2_check` → `g2_empty`, 256 octets en RAM locale ; tout est recalculé quand le programme
    est rechargé).
  - L'ordre est sûr : le 68000 écrit la donnée puis la marque, le GPU efface la marque puis
    relit.
- **Boucle rapide des cases** (`draw_plane`, défilement vertical plein écran) :
  - les cases cachées à gauche sont sautées d'un coup et le nombre de cases est calculé
    d'avance ;
  - l'entrée suivante est lue pendant le test de la courante (deux chaînes entrelacées) ;
  - bit « vide » en 7 instructions (`ror` par les 5 bits bas de l'entrée) ;
  - les cases non vides vont directement à `draw_tile` (retour fixe en `r29`).
- **`draw_tile`** :
  - la lecture de la rangée est lancée avant les tests ;
  - conversion arithmétique des quartets (`x | x<<8`, `x | x<<4`, masques ;
    `(x + $0F0F0F0F) & $10101010` donne l'opacité), sans table (−1 Ko de RAM locale) ;
  - chemin rapide aussi pour x non multiple de 4 (3 longs décalés) ; le pixel par pixel ne
    reste que pour les cases coupées par un bord.
- Bloc de paramètres recopié en RAM locale à chaque image (les `load (r15+n)` étaient des
  lectures DRAM) ; fond rempli avec deux pointeurs ; lignes des sprites testées dans une table
  locale (`g2_sy`).
- `md_to_jag` (source des DMA) lit aussi la cartouche à partir de `IDENT_DATA`.
- **Test 2D devenu exact** : dans la version de test, le 68000 attend la fin de chaque image 2D
  (`gpuctl.s`). Les ~0,5 % d'écarts d'avant venaient tous de la VRAM modifiée pendant le
  dessin ; maintenant `fbcmp.py --2d` exige 0 écart (50 413 lignes, 0). Le rendu de référence
  n'utilise ni la table des tuiles vides ni la table des sprites, ce qui les vérifie aussi.
- RAM locale du programme 2D : 3 560 → 2 792 octets.

## 2026-10-13 (suite) — rendu 2D par calques (plan : PLAN_2D_CALQUES.md)

| Écran | Rendu par cases | Calques (ticks GPU, sans le temps du blitter) |
|-------|-----------------|-----------------------------------------------|
| Copyright | 2,5 VBlanks | 0,6 |
| Technopop (priorités mélangées) | 2,1 | 0,4 |
| Titre (défilement par ligne, sprites) | 7,0 | 1,4-1,5 |

- **Essai du blitter** (`tools/blittest.py`, piloté depuis `jag.lua` : `load=`, `poke32=`) :
  copies 8 bpp en mode phrase, transparence `DCOMPEN`, source et destination non alignées :
  octets exacts sous MAME.
- **Calques** : plans A et B dessinés dans des bitmaps 8 bpp de la taille du plan
  (`LAYER_A` / `LAYER_B`, à la place des trames 3D).
  - Chaque case n'est redessinée que si son entrée ou sa tuile change (`g2_chg`, `g2_tchg`
    calculés par `g2_check`, cache des entrées à `LCACHE_A/B`).
  - Le calque d'un plan contient les cases de sa priorité majoritaire. Les autres sont notées
    dans un bitmap et dessinées par `draw_tile` à leur étape (au-delà de 256 : rendu par cases).
- **Composition** : le blitter recopie chaque ligne de calque au défilement de la ligne, dans
  l'ordre MD (fond, calques bas, sprites bas, calques hauts, sprites hauts) ; les sprites sont
  dessinés par le GPU.
- **Rendu par cases conservé** pour : affichage coupé, fenêtre, défilement vertical par colonne,
  plan plus étroit que l'écran, trop de cases minoritaires.
- **Recouvrement de code (overlays)** : le programme 2D ne tenait plus dans les 4 Ko.
  - Partie résidente (2 560 octets : commandes, `g2_check`, `draw_tile`, `draw_sprites`,
    données) ; le 68000 ne charge qu'elle (taille dans l'en-tête).
  - Quatre blocs à `OVL_BASE`, recopiés depuis la DRAM par le GPU (`ovl_run`) : T (rendu par
    cases), L1 (mise à jour des calques), L2 (composition), L3 (cases minoritaires, avec
    reprise de L2).
- **Tests** :
  - `fbcmp.py --2d` compare désormais chaque image composée avec celle du rendu par cases :
    868 images, 0 écart ;
  - `fbcmp.py --2d --tile` est l'ancien test du rendu par cases (pixel par pixel contre voie
    rapide) : 0 écart.
- **ROM de diagnostic** : la ligne de mesure s'affiche aussi sur les écrans 2D (F = images par
  seconde). Sur l'écran titre, elle donnera la vitesse réelle, blitter compris (fiche de test
  mise à jour).
- **Retour en 2D après la 3D** (avant le dossier du commando, le jeu montre un instant la vue
  3D) : jusqu'à la première image 2D, l'écran gardait la dernière trame 3D, or elle occupe la
  mémoire des calques, que le GPU reconstruisait aussitôt. On voyait donc des bandes
  incohérentes, quelques images sous MAME et plus longtemps sur console.
  - Correction : un mode d'affichage « vide » (`disp_mode` 2, fond noir) entre le
    chargement du programme 2D et sa première image (`gpuctl.s`, `main.s op_refresh`).
  - Outils : `ZT_NOLAYERS=1 build.py` (ROM sans calques, pour comparer) et `jag.lua fbsig=`
    (taux de pixels non nuls de l'image affichée, à chaque image).
- **Défaut sous BigPEmu** (rapport de l'utilisateur) : sur le briefing télévisé, avant le choix
  du personnage, le fond disparaît avant que le texte n'apparaisse. Il n'est pas reproduit
  sous MAME, où les images sont identiques avec ou sans calques.
  - Hypothèse : la copie transparente du blitter (`DCOMPEN`) se comporte autrement sous
    BigPEmu. Sur cet écran, le plan B (fond) est copié en opaque, puis le plan A (texte)
    avec transparence.
  - Impossible d'observer BigPEmu ici : la capture d'écran de Windows ne voit pas son image.
    Outils prêts : `tools/bigpcap.ps1`, `ZT_AUTOPLAY=1` (le programme appuie lui-même sur
    Start).
  - ROM de test envoyées : A = calques sans `DCOMPEN` (`ZT_NODCOMP` : copie opaque dans un
    tampon de ligne, puis fusion par le GPU ; exacte sous MAME), B = sans calques
    (`ZT_NOLAYERS`).
  - **Résultat** : A est correct sous BigPEmu, c'est donc la transparence `DCOMPEN`.
    - La fusion par le GPU devient la méthode par défaut (`ZT_NODCOMP` = 1). Écran titre :
      ~2,7 VBlanks au lieu de ~1,5.
    - ROM « TEST C » : le blitter avec `DCOMPEN` + `DSTEN` (lecture de la destination, pour
      que les pixels sautés gardent leur valeur en mode phrase).
  - **Test C correct sous BigPEmu** : c'est la méthode retenue (`DCOMPEN` + `DSTEN`, écran
    titre ~1,5 VBlank). La fusion GPU reste disponible en variante (`ZT_NODCOMP=1`).

## 2026-10-14 — rendu 2D : sprites, remplissage

- **Cache des sprites** : L1 dessine chaque sprite de la liste dans un emplacement de 32×32
  (`SCACHE` $12C000, 80 × 1 Ko ; clés `SKEY`). Un sprite n'est redessiné que si ses tuiles,
  sa palette, ses miroirs ou sa taille changent (`draw_cell`, le code de dessin des cases).
  L2 le recopie par le blitter, ligne par ligne, avec transparence et découpe aux bords.
- **Remplissage du fond sauté** quand la première chose dessinée est une copie de calque (bas
  ou haut) sur un fond d'index 0 : elle est alors copiée en opaque. Les sprites hors écran
  (le sprite 0 du VDP, toujours dans la liste) ne comptent plus.
- `tools/ovlprof.py` : temps par bloc (T/L1/L2/L3/résident) et par image, sans la boucle
  d'attente. Sous MAME, l'attente du blitter (`BWAIT`) fait l'essentiel de L2.

| Écran | Avant les calques | Calques (13/10) | Maintenant |
|-------|-------------------|-----------------|------------|
| Copyright | 2,5 VBlanks | 0,6 | ~0,3 |
| Technopop | 2,1 | 0,4 | ~0,4 |
| Titre | 7,0 | 1,4-1,5 | ~0,7 |

(Ticks GPU estimés, temps du blitter selon MAME : la valeur F de la ROM DIAG donnera le
vrai chiffre.)

- Reste à faire : parcours des cases quand une tuile change (Technopop, ~0,1 VBlank ; L1
  presque plein, il faudrait découper davantage) ; écran du moniteur du dossier : des cases
  incohérentes au début, identiques avec l'ancien rendu (état VDP, à comparer avec la Mega
  Drive). → faits, voir ci-dessous.

### Moniteur de l'écran de jeu, parcours des tuiles modifiées

- **Moniteur** : l'écran « dossier » vert est l'écran de jeu de la Mega Drive (la vue 3D
  s'affiche dans le moniteur). Il apparaît en 2D quelques images entre deux salves de vues
  (début de niveau, ~3640 dans le scénario). Le jeu envoie sa vue par DMA depuis $FF3926
  (→ VRAM $0020) et $FF4D26 (→ $1420), 2560 mots chacun, à chaque vue — et aussi pendant
  l'initialisation (vbl 18-193, écran noir). Ce tampon n'est jamais dessiné (r3d enregistre
  les vues à la place) : ces DMA ne copient plus rien ; chaque moitié de la zone est mise à
  zéro une fois (`r3d_vblk`, remis à 0 en entrant et en sortant du mode 3D). Le moniteur
  montre maintenant le ciel étoilé du plan A au lieu de cases de l'écran précédent.
- **Bloc L4** : le cache des sprites quitte L1 pour un bloc à lui (avec sa copie de
  `draw_cell`, `spr_cell`) : L1 → L4 → L2. L1 a 156 octets libres (72 avant). Dans la
  version de test, L2 n'a plus que 4 octets libres : ne plus grossir la partie résidente.
- **Parcours des tuiles modifiées** (L1 `.tch`) :
  - bitmap des tuiles utilisées par chaque plan (`LUSE`, $12BC00 / $12BE00, un bit par
    tuile comme `g2_chg`), rempli par `render_cell`, vidé par le chemin complet : un plan
    dont aucune tuile n'a changé n'est pas parcouru ;
  - les entrées lues deux par deux (un long), sans pointeurs de cache/calque dans la boucle
    (recalculés pour la paire touchée) ;
  - `render_cell` sort tout de suite pour une case de même entrée, vide avant et toujours
    vide (le cas courant sur Technopop).
  - Technopop animé (images 1640-1660) : L1 84 800 → 47 600 instructions par image.
- `tools/ovlprof.py` reconnaît L4.
- Contrôles : `fbcmp --2d` 0 différence, hwcheck 0 violation, 427 vues à l'image 6200
  (référence 428-430), pas d'erreur fatale.

### Retour BigPEmu : sprites manquants ou carrés noirs

- Tests de l'utilisateur : A (sprites par le GPU) correct, B (fond toujours rempli) garde
  les défauts, C (rendu par cases) correct mais lent : la cause est la copie des sprites par
  le blitter.
- Piste : `SRCENX` (lecture d'une phrase source de plus en début de ligne) était toujours
  mis. Il ne convient que si le pixel source est plus loin dans sa phrase que le pixel
  destination : vrai pour les calques (destination en x = 0), faux pour les sprites (source
  en x = 0, destination quelconque) → ligne lue une phrase trop tard. MAME ignore ce
  détail. `lay_spr` ne le met plus que dans ce cas (ROM « test D » = la ROM normale) ;
  variante `ZT_SPRPIX=1` (copie pixel par pixel, « test E ») en secours.
- **Confirmé par l'utilisateur sous BigPEmu (test D correct)** : la ROM normale garde cette
  règle ; `ZT_SPRPIX` reste une variante de secours.
- Place : `lay_test` (version de test) passe de L2 à T (`g2_fbsv` non nul = image de
  référence) ; L2 a 32 octets libres dans la version normale.
- Nouvelles options de construction (variantes, jamais copiées dans output) :
  `ZT_SPRGPU`, `ZT_FILLALL`, `ZT_SPRPIX`.

## 2026-10-14 (suite) — étape 3 : niveaux sans ciel, portrait, lissage des textures

- **Forcer un niveau** : octet MD `$FF28FD` (bits 4-5 zone, 0-3 niveau) = Jaguar `$1F28FD`,
  écrit pendant les menus (images 2400-3640 du scénario) ; `jag.lua` et `shots.lua` ont
  `poke8=`. Captures MD de référence avec la même méthode (`tools/mame/covrun.py`).
- **Niveaux sans ciel vérifiés** (0x04, 0x0B, 0x12, 0x18, 0x1E, 0x21, 0x27, 0x2D contre la Mega
  Drive) : plafonds unis des intérieurs et ciels en dégradé conformes. Seul écart : le fond
  (table de 80 octets `-$1DDA`, deux pixels par octet) était lu sur le seul quartet fort ; la
  Mega Drive y trame ses dégradés (23 / 32 une ligne sur deux). Les deux couleurs sont
  maintenant mélangées (moyenne RVB) : dégradés lisses au lieu de bandes.
- **Plantages corrigés** (parties aléatoires avec tir sur ces niveaux) : `hal_dispatch` sans
  entrée pour `$014C2A`, `$01539E`, `$01887A`, `$018A66` (fiches de types d'objets `$AB58`,
  `$AB7E`, longs +0 et +4). Un balayage de la ROM (longs pointant sur du code traduit sans
  entrée) a ajouté `$A472`, `$A48E`, `$A4AA` (table `$A30E`), `$F2BE`, `$F304` (table de mots
  `$F250`), `$115CA` (table `$113F4`). `siblings.py` ne voit que le code non traduit : ici le
  code l'était, seule l'entrée manquait. 18 parties de ~5 800 images ensuite : aucun arrêt.
- **Portrait du commando** : 5e panneau du HUD, la photo de la carte d'identité (plan B,
  x 196-243, y 132-195), sans agrandissement, au-dessus du compteur de gauche. Reconstruit
  quand la carte change (autre commando). `hud_st` ne tenait que 4 panneaux : le 5e écrasait
  `hud_list` (reconstructions sans fin, 350 vues au lieu de 428) ; place pour 8 maintenant.
  OP_PERF passe en `$0F0180`, HUD_SET1 en `$0F6600`.
- **Textures lissées ×2** : Scale2x (EPX) hors ligne sur chaque bande (32×32 → 64×64, mêmes
  couleurs, diagonales adoucies ; `textures.py bank2`, aperçu `tools/assets/smooth_preview.py`).
  La banque fait 1 Mo : elle reste dans la cartouche (`$900000`, drapeaux « texel 0 » en
  `$8FF800`) ; un cache de 64 emplacements de 4 Ko en DRAM (`TEX_BASE`, ex-banque 1×) reçoit
  les bandes quand une face en a besoin (`r3d.s tex_get`, appelé par `r3d_rec` qui remplace
  les numéros de bande des faces par des numéros d'emplacement ; plus ancien emplacement
  évincé). Mesuré : 8 à 46 bandes par niveau, aucune éviction. GPU (`wallsetup`) : u sur
  0-255, v sur 0-128, colonne × 64, emplacement × 4096, 2 longs de drapeaux par emplacement.
  Le boot ne copie plus de textures. 426 vues (référence 428-430), gpu3d 3 928 octets
  (DIAG 4 048 / 4 088).
- **Test 3D réparé** : depuis que la version de test attend chaque image 2D (dans la VBlank),
  le jeu y avançait ~5 fois moins vite et n'atteignait plus la 3D (`fbcmp` : 0 vue comparée
  sans le signaler comme échec). `ZT_TEST3D` (posé par `fbcmp.py` sans `--2d`) supprime
  l'attente : 115 vues identiques au bit près avec les textures ×2.
- Contrôles : `fbcmp --2d` 0 différence, `fbcmp` 3D 115/0, hwcheck 0.

### Sprites et arme lissés ×2

- **Ennemis, objets** (vue 3D) : leurs images (32×32, deux pixels par octet) sont lues dans la
  copie de la ROM MD en cartouche, 4 à 72 différentes par niveau. À la première apparition
  d'une adresse, le 68000 en fait une copie Scale2x de même format (64×64, 2 Ko ; `r3d.s
  spr_get` / `spr_s2x`) dans un cache de 64 emplacements (`SPR_CACHE` = `$1C0000`, libre en
  3D : la fin de LAYER_B ; plus ancien remplacé). Conversion ≈ une demi-image de 68000 ;
  raccourci : si haut = bas ou gauche = droite, les 4 pixels valent le pixel source, sinon
  chaque coin ne dépend que d'une égalité. Le GPU (passe 3) lit 64 colonnes et 64 lignes.
  Pas de conversion dans la version de test (pas de sprites, `TST_SAVE` à cet endroit).
- **Arme** (HUD) : le panneau (128×64, 8 bpp) passe par Scale2x (`hud.s hud_s2x`, genre
  `HK_S2X`) dans `HUD_W2X0/1` (`$1E0000` / `$1E8000`, 32 Ko) ; l'OP l'agrandit ×1,25 au lieu de
  ×2,5. Seules les lignes de sa boîte englobante (± 1) sont traitées, après effacement de la
  zone écrite la fois précédente dans ce tampon : 421 vues (426 sans), contre 403 en traitant
  tout le panneau.
- Contrôles : `fbcmp` 3D 117/0, `fbcmp --2d` 0, hwcheck 0, 9 parties de combat sans arrêt.
  gpu3d 3 936 octets (DIAG 4 056 / 4 088 : presque plein).
## 2026-10-14 (suite) — étape 4 : couverture, PAL, sauvegarde

- **Couverture des 3 zones** : les 48 indices de niveau (`$FF28FD` 0x00-0x2F) joués ~5 800
  images chacun en combat aléatoire (`covrun.gameplay` + `firing`) : aucun arrêt ; 0x2C-0x2F ne
  sont pas de vrais niveaux (aucun mur, aucun objet). Planche de contrôle : les décors des trois
  zones (station, immeuble et ville, sous-sols) sont corrects ; 0x08 comparé à la Mega Drive.
  Jusqu'à 46 bandes de murs et 133 images de sprites (0x24) par partie : le cache des sprites
  remplace les plus anciennes sans problème.
- **PAL** : `jagrun.py --pal` (configuration MAME « TV System », bit 4 de CONFIG). Démarrage,
  écrans 2D et jeu corrects ; `is_ntsc` = 0, le jeu voit une console PAL (`$A10001`) ; 427 vues
  sur le scénario, comme en NTSC (une itération par 5 VBlanks : 10 Hz en PAL, comme la Mega Drive
  PAL). La vue 3D (200 lignes) est centrée dans l'image PAL, plus haute (bandes noires).
- **Sauvegarde** (`src/save.s`, EEPROM 93C46 de 128 octets, routines d'Atari ramenées aux
  commandes de 9 bits) : le jeu n'a que des mots de passe. Celui qu'il calcule en fin de niveau
  (`$058720`, insertion `PRE` à son `rts` `$058978`) est écrit dans l'EEPROM s'il a changé (mots
  0-4, signature « ZT » mot 5, somme de contrôle d'Atari mot 63) ; à la mise sous tension (fin de
  l'init `$0006DA`), il est remis en `$FF000A`, où le jeu le garde lui-même d'un reset à l'autre :
  les options le montrent et une nouvelle partie repart de ce niveau. * + # + Option sur un écran
  2D efface la sauvegarde (norme Atari). Vérifié sous MAME avec la variante `ZT_SAVETEST` (la
  combinaison écrit « TESTPASS9 », relu au démarrage suivant). `jagrun.py` utilise maintenant une
  EEPROM neuve par exécution (`--nvram` pour en garder une).
- **Son** : pilote Z80 maison (Dezso Molnar), 6 284 octets chargés depuis `$58F78`
  (`tools/z80dis_drv.py` : 2 506 instructions trouvées depuis `$0000` et `$0038`) ; YM2612
  `$4000-$4003`, PSG `$7F11`, fenêtre ROM par `$6000`, échantillons DAC (voix) par une routine
  auto-modifiée appelée partout (`$02B7`). Le 68000 envoie des commandes (octets `$FF`, numéro,
  arguments) dans une file de 64 octets en `$1B40` (index en `$0036`), API en `$0C5BB6-$0C5EB0`.
  Musique en jeu aussi : les enregistrer (ADPCM) dépasserait la cartouche. Voie retenue : le
  pilote traduit pour le 68000, YM2612 + PSG synthétisés par le DSP.

## 2026-10-14 (suite) — son FM

- **Pilote traduit** (`tools/z80recomp.py` → `build/gen/zs_code.s`, `src/snd.s`) : le code Z80
  est converti statiquement en 68000 (A = d0, BC = d1, DE = d2, HL = d3, F = d7 image du CCR,
  IX = a3, IY = a4, pile 68000). La boucle principale (`$08F7`) tourne à chaque VBlank jusqu'à ce
  qu'elle n'ait plus rien à faire ; les attentes du bus et le remplissage du DAC sont
  court-circuités. Écritures YM2612 / PSG comparées à la Mega Drive (`tools/sndcmp.py`,
  `ZT_SNDLOG`) : 99,7 % identiques sur l'intro. Coût : ~4 % du 68000.
  Corrigés en route : bit VBlank du VDP mémorisé (`vdp_vbs` : le VBlank avec le pilote dépasse
  le retour de trame), pointeurs de tables déjà relogés, déplacements auto-modifiés
  (`SMC_DISP`), fausse relocation dans les données son (`SOUND_DATA` exclu).
- **Synthétiseur DSP** (`src/dsp.s`, tables `tools/dsptab.py`) : la mélodie, pas le timbre
  YM2612 (choix validé ; FM complète depuis le 2026-12-29, voir plus bas). Interruption I2S à 21,9 kHz (banque 0) : 6 sinus FM, 3 carrés PSG, le
  bruit, le DAC lu directement en cartouche. Boucle principale (banque 1) toutes les 64
  échantillons (~3 ms ; elle n'attend que sur la RAM locale, le bus reste libre) : écritures de
  l'anneau, enveloppes, nouvel échantillon DAC. Chaque voie FM suit sa porteuse la plus forte :
  niveau (TL), multiple de fréquence (MUL), enveloppe (attaque, decay 1 jusqu'au sustain,
  decay 2, release, avec le key scaling), aux pas du YM2612.
- **Démarrage du DSP** : `.org` de rmac déplace les étiquettes mais pas le code (vecteurs
  tassés, tout décalé de $24) → remplissage explicite et `.error` si `dsp_main` n'est pas en
  `D_RAM+$80`. Le programme son du BIOS laissait l'I2S et le timer 1 actifs : `dsp_main` remet
  `D_FLAGS` lui-même ; l'interruption ne mixe qu'une fois l'état initialisé (`isr_on`) ; les
  autres vecteurs se coupent d'eux-mêmes (compteurs `irq_n`).
- **Autres corrections** : variables partagées alignées sur 4 octets (`load`/`store` du DSP
  ignorent les 2 bits bas : adresse et longueur des échantillons fausses, fin jamais signalée) ;
  code de voie 4 du registre `$28` pris pour « aucune voie » (la voie 4 ne jouait jamais).
- **Vérification** (`tools/wavcmp.py` : enregistrements MAME Jaguar et Mega Drive alignés,
  RMS et fréquences par demi-seconde) : intro (corrélation de l'enveloppe 0,97 ; mêmes notes
  146 → 117 → 130 → 88 → 110 Hz, mêmes niveaux) et musique du niveau 1 (156 Hz avec vibrato,
  52, 370 Hz ; ~450 RMS des deux côtés). Échantillons DAC joués (~7,6 kHz) et terminés. Même
  nombre de vues avec ou sans DSP (`ZT_NOSND`). En PAL, mêmes notes, tempo 5/6 comme une
  Mega Drive PAL (le pilote avance à chaque VBlank). hwcheck, `fbcmp`, `fbcmp --2d` : OK.

## 2026-10-14 (suite) — retour BigPEmu : musique inaudible, effets ralentis

- **Cause probable** : l'interruption I2S mixait un échantillon à chaque appel (198 instructions,
  39 lectures de la RAM locale, une lecture en cartouche par échantillon de voix). Sur un
  émulateur plus fidèle au temps réel, elle peut dépasser la période d'échantillonnage : des
  interruptions sont perdues (voix ralenties) et la boucle principale, affamée, n'applique plus
  les notes (musique absente). Sous MAME, tout passait.
- **Nouvelle structure** : la boucle principale mixe des blocs de 64 échantillons (~3 ms) dans un
  double tampon (`mixbuf`), voie par voie : les voies muettes sont sautées, l'amplitude FM est
  interpolée sur le bloc (`FM_AMP` → `FM_AMPT`). L'interruption ne fait plus que sortir un
  échantillon (~20 instructions, aucun accès au bus). En jeu, le DSP passe ~90 % de ses
  instructions à attendre (MAME).
- **Volume** : la musique était mixée très bas (~450 RMS en niveau, -37 dB). Une voie FM à plein
  niveau vaut maintenant un échantillon DAC plein (±8192, rapport du YM2612) : ×2,7 environ.
- **Corrigés en route** : la vitesse des voix est recalculée à chaque bloc depuis le timer A (le
  pilote peut le régler après le départ de l'échantillon) ; `snd_put` ne compare plus à
  `snd_ri` (le DSP vide l'anneau toutes les 3 ms ; sinon, sans mise à jour de `snd_ri`, tout
  était perdu dès 2 047 écritures) ; `D_DIVCTRL` remis en division entière au démarrage.
- **Essai écarté** : corriger la hauteur d'après le VBlank. Le jeu masque les interruptions
  pendant ses chargements, des VBlanks manquent et la mesure fausse toutes les notes (147 →
  113 Hz). À la place, la ROM DIAG affiche la cadence réelle (``A``, échantillons par seconde /
  100, compteur `i2s_count` en `D_RAM+$5C` ; MAME : `A218`).
- Vérifié sous MAME : intro (corrélation 0,97 avec la Mega Drive), niveau 1 (mêmes notes),
  voix jouées et terminées, 370 vues sur le scénario ; hwcheck, `fbcmp`, `fbcmp --2d` : OK.
  À confirmer sur BigPEmu (et lire `A` avec la ROM DIAG).

## 2026-10-15 — retour BigPEmu : musique toujours inaudible (A = 218) ; JagMCP

- **JagMCP** (`D:\source_codes\JagMCP-v0.1.1-windows-x64`, émulateur tiré des netlists du
  cœur MiSTer, cycle par cycle, PAL) piloté par `tools/jmcp.py` (protocole JSON lignes sur TCP :
  démarrage BIOS + cartouche, avance par images, surveille le PC du DSP et sa pile
  d'interruption, enregistre le son, écrit les 1 024 dernières instructions du DSP). Sous JagMCP
  la musique s'arrêtait au bout de quelques secondes : le DSP partait hors de sa RAM ; seule
  l'interruption tournait encore (d'où `A` correct). MAME ne le montre pas.
- **Cause** : un `load` / `store` dans le délai d'un `jump` / `jr` du code interruptible. Si
  l'interruption I2S tombe pendant cet accès (bloqué quelques cycles), l'adresse de retour
  qu'elle empile est fausse : retour n'importe où. 11 cas déplacés avant le saut (un `nop` à la
  place) dans tout le code hors interruptions ; les gestionnaires d'interruption (IMASK posé)
  gardent la sortie standard. Par précaution, les appels n'utilisent plus `move pc` mais une
  étiquette de retour (`movei #.rtN`). Note : la trace de JagMCP affiche l'instruction du délai
  à « cible - 2 ».
- **BIOS** : son programme son tourne encore quand la cartouche démarre ; il lit la RAM que le
  programme recopie et part en vrille (écritures n'importe où). `boot.s` arrête le DSP en
  premier.
- **Timbre** : les voies FM étaient des sinus purs ; des basses à 52-150 Hz sans harmoniques
  s'entendent à peine (l'énergie mesurée était bonne, l'oreille ne suit pas). Chaque voie est
  maintenant une FM à 2 opérateurs : la porteuse est modulée par le modulateur le plus fort de
  la voie (son TL donne la profondeur, son MUL la fréquence). `MOD_SH` = 3 : la part d'énergie
  au-dessus de 250 Hz suit la Mega Drive (niveau 1 : 17-32 % contre 13-42 %).
- Vérifié : JagMCP, 2 000 images (40 s) sans écart, musique continue (147 → 196 → 117 →
  131 Hz) ; MAME : intro 0,96, niveau 1, voix jouées et terminées, 370 vues ; hwcheck,
  `fbcmp`, `fbcmp --2d` : OK.

## 2026-10-16 — retours BigPEmu : briefing coupé à droite, planète répétée dans le ciel

- **Briefing (écran du moniteur), coupure à droite** : quand le défilement horizontal fait
  boucler un plan, chaque ligne est copiée en deux blits ; le second (source colonne 0,
  destination x = n1) gardait SRCENX alors que la source n'y est jamais plus loin dans sa phrase
  que la destination : BigPEmu lit une phrase de trop (droite de la ligne décalée / coupée).
  SRCENX retiré de ce second blit (`gpu2dl2.s lay_blit`), même règle que pour les sprites.
  MAME ignore SRCENX : invisible ici.
- **Planète répétée en bas de la vue** (niveau 1, bord est, en regardant le fond) : le ciel lit
  la ligne `haut + 0,8 × y` du panorama (128 lignes) modulo 128, soit jusqu'à 160 lignes sur la
  vue de 200 ; la fenêtre de 80 lignes de la Mega Drive ne boucle jamais. Quand rien ne cache
  le bas de la vue, la boucle remontait sur la planète. Ligne = `sat8(v >> 15) >> 1` : au-delà
  du panorama, la dernière ligne, mise à la couleur du fond par `sky_col` (même nombre
  d'instructions dans `skyrun` ; `gpu3d` 8 octets plus court).
- `fbcmp` (3D et 2D), hwcheck : OK.
- **Son confirmé sur BigPEmu** (16/10) : musique et voix bonnes (version du 15/10 : FM à
  2 opérateurs, délais de saut sans accès mémoire, DSP arrêté au démarrage).

## 2026-12-28 — mise à jour du skill, jagemu, JagMCP 0.1.7, Virtual Jaguar 3.13

Les nouveaux outils reproduisent des défauts de la console que MAME et BigPEmu cachent. Trois
étaient bloquants ou visibles :

- **Plantage à la première image 3D** : dans `fastcol`, le dernier `loadb (r2),r31` (texel préchargé,
  jamais lu) arrivait après le `move pc,r31` de l'appel suivant et remplaçait l'adresse de retour : le
  GPU partait hors de sa RAM. Lecture de `r31` avant de sortir. Même précaution dans
  `draw_tile .slow` (`r3`).
- **Blocage en PAL après 3 VBlanks** : la commande d'initialisation du son part en 6 morceaux ; si
  le VBlank tombait au milieu, le pilote attendait la suite dans l'interruption, sans fin.
  `snd_part` (posé par `config.py` PRE) fait sauter ce tour de pilote.
- **Image décalée ou noire pendant une trame** : le traitement du VBlank (image 3D, pilote son)
  peut dépasser la trame. Il est maintenant interruptible : un VBlank qui arrive pendant ce temps
  refait seulement la liste d'objets (`.nest`), son tour de son et de jeu est rattrapé juste après.
  Listes refaites en retard : 21 % → 3 % des trames (NTSC, mesuré), 1 % en PAL.
- **Bus** : tant que `INT2` n'est pas écrit, le GPU et le blitter sont arrêtés. En 3D il n'est
  écrit qu'après le pilote son (plus tôt, le jeu tombe à 1,5 itération/s au lieu de 3) ou avant une
  attente du GPU (`gpu_post`) ; en 2D tout de suite (logos NTSC : 492 images au lieu de 422 sur
  600 trames).
- **27 VBlanks perdus au démarrage** (jaguar-tools 20261227) : le pilote son était copié octet par
  octet à travers le HAL, interruptions masquées. Copie directe (`config.py` REPLACE).

Règles du skill appliquées : les deux RISC arrêtés au démarrage (`boot.s`, plein : 256 octets),
`SKEY` effacé (lu avant d'être écrit), lecture externe terminée avant l'écriture du DSP, `rln -rq`.

Outils : `tools/hwcheck.py` cherche maintenant les résultats en retard (load / div jamais lu dont le
registre est réécrit), à travers les sauts et les appels ; il retrouve le défaut de `fastcol` dans
l'ancien programme. `tools/emucheck.py` : jagrun NTSC et PAL + Virtual Jaguar (`--game` : jusqu'en
jeu). `tools/jmcp.py` : JagMCP 0.1.7, capture d'écran à la fin.

Audit exact d'une partie entière (jagrun `--audit --dev --pad`, 5 300 trames NTSC, 4 400 PAL), restent :
`INT2` en retard une fois, au chargement du niveau (borné à une trame par `.nest`) ; deux lectures de
RAM jamais écrite, préchargements non utilisés (`fastcol`, cache des sprites) : images identiques sur
3 900 trames avec deux contenus de RAM différents.

Vérifié : `hwcheck`, `emucheck` (audit : 0 ; bugs matériels : 0), `emucheck --game`, `fbcmp` (100 vues) et
`fbcmp --2d` (174 496 lignes) sans différence, JagMCP 900 images par le BIOS sans écart du DSP.

**Vitesse en 3D avec le cadencement de la console** (jagrun, niveau 1, en avançant) : environ 3
itérations du jeu et 5 images par seconde, contre 12 et 29 sous MAME, qui ignore les attentes de bus.
Les mesures des testeurs (F, G) diront si jagrun a raison.

## 2026-12-28 (suite) — vitesse de la 3D

Mesures jagrun, cadencement exact, 720 trames de jeu (avancer, tourner, tirer), 10 s après l'entrée dans
le niveau. « Itérations » = pas du jeu par seconde, plafonnés à 12 (`R3D_TICK`), le jeu d'origine en
fait environ 11.

| | images/s avant | après | itérations/s avant | après |
|---|---|---|---|---|
| niveau 0 (dehors, ciel) | 5,7 | 17,6 | 3,0 | 9,3 |
| niveau 3 (longs couloirs) | 4,8 | 21,4 | 3,0 | 8,3 |
| niveau 7 | 5,7 | 22,2 | 2,7 | 11,2 |
| niveau 0, PAL | 6,6 | 18,8 | 3,1 | 9,0 |

### GPU (`gpu3d.s`)
- Le blitter remplit plafond et sol ; le ciel est un objet de l'OP sous l'image (panorama 4 bpp agrandi
  1,25 ; pixel 0 de l'image = transparent, le noir est stocké à 1).
- Une colonne de texture est d'abord copiée en couleurs dans la RAM du GPU (cache des deux
  dernières), puis étirée : les boucles de lignes ne lisent plus la DRAM.
- Colonnes écrites par 2 (longs) ou par 4 (`storep`) quand elles montrent le même mur ; très près, les
  mêmes texels sur deux lignes ; très loin, un texel sur 2 ou 4. (Remplacé : voir « bords des murs » plus bas.)
- **Règle mesurée** : un accès à la RAM locale juste après une écriture en DRAM attend ~12 ticks. D'où deux
  lectures puis deux écritures : 16,4 ticks par ligne au lieu de 28. Anticiper la lecture seule ne gagne rien.
- L'OP garde le bus pendant qu'il lit une ligne : objets recadrés (arme), ciel limité à sa hauteur utile.
- RAM GPU : 3 968 octets, 4 064 en version diag (plein).

### 68000
- Pilote son (`z80recomp.py`) : drapeaux calculés seulement s'ils sont lus (597 → 92 calculs).
- Accès VDP : cache des adresses (`hal.s`), tuiles marquées par génération, HUD redessiné seulement si
  ses sources changent ; l'arme est déplacée sans être redessinée.
- Deux attentes du jeu supprimées en vue 3D : le VBlank avant l'écriture du défilement (`r3d_nowait`) et la
  fin du transfert de l'ancien tampon de vue (crochets avancés à `$CCF2` et `$D60A`).

### Défauts corrigés au passage
- **Fausses touches** (présent dans les versions livrées) : le VBlank du jeu écrasait `hal_val` pendant une
  lecture de la manette ; la vue tournait parfois seule. `hal_val` est sauvé autour.
- **Zones 2 et 3** (présent aussi) : reconstruire le HUD prenait plus de 30 VBlanks, la vue 3D était
  abandonnée, puis reprise avec un HUD à reconstruire, sans fin : écran clignotant, 1 à 2 itérations/s.
  Le délai ne court plus pendant ce travail (`r3d_hold`).

### Contrôles
- `tools/r3dcheck.py` (nouveau, remplace `r3dref.py` et le mode 3D de `fbcmp.py`) : redessine en Python les
  images du GPU et les compare. 142 images sur 11 niveaux, au plus 0,26 % de pixels différents
  (raccourcis assumés) ; une version fautive en donne 42 %.
- `tools/sndeq.py` (nouveau) : deux versions du pilote son, mêmes écritures vers les puces.
- Mesures : `tools/perf.py` (images/s et itérations/s, profil) et `tools/bench.py` (coût d'une boucle GPU isolée).
- `fbcmp --2d` (197 120 lignes, 0 écart), hwcheck 0, `emucheck` et `--game` (NTSC, PAL, Virtual Jaguar) OK,
  6 200 images dans MAME sans arrêt.

### Limites connues
- Longs couloirs et grands espaces : 5 à 8 itérations/s ; c'est le calcul de visibilité du jeu (corrigé : voir
  « longs couloirs et grands espaces » plus bas).
- Une nouvelle image d'ennemi coûte ~4 VBlanks la première fois (lissage `spr_s2x`, cache de 64).
- Un changement de musique masque les interruptions ~24 lignes de trop : une trame peut être décalée (corrigé : voir
  « image décalée vers le bas » plus bas).
- Rien n'est encore mesuré sur une vraie console.

## 2026-12-28 (fin) — corrections après l'audit

- **Traces d'exécution** : les 14 `cov_*.txt` lus par le recompilateur sont dans `analysis/coverage/` (avant :
  `work/`), et `explore_script.txt` dans `tools/`. Sans trace, `build.py` s'arrête (il produisait une ROM à
  laquelle il manquait 25 points d'entrée). `work/` ne contient plus rien d'indispensable.
- **`build.py`** : s'arrête si la ROM Mega Drive n'est pas la bonne. `../output` n'est plus écrit à chaque
  construction, mais par `--release` (sans date dans le nom : la ROM précédente est remplacée).
- **Plantage en ROM DIAG** (`diag.s` `diag_fatal`) : bordure violette, dernière image, et
  `E<fatal_code> <fatal_pc> <fatal_info>` en hexadécimal (E01 : saut vers l'adresse inconnue
  `fatal_info` ; sinon numéro du vecteur). La ROM normale reste sur l'écran rouge.
- **Retour d'un écran 2D** (`r3d_end`) : la caméra n'est plus interpolée depuis la vue d'avant cet écran.
- **Sauvegarde** : après une écriture coupée, le même mot de passe est de nouveau écrit.
- **`dispatch_find`** : l'adresse 0 est signalée comme inconnue.
- **`r3dcheck.py`** : les 44 niveaux par défaut, 4 à la fois. 528 images, au plus 0,88 % de pixels
  différents (lignes fines d'un mur lointain). Deux fausses alertes corrigées : aucun mur en vue ; porte
  coulissante présente à deux positions dans le même plan.
- **`fbcmp.py`** : remet toujours la construction normale dans `build/`, même interrompu par une erreur.
- Supprimés : sondes du son (`snd_probe`, registre `$4A`...), `cmp3d.py` et `ZT_ORIG3D`, `jag2md.py`,
  `viewtap.lua`, routines jamais appelées.

### Ancien tableau de bord au début d'un niveau
- Entre sa première vue et sa boucle, le jeu fait un fondu de plus de 30 VBlanks sans nouvelle vue :
  `r3d_alive` tombait à 0 et l'écran d'origine s'affichait en 2D pendant une vingtaine de trames.
  `r3d_enter` (avant la première vue, `$13F6` et `$1964`) garde la 3D jusqu'à la boucle, et noircit la
  palette tout de suite (la vue apparaissait en pleines couleurs juste avant le fondu). De même pour le
  fondu de fin de zone (`$1A44`). Vérifié trame par trame : début de niveau (NTSC, PAL), retour après la
  mort d'un commando (NTSC, PAL), fin de zone, carte.
- `r3dcheck.py` n'appuie plus sur Start après la première vue (cela pouvait ouvrir la carte).

### Écrans de fin de zone et de fin de partie
- Arrêt sur `E01` à la fin de chaque zone, à la fin de partie, avant une démo et au départ en zone 2 ou 3 :
  5 des 6 routines de la table `$CB390` (appelée par `$CAA4E`) n'étaient pas traduites (`$CAC16 $CAD3C
  $CADD8 $CAE7E $CAF1A`). Ajoutées à `entries_manual.txt`. Recherche de pointeurs vers les autres blocs de
  code au-dessus de `$20000` : pas d'autre oubli.
- Vérifié dans jagrun en forçant chaque cas : zones 1 et 2 (la zone suivante démarre), zone 3 (générique),
  fin de partie dans les 3 zones, démo, départ en zones 2 et 3 ; textes passés avec Start ou lus jusqu'au
  bout (zones 1 et 3, fin de partie en zones 1 et 3).

## 2026-12-28 — longs couloirs et grands espaces (`src/raywalk.s`)

Le jeu cherche les murs visibles avec 65 rayons (129 si le joueur est dans une case spéciale), suivis case par
case dans la carte : le coût montait avec la distance. Mesures en cadence exacte (jagrun, NTSC) :

| | itérations/s avant | après | images/s avant | après |
|---|---|---|---|---|
| niveau 14, vue fixe lente | 5,5 | 9,5 | 17,5 | 17,5 |
| niveau 3, vue fixe lente | 6,5 | 11,5 | 16,0 | 16,5 |
| niveau 0, parcours `perf.py` | 8,3 | 9,8 | 16,5 | 16,9 |
| niveau 3 | 7,3 | 11,1 | 20,8 | 22,6 |
| niveau 7 | 10,9 | 11,6 | 20,4 | 21,0 |
| niveau 14 | 8,7 | 10,4 | 18,3 | 19,3 |

### Principe
- **Parcours** (`ray_xpyp`...) : un rayon avance sur deux files de cases ; celle qui saute le plus loin part
  seule jusqu'à sa première case non vide, l'autre la rattrape dans une boucle courte. Même résultat.
- **Moins de rayons** (`ray_view`) : après un mur, un rayon « sonde » part au bout de sa face. S'il touche la même
  case, les rayons entre les deux sont inutiles ; sinon, recherche par moitiés. 129 → 56 ou 60 rayons, 65 → 27.
- **Cases déjà vues** (`ray_seen`) : une case dont l'objet est noté est vidée jusqu'à la fin de la vue.
- **Cases spéciales** (`ray_spec`) : table directe au lieu de `hal_dcall`.
- Sans sonde : joueur sur une diagonale, ou sur un ennemi endormi (seul un rayon dans l'axe le réveille).

### Défaut du jeu corrigé au passage
Un ennemi qui se réveille écrasait la ligne du rayon en cours (`d1`, `$9C0E`) : le reste du rayon était faux.

### Contrôle : `tools/viewcheck.py`
Rejoue le calcul de visibilité dans unicorn, avec le code d'origine (`ZT_ORIGRAYS=1`) et le nouveau : murs vus dans
chaque colonne, objets, RAM. 2 400 vues sur 16 niveaux : 17 vues différentes, 18 colonnes de murs
sur 768 000. Les cas examinés sont des rayons d'origine qui passent, par arrondi, dans le coin entre deux murs.
Limite acceptée : 1 % des vues.

Autres contrôles : `r3dcheck` sur les 44 niveaux (une image du niveau 9 à 1,07 % : porte coulissante à deux positions
dans le même plan ; le contrôle admet maintenant les deux sens de l'arrondi, niveau 9 relancé : OK), hwcheck, `emucheck`
et `--game`, fins de zone, fins de partie, démo et mots de passe. Pas encore essayé dans BigPEmu ni sur console.

## 2026-12-28 — retours de jeu : saut, secousses, arme, inventaire

- **Hauteur du regard** (`r3d.s`, `gpu3d.s` `draw`) : en saut (A + haut), accroupi (A + bas) ou projeté par un
  tir, le sol et les ennemis bougeaient mais pas les murs. Le jeu dessine un mur de `h` lignes `h * H / 64` lignes
  plus bas (`$D202`, H = `-$71E6`) : le rendu GPU le fait aussi. H est interpolé entre deux vues comme la caméra, et
  les sprites avec lui.
- **Escaliers** : `-$6E8E`, pris jusqu'ici pour une ombre, est la hauteur ajoutée à chaque bout du mur (deux octets
  signés). Les murs des escaliers en colimaçon sont maintenant en pente, et ne sont plus assombris.
  Reste une différence : le jeu met une couleur unie (`$D074`) au-dessus et au-dessous de ces murs ; ici on voit le
  ciel et le sol (le programme GPU est presque plein : 3 968 octets, 4 032 en version diag, limite 4 064).
- **Ligne sous l'arme** (`hud_op`) : l'arme, agrandie par l'OP, s'arrêtait une ligne avant le bas de la vue, selon sa
  hauteur (elle change en marchant) et selon l'émulateur : à une hauteur paire, la ligne vide se voit dans Virtual
  Jaguar mais ni dans MAME ni dans jagrun. L'arme est maintenant deux lignes plus bas, et un objet de branchement
  (`OP_CUT`, VC > bas de la vue) coupe ce qui dépasse : le résultat ne dépend plus de l'arrondi.
- **Balancement en marchant** : le jeu ne le lance qu'à la vitesse $28, presque la vitesse maximale (environ 130
  VBlanks après l'appui). Le seuil est maintenant 4 (`recomp/config.py`, `$EC38`). Différence voulue avec l'original.
- **Changement d'arme** (`hud_weap`) : la nouvelle arme gardait l'image de l'ancienne. Ses tuiles sont chargées quand
  l'arme est descendue hors du panneau, donc sans être vues ; l'image est refaite quand elle remonte.
- **Inventaire** (touche C) : C fait tourner les cinq cases, celle du milieu est en service. Le bandeau n'était pas
  redessiné (`hud_build` : signature en somme simple, la même quand des sprites échangent leurs places). La case du
  milieu a un cadre orange (sa grille est orange dans l'original).
- `r3dcheck.py` : saute et s'accroupit aussi ; dans les niveaux qui ont un escalier, le quart des vues y est pris.
- `weapcheck.py` (nouveau) : prend les huit armes avec C et marche ; chacune a sa propre image et couvre la dernière
  ligne de la vue, sans dépasser.

## 2026-12-28 — image décalée vers le bas

De temps en temps (moins de 1 % des trames), la vue s'affichait plus bas pendant une trame : la liste d'objets était
refaite après la première ligne de la vue. Trois causes, trois corrections :
- **Interruptions masquées par le jeu** (file DMA `$7AE`, quatre rangées du fond `$1528`, commande son `$D796`) :
  jusqu'à 55 lignes de retard. `config.py` y remplace le masque par `gm_mask` : le VBlank refait la liste, et sa partie
  jeu (GPU, manette, son) attend `vbl_unmask`, comme une interruption en attente (`main.s`).
- **Ordre** : dans un VBlank réduit à la liste, `INT2` est écrit après elle (le GPU relancé la ralentissait : de 20 à
  58 lignes).
- **Marge** : l'interruption vient dès la fin de l'image 2D (224 lignes), 8 lignes plus tôt.

Mesuré en jeu : 0 trame en retard sur 3 600 (NTSC, PAL), 0 image décalée sur 3 600 ; avant, 9 sur 1 200. Même vitesse.
`emucheck.py --game` compte maintenant les listes en retard.

## 2026-12-29 — bords des murs (effet d'escalier)

Les murs étaient dessinés par groupes de 2 ou 4 colonnes à la même hauteur, arrondie à un nombre pair de lignes : les
bords avançaient par marches de 4 × 2 à 4 pixels. `r3dcheck.py` ne le voyait pas (tolérance de 4 pixels).
- **Méthode** (celle de Wolfenstein 3D sur Jaguar, relevée dans jagrun) : chaque colonne à sa propre hauteur, calculée
  au 1/1024 de ligne ; le blitter étire la colonne de texture préparée dans la RAM du GPU (`gpu3d.s` `wall`, `geom`).
- **Deux colonnes à la fois** quand elles couvrent exactement les mêmes lignes (pixels de 32 bits, `expandm`) : même
  image, et moitié moins de bus. Sans cela le blitter ralentissait le jeu (niveau 3 : 11 → 6 itérations/s).
- **Images identiques** : quand la caméra a rejoint la dernière vue, la même image n'est plus redessinée (`r3d_kick`).
- **Deux défauts trouvés** : murs en pente (escaliers) décalés de 1 à 3 lignes ; une image en attente déjà finie pouvait
  être relancée avec un bloc nul (`r3d_frame3d`), ce qui écrivait n'importe où en mémoire.
- **`r3dcheck.py`** : tolérance de 1 pixel, référence calculée en virgule flottante.

Vitesse (jagrun, durées de la console, images/s puis itérations/s) :

| | avant | après |
|---|---|---|
| niveau 0 | 16,4 / 10,6 | 18,6 / 10,8 |
| niveau 3 (murs proches) | 21,4 / 10,6 | 23,0 / 9,5 |
| niveau 14 | 18,6 / 10,6 | 20,4 / 10,9 |

Programme GPU : 3 832 octets, 3 912 en version diag (limite 4 064).

## 2026-12-29 — écrans 2D : images coupées, titre fluide

**Images coupées et remontées au mauvais endroit** (carte, briefing, carte d'identité, copyright) : ce n'était pas la
résolution. Le blitter lit une phrase source de plus avec `SRCENX` ; il ne la faut que si la source commence plus loin
dans sa phrase que la destination. Sinon la ligne arrive 8 pixels trop à gauche (console, BigPEmu, jagrun ; MAME ne le
montre pas). Corrigé dans `gpu2dl2.s` (`lay_blit`). Pixels faux avant → après : briefing 59 % → 0, carte d'identité
31 % → 0, carte 19,65 % → 0, copyright 6,8 % → 0.
Briefing (homme dans le moniteur) : la cassure à x = 296 est dans l'image de la Mega Drive (les 3 dernières colonnes de
tuiles ne se raccordent pas). Retouchée à la demande de l'utilisateur dans `build.py` (`ROM_PATCHES`) : rebord du pupitre
prolongé à la bonne hauteur, montant coupé effacé. Les 5 autres images de ce type n'ont pas ce défaut.

**Titre qui défile** : sur Mega Drive il avance de 2 pixels à chaque trame, le portage n'en tenait que 20 à 30 par seconde.
- **Plus d'image recopiée** (`gpu2dl5.s`, overlay L5, `disp_mode` 3) : l'Object Processor lit les deux plans directement
  dans leurs calques, un objet par ligne et par plan, trouvé par un arbre de branches sur VC ; puis les sprites, puis des
  bandes qui cachent les bords. Utilisé quand le défilement est par ligne (`hsm` = 3, 320 colonnes, une seule priorité).
- **68000 allégé** : adresse et code VDP d'un coup, DMA par longs, palette par table (`md2rgbw`), boucles du titre
  réécrites (`title_flat`, `title_floor`), sprites reconvertis seulement s'ils changent, instruments FM (`zs_fmpatch`).
- **Mesuré** (jagrun) : 180 trames affichées sur 180 ; 171 à 179 pas de jeu sur 180 en NTSC, 176 à 180 en PAL. Les pas
  perdus tombent quand 2 ou 3 notes commencent ensemble (pilote son).

**Contrôle** : `tools/check2d.py` (nouveau) compare au pixel près les écrans fixes et le titre à un VDP Mega Drive en
Python, sous jagrun. Vérifié : il signale l'ancien défaut quand on le remet.
DIAG : sur le titre, la bordure garde la couleur du jeu (la couleur d'étape se verrait à travers les plans).

## 2026-12-29 — ennemis au loin, petite carte, tramage, timbre FM

**Ennemis visibles de plus loin** : le jeu arrêtait ses rayons à 5, 12 ou 16 cases selon l'obscurité du niveau ; c'est
maintenant 12, 16 ou 24 (`r3d_begin` : `ray_far`, `spr_far`), et les ennemis se voient aussi loin que les murs. Leur
position et leur taille sont calculées 16 fois plus finement (`spr_xz`), et la liste passe de 20 à 40 objets
(`spr_items`). Les niveaux sombres sont donc plus lisibles que sur Mega Drive.

**Petite carte** (touche 1) : le radar 80 × 80 du tableau de bord d'origine, repris des tuiles et des sprites du jeu,
affiché à droite (`hud.s` `hud_map`, `hud_mapkey`). Aucun coût mesuré : 48 vues en 240 trames avec ou sans.

**Tramage des images 2D** : un damier de deux couleurs devient leur moyenne, seulement s'il s'étend sur au moins deux
blocs de 2 × 2 (`gpu2dl6.s`, overlay L6). L1 n'avait plus de place : il liste les cellules à dessiner, L6 les dessine. Les couleurs
moyennes prennent les entrées 64 à 252 de la CLUT. Le portrait en jeu passe par `hud_mix`. Ne sont pas mélangés : les
textures 3D, les cellules de priorité minoritaire (6 pixels de l'écran de fin de zone), les cellules retournées du portrait.

**Musique moins métallique** : le DSP simplifiait la FM ; il calcule maintenant les 4 opérateurs, les 8 algorithmes, la
réinjection et une enveloppe par opérateur (`dsp.s`, tables `dsptab.py`), puis un léger filtre passe-bas (environ 5 kHz).
- **Défaut trouvé** : la première descente de l'enveloppe dépassait son palier, jusqu'à 39 dB trop bas.
- **Écart avec la Mega Drive** (musique du titre, `wavcmp.py`) : 15,3 dB → 5,2 dB. Bandes à 3 dB près.
- **Charge du DSP** : 46 % au titre, 59 % avec les 24 opérateurs. En jeu, au moins 63 échantillons d'avance ; aucun écrêtage.
- L'interpolation du sinus a été essayée puis retirée : presque aucun gain, pour 17 points de charge en plus.

**Contrôles** : `check2d.py` connaît le mélange des couleurs, `weapcheck.py` vérifie la carte et le portrait, `wavcmp.py`
donne l'écart de timbre.

## 2026-12-29 — ouverture des portes

Le jeu fait avancer une porte d'un quart de case par pas (12 par seconde) : quatre positions en tout. Trois défauts :
- **Mouvement saccadé et porte en double** : la vue précédente et la vue courante étaient dessinées ensemble, donc la porte
  aussi, à deux positions. Les portes ne sont plus des faces ordinaires : elles sont notées une fois par vue (`r3d.s`
  `r3d_door`), et leurs battants placés pour chaque image (`r3d_doorf`, 3e liste de `gpu3d.s`). Ils vont à vitesse constante
  vers la position voulue par le jeu (`DOOR_V` : ouverture en 26 trames) ; suivre les pas du jeu, de durée variable, donnait
  encore des à-coups.
- **Battants faux** : chaque moitié montrait la texture entière, écrasée, avec du bruit au bord. Chacune montre la sienne
  (bits 1 et 2 du mot flags). `r3dcheck.py` ne le voyait pas : sa référence faisait la même erreur.
- **Arrêt à l'ouverture sur un ennemi** : chaque nouvelle image d'ennemi était lissée tout de suite, 3 à 4 trames par
  morceau (vues de 10 à 25 trames). Elle s'affiche d'abord telle quelle, puis est lissée par morceaux dans le temps d'attente
  (`spr_step`), avec un Scale2x plus rapide. Vues à l'ouverture : 4 à 8 trames. Cela vaut aussi hors des portes.
  Revers : dans une scène chargée, des ennemis gardent leurs pixels d'origine quelques secondes.

**Contrôle** : `r3dcheck.py` ouvre et referme une porte et vérifie que ses battants glissent sans saut ni double.
`viewcheck.py` compare aussi les portes ; il a trouvé un registre non sauvé dans `r3d_door` (d5, la rangée du rayon), qui
faisait disparaître des murs près des portes (corrigé avant livraison).  
Programme GPU : 3 840 octets, 3 936 en version diag (limite 4 064).

## 2026-12-30 — transition entre les niveaux

Comparaison image par image avec la Mega Drive (MAME) : ascenseurs, escaliers, fin de zone, mort d'un commando, carte.
Le jeu n'a pas d'écran de chargement entre deux étages : l'animation est le trajet lui-même, dans une cabine fermée.

**Ascenseurs et escaliers** (`r3d.s` `r3d_face`, `r3d_face_see` ; `gpu3d.s` `column`, `fill`). Sur Jaguar, un faux mur
« DOCKBRIDGE » bouchait l'entrée, le ciel et le sol se voyaient autour de la cabine, et celle-ci tremblait.
- La routine `$D5CE` ne trace pas un mur transparent mais une **ouverture** : elle peint seulement au-dessus et
  au-dessous, avec la couleur 1 (bleu nuit) ou le fond de la pièce. Les murs en pente (escaliers, cabine) ont aussi la
  couleur 1 au-dessus et au-dessous. En regardant derrière soi, on voit donc l'étage s'éloigner, puis tout devient bleu
  nuit, puis le nouvel étage arrive.
- Les murs de la cabine montent avec le joueur : leur hauteur ne dépend plus de la caméra, interpolée entre deux pas du jeu
  (ils tremblaient de 4 à 5 lignes).

**Écrans noirs**, comptés en trames de la fin du fondu à l'image suivante (Mega Drive : environ 20) :

| | avant | maintenant |
|---|---|---|
| fin de zone | 235 | 45 |
| mort d'un commando, jusqu'aux dossiers | environ 230 | environ 45 |
| retour en jeu avec le commando suivant | 195 | 70 |

Le jeu efface et remplit la mémoire vidéo mot par mot, et chaque mot passait par l'émulation du VDP. C'est maintenant une
copie directe (`vdp.s` `vram_zero`, `vram_tiles`), par blocs de 256 octets avec leurs marques, interruptions masquées : sans
cela, une image commencée entre les deux montre d'anciennes tuiles. La graine aléatoire (`$A3C`, 10 000 lectures du
compteur de lignes) lit aussi les registres directement.

**Vue 3D qui restait affichée** quelques trames avec les couleurs de l'écran suivant (silhouette noire de l'arme à la mort, faux
ciel à l'ouverture de la carte en zone 2) : `r3d_off` la coupe dès que le jeu quitte la 3D.

**Ciel au début d'un niveau** : il se remplissait d'une colonne par pas de jeu, soit plus de 10 s en zones 2 et 3. Les
attentes du fondu d'ouverture servent maintenant à le construire (`r3d_fade`), en commençant devant le joueur.

**Contrôles** : `r3dcheck.py` prend un ascenseur (cabine immobile, étages cachés au changement) et mesure le noir d'une fin de
zone. `check2d.py` atteint maintenant la carte ; son modèle mélangeait mal 3 pixels de tuiles retournées (corrigé, le jeu
avait raison).

**Restes** : au changement d'étage, quelques lignes du haut peuvent prendre une image trop tôt la couleur du nouveau
plafond. Les messages du tableau de bord d'origine (« FLOOR NOT SECURED », nom de l'étage) ne sont pas affichés.
Programme GPU : 3 968 octets, 4 064 en version diag : **la limite est atteinte**.

## 2026-12-30 — résolution de la vue 3D

Mesuré dans la liste d'objets des deux jeux (jagrun) :

| | vue 3D | couleurs |
|---|---|---|
| Wolfenstein 3D (Jaguar) | 256 × 224 | 8 bits |
| Zero Tolerance, avant | 320 × 200 | 16 bits |
| Zero Tolerance, maintenant | 320 × 224 | 16 bits |

Même largeur à l'écran dans les deux jeux (les pixels de Wolfenstein sont plus larges), aucun pixel doublé.

**24 lignes de plus** (`FB3D_H` dans `mem.inc`) : 12 en haut et 12 en bas. L'échelle ne change pas, on voit donc plus de
décor sans déformation. Le HUD reste à la même place sur le téléviseur (`HUD_Y`) ; l'arme descend jusqu'au nouveau bord. Le
ciel commence un peu plus haut, sans sortir du haut de son panorama (étages du bas, `r3d.s` `r3d_kick`).

**Vitesse** : ces lignes coûtaient environ 1 image/s. La moitié du temps du GPU passait à attendre les lectures de textures
(environ 66 cycles chacune). `gpu3d.s` les lit maintenant par phrases de 64 bits (`loadp`), soit deux fois moins de lectures.

| images/s puis itérations/s | 320 × 200 | 320 × 224 sans `loadp` | 320 × 224 |
|---|---|---|---|
| niveau 0 | 19,0 / 10,8 | 17,8 / 10,8 | 19,0 / 11,3 |
| niveau 3 (murs proches) | 24,5 / 11,0 | - | 24,5 / 10,5 |
| niveau 5 | 22,3 / 10,5 | 21,0 / 10,8 | 22,3 / 10,8 |
| niveau 16 | 20,3 / 8,5 | 19,8 / 8,0 | 21,3 / 9,3 |
| niveau 33 | 21,5 / 11,0 | 21,0 / 11,0 | 22,0 / 11,0 |

Programme GPU : 3 968 octets, 4 032 en version diag (limite 4 064), après quelques raccourcis pour gagner la place de `loadp`.

## 2026-12-30 — musiques : étage de sortie du YM2612, volumes qui descendent

Les 7 morceaux du jeu ont été enregistrés seuls sur les deux machines (nouvel outil `songcheck.py`). Ils n'utilisent que
les 6 voix FM : ni PSG, ni échantillons, ni LFO.

- **Étage de sortie** : le convertisseur du YM2612 saute d'un cran au passage par zéro, sur chaque voix (« ladder
  effect »). Ce défaut de la puce fait une bonne part de sa couleur dans les sons faibles. Un modèle exact de la puce
  s'écarte de MAME de 1,2 dB avec lui et d'environ 9 dB sans lui. Le DSP l'ajoute maintenant voix par voix (`dsp.s`
  `FM_STEP`) : les porteuses d'une voix passent donc par le tampon B avant le mélange (`alg_rt`).
- **Défaut corrigé** : le pas des rampes de volume était arrondi vers le bas. Une descente lente perdait une unité entière
  par échantillon, puis remontait d'un coup au bloc suivant : un bourdonnement à 342 Hz. Le pas est arrondi vers zéro
  et les volumes sont 4 fois plus fins (`dsptab.py`).

| morceau | 0 | 1 | 2 | 3 | 5 | 7 | 8 | moyenne |
|---|---|---|---|---|---|---|---|---|
| écart avant (dB) | 8,7 | 4,0 | 5,4 | 6,7 | 5,8 | 6,8 | 5,2 | 6,1 |
| écart après (dB) | 3,9 | 1,8 | 3,9 | 3,7 | 4,6 | 3,9 | 3,2 | 3,6 |

Les 7 morceaux ont maintenant le même volume relatif que sur Mega Drive, à 1 dB près (5 dB avant).

**Charge du DSP** : 6 à 9 % de temps libre en moins ; toujours au moins un bloc (64 échantillons) d'avance, en combat
aussi. Crête en jeu 11 803 sur 32 767 : aucun écrêtage.

**Essayé sans gain net** (quelques dixièmes de dB) : table de sinus plus longue, enveloppes plus fréquentes, autre fréquence
de sortie, sortie sur 9 bits. **Ce qui reste** : surtout les simplifications du DSP (1,5 à 3,4 dB face à un modèle exact de la puce qui
reçoit les mêmes écritures). Le filtre passe-bas est gardé tel quel.

## 2026-12-30 — niveau des bruitages et des voix

Les 155 bruitages et voix de la table du jeu (`$C5EB4`) ont été joués un par un sur les deux machines
(`songcheck.py --sounds`), la musique servant de repère. Écarts avec la Mega Drive :

| | avant | après |
|---|---|---|
| voix (92 mesurées), médiane | -0,9 dB | +0,1 dB (toutes entre -0,6 et +1,2) |
| bruit blanc (sons 21 et 151) | +5,9 dB | -0,1 dB |
| explosions et gros sons (117, 125) | +3,7 et +6,9 dB | -0,4 et +2,5 dB |
| clics brefs (101, 102) | +8,3 dB | +5,8 dB |
| musique, explosions et voix ensemble : échantillons écrêtés | 1,92 % | 0,08 % |

- **Gros sons FM** : la puce écrête chaque voie à 14 bits, le DSP laissait s'ajouter 4 opérateurs. Il écrête maintenant
  aussi (`dsp.s` `.fm`, `sat16s`) : la sortie sature donc beaucoup moins quand tout joue ensemble.
- **Attaques immédiates** : le volume montait pendant un bloc (3 ms) avant de redescendre. Il part maintenant du maximum
  (`eg_tick` `.ai`). Les musiques y gagnent aussi : écart moyen 3,6 → 3,4 dB.
- **Bruit blanc** : le PSG sort 0 ou v, le DSP -v ou v ; `PSG_MAX` est donc divisé par deux.
- **Voix** : + 0,9 dB (`DAC_MUL`), l'effet de l'étage de sortie de la puce sur les échantillons.
- En jeu, crête 13 323 sur 32 767, et toujours un bloc d'avance.

**Ce qui reste** : 43 bruitages sur 59 sont à 1 dB près ; les autres, courts ou très aigus, à 4 dB près, sauf les deux
clics. Une enveloppe calculée plus souvent que toutes les 3 ms devrait les
corriger, au prix d'une charge plus forte du DSP : pas essayé.

## 2026-12-30 — image décalée, suite

Il restait 6 trames décalées sur 8 400 en jeu simulé (NTSC). Cause : la fin d'un VBlank retardé (son, puis routine de
trame du jeu, interruptions masquées) déborde sur le VBlank suivant, qui commence jusqu'à 20 lignes trop tard. Si une vue
3D vient d'être finie, reconstruire la liste d'objets prend encore 23 lignes : elle arrivait après le haut de l'image.

Correction (`gpuctl.s` `frame_flip3d`, `main.s` `op_refresh`) : au-delà de 10 lignes de retard, la liste est seulement
recopiée (1 ligne) et la nouvelle vue attend le VBlank suivant, comme quand le GPU finit juste après l'interruption.

Mesuré sur 28 parties simulées de longueurs différentes (8 400 trames, NTSC et PAL, versions normale et DIAG) : 0 trame
décalée. Même nombre d'images et de vues par partie.

## 2026-12-30 — audit du dépôt : 11 points

**Défaut corrigé, zone 2** : dans les niveaux de la zone 2, le jeu dessine une tour dans le ciel avec des sprites de
basse priorité, donc cachés par la vue 3D sur Mega Drive. Le panneau de l'arme (`hud.s`) les prenait pour l'arme : la tour
venait par-dessus la vue et le panneau, refait sans cesse, faisait tomber le jeu à 2 pas par seconde (4 à 9 directions
sur 16). Ils sont maintenant ignorés (`hud_hit`, `hud_panel`) : 10 à 12 pas par seconde, comme dans les autres directions.
La tour n'est plus dessinée du tout, même dans le ciel.

**Contrôles**
- `weapcheck.py` : niveau 16, tourné vers la tour puis à l'opposé, l'image de l'arme doit être la même.
- `emucheck.py --game` : la sauvegarde EEPROM est écrite, relue, refusée si elle est abîmée, effacée par \* + # + Option
  (remplace la variante `ZT_SAVETEST`).
- `emucheck.py` accepte la ROM DIAG : seul le message sur sa ligne de chiffres (`$0F0180`) est ignoré.
- `build.py` refuse `--release` avec `--norecomp`.

**Ménage** (le programme produit est resté identique, à l'octet près, dans les 7 variantes)
- Options retirées : `ZT_NOLAYERS`, `ZT_SPRGPU`, `ZT_SPRPIX`, `ZT_FILLALL`, `ZT_NODCOMP`, `ZT_NOSND`, `ZT_SAVETEST`.
- Outils retirés (dans l'historique git) : `blittest.py`, `gpuprof.py`, `ovlprof.py`, `sndcmp.py`, `ymlog.lua`,
  `vdpref.py`, `strips.py`, `smooth_preview.py`.
- `jagrun.py` `Session` : le pilotage de jagrun, copié dans six outils, n'est plus écrit qu'une fois.

## 2026-12-30 — vitesse pendant les tirs : arme et inventaire

En jeu, la vitesse tombait dès qu'on tirait. Deux causes, dans `hud.s` :
- **Inventaire** : redessiné en entier à chaque balle, pour changer un nombre (7 à 8 trames).
- **Arme** : chaque image dessinée pixel par pixel puis lissée (6 à 12 trames), et refaite sans arrêt. Le jeu écrit les étapes
  d'une animation dans les mêmes tuiles : l'extincteur n'a que 4 images, dessinées 16 fois en 5 secondes.

Corrections :
- **Images gardées** (`hud_weap`, `hw_hash`) : les 6 dernières images de l'arme restent en mémoire, reconnues à leur contenu.
  4 des 6 places sont dans les images 2D, libres pendant la vue 3D ; elles sont oubliées au retour d'un écran 2D.
- **Dessin des sprites** (`hud_sprite`) : par cases, 4 pixels à la fois, avec une table (`hud_pix`).
- **Lissage** (`hud_s2x`) : seulement dans le cadre de l'image, 4 pixels à la fois (`movep`) là où il n'y a rien à lisser.
- **Inventaire** (`hs_mask`) : seuls les dessins dont les tuiles ont changé sont refaits.

| jagrun, NTSC, un tir toutes les 20 trames | avant | après |
|---|---|---|
| dessin de l'arme | 6 à 12 trames | 2 à 6, 0 si déjà faite |
| inventaire, par balle | 7 à 8 trames | environ 1 |
| pistolet, pas de jeu par seconde | 9,4 | 11,6 |
| extincteur | 5,0 | 11,6 |
| arme 10 (la plus rapide) | 6,4 | 10,4 |
| jeu au hasard (9 parties de 30 s, 5 niveaux), pas de jeu / images par seconde | 8,1 / 19,2 | 9,9 / 21,3 |
| la pire seconde de ces parties, pas de jeu | 1 | 5 |

Contrôle : `weapcheck.py` tire avec six armes et compare l'arme et l'inventaire, au pixel près, aux sprites redessinés en
Python ; deux fautes mises exprès (contenu ignoré, tampon pas rattrapé) sont bien trouvées.

## 2026-12-30 — les petites baisses de vitesse qui restaient

Profil des secondes les plus lentes : beaucoup de travail hérité de l'original qui ne sert à rien ici, ou refait sans raison.
- **Copie de l'ancienne image 3D** : le jeu la demandait à chaque pas, le VBlank la « faisait » (à vide), et le jeu
  l'attendait. Plus demandée dans la vue 3D (`r3d_vdma`), sauf pendant un éclair de couleur, qui avance avec elle.
- **Dialogue avec le Z80** autour de chaque transfert : 9 accès par la HAL, remplacés par l'écriture directe des drapeaux
  (`tools/recomp/config.py`, `$C5BB6`, `$C5BF4`).
- **Radar du tableau de bord** : ses 100 cases étaient redessinées même carte cachée. Il attend d'être montré (`map_skip`) ;
  la carte paraît alors un pas de jeu plus tard, à jour.
- **Ciel qui tourne** : les 4 colonnes de 16 cases sont écrites d'un coup (`plane_col`).
- **Panneaux** (`hud_build`) : si rien n'a été écrit en VRAM depuis le dernier pas (`vram_new`), compteurs, portrait et tuiles
  des sprites ne sont pas revérifiés ; les sprites invisibles sont écartés dès le départ.
- **Poings** : le cadre de l'image est cherché depuis ses bords, sans parcourir tout le milieu vide (`hud_s2x`).
- **Pilote sonore** : lectures et écritures 16 bits en une fois, accès à la RAM sans appel (`z80recomp.py`), voix muettes
  sautées (`zs_voices`).
- **Rayons** : préparation de chaque rayon raccourcie (`ray_view`, `$BC90`).

| jagrun, NTSC, jeu au hasard (10 parties de 30 s, 5 niveaux) | avant | après |
|---|---|---|
| pas de jeu par seconde (12 au plus) | 9,8 | 11,1 |
| dans la seconde la plus lente sur dix | 7,6 | 9,6 |
| images par seconde | 21,4 | 22,3 |

La pire seconde reste à 5 pas de jeu. (Une partie finit par la mort du personnage : ces secondes sans vue 3D comptent dans
la moyenne « après ».) Les plus lentes sont dans la zone 2, où les rayons traversent de grands espaces.

Contrôles : `sndeq.py` (mêmes écritures au YM2612 et même RAM, 600 et 1 500 VBlanks), `viewcheck.py`, `r3dcheck.py` (44
niveaux), `weapcheck.py` (nouveau : carte à jour après une marche carte cachée ; l'ancienne ROM échoue), et tous les autres.
`songcheck.py --sounds` signalait le son 156, déjà avec la ROM précédente : voir ci-dessous.

## 2026-12-30 — voix coupées quand le jeu le demande

Une voix en cours allait toujours jusqu'à son bout, même après la commande « tout arrêter ». Pour la couper, le pilote
d'origine cesse d'envoyer des échantillons (`$0302`) et éteint la sortie numérique du YM2612 (registre `$2B`). Ici c'est le
DSP qui joue la voix, et il ne tenait pas compte de `$2B`.
- `dsp.s` : `$2B` éteint arrête la voix. Le compteur de départs est lu avant l'anneau : un arrêt écrit juste avant un nouveau
  départ ne peut pas couper la nouvelle voix.
- `snd.s` `snd_dac_stop` : le 68000 oublie la voix coupée (pas de fin à traiter plus tard).

Contrôles : `songcheck.py --sounds` OK sur les 151 sons (son 156 : +2,6 dB avant, −0,1 après) ; 48 voix coupées ou relancées
de près au même niveau que sur Mega Drive ; `sndeq.py` identique.

## 2026-12-31 — fiche de test et ligne de mesure de la ROM DIAG

La ROM normale ne change pas (mêmes octets).
- `diag.s` : la seconde de mesure est comptée sur `jag_vbl`. Avant, les VBlanks en retard n'étaient pas comptés : la seconde
  durait 61 à 64 VBlanks en jeu, et F, G et A étaient trop hauts (jusqu'à 7 %). `A` reste maintenant à 218-219 en jeu.
- En vue 3D, la ligne est sous l'inventaire, qui cachait la valeur de `A`.
- `FICHE_TEST.md` : nouvelles questions (vue 320×224, carte, arme, ralentissements, voix) et valeurs de référence remesurées
  dans jagrun.
- `r3dcheck.py` : le contrôle de l'ascenseur regardait derrière trop tard, le jeu étant plus rapide depuis `c3fbc0f` (les
  étages sont bien cachés au changement). Le bilan de la porte, de l'ascenseur et de la fin de zone a maintenant sa ligne :
  avant, un échec ne se voyait que dans le détail.

### Suite
0. Vitesse 3D : fait (voir plus haut) ; à confirmer par les valeurs F et G des testeurs.
1. Envoyer les deux ROM et la fiche aux testeurs ; ajuster selon leurs mesures (F sur
   l'écran titre).
2. Rendu 2D par calques : fait (sprites, parcours des tuiles, retour 2D après la 3D vérifié
   sur la carte et le moniteur). Ajuster selon les valeurs F des testeurs ; L2 attend
   surtout le blitter.
3. Fait (niveaux sans ciel, portrait, textures, sprites et arme lissés ×2).
4. Fait : couverture des 3 zones, PAL, sauvegarde, son (mélodie FM, PSG, voix DAC). À écouter
   sur BigPEmu et console : volumes relatifs FM / PSG / DAC (`FM_MAX`, `PSG_MAX`, `DAC_MUL`), effets sonores en combat.
